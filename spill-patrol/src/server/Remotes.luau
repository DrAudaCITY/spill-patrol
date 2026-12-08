-- Creates the RemoteEvents/RemoteFunctions the client talks through.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local folder = Instance.new("Folder")
folder.Name = "Remotes"

local function event(name)
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function func(name)
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local Remotes = {
	ScrubRequest = event("ScrubRequest"), -- client -> server: (messPart)
	Notify = event("Notify"), -- server -> client: (text, kind)
	CleanEffect = event("CleanEffect"), -- server -> clients: (position, color, value)
	BuyUpgrade = func("BuyUpgrade"), -- client -> server: (upgradeId) -> ok, message
	BuyParkUpgrade = func("BuyParkUpgrade"), -- client -> server: (parkUpgradeId) -> ok, message
}

folder.Parent = ReplicatedStorage

return Remotes
