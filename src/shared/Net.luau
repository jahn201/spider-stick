--!strict
--[[
	Net
	---
	One place that declares every remote in the game, so the server and the
	client can never disagree about what exists or how it's spelled.

	Server:  Net.build()        -- creates the Remotes folder, call once on boot
	Both:    Net.func("Hatch")  -- get a RemoteFunction by name
	         Net.event("Notify")-- get a RemoteEvent by name

	Why a registry instead of scattering Instance.new("RemoteEvent") around:
	a typo in a remote name is a silent runtime failure that costs an hour
	to find. Here it's a nil index on the very first call.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

-- Server -> Client, fire and forget.
Net.Events = {
	"ProfileUpdated", -- pushes the player's whole profile after any change
	"Notify",         -- toast/banner messages ("Hatched a Mythic!")
	"FightPlayed",    -- fires when a fight resolves, so the client can animate
	"OpenScreen",     -- a world ProximityPrompt asked the UI to open a screen
	"LeaderboardUpdated", -- periodic in-server ranking push
}

-- Client -> Server, request/response. EVERY one of these is validated
-- server-side in RemoteRouter. Never trust an argument that arrives here.
Net.Functions = {
	"GetProfile",
	"Hatch",
	"StickFight",
	"TowerFight",
	"Fuse",
	"Equip",
	"SellSpider",
	"Rebirth",

	-- Phase 2: retention
	"ClaimDaily",
	"ClaimPlaytime",
	"ClaimFreeEgg",
	"RedeemCode",

	-- Phase 2: monetization
	"GetShop",
	"PromptPurchase",
}

local FOLDER_NAME = "Remotes"

-- Server only. Creates (or reuses) the Remotes folder and every remote in it.
function Net.build(): Folder
	assert(RunService:IsServer(), "Net.build() is server-only")

	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end

	for _, name in Net.Events do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end

	for _, name in Net.Functions do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteFunction")
			remote.Name = name
			remote.Parent = folder
		end
	end

	return folder
end

local function getFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		return assert(folder, "Remotes folder missing -- did the server call Net.build()?") :: Folder
	end
	-- Client may load before the server finishes booting.
	return ReplicatedStorage:WaitForChild(FOLDER_NAME, 30) :: Folder
end

function Net.event(name: string): RemoteEvent
	local folder = getFolder()
	local remote = folder:FindFirstChild(name) or folder:WaitForChild(name, 15)
	return assert(remote, string.format("RemoteEvent '%s' not found", name)) :: RemoteEvent
end

function Net.func(name: string): RemoteFunction
	local folder = getFolder()
	local remote = folder:FindFirstChild(name) or folder:WaitForChild(name, 15)
	return assert(remote, string.format("RemoteFunction '%s' not found", name)) :: RemoteFunction
end

return Net
