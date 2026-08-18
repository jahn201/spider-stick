--!strict
--[[
	Theme  *** PLACEHOLDER ART DIRECTION ***
	----------------------------------------
	Every colour, font, corner radius and size in the UI comes from this file.

	FOR THE UI DESIGNER: this is your file. Restyling the entire game means
	editing these tables -- you should not have to touch Screens or UIMain to
	change how anything looks. If you find yourself hardcoding a Color3
	somewhere else, add it here instead.

	The current values are a neutral dark theme chosen to be inoffensive and
	readable, NOT to be the final look. The game is Filipino provincial
	sabong -- warm wood, bamboo, dust, afternoon light. Replace accordingly.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

local Theme = {}

Theme.Color = {
	scrim    = Color3.fromRGB(0, 0, 0),
	panel    = Color3.fromRGB(23, 26, 33),
	panelAlt = Color3.fromRGB(31, 35, 44),
	raised   = Color3.fromRGB(44, 50, 62),
	line     = Color3.fromRGB(52, 58, 72),

	text     = Color3.fromRGB(233, 236, 241),
	sub      = Color3.fromRGB(150, 159, 178),
	dim      = Color3.fromRGB(105, 112, 128),

	accent   = Color3.fromRGB(125, 211, 168),
	gold     = Color3.fromRGB(224, 181, 99),
	danger   = Color3.fromRGB(224, 115, 107),
	purple   = Color3.fromRGB(201, 139, 224),

	pesos    = Color3.fromRGB(224, 181, 99),
	bugs     = Color3.fromRGB(140, 200, 150),
}

Theme.Font = {
	bold    = Enum.Font.GothamBold,
	medium  = Enum.Font.GothamMedium,
	regular = Enum.Font.Gotham,
	mono    = Enum.Font.Code,
}

Theme.Text = {
	title  = 20,
	header = 16,
	body   = 14,
	small  = 12,
	tiny   = 11,
}

Theme.Radius = {
	small = 6,
	medium = 10,
	large = 14,
}

Theme.Pad = 12

-- Rarity colours come from Config, not from here, so the 3D models, the UI,
-- and the gameplay code can never disagree about what "Legendary" looks like.
function Theme.rarityColor(rarity: string): Color3
	local def = Config.Rarities[rarity]
	return if def then def.color else Theme.Color.sub
end

function Theme.currencyColor(currency: string): Color3
	if currency == "Pesos" then
		return Theme.Color.pesos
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

return Theme
