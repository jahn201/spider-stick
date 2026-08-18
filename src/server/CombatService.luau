--!strict
--[[
	CombatService
	-------------
	Resolves fights. Both the Stick (endless PvE ladder) and the Tower (fixed
	boss floors) run through the same scoring function.

	HOW A FIGHT WORKS
		1. The equipped spider's stats become a single weighted battle score.
		2. An opponent score is generated (scaled to the player for the Stick,
		   fixed per floor for the Tower).
		3. Both sides get a random swing applied.
		4. Higher final number wins. Payout is awarded through EconomyService.

	The whole thing resolves in ONE server tick. Config.Stick.FightDuration is
	purely how long the client animates it -- the result already exists.
	That means an exploiter who skips the animation gains nothing.

	DELIBERATELY NOT HERE: player-vs-player wagering. Roblox's Community
	Standards prohibit real AND simulated gambling, so opponents are always
	game-generated and players never stake currency on an outcome.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local EconomyService = require(script.Parent.EconomyService)
local SpiderService = require(script.Parent.SpiderService)

local CombatService = {}

local rng = Random.new()

-- Flavour names for generated Stick opponents. Purely cosmetic.
local OPPONENT_NAMES = {
	"Mang Berting's Gagamba",
	"Aling Rosa's Kampeon",
	"Tondo Terror",
	"Bukid Champion",
	"Palengke Brawler",
	"Kanto Kid",
	"Bagsakan Bruiser",
	"Sampaloc Slinger",
}

-- ==========================================================
-- SCORING
-- ==========================================================

-- A spider's true combat value, before any randomness.
function CombatService.battleScore(spider: Types.Spider): number
	local weights = Config.Stick.StatWeights
	return spider.stats.power * weights.power
		+ spider.stats.guard * weights.guard
		+ spider.stats.speed * weights.speed
end

function CombatService.critChance(spider: Types.Spider): number
	local speed = spider.stats.speed
	local chance = speed / (speed + Config.Stick.CritSpeedScale)
	return math.min(chance, Config.Stick.CritMaxChance)
end

-- Applies the random swing that makes upsets possible.
local function withVariance(score: number): number
	local variance = Config.Stick.ScoreVariance
	return score * (1 + (rng:NextNumber() * 2 - 1) * variance)
end

-- ==========================================================
-- STICK TIERS
-- ==========================================================

-- Highest opponent tier the player has unlocked, based on lifetime wins.
function CombatService.currentTier(profile: Types.Profile)
	local unlocked = Config.Stick.Tiers[1]
	for _, tier in Config.Stick.Tiers do
		if profile.stickWins >= tier.unlockAtWins then
			unlocked = tier
		end
	end
	return unlocked
end

function CombatService.unlockedTiers(profile: Types.Profile)
	local list = {}
	for _, tier in Config.Stick.Tiers do
		if profile.stickWins >= tier.unlockAtWins then
			table.insert(list, tier.id)
		end
	end
	return list
end

-- ==========================================================
-- THE STICK
-- ==========================================================

-- tierId is optional; omit it to fight the highest unlocked tier.
function CombatService.stickFight(profile: Types.Profile, tierId: string?): Types.Response
	local spider = SpiderService.getEquipped(profile)
	if not spider then
		return { ok = false, err = "You have no spider to fight with. Hatch a sac first." }
	end

	-- Resolve which tier we're fighting, and confirm it's actually unlocked.
	local tier = nil
	if tierId then
		for _, candidate in Config.Stick.Tiers do
			if candidate.id == tierId then
				tier = candidate
				break
			end
		end
		if not tier then
			return { ok = false, err = "Unknown match tier." }
		end
		if profile.stickWins < tier.unlockAtWins then
			return { ok = false, err = ("%s unlocks at %d wins."):format(tier.displayName, tier.unlockAtWins) }
		end
	else
		tier = CombatService.currentTier(profile)
	end

	local trueScore = CombatService.battleScore(spider)

	-- Crit is rolled before variance so a crit is always a real advantage.
	local crit = rng:NextNumber() < CombatService.critChance(spider)
	local playerScore = withVariance(trueScore * (if crit then Config.Stick.CritScoreMultiplier else 1))

	-- Opponent is scaled to the player, so the fight is always close and the
	-- ladder never becomes trivially easy or impossibly hard.
	local opponentScore = withVariance(trueScore * tier.scoreMultiplier)

	local won = playerScore >= opponentScore

	local payoutBase = tier.basePayout * (if won then 1 else Config.Stick.LossPayoutFraction)
	local payout = EconomyService.award(profile, "Pesos", payoutBase, true)

	if won then
		profile.stickWins += 1
	else
		profile.stickLosses += 1
	end

	return {
		ok = true,
		won = won,
		crit = crit,
		payout = payout,
		tierId = tier.id,
		tierName = tier.displayName,
		opponentName = OPPONENT_NAMES[rng:NextInteger(1, #OPPONENT_NAMES)],
		playerScore = math.floor(playerScore),
		opponentScore = math.floor(opponentScore),
		spiderUid = spider.uid,
		duration = Config.Stick.FightDuration,
	}
end

-- ==========================================================
-- THE TOWER
-- ==========================================================

function CombatService.towerBossScore(floor: number): number
	return Config.Tower.BaseScore * (Config.Tower.ScoreGrowth ^ (floor - 1))
end

function CombatService.towerReward(floor: number, firstClear: boolean): number
	local reward = Config.Tower.BaseReward * (Config.Tower.RewardGrowth ^ (floor - 1))
	if not firstClear then
		reward *= Config.Tower.RepeatRewardFraction
	end
	return reward
end

-- floor is optional; omit it to attempt the next uncleared floor.
function CombatService.towerFight(profile: Types.Profile, floor: number?): Types.Response
	local spider = SpiderService.getEquipped(profile)
	if not spider then
		return { ok = false, err = "You have no spider to fight with. Hatch a sac first." }
	end

	local target = floor or (profile.towerFloor + 1)

	if typeof(target) ~= "number" or target ~= target then
		return { ok = false, err = "Invalid floor." }
	end
	target = math.floor(target)

	if target < 1 or target > Config.Tower.MaxFloor then
		return { ok = false, err = "That floor does not exist." }
	end

	-- You may replay any cleared floor, or attempt exactly one floor above
	-- your highest clear. Nothing further -- that would skip the ladder.
	if target > profile.towerFloor + 1 then
		return { ok = false, err = "Clear the floors below this one first." }
	end

	local firstClear = target > profile.towerFloor

	local trueScore = CombatService.battleScore(spider)
	local crit = rng:NextNumber() < CombatService.critChance(spider)
	local playerScore = withVariance(trueScore * (if crit then Config.Stick.CritScoreMultiplier else 1))
	local bossScore = withVariance(CombatService.towerBossScore(target))

	local won = playerScore >= bossScore

	local payout = 0
	if won then
		if firstClear then
			profile.towerFloor = target
		end
		payout = EconomyService.award(profile, "Pesos", CombatService.towerReward(target, firstClear), true)
	end

	return {
		ok = true,
		won = won,
		crit = crit,
		payout = payout,
		floor = target,
		firstClear = firstClear and won,
		opponentName = ("Floor %d Boss"):format(target),
		playerScore = math.floor(playerScore),
		opponentScore = math.floor(bossScore),
		spiderUid = spider.uid,
		duration = Config.Stick.FightDuration,
	}
end

return CombatService
