--!strict
--[[
	Screens  *** PLACEHOLDER LAYOUT ***
	-----------------------------------
	The six panels: Stick, Tower, Hatch, Collection, Fusion, Rebirth.

	FOR THE UI DESIGNER: the LAYOUT here is placeholder, but the WIRING is
	real and worth keeping. Each screen follows the same contract:

		Screens.<Name>(ctx, body) -> refresh(state)

		ctx.state()            current client state, or nil while loading
		ctx.invoke(name, ...)  call a server RemoteFunction, returns its Response
		ctx.toast(msg, kind)   show a message in the HUD

	The rules that matter more than the visuals:

	  1. Screens NEVER compute a price, payout, or stat. They read what the
	     server sent in state.derived and render it. If you find yourself
	     doing arithmetic here, the number should come from the server.
	  2. Every action goes through ctx.invoke and checks response.ok.
	  3. refresh() rebuilds from state. Do not track your own copy of the
	     player's data -- it will drift out of sync and you will lose a day
	     finding out why.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local SpiderVisual = require(ReplicatedStorage.Shared.SpiderVisual)
local Types = require(ReplicatedStorage.Shared.Types)

local Theme = require(script.Parent.Theme)
local Components = require(script.Parent.Components)

local create = Components.create

local Screens = {}

Screens.titles = {
	Stick = "The Stick",
	Tower = "The Tower",
	Hatch = "Egg Sacs",
	Collection = "My Spiders",
	Fusion = "Fusion Altar",
	Rebirth = "Rebirth",
}

-- Nav bar order. Config dictionaries have no guaranteed order, so anything
-- the player sees in a list needs an explicit one.
Screens.order = { "Stick", "Tower", "Hatch", "Collection", "Fusion", "Rebirth" }

-- Egg sacs sorted cheapest first, computed once.
local SAC_ORDER: { string } = {}
for sacId in Config.EggSacs do
	table.insert(SAC_ORDER, sacId)
end
table.sort(SAC_ORDER, function(a, b)
	return Config.EggSacs[a].cost < Config.EggSacs[b].cost
end)

-- ==========================================================
-- SHARED BITS
-- ==========================================================

local function clearChildren(frame: Instance)
	for _, child in frame:GetChildren() do
		if not child:IsA("UIComponent") then
			child:Destroy()
		end
	end
end

local function resultLabel(parent: Instance, layoutOrder: number): TextLabel
	return Components.label({
		Text = "",
		Font = Theme.Font.mono,
		TextSize = Theme.Text.small,
		TextColor3 = Theme.Color.gold,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = layoutOrder,
		Parent = parent,
	})
end

-- ==========================================================
-- STICK
-- ==========================================================

function Screens.Stick(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	Components.label({
		Text = "Send your fighter onto the bamboo. Opponents are matched to your spider, so every bout stays close.",
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 1,
		Parent = body,
	})

	local result = resultLabel(body, 2)

	local listHolder = create("Frame", {
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 3,
		Parent = body,
	}, { Components.list(Enum.FillDirection.Vertical, 6) })

	local function refresh(state)
		clearChildren(listHolder)
		if not state then
			return
		end

		for index, tier in Config.Stick.Tiers do
			local unlocked = state.profile.stickWins >= tier.unlockAtWins

			local row = Components.panel({
				Size = UDim2.new(1, 0, 0, 52),
				BackgroundColor3 = if unlocked then Theme.Color.panelAlt else Theme.Color.panel,
				LayoutOrder = index,
				Parent = listHolder,
			})

			Components.label({
				Text = tier.displayName,
				Font = Theme.Font.medium,
				TextColor3 = if unlocked then Theme.Color.text else Theme.Color.dim,
				Size = UDim2.new(1, -110, 0, 18),
				Position = UDim2.fromOffset(12, 8),
				Parent = row,
			})

			Components.label({
				Text = if unlocked
					then ("win ₱%s  •  lose ₱%s"):format(
						Theme.abbreviate(tier.basePayout),
						Theme.abbreviate(tier.basePayout * Config.Stick.LossPayoutFraction))
					else ("locked — needs %d wins (you have %d)"):format(tier.unlockAtWins, state.profile.stickWins),
				TextSize = Theme.Text.tiny,
				TextColor3 = if unlocked then Theme.Color.sub else Theme.Color.dim,
				Size = UDim2.new(1, -110, 0, 14),
				Position = UDim2.fromOffset(12, 27),
				Parent = row,
			})

			if unlocked then
				Components.button({
					Text = "FIGHT",
					Font = Theme.Font.bold,
					TextSize = Theme.Text.small,
					BackgroundColor3 = Theme.Color.accent,
					TextColor3 = Theme.Color.scrim,
					Size = UDim2.fromOffset(84, 30),
					Position = UDim2.new(1, -96, 0, 11),
					Parent = row,
				}, function()
					local response = ctx.invoke("StickFight", tier.id)
					if not response.ok then
						result.Text = response.err or "?"
						result.TextColor3 = Theme.Color.danger
						return
					end
					result.TextColor3 = if response.won then Theme.Color.accent else Theme.Color.sub
					result.Text = ("%s vs %s  —  %d to %d%s   +₱%s"):format(
						if response.won then "WON" else "LOST",
						tostring(response.opponentName),
						response.playerScore, response.opponentScore,
						if response.crit then "  CRIT!" else "",
						Theme.abbreviate(response.payout))
				end)
			end
		end
	end

	return refresh
end

-- ==========================================================
-- TOWER
-- ==========================================================

function Screens.Tower(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	local info = Components.label({
		Text = "",
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 1,
		Parent = body,
	})

	local result = resultLabel(body, 2)

	local buttons = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 38),
		LayoutOrder = 3,
		Parent = body,
	}, { Components.list(Enum.FillDirection.Horizontal, 8) })

	local function attempt(floor: number?)
		local response = ctx.invoke("TowerFight", floor)
		if not response.ok then
			result.Text = response.err or "?"
			result.TextColor3 = Theme.Color.danger
			return
		end
		result.TextColor3 = if response.won then Theme.Color.accent else Theme.Color.sub
		result.Text = ("Floor %d %s  —  %d to %d%s%s"):format(
			response.floor,
			if response.won then "CLEARED" else "failed",
			response.playerScore, response.opponentScore,
			if response.crit then "  CRIT!" else "",
			if response.payout > 0 then ("   +₱" .. Theme.abbreviate(response.payout)) else "")
	end

	Components.button({
		Text = "CLIMB NEXT FLOOR",
		Font = Theme.Font.bold,
		TextSize = Theme.Text.small,
		BackgroundColor3 = Theme.Color.accent,
		TextColor3 = Theme.Color.scrim,
		Size = UDim2.fromOffset(180, 34),
		Parent = buttons,
	}, function()
		attempt(nil)
	end)

	local replay = Components.button({
		Text = "REPLAY CLEARED FLOOR",
		TextSize = Theme.Text.small,
		Size = UDim2.fromOffset(200, 34),
		Parent = buttons,
	}, function()
		local state = ctx.state()
		if state and state.profile.towerFloor > 0 then
			attempt(state.profile.towerFloor)
		end
	end)

	local function refresh(state)
		if not state then
			return
		end
		local next_ = state.derived.nextTowerFloor
		info.Text = ("Cleared: floor %d of %d.\nNext up: floor %d.\n\nSame fighter as the Stick — equip your best spider in My Spiders first.")
			:format(state.profile.towerFloor, Config.Tower.MaxFloor, next_)
		replay.Visible = state.profile.towerFloor > 0
	end

	return refresh
end

-- ==========================================================
-- HATCH
-- ==========================================================

function Screens.Hatch(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	local reveal = create("Frame", {
		BackgroundColor3 = Theme.Color.panel,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 96),
		LayoutOrder = 1,
		Parent = body,
	}, { Components.corner(Theme.Radius.medium) })

	local revealText = Components.label({
		Text = "Hatch a sac to see what crawls out.",
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.small,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, -20, 1, 0),
		Position = UDim2.fromOffset(10, 0),
		Parent = reveal,
	})

	local listHolder = create("Frame", {
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 2,
		Parent = body,
	}, { Components.list(Enum.FillDirection.Vertical, 6) })

	local function showReveal(spider: Types.Spider)
		clearChildren(reveal)

		Components.spiderThumbnail(spider, {
			Size = UDim2.fromOffset(86, 86),
			Position = UDim2.fromOffset(6, 5),
			BackgroundColor3 = Theme.Color.scrim,
			BackgroundTransparency = 0.5,
			Parent = reveal,
		})

		Components.label({
			Text = SpiderVisual.displayName(spider),
			Font = Theme.Font.bold,
			TextSize = Theme.Text.header,
			Size = UDim2.new(1, -110, 0, 22),
			Position = UDim2.fromOffset(100, 16),
			Parent = reveal,
		})

		Components.label({
			Text = spider.rarity:upper(),
			Font = Theme.Font.bold,
			TextSize = Theme.Text.small,
			TextColor3 = Theme.rarityColor(spider.rarity),
			Size = UDim2.new(1, -110, 0, 16),
			Position = UDim2.fromOffset(100, 40),
			Parent = reveal,
		})

		Components.label({
			Text = ("POW %d   GRD %d   SPD %d"):format(spider.stats.power, spider.stats.guard, spider.stats.speed),
			Font = Theme.Font.mono,
			TextSize = Theme.Text.small,
			TextColor3 = Theme.Color.sub,
			Size = UDim2.new(1, -110, 0, 16),
			Position = UDim2.fromOffset(100, 60),
			Parent = reveal,
		})
	end

	local function refresh(state)
		clearChildren(listHolder)
		if not state then
			return
		end

		local full = state.derived.usedSlots >= state.derived.maxSlots

		for index, sacId in SAC_ORDER do
			local sac = Config.EggSacs[sacId]
			local locked = state.profile.rebirths < sac.unlockAtRebirth
			local affordable = state.profile.pesos >= sac.cost
			local usable = not locked and affordable and not full

			local row = Components.panel({
				Size = UDim2.new(1, 0, 0, 52),
				BackgroundColor3 = if locked then Theme.Color.panel else Theme.Color.panelAlt,
				LayoutOrder = index,
				Parent = listHolder,
			})

			Components.label({
				Text = sac.displayName,
				Font = Theme.Font.medium,
				TextColor3 = if locked then Theme.Color.dim else Theme.Color.text,
				Size = UDim2.new(1, -110, 0, 18),
				Position = UDim2.fromOffset(12, 8),
				Parent = row,
			})

			local subtitle
			if locked then
				subtitle = ("locked — needs rebirth %d"):format(sac.unlockAtRebirth)
			else
				subtitle = ("₱%s"):format(Theme.abbreviate(sac.cost))
				if full then
					subtitle ..= "   — web is full"
				elseif not affordable then
					subtitle ..= "   — not enough pesos"
				end
			end

			Components.label({
				Text = subtitle,
				TextSize = Theme.Text.tiny,
				TextColor3 = if usable then Theme.Color.gold else Theme.Color.dim,
				Size = UDim2.new(1, -110, 0, 14),
				Position = UDim2.fromOffset(12, 27),
				Parent = row,
			})

			Components.button({
				Text = "HATCH",
				Font = Theme.Font.bold,
				TextSize = Theme.Text.small,
				BackgroundColor3 = if usable then Theme.Color.gold else Theme.Color.raised,
				TextColor3 = if usable then Theme.Color.scrim else Theme.Color.dim,
				Size = UDim2.fromOffset(84, 30),
				Position = UDim2.new(1, -96, 0, 11),
				Parent = row,
			}, function()
				local response = ctx.invoke("Hatch", sacId)
				if not response.ok then
					ctx.toast(response.err or "Could not hatch.", "warn")
					return
				end
				showReveal(response.spider)
			end)
		end
	end

	return refresh
end

-- ==========================================================
-- COLLECTION
-- ==========================================================

function Screens.Collection(ctx, body: Frame)
	local selectedUid: string? = nil

	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	local header = Components.label({
		Text = "",
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.small,
		LayoutOrder = 1,
		Parent = body,
	})

	local actions = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = 2,
		Parent = body,
	}, { Components.list(Enum.FillDirection.Horizontal, 8) })

	local equipButton = Components.button({
		Text = "EQUIP",
		Font = Theme.Font.bold,
		TextSize = Theme.Text.small,
		BackgroundColor3 = Theme.Color.accent,
		TextColor3 = Theme.Color.scrim,
		Size = UDim2.fromOffset(120, 32),
		Visible = false,
		Parent = actions,
	}, function()
		if not selectedUid then return end
		local response = ctx.invoke("Equip", selectedUid)
		if not response.ok then
			ctx.toast(response.err or "Could not equip.", "warn")
		end
	end)

	local sellButton = Components.button({
		Text = "SELL",
		TextSize = Theme.Text.small,
		BackgroundColor3 = Theme.Color.danger,
		TextColor3 = Theme.Color.text,
		Size = UDim2.fromOffset(120, 32),
		Visible = false,
		Parent = actions,
	}, function()
		if not selectedUid then return end
		local response = ctx.invoke("SellSpider", selectedUid)
		if not response.ok then
			ctx.toast(response.err or "Could not sell.", "warn")
			return
		end
		ctx.toast(("Sold for ₱%s"):format(Theme.abbreviate(response.value)), "success")
		selectedUid = nil
	end)

	local scroll = Components.scroll({
		Size = UDim2.new(1, 0, 1, -80),
		LayoutOrder = 3,
		Parent = body,
	})
	Components.grid(UDim2.fromOffset(112, 112), 8).Parent = scroll

	local refresh
	refresh = function(state)
		clearChildren(scroll)
		if not state then
			return
		end

		header.Text = ("%d of %d slots used   •   click a spider to select it")
			:format(state.derived.usedSlots, state.derived.maxSlots)

		-- A selected spider can vanish (sold, fused). Clear the selection
		-- rather than leaving buttons pointing at something that no longer exists.
		local stillExists = false
		for _, spider in state.profile.spiders do
			if spider.uid == selectedUid then
				stillExists = true
				break
			end
		end
		if not stillExists then
			selectedUid = nil
		end

		equipButton.Visible = selectedUid ~= nil and selectedUid ~= state.derived.equippedUid
		sellButton.Visible = selectedUid ~= nil and #state.profile.spiders > 1

		for index, spider in state.profile.spiders do
			local card = Components.spiderCard(
				spider,
				spider.uid == selectedUid,
				spider.uid == state.derived.equippedUid,
				function()
					selectedUid = if selectedUid == spider.uid then nil else spider.uid
					refresh(ctx.state())
				end
			)
			card.LayoutOrder = index
			card.Parent = scroll
		end
	end

	return refresh
end

-- ==========================================================
-- FUSION
-- ==========================================================

function Screens.Fusion(ctx, body: Frame)
	local pickA: string? = nil
	local pickB: string? = nil

	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	Components.label({
		Text = ("Fuse two spiders into one stronger spider. %d%% chance to jump a rarity tier, %d%% chance of a mutation. Both parents are consumed.")
			:format(Config.Fusion.TierUpChance * 100, Config.Fusion.MutationChance * 100),
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 1,
		Parent = body,
	})

	local status = Components.label({
		Text = "Pick two spiders below.",
		Font = Theme.Font.mono,
		TextSize = Theme.Text.small,
		TextColor3 = Theme.Color.gold,
		LayoutOrder = 2,
		Parent = body,
	})

	local fuseButton = Components.button({
		Text = "FUSE",
		Font = Theme.Font.bold,
		TextSize = Theme.Text.small,
		BackgroundColor3 = Theme.Color.purple,
		TextColor3 = Theme.Color.scrim,
		Size = UDim2.fromOffset(140, 32),
		Visible = false,
		LayoutOrder = 3,
		Parent = body,
	}, function()
		if not pickA or not pickB then return end
		local response = ctx.invoke("Fuse", pickA, pickB)
		if not response.ok then
			ctx.toast(response.err or "Could not fuse.", "warn")
			return
		end
		pickA, pickB = nil, nil
		local extra = ""
		if response.tieredUp then extra ..= "  TIER UP!" end
		if response.mutated then extra ..= "  MUTATED!" end
		ctx.toast(("Fused into %s [%s]%s"):format(
			SpiderVisual.displayName(response.spider), response.spider.rarity, extra), "success")
	end)

	local scroll = Components.scroll({
		Size = UDim2.new(1, 0, 1, -110),
		LayoutOrder = 4,
		Parent = body,
	})
	Components.grid(UDim2.fromOffset(112, 112), 8).Parent = scroll

	local refresh
	refresh = function(state)
		clearChildren(scroll)
		if not state then
			return
		end

		local byUid: { [string]: Types.Spider } = {}
		for _, spider in state.profile.spiders do
			byUid[spider.uid] = spider
		end

		-- Drop picks that no longer exist.
		if pickA and not byUid[pickA] then pickA = nil end
		if pickB and not byUid[pickB] then pickB = nil end

		if pickA and pickB then
			-- Cost formula mirrors SpiderService.fusionCost. The server is still
			-- the authority -- this is a preview so the player isn't guessing.
			local orderA = Config.Rarities[byUid[pickA].rarity].order
			local orderB = Config.Rarities[byUid[pickB].rarity].order
			local better = math.max(orderA, orderB)
			local cost = math.floor(Config.Fusion.BaseCost + Config.Fusion.CostPerRarityOrder * (better ^ 2))
			local affordable = state.profile.bugs >= cost
			status.Text = ("%s  +  %s   →   costs %d bugs%s"):format(
				byUid[pickA].rarity, byUid[pickB].rarity, cost,
				if affordable then "" else "   (you have " .. state.profile.bugs .. ")")
			status.TextColor3 = if affordable then Theme.Color.gold else Theme.Color.danger
			fuseButton.Visible = affordable
		elseif pickA then
			status.Text = "Pick a second spider."
			status.TextColor3 = Theme.Color.sub
			fuseButton.Visible = false
		else
			status.Text = "Pick two spiders below."
			status.TextColor3 = Theme.Color.sub
			fuseButton.Visible = false
		end

		for index, spider in state.profile.spiders do
			local chosen = (spider.uid == pickA) or (spider.uid == pickB)
			local card = Components.spiderCard(spider, chosen, spider.uid == state.derived.equippedUid, function()
				if spider.uid == pickA then
					pickA = pickB
					pickB = nil
				elseif spider.uid == pickB then
					pickB = nil
				elseif not pickA then
					pickA = spider.uid
				elseif not pickB then
					pickB = spider.uid
				else
					-- Both slots taken: replace the second pick.
					pickB = spider.uid
				end
				refresh(ctx.state())
			end)
			card.LayoutOrder = index
			card.Parent = scroll
		end
	end

	return refresh
end

-- ==========================================================
-- REBIRTH
-- ==========================================================

function Screens.Rebirth(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 10).Parent = body

	local summary = Components.label({
		Text = "",
		TextColor3 = Theme.Color.text,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 1,
		Parent = body,
	})

	Components.label({
		Text = ("Kept: rebirth count, lifetime pesos, Stick win record%s.\nReset: pesos, bugs, your collection%s.")
			:format(
				if Config.Rebirth.KeepMutatedSpiders then ", mutated spiders" else "",
				if Config.Rebirth.KeepTowerProgress then "" else ", Tower floors"),
		TextColor3 = Theme.Color.sub,
		TextSize = Theme.Text.tiny,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 2,
		Parent = body,
	})

	local confirm = Components.button({
		Text = "REBIRTH",
		Font = Theme.Font.bold,
		BackgroundColor3 = Theme.Color.gold,
		TextColor3 = Theme.Color.scrim,
		Size = UDim2.fromOffset(160, 36),
		LayoutOrder = 3,
		Parent = body,
	}, function()
		local response = ctx.invoke("Rebirth")
		if not response.ok then
			ctx.toast(response.err or "Cannot rebirth yet.", "warn")
			return
		end
		ctx.toast(("Rebirth %d! Earnings now x%.2f"):format(response.rebirths, response.multiplier), "success")
	end)

	local function refresh(state)
		if not state then
			return
		end
		local cost = state.derived.rebirthCost
		summary.Text = ("Rebirth %d of %d\nEarnings multiplier: x%.2f\n\nNext rebirth costs ₱%s. You have ₱%s.")
			:format(
				state.profile.rebirths, Config.Rebirth.MaxRebirths,
				state.derived.earningsMultiplier,
				Theme.abbreviate(cost), Theme.abbreviate(state.profile.pesos))

		local ready = state.derived.canRebirth
		confirm.BackgroundColor3 = if ready then Theme.Color.gold else Theme.Color.raised
		confirm.TextColor3 = if ready then Theme.Color.scrim else Theme.Color.dim
	end

	return refresh
end

return Screens
