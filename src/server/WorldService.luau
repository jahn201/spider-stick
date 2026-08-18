--!strict
--[[
	WorldService
	------------
	Connects the physical world to the UI. Each zone in Workspace.World has an
	"Interact" part carrying:

	  * an Attribute  "Screen"  -> which UI screen to open ("Stick", "Hatch", ...)
	  * a ProximityPrompt        -> what the player actually presses

	FOR THE 3D ARTIST: rebuild a zone however you like. The only contract is
	that SOMETHING in the zone has a ProximityPrompt whose parent has a
	"Screen" attribute. Nothing here depends on part names, positions, or the
	placeholder geometry -- so you can delete all of it and start over.

	New prompts added at runtime are picked up automatically, which means you
	can build zones during a live playtest and they just work.
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local WorldService = {}

local VALID_SCREENS = {
	Stick = true,
	Tower = true,
	Hatch = true,
	Fusion = true,
	Collection = true,
	Rebirth = true,
}

local bound: { [ProximityPrompt]: boolean } = {}

local function bindPrompt(prompt: ProximityPrompt): boolean
	if bound[prompt] then
		return false
	end

	local holder = prompt.Parent
	if not holder then
		return false
	end

	local screen = holder:GetAttribute("Screen")
	if typeof(screen) ~= "string" then
		return false
	end

	if not VALID_SCREENS[screen] then
		warn(("[WorldService] '%s' has Screen='%s', which is not a real screen. Ignoring.")
			:format(holder:GetFullName(), tostring(screen)))
		return false
	end

	bound[prompt] = true

	prompt.Triggered:Connect(function(player: Player)
		-- Opening a screen has no gameplay effect, so there is nothing to
		-- validate here. The actions inside the screen go through RemoteRouter,
		-- which does not care whether the player is standing near the prompt.
		-- That is intentional: proximity is a convenience, not a security check.
		Net.event("OpenScreen"):FireClient(player, screen)
	end)

	return true
end

function WorldService.init()
	local world = Workspace:FindFirstChild("World")
	if not world then
		warn("[WorldService] No Workspace.World folder. Zones will not be interactive.")
		return
	end

	local count = 0
	for _, descendant in world:GetDescendants() do
		if descendant:IsA("ProximityPrompt") and bindPrompt(descendant) then
			count += 1
		end
	end

	-- Pick up zones the artist adds later, including mid-playtest.
	world.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("ProximityPrompt") then
			-- Wait a frame so the parent's attributes are set before we read them.
			task.defer(bindPrompt, descendant)
		end
	end)

	print(("[WorldService] bound %d zone prompts"):format(count))
end

return WorldService
