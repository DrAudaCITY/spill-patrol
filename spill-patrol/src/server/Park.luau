-- The shared Park Fund and park upgrades. State lives as attributes on
-- ReplicatedStorage.ParkState so every client can read it.
-- Park progress belongs to the server (a "shift"); personal gear is saved per player.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(script.Parent.Remotes)
local World = require(script.Parent.World)

local Park = {}

local state = Instance.new("Configuration")
state.Name = "ParkState"
state:SetAttribute("Fund", 0)
for _, up in Config.ParkUpgrades do
	state:SetAttribute(up.Id, if up.Kind == "zone" then false else 0)
end
state.Parent = ReplicatedStorage
Park.state = state

local function getAttr(name)
	return state:GetAttribute(name)
end

function Park.get(name)
	return state:GetAttribute(name)
end

function Park.isZoneOpen(zoneId)
	return zoneId == 1 or state:GetAttribute("Zone" .. zoneId) == true
end

function Park.addFund(amount)
	if amount > 0 then
		state:SetAttribute("Fund", (state:GetAttribute("Fund") or 0) + amount)
	end
end

function Park.purchase(player, id)
	local up = Config.ParkUpgradesById[id]
	if not up then
		return false, "Unknown upgrade"
	end
	local cost, reason = Config.parkCost(up, getAttr)
	if not cost then
		if reason == "Locked" then
			return false, "Open the Food Court first"
		end
		return false, if reason == "Open" then "Already open" else "Maxed out"
	end
	local fund = state:GetAttribute("Fund") or 0
	if fund < cost then
		return false, string.format("The Park Fund needs %s more", Config.formatNumber(cost - fund))
	end

	state:SetAttribute("Fund", fund - cost)
	if up.Kind == "zone" then
		state:SetAttribute(up.Id, true)
		World.openGate(up.Zone)
	else
		state:SetAttribute(up.Id, (state:GetAttribute(up.Id) or 0) + 1)
	end
	Remotes.Notify:FireAllClients(string.format("%s %s %s!", up.Icon, player.DisplayName, up.Done), "event")
	return true, up.Display .. ": done!"
end

return Park
