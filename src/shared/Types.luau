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
	pesos: number,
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
	lifetimePesos: number,
	hatchCount: number,
	lastSeen: number,     -- unix time, used for offline earnings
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
