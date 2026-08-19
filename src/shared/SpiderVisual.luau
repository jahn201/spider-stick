--!strict
--[[
	SpiderVisual
	------------
	Turns a Spider data record into something you can look at.

	FOR THE 3D ARTIST: this module never hardcodes geometry. It looks up a
	template Model in ReplicatedStorage.Assets.Spiders by RARITY NAME
	("Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic").

	To replace a placeholder:
	  1. Delete the old Model in ReplicatedStorage.Assets.Spiders
	  2. Drop your Model in with the SAME NAME
	  3. Set its PrimaryPart (an invisible Root part at ground level is easiest)
	  4. Done. No code changes.

	If a template is missing, this falls back to Common rather than erroring,
	so a half-finished art pass never breaks the game.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local SpiderVisual = {}

local function templatesFolder(): Folder?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if not assets then
		return nil
	end
	return assets:FindFirstChild("Spiders") :: Folder?
end

function SpiderVisual.getTemplate(rarity: string): Model?
	local folder = templatesFolder()
	if not folder then
		return nil
	end
	local template = folder:FindFirstChild(rarity) or folder:FindFirstChild("Common")
	return template :: Model?
end

-- Deeper fusions look chunkier, capped so a level-20 fusion isn't a skyscraper.
function SpiderVisual.fusionScale(spider: Types.Spider): number
	return 1 + math.min(spider.fusionLevel, 6) * 0.06
end

--[[
	Builds a display model. Returns nil if no templates exist at all.

	scale: overall size multiplier (use ~0.45 for the follower next to a
	       character, 1.0 for an arena display).
	anchored: true for static displays, false when you're going to weld it.
]]
function SpiderVisual.build(spider: Types.Spider, scale: number?, anchored: boolean?): Model?
	local template = SpiderVisual.getTemplate(spider.rarity)
	if not template then
		warn("[SpiderVisual] No spider templates found in ReplicatedStorage.Assets.Spiders")
		return nil
	end

	local model = template:Clone()
	model.Name = spider.uid
	model:SetAttribute("SpiderUid", spider.uid)
	model:SetAttribute("Rarity", spider.rarity)
	model:SetAttribute("Species", spider.species)

	local finalScale = (scale or 1) * SpiderVisual.fusionScale(spider)
	if finalScale ~= 1 then
		model:ScaleTo(finalScale)
	end

	local isAnchored = if anchored == nil then true else anchored

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = isAnchored
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			-- Massless matters: a welded follower must not affect how the
			-- character walks or it will feel like dragging a fridge.
			descendant.Massless = true
		end
	end

	-- Mutated spiders get an unmistakable glow. This is the moment players
	-- screenshot, so it needs to read instantly, not on close inspection.
	if spider.mutated then
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") and descendant.Name ~= "Root" then
				descendant.Material = Enum.Material.Neon
			end
		end
		local primary = model.PrimaryPart
		if primary then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 255, 180)
			light.Range = 14
			light.Brightness = 2.5
			light.Parent = primary
		end
	end

	return model
end

-- Convenience for UI: the tier colour, straight from Config so the palette
-- only ever lives in one place.
function SpiderVisual.rarityColor(rarity: string): Color3
	local def = Config.Rarities[rarity]
	return if def then def.color else Color3.fromRGB(170, 170, 170)
end

-- "House Spider" rather than "HouseSpider".
function SpiderVisual.displayName(spider: Types.Spider): string
	local species = Config.Species[spider.species]
	local base = if species then species.displayName else spider.species
	return if spider.mutated then ("✨ " .. base) else base
end

return SpiderVisual
