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
	Name = "Spider Sabong",
	-- Bump this when you make a breaking change to the save format.
	-- DataService uses it to migrate or reset old profiles.
	DataVersion = 1,
}

-- ==========================================================
-- CURRENCY
-- ==========================================================

Config.Currency = {
	-- Primary currency, earned by winning fights on the Stick.
	Pesos = {
		DisplayName = "Pesos",
		ShortName = "₱",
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
	Bahay      = { displayName = "Bahay Spider",     rarity = "Common",    power = 10, guard = 10, speed = 10, passiveBugs = 0.5 },
	Damo       = { displayName = "Damo Spider",      rarity = "Common",    power = 13, guard = 8,  speed = 9,  passiveBugs = 0.5 },

	-- ---- Uncommon ----
	Bakod      = { displayName = "Bakod Weaver",     rarity = "Uncommon",  power = 15, guard = 16, speed = 11, passiveBugs = 1.2 },
	Talon      = { displayName = "Talon Jumper",     rarity = "Uncommon",  power = 18, guard = 11, speed = 17, passiveBugs = 1.2 },

	-- ---- Rare ----
	Kidlat     = { displayName = "Kidlat Striker",   rarity = "Rare",      power = 26, guard = 15, speed = 24, passiveBugs = 3.0 },
	Niyog      = { displayName = "Niyog Crawler",    rarity = "Rare",      power = 21, guard = 28, speed = 14, passiveBugs = 3.0 },

	-- ---- Epic ----
	Bagyo      = { displayName = "Bagyo Tarantula",  rarity = "Epic",      power = 40, guard = 32, speed = 22, passiveBugs = 7.5 },
	Apoy       = { displayName = "Apoy Widow",       rarity = "Epic",      power = 48, guard = 22, speed = 30, passiveBugs = 7.5 },

	-- ---- Legendary ----
	Haribon    = { displayName = "Haribon Hunter",   rarity = "Legendary", power = 70, guard = 55, speed = 45, passiveBugs = 18.0 },
	Tikbalang  = { displayName = "Tikbalang Weaver", rarity = "Legendary", power = 62, guard = 72, speed = 38, passiveBugs = 18.0 },

	-- ---- Mythic ----
	Bathala    = { displayName = "Bathala's Gagamba", rarity = "Mythic",   power = 120, guard = 105, speed = 85, passiveBugs = 45.0 },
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
		currency = "Pesos",
		unlockAtRebirth = 0,
		weights = { Common = 1000, Uncommon = 250, Rare = 40, Epic = 6, Legendary = 1, Mythic = 0 },
	},
	Forest = {
		displayName = "Forest Sac",
		cost = 1500,
		currency = "Pesos",
		unlockAtRebirth = 0,
		weights = { Common = 400, Uncommon = 600, Rare = 220, Epic = 40, Legendary = 6, Mythic = 1 },
	},
	Storm = {
		displayName = "Storm Sac",
		cost = 25000,
		currency = "Pesos",
		unlockAtRebirth = 1,
		weights = { Common = 50, Uncommon = 300, Rare = 500, Epic = 180, Legendary = 35, Mythic = 4 },
	},
	Ancient = {
		displayName = "Ancient Sac",
		cost = 400000,
		currency = "Pesos",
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
		{ id = "Kanto",     displayName = "Kanto Match",     unlockAtWins = 0,   scoreMultiplier = 0.75, basePayout = 45 },
		{ id = "Barangay",  displayName = "Barangay Derby",  unlockAtWins = 10,  scoreMultiplier = 0.90, basePayout = 140 },
		{ id = "Munisipyo", displayName = "Munisipyo Cup",   unlockAtWins = 40,  scoreMultiplier = 1.00, basePayout = 480 },
		{ id = "Probinsya", displayName = "Probinsya Finals",unlockAtWins = 120, scoreMultiplier = 1.12, basePayout = 1900 },
		{ id = "Pambansa",  displayName = "Pambansa Grand",  unlockAtWins = 350, scoreMultiplier = 1.25, basePayout = 8200 },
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
	-- Pesos returned =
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
	-- Pesos required for rebirth N = BaseCost * (CostGrowth ^ N)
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
	StoreName = "SpiderSabong_PlayerData_v1",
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
}

return Config
