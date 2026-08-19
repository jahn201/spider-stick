--!strict
--[[
	Types
	-----
	Shared Luau type definitions. Requiring this module gives you autocomplete
	and catches typos at edit time instead of at 2am during a playtest.

	Usage in another module:
		local Types = require(ReplicatedStorage.Shared.Types)
		local function doThing(spider: Types.Spider) ... end
]]

local Types = {}

-- The three combat stats every spider has.
export type SpiderStats = {
	power: number,
	guard: number,
	speed: number,
}

-- One spider the player owns.
export type Spider = {
	uid: string,          -- unique id, stable across sessions
	species: string,      -- key into Config.Species
	rarity: string,       -- key into Config.Rarities
	stats: SpiderStats,
	mutated: boolean,     -- came out of a lucky fusion; big stat bonus
	fusionLevel: number,  -- how many fusions deep this spider is
}

-- Everything we persist about a player. This IS the save format --
-- adding a field here means bumping Config.Game.DataVersion.
export type Profile = {
	dataVersion: number,

	-- currency
	cash: number,
	bugs: number,

	-- collection
	spiders: { Spider },
	equippedUid: string?,

	-- progression
	stickWins: number,
	stickLosses: number,
	towerFloor: number,   -- highest floor CLEARED (0 = none yet)
	rebirths: number,

	-- stats / bookkeeping
	lifetimeCash: number,
	hatchCount: number,
	lastSeen: number,     -- unix time, used for offline earnings

	-- ---- Phase 2: retention ----
	-- Boost kind -> ABSOLUTE unix expiry time. Never "seconds remaining":
	-- a remaining-time counter drifts across disconnects and is trivial to
	-- exploit. A stamp is just a comparison against os.time().
	boosts: { [string]: number },

	-- Daily login streak. dailyLastClaim is unix time of the last claim.
	dailyStreak: number,
	dailyLastClaim: number,

	-- Free egg timer. freeEggStored is how many are banked (capped);
	-- freeEggLastTick is when the timer last advanced.
	freeEggStored: number,
	freeEggLastTick: number,

    -- Codes already used by this player, so none can be redeemed twice.
	codesRedeemed: { [string]: boolean },

	-- ---- Phase 2: monetization ----
	-- Cache of gamepasses this player owns. Re-verified against Roblox on
	-- every join; the cache exists so a MarketplaceService outage degrades
	-- to "you keep what you had" instead of "your purchase vanished".
	ownedPasses: { [string]: boolean },
}

-- One row of the in-server leaderboard.
export type LeaderRow = {
	userId: number,
	name: string,
	cash: number,
	bugsRate: number,
	rebirths: number,
	towerFloor: number,
}

-- A single rarity's disclosed hatch odds, for the paid-random-items panel.
export type OddsRow = {
	rarity: string,
	percent: number,
}

-- What a battle resolver hands back.
export type BattleResult = {
	won: boolean,
	playerScore: number,
	opponentScore: number,
	opponentName: string,
	payout: number,
	crit: boolean,
}

-- Standard shape every remote handler returns, so the client can always
-- check .ok before reading anything else.
export type Response = {
	ok: boolean,
	err: string?,
	[string]: any,
}

return Types
