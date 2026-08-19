--!strict
--[[
	RewardService
	-------------
	The three retention loops: daily login streak, playtime chest, and the
	free egg timer.

	Each answers a different question:
	  Daily     -- "why come back tomorrow"
	  Playtime  -- "why stay in this session another ten minutes"
	  Free egg  -- "why come back this afternoon"

	All three are resolved SERVER-SIDE against os.time(). The client is only
	ever told how many seconds are left so it can render a countdown; it
	never decides whether something is claimable.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local BoostService = require(script.Parent.BoostService)
local EconomyService = require(script.Parent.EconomyService)
local SpiderService = require(script.Parent.SpiderService)

local RewardService = {}

-- Playtime is deliberately SESSION state, not profile state: the chest
-- rewards staying in this session, not owning the account for a long time.
-- Persisting it would let a player claim the 90-minute chest across thirty
-- three-minute visits, which is the opposite of the behaviour we want.
type Session = {
	joinedAt: number,
	claimed: { [number]: boolean }, -- ladder index -> claimed
}
local sessions: { [number]: Session } = {}

-- ==========================================================
-- SHARED GRANT
-- ==========================================================

-- Applies one ladder/code entry. Returns a human-readable summary so the
-- toast text is generated in exactly one place.
local function grant(profile: Types.Profile, reward): string
	local parts = {}

	if reward.cash and reward.cash > 0 then
		-- Reward payouts DO respect the rebirth multiplier -- they are
		-- earnings, and a rebirthed player should feel their multiplier
		-- everywhere, not only on fights.
		local paid = EconomyService.award(profile, "Cash", reward.cash, true)
		table.insert(parts, ("$%d"):format(paid))
	end

	if reward.bugs and reward.bugs > 0 then
		local paid = EconomyService.award(profile, "Bugs", reward.bugs, true)
		table.insert(parts, ("%d Bugs"):format(paid))
	end

	if reward.boost then
		if BoostService.grant(profile, reward.boost.kind, reward.boost.seconds) then
			local def = Config.Boosts[reward.boost.kind]
			table.insert(parts, ("%s for %d min"):format(def.displayName, math.floor(reward.boost.seconds / 60)))
		end
	end

	return #parts > 0 and table.concat(parts, " + ") or "nothing"
end

RewardService.grant = grant

-- ==========================================================
-- DAILY STREAK
-- ==========================================================

-- Which ladder entry a given streak number maps to. Streaks past the end of
-- the ladder wrap back around, so day 8 pays day 1 again rather than erroring
-- or paying the day-7 jackpot forever.
local function dailyEntryForStreak(streak: number)
	local ladder = Config.Rewards.Daily.Ladder
	local index = ((streak - 1) % #ladder) + 1
	return ladder[index], index
end

function RewardService.dailyStatus(profile: Types.Profile)
	local cfg = Config.Rewards.Daily
	local now = os.time()
	local last = profile.dailyLastClaim or 0
	local elapsed = now - last

	local streak = profile.dailyStreak or 0
	-- Missed the window entirely: the streak is dead.
	if last > 0 and elapsed > cfg.GraceSeconds then
		streak = 0
	end

	local claimable = last == 0 or elapsed >= cfg.CooldownSeconds
	local nextEntry = dailyEntryForStreak(streak + 1)

	return {
		claimable = claimable,
		secondsLeft = claimable and 0 or math.max(0, cfg.CooldownSeconds - elapsed),
		streak = streak,
		nextDay = nextEntry.day,
		nextCash = nextEntry.cash,
		nextBugs = nextEntry.bugs,
		ladderLength = #cfg.Ladder,
	}
end

function RewardService.claimDaily(profile: Types.Profile): Types.Response
	local status = RewardService.dailyStatus(profile)
	if not status.claimable then
		local hours = math.floor(status.secondsLeft / 3600)
		local mins = math.floor((status.secondsLeft % 3600) / 60)
		return { ok = false, err = ("Next daily in %dh %dm."):format(hours, mins) }
	end

	local newStreak = status.streak + 1
	local entry = dailyEntryForStreak(newStreak)

	local summary = grant(profile, entry)
	profile.dailyStreak = newStreak
	profile.dailyLastClaim = os.time()

	return { ok = true, summary = summary, day = entry.day, streak = newStreak }
end

-- ==========================================================
-- PLAYTIME CHEST
-- ==========================================================

function RewardService.startSession(player: Player)
	sessions[player.UserId] = { joinedAt = os.time(), claimed = {} }
end

function RewardService.endSession(player: Player)
	sessions[player.UserId] = nil
end

function RewardService.playtimeStatus(player: Player)
	local session = sessions[player.UserId]
	local elapsed = session and (os.time() - session.joinedAt) or 0
	local ladder = Config.Rewards.Playtime.Ladder

	local entries = {}
	local nextClaimableIndex: number? = nil

	for index, entry in ipairs(ladder) do
		local needed = entry.minutes * 60
		local claimed = session ~= nil and session.claimed[index] == true
		local reached = elapsed >= needed
		table.insert(entries, {
			index = index,
			minutes = entry.minutes,
			cash = entry.cash,
			bugs = entry.bugs,
			claimed = claimed,
			claimable = reached and not claimed,
			secondsLeft = math.max(0, needed - elapsed),
		})
		if reached and not claimed and not nextClaimableIndex then
			nextClaimableIndex = index
		end
	end

	return {
		sessionSeconds = elapsed,
		entries = entries,
		anyClaimable = nextClaimableIndex ~= nil,
	}
end

function RewardService.claimPlaytime(player: Player, profile: Types.Profile, index: number): Types.Response
	local session = sessions[player.UserId]
	if not session then
		return { ok = false, err = "Session not started." }
	end

	local ladder = Config.Rewards.Playtime.Ladder
	local entry = ladder[index]
	if not entry then
		return { ok = false, err = "No such chest." }
	end
	if session.claimed[index] then
		return { ok = false, err = "Already claimed this session." }
	end

	local elapsed = os.time() - session.joinedAt
	if elapsed < entry.minutes * 60 then
		local left = entry.minutes * 60 - elapsed
		return { ok = false, err = ("%d min %d sec to go."):format(math.floor(left / 60), left % 60) }
	end

	session.claimed[index] = true
	local summary = grant(profile, entry)
	return { ok = true, summary = summary, minutes = entry.minutes }
end

-- ==========================================================
-- FREE EGG TIMER
-- ==========================================================

-- Advances the banked-egg count based on wall clock, and returns the
-- current state. Called before any read so the number is never stale.
--
-- The cap matters more than the interval: once storage is full the timer
-- visibly stops, which is the thing that pulls a player back at lunchtime.
function RewardService.tickFreeEggs(profile: Types.Profile)
	local cfg = Config.Rewards.FreeEgg
	local now = os.time()

	profile.freeEggStored = profile.freeEggStored or 0
	if not profile.freeEggLastTick or profile.freeEggLastTick <= 0 then
		profile.freeEggLastTick = now
	end

	if profile.freeEggStored >= cfg.MaxStored then
		-- Full: hold the clock still so they do not bank invisible progress.
		profile.freeEggLastTick = now
		return
	end

	local elapsed = now - profile.freeEggLastTick
	if elapsed < cfg.IntervalSeconds then
		return
	end

	local earned = math.floor(elapsed / cfg.IntervalSeconds)
	local room = cfg.MaxStored - profile.freeEggStored
	local granted = math.min(earned, room)

	profile.freeEggStored += granted
	profile.freeEggLastTick += granted * cfg.IntervalSeconds

	-- If they hit the cap, re-anchor so the leftover partial interval is
	-- not banked against a future claim.
	if profile.freeEggStored >= cfg.MaxStored then
		profile.freeEggLastTick = now
	end
end

function RewardService.freeEggStatus(profile: Types.Profile)
	RewardService.tickFreeEggs(profile)
	local cfg = Config.Rewards.FreeEgg
	local sinceTick = os.time() - (profile.freeEggLastTick or os.time())
	local full = profile.freeEggStored >= cfg.MaxStored

	return {
		stored = profile.freeEggStored,
		max = cfg.MaxStored,
		full = full,
		secondsLeft = full and 0 or math.max(0, cfg.IntervalSeconds - sinceTick),
		intervalSeconds = cfg.IntervalSeconds,
	}
end

function RewardService.claimFreeEgg(profile: Types.Profile): Types.Response
	RewardService.tickFreeEggs(profile)

	if (profile.freeEggStored or 0) <= 0 then
		return { ok = false, err = "No free eggs stored yet." }
	end
	if SpiderService.isFull(profile) then
		return { ok = false, err = "Your web is full. Sell or fuse a spider first." }
	end

	local cfg = Config.Rewards.FreeEgg
	-- Free eggs bypass the cash cost but go through the same roll, so
	-- disclosed odds stay truthful for the free path too.
	local response = SpiderService.hatch(profile, cfg.SacId, true)
	if not response.ok then
		return response
	end

	profile.freeEggStored -= 1
	-- Restart the timer from now if they were sitting at the cap.
	profile.freeEggLastTick = math.max(profile.freeEggLastTick or os.time(), os.time() - cfg.IntervalSeconds + 1)

	return response
end

function RewardService.init()
	Players.PlayerRemoving:Connect(function(player)
		RewardService.endSession(player)
	end)
end

return RewardService
