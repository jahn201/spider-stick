--!strict
--[[
	Theme  *** PLACEHOLDER ART DIRECTION ***
	----------------------------------------
	Every colour, font, corner radius and size in the UI comes from this file.

	FOR THE UI DESIGNER: this is your file. Restyling the entire game means
	editing these tables -- you should not have to touch Screens or UIMain to
	change how anything looks. If you find yourself hardcoding a Color3
	somewhere else, add it here instead.

	CURRENT DIRECTION: bright cartoon "simulator" look -- saturated fills,
	heavy dark outlines on everything, chunky rounded corners, a display font
	with a thick text stroke. This is the visual grammar of the genre: the
	player should be able to tell what is clickable from across the room.

	It is still PLACEHOLDER. The palette is deliberately generic so real art
	direction can replace it without touching a single screen file.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

local Theme = {}

Theme.Color = {
	scrim    = Color3.fromRGB(0, 0, 0),

	-- Panels are light and warm, not dark. Dark UI reads as "serious game";
	-- this genre reads as "toy".
	panel    = Color3.fromRGB(60, 48, 92),
	panelAlt = Color3.fromRGB(74, 60, 112),
	raised   = Color3.fromRGB(96, 78, 143),
	line     = Color3.fromRGB(28, 20, 46),

	text     = Color3.fromRGB(255, 255, 255),
	sub      = Color3.fromRGB(206, 196, 232),
	dim      = Color3.fromRGB(150, 140, 178),

	-- The outline colour used on basically everything. Having it as one
	-- value is what keeps the cartoon look consistent.
	outline  = Color3.fromRGB(24, 16, 40),

	accent   = Color3.fromRGB(86, 214, 122),
	gold     = Color3.fromRGB(255, 199, 64),
	danger   = Color3.fromRGB(240, 86, 86),
	purple   = Color3.fromRGB(190, 120, 255),
	blue     = Color3.fromRGB(78, 168, 255),
	orange   = Color3.fromRGB(255, 138, 48),

	cash     = Color3.fromRGB(120, 224, 118),
	bugs     = Color3.fromRGB(255, 199, 64),

	-- Button fills, by role.
	btnPrimary = Color3.fromRGB(86, 196, 92),
	btnDanger  = Color3.fromRGB(228, 74, 74),
	btnNeutral = Color3.fromRGB(104, 86, 156),
	btnGold    = Color3.fromRGB(250, 176, 40),
}

Theme.Font = {
	-- Display font for anything the player is meant to look at first.
	display = Enum.Font.FredokaOne,
	bold    = Enum.Font.GothamBlack,
	medium  = Enum.Font.GothamBold,
	regular = Enum.Font.GothamMedium,
	mono    = Enum.Font.Code,
}

Theme.Text = {
	hero   = 30,
	title  = 22,
	header = 17,
	body   = 15,
	small  = 13,
	tiny   = 11,
}

Theme.Radius = {
	small  = 8,
	medium = 14,
	large  = 20,
	pill   = 999,
}

Theme.Pad = 12

-- Outline weights. Every panel and button uses one of these; nothing in the
-- UI should ever be borderless, or it stops reading as part of the same game.
Theme.Stroke = {
	thin  = 2,
	thick = 3,
	heavy = 4,
}

-- Rarity colours come from Config, not from here, so the 3D models, the UI,
-- and the gameplay code can never disagree about what "Legendary" looks like.
function Theme.rarityColor(rarity: string): Color3
	local def = Config.Rarities[rarity]
	return if def then def.color else Theme.Color.sub
end

function Theme.currencyColor(currency: string): Color3
	if currency == "Cash" then
		return Theme.Color.cash
	elseif currency == "Bugs" then
		return Theme.Color.bugs
	end
	return Theme.Color.text
end

-- Big numbers are unreadable past about 5 digits. 1.2M beats 1240000.
function Theme.abbreviate(n: number): string
	local abs = math.abs(n)
	if abs >= 1e12 then return string.format("%.2fT", n / 1e12) end
	if abs >= 1e9  then return string.format("%.2fB", n / 1e9)  end
	if abs >= 1e6  then return string.format("%.2fM", n / 1e6)  end
	if abs >= 1e4  then return string.format("%.1fK", n / 1e3)  end
	return tostring(math.floor(n))
end

-- Countdown formatting. Used by every timer in the HUD, so they all agree:
-- under an hour shows M:SS, over an hour shows H:MM:SS.
function Theme.clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local hours = math.floor(seconds / 3600)
	local mins = math.floor((seconds % 3600) / 60)
	local secs = seconds % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, mins, secs)
	end
	return string.format("%d:%02d", mins, secs)
end

return Theme
