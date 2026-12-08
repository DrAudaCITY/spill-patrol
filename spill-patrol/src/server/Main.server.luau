-- Spill Patrol: server entry point. Builds the park, starts the systems and
-- checks every request a client sends (never trust the client).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(Server.Remotes)
local World = require(Server.World)

World.build() -- before anything else, so the spawn point and folders exist

local Park = require(Server.Park)
local Messes = require(Server.Messes)
local PlayerData = require(Server.PlayerData)
local Robots = require(Server.Robots)
local ScrubberTool = require(Server.ScrubberTool)

local fmt = Config.formatNumber

-- Short warnings ("bucket full") at most once every few seconds per player.
local lastNotice = {}
local function warnPlayer(player, text)
	local now = os.clock()
	local seen = lastNotice[player]
	if not seen then
		seen = {}
		lastNotice[player] = seen
	end
	if seen[text] and now - seen[text] < 2.5 then
		return
	end
	seen[text] = now
	Remotes.Notify:FireClient(player, text, "bad")
end

local function flatDistance(a, b)
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

local lastScrub = {}
Remotes.ScrubRequest.OnServerEvent:Connect(function(player, target)
	if typeof(target) ~= "Instance" or not target:IsA("BasePart") or target.Parent ~= World.messesFolder then
		return
	end
	local now = os.clock()
	if lastScrub[player] and now - lastScrub[player] < Config.ScrubInterval * 0.7 then
		return -- faster than the tool allows
	end
	lastScrub[player] = now

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not character:FindFirstChild(ScrubberTool.NAME) then
		return -- must be holding the Scrubber
	end
	if flatDistance(root.Position, target.Position) > Config.ScrubRange + 4 then
		return
	end

	local data = PlayerData.get(player)
	if not data then
		return
	end
	if data.Gunk >= PlayerData.bucketMax(data) then
		warnPlayer(player, "Your bucket is full! Empty it on a green Dumpster pad.")
		return
	end
	local minPower = target:GetAttribute("MinPower") or 1
	if data.Power < minPower then
		warnPlayer(player, string.format("%s needs Scrubber Power %d", target:GetAttribute("Display") or "This spill", minPower))
		return
	end

	local value = Messes.damage(target, Config.upgradeValue("Power", data.Power))
	if value then
		PlayerData.addGunk(player, value)
	end
end)

Remotes.BuyUpgrade.OnServerInvoke = function(player, id)
	if type(id) ~= "string" then
		return false, "Bad request"
	end
	return PlayerData.buyUpgrade(player, id)
end

Remotes.BuyParkUpgrade.OnServerInvoke = function(player, id)
	if type(id) ~= "string" then
		return false, "Bad request"
	end
	return Park.purchase(player, id)
end

-- Standing on a dumpster pad empties your bucket into coins and grows the Park Fund.
local lastSell = {}
for _, pad in World.dumpsterPads do
	pad.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		if not player then
			return
		end
		local now = os.clock()
		if lastSell[player] and now - lastSell[player] < 1 then
			return
		end
		lastSell[player] = now
		local sold = PlayerData.sell(player)
		if sold > 0 then
			local bonus = math.floor(sold * Config.SellFundShare)
			Park.addFund(bonus)
			Remotes.Notify:FireClient(player, string.format("+%s coins   ·   Park Fund +%s", fmt(sold), fmt(bonus)), "good")
		end
	end)
end

Players.PlayerRemoving:Connect(function(player)
	lastNotice[player] = nil
	lastScrub[player] = nil
	lastSell[player] = nil
end)

Messes.start()
Robots.start()
PlayerData.start(function(player)
	ScrubberTool.give(player)
end)

-- Every few minutes a parade marches through and leaves a mess behind.
task.spawn(function()
	while true do
		task.wait(Config.ParadeInterval)
		Remotes.Notify:FireAllClients("🎉 A parade just marched through. Spills everywhere!", "event")
		Messes.parade()
	end
end)
