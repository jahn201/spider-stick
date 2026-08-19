--!strict
--[[
	Components
	----------
	Small reusable widget builders so screens read like a layout description
	instead of 200 lines of Instance.new.

	The `create` helper at the top is the important one:

		Components.create("TextLabel", { Text = "hi", Size = ... }, { child1, child2 })

	It sets properties, parents children, and returns the instance. Parent is
	applied LAST so children exist before the thing enters the DataModel --
	that avoids a frame of half-built UI popping in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SpiderVisual = require(ReplicatedStorage.Shared.SpiderVisual)
local Types = require(ReplicatedStorage.Shared.Types)

local Theme = require(script.Parent.Theme)

local Components = {}

function Components.create(className: string, props: { [string]: any }?, children: { Instance }?): any
	local instance = Instance.new(className)
	local deferredParent: Instance? = nil

	if props then
		for key, value in props do
			if key == "Parent" then
				deferredParent = value
			else
				(instance :: any)[key] = value
			end
		end
	end

	if children then
		for _, child in children do
			child.Parent = instance
		end
	end

	if deferredParent then
		instance.Parent = deferredParent
	end

	return instance
end

local create = Components.create

-- ---------- decorators ----------

function Components.corner(radius: number?): UICorner
	return create("UICorner", { CornerRadius = UDim.new(0, radius or Theme.Radius.medium) })
end

function Components.stroke(color: Color3?, thickness: number?): UIStroke
	return create("UIStroke", {
		Color = color or Theme.Color.line,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Components.padding(amount: number?): UIPadding
	local p = amount or Theme.Pad
	return create("UIPadding", {
		PaddingTop = UDim.new(0, p),
		PaddingBottom = UDim.new(0, p),
		PaddingLeft = UDim.new(0, p),
		PaddingRight = UDim.new(0, p),
	})
end

function Components.list(direction: Enum.FillDirection?, gap: number?, align: Enum.HorizontalAlignment?): UIListLayout
	return create("UIListLayout", {
		FillDirection = direction or Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap or 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
	})
end

function Components.grid(cellSize: UDim2, gap: number?): UIGridLayout
	return create("UIGridLayout", {
		CellSize = cellSize,
		CellPadding = UDim2.fromOffset(gap or 8, gap or 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
end

-- ---------- primitives ----------

function Components.label(props: { [string]: any }): TextLabel
	local merged: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Theme.Font.regular,
		TextSize = Theme.Text.body,
		TextColor3 = Theme.Color.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 18),
		Text = "",
	}
	for key, value in props do
		merged[key] = value
	end
	return create("TextLabel", merged)
end

function Components.panel(props: { [string]: any }?, children: { Instance }?): Frame
	local merged: { [string]: any } = {
		BackgroundColor3 = Theme.Color.panelAlt,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 60),
	}
	if props then
		for key, value in props do
			merged[key] = value
		end
	end

	-- Every panel gets the outline. In this art direction a borderless
	-- surface reads as a rendering bug, not as a design choice.
	local kids: { Instance } = {
		Components.corner(Theme.Radius.medium),
		Components.stroke(Theme.Color.outline, Theme.Stroke.thick),
	}
	if children then
		for _, child in children do
			table.insert(kids, child)
		end
	end

	return create("Frame", merged, kids)
end

--[[
	A button. `onClick` is wrapped so a thrown error can never break the UI --
	remote calls fail, and an unhandled error in one button handler would
	otherwise leave the player staring at a frozen panel.
]]
function Components.button(props: { [string]: any }, onClick: (() -> ())?): TextButton
	local merged: { [string]: any } = {
		BackgroundColor3 = Theme.Color.raised,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Theme.Font.display,
		TextSize = Theme.Text.body,
		TextColor3 = Theme.Color.text,
		Size = UDim2.new(1, 0, 0, 38),
		Text = "Button",
	}
	for key, value in props do
		merged[key] = value
	end

	local button = create("TextButton", merged, {
		Components.corner(Theme.Radius.medium),
		Components.stroke(Theme.Color.outline, Theme.Stroke.thick),
	})

	if onClick then
		local busy = false
		button.Activated:Connect(function()
			-- Guard against double-fires while a remote round-trip is in flight.
			if busy then
				return
			end
			busy = true
			local ok, err = pcall(onClick)
			busy = false
			if not ok then
				warn("[UI] button handler error: " .. tostring(err))
			end
		end)
	end

	return button
end

function Components.scroll(props: { [string]: any }?): ScrollingFrame
	local merged: { [string]: any } = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = Theme.Color.line,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Size = UDim2.new(1, 0, 1, 0),
	}
	if props then
		for key, value in props do
			merged[key] = value
		end
	end
	return create("ScrollingFrame", merged)
end

-- ---------- spider-specific ----------

--[[
	A live 3D preview of a spider, using the same models that appear in the
	world. When the artist replaces a placeholder model, this updates for free.
]]
function Components.spiderThumbnail(spider: Types.Spider, props: { [string]: any }?): Frame
	local merged: { [string]: any } = {
		BackgroundColor3 = Theme.Color.panel,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 1, 0),
	}
	if props then
		for key, value in props do
			merged[key] = value
		end
	end

	local viewport = create("ViewportFrame", merged, { Components.corner(Theme.Radius.small) })

	local model = SpiderVisual.build(spider, 1, true)
	if not model then
		return viewport
	end

	local worldModel = create("WorldModel", { Parent = viewport })
	model.Parent = worldModel

	local camera = create("Camera", { Parent = viewport })
	viewport.CurrentCamera = camera

	local boundsCFrame, boundsSize = model:GetBoundingBox()
	local distance = math.max(boundsSize.Magnitude, 1) * 0.95
	camera.CFrame = CFrame.lookAt(
		boundsCFrame.Position + Vector3.new(distance * 0.55, distance * 0.42, distance * 0.75),
		boundsCFrame.Position
	)

	viewport.Ambient = Color3.fromRGB(150, 150, 155)
	viewport.LightColor = Color3.fromRGB(255, 250, 240)
	viewport.LightDirection = Vector3.new(-0.4, -1, -0.6)

	return viewport
end

-- One spider in the collection grid: preview, name, rarity, stat line.
function Components.spiderCard(
	spider: Types.Spider,
	selected: boolean,
	equipped: boolean,
	onClick: () -> ()
): TextButton
	local rarityColor = Theme.rarityColor(spider.rarity)

	local card = Components.button({
		BackgroundColor3 = if selected then Theme.Color.raised else Theme.Color.panel,
		Size = UDim2.new(1, 0, 1, 0),
		Text = "",
		AutoButtonColor = false,
	}, onClick)

	Components.stroke(if selected then Theme.Color.accent else rarityColor, if selected then 2 else 1).Parent = card

	Components.spiderThumbnail(spider, {
		Size = UDim2.new(1, -10, 0, 58),
		Position = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Theme.Color.scrim,
		BackgroundTransparency = 0.55,
		Parent = card,
	})

	Components.label({
		Text = SpiderVisual.displayName(spider),
		Font = Theme.Font.medium,
		TextSize = Theme.Text.small,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, -10, 0, 14),
		Position = UDim2.fromOffset(5, 66),
		Parent = card,
	})

	Components.label({
		Text = spider.rarity,
		TextSize = Theme.Text.tiny,
		TextColor3 = rarityColor,
		Font = Theme.Font.bold,
		Size = UDim2.new(1, -10, 0, 12),
		Position = UDim2.fromOffset(5, 81),
		Parent = card,
	})

	Components.label({
		Text = ("%d / %d / %d"):format(spider.stats.power, spider.stats.guard, spider.stats.speed),
		TextSize = Theme.Text.tiny,
		TextColor3 = Theme.Color.sub,
		Font = Theme.Font.mono,
		Size = UDim2.new(1, -10, 0, 12),
		Position = UDim2.fromOffset(5, 94),
		Parent = card,
	})

	if equipped then
		-- Sits ON the thumbnail, not next to the rarity label. Putting them on
		-- the same row made "Uncommon" and "FIGHTING" overlap into mush.
		local badge = create("Frame", {
			BackgroundColor3 = Theme.Color.accent,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(58, 14),
			Position = UDim2.new(1, -63, 0, 7),
			Parent = card,
		}, { Components.corner(4) })

		Components.label({
			Text = "FIGHTING",
			TextSize = Theme.Text.tiny,
			Font = Theme.Font.bold,
			TextColor3 = Theme.Color.scrim,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = badge,
		})
	end

	return card
end

-- ---------- HUD widgets (cartoon style) ----------

--[[
	A text label with a heavy outline. The outline is what makes bright text
	readable against a bright 3D world -- without it, gold-on-grass is
	unreadable at every screen size.
]]
function Components.outlineLabel(props: { [string]: any }): TextLabel
	local merged: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Theme.Font.display,
		TextSize = Theme.Text.header,
		TextColor3 = Theme.Color.text,
		Text = "",
	}
	for key, value in props do
		merged[key] = value
	end

	local label = create("TextLabel", merged)
	create("UIStroke", {
		Color = Theme.Color.outline,
		Thickness = Theme.Stroke.thick,
		Parent = label,
	})
	return label
end

--[[
	A small round count badge, the red "3" that sits on a button corner.
	Returns nil when count is 0 so callers can just parent whatever they get
	back without branching.
]]
function Components.badge(count: number): Frame?
	if count <= 0 then
		return nil
	end
	local frame = create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 4, 0, -4),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = Theme.Color.danger,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, {
		Components.corner(Theme.Radius.pill),
		Components.stroke(Theme.Color.outline, Theme.Stroke.thin),
	})

	Components.outlineLabel({
		Size = UDim2.fromScale(1, 1),
		Text = count > 9 and "9+" or tostring(count),
		TextSize = Theme.Text.tiny,
		ZIndex = 6,
		Parent = frame,
	})

	return frame
end

--[[
	One of the big square buttons in the right-hand rail (SHOP, REWARDS...).
	`badgeCount` renders the notification dot; pass 0 for none.
]]
function Components.railButton(props: { [string]: any }, onClick: (() -> ())?): TextButton
	local label = props.Label or "?"
	local fill = props.Fill or Theme.Color.btnNeutral
	local badgeCount = props.BadgeCount or 0

	local cleaned: { [string]: any } = {}
	for key, value in props do
		if key ~= "Label" and key ~= "Fill" and key ~= "BadgeCount" then
			cleaned[key] = value
		end
	end
	cleaned.BackgroundColor3 = fill
	cleaned.Text = ""
	cleaned.Size = cleaned.Size or UDim2.fromOffset(62, 62)

	local button = Components.button(cleaned, onClick)

	Components.outlineLabel({
		Size = UDim2.fromScale(1, 1),
		Text = label,
		TextSize = Theme.Text.small,
		TextWrapped = true,
		Parent = button,
	})

	local badge = Components.badge(badgeCount)
	if badge then
		badge.Parent = button
	end

	return button
end

--[[
	A currency pill for the top-left HUD. Returns the frame and the value
	label, so the caller can update the number without rebuilding the widget
	sixty times a second.
]]
function Components.currencyChip(currency: string, glyph: string): (Frame, TextLabel)
	local frame = create("Frame", {
		Size = UDim2.fromOffset(158, 40),
		BackgroundColor3 = Theme.Color.panel,
		BorderSizePixel = 0,
	}, {
		Components.corner(Theme.Radius.pill),
		Components.stroke(Theme.Color.outline, Theme.Stroke.thick),
	})

	Components.outlineLabel({
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(0, 30, 1, 0),
		Text = glyph,
		TextSize = Theme.Text.title,
		TextColor3 = Theme.currencyColor(currency),
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = frame,
	})

	local value = Components.outlineLabel({
		Position = UDim2.fromOffset(42, 0),
		Size = UDim2.new(1, -52, 1, 0),
		Text = "0",
		TextSize = Theme.Text.header,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = frame,
	})

	return frame, value
end

--[[
	A labelled countdown row: "NEXT EGG   4:58" with a progress bar under it.
	Returns the frame plus the two things that change, so updates are cheap.
]]
function Components.timerPanel(title: string): (Frame, TextLabel, Frame)
	local frame = Components.panel({
		Size = UDim2.new(1, 0, 0, 58),
		BackgroundColor3 = Theme.Color.panel,
	})

	Components.outlineLabel({
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 18),
		Text = title,
		TextSize = Theme.Text.small,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = frame,
	})

	local value = Components.outlineLabel({
		Position = UDim2.fromOffset(12, 4),
		Size = UDim2.new(1, -24, 0, 20),
		Text = "--",
		TextSize = Theme.Text.header,
		TextColor3 = Theme.Color.gold,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = frame,
	})

	local track = create("Frame", {
		Position = UDim2.fromOffset(12, 34),
		Size = UDim2.new(1, -24, 0, 12),
		BackgroundColor3 = Theme.Color.line,
		BorderSizePixel = 0,
		Parent = frame,
	}, { Components.corner(Theme.Radius.pill) })

	local fill = create("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Theme.Color.accent,
		BorderSizePixel = 0,
		Parent = track,
	}, { Components.corner(Theme.Radius.pill) })

	return frame, value, fill
end

--[[
	The odds disclosure table.

	This is a COMPLIANCE surface, not decoration. Roblox requires that a
	player can see every possible outcome and its numerical odds before a
	paid random item -- and buying currency that then buys an egg sac counts.
	The rows handed in here come from the server, derived from the same
	weight table the roll uses, so what is displayed cannot drift from what
	is rolled. Never hardcode percentages into this function.
]]
function Components.oddsTable(rows: { any }, props: { [string]: any }?): Frame
	local merged: { [string]: any } = {
		Size = UDim2.new(1, 0, 0, 24 + (#rows * 22)),
		BackgroundColor3 = Theme.Color.panel,
	}
	if props then
		for key, value in props do
			merged[key] = value
		end
	end

	local frame = Components.panel(merged)

	Components.outlineLabel({
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.new(1, -20, 0, 20),
		Text = "HATCH CHANCES",
		TextSize = Theme.Text.tiny,
		TextColor3 = Theme.Color.sub,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = frame,
	})

	for index, row in ipairs(rows) do
		local y = 22 + ((index - 1) * 22)

		Components.outlineLabel({
			Position = UDim2.fromOffset(10, y),
			Size = UDim2.new(0.5, 0, 0, 20),
			Text = row.rarity,
			TextSize = Theme.Text.small,
			TextColor3 = Theme.rarityColor(row.rarity),
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = frame,
		})

		Components.outlineLabel({
			Position = UDim2.new(0.5, 0, 0, y),
			Size = UDim2.new(0.5, -10, 0, 20),
			Text = string.format("%.2f%%", row.percent),
			TextSize = Theme.Text.small,
			TextXAlignment = Enum.TextXAlignment.Right,
			Parent = frame,
		})
	end

	return frame
end


return Components
