--!strict
--[[
	CodeService
	-----------
	Redeems the promo codes in Config.Codes.

	Codes are the cheapest retention tool in this genre: they cost nothing to
	run, they give you a reason to post, and they pull lapsed players back on
	a schedule you control. The whole feature is one table in Config plus this
	file -- adding a code should never mean touching code.

	Normalisation matters more than it looks. Players type codes from a
	YouTube thumbnail on a phone: they will send " Sticky ", "STICKY" and
	"sticky\n". All three must work, or your support burden is the feature.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local RewardService = require(script.Parent.RewardService)

local CodeService = {}

-- Trim surrounding whitespace and lower-case. Config keys are stored
-- already-lowercased, so this is the only normalisation either side needs.
local function normalise(raw: string): string
	return (raw:gsub("^%s+", ""):gsub("%s+$", "")):lower()
end

function CodeService.redeem(profile: Types.Profile, raw: string): Types.Response
	if type(raw) ~= "string" then
		return { ok = false, err = "Enter a code." }
	end

	local code = normalise(raw)
	if #code == 0 then
		return { ok = false, err = "Enter a code." }
	end
	if #code > 32 then
		return { ok = false, err = "That is not a code." }
	end

	local entry = Config.Codes[code]
	if not entry then
		return { ok = false, err = "Invalid code." }
	end

	if entry.expires and os.time() > entry.expires then
		return { ok = false, err = "That code has expired." }
	end

	profile.codesRedeemed = profile.codesRedeemed or {}
	if profile.codesRedeemed[code] then
		return { ok = false, err = "You already used that code." }
	end

	-- Mark BEFORE granting. If the grant somehow throws, the worst case is a
	-- player losing one code -- not a player looping it for infinite currency.
	profile.codesRedeemed[code] = true

	local summary = RewardService.grant(profile, entry)
	return { ok = true, summary = summary, code = code }
end

-- How many of the currently-live codes this player has left. Shown in the UI
-- as a nudge without ever revealing what the codes actually are.
function CodeService.unusedCount(profile: Types.Profile): number
	local now = os.time()
	local count = 0
	for code, entry in pairs(Config.Codes) do
		local live = (entry.expires == nil) or (now <= entry.expires)
		if live and not (profile.codesRedeemed or {})[code] then
			count += 1
		end
	end
	return count
end

return CodeService
