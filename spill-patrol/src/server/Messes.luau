-- Spawns spills in open zones and handles scrubbing them.
-- Each spill is one flat cylinder part in workspace.Messes; its data lives in Messes.active.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(script.Parent.Remotes)
local World = require(script.Parent.World)
local Park = require(script.Parent.Park)

local Messes = {}
Messes.active = {} -- [part] = { type, zone, hp, maxHp, value, minPower, size }

local counts = {} -- [zoneId] = number of spills
local rng = Random.new()
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local FLAT = CFrame.Angles(0, 0, math.rad(90)) -- lays a cylinder flat on the floor

local function pickType(weights)
	local total = 0
	for _, weight in weights do
		total += weight
	end
	local roll = rng:NextNumber() * total
	for name, weight in weights do
		roll -= weight
		if roll <= 0 then
			return name
		end
	end
	return (next(weights))
end

-- Finds a clear spot on the zone's floor, away from decor and other spills.
local function findSpot(zone, size)
	local half = zone.Size / 2
	for _ = 1, 8 do
		local x = zone.Center.X + rng:NextNumber(-half.X + 6, half.X - 6)
		local z = zone.Center.Z + rng:NextNumber(-half.Y + 6, half.Y - 6)
		local hit = workspace:Raycast(Vector3.new(x, 40, z), Vector3.new(0, -60, 0), rayParams)
		if hit and hit.Instance:GetAttribute("ZoneId") == zone.Id then
			local clear = true
			for other, data in Messes.active do
				local gap = Vector2.new(other.Position.X - x, other.Position.Z - z).Magnitude
				if gap < (data.size + size) * 0.45 then
					clear = false
					break
				end
			end
			if clear then
				return Vector3.new(x, hit.Position.Y, z)
			end
		end
	end
	return nil
end

function Messes.spawn(zone, typeName)
	typeName = typeName or pickType(zone.Weights)
	local t = Config.MessTypes[typeName]
	local size = t.Size * rng:NextNumber(0.85, 1.2)
	local position = findSpot(zone, size)
	if not position then
		return nil
	end

	local p = Instance.new("Part")
	p.Name = typeName
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(0.2, size, size)
	p.CFrame = CFrame.new(position + Vector3.new(0, 0.1 + rng:NextNumber(0, 0.03), 0)) * FLAT
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Color = t.Color
	p.Material = t.Material
	p.Transparency = t.Transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("Display", t.Display)
	p:SetAttribute("MinPower", t.MinPower)
	p:SetAttribute("Value", t.Value)

	if t.Sparkles then
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.EmissionDirection = Enum.NormalId.Right -- the flat cylinder's +X points up
		sparkle.Rate = 6
		sparkle.Speed = NumberRange.new(1, 2)
		sparkle.Lifetime = NumberRange.new(0.8, 1.4)
		sparkle.Size = NumberSequence.new(0.4, 0)
		sparkle.Color = ColorSequence.new(t.Color)
		sparkle.LightEmission = 0.8
		sparkle.Parent = p
	end

	if t.MinPower > 1 then
		local tag = Instance.new("BillboardGui")
		tag.Size = UDim2.fromOffset(70, 26)
		tag.StudsOffset = Vector3.new(0, 1.6, 0)
		tag.MaxDistance = 45
		tag.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(255, 230, 120)
		label.TextStrokeTransparency = 0.3
		label.Text = "⚡" .. t.MinPower
		label.Parent = tag
		tag.Parent = p
	end

	p.Parent = World.messesFolder
	Messes.active[p] = {
		type = typeName,
		zone = zone.Id,
		hp = t.HP,
		maxHp = t.HP,
		value = t.Value,
		minPower = t.MinPower,
		size = size,
	}
	counts[zone.Id] = (counts[zone.Id] or 0) + 1
	return p
end

-- Scrubs a spill. Returns its value when this scrub finishes it, otherwise nil.
function Messes.damage(p, power)
	local m = Messes.active[p]
	if not m then
		return nil
	end
	m.hp -= power
	if m.hp <= 0 then
		Messes.active[p] = nil
		counts[m.zone] -= 1
		Remotes.CleanEffect:FireAllClients(p.Position, p.Color, m.value)
		p:Destroy()
		return m.value
	end
	local scale = 0.35 + 0.65 * (m.hp / m.maxHp) -- spills shrink as you scrub
	p.Size = Vector3.new(p.Size.X, m.size * scale, m.size * scale)
	return nil
end

local function fill(zone, amount)
	for _ = 1, amount do
		Messes.spawn(zone)
	end
end

function Messes.parade()
	local open = {}
	for _, zone in Config.Zones do
		if Park.isZoneOpen(zone.Id) then
			table.insert(open, zone)
		end
	end
	for _ = 1, Config.ParadeCount do
		Messes.spawn(open[rng:NextInteger(1, #open)])
	end
end

function Messes.start()
	rayParams.FilterDescendantsInstances = { World.messesFolder, World.robotsFolder }
	fill(Config.Zones[1], Config.Zones[1].MaxMesses)

	-- A newly opened zone starts half full so there's something to do right away.
	Park.state.AttributeChanged:Connect(function(name)
		for _, zone in Config.Zones do
			if name == "Zone" .. zone.Id and Park.isZoneOpen(zone.Id) then
				fill(zone, math.floor(zone.MaxMesses / 2))
			end
		end
	end)

	task.spawn(function()
		local timers = {}
		while true do
			local dt = task.wait(0.25)
			local magnet = Park.get("Magnet") or 0
			local interval = Config.SpawnInterval * (0.85 ^ magnet)
			for _, zone in Config.Zones do
				if Park.isZoneOpen(zone.Id) then
					timers[zone.Id] = (timers[zone.Id] or 0) + dt
					local cap = zone.MaxMesses + 5 * magnet
					while timers[zone.Id] >= interval do
						timers[zone.Id] -= interval
						if (counts[zone.Id] or 0) < cap then
							Messes.spawn(zone)
						end
					end
				end
			end
		end
	end)
end

return Messes
