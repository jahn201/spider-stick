--!strict
--[[
	ProgressionService
	------------------
	Rebirth (prestige). The player trades their progress for a permanent
	earnings multiplier, extra inventory slots, and access to better egg sacs.

	WHAT RESETS
		Pesos, Bugs, spider collection, Tower floor.
	WHAT SURVIVES
		Rebirth count, lifetime Pesos, Stick win count (so match tiers stay
		unlocked -- relocking them punishes the player for prestiging, which
		is exactly backwards), and mutated spiders if Config allows.

	If you want a harsher reset, flip the flags in Config.Rebirth rather than
	editing this file.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local SpiderService = require(script.Parent.SpiderService)

local ProgressionService = {}

-- Pesos needed for the player's NEXT rebirth.
function ProgressionService.rebirthCost(profile: Types.Profile): number
	return math.floor(Config.Rebirth.BaseCost * (Config.Rebirth.CostGrowth ^ profile.rebirths))
end

function ProgressionService.canRebirth(profile: Types.Profile): (boolean, string?)
	if profile.rebirths >= Config.Rebirth.MaxRebirths then
		return false, "You have reached the maximum rebirth."
	end

	local cost = ProgressionService.rebirthCost(profile)
	if profile.pesos < cost then
		return false, ("You need %d Pesos to rebirth."):format(cost)
	end

	return true, nil
end

function ProgressionService.rebirth(profile: Types.Profile): Types.Response
	local allowed, reason = ProgressionService.canRebirth(profile)
	if not allowed then
		return { ok = false, err = reason }
	end

	local cost = ProgressionService.rebirthCost(profile)

	-- Decide what to carry over BEFORE wiping anything.
	local kept: { Types.Spider } = {}
	if Config.Rebirth.KeepMutatedSpiders then
		for _, spider in profile.spiders do
			if spider.mutated then
				table.insert(kept, spider)
			end
		end
	end

	profile.rebirths += 1
	profile.pesos = Config.Currency.Pesos.StartingAmount
	profile.bugs = Config.Currency.Bugs.StartingAmount
	profile.spiders = kept
	profile.equippedUid = nil

	if not Config.Rebirth.KeepTowerProgress then
		profile.towerFloor = 0
	end

	-- Respect the (now larger) slot cap in case kept spiders overflow it.
	local maxSlots = SpiderService.maxSlots(profile)
	while #profile.spiders > maxSlots do
		table.remove(profile.spiders)
	end

	-- Re-equip whatever survived.
	SpiderService.getEquipped(profile)

	return {
		ok = true,
		rebirths = profile.rebirths,
		spentPesos = cost,
		keptSpiders = #kept,
		nextCost = ProgressionService.rebirthCost(profile),
		multiplier = 1 + (Config.Rebirth.MultiplierPerRebirth * profile.rebirths),
	}
end

return ProgressionService
