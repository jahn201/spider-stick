--!strict
--[[
	RemoteRouter
	------------
	The ONLY place the client can reach the server. Every RemoteFunction in
	Net.Functions is wired up here, and every one of them:

	  1. checks the caller is rate-limited (Config.RateLimits)
	  2. checks the caller's profile is actually loaded
	  3. TYPE-CHECKS every argument before using it
	  4. runs the gameplay call inside pcall so an error can't kill the remote
	  5. pushes fresh state back to the client

	THE RULE: nothing that arrives from the client is trusted. Not the sac id,
	not the spider uid, not the floor number, not the types of any of them.
	An exploiter can call these remotes with literally any value, including
	tables, nil, NaN, and 900-character strings. Assume they will.

	Notice what the client can never send: a price, a payout, a stat, or a
	result. It can only say WHICH action it wants. Every number is computed
	here from Config.
]]

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local SpiderService = require(script.Parent.SpiderService)
local BoostService = require(script.Parent.BoostService)
local RewardService = require(script.Parent.RewardService)
local CodeService = require(script.Parent.CodeService)
local MonetizationService = require(script.Parent.MonetizationService)
local CombatService = require(script.Parent.CombatService)
local ProgressionService = require(script.Parent.ProgressionService)

local RemoteRouter = {}

-- ==========================================================
-- RATE LIMITING
-- ==========================================================

type Bucket = { count: number, resetAt: number }
local buckets: { [number]: { [string]: Bucket } } = {}
local lastActionAt: { [number]: { [string]: number } } = {}

local function allow(player: Player, key: string): boolean
	local limit = Config.RateLimits[key] or Config.RateLimits.Default

	local userBuckets = buckets[player.UserId]
	if not userBuckets then
		userBuckets = {}
		buckets[player.UserId] = userBuckets
	end

	local now = os.clock()
	local bucket = userBuckets[key]

	if not bucket or now >= bucket.resetAt then
		userBuckets[key] = { count = 1, resetAt = now + limit.window }
		return true
	end

	if bucket.count >= limit.max then
		return false
	end

	bucket.count += 1
	return true
end

-- Separate from rate limiting: this is the in-fiction pacing cooldown,
-- e.g. you cannot start a new fight while one is still animating.
local function offCooldown(player: Player, key: string, seconds: number): boolean
	local userTimes = lastActionAt[player.UserId]
	if not userTimes then
		userTimes = {}
		lastActionAt[player.UserId] = userTimes
	end

	local now = os.clock()
	local last = userTimes[key]
	if last and (now - last) < seconds then
		return false
	end

	userTimes[key] = now
	return true
end

local function clearPlayer(userId: number)
	buckets[userId] = nil
	lastActionAt[userId] = nil
end

-- ==========================================================
-- CLIENT STATE
-- ==========================================================

-- Everything the UI needs, in one payload: the raw profile plus the derived
-- numbers the client would otherwise have to recompute (and get wrong).
-- Combined luck from the active Luck boost and any owned gamepass.
-- Computed here rather than inside SpiderService so the roll code stays
-- ignorant of boosts, passes and players.
function RemoteRouter.luckMultiplier(profile: Types.Profile): number
	return BoostService.multiplier(profile, "Luck") * MonetizationService.passEffects(profile).luckMultiplier
end

function RemoteRouter.buildClientState(profile: Types.Profile, player: Player?)
	local equipped = SpiderService.getEquipped(profile)
	local luck = RemoteRouter.luckMultiplier(profile)

	-- Disclosed hatch odds for every sac, built from the same weight maths the
	-- roll uses. Sent with the profile so the odds panel is always populated
	-- BEFORE the player can reach a purchase button -- which is what the
	-- paid-random-items policy actually requires.
	local odds = {}
	for sacId in pairs(Config.EggSacs) do
		odds[sacId] = MonetizationService.hatchOdds(profile, sacId, luck)
	end

	return {
		profile = profile,
		derived = {
			maxSlots = SpiderService.maxSlots(profile),
			usedSlots = #profile.spiders,
			equippedUid = if equipped then equipped.uid else nil,
			earningsMultiplier = EconomyService.earningsMultiplier(profile),
			luckMultiplier = luck,
			passiveBugsPerMinute = EconomyService.passiveBugsPerMinute(profile),
			rebirthCost = ProgressionService.rebirthCost(profile),
			canRebirth = (ProgressionService.canRebirth(profile)),
			currentTierId = CombatService.currentTier(profile).id,
			unlockedTierIds = CombatService.unlockedTiers(profile),
			nextTowerFloor = math.min(profile.towerFloor + 1, Config.Tower.MaxFloor),
			persistent = DataService.isPersistent(),

			-- Phase 2
			boosts = BoostService.summary(profile),
			daily = RewardService.dailyStatus(profile),
			playtime = if player then RewardService.playtimeStatus(player) else nil,
			freeEgg = RewardService.freeEggStatus(profile),
			unusedCodes = CodeService.unusedCount(profile),
			hatchOdds = odds,
			-- Shipped with the profile rather than fetched by the Shop screen.
			-- The screen contract is "render what the server sent"; the moment
			-- a screen calls a remote from inside refresh() it can loop.
			shop = if player then MonetizationService.buildShop(player, profile) else nil,
		},
	}
end

-- Other server systems (e.g. SpiderDisplay) register here to react when a
-- player's state changes, instead of polling or being called directly from
-- inside gameplay code. Keeps RemoteRouter from having to know they exist.
local stateListeners: { (Player, Types.Profile) -> () } = {}

function RemoteRouter.onStateChanged(callback: (Player, Types.Profile) -> ())
	table.insert(stateListeners, callback)
end

function RemoteRouter.pushState(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	-- Small profiles, so we push the whole thing. If collections ever grow
	-- into the hundreds, switch this to a delta update.
	Net.event("ProfileUpdated"):FireClient(player, RemoteRouter.buildClientState(profile, player))

	-- Spawned so a slow listener can never stall the remote that triggered it.
	for _, callback in stateListeners do
		task.spawn(callback, player, profile)
	end
end

function RemoteRouter.notify(player: Player, message: string, kind: string?)
	Net.event("Notify"):FireClient(player, { message = message, kind = kind or "info" })
end

-- ==========================================================
-- ARGUMENT VALIDATION
-- ==========================================================

local MAX_STRING_LENGTH = 64

local function isCleanString(value: any): boolean
	return typeof(value) == "string" and #value > 0 and #value <= MAX_STRING_LENGTH
end

local function isCleanNumber(value: any): boolean
	-- value ~= value catches NaN, which slips past every other check.
	return typeof(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- ==========================================================
-- HANDLER WRAPPER
-- ==========================================================

-- Wraps a handler with the rate limit, the profile lookup, and the pcall,
-- so no individual handler has to remember any of it.
-- opts.silent -- this handler is a pure READ and must not broadcast a state
--                push. Without it a read that the client calls from its own
--                render path becomes an infinite loop: push -> re-render ->
--                read -> push. That is not hypothetical; GetShop did exactly
--                that and only stopped when the rate limiter caught it.
local function handler(limitKey: string, fn: (Player, Types.Profile, ...any) -> Types.Response, opts: { silent: boolean? }?)
	local silent = opts ~= nil and opts.silent == true
	return function(player: Player, ...): Types.Response
		if not allow(player, limitKey) then
			return { ok = false, err = "Slow down." }
		end

		local profile = DataService.get(player)
		if not profile then
			return { ok = false, err = "Your data is still loading. Try again in a moment." }
		end

		local ok, result = pcall(fn, player, profile, ...)

		if not ok then
			-- Log the real error server-side; tell the client nothing useful.
			warn(("[RemoteRouter] %s errored for %s: %s"):format(limitKey, player.Name, tostring(result)))
			return { ok = false, err = "Something went wrong. Try again." }
		end

		if typeof(result) ~= "table" then
			return { ok = false, err = "Something went wrong. Try again." }
		end

		if result.ok and not silent then
			RemoteRouter.pushState(player)
		end

		return result
	end
end

-- ==========================================================
-- HANDLERS
-- ==========================================================

local handlers: { [string]: (Player, ...any) -> any } = {}

handlers.GetProfile = handler("Default", function(player, profile)
	return { ok = true, state = RemoteRouter.buildClientState(profile, player) }
end, { silent = true })

handlers.Hatch = handler("Hatch", function(player, profile, sacId)
	if not isCleanString(sacId) or not Config.EggSacs[sacId] then
		return { ok = false, err = "Invalid sac." }
	end
	return SpiderService.hatch(profile, sacId, { luckMultiplier = RemoteRouter.luckMultiplier(profile) })
end)

handlers.StickFight = handler("Fight", function(player, profile, tierId)
	if tierId ~= nil and not isCleanString(tierId) then
		return { ok = false, err = "Invalid match tier." }
	end
	if not offCooldown(player, "StickFight", Config.Stick.Cooldown) then
		return { ok = false, err = "That fight is still going." }
	end
	return CombatService.stickFight(profile, tierId)
end)

handlers.TowerFight = handler("Fight", function(player, profile, floor)
	if floor ~= nil and not isCleanNumber(floor) then
		return { ok = false, err = "Invalid floor." }
	end
	if not offCooldown(player, "TowerFight", Config.Tower.Cooldown) then
		return { ok = false, err = "That fight is still going." }
	end
	return CombatService.towerFight(profile, floor)
end)

handlers.Fuse = handler("Fuse", function(player, profile, uidA, uidB)
	if not isCleanString(uidA) or not isCleanString(uidB) then
		return { ok = false, err = "Pick two spiders." }
	end
	return SpiderService.fuse(profile, uidA, uidB)
end)

handlers.Equip = handler("Default", function(player, profile, uid)
	if not isCleanString(uid) then
		return { ok = false, err = "Invalid spider." }
	end
	return SpiderService.equip(profile, uid)
end)

handlers.SellSpider = handler("Default", function(player, profile, uid)
	if not isCleanString(uid) then
		return { ok = false, err = "Invalid spider." }
	end
	return SpiderService.sell(profile, uid)
end)

handlers.Rebirth = handler("Rebirth", function(player, profile)
	return ProgressionService.rebirth(profile)
end)

-- ---- Phase 2: retention ----

handlers.ClaimDaily = handler("Reward", function(player, profile)
	return RewardService.claimDaily(profile)
end)

handlers.ClaimPlaytime = handler("Reward", function(player, profile, index)
	if not isCleanNumber(index) then
		return { ok = false, err = "Invalid chest." }
	end
	return RewardService.claimPlaytime(player, profile, math.floor(index))
end)

handlers.ClaimFreeEgg = handler("Hatch", function(player, profile)
	return RewardService.claimFreeEgg(profile)
end)

handlers.RedeemCode = handler("Code", function(player, profile, code)
	if not isCleanString(code) then
		return { ok = false, err = "Enter a code." }
	end
	return CodeService.redeem(profile, code)
end)

-- ---- Phase 2: monetization ----

handlers.GetShop = handler("Default", function(player, profile)
	return { ok = true, shop = MonetizationService.buildShop(player, profile) }
end, { silent = true })

handlers.PromptPurchase = handler("Purchase", function(player, profile, kind, id)
	if not isCleanString(kind) or not isCleanString(id) then
		return { ok = false, err = "Invalid purchase." }
	end
	return MonetizationService.prompt(player, profile, kind, id)
end)

-- ==========================================================
-- WIRING
-- ==========================================================

function RemoteRouter.init()
	for _, name in Net.Functions do
		local fn = handlers[name]
		if not fn then
			warn(("[RemoteRouter] No handler implemented for '%s'. Clients calling it will get an error."):format(name))
			continue
		end
		Net.func(name).OnServerInvoke = fn
	end

	Players.PlayerRemoving:Connect(function(player)
		clearPlayer(player.UserId)
	end)
end

return RemoteRouter
