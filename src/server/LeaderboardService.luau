--!strict
--[[
	LeaderboardService
	------------------
	The in-server ranking panel -- who is in THIS server and how they compare.

	Deliberately not a global OrderedDataStore leaderboard. A global board
	needs write budgeting, name moderation, and an anti-cheat story before it
	is safe to ship, and none of that is a Phase 2 problem. An in-server board
	gives you most of the social pressure for none of the risk, because the
	data never leaves the server that computed it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(ReplicatedStorage.Shared.Net)

local EconomyService = require(script.Parent.EconomyService)

local LeaderboardService = {}

local DataService
local running = false

function LeaderboardService.buildRows(): { Types.LeaderRow }
	local rows: { Types.LeaderRow } = {}

	for _, player in Players:GetPlayers() do
		local profile = DataService and DataService.get(player)
		if profile then
			table.insert(rows, {
				userId = player.UserId,
				name = player.DisplayName ~= "" and player.DisplayName or player.Name,
				cash = profile.cash or 0,
				bugsRate = EconomyService.passiveBugsPerMinute(profile),
				rebirths = profile.rebirths or 0,
				towerFloor = profile.towerFloor or 0,
			})
		end
	end

	-- Rank by rebirths, then tower depth, then cash. Cash alone would put a
	-- brand-new player who just sold a Mythic above someone with 40 rebirths,
	-- which reads as broken to everyone looking at it.
	table.sort(rows, function(a, b)
		if a.rebirths ~= b.rebirths then
			return a.rebirths > b.rebirths
		end
		if a.towerFloor ~= b.towerFloor then
			return a.towerFloor > b.towerFloor
		end
		return a.cash > b.cash
	end)

	local capped: { Types.LeaderRow } = {}
	for index, row in ipairs(rows) do
		if index > Config.Leaderboard.MaxRows then
			break
		end
		table.insert(capped, row)
	end

	return capped
end

function LeaderboardService.push()
	if not DataService then
		return
	end
	local rows = LeaderboardService.buildRows()
	Net.event("LeaderboardUpdated"):FireAllClients({
		rows = rows,
		columns = Config.Leaderboard.Columns,
	})
end

function LeaderboardService.init(deps)
	DataService = deps.DataService

	if running then
		return
	end
	running = true

	task.spawn(function()
		while true do
			task.wait(Config.Leaderboard.RefreshSeconds)
			local ok, err = pcall(LeaderboardService.push)
			if not ok then
				warn("[Leaderboard] push failed: " .. tostring(err))
			end
		end
	end)
end

return LeaderboardService
