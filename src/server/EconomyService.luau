--!strict
--[[
	EconomyService
	--------------
	The ONLY place currency is added or removed. Every other service asks this
	module to move money; none of them touch profile.cash directly.

	Why that rule matters: when a duplication bug shows up (and one will), you
	have exactly one file to audit instead of six.

	Also owns passive Bug income -- spiders hunt for you online AND offline.
	The offline half is the strongest day-2 return hook in this genre.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local BoostService = require(script.Parent.BoostService)

local EconomyService = {}

-- ==========================================================
-- MULTIPLIERS
-- ==========================================================

-- Permanent earnings bonus from rebirths. Applied to Cash payouts and
-- passive Bug income alike.
function EconomyService.rebirthMultiplier(profile: Types.Profile): number
	return 1 + (Config.Rebirth.MultiplierPerRebirth * profile.rebirths)
end

-- Cash multiplier granted by owned gamepasses.
--
-- Read straight out of Config rather than requiring MonetizationService:
-- MonetizationService -> SpiderService -> EconomyService, so requiring it
-- back from here would close a require cycle and Luau would hand you a
-- half-initialised table at 2am with no useful error.
function EconomyService.passCashMultiplier(profile: Types.Profile): number
	local mult = 1.0
	for id, owned in pairs(profile.ownedPasses or {}) do
		if owned then
			local effect = Config.Shop.PassEffects[id]
			if effect and effect.cashMultiplier then
				mult *= effect.cashMultiplier
			end
		end
	end
	return mult
end

-- Everything that scales a CASH payout, in one number: permanent rebirth
-- bonus x active Cash boost x gamepass. This is what the HUD should show,
-- so "x4.0" on screen always equals what the next fight actually pays.
function EconomyService.earningsMultiplier(profile: Types.Profile): number
	return EconomyService.rebirthMultiplier(profile)
		* BoostService.multiplier(profile, "Cash")
		* EconomyService.passCashMultiplier(profile)
end

-- ==========================================================
-- BALANCES
-- ==========================================================

local VALID_CURRENCIES = { Cash = true, Bugs = true }

function EconomyService.getBalance(profile: Types.Profile, currency: string): number
	if currency == "Cash" then
		return profile.cash
	elseif currency == "Bugs" then
		return profile.bugs
	end
	return 0
end

function EconomyService.canAfford(profile: Types.Profile, currency: string, amount: number): boolean
	if not VALID_CURRENCIES[currency] then
		return false
	end
	if typeof(amount) ~= "number" or amount ~= amount or amount < 0 then
		return false
	end
	return EconomyService.getBalance(profile, currency) >= amount
end

-- Returns true only if the full amount was actually deducted.
-- ALWAYS check the return value before granting whatever was purchased.
function EconomyService.spend(profile: Types.Profile, currency: string, amount: number): boolean
	if not EconomyService.canAfford(profile, currency, amount) then
		return false
	end

	amount = math.floor(amount)
	if currency == "Cash" then
		profile.cash -= amount
	else
		profile.bugs -= amount
	end
	return true
end

-- Adds currency. `applyMultiplier` should be true for gameplay earnings
-- (fight payouts, passive income) and false for refunds like selling a spider,
-- otherwise rebirths would inflate refunds too.
function EconomyService.award(
	profile: Types.Profile,
	currency: string,
	amount: number,
	applyMultiplier: boolean?
): number
	if not VALID_CURRENCIES[currency] then
		return 0
	end
	if typeof(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return 0
	end

	if applyMultiplier then
		-- Cash picks up boosts and gamepasses; Bugs only ever scale with
		-- rebirths. Keeping the Cash boost off Bugs is deliberate: Bugs gate
		-- fusion, and a x2 there would collapse the fusion curve.
		if currency == "Cash" then
			amount *= EconomyService.earningsMultiplier(profile)
		else
			amount *= EconomyService.rebirthMultiplier(profile)
		end
	end
	amount = math.floor(amount)

	if currency == "Cash" then
		profile.cash += amount
		profile.lifetimeCash += amount
	else
		profile.bugs += amount
	end

	return amount
end

-- ==========================================================
-- PASSIVE INCOME
-- ==========================================================

-- Bugs per minute across the whole collection, before offline reduction.
function EconomyService.passiveBugsPerMinute(profile: Types.Profile): number
	local total = 0
	for _, spider in profile.spiders do
		local species = Config.Species[spider.species]
		if species then
			total += species.passiveBugs
		end
	end
	return total * EconomyService.rebirthMultiplier(profile)
end

-- Called on a timer while the player is connected, so staying in the game is
-- never worse than being offline.
function EconomyService.tickOnline(profile: Types.Profile, deltaSeconds: number): number
	local rate = EconomyService.passiveBugsPerMinute(profile)
	if rate <= 0 then
		return 0
	end
	local gained = math.floor(rate * (deltaSeconds / 60))
	if gained > 0 then
		profile.bugs += gained
	end
	return gained
end

-- Called once on join. Grants capped earnings for time spent away and
-- stamps lastSeen. Returns (bugsGained, secondsAway).
function EconomyService.claimOffline(profile: Types.Profile): (number, number)
	local now = os.time()
	local lastSeen = profile.lastSeen
	if typeof(lastSeen) ~= "number" or lastSeen <= 0 or lastSeen > now then
		-- Missing or clock-skewed timestamp. Don't pay out on garbage.
		profile.lastSeen = now
		return 0, 0
	end

	local secondsAway = now - lastSeen
	profile.lastSeen = now

	if secondsAway < Config.Offline.MinSecondsToReport then
		return 0, secondsAway
	end

	local cappedSeconds = math.min(secondsAway, Config.Offline.MaxHours * 3600)
	local rate = EconomyService.passiveBugsPerMinute(profile) * Config.Offline.RateFraction
	local gained = math.floor(rate * (cappedSeconds / 60))

	if gained > 0 then
		profile.bugs += gained
	end

	return gained, secondsAway
end

return EconomyService
