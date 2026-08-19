--!strict
--[[
	Config
	------
	EVERY tunable number in the game lives in this one file.

	If you want to change balance -- payouts, hatch odds, costs, tower
	difficulty -- you change it HERE and nowhere else. No gameplay logic
	in this file, only data. That means a non-programmer on the team can
	safely tune the game without touching any of the systems.

	Shared between server and client (the client needs prices and names to
	display them), but remember: the CLIENT IS NEVER TRUSTED. The server
	re-reads this same config when it validates anything.
]]

local Config = {}

-- ==========================================================
-- GENERAL
-- ==========================================================

Config.Game = {
	Name = "Spider Stick",
	-- Bump this when you make a breaking change to the save format.
	-- DataService uses it to migrate or reset old profiles.
	DataVersion = 1,
}

-- ==========================================================
-- CURRENCY
-- ==========================================================

Config.Currency = {
	-- Primary currency, earned by winning fights on the Stick.
	Cash = {
		DisplayName = "Cash",
		ShortName = "$",
		StartingAmount = 250,
	},
	-- Secondary currency, spent on feeding/upgrading spiders.
	Bugs = {
		DisplayName = "Bugs",
		ShortName = "🐛",
		StartingAmount = 10,
	},
}

-- ==========================================================
-- RARITY TIERS
-- ==========================================================
-- 'weight' controls hatch odds (higher = more common).
-- 'statMultiplier' scales every stat a spider of this tier rolls.
-- 'order' is used for sorting and for fusion tier-up logic.

Config.Rarities = {
	Common    = { order = 1, weight = 1000, statMultiplier = 1.00, color = Color3.fromRGB(170, 170, 170) },
	Uncommon  = { order = 2, weight = 400,  statMultiplier = 1.45, color = Color3.fromRGB(105, 200, 120) },
	Rare      = { order = 3, weight = 130,  statMultiplier = 2.20, color = Color3.fromRGB(85, 150, 235) },
	Epic      = { order = 4, weight = 35,   statMultiplier = 3.60, color = Color3.fromRGB(170, 110, 230) },
	Legendary = { order = 5, weight = 8,    statMultiplier = 6.50, color = Color3.fromRGB(240, 180, 70) },
	Mythic    = { order = 6, weight = 1,    statMultiplier = 12.00, color = Color3.fromRGB(240, 90, 90) },
}

-- Ordered list of rarity ids, weakest to strongest. Built once at require time
-- so fusion / tier-up code can walk the ladder without re-sorting.
Config.RarityOrder = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }

-- ==========================================================
-- SPIDER SPECIES
-- ==========================================================
-- Each species has BASE stats. Final stats = base * rarity multiplier * roll variance.
--
--   Power -> how hard it hits
--   Guard -> how much it survives
--   Speed -> initiative; also raises crit chance in CombatService
--
-- 'passiveBugs' is how many Bugs this spider generates per minute, including
-- while the player is offline (see EconomyService).

Config.Species = {
	-- ---- Common ----
	HouseSpider      = { displayName = "House Spider",     rarity = "Common",    power = 10, guard = 10, speed = 10, passiveBugs = 0.5 },
	GrassSpider       = { displayName = "Grass Spider",      rarity = "Common",    power = 13, guard = 8,  speed = 9,  passiveBugs = 0.5 },

	-- ---- Uncommon ----
	HedgeWeaver      = { displayName = "Hedge Weaver",     rarity = "Uncommon",  power = 15, guard = 16, speed = 11, passiveBugs = 1.2 },
	FieldJumper      = { displayName = "Field Jumper",     rarity = "Uncommon",  power = 18, guard = 11, speed = 17, passiveBugs = 1.2 },

	-- ---- Rare ----
	BoltStriker     = { displayName = "Bolt Striker",   rarity = "Rare",      power = 26, guard = 15, speed = 24, passiveBugs = 3.0 },
	RootCrawler      = { displayName = "Root Crawler",    rarity = "Rare",      power = 21, guard = 28, speed = 14, passiveBugs = 3.0 },

	-- ---- Epic ----
	StormTarantula      = { displayName = "Storm Tarantula",  rarity = "Epic",      power = 40, guard = 32, speed = 22, passiveBugs = 7.5 },
	EmberWidow       = { displayName = "Ember Widow",       rarity = "Epic",      power = 48, guard = 22, speed = 30, passiveBugs = 7.5 },

	-- ---- Legendary ----
	EagleHunter    = { displayName = "Eagle Hunter",   rarity = "Legendary", power = 70, guard = 55, speed = 45, passiveBugs = 18.0 },
	PhantomWeaver  = { displayName = "Phantom Weaver", rarity = "Legendary", power = 62, guard = 72, speed = 38, passiveBugs = 18.0 },

	-- ---- Mythic ----
	VoidEmpress    = { displayName = "Void Empress", rarity = "Mythic",   power = 120, guard = 105, speed = 85, passiveBugs = 45.0 },
}

-- Stats roll within +/- this fraction of base when a spider is hatched,
-- so two spiders of the same species are never identical.
Config.StatRollVariance = 0.15

-- ==========================================================
-- EGG SACS (hatching)
-- ==========================================================
-- Each sac has its own rarity weight table. Weights here OVERRIDE the
-- global Config.Rarities weights, letting expensive sacs skew rarer.

Config.EggSacs = {
	Basic = {
		displayName = "Basic Sac",
		cost = 100,
		currency = "Cash",
		unlockAtRebirth = 0,
		weights = { Common = 1000, Uncommon = 250, Rare = 40, Epic = 6, Legendary = 1, Mythic = 0 },
	},
	Forest = {
		displayName = "Forest Sac",
		cost = 1500,
		currency = "Cash",
		unlockAtRebirth = 0,
		weights = { Common = 400, Uncommon = 600, Rare = 220, Epic = 40, Legendary = 6, Mythic = 1 },
	},
	Storm = {
		displayName = "Storm Sac",
		cost = 25000,
		currency = "Cash",
		unlockAtRebirth = 1,
		weights = { Common = 50, Uncommon = 300, Rare = 500, Epic = 180, Legendary = 35, Mythic = 4 },
	},
	Ancient = {
		displayName = "Ancient Sac",
		cost = 400000,
		currency = "Cash",
		unlockAtRebirth = 3,
		weights = { Common = 0, Uncommon = 60, Rare = 350, Epic = 420, Legendary = 130, Mythic = 20 },
	},
}

-- ==========================================================
-- INVENTORY
-- ==========================================================

Config.Inventory = {
	BaseSlots = 12,
	-- Each rebirth grants this many extra slots.
	SlotsPerRebirth = 3,
	MaxSlots = 60,
}

-- ==========================================================
-- THE STICK (main auto-battle arena)
-- ==========================================================
-- Fights are resolved ON THE SERVER by comparing battle scores.
-- There is NO live hitbox combat, and NO wagering -- Roblox bans
-- both real and simulated gambling, so players never bet on outcomes.
-- Opponents are game-generated (PvE), never another player's money.

Config.Stick = {
	-- How long a single fight takes, in seconds. Purely for pacing/animation;
	-- the outcome is decided the moment the fight starts.
	FightDuration = 4,

	-- Random swing applied to each side's battle score, as a fraction.
	-- 0.20 means a score can land anywhere from 80% to 120% of its true value.
	-- Higher = more upsets = more excitement, but less reward for upgrading.
	ScoreVariance = 0.20,

	-- How much each stat contributes to a spider's battle score.
	StatWeights = { power = 1.0, guard = 0.7, speed = 0.5 },

	-- Crits. Chance = speed / (speed + CritSpeedScale), capped at CritMaxChance.
	-- This is what makes Speed worth investing in beyond raw score.
	CritSpeedScale = 140,
	CritMaxChance = 0.35,
	CritScoreMultiplier = 1.5,

	-- Opponent difficulty ladder. The server picks the highest tier the
	-- player has unlocked. 'scoreMultiplier' is relative to the player's
	-- own best spider, so the fight always feels close.
	Tiers = {
		{ id = "Backyard",     displayName = "Backyard Match",     unlockAtWins = 0,   scoreMultiplier = 0.75, basePayout = 45 },
		{ id = "Neighborhood",  displayName = "Neighborhood Derby",  unlockAtWins = 10,  scoreMultiplier = 0.90, basePayout = 140 },
		{ id = "District", displayName = "District Cup",   unlockAtWins = 40,  scoreMultiplier = 1.00, basePayout = 480 },
		{ id = "Regional", displayName = "Regional Finals",unlockAtWins = 120, scoreMultiplier = 1.12, basePayout = 1900 },
		{ id = "National",  displayName = "National Grand",  unlockAtWins = 350, scoreMultiplier = 1.25, basePayout = 8200 },
	},

	-- Consolation payout as a fraction of basePayout when the player loses.
	-- Never zero: a total loss with nothing to show for it makes players quit.
	LossPayoutFraction = 0.25,

	-- Anti-spam: minimum seconds between fight requests from one player.
	Cooldown = 1.0,
}

-- ==========================================================
-- THE TOWER (boss ladder)
-- ==========================================================
-- Same auto-battle resolver as the Stick, but each floor is a fixed
-- boss with a fixed score. Beating a floor unlocks the next one permanently.

Config.Tower = {
	Cooldown = 2.0,
	-- Floor N boss score = BaseScore * (ScoreGrowth ^ (N - 1))
	--
	-- BaseScore is deliberately tuned just UNDER a fresh player's starter
	-- spider (~22 battle score) so floor 1 is a coin flip they can win on
	-- day one. Set this too high and the Tower is invisible content that
	-- nobody ever sees -- which is what happened the first time we tuned it.
	BaseScore = 20,
	ScoreGrowth = 1.32,
	-- Floor N first-clear reward = BaseReward * (RewardGrowth ^ (N - 1))
	BaseReward = 500,
	RewardGrowth = 1.45,
	-- Repeat clears pay this fraction of the first-clear reward.
	RepeatRewardFraction = 0.15,
	MaxFloor = 50,
}

-- ==========================================================
-- FUSION
-- ==========================================================
-- Combine two spiders into one stronger spider. This is the main
-- "what do I do with duplicates" sink and the main source of hype rolls.

Config.Fusion = {
	CostCurrency = "Bugs",
	-- Cost = BaseCost + CostPerRarityOrder * (betterParentRarityOrder ^ 2)
	-- Squared so fusing Mythics stays a real decision instead of pocket change.
	BaseCost = 25,
	CostPerRarityOrder = 40,

	-- Result stats = average of both parents * StatBonus
	StatBonus = 1.25,

	-- Chance the result jumps up one rarity tier above the better parent.
	TierUpChance = 0.18,

	-- Chance the result is 'mutated': an extra permanent stat multiplier
	-- and a special visual. This is the moment players screenshot and share.
	MutationChance = 0.05,
	MutationStatBonus = 1.60,
}

-- ==========================================================
-- SELLING
-- ==========================================================
-- Duplicates need a floor value or the inventory clogs and players quit.
-- Selling should always be clearly worse than fusing -- fusion is the fun path.

Config.Sell = {
	-- Cash returned =
	--   BaseValue * (rarityOrder ^ ValueExponent) * (1 + fusionLevel * PerFusionBonus)
	BaseValue = 40,
	ValueExponent = 2.4,
	PerFusionBonus = 0.5,
	MutatedMultiplier = 2.0,
}

-- ==========================================================
-- OFFLINE EARNINGS
-- ==========================================================
-- Spiders keep hunting bugs while the player is away. This is the single
-- strongest day-2 retention hook in this genre -- do not cut it.

Config.Offline = {
	-- Earnings stop accruing after this many hours away.
	MaxHours = 8,
	-- Offline rate as a fraction of the online rate.
	RateFraction = 0.60,
	-- Don't show a "welcome back" popup for trivially short absences.
	MinSecondsToReport = 60,
}

-- ==========================================================
-- REBIRTH (prestige)
-- ==========================================================

Config.Rebirth = {
	-- Cash required for rebirth N = BaseCost * (CostGrowth ^ N)
	BaseCost = 50000,
	CostGrowth = 4.2,

	-- Permanent earnings multiplier = 1 + (MultiplierPerRebirth * rebirths)
	MultiplierPerRebirth = 0.35,

	MaxRebirths = 25,

	-- What survives a rebirth. Everything else resets.
	KeepMutatedSpiders = true,
	KeepTowerProgress = false,
}

-- ==========================================================
-- SAVING
-- ==========================================================

Config.Data = {
	StoreName = "SpiderStick_PlayerData_v1",
	AutosaveInterval = 120,
	MaxSaveRetries = 4,
	RetryDelay = 2,
	-- If a session lock is older than this many seconds, assume the other
	-- server crashed and take the lock anyway.
	SessionLockTimeout = 90,
}

-- ==========================================================
-- ANTI-EXPLOIT
-- ==========================================================
-- Every remote is rate-limited. A legit player cannot exceed these;
-- an exploiter spamming a remote will trip them immediately.

Config.RateLimits = {
	-- requests allowed per window, and window length in seconds
	Default    = { max = 20, window = 5 },
	Hatch      = { max = 12, window = 5 },
	Fight      = { max = 10, window = 5 },
	Fuse       = { max = 8,  window = 5 },
	Rebirth    = { max = 3,  window = 10 },
	-- Reward claims are once-per-cooldown anyway; this is purely anti-spam.
	Reward     = { max = 10, window = 5 },
	-- Codes get a tight bucket: an unlimited code remote is a brute-force
	-- oracle for guessing unreleased codes.
	Code       = { max = 5,  window = 10 },
	Purchase   = { max = 6,  window = 10 },
}

-- ==========================================================
-- BOOSTS (timed multipliers)
-- ==========================================================
-- Boosts are the reward currency of this genre: dailies, codes, playtime
-- chests and gamepasses all pay out in boost time rather than raw money,
-- because a boost pulls the player back into PLAYING instead of just
-- topping up a number.
--
-- Every boost is stored on the profile as an absolute unix expiry time,
-- NEVER as "seconds remaining". Remaining-time counters drift, can be
-- paused by disconnects, and are trivially exploitable. An expiry stamp
-- is just a comparison against os.time().

Config.Boosts = {
	Luck = {
		displayName = "Luck Boost",
		-- Multiplies the hatch weight of every rarity ABOVE Common.
		-- 2.0 does not mean "twice the legendaries" -- it means the
		-- non-Common slice of the weight table doubles, then everything
		-- is renormalised. See SpiderService.rollRarity.
		multiplier = 2.0,
		icon = "LUCK",
	},
	Cash = {
		displayName = "Cash Boost",
		multiplier = 2.0,
		icon = "CASH",
	},
}

-- Longest a single boost can be stacked to. Without this, a player who
-- hoards 40 codes walks in with a 12-hour x2 and the economy tuning is
-- meaningless for their whole first session.
Config.BoostMaxSeconds = 4 * 60 * 60

-- ==========================================================
-- REWARDS (retention loops)
-- ==========================================================

Config.Rewards = {}

-- ---- Daily login streak ----
-- Claim once per calendar-ish day. Miss more than GraceHours and the
-- streak resets to day 1. The 7th day is deliberately a big spike --
-- players who reach day 7 are the ones who come back in week 2.
Config.Rewards.Daily = {
	-- Seconds that must pass before the next claim is allowed.
	CooldownSeconds = 20 * 60 * 60,
	-- Miss this long and the streak resets.
	GraceSeconds = 44 * 60 * 60,
	Ladder = {
		{ day = 1, cash = 500,    bugs = 25,   boost = nil },
		{ day = 2, cash = 1200,   bugs = 60,   boost = nil },
		{ day = 3, cash = 2500,   bugs = 120,  boost = { kind = "Cash", seconds = 900 } },
		{ day = 4, cash = 5000,   bugs = 250,  boost = nil },
		{ day = 5, cash = 10000,  bugs = 450,  boost = { kind = "Luck", seconds = 900 } },
		{ day = 6, cash = 18000,  bugs = 700,  boost = nil },
		{ day = 7, cash = 45000,  bugs = 1500, boost = { kind = "Luck", seconds = 3600 } },
	},
}

-- ---- Playtime chest ----
-- Ticks only while the player is actually connected. Resets every session,
-- so this rewards session LENGTH, not total account age.
Config.Rewards.Playtime = {
	Ladder = {
		{ minutes = 5,  cash = 400,   bugs = 20,  boost = nil },
		{ minutes = 15, cash = 1500,  bugs = 75,  boost = { kind = "Cash", seconds = 600 } },
		{ minutes = 30, cash = 4000,  bugs = 200, boost = nil },
		{ minutes = 60, cash = 12000, bugs = 600, boost = { kind = "Luck", seconds = 1200 } },
		{ minutes = 90, cash = 30000, bugs = 1400, boost = nil },
	},
}

-- ---- Free egg timer ----
-- A free Basic sac on a timer, banked up to a cap. The cap is what makes
-- players come back today instead of tomorrow: once storage is full the
-- timer stops and they are visibly wasting eggs.
Config.Rewards.FreeEgg = {
	IntervalSeconds = 300,
	MaxStored = 10,
	SacId = "Basic",
}

-- ==========================================================
-- CODES
-- ==========================================================
-- Keys are compared lower-cased and trimmed, so "SPIDER100" and
-- " spider100 " both work. Add codes here; no code path changes.
-- 'expires' is a unix time or nil for never.

Config.Codes = {
	release       = { cash = 2500,  bugs = 100, boost = { kind = "Luck", seconds = 900 },  expires = nil },
	sticky        = { cash = 1000,  bugs = 50,  boost = nil,                                expires = nil },
	websweep      = { cash = 5000,  bugs = 250, boost = { kind = "Cash", seconds = 1800 }, expires = nil },
	eightlegs     = { cash = 750,   bugs = 40,  boost = nil,                                expires = nil },
}

-- ==========================================================
-- SHOP / MONETIZATION
-- ==========================================================
-- IDs are 0 = PLACEHOLDER, not yet created on the Roblox site.
-- MonetizationService treats a 0 id as "not live" and shows the item
-- greyed out instead of prompting a purchase that would error.
--
-- COMPLIANCE NOTE -- read before adding anything here.
-- Roblox's paid-random-items policy applies INDIRECTLY: selling Robux ->
-- currency, where that currency buys a random outcome (our egg sacs),
-- counts as a paid random item. That means:
--   1. Hatch odds must be shown as percentages summing to 100 before
--      purchase  (Screens.Hatch renders these from the weight tables).
--   2. If PolicyService says ArePaidRandomItemsRestricted for a player,
--      the Robux->currency products must be hidden for THAT player.
--      MonetizationService.isRandomRestricted handles this.
-- Do not remove either without reading the policy first.

Config.Shop = {
	Passes = {
		{
			id = "DoubleCash",
			assetId = 0,
			displayName = "x2 Cash Forever",
			description = "Every Stick and Tower payout is doubled, permanently.",
			priceHint = 199,
		},
		{
			id = "LuckyWeb",
			assetId = 0,
			displayName = "Lucky Web",
			description = "Permanently improves egg sac odds. Exact odds shown on the Hatch screen.",
			priceHint = 349,
		},
		{
			id = "BigWeb",
			assetId = 0,
			displayName = "Big Web",
			description = "+15 spider slots, forever.",
			priceHint = 149,
		},
		{
			id = "AutoStick",
			assetId = 0,
			displayName = "Auto Stick",
			description = "Your spider keeps fighting on the Stick while you do other things.",
			priceHint = 299,
		},
	},

	-- Consumables. These are the ones the random-items policy touches.
	Products = {
		{ id = "Cash10k",   assetId = 0, displayName = "10,000 Cash",  grantCash = 10000,  grantBugs = 0,    priceHint = 49,  randomAdjacent = true },
		{ id = "Cash75k",   assetId = 0, displayName = "75,000 Cash",  grantCash = 75000,  grantBugs = 0,    priceHint = 199, randomAdjacent = true },
		{ id = "Bugs500",   assetId = 0, displayName = "500 Bugs",     grantCash = 0,      grantBugs = 500,  priceHint = 49,  randomAdjacent = false },
		{ id = "Bugs4k",    assetId = 0, displayName = "4,000 Bugs",   grantCash = 0,      grantBugs = 4000, priceHint = 199, randomAdjacent = false },
	},

	-- Multipliers granted by owning a pass. Read by EconomyService and
	-- SpiderService so pass effects live in exactly one place.
	PassEffects = {
		DoubleCash = { cashMultiplier = 2.0 },
		LuckyWeb   = { luckMultiplier = 1.5 },
		BigWeb     = { extraSlots = 15 },
	},
}

-- ==========================================================
-- IN-SERVER LEADERBOARD
-- ==========================================================
-- Ranks only the players currently in this server. Deliberately NOT a
-- global OrderedDataStore leaderboard: global boards need moderation,
-- anti-cheat and a write budget, and they are a Phase 3 problem.

Config.Leaderboard = {
	RefreshSeconds = 5,
	MaxRows = 8,
	-- Columns are { key, header }. 'key' must exist on the row table
	-- built by LeaderboardService.buildRows.
	Columns = {
		{ key = "cash",       header = "Cash" },
		{ key = "bugsRate",   header = "Bugs/m" },
		{ key = "rebirths",   header = "Reb" },
		{ key = "towerFloor", header = "Tower" },
	},
}


return Config
