--!strict
--[[
	BoostService
	------------
	Timed multipliers (Luck, Cash). Every other system asks this module
	"is this boost active, and what is the multiplier" -- nobody reads
	profile.boosts directly.

	DESIGN NOTE -- why expiry stamps, not countdowns.
	A boost is stored as an ABSOLUTE unix time when it ends. The obvious
	alternative -- storing "1800 seconds remaining" and decrementing it --
	breaks in three ways we would only find in production:
	  1. It keeps ticking (or stops ticking) while the player is offline,
	     depending on which bug you wrote.
	  2. A server crash between decrement and save silently refunds time.
	  3. It has to be written on a timer, which means a DataStore write
	     budget problem at scale.
	A stamp is written once and compared for free.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local BoostService = {}

-- Is this a boost kind we actually know about? Guards against a typo in a
-- code table or a reward ladder granting a boost that silently does nothing.
function BoostService.isValidKind(kind: string): boolean
	return Config.Boosts[kind] ~= nil
end

-- Seconds left on a boost, 0 if inactive.
function BoostService.remaining(profile: Types.Profile, kind: string): number
	local expiry = profile.boosts and profile.boosts[kind]
	if not expiry then
		return 0
	end
	return math.max(0, expiry - os.time())
end

function BoostService.isActive(profile: Types.Profile, kind: string): boolean
	return BoostService.remaining(profile, kind) > 0
end

-- The multiplier to apply right now. Always returns 1.0 when inactive, so
-- callers can multiply unconditionally instead of branching.
function BoostService.multiplier(profile: Types.Profile, kind: string): number
	local def = Config.Boosts[kind]
	if not def then
		return 1.0
	end
	if not BoostService.isActive(profile, kind) then
		return 1.0
	end
	return def.multiplier
end

-- Adds time to a boost, stacking onto any time already remaining.
-- Capped at Config.BoostMaxSeconds so a player holding forty codes cannot
-- walk in with a twelve-hour x2 and make every balance number meaningless.
function BoostService.grant(profile: Types.Profile, kind: string, seconds: number): boolean
	if not BoostService.isValidKind(kind) then
		warn(("[BoostService] refused unknown boost kind '%s'"):format(tostring(kind)))
		return false
	end
	if type(seconds) ~= "number" or seconds ~= seconds or seconds <= 0 then
		return false
	end

	profile.boosts = profile.boosts or {}

	local now = os.time()
	local current = math.max(profile.boosts[kind] or now, now)
	local newExpiry = current + seconds

	local cap = now + Config.BoostMaxSeconds
	if newExpiry > cap then
		newExpiry = cap
	end

	profile.boosts[kind] = newExpiry
	return true
end

-- Drops expired entries so the saved profile does not accumulate a graveyard
-- of dead boost keys over months of play.
function BoostService.prune(profile: Types.Profile)
	if not profile.boosts then
		profile.boosts = {}
		return
	end
	local now = os.time()
	for kind, expiry in pairs(profile.boosts) do
		if type(expiry) ~= "number" or expiry <= now then
			profile.boosts[kind] = nil
		end
	end
end

-- Client-facing summary: { { kind, displayName, secondsLeft, multiplier } }
function BoostService.summary(profile: Types.Profile): { any }
	local out = {}
	for kind, def in pairs(Config.Boosts) do
		local left = BoostService.remaining(profile, kind)
		table.insert(out, {
			kind = kind,
			displayName = def.displayName,
			icon = def.icon,
			secondsLeft = left,
			multiplier = def.multiplier,
			active = left > 0,
		})
	end
	table.sort(out, function(a, b)
		return a.kind < b.kind
	end)
	return out
end

return BoostService
