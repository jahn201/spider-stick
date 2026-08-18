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
	Name = "SpiderSabongUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

-- ==========================================================
-- HUD
-- ==========================================================

local function currencyChip(order: number, currency: string, icon: string)
	local chip = Components.panel({
		Size = UDim2.fromOffset(140, 34),
		BackgroundColor3 = Theme.Color.panel,
		BackgroundTransparency = 0.08,
		LayoutOrder = order,
	})
	Components.stroke(Theme.Color.line).Parent = chip

	Components.label({
		Text = icon,
		TextSize = Theme.Text.header,
		Size = UDim2.fromOffset(24, 34),
		Position = UDim2.fromOffset(8, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = chip,
	})

	local value = Components.label({
		Text = "0",
		Font = Theme.Font.bold,
		TextSize = Theme.Text.body,
		TextColor3 = Theme.currencyColor(currency),
		Size = UDim2.new(1, -40, 1, 0),
		Position = UDim2.fromOffset(34, 0),
		Parent = chip,
	})

	return chip, value
end

local hud = create("Frame", {
	Name = "HUD",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Parent = gui,
})

local currencyBar = create("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(300, 34),
	Position = UDim2.fromOffset(14, 14),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Horizontal, 8) })

-- Plain glyphs, not emoji. Emoji fall back to whatever the font has and
-- rendered as an unrelated symbol on the first pass -- not worth the risk.
local pesosChip, pesosValue = currencyChip(1, "Pesos", "₱")
pesosChip.Parent = currencyBar
local bugsChip, bugsValue = currencyChip(2, "Bugs", "⌘")
bugsChip.Parent = currencyBar

-- Top right: rebirth + fighter summary
local infoPanel = Components.panel({
	Size = UDim2.fromOffset(320, 70),
	Position = UDim2.new(1, -334, 0, 14),
	BackgroundColor3 = Theme.Color.panel,
	BackgroundTransparency = 0.08,
	Parent = hud,
})
Components.stroke(Theme.Color.line).Parent = infoPanel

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
-- NAV BAR
-- ==========================================================
-- The world ProximityPrompts are the intended way in; this bar is a fallback
-- so nothing is unreachable while the world is still placeholder geometry.

local nav = create("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -16),
	Size = UDim2.fromOffset(6 * 106, 38),
	Parent = hud,
}, { Components.list(Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Center) })

for index, name in Screens.order do
	Components.button({
		Text = Screens.titles[name] or name,
		TextSize = Theme.Text.small,
		BackgroundColor3 = Theme.Color.panel,
		BackgroundTransparency = 0.08,
		Size = UDim2.fromOffset(100, 34),
		LayoutOrder = index,
		Parent = nav,
	}, function()
		openScreen(name)
	end)
end

-- ==========================================================
-- RENDER
-- ==========================================================

local function renderHud()
	if not state then
		return
	end

	pesosValue.Text = Theme.abbreviate(state.profile.pesos)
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
	renderAll()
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
