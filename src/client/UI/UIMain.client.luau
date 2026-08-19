--!strict
--[[
	UIMain  *** PLACEHOLDER LAYOUT, REAL WIRING ***
	-----------------------------------------------
	Builds the HUD, the modal shell, and the screen manager, then connects
	everything to the server.

	THE ONE IDEA TO KEEP: there is a single source of truth, `state`, and it
	comes from the server. Anything the player sees is rendered from it. The
	client never adds up currency, never decides a fight, never predicts a
	price. When the server pushes ProfileUpdated, the UI redraws.

	That is why an exploiter can edit this entire file and gain nothing: the
	worst they can do is lie to themselves about what's on their own screen.

	FOR THE UI DESIGNER: replace the layout freely. Keep the state flow.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Theme = require(script.Parent.Theme)
local Components = require(script.Parent.Components)
local Screens = require(script.Parent.Screens)

local create = Components.create
local player = Players.LocalPlayer

-- The single source of truth. Everything renders from this.
local state: any = nil

-- ==========================================================
-- SERVER CALLS
-- ==========================================================

-- Always returns a table with .ok, even when the network fails, so no caller
-- ever has to nil-check before reading response.ok.
local function invoke(name: string, ...): any
	local args = table.pack(...)
	local ok, response = pcall(function()
		return Net.func(name):InvokeServer(table.unpack(args, 1, args.n))
	end)

	if not ok then
		warn(("[UI] %s failed: %s"):format(name, tostring(response)))
		return { ok = false, err = "Connection problem. Try again." }
	end
	if typeof(response) ~= "table" then
		return { ok = false, err = "Unexpected response from server." }
	end
	return response
end

-- ==========================================================
-- ROOT
-- ==========================================================

local gui = create("ScreenGui", {
	Name = "SpiderStickUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

-- ==========================================================
-- HUD
-- ==========================================================

local hud = create("Frame", {
	Name = "HUD",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Parent = gui,
})

local currencyBar = create("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(340, 40),
	Position = UDim2.fromOffset(14, 14),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Horizontal, 8) })

-- Plain glyphs, not emoji. Emoji fall back to whatever the font has and
-- rendered as an unrelated symbol on the first pass -- not worth the risk.
local cashChip, cashValue = Components.currencyChip("Cash", "$")
cashChip.LayoutOrder = 1
cashChip.Parent = currencyBar
local bugsChip, bugsValue = Components.currencyChip("Bugs", "*")
bugsChip.LayoutOrder = 2
bugsChip.Parent = currencyBar

-- Left column, under the currency chips: who is fighting and what the
-- multipliers currently are. Moved off the top-right so the leaderboard can
-- live there, the way it does in every game in this genre.
local infoPanel = Components.panel({
	Size = UDim2.fromOffset(340, 74),
	Position = UDim2.fromOffset(14, 60),
	BackgroundColor3 = Theme.Color.panel,
	Parent = hud,
})

local fighterLabel = Components.label({
	Text = "—",
	Font = Theme.Font.medium,
	TextSize = Theme.Text.small,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Size = UDim2.new(1, -20, 0, 16),
	Position = UDim2.fromOffset(10, 8),
	Parent = infoPanel,
})

local multiplierLabel = Components.label({
	Text = "",
	TextSize = Theme.Text.tiny,
	TextColor3 = Theme.Color.sub,
	Font = Theme.Font.mono,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Size = UDim2.new(1, -20, 0, 14),
	Position = UDim2.fromOffset(10, 26),
	Parent = infoPanel,
})

local passiveLabel = Components.label({
	Text = "",
	TextSize = Theme.Text.tiny,
	TextColor3 = Theme.Color.sub,
	Font = Theme.Font.mono,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Size = UDim2.new(1, -20, 0, 14),
	Position = UDim2.fromOffset(10, 40),
	Parent = infoPanel,
})

local saveWarning = Components.label({
	Text = "",
	TextSize = Theme.Text.tiny,
	TextColor3 = Theme.Color.danger,
	Font = Theme.Font.bold,
	Size = UDim2.new(1, -20, 0, 12),
	Position = UDim2.fromOffset(10, 54),
	Parent = infoPanel,
})

-- ==========================================================
-- TOASTS
-- ==========================================================

local toastHolder = create("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0),
	Size = UDim2.fromOffset(460, 200),
	Position = UDim2.new(0.5, 0, 0, 78),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Center) })

local function toast(message: string, kind: string?)
	local color = Theme.Color.text
	if kind == "success" then
		color = Theme.Color.accent
	elseif kind == "warn" then
		color = Theme.Color.danger
	end

	local card = Components.panel({
		Size = UDim2.new(1, 0, 0, 32),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Color.panel,
		BackgroundTransparency = 0.06,
		Parent = toastHolder,
	})
	Components.stroke(color).Parent = card
	Components.padding(8).Parent = card

	local label = Components.label({
		Text = message,
		TextColor3 = color,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		Parent = card,
	})

	task.delay(4, function()
		if not card.Parent then
			return
		end
		local info = TweenInfo.new(0.35)
		TweenService:Create(card, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(label, info, { TextTransparency = 1 }):Play()
		task.wait(0.4)
		card:Destroy()
	end)
end

-- ==========================================================
-- MODAL SHELL
-- ==========================================================

local overlay = create("TextButton", {
	Name = "Overlay",
	Text = "",
	AutoButtonColor = false,
	BackgroundColor3 = Theme.Color.scrim,
	BackgroundTransparency = 0.45,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	Visible = false,
	ZIndex = 5,
	Parent = gui,
})

local modal = Components.panel({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(660, 470),
	BackgroundColor3 = Theme.Color.panel,
	ZIndex = 6,
	Parent = overlay,
})
Components.stroke(Theme.Color.line).Parent = modal

local modalTitle = Components.label({
	Text = "",
	Font = Theme.Font.bold,
	TextSize = Theme.Text.title,
	Size = UDim2.new(1, -60, 0, 26),
	Position = UDim2.fromOffset(Theme.Pad + 4, Theme.Pad),
	ZIndex = 7,
	Parent = modal,
})

local bodyHolder = create("Frame", {
	Name = "Body",
	BackgroundTransparency = 1,
	-- Without this the scrolling content renders straight through the bottom
	-- of the modal and out over the 3D world. ScrollingFrame clips its own
	-- canvas, but the holder around it does not clip by default.
	ClipsDescendants = true,
	Size = UDim2.new(1, -(Theme.Pad * 2 + 8), 1, -(Theme.Pad * 2 + 34)),
	Position = UDim2.fromOffset(Theme.Pad + 4, Theme.Pad + 34),
	ZIndex = 7,
	Parent = modal,
})

local openName: string? = nil
local screenFrames: { [string]: Frame } = {}
local screenRefreshers: { [string]: (any) -> () } = {}

local function closeScreen()
	openName = nil
	overlay.Visible = false
	for _, frame in screenFrames do
		frame.Visible = false
	end
end

local function openScreen(name: string)
	if not screenFrames[name] then
		warn("[UI] no such screen: " .. tostring(name))
		return
	end

	-- Tapping the same zone again closes it, which is what players expect.
	if openName == name then
		closeScreen()
		return
	end

	openName = name
	overlay.Visible = true
	modalTitle.Text = Screens.titles[name] or name

	for screenName, frame in screenFrames do
		frame.Visible = (screenName == name)
	end

	local refresh = screenRefreshers[name]
	if refresh then
		refresh(state)
	end
end

local closeButton = Components.button({
	Text = "X",
	Font = Theme.Font.bold,
	TextSize = Theme.Text.header,
	BackgroundColor3 = Theme.Color.raised,
	Size = UDim2.fromOffset(30, 30),
	Position = UDim2.new(1, -(Theme.Pad + 26), 0, Theme.Pad),
	ZIndex = 8,
	Parent = modal,
}, closeScreen)

-- Clicking the dimmed background closes. Clicking the panel must NOT, so the
-- modal swallows the click before it reaches the overlay.
overlay.Activated:Connect(closeScreen)
Components.button({
	Text = "",
	AutoButtonColor = false,
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	ZIndex = 6,
	Parent = modal,
})

-- ==========================================================
-- BUILD SCREENS
-- ==========================================================

local ctx = {
	state = function()
		return state
	end,
	invoke = invoke,
	toast = toast,
	open = openScreen,
	close = closeScreen,
}

for _, name in Screens.order do
	local builder = (Screens :: any)[name]
	if typeof(builder) ~= "function" then
		warn("[UI] Screens." .. name .. " is missing")
		continue
	end

	local frame = create("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 7,
		Parent = bodyHolder,
	})

	screenFrames[name] = frame
	screenRefreshers[name] = builder(ctx, frame)
end

-- ==========================================================
-- NAVIGATION
-- ==========================================================
-- Two groups, deliberately split by how often they are used:
--
--   BOTTOM BAR -- the loop. Fight, climb, hatch. Big, centre-bottom,
--                 reachable with a thumb on mobile.
--   RIGHT RAIL -- everything else. Meta screens you visit between runs.
--
-- The world ProximityPrompts still open the same screens; this is the
-- always-available path so nothing is unreachable while the world is
-- placeholder geometry.

local ACTION_BUTTONS = {
	{ name = "Stick", label = "STICK", fill = Theme.Color.btnPrimary },
	{ name = "Tower", label = "TOWER", fill = Theme.Color.blue },
	{ name = "Hatch", label = "HATCH", fill = Theme.Color.btnGold },
}

local actionBar = create("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -18),
	Size = UDim2.fromOffset(3 * 124, 54),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Horizontal, 10, Enum.HorizontalAlignment.Center) })

for index, entry in ipairs(ACTION_BUTTONS) do
	Components.button({
		Text = entry.label,
		TextSize = Theme.Text.title,
		BackgroundColor3 = entry.fill,
		Size = UDim2.fromOffset(114, 54),
		LayoutOrder = index,
		Parent = actionBar,
	}, function()
		openScreen(entry.name)
	end)
end

local RAIL_BUTTONS = {
	{ name = "Rewards",    label = "REWARDS", fill = Theme.Color.orange },
	{ name = "Shop",       label = "SHOP",    fill = Theme.Color.purple },
	{ name = "Collection", label = "SPIDERS", fill = Theme.Color.btnNeutral },
	{ name = "Fusion",     label = "FUSION",  fill = Theme.Color.blue },
	{ name = "Rebirth",    label = "REBIRTH", fill = Theme.Color.danger },
}

local rail = create("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -14, 0.5, 60),
	Size = UDim2.fromOffset(66, #RAIL_BUTTONS * 70),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Vertical, 8) })

-- Kept so renderHud can update the notification badges without rebuilding
-- the rail, which would eat the player's click if they happened to be
-- pressing a button on the frame it rebuilt.
local railButtons: { [string]: TextButton } = {}

for index, entry in ipairs(RAIL_BUTTONS) do
	local button = Components.railButton({
		Label = entry.label,
		Fill = entry.fill,
		Size = UDim2.fromOffset(66, 62),
		LayoutOrder = index,
		Parent = rail,
	}, function()
		openScreen(entry.name)
	end)
	railButtons[entry.name] = button
end

local function setBadge(screenName: string, count: number)
	local button = railButtons[screenName]
	if not button then
		return
	end
	local existing = button:FindFirstChild("Badge")
	if existing then
		existing:Destroy()
	end
	local badge = Components.badge(count)
	if badge then
		badge.Name = "Badge"
		badge.Parent = button
	end
end

-- ==========================================================
-- TIMER PANEL  (free egg + active boosts)
-- ==========================================================

local timerHolder = create("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -90, 0, 150),
	Size = UDim2.fromOffset(220, 140),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Vertical, 6) })

local eggPanel, eggValue, eggFill = Components.timerPanel("NEXT EGG")
eggPanel.LayoutOrder = 1
eggPanel.Parent = timerHolder

local eggStored = Components.outlineLabel({
	Text = "",
	TextSize = Theme.Text.tiny,
	TextColor3 = Theme.Color.sub,
	TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(1, -24, 0, 14),
	Position = UDim2.fromOffset(12, 44),
	Parent = eggPanel,
})

local boostHolder = create("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	LayoutOrder = 2,
	Parent = timerHolder,
}, { Components.list(Enum.FillDirection.Vertical, 4) })

-- ==========================================================
-- LEADERBOARD
-- ==========================================================
-- Top-right, matching the genre convention. Populated by a separate
-- LeaderboardUpdated event rather than by the profile push, because it
-- changes on its own schedule and for reasons unrelated to this player.

local leaderPanel = Components.panel({
	Size = UDim2.fromOffset(300, 40),
	AutomaticSize = Enum.AutomaticSize.Y,
	Position = UDim2.new(1, -314, 0, 14),
	BackgroundColor3 = Theme.Color.panel,
	Parent = hud,
})

local leaderRows = create("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, -16, 0, 0),
	Position = UDim2.fromOffset(8, 26),
	AutomaticSize = Enum.AutomaticSize.Y,
	Parent = leaderPanel,
}, { Components.list(Enum.FillDirection.Vertical, 2) })

Components.outlineLabel({
	Text = "IN THIS SERVER",
	TextSize = Theme.Text.tiny,
	TextColor3 = Theme.Color.sub,
	TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(1, -16, 0, 18),
	Position = UDim2.fromOffset(10, 4),
	Parent = leaderPanel,
})

local function renderLeaderboard(payload)
	for _, child in leaderRows:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	if typeof(payload) ~= "table" or typeof(payload.rows) ~= "table" then
		return
	end

	for index, row in ipairs(payload.rows) do
		local line = create("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 18),
			LayoutOrder = index,
			Parent = leaderRows,
		})

		Components.outlineLabel({
			Text = ("%d. %s"):format(index, row.name),
			TextSize = Theme.Text.tiny,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(0.5, 0, 1, 0),
			Parent = line,
		})

		Components.outlineLabel({
			Text = ("$%s   R%d   F%d"):format(
				Theme.abbreviate(row.cash), row.rebirths, row.towerFloor),
			TextSize = Theme.Text.tiny,
			TextColor3 = Theme.Color.gold,
			TextXAlignment = Enum.TextXAlignment.Right,
			Position = UDim2.fromScale(0.5, 0),
			Size = UDim2.new(0.5, 0, 1, 0),
			Parent = line,
		})
	end
end

-- ==========================================================
-- RENDER
-- ==========================================================

local function renderHud()
	if not state then
		return
	end

	cashValue.Text = Theme.abbreviate(state.profile.cash)
	bugsValue.Text = Theme.abbreviate(state.profile.bugs)

	local equippedName = "no fighter"
	for _, spider in state.profile.spiders do
		if spider.uid == state.derived.equippedUid then
			local species = Config.Species[spider.species]
			equippedName = ("%s  •  %d/%d/%d"):format(
				if species then species.displayName else spider.species,
				spider.stats.power, spider.stats.guard, spider.stats.speed)
			break
		end
	end
	fighterLabel.Text = equippedName

	multiplierLabel.Text = ("rebirth %d  •  earnings x%.2f"):format(
		state.profile.rebirths,
		state.derived.earningsMultiplier)

	passiveLabel.Text = ("%d/%d slots  •  +%.1f bugs/min  •  %dW/%dL"):format(
		state.derived.usedSlots,
		state.derived.maxSlots,
		state.derived.passiveBugsPerMinute,
		state.profile.stickWins,
		state.profile.stickLosses)

	saveWarning.Text = if state.derived.persistent then "" else "TEST MODE — PROGRESS NOT SAVING"

	-- Notification badges. These are the whole reason a player opens a meta
	-- screen at all -- an un-badged Rewards button is a button nobody presses.
	local daily = state.derived.daily
	local playtime = state.derived.playtime
	local rewardCount = 0
	if daily and daily.claimable then
		rewardCount += 1
	end
	if playtime then
		for _, entry in ipairs(playtime.entries) do
			if entry.claimable then
				rewardCount += 1
			end
		end
	end
	rewardCount += (state.derived.unusedCodes or 0)
	setBadge("Rewards", rewardCount)

	local freeEgg = state.derived.freeEgg
	setBadge("Shop", 0)

	if freeEgg then
		eggStored.Text = ("stored %d/%d"):format(freeEgg.stored, freeEgg.max)
	end

	-- Rebuild the boost strip. Cheap: there are only ever a couple of kinds.
	for _, child in boostHolder:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	for index, boost in ipairs(state.derived.boosts or {}) do
		if boost.active then
			local chip = Components.panel({
				Size = UDim2.new(1, 0, 0, 26),
				BackgroundColor3 = Theme.Color.panel,
				LayoutOrder = index,
				Parent = boostHolder,
			})
			Components.outlineLabel({
				Name = "BoostText",
				Text = ("%s x%.1f  %s"):format(boost.icon, boost.multiplier, Theme.clock(boost.secondsLeft)),
				TextSize = Theme.Text.tiny,
				TextColor3 = Theme.Color.gold,
				Size = UDim2.new(1, -12, 1, 0),
				Position = UDim2.fromOffset(8, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = chip,
			})
			chip:SetAttribute("BoostKind", boost.kind)
			chip:SetAttribute("BoostSeconds", boost.secondsLeft)
			chip:SetAttribute("BoostIcon", boost.icon)
			chip:SetAttribute("BoostMultiplier", boost.multiplier)
		end
	end
end

-- ==========================================================
-- LOCAL COUNTDOWN TICK
-- ==========================================================
-- The server sends a SNAPSHOT of every timer, not a live feed. Without a
-- local tick the countdowns would sit frozen until the next profile push,
-- which reads as a broken clock. So: remember when the snapshot arrived,
-- and subtract elapsed time from it every second.
--
-- This is display only. Nothing here decides whether anything is claimable
-- -- the server re-checks that on every claim, so a client with a wrong
-- clock gets a refusal, not free rewards.

local snapshotAt = os.clock()

local function tickTimers()
	if not state then
		return
	end
	local elapsed = os.clock() - snapshotAt

	local freeEgg = state.derived.freeEgg
	if freeEgg then
		local left = math.max(0, freeEgg.secondsLeft - elapsed)
		if freeEgg.full then
			eggValue.Text = "FULL"
			eggFill.Size = UDim2.fromScale(1, 1)
		else
			eggValue.Text = Theme.clock(left)
			local interval = math.max(1, freeEgg.intervalSeconds)
			eggFill.Size = UDim2.fromScale(math.clamp(1 - (left / interval), 0, 1), 1)
		end
	end

	for _, chip in boostHolder:GetChildren() do
		local seconds = chip:GetAttribute("BoostSeconds")
		if typeof(seconds) == "number" then
			local label = chip:FindFirstChild("BoostText")
			local left = math.max(0, seconds - elapsed)
			if label and label:IsA("TextLabel") then
				label.Text = ("%s x%.1f  %s"):format(
					tostring(chip:GetAttribute("BoostIcon")),
					chip:GetAttribute("BoostMultiplier") or 1,
					Theme.clock(left))
			end
		end
	end
end

local function renderAll()
	renderHud()
	if openName then
		local refresh = screenRefreshers[openName]
		if refresh then
			refresh(state)
		end
	end
end

-- ==========================================================
-- SERVER EVENTS
-- ==========================================================

Net.event("ProfileUpdated").OnClientEvent:Connect(function(newState)
	state = newState
	snapshotAt = os.clock()
	renderAll()
	tickTimers()
end)

Net.event("LeaderboardUpdated").OnClientEvent:Connect(renderLeaderboard)

task.spawn(function()
	while true do
		task.wait(1)
		local ok, err = pcall(tickTimers)
		if not ok then
			warn("[UI] timer tick failed: " .. tostring(err))
		end
	end
end)

Net.event("Notify").OnClientEvent:Connect(function(payload)
	if typeof(payload) == "table" and payload.message then
		toast(tostring(payload.message), payload.kind)
	end
end)

Net.event("OpenScreen").OnClientEvent:Connect(function(name)
	if typeof(name) == "string" then
		openScreen(name)
	end
end)

-- ==========================================================
-- BOOT
-- ==========================================================

-- The server may still be loading our profile when the client starts, so ask
-- repeatedly rather than showing an empty HUD forever.
task.spawn(function()
	for _ = 1, 30 do
		local response = invoke("GetProfile")
		if response.ok and response.state then
			state = response.state
			renderAll()
			return
		end
		task.wait(0.5)
	end
	toast("Could not load your profile. Try rejoining.", "warn")
end)
