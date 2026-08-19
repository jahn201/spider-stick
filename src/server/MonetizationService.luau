--!strict
--[[
	MonetizationService
	-------------------
	Gamepasses, developer products, and the paid-random-items compliance
	gate. Nothing here is live yet: every assetId in Config.Shop is 0,
	which this module treats as "not created on the Roblox site", showing
	the item as unavailable instead of firing a prompt that would error.

	=====================================================================
	COMPLIANCE -- READ THIS BEFORE ADDING A PRODUCT
	=====================================================================
	Roblox's paid-random-items policy applies INDIRECTLY. Selling Robux for
	a currency that is then spent on a random outcome -- which is exactly
	what "buy Cash -> Cash buys an egg sac -> sac rolls a random rarity"
	is -- counts as a paid random item. Two obligations follow:

	  1. ODDS DISCLOSURE. Every possible outcome and its numerical odds
	     must be visible before purchase, as percentages summing to 100.
	     MonetizationService.hatchOdds builds that list from the same
	     weight tables the roll actually uses, so the disclosed number can
	     never drift from the real one. Do not hand-write odds in the UI.

	  2. PER-PLAYER RESTRICTION. PolicyService can tell us that paid random
	     items are restricted for a given user (age, region). When that is
	     true we must not sell them the currency products. isRandomRestricted
	     answers that, and buildShop hides the flagged products.

	Products with randomAdjacent = false (straight Bugs packs, which only
	ever buy a deterministic fusion) are unaffected by either rule.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local SpiderService = require(script.Parent.SpiderService)

local MonetizationService = {}

local DataService
local EconomyService

-- userId -> boolean. PolicyService is a web call; we ask once per session.
local restrictedCache: { [number]: boolean } = {}

-- Set by init so we can push a fresh profile after a purchase lands.
local onGranted: ((Player) -> ())? = nil

-- ==========================================================
-- LOOKUPS
-- ==========================================================

local function findPass(id: string)
	for _, pass in Config.Shop.Passes do
		if pass.id == id then
			return pass
		end
	end
	return nil
end

local function findProductById(id: string)
	for _, product in Config.Shop.Products do
		if product.id == id then
			return product
		end
	end
	return nil
end

local function findProductByAssetId(assetId: number)
	for _, product in Config.Shop.Products do
		if product.assetId ~= 0 and product.assetId == assetId then
			return product
		end
	end
	return nil
end

-- ==========================================================
-- POLICY GATE
-- ==========================================================

-- True if this player must not be sold paid random items.
-- Fails CLOSED: if PolicyService errors we assume restricted, because the
-- cost of wrongly hiding a product is lost revenue, and the cost of wrongly
-- showing one is a policy violation.
function MonetizationService.isRandomRestricted(player: Player): boolean
	local cached = restrictedCache[player.UserId]
	if cached ~= nil then
		return cached
	end

	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)

	local restricted: boolean
	if ok and typeof(info) == "table" and info.ArePaidRandomItemsRestricted ~= nil then
		restricted = info.ArePaidRandomItemsRestricted == true
	else
		warn(("[Monetization] PolicyService unavailable for %s; failing closed."):format(player.Name))
		restricted = true
	end

	restrictedCache[player.UserId] = restricted
	return restricted
end

-- ==========================================================
-- ODDS DISCLOSURE
-- ==========================================================

-- Percentages for one egg sac, INCLUDING any luck the player currently has,
-- because disclosed odds have to match the roll this player would actually
-- get -- not a generic table.
--
-- Rounded to two decimals, with the largest bucket absorbing the rounding
-- residue so the column always sums to exactly 100.00.
function MonetizationService.hatchOdds(profile: Types.Profile, sacId: string, luckMultiplier: number): { Types.OddsRow }
	local sac = Config.EggSacs[sacId]
	if not sac then
		return {}
	end

	-- Derived from the SAME function the roll uses, never re-implemented.
	local weights = SpiderService.effectiveWeights(sac.weights, luckMultiplier or 1.0)

	local total = 0
	for _, rarity in Config.RarityOrder do
		total += (weights[rarity] or 0)
	end

	if total <= 0 then
		return {}
	end

	local rows: { Types.OddsRow } = {}
	local runningSum = 0
	local biggestIndex, biggestValue = 1, -1

	for _, rarity in Config.RarityOrder do
		local w = weights[rarity]
		if w > 0 then
			local pct = math.floor((w / total) * 10000 + 0.5) / 100
			table.insert(rows, { rarity = rarity, percent = pct })
			runningSum += pct
			if pct > biggestValue then
				biggestValue = pct
				biggestIndex = #rows
			end
		end
	end

	-- Absorb float residue into the largest slice so the disclosed
	-- percentages sum to exactly 100, as the policy requires.
	if #rows > 0 then
		local residue = math.floor((100 - runningSum) * 100 + 0.5) / 100
		rows[biggestIndex].percent = math.floor((rows[biggestIndex].percent + residue) * 100 + 0.5) / 100
	end

	return rows
end

-- ==========================================================
-- GAMEPASSES
-- ==========================================================

function MonetizationService.hasPass(profile: Types.Profile, id: string): boolean
	return profile.ownedPasses ~= nil and profile.ownedPasses[id] == true
end

-- Aggregated effect of everything this player owns. One place, so
-- EconomyService and SpiderService never each grow their own copy.
function MonetizationService.passEffects(profile: Types.Profile)
	local effects = { cashMultiplier = 1.0, luckMultiplier = 1.0, extraSlots = 0 }
	for id, owned in pairs(profile.ownedPasses or {}) do
		if owned then
			local def = Config.Shop.PassEffects[id]
			if def then
				effects.cashMultiplier *= (def.cashMultiplier or 1.0)
				effects.luckMultiplier *= (def.luckMultiplier or 1.0)
				effects.extraSlots += (def.extraSlots or 0)
			end
		end
	end
	return effects
end

-- Re-asks Roblox what this player owns. Called on join and after a purchase.
-- On failure we KEEP the cached value rather than clearing it: a
-- MarketplaceService blip must never look like a refund to the player.
function MonetizationService.refreshPasses(player: Player, profile: Types.Profile)
	profile.ownedPasses = profile.ownedPasses or {}

	for _, pass in Config.Shop.Passes do
		if pass.assetId ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.assetId)
			end)
			if ok then
				profile.ownedPasses[pass.id] = owns == true
			else
				warn(("[Monetization] pass check failed for %s / %s; keeping cached value."):format(player.Name, pass.id))
			end
		end
	end
end

-- ==========================================================
-- SHOP PAYLOAD
-- ==========================================================

function MonetizationService.buildShop(player: Player, profile: Types.Profile)
	local restricted = MonetizationService.isRandomRestricted(player)

	local passes = {}
	for _, pass in Config.Shop.Passes do
		table.insert(passes, {
			id = pass.id,
			displayName = pass.displayName,
			description = pass.description,
			priceHint = pass.priceHint,
			owned = MonetizationService.hasPass(profile, pass.id),
			available = pass.assetId ~= 0,
		})
	end

	local products = {}
	for _, product in Config.Shop.Products do
		-- Hide currency that feeds a random outcome from restricted players.
		local hidden = product.randomAdjacent and restricted
		if not hidden then
			table.insert(products, {
				id = product.id,
				displayName = product.displayName,
				priceHint = product.priceHint,
				grantCash = product.grantCash,
				grantBugs = product.grantBugs,
				available = product.assetId ~= 0,
			})
		end
	end

	return {
		passes = passes,
		products = products,
		randomRestricted = restricted,
	}
end

-- ==========================================================
-- PURCHASE PROMPTS
-- ==========================================================

function MonetizationService.prompt(player: Player, profile: Types.Profile, kind: string, id: string): Types.Response
	if kind == "Pass" then
		local pass = findPass(id)
		if not pass then
			return { ok = false, err = "No such pass." }
		end
		if pass.assetId == 0 then
			return { ok = false, err = "Not available yet." }
		end
		if MonetizationService.hasPass(profile, pass.id) then
			return { ok = false, err = "You already own that." }
		end
		local ok = pcall(function()
			MarketplaceService:PromptGamePassPurchase(player, pass.assetId)
		end)
		return ok and { ok = true } or { ok = false, err = "Could not open the purchase window." }

	elseif kind == "Product" then
		local product = findProductById(id)
		if not product then
			return { ok = false, err = "No such item." }
		end
		if product.assetId == 0 then
			return { ok = false, err = "Not available yet." }
		end
		-- Re-check the policy gate at purchase time, not just at display
		-- time: the client could have been showing a stale shop.
		if product.randomAdjacent and MonetizationService.isRandomRestricted(player) then
			return { ok = false, err = "That item is not available on your account." }
		end
		local ok = pcall(function()
			MarketplaceService:PromptProductPurchase(player, product.assetId)
		end)
		return ok and { ok = true } or { ok = false, err = "Could not open the purchase window." }
	end

	return { ok = false, err = "Unknown purchase kind." }
end

-- ==========================================================
-- RECEIPTS
-- ==========================================================

-- ProcessReceipt is the single most dangerous function in a Roblox game:
-- return the wrong value and you either take the player's Robux without
-- granting anything, or grant repeatedly without ever charging.
--
-- The rule: only return PurchaseGranted after the grant has been WRITTEN.
-- If the save fails we return NotProcessedYet, Roblox retries later, and
-- the player keeps their Robux in the meantime.
local function processReceipt(receiptInfo): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		-- They left mid-purchase. Do NOT consume the receipt; Roblox will
		-- deliver it again next time they join.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local product = findProductByAssetId(receiptInfo.ProductId)
	if not product then
		warn(("[Monetization] receipt for unknown product %s"):format(tostring(receiptInfo.ProductId)))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = DataService.get(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if product.grantCash and product.grantCash > 0 then
		-- Direct purchases are NOT multiplied by rebirth or boosts: the
		-- player paid for exactly this many, and inflating it silently
		-- makes every pack a different value depending on progression.
		EconomyService.award(profile, "Cash", product.grantCash, false)
	end
	if product.grantBugs and product.grantBugs > 0 then
		EconomyService.award(profile, "Bugs", product.grantBugs, false)
	end

	local saved = DataService.saveNow(player)
	if not saved then
		warn(("[Monetization] save failed after granting %s to %s; asking Roblox to retry."):format(product.id, player.Name))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if onGranted then
		onGranted(player)
	end

	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetizationService.init(deps)
	DataService = deps.DataService
	EconomyService = deps.EconomyService
	onGranted = deps.onGranted

	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, gamePassId, wasPurchased)
		if not wasPurchased then
			return
		end
		local profile = DataService.get(player)
		if not profile then
			return
		end
		for _, pass in Config.Shop.Passes do
			if pass.assetId == gamePassId then
				profile.ownedPasses = profile.ownedPasses or {}
				profile.ownedPasses[pass.id] = true
				DataService.saveNow(player)
				if onGranted then
					onGranted(player)
				end
				break
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		restrictedCache[player.UserId] = nil
	end)
end

return MonetizationService
