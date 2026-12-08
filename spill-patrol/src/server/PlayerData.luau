-- Per-player coins, bucket and gear levels. Saved with DataStoreService when it's
-- available (a published game, or Studio with API access turned on); otherwise the
-- game still runs and simply doesn't save.
-- The client reads everything from attributes on the Player object.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local PlayerData = {}

local DEFAULT = { Coins = 0, Gunk = 0, Cleaned = 0, Power = 1, Bucket = 1, Speed = 1 }

local profiles = {} -- [player] = data
local canSave = {} -- [player] = true when the load succeeded, so a failed load never overwrites a save

local store
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[SpillPatrol] DataStore unavailable, progress won't save:", result)
	end
end

local function key(player)
	return "p_" .. player.UserId
end

local function loadData(player)
	local data = table.clone(DEFAULT)
	if not store then
		return data, false
	end
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return store:GetAsync(key(player))
		end)
		if ok then
			if type(result) == "table" then
				for k, v in result do
					if DEFAULT[k] ~= nil and type(v) == "number" then
						data[k] = v
					end
				end
			end
			for _, up in Config.Upgrades do
				data[up.Id] = math.clamp(math.floor(data[up.Id]), 1, up.Max)
			end
			return data, true
		end
		warn(string.format("[SpillPatrol] Load failed for %s (attempt %d): %s", player.Name, attempt, tostring(result)))
		if string.find(tostring(result), "Studio") or string.find(tostring(result), "403") then
			break -- API access is off in Studio: no point retrying
		end
		task.wait(1.5)
	end
	return data, false
end

local function save(player)
	local data = profiles[player]
	if not data or not canSave[player] or not store then
		return
	end
	local ok, err = pcall(function()
		store:SetAsync(key(player), data)
	end)
	if not ok then
		warn("[SpillPatrol] Save failed for " .. player.Name .. ": " .. tostring(err))
	end
end

function PlayerData.bucketMax(data)
	return Config.upgradeValue("Bucket", data.Bucket)
end

function PlayerData.get(player)
	return profiles[player]
end

local function publish(player)
	local data = profiles[player]
	if not data then
		return
	end
	for k, v in data do
		player:SetAttribute(k, v)
	end
	player:SetAttribute("GunkMax", PlayerData.bucketMax(data))
	local stats = player:FindFirstChild("leaderstats")
	if stats then
		stats.Coins.Value = data.Coins
		stats.Cleaned.Value = data.Cleaned
	end
end

local function applySpeed(player)
	local data = profiles[player]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if data and humanoid then
		humanoid.WalkSpeed = Config.upgradeValue("Speed", data.Speed)
	end
end

function PlayerData.addGunk(player, amount)
	local data = profiles[player]
	if not data then
		return
	end
	data.Gunk = math.min(PlayerData.bucketMax(data), data.Gunk + amount)
	data.Cleaned += 1
	publish(player)
end

function PlayerData.addCoins(player, amount)
	local data = profiles[player]
	if not data then
		return
	end
	data.Coins += amount
	publish(player)
end

-- Empties the bucket into coins. Returns how many coins it paid.
function PlayerData.sell(player)
	local data = profiles[player]
	if not data or data.Gunk <= 0 then
		return 0
	end
	local amount = data.Gunk
	data.Coins += amount
	data.Gunk = 0
	publish(player)
	return amount
end

function PlayerData.buyUpgrade(player, id)
	local data = profiles[player]
	local up = Config.UpgradesById[id]
	if not data or not up then
		return false, "Not ready yet"
	end
	local level = data[id]
	if level >= up.Max then
		return false, up.Display .. " is maxed out"
	end
	local cost = Config.upgradeCost(up, level)
	if data.Coins < cost then
		return false, string.format("You need %s more coins", Config.formatNumber(cost - data.Coins))
	end
	data.Coins -= cost
	data[id] = level + 1
	publish(player)
	if id == "Speed" then
		applySpeed(player)
	end
	return true, string.format("%s %s is now level %d", up.Icon, up.Display, level + 1)
end

-- onCharacter(player, character) runs on every spawn once the player's data is loaded.
function PlayerData.start(onCharacter)
	local function onPlayer(player)
		local function onCharacterAdded(character)
			if not profiles[player] then
				return -- still loading; handled below once data arrives
			end
			character:WaitForChild("Humanoid", 10)
			applySpeed(player)
			onCharacter(player, character)
		end
		player.CharacterAdded:Connect(onCharacterAdded)

		local data, ok = loadData(player)
		if not player.Parent then
			return -- left while loading
		end
		profiles[player] = data
		canSave[player] = ok

		local stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		local coins = Instance.new("IntValue")
		coins.Name = "Coins"
		coins.Parent = stats
		local cleaned = Instance.new("IntValue")
		cleaned.Name = "Cleaned"
		cleaned.Parent = stats
		stats.Parent = player

		publish(player)
		if player.Character then
			task.spawn(onCharacterAdded, player.Character)
		end
	end

	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		save(player)
		profiles[player] = nil
		canSave[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(Config.AutosaveInterval)
			for player in profiles do
				task.spawn(save, player)
			end
		end
	end)

	game:BindToClose(function()
		for player in profiles do
			save(player)
		end
	end)
end

return PlayerData
