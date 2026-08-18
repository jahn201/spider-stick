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
function RemoteRouter.buildClientState(profile: Types.Profile)
	local equipped = SpiderService.getEquipped(profile)

	return {
		profile = profile,
		derived = {
			maxSlots = SpiderService.maxSlots(profile),
			usedSlots = #profile.spiders,
			equippedUid = if equipped then equipped.uid else nil,
			earningsMultiplier = EconomyService.rebirthMultiplier(profile),
			passiveBugsPerMinute = EconomyService.passiveBugsPerMinute(profile),
			rebirthCost = ProgressionService.rebirthCost(profile),
			canRebirth = (ProgressionService.canRebirth(profile)),
			currentTierId = CombatService.currentTier(profile).id,
			unlockedTierIds = CombatService.unlockedTiers(profile),
			nextTowerFloor = math.min(profile.towerFloor + 1, Config.Tower.MaxFloor),
			persistent = DataService.isPersistent(),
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
	Net.event("ProfileUpdated"):FireClient(player, RemoteRouter.buildClientState(profile))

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
local function handler(limitKey: string, fn: (Player, Types.Profile, ...any) -> Types.Response)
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

		if result.ok then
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
	return { ok = true, state = RemoteRouter.buildClientState(profile) }
end)

handlers.Hatch = handler("Hatch", function(player, profile, sacId)
	if not isCleanString(sacId) then
		return { ok = false, err = "Invalid sac." }
	end
	return SpiderService.hatch(profile, sacId)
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
