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
	Rewards = "Rewards",
	Shop = "Shop",
}

-- Nav bar order. Config dictionaries have no guaranteed order, so anything
-- the player sees in a list needs an explicit one.
Screens.order = { "Stick", "Tower", "Hatch", "Collection", "Fusion", "Rewards", "Shop", "Rebirth" }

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
					then ("win $%s  •  lose $%s"):format(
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
					result.Text = ("%s vs %s  —  %d to %d%s   +$%s"):format(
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
			if response.payout > 0 then ("   +$" .. Theme.abbreviate(response.payout)) else "")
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

		-- ---- free egg ----
		local freeEgg = state.derived.freeEgg
		if freeEgg then
			local ready = freeEgg.stored > 0
			local freeRow = Components.panel({
				Size = UDim2.new(1, 0, 0, 52),
				BackgroundColor3 = if ready then Theme.Color.panelAlt else Theme.Color.panel,
				LayoutOrder = 0,
				Parent = listHolder,
			})

			Components.outlineLabel({
				Text = ("FREE EGG   %d/%d"):format(freeEgg.stored, freeEgg.max),
				TextSize = Theme.Text.body,
				TextXAlignment = Enum.TextXAlignment.Left,
				Size = UDim2.new(1, -110, 0, 18),
				Position = UDim2.fromOffset(12, 8),
				Parent = freeRow,
			})

			Components.label({
				Text = if freeEgg.full
					then "storage full — claim one to restart the timer"
					else ("next in %s"):format(Theme.clock(freeEgg.secondsLeft)),
				TextSize = Theme.Text.tiny,
				TextColor3 = if freeEgg.full then Theme.Color.danger else Theme.Color.sub,
				Size = UDim2.new(1, -110, 0, 14),
				Position = UDim2.fromOffset(12, 28),
				Parent = freeRow,
			})

			Components.button({
				Text = "CLAIM",
				TextSize = Theme.Text.small,
				BackgroundColor3 = if ready then Theme.Color.btnPrimary else Theme.Color.raised,
				TextColor3 = if ready then Theme.Color.text else Theme.Color.dim,
				Size = UDim2.fromOffset(84, 30),
				Position = UDim2.new(1, -96, 0, 11),
				Parent = freeRow,
			}, function()
				local response = ctx.invoke("ClaimFreeEgg")
				if not response.ok then
					ctx.toast(response.err or "No free eggs yet.", "warn")
					return
				end
				showReveal(response.spider)
			end)
		end

		for index, sacId in SAC_ORDER do
			local sac = Config.EggSacs[sacId]
			local locked = state.profile.rebirths < sac.unlockAtRebirth
			local affordable = state.profile.cash >= sac.cost
			local usable = not locked and affordable and not full

			-- Stride of 100 so the odds table for this sac can slot in at
			-- index*100 + 1, directly beneath its own row. With LayoutOrder =
			-- index the odds all sorted AFTER every sac and the player could
			-- not tell which percentages belonged to which sac -- which for a
			-- disclosure surface is the same as not disclosing them.
			local row = Components.panel({
				Size = UDim2.new(1, 0, 0, 52),
				BackgroundColor3 = if locked then Theme.Color.panel else Theme.Color.panelAlt,
				LayoutOrder = index * 100,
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
				subtitle = ("$%s"):format(Theme.abbreviate(sac.cost))
				if full then
					subtitle ..= "   — web is full"
				elseif not affordable then
					subtitle ..= "   — not enough cash"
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

			-- Odds disclosure. Required to be visible BEFORE the player can
			-- reach a purchase, so it is rendered inline with every sac
			-- rather than hidden behind a tooltip. Server-supplied.
			local odds = state.derived.hatchOdds and state.derived.hatchOdds[sacId]
			if odds and #odds > 0 and not locked then
				local table_ = Components.oddsTable(odds, {
					LayoutOrder = index * 100 + 1,
					BackgroundColor3 = Theme.Color.panel,
					Parent = listHolder,
				})
				-- Name the sac on the table itself. "HATCH CHANCES" alone is
				-- ambiguous the moment there is more than one sac on screen.
				local heading = table_:FindFirstChildWhichIsA("TextLabel")
				if heading then
					heading.Text = ("%s — HATCH CHANCES"):format(sac.displayName:upper())
				end
			end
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
		ctx.toast(("Sold for $%s"):format(Theme.abbreviate(response.value)), "success")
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
		Text = ("Kept: rebirth count, lifetime cash, Stick win record%s.\nReset: cash, bugs, your collection%s.")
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
		summary.Text = ("Rebirth %d of %d\nEarnings multiplier: x%.2f\n\nNext rebirth costs $%s. You have $%s.")
			:format(
				state.profile.rebirths, Config.Rebirth.MaxRebirths,
				state.derived.earningsMultiplier,
				Theme.abbreviate(cost), Theme.abbreviate(state.profile.cash))

		local ready = state.derived.canRebirth
		confirm.BackgroundColor3 = if ready then Theme.Color.gold else Theme.Color.raised
		confirm.TextColor3 = if ready then Theme.Color.scrim else Theme.Color.dim
	end

	return refresh
end

-- ==========================================================
-- REWARDS  (daily streak / playtime chests / codes)
-- ==========================================================

function Screens.Rewards(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	local scroller = Components.scroll({ Parent = body, Size = UDim2.new(1, 0, 1, 0) })
	local holder = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = scroller,
	}, { Components.list(Enum.FillDirection.Vertical, 8) })

	local function sectionHeader(text: string, order: number)
		Components.outlineLabel({
			Text = text,
			TextSize = Theme.Text.header,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 24),
			LayoutOrder = order,
			Parent = holder,
		})
	end

	local function refresh(state)
		clearChildren(holder)
		if not state then
			return
		end

		-- ---------- daily streak ----------
		local daily = state.derived.daily
		sectionHeader("DAILY STREAK", 1)

		local dailyPanel = Components.panel({
			Size = UDim2.new(1, 0, 0, 92),
			LayoutOrder = 2,
			Parent = holder,
		})

		Components.outlineLabel({
			Text = ("Day %d  •  streak %d"):format(daily.nextDay, daily.streak),
			TextSize = Theme.Text.body,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -140, 0, 20),
			Position = UDim2.fromOffset(12, 10),
			Parent = dailyPanel,
		})

		Components.label({
			Text = ("$%s  +  %s Bugs"):format(Theme.abbreviate(daily.nextCash), Theme.abbreviate(daily.nextBugs)),
			TextSize = Theme.Text.small,
			TextColor3 = Theme.Color.gold,
			Size = UDim2.new(1, -140, 0, 16),
			Position = UDim2.fromOffset(12, 32),
			Parent = dailyPanel,
		})

		Components.label({
			Text = if daily.claimable
				then "ready to claim"
				else ("next in %s"):format(Theme.clock(daily.secondsLeft)),
			TextSize = Theme.Text.tiny,
			TextColor3 = if daily.claimable then Theme.Color.accent else Theme.Color.sub,
			Size = UDim2.new(1, -140, 0, 14),
			Position = UDim2.fromOffset(12, 52),
			Parent = dailyPanel,
		})

		Components.button({
			Text = if daily.claimable then "CLAIM" else "WAIT",
			TextSize = Theme.Text.body,
			BackgroundColor3 = if daily.claimable then Theme.Color.btnPrimary else Theme.Color.raised,
			TextColor3 = if daily.claimable then Theme.Color.text else Theme.Color.dim,
			Size = UDim2.fromOffset(110, 40),
			Position = UDim2.new(1, -122, 0, 26),
			Parent = dailyPanel,
		}, function()
			local response = ctx.invoke("ClaimDaily")
			if not response.ok then
				ctx.toast(response.err or "Not yet.", "warn")
				return
			end
			ctx.toast(("Day %d: %s"):format(response.day, response.summary), "success")
		end)

		-- ---------- playtime chests ----------
		sectionHeader("PLAYTIME CHESTS", 3)

		local playtime = state.derived.playtime
		if playtime then
			for _, entry in ipairs(playtime.entries) do
				local row = Components.panel({
					Size = UDim2.new(1, 0, 0, 48),
					BackgroundColor3 = if entry.claimable then Theme.Color.panelAlt else Theme.Color.panel,
					LayoutOrder = 3 + entry.index,
					Parent = holder,
				})

				Components.outlineLabel({
					Text = ("%d MIN"):format(entry.minutes),
					TextSize = Theme.Text.body,
					TextColor3 = if entry.claimed then Theme.Color.dim else Theme.Color.text,
					TextXAlignment = Enum.TextXAlignment.Left,
					Size = UDim2.new(1, -120, 0, 18),
					Position = UDim2.fromOffset(12, 6),
					Parent = row,
				})

				local status
				if entry.claimed then
					status = "claimed"
				elseif entry.claimable then
					status = ("$%s + %s Bugs"):format(Theme.abbreviate(entry.cash), Theme.abbreviate(entry.bugs))
				else
					status = ("%s to go"):format(Theme.clock(entry.secondsLeft))
				end

				Components.label({
					Text = status,
					TextSize = Theme.Text.tiny,
					TextColor3 = if entry.claimable then Theme.Color.gold else Theme.Color.sub,
					Size = UDim2.new(1, -120, 0, 14),
					Position = UDim2.fromOffset(12, 26),
					Parent = row,
				})

				Components.button({
					Text = if entry.claimed then "DONE" elseif entry.claimable then "OPEN" else "LOCKED",
					TextSize = Theme.Text.small,
					BackgroundColor3 = if entry.claimable then Theme.Color.btnGold else Theme.Color.raised,
					TextColor3 = if entry.claimable then Theme.Color.scrim else Theme.Color.dim,
					Size = UDim2.fromOffset(96, 30),
					Position = UDim2.new(1, -108, 0, 9),
					Parent = row,
				}, function()
					local response = ctx.invoke("ClaimPlaytime", entry.index)
					if not response.ok then
						ctx.toast(response.err or "Not ready.", "warn")
						return
					end
					ctx.toast(("%d min chest: %s"):format(response.minutes, response.summary), "success")
				end)
			end
		end

		-- ---------- codes ----------
		sectionHeader("CODES", 50)

		local codePanel = Components.panel({
			Size = UDim2.new(1, 0, 0, 76),
			LayoutOrder = 51,
			Parent = holder,
		})

		local box = create("TextBox", {
			Size = UDim2.new(1, -140, 0, 36),
			Position = UDim2.fromOffset(12, 10),
			BackgroundColor3 = Theme.Color.line,
			BorderSizePixel = 0,
			Font = Theme.Font.regular,
			TextSize = Theme.Text.body,
			TextColor3 = Theme.Color.text,
			PlaceholderText = "enter a code",
			PlaceholderColor3 = Theme.Color.dim,
			ClearTextOnFocus = false,
			Text = "",
			Parent = codePanel,
		}, {
			Components.corner(Theme.Radius.small),
			Components.stroke(Theme.Color.outline, Theme.Stroke.thin),
		})

		Components.label({
			Text = ("%d code%s you have not used"):format(
				state.derived.unusedCodes,
				if state.derived.unusedCodes == 1 then "" else "s"),
			TextSize = Theme.Text.tiny,
			TextColor3 = Theme.Color.sub,
			Size = UDim2.new(1, -24, 0, 14),
			Position = UDim2.fromOffset(12, 50),
			Parent = codePanel,
		})

		Components.button({
			Text = "REDEEM",
			TextSize = Theme.Text.small,
			BackgroundColor3 = Theme.Color.btnPrimary,
			Size = UDim2.fromOffset(110, 36),
			Position = UDim2.new(1, -122, 0, 10),
			Parent = codePanel,
		}, function()
			local typed = box.Text
			local response = ctx.invoke("RedeemCode", typed)
			if not response.ok then
				ctx.toast(response.err or "Invalid code.", "warn")
				return
			end
			box.Text = ""
			ctx.toast(("Code accepted: %s"):format(response.summary), "success")
		end)
	end

	return refresh
end

-- ==========================================================
-- SHOP
-- ==========================================================
-- Every assetId is 0 until the passes and products are actually created on
-- the Roblox site, so every button here renders as SOON rather than firing a
-- prompt that would error. The server refuses a 0-id purchase too -- the
-- client-side greying out is a courtesy, not the check.

function Screens.Shop(ctx, body: Frame)
	Components.list(Enum.FillDirection.Vertical, 8).Parent = body

	local scroller = Components.scroll({ Parent = body, Size = UDim2.new(1, 0, 1, 0) })
	local holder = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = scroller,
	}, { Components.list(Enum.FillDirection.Vertical, 8) })

	local function row(order: number, title: string, subtitle: string, buttonText: string, enabled: boolean, onClick)
		local panel = Components.panel({
			Size = UDim2.new(1, 0, 0, 56),
			BackgroundColor3 = if enabled then Theme.Color.panelAlt else Theme.Color.panel,
			LayoutOrder = order,
			Parent = holder,
		})

		Components.outlineLabel({
			Text = title,
			TextSize = Theme.Text.body,
			TextColor3 = if enabled then Theme.Color.text else Theme.Color.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -130, 0, 18),
			Position = UDim2.fromOffset(12, 8),
			Parent = panel,
		})

		Components.label({
			Text = subtitle,
			TextSize = Theme.Text.tiny,
			TextColor3 = Theme.Color.sub,
			TextWrapped = true,
			Size = UDim2.new(1, -130, 0, 26),
			Position = UDim2.fromOffset(12, 26),
			Parent = panel,
		})

		Components.button({
			Text = buttonText,
			TextSize = Theme.Text.small,
			BackgroundColor3 = if enabled then Theme.Color.btnGold else Theme.Color.raised,
			TextColor3 = if enabled then Theme.Color.scrim else Theme.Color.dim,
			Size = UDim2.fromOffset(106, 34),
			Position = UDim2.new(1, -118, 0, 11),
			Parent = panel,
		}, onClick)
	end

	local function refresh(state)
		clearChildren(holder)
		if not state then
			return
		end

		-- Read from state, never invoke from inside refresh(). refresh runs on
		-- every server push, so a remote call here re-triggers the very push
		-- that called it.
		local shop = state.derived.shop
		if not shop then
			Components.label({
				Text = "Shop unavailable right now.",
				TextColor3 = Theme.Color.danger,
				Size = UDim2.new(1, 0, 0, 24),
				Parent = holder,
			})
			return
		end

		Components.outlineLabel({
			Text = "GAMEPASSES",
			TextSize = Theme.Text.header,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 24),
			LayoutOrder = 1,
			Parent = holder,
		})

		for index, pass in ipairs(shop.passes) do
			local owned = pass.owned
			local enabled = pass.available and not owned
			row(
				1 + index,
				pass.displayName,
				pass.description,
				if owned then "OWNED" elseif pass.available then ("R$ " .. tostring(pass.priceHint)) else "SOON",
				enabled,
				function()
					local r = ctx.invoke("PromptPurchase", "Pass", pass.id)
					if not r.ok then
						ctx.toast(r.err or "Not available.", "warn")
					end
				end
			)
		end

		Components.outlineLabel({
			Text = "CURRENCY",
			TextSize = Theme.Text.header,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 24),
			LayoutOrder = 40,
			Parent = holder,
		})

		for index, product in ipairs(shop.products) do
			row(
				40 + index,
				product.displayName,
				if product.grantCash > 0
					then "Spendable on egg sacs. Hatch chances are shown on the Egg Sacs screen."
					else "Spendable on fusion. No random outcome.",
				if product.available then ("R$ " .. tostring(product.priceHint)) else "SOON",
				product.available,
				function()
					local r = ctx.invoke("PromptPurchase", "Product", product.id)
					if not r.ok then
						ctx.toast(r.err or "Not available.", "warn")
					end
				end
			)
		end

		-- Shown when Roblox has told us this account may not be sold paid
		-- random items. Saying so plainly is better than silently hiding
		-- half the shop and letting them think it is a bug.
		if shop.randomRestricted then
			Components.label({
				Text = "Some currency packs are unavailable on this account.",
				TextSize = Theme.Text.tiny,
				TextColor3 = Theme.Color.sub,
				TextWrapped = true,
				Size = UDim2.new(1, 0, 0, 32),
				LayoutOrder = 90,
				Parent = holder,
			})
		end
	end

	return refresh
end


return Screens
