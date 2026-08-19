--!strict
--[[
	Bootstrap
	---------
	The single entry point for the server. This is the ONLY Script in the
	project -- everything else is a ModuleScript that does nothing until this
	file asks it to.

	Why one entry point: startup order stops being luck. Remotes exist before
	any handler is attached, profiles load before any remote can be answered,
	and you can read the whole boot sequence top to bottom in one screen.

	Adding a new system? Require it below and call its init() in order. Do not
	add another loose Script.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local SpiderService = require(script.Parent.SpiderService)
local RemoteRouter = require(script.Parent.RemoteRouter)
local WorldService = require(script.Parent.WorldService)
local SpiderDisplay = require(script.Parent.SpiderDisplay)
local BoostService = require(script.Parent.BoostService)
local RewardService = require(script.Parent.RewardService)
local MonetizationService = require(script.Parent.MonetizationService)
local LeaderboardService = require(script.Parent.LeaderboardService)

-- How often online players receive their passive Bug income.
local ONLINE_TICK_SECONDS = 60

-- ==========================================================
-- BOOT
-- ==========================================================

print(("[%s] server starting..."):format(Config.Game.Name))

-- 1. Remotes must exist before anything tries to bind to them.
Net.build()

-- 2. Data layer. Probes whether DataStores are reachable and warns if not.
DataService.init()

-- 3. Remote handlers.
RemoteRouter.init()

-- 4. World zones -> UI screens. Must come after Net.build().
WorldService.init()

-- 5. Equipped spider follows the player around. Must come after
--    RemoteRouter.init(), because it subscribes to state changes.
SpiderDisplay.init()

-- 6. Retention: playtime session tracking + cleanup on leave.
RewardService.init()

-- 7. Monetization. Binds ProcessReceipt, which MUST be bound exactly once
--    per server -- a second binding silently replaces the first and every
--    in-flight purchase is lost.
MonetizationService.init({
	DataService = DataService,
	EconomyService = EconomyService,
	onGranted = function(player)
		RemoteRouter.pushState(player)
	end,
})

-- 8. In-server leaderboard broadcast loop.
LeaderboardService.init({ DataService = DataService })

-- 9. Autosave loop + shutdown save.
DataService.startAutosave()

-- ==========================================================
-- PLAYER LIFECYCLE
-- ==========================================================

local function onPlayerAdded(player: Player)
	-- Yields. May kick the player if their session is locked elsewhere.
	local profile = DataService.load(player)

	-- They may have left (or been kicked) while the DataStore call was in flight.
	if not player.Parent then
		return
	end

	-- Brand new player: hand them a free spider so they can fight immediately.
	-- Making someone spend their starting Cash before they've seen a single
	-- fight is the fastest way to lose them in the first 30 seconds.
	if #profile.spiders == 0 and profile.hatchCount == 0 then
		local starter = SpiderService.createSpider("Common", "HouseSpider")
		table.insert(profile.spiders, starter)
		profile.equippedUid = starter.uid
	end

	-- Drop boosts that expired while they were offline, so the HUD never
	-- shows a live boost that does nothing.
	BoostService.prune(profile)

	-- Advance the free-egg timer for the time they were away, and start the
	-- playtime chest clock for this session.
	RewardService.tickFreeEggs(profile)
	RewardService.startSession(player)

	-- Ask Roblox what passes they own. Yields; safe here because we are
	-- already inside a spawned per-player thread.
	MonetizationService.refreshPasses(player, profile)

	-- Pay out time spent away.
	local offlineBugs, secondsAway = EconomyService.claimOffline(profile)

	RemoteRouter.pushState(player)

	if offlineBugs > 0 then
		local minutes = math.floor(secondsAway / 60)
		RemoteRouter.notify(
			player,
			("Welcome back! Your spiders caught %d bugs while you were away (%d min)."):format(offlineBugs, minutes),
			"success"
		)
	end

	if not DataService.isPersistent() then
		RemoteRouter.notify(player, "TEST MODE: progress will not save (API Services disabled).", "warn")
	end
end

Players.PlayerAdded:Connect(function(player)
	-- task.spawn so one slow DataStore load never blocks another player joining.
	task.spawn(onPlayerAdded, player)
end)

-- In Studio the local player can exist before this script runs, so catch
-- anyone already present. Without this, solo playtests silently do nothing.
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
	DataService.release(player)
end)

-- ==========================================================
-- FREE EGG TICK
-- ==========================================================
-- The free-egg timer is resolved from wall-clock stamps, so it does not
-- strictly need a loop -- but without one the HUD countdown only refreshes
-- when the player happens to do something else, which reads as frozen.

task.spawn(function()
	while true do
		task.wait(Config.Rewards.FreeEgg.IntervalSeconds)
		for _, player in Players:GetPlayers() do
			local profile = DataService.get(player)
			if profile then
				local before = profile.freeEggStored or 0
				RewardService.tickFreeEggs(profile)
				if (profile.freeEggStored or 0) ~= before then
					RemoteRouter.pushState(player)
				end
			end
		end
	end
end)

-- ==========================================================
-- PASSIVE INCOME TICK
-- ==========================================================
-- Spiders hunt while you're playing too, not just while you're away.
-- Without this, logging off would literally be more profitable than playing.

task.spawn(function()
	while true do
		task.wait(ONLINE_TICK_SECONDS)
		for _, player in Players:GetPlayers() do
			local profile = DataService.get(player)
			if profile then
				local gained = EconomyService.tickOnline(profile, ONLINE_TICK_SECONDS)
				if gained > 0 then
					RemoteRouter.pushState(player)
				end
			end
		end
	end
end)

print(("[%s] server ready. Saving: %s"):format(
	Config.Game.Name,
	if DataService.isPersistent() then "ENABLED" else "DISABLED (memory only)"
))
