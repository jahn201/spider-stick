--!strict
--[[
	SpiderService
	-------------
	Owns the collection: hatching, fusing, selling, equipping.

	Every function here takes a Profile and returns a Response table
	{ ok = boolean, err = string?, ... }. They NEVER take a Player and never
	touch remotes -- RemoteRouter does that. Keeping gameplay logic free of
	networking is what makes it testable.

	All randomness happens HERE, on the server. The client is never told what
	it is about to hatch, so there is nothing for an exploiter to intercept.
]]

local HttpService = game:GetService("HttpService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local EconomyService = require(script.Parent.EconomyService)

local SpiderService = {}

local rng = Random.new()

-- ==========================================================
-- LOOKUP TABLES (built once at require time)
-- ==========================================================

-- rarity id -> sorted list of species ids in that rarity.
-- Sorted because Luau table iteration order is not guaranteed, and an
-- unsorted pool makes hatch results impossible to reproduce in a bug report.
local speciesByRarity: { [string]: { string } } = {}

for speciesId, def in Config.Species do
	local pool = speciesByRarity[def.rarity]
	if not pool then
		pool = {}
		speciesByRarity[def.rarity] = pool
	end
	table.insert(pool, speciesId)
end

for _, pool in speciesByRarity do
	table.sort(pool)
end

-- ==========================================================
-- HELPERS
-- ==========================================================

function SpiderService.maxSlots(profile: Types.Profile): number
	local slots = Config.Inventory.BaseSlots + (Config.Inventory.SlotsPerRebirth * profile.rebirths)

	-- Gamepass slots. Read straight from Config.Shop.PassEffects rather than
	-- requiring MonetizationService, so this module stays dependency-free and
	-- can still be required by a headless test with no Players service.
	for id, owned in pairs(profile.ownedPasses or {}) do
		if owned then
			local effect = Config.Shop.PassEffects[id]
			if effect and effect.extraSlots then
				slots += effect.extraSlots
			end
		end
	end

	return math.min(slots, Config.Inventory.MaxSlots)
end

function SpiderService.isFull(profile: Types.Profile): boolean
	return #profile.spiders >= SpiderService.maxSlots(profile)
end

function SpiderService.findByUid(profile: Types.Profile, uid: string): (Types.Spider?, number?)
	for index, spider in profile.spiders do
		if spider.uid == uid then
			return spider, index
		end
	end
	return nil, nil
end

-- Raw stat total, used for "which spider is my best" and auto-equip.
-- The combat-weighted score lives in CombatService.
function SpiderService.statTotal(spider: Types.Spider): number
	return spider.stats.power + spider.stats.guard + spider.stats.speed
end

function SpiderService.getBest(profile: Types.Profile): Types.Spider?
	local best: Types.Spider? = nil
	local bestTotal = -1
	for _, spider in profile.spiders do
		local total = SpiderService.statTotal(spider)
		if total > bestTotal then
			best = spider
			bestTotal = total
		end
	end
	return best
end

-- The spider that actually fights. Falls back to the strongest owned spider
-- if nothing is equipped or the equipped one was sold/fused away.
function SpiderService.getEquipped(profile: Types.Profile): Types.Spider?
	if profile.equippedUid then
		local spider = SpiderService.findByUid(profile, profile.equippedUid)
		if spider then
			return spider
		end
		profile.equippedUid = nil
	end

	local best = SpiderService.getBest(profile)
	if best then
		profile.equippedUid = best.uid
	end
	return best
end

-- ==========================================================
-- ROLLING
-- ==========================================================

-- Applies a luck multiplier to a sac's weight table.
--
-- THIS IS THE SINGLE SOURCE OF TRUTH FOR HATCH ODDS. The odds we are legally
-- required to disclose (MonetizationService.hatchOdds) are computed from this
-- same function, so the number shown to the player can never drift away from
-- the number the roll actually uses. Do not reimplement this maths anywhere.
--
-- Luck raises every non-Common weight; Common is left alone and the whole
-- table is renormalised by the roll. So x2 luck does NOT mean "twice as many
-- Legendaries" -- it means the non-Common slice of the pie doubles.
function SpiderService.effectiveWeights(weights: { [string]: number }, luckMultiplier: number?): { [string]: number }
	local luck = luckMultiplier or 1.0
	local out: { [string]: number } = {}
	for _, rarityId in Config.RarityOrder do
		local w = weights[rarityId] or 0
		if w > 0 and rarityId ~= "Common" then
			w *= luck
		end
		out[rarityId] = w
	end
	return out
end

local function rollRarity(rawWeights: { [string]: number }, luckMultiplier: number?): string
	local weights = SpiderService.effectiveWeights(rawWeights, luckMultiplier)

	local total = 0
	for _, rarityId in Config.RarityOrder do
		total += (weights[rarityId] or 0)
	end

	if total <= 0 then
		return "Common"
	end

	local roll = rng:NextNumber() * total
	local cursor = 0
	for _, rarityId in Config.RarityOrder do
		cursor += (weights[rarityId] or 0)
		if roll <= cursor then
			return rarityId
		end
	end

	return "Common"
end

local function rollStat(base: number, rarityMultiplier: number): number
	local variance = Config.StatRollVariance
	local swing = 1 + ((rng:NextNumber() * 2 - 1) * variance)
	return math.max(1, math.floor(base * rarityMultiplier * swing + 0.5))
end

-- Creates a brand new spider of the given rarity. Exposed so tests and
-- admin tools can mint a specific spider without going through a sac.
function SpiderService.createSpider(rarityId: string, speciesId: string?): Types.Spider
	local rarity = Config.Rarities[rarityId] or Config.Rarities.Common
	local pool = speciesByRarity[rarityId]

	local chosen = speciesId
	if not chosen or not Config.Species[chosen] then
		if pool and #pool > 0 then
			chosen = pool[rng:NextInteger(1, #pool)]
		else
			chosen = "HouseSpider"
		end
	end

	local species = Config.Species[chosen]

	return {
		uid = HttpService:GenerateGUID(false),
		species = chosen :: string,
		rarity = rarityId,
		stats = {
			power = rollStat(species.power, rarity.statMultiplier),
			guard = rollStat(species.guard, rarity.statMultiplier),
			speed = rollStat(species.speed, rarity.statMultiplier),
		},
		mutated = false,
		fusionLevel = 0,
	}
end

-- ==========================================================
-- HATCH
-- ==========================================================

-- opts.free          -- skip the cost (free-egg timer path)
-- opts.luckMultiplier -- combined boost + gamepass luck, computed by the caller
--                       so this module never has to know boosts exist
function SpiderService.hatch(profile: Types.Profile, sacId: string, opts: { free: boolean?, luckMultiplier: number? }?): Types.Response
	opts = opts or {}
	local free = opts.free == true
	local luck = opts.luckMultiplier or 1.0

	local sac = Config.EggSacs[sacId]
	if not sac then
		return { ok = false, err = "Unknown egg sac." }
	end

	if profile.rebirths < sac.unlockAtRebirth then
		return { ok = false, err = ("%s unlocks at rebirth %d."):format(sac.displayName, sac.unlockAtRebirth) }
	end

	if SpiderService.isFull(profile) then
		return { ok = false, err = "Your web is full. Sell or fuse a spider first." }
	end

	-- Spend BEFORE rolling. If the spend fails we never generated anything,
	-- so there is no partial state to unwind.
	if not free and not EconomyService.spend(profile, sac.currency, sac.cost) then
		return { ok = false, err = ("Not enough %s."):format(sac.currency) }
	end

	local rarityId = rollRarity(sac.weights, luck)
	local spider = SpiderService.createSpider(rarityId)

	table.insert(profile.spiders, spider)
	profile.hatchCount += 1

	-- Auto-equip if this is strictly better than what's currently equipped.
	-- Without this, a player who hatches a Legendary keeps fighting with the
	-- Common they started with and concludes the game is broken. Manual equip
	-- still works -- it only ever gets overridden by an upgrade.
	local current = SpiderService.findByUid(profile, profile.equippedUid or "")
	if not current or SpiderService.statTotal(spider) > SpiderService.statTotal(current) then
		profile.equippedUid = spider.uid
	end

	return { ok = true, spider = spider, sacId = sacId, free = free }
end

-- ==========================================================
-- FUSION
-- ==========================================================

function SpiderService.fusionCost(spiderA: Types.Spider, spiderB: Types.Spider): number
	local orderA = (Config.Rarities[spiderA.rarity] or Config.Rarities.Common).order
	local orderB = (Config.Rarities[spiderB.rarity] or Config.Rarities.Common).order
	local betterOrder = math.max(orderA, orderB)
	return math.floor(Config.Fusion.BaseCost + Config.Fusion.CostPerRarityOrder * (betterOrder ^ 2))
end

function SpiderService.fuse(profile: Types.Profile, uidA: string, uidB: string): Types.Response
	if uidA == uidB then
		return { ok = false, err = "Pick two different spiders." }
	end

	local spiderA, indexA = SpiderService.findByUid(profile, uidA)
	local spiderB, indexB = SpiderService.findByUid(profile, uidB)

	if not spiderA or not spiderB or not indexA or not indexB then
		return { ok = false, err = "You do not own both of those spiders." }
	end

	local cost = SpiderService.fusionCost(spiderA, spiderB)
	if not EconomyService.spend(profile, Config.Fusion.CostCurrency, cost) then
		return { ok = false, err = ("Fusing costs %d %s."):format(cost, Config.Fusion.CostCurrency) }
	end

	local orderA = (Config.Rarities[spiderA.rarity] or Config.Rarities.Common).order
	local orderB = (Config.Rarities[spiderB.rarity] or Config.Rarities.Common).order
	local betterOrder = math.max(orderA, orderB)

	-- Chance to jump one tier above the better parent.
	local tieredUp = false
	local resultOrder = betterOrder
	if rng:NextNumber() < Config.Fusion.TierUpChance and betterOrder < #Config.RarityOrder then
		resultOrder = betterOrder + 1
		tieredUp = true
	end
	local resultRarity = Config.RarityOrder[resultOrder]

	-- Keep the stronger parent's identity unless the tier changed.
	local keepSpecies: string? = nil
	if not tieredUp then
		keepSpecies = if orderA >= orderB then spiderA.species else spiderB.species
	end

	local result = SpiderService.createSpider(resultRarity, keepSpecies)

	-- Averaged parent stats, bonused. Compared against the freshly rolled
	-- baseline so a fusion is never *worse* than just hatching that tier.
	local mutated = rng:NextNumber() < Config.Fusion.MutationChance
	local bonus = Config.Fusion.StatBonus * (if mutated then Config.Fusion.MutationStatBonus else 1)

	for _, statName in { "power", "guard", "speed" } do
		local averaged = (spiderA.stats[statName] + spiderB.stats[statName]) / 2
		local fused = math.floor(averaged * bonus + 0.5)
		result.stats[statName] = math.max(result.stats[statName], fused)
	end

	result.mutated = mutated or spiderA.mutated or spiderB.mutated
	result.fusionLevel = math.max(spiderA.fusionLevel, spiderB.fusionLevel) + 1

	-- Remove parents high index first so the second removal isn't shifted.
	local first, second = math.max(indexA, indexB), math.min(indexA, indexB)
	table.remove(profile.spiders, first)
	table.remove(profile.spiders, second)
	table.insert(profile.spiders, result)

	-- If either parent was the equipped fighter, equip the child.
	if profile.equippedUid == uidA or profile.equippedUid == uidB then
		profile.equippedUid = result.uid
	end

	return {
		ok = true,
		spider = result,
		tieredUp = tieredUp,
		mutated = mutated,
		cost = cost,
	}
end

-- ==========================================================
-- SELL
-- ==========================================================

function SpiderService.sellValue(spider: Types.Spider): number
	local order = (Config.Rarities[spider.rarity] or Config.Rarities.Common).order
	local value = Config.Sell.BaseValue
		* (order ^ Config.Sell.ValueExponent)
		* (1 + spider.fusionLevel * Config.Sell.PerFusionBonus)

	if spider.mutated then
		value *= Config.Sell.MutatedMultiplier
	end

	return math.floor(value)
end

function SpiderService.sell(profile: Types.Profile, uid: string): Types.Response
	local spider, index = SpiderService.findByUid(profile, uid)
	if not spider or not index then
		return { ok = false, err = "You do not own that spider." }
	end

	if #profile.spiders <= 1 then
		return { ok = false, err = "You cannot sell your last spider." }
	end

	local value = SpiderService.sellValue(spider)
	table.remove(profile.spiders, index)

	-- Refunds do NOT get the rebirth multiplier -- that bonus is for earning,
	-- not for cashing out an existing asset.
	EconomyService.award(profile, "Cash", value, false)

	if profile.equippedUid == uid then
		profile.equippedUid = nil
		SpiderService.getEquipped(profile) -- re-equips the next best
	end

	return { ok = true, value = value }
end

-- ==========================================================
-- EQUIP
-- ==========================================================

function SpiderService.equip(profile: Types.Profile, uid: string): Types.Response
	local spider = SpiderService.findByUid(profile, uid)
	if not spider then
		return { ok = false, err = "You do not own that spider." }
	end

	profile.equippedUid = uid
	return { ok = true, uid = uid }
end

return SpiderService
