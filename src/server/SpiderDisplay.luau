--!strict
--[[
	SpiderDisplay
	-------------
	Spawns the player's equipped spider beside their character and keeps it in
	sync as they hatch, fuse, sell, or equip.

	Why this matters more than it looks: until the collection is VISIBLE, a
	collection game is just a spreadsheet. Seeing your Legendary walk around
	next to you is most of the reason to chase one.

	The model is welded and massless, so it never affects how the character
	moves. It is rebuilt only when the equipped spider actually changes --
	state pushes happen on every fight, and rebuilding a model 6 times a
	minute per player would be a real performance cost for no visual gain.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpiderVisual = require(ReplicatedStorage.Shared.SpiderVisual)

local DataService = require(script.Parent.DataService)
local SpiderService = require(script.Parent.SpiderService)
local RemoteRouter = require(script.Parent.RemoteRouter)

local SpiderDisplay = {}

local MODEL_NAME = "SpiderFollower"
local FOLLOW_OFFSET = CFrame.new(3.4, -1.6, 0)
local FOLLOW_SCALE = 0.45

-- userId -> uid of the spider currently displayed, so we can skip no-op rebuilds.
local displayed: { [number]: string } = {}

local function removeFollower(character: Model)
	local existing = character:FindFirstChild(MODEL_NAME)
	if existing then
		existing:Destroy()
	end
end

function SpiderDisplay.refresh(player: Player)
	local character = player.Character
	if not character or not character.Parent then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end

	local profile = DataService.get(player)
	if not profile then
		return
	end

	local spider = SpiderService.getEquipped(profile)
	if not spider then
		removeFollower(character)
		displayed[player.UserId] = nil
		return
	end

	-- Already showing this exact spider? Nothing to do.
	if displayed[player.UserId] == spider.uid and character:FindFirstChild(MODEL_NAME) then
		return
	end

	removeFollower(character)

	local model = SpiderVisual.build(spider, FOLLOW_SCALE, false)
	if not model then
		return
	end

	local primary = model.PrimaryPart
	if not primary then
		warn(("[SpiderDisplay] Spider template '%s' has no PrimaryPart set. Skipping display."):format(spider.rarity))
		model:Destroy()
		return
	end

	model.Name = MODEL_NAME

	-- Lock every part to the primary BEFORE parenting, so nothing gets a
	-- chance to fall apart under physics for a frame.
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant ~= primary then
			local constraint = Instance.new("WeldConstraint")
			constraint.Part0 = primary
			constraint.Part1 = descendant
			constraint.Parent = primary
		end
	end

	model:PivotTo(root.CFrame * FOLLOW_OFFSET)
	model.Parent = character

	-- A real Weld (not WeldConstraint) so the offset is defined by C0 and the
	-- follower keeps a fixed pose relative to the character.
	local weld = Instance.new("Weld")
	weld.Name = "FollowWeld"
	weld.Part0 = root
	weld.Part1 = primary
	weld.C0 = FOLLOW_OFFSET
	weld.Parent = primary

	displayed[player.UserId] = spider.uid
end

function SpiderDisplay.init()
	-- Rebuild whenever the player's state changes for any reason.
	RemoteRouter.onStateChanged(function(player)
		SpiderDisplay.refresh(player)
	end)

	local function hookCharacter(player: Player, character: Model)
		-- The character exists but its parts may not be there yet.
		character:WaitForChild("HumanoidRootPart", 10)
		-- Force a rebuild: the old follower died with the old character.
		displayed[player.UserId] = nil
		SpiderDisplay.refresh(player)
	end

	local function hookPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			task.spawn(hookCharacter, player, character)
		end)
		if player.Character then
			task.spawn(hookCharacter, player, player.Character)
		end
	end

	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		displayed[player.UserId] = nil
	end)
end

return SpiderDisplay
