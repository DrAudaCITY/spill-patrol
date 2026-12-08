-- Spill Patrol: shared settings. Required by both the server and the client,
-- so prices and labels shown in the UI always match what the server charges.

local Config = {}

Config.GameName = "Spill Patrol"
Config.DataStoreName = "SpillPatrol_v1"

Config.ScrubRange = 14 -- studs from your character to a spill
Config.ScrubInterval = 0.2 -- seconds between scrubs while holding click
Config.SellFundShare = 0.5 -- selling also adds this share, as a bonus, to the shared Park Fund
Config.SpawnInterval = 2 -- seconds between new spills, per open zone
Config.ParadeInterval = 240 -- a parade drops a burst of spills this often (seconds)
Config.ParadeCount = 14
Config.AutosaveInterval = 120

Config.Robot = {
	Power = 3, -- same scale as Scrubber Power
	Speed = 12, -- studs per second
	ScrubInterval = 0.35,
	TipShare = 0.2, -- every player in the server gets this share of what robots clean, as coins
}

-- HP is how much scrubbing a spill takes; Value is what it adds to your bucket.
-- MinPower is the Scrubber Power level needed to scrub it at all.
Config.MessTypes = {
	Soda = {
		Display = "Soda Spill",
		Color = Color3.fromRGB(176, 96, 44),
		Material = Enum.Material.Glass,
		Transparency = 0.1,
		Size = 4,
		HP = 3,
		Value = 2,
		MinPower = 1,
	},
	IceCream = {
		Display = "Melted Ice Cream",
		Color = Color3.fromRGB(255, 184, 214),
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0,
		Size = 4.5,
		HP = 5,
		Value = 4,
		MinPower = 1,
	},
	Mud = {
		Display = "Mud Puddle",
		Color = Color3.fromRGB(102, 70, 42),
		Material = Enum.Material.Mud,
		Transparency = 0,
		Size = 6,
		HP = 10,
		Value = 7,
		MinPower = 2,
	},
	Slime = {
		Display = "Slime",
		Color = Color3.fromRGB(96, 235, 96),
		Material = Enum.Material.Neon,
		Transparency = 0.25,
		Size = 6.5,
		HP = 30,
		Value = 18,
		MinPower = 3,
	},
	Glitter = {
		Display = "Glitter Bomb",
		Color = Color3.fromRGB(255, 110, 220),
		Material = Enum.Material.Foil,
		Transparency = 0,
		Size = 7,
		HP = 80,
		Value = 45,
		MinPower = 6,
		Sparkles = true,
	},
	Goo = {
		Display = "Mystery Goo",
		Color = Color3.fromRGB(150, 70, 235),
		Material = Enum.Material.Neon,
		Transparency = 0.15,
		Size = 9,
		HP = 300,
		Value = 140,
		MinPower = 10,
		Sparkles = true,
	},
}

-- Zone 1 is always open. Zones 2 and 3 open when the crew buys them with the Park Fund.
Config.Zones = {
	{
		Id = 1,
		Name = "Entry Plaza",
		Center = Vector3.new(0, 0, 0),
		Size = Vector2.new(120, 120),
		FloorColor = Color3.fromRGB(226, 205, 170),
		FloorMaterial = Enum.Material.Pavement,
		MaxMesses = 20,
		Weights = { Soda = 55, IceCream = 30, Mud = 15 },
	},
	{
		Id = 2,
		Name = "Food Court",
		Center = Vector3.new(0, 0, -120),
		Size = Vector2.new(120, 120),
		FloorColor = Color3.fromRGB(236, 226, 214),
		FloorMaterial = Enum.Material.Marble,
		MaxMesses = 22,
		Weights = { Soda = 15, IceCream = 25, Mud = 30, Slime = 25, Glitter = 5 },
	},
	{
		Id = 3,
		Name = "Splash Zone",
		Center = Vector3.new(120, 0, -120),
		Size = Vector2.new(120, 120),
		FloorColor = Color3.fromRGB(190, 225, 235),
		FloorMaterial = Enum.Material.Concrete,
		MaxMesses = 24,
		Weights = { Mud = 20, Slime = 35, Glitter = 30, Goo = 15 },
	},
}

-- Personal upgrades, bought with your own coins. Levels start at 1.
Config.Upgrades = {
	{ Id = "Power", Display = "Scrubber Power", Icon = "🧽", Max = 15, Base = 40, Growth = 1.75 },
	{ Id = "Bucket", Display = "Bucket Size", Icon = "🧺", Max = 15, Base = 35, Growth = 1.7 },
	{ Id = "Speed", Display = "Sneakers", Icon = "👟", Max = 8, Base = 80, Growth = 2.1 },
}

Config.UpgradesById = {}
for _, up in Config.Upgrades do
	Config.UpgradesById[up.Id] = up
end

-- Cost to go from `level` to `level + 1`.
function Config.upgradeCost(up, level)
	return math.floor(up.Base * up.Growth ^ (level - 1))
end

function Config.upgradeValue(id, level)
	if id == "Power" then
		return level
	elseif id == "Bucket" then
		return math.floor(25 * 1.45 ^ (level - 1))
	elseif id == "Speed" then
		return 16 + (level - 1) * 2
	end
	return 0
end

function Config.upgradeLabel(id, level)
	local value = Config.upgradeValue(id, level)
	if id == "Power" then
		return string.format("scrubs %d per hit", value)
	elseif id == "Bucket" then
		return string.format("holds %s", Config.formatNumber(value))
	end
	return string.format("speed %d", value)
end

-- Shared park upgrades, bought by anyone from the Park Fund.
Config.ParkUpgrades = {
	{
		Id = "Zone2",
		Kind = "zone",
		Zone = 2,
		Icon = "🍔",
		Display = "Open the Food Court",
		Desc = "New area with slime spills",
		Done = "opened the Food Court",
		Cost = 1000,
	},
	{
		Id = "Zone3",
		Kind = "zone",
		Zone = 3,
		Icon = "💦",
		Display = "Open the Splash Zone",
		Desc = "Glitter bombs and mystery goo",
		Done = "opened the Splash Zone",
		Cost = 6000,
		Requires = "Zone2",
	},
	{
		Id = "Robot",
		Kind = "level",
		Icon = "🤖",
		Display = "Hire a Robo-Sweeper",
		Desc = "Cleans by itself and tips everyone",
		Done = "hired a Robo-Sweeper",
		Base = 400,
		Growth = 1.65,
		Max = 8,
	},
	{
		Id = "Magnet",
		Kind = "level",
		Icon = "🎈",
		Display = "Messier Guests",
		Desc = "More spills, more often",
		Done = "invited messier guests",
		Base = 600,
		Growth = 2.2,
		Max = 5,
	},
}

Config.ParkUpgradesById = {}
for _, up in Config.ParkUpgrades do
	Config.ParkUpgradesById[up.Id] = up
end

-- Returns the price of a park upgrade, or nil plus a short reason ("Open", "Locked", "Max").
-- getAttr(name) reads the shared park state.
function Config.parkCost(up, getAttr)
	if up.Kind == "zone" then
		if getAttr(up.Id) then
			return nil, "Open"
		end
		if up.Requires and not getAttr(up.Requires) then
			return nil, "Locked"
		end
		return up.Cost
	end
	local level = getAttr(up.Id) or 0
	if level >= up.Max then
		return nil, "Max"
	end
	return math.floor(up.Base * up.Growth ^ level)
end

function Config.formatNumber(n)
	n = math.floor(n + 0.5)
	local digits = tostring(math.abs(n))
	local withCommas = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if withCommas:sub(1, 1) == "," then
		withCommas = withCommas:sub(2)
	end
	return (if n < 0 then "-" else "") .. withCommas
end

return Config
