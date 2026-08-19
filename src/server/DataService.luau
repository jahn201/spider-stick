--!strict
--[[
	DataService
	-----------
	Owns every player's saved profile. Nothing else in the game is allowed to
	touch DataStoreService directly -- it all goes through here.

	What this handles that a naive GetAsync/SetAsync does NOT:

	  1. SESSION LOCKING. If the same player is somehow live on two servers,
	     the second server refuses to load rather than letting both write.
	     This is what stops item/currency duplication exploits.
	  2. RETRIES. DataStore calls fail. Regularly. Retrying is not optional.
	  3. RECONCILE. Old saves missing new fields get them filled in, so adding
	     a field to Types.Profile never breaks an existing player.
	  4. STUDIO FALLBACK. If "Enable Studio Access to API Services" is off,
	     the game still runs on in-memory profiles instead of erroring out.
	     Look for the warning in the output -- your progress will NOT save
	     until you turn that setting on (Game Settings > Security).
	  5. BindToClose. Saves everyone when the server shuts down.

	PUBLIC API
		DataService.init()
		DataService.load(player)          -- yields
		DataService.get(player)           -- Profile? (nil if not loaded yet)
		DataService.waitFor(player, t)    -- yields until loaded or timeout
		DataService.saveNow(player)       -- yields
		DataService.release(player)       -- save + drop lock, on leave
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = {}

local profiles: { [number]: Types.Profile } = {}
local store: DataStore? = nil
local dataStoreAvailable = false
local warnedAboutStudio = false

-- Identifies THIS server, so we can tell our own session lock from someone else's.
local JOB_ID = if game.JobId ~= "" then game.JobId else ("studio-" .. HttpService:GenerateGUID(false))

local function keyFor(userId: number): string
	return "player_" .. tostring(userId)
end

-- ==========================================================
-- DEFAULTS + MIGRATION
-- ==========================================================

local function defaultProfile(): Types.Profile
	return {
		dataVersion = Config.Game.DataVersion,
		cash = Config.Currency.Cash.StartingAmount,
		bugs = Config.Currency.Bugs.StartingAmount,
		spiders = {},
		equippedUid = nil,
		stickWins = 0,
		stickLosses = 0,
		towerFloor = 0,
		rebirths = 0,
		lifetimeCash = 0,
		hatchCount = 0,
		lastSeen = os.time(),

		-- Phase 2: retention
		boosts = {},
		dailyStreak = 0,
		dailyLastClaim = 0,
		freeEggStored = 0,
		freeEggLastTick = os.time(),
		codesRedeemed = {},

		-- Phase 2: monetization
		ownedPasses = {},
	}
end

DataService.defaultProfile = defaultProfile

-- Fills in any field a saved profile is missing. This is why you can add a
-- new field to Types.Profile without writing a migration script.
local function reconcile(saved: any): Types.Profile
	local template = defaultProfile()
	if typeof(saved) ~= "table" then
		return template
	end

	for key, value in template do
		if saved[key] == nil then
			saved[key] = value
		end
	end

	-- Type-guard the fields most likely to be corrupt or hand-edited.
	if typeof(saved.spiders) ~= "table" then
		saved.spiders = {}
	end
	for _, numericField in { "cash", "bugs", "stickWins", "stickLosses", "towerFloor", "rebirths", "lifetimeCash", "hatchCount", "dailyStreak", "dailyLastClaim", "freeEggStored", "freeEggLastTick" } do
		if typeof(saved[numericField]) ~= "number" or saved[numericField] ~= saved[numericField] then
			saved[numericField] = template[numericField]
		end
	end

	-- Phase 2 maps. A corrupt or hand-edited entry here would otherwise
	-- surface as "attempt to index a number" deep inside BoostService.
	for _, mapField in { "boosts", "codesRedeemed", "ownedPasses" } do
		if typeof(saved[mapField]) ~= "table" then
			saved[mapField] = {}
		end
	end

	-- Boost expiries are absolute unix stamps. Anything non-numeric, or so
	-- far in the future it could only be tampering, gets dropped rather than
	-- trusted -- a bad stamp here is a permanent x2 for that account.
	local maxSaneExpiry = os.time() + Config.BoostMaxSeconds + 60
	for kind, expiry in pairs(saved.boosts) do
		if typeof(expiry) ~= "number" or expiry ~= expiry or expiry > maxSaneExpiry then
			saved.boosts[kind] = nil
		end
	end

	-- Free eggs cannot exceed the cap even if an old save says otherwise
	-- (for example after the cap is lowered in a balance patch).
	if saved.freeEggStored > Config.Rewards.FreeEgg.MaxStored then
		saved.freeEggStored = Config.Rewards.FreeEgg.MaxStored
	end

	-- The session lock is storage bookkeeping, not player data. Strip it so it
	-- never leaks to the client or gets treated as a real profile field.
	saved.__lock = nil

	saved.dataVersion = Config.Game.DataVersion
	return saved
end

-- ==========================================================
-- INIT
-- ==========================================================

function DataService.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.Data.StoreName)
	end)

	if not ok or not result then
		dataStoreAvailable = false
		warn("[DataService] Could not get DataStore. Running in MEMORY-ONLY mode -- progress will not save.")
		return
	end

	store = result

	-- Probe with a real call. GetDataStore succeeds even when API access is
	-- disabled; only an actual request tells us the truth.
	local probeOk = pcall(function()
		(result :: DataStore):GetAsync("__probe")
	end)

	dataStoreAvailable = probeOk
	if not probeOk then
		store = nil
		warnedAboutStudio = true
		warn("[DataService] DataStores are unreachable. If you are in Studio, enable")
		warn("[DataService]   Home > Game Settings > Security > Enable Studio Access to API Services")
		warn("[DataService] Until then the game runs fine but NOTHING SAVES.")
	end
end

-- ==========================================================
-- LOAD
-- ==========================================================

-- Claims the session lock and returns the stored profile.
-- Returns nil if another live server currently holds this player.
local function acquireAndLoad(userId: number): Types.Profile?
	if not store then
		return reconcile(nil)
	end

	local key = keyFor(userId)

	for attempt = 1, Config.Data.MaxSaveRetries do
		local ok, result = pcall(function()
			return (store :: DataStore):UpdateAsync(key, function(old)
				local data = old or defaultProfile()
				local lock = (data :: any).__lock

				local lockIsForeign = lock ~= nil
					and lock.jobId ~= JOB_ID
					and (os.time() - (lock.at or 0)) < Config.Data.SessionLockTimeout

				if lockIsForeign then
					-- Returning nil aborts the write; we retry, and if the other
					-- server really is gone the lock ages out of the timeout.
					return nil
				end

				;(data :: any).__lock = { jobId = JOB_ID, at = os.time() }
				return data
			end)
		end)

		if ok and result ~= nil then
			return reconcile(result)
		end

		if attempt < Config.Data.MaxSaveRetries then
			task.wait(Config.Data.RetryDelay)
		end
	end

	return nil
end

-- Yields. Loads the player's profile into memory.
function DataService.load(player: Player): Types.Profile
	local userId = player.UserId

	if profiles[userId] then
		return profiles[userId]
	end

	local loaded = acquireAndLoad(userId)

	if not loaded then
		-- Could not claim the session. Kicking is the correct call here:
		-- letting them play on an unsaveable profile loses their progress
		-- AND risks duplication if the other session writes later.
		warn(("[DataService] Could not claim session for %s (%d)."):format(player.Name, userId))
		player:Kick("Your data is still saving from another session. Please rejoin in a few seconds.")
		return defaultProfile()
	end

	profiles[userId] = loaded
	return loaded
end

-- ==========================================================
-- ACCESS
-- ==========================================================

function DataService.get(player: Player): Types.Profile?
	return profiles[player.UserId]
end

-- Yields until the profile exists or the timeout elapses.
function DataService.waitFor(player: Player, timeout: number?): Types.Profile?
	local deadline = os.clock() + (timeout or 10)
	while os.clock() < deadline do
		local profile = profiles[player.UserId]
		if profile then
			return profile
		end
		if not player.Parent then
			return nil
		end
		task.wait(0.1)
	end
	return nil
end

-- ==========================================================
-- SAVE
-- ==========================================================

local function writeProfile(userId: number, profile: Types.Profile, releaseLock: boolean): boolean
	if not store then
		return false
	end

	local key = keyFor(userId)

	for attempt = 1, Config.Data.MaxSaveRetries do
		local ok = pcall(function()
			(store :: DataStore):UpdateAsync(key, function(old)
				-- Shallow copy so we never stamp __lock onto the live profile.
				local payload = {}
				for k, v in profile :: any do
					payload[k] = v
				end
				payload.__lock = if releaseLock then nil else { jobId = JOB_ID, at = os.time() }
				return payload
			end)
		end)

		if ok then
			return true
		end

		if attempt < Config.Data.MaxSaveRetries then
			task.wait(Config.Data.RetryDelay)
		end
	end

	warn(("[DataService] FAILED to save profile for userId %d after %d attempts."):format(userId, Config.Data.MaxSaveRetries))
	return false
end

-- Yields.
function DataService.saveNow(player: Player): boolean
	local profile = profiles[player.UserId]
	if not profile then
		return false
	end
	profile.lastSeen = os.time()
	return writeProfile(player.UserId, profile, false)
end

-- Yields. Final save on leave, then drops the session lock.
function DataService.release(player: Player)
	local userId = player.UserId
	local profile = profiles[userId]
	if not profile then
		return
	end

	profile.lastSeen = os.time()
	writeProfile(userId, profile, true)
	profiles[userId] = nil
end

-- ==========================================================
-- AUTOSAVE + SHUTDOWN
-- ==========================================================

function DataService.startAutosave()
	task.spawn(function()
		while true do
			task.wait(Config.Data.AutosaveInterval)
			for _, player in Players:GetPlayers() do
				if profiles[player.UserId] then
					-- Spawn each save so one slow request doesn't stall the rest.
					task.spawn(DataService.saveNow, player)
				end
			end
		end
	end)

	game:BindToClose(function()
		local players = Players:GetPlayers()
		if #players == 0 then
			return
		end

		local remaining = #players
		for _, player in players do
			task.spawn(function()
				DataService.release(player)
				remaining -= 1
			end)
		end

		-- Roblox gives us ~30s on shutdown. Wait, but never forever.
		local deadline = os.clock() + 20
		while remaining > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

function DataService.isPersistent(): boolean
	return dataStoreAvailable
end

return DataService
