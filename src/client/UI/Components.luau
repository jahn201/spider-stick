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

	local kids: { Instance } = { Components.corner(Theme.Radius.medium) }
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
		Font = Theme.Font.medium,
		TextSize = Theme.Text.body,
		TextColor3 = Theme.Color.text,
		Size = UDim2.new(1, 0, 0, 34),
		Text = "Button",
	}
	for key, value in props do
		merged[key] = value
	end

	local button = create("TextButton", merged, { Components.corner(Theme.Radius.small) })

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

return Components
