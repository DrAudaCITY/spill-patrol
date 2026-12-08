-- Builds the park when the server starts: ground, three zones, fences, gates,
-- decor, dumpsters, the spawn point and the lighting. Everything is made from
-- plain parts, so the place file needs no uploaded assets.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local World = {
	floors = {}, -- [zoneId] = floor part
	gates = {}, -- [zoneId] = gate model, removed once the zone opens
	dumpsterPads = {},
	messesFolder = nil,
	robotsFolder = nil,
	robotHome = Vector3.new(30, 0, 22),
}

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's axis (X) to vertical
local WHITE = Color3.fromRGB(245, 245, 240)
local METAL = Color3.fromRGB(60, 64, 76)
local WOOD = Color3.fromRGB(150, 104, 66)
local PALETTE = {
	Color3.fromRGB(255, 99, 99),
	Color3.fromRGB(255, 184, 77),
	Color3.fromRGB(94, 196, 255),
	Color3.fromRGB(140, 220, 110),
	Color3.fromRGB(200, 130, 255),
	Color3.fromRGB(255, 140, 200),
}

local rng = Random.new(7)

---------------------------------------------------------------- helpers

local function part(parent, size, cframe, color, material, props)
	local p = Instance.new("Part")
	if props and props.Shape then
		p.Shape = props.Shape
	end
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for key, value in props do
			if key ~= "Shape" then
				p[key] = value
			end
		end
	end
	p.Parent = parent
	return p
end

local function cylinder(parent, height, diameter, position, color, material, props)
	props = props or {}
	props.Shape = Enum.PartType.Cylinder
	return part(parent, Vector3.new(height, diameter, diameter), CFrame.new(position) * UPRIGHT, color, material, props)
end

local function ball(parent, diameter, position, color, material, props)
	props = props or {}
	props.Shape = Enum.PartType.Ball
	return part(parent, Vector3.new(diameter, diameter, diameter), CFrame.new(position), color, material, props)
end

-- CFrame at `position` whose front (-Z, the "Front" face) looks toward `target`, kept level.
local function facing(position, target)
	return CFrame.lookAt(position, Vector3.new(target.X, position.Y, target.Z))
end

local function surfaceText(target, face, text, color, pixelsPerStud)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud or 30
	gui.LightInfluence = 0

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextWrapped = true
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.Text = text

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.08, 0)
	pad.PaddingBottom = UDim.new(0.08, 0)
	pad.PaddingLeft = UDim.new(0.04, 0)
	pad.PaddingRight = UDim.new(0.04, 0)
	pad.Parent = label

	label.Parent = gui
	gui.Parent = target
	return label
end

local function billboard(target, text, color, offset)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(240, 50)
	gui.StudsOffset = offset or Vector3.new(0, 4, 0)
	gui.MaxDistance = 140
	gui.LightInfluence = 0

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = gui

	gui.Parent = target
	return label
end

---------------------------------------------------------------- decor

local function tree(parent, position)
	cylinder(parent, 6, 1.3, position + Vector3.new(0, 3, 0), Color3.fromRGB(115, 80, 50), Enum.Material.Wood)
	ball(parent, 7.5, position + Vector3.new(0, 7.5, 0), Color3.fromRGB(72, 168, 84), Enum.Material.Grass)
	ball(parent, 5, position + Vector3.new(1.6, 9.6, 0.8), Color3.fromRGB(92, 190, 96), Enum.Material.Grass)
end

local function palm(parent, position)
	local trunk = part(
		parent,
		Vector3.new(9, 1, 1),
		CFrame.new(position + Vector3.new(0.4, 4.5, 0)) * CFrame.Angles(0, 0, math.rad(95)),
		Color3.fromRGB(160, 120, 80),
		Enum.Material.Wood,
		{ Shape = Enum.PartType.Cylinder }
	)
	local top = trunk.Position + Vector3.new(-0.4, 4.4, 0)
	for i = 0, 4 do
		part(
			parent,
			Vector3.new(7, 0.3, 1.8),
			CFrame.new(top) * CFrame.Angles(0, math.rad(i * 72), 0) * CFrame.new(3.2, 0, 0) * CFrame.Angles(0, 0, math.rad(-18)),
			Color3.fromRGB(70, 175, 80),
			Enum.Material.Grass
		)
	end
end

local function lamp(parent, position)
	cylinder(parent, 9, 0.5, position + Vector3.new(0, 4.5, 0), METAL, Enum.Material.Metal)
	local head = ball(parent, 1.6, position + Vector3.new(0, 9.3, 0), Color3.fromRGB(255, 222, 160), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Range = 22
	light.Brightness = 1.3
	light.Color = Color3.fromRGB(255, 214, 160)
	light.Parent = head
end

local function bench(parent, position, lookAt)
	local cf = facing(position, lookAt)
	part(parent, Vector3.new(5, 0.4, 1.6), cf * CFrame.new(0, 1.4, 0), WOOD, Enum.Material.Wood)
	part(parent, Vector3.new(5, 1.6, 0.3), cf * CFrame.new(0, 2.3, 0.75), WOOD, Enum.Material.Wood)
	for _, x in { -2.1, 2.1 } do
		part(parent, Vector3.new(0.4, 1.2, 1.4), cf * CFrame.new(x, 0.6, 0), METAL, Enum.Material.Metal)
	end
end

local function stall(parent, position, lookAt, color, sign)
	local cf = facing(position, lookAt)
	part(parent, Vector3.new(8, 3.4, 3), cf * CFrame.new(0, 1.7, 0), WHITE, Enum.Material.WoodPlanks)
	part(parent, Vector3.new(8.05, 1, 0.2), cf * CFrame.new(0, 2.6, -1.55), color)
	part(parent, Vector3.new(8, 7.5, 0.5), cf * CFrame.new(0, 3.75, 2.5), WHITE, Enum.Material.WoodPlanks)
	for _, x in { -3.75, 3.75 } do
		part(parent, Vector3.new(0.5, 7.5, 4.5), cf * CFrame.new(x, 3.75, 0.6), WHITE, Enum.Material.WoodPlanks)
	end
	for i = 0, 3 do
		part(
			parent,
			Vector3.new(2, 0.4, 7),
			cf * CFrame.new(-3 + i * 2, 7.7, -0.3),
			if i % 2 == 0 then color else WHITE,
			Enum.Material.Fabric
		)
	end
	local board = part(parent, Vector3.new(7, 1.8, 0.3), cf * CFrame.new(0, 9, -1.4), WHITE)
	surfaceText(board, Enum.NormalId.Front, sign, color, 40)
end

local function picnicTable(parent, position, color)
	part(parent, Vector3.new(6, 0.4, 3.2), CFrame.new(position + Vector3.new(0, 2.6, 0)), WOOD, Enum.Material.Wood)
	part(parent, Vector3.new(0.6, 2.4, 2.4), CFrame.new(position + Vector3.new(0, 1.2, 0)), METAL, Enum.Material.Metal)
	for _, z in { -2.6, 2.6 } do
		part(parent, Vector3.new(6, 0.3, 1), CFrame.new(position + Vector3.new(0, 1.5, z)), WOOD, Enum.Material.Wood)
		part(parent, Vector3.new(0.5, 1.4, 0.8), CFrame.new(position + Vector3.new(0, 0.7, z)), METAL, Enum.Material.Metal)
	end
	cylinder(parent, 5, 0.3, position + Vector3.new(0, 5.2, 0), METAL, Enum.Material.Metal)
	cylinder(parent, 0.35, 9, position + Vector3.new(0, 7.6, 0), color, Enum.Material.Fabric)
	ball(parent, 0.8, position + Vector3.new(0, 8, 0), WHITE)
end

local function pool(parent, center, width, depth)
	local rim = 1.2
	local rimColor = Color3.fromRGB(235, 240, 245)
	part(parent, Vector3.new(width, 0.8, rim), CFrame.new(center + Vector3.new(0, 0.4, -depth / 2 + rim / 2)), rimColor, Enum.Material.Concrete)
	part(parent, Vector3.new(width, 0.8, rim), CFrame.new(center + Vector3.new(0, 0.4, depth / 2 - rim / 2)), rimColor, Enum.Material.Concrete)
	part(parent, Vector3.new(rim, 0.8, depth), CFrame.new(center + Vector3.new(-width / 2 + rim / 2, 0.4, 0)), rimColor, Enum.Material.Concrete)
	part(parent, Vector3.new(rim, 0.8, depth), CFrame.new(center + Vector3.new(width / 2 - rim / 2, 0.4, 0)), rimColor, Enum.Material.Concrete)
	part(
		parent,
		Vector3.new(width - rim * 2, 0.5, depth - rim * 2),
		CFrame.new(center + Vector3.new(0, 0.3, 0)),
		Color3.fromRGB(70, 170, 255),
		Enum.Material.Glass,
		{ Transparency = 0.2 }
	)
end

local function fountain(parent, position)
	local stone = Color3.fromRGB(214, 212, 205)
	cylinder(parent, 1, 22, position + Vector3.new(0, 0.5, 0), stone, Enum.Material.Concrete)
	cylinder(parent, 1.1, 19, position + Vector3.new(0, 0.55, 0), Color3.fromRGB(90, 185, 255), Enum.Material.Glass, { Transparency = 0.25 })
	cylinder(parent, 5, 2, position + Vector3.new(0, 3, 0), stone, Enum.Material.Concrete)
	local bowl = cylinder(parent, 0.8, 7, position + Vector3.new(0, 5.6, 0), stone, Enum.Material.Concrete)

	local spray = Instance.new("ParticleEmitter")
	spray.EmissionDirection = Enum.NormalId.Right -- the cylinder's +X points up
	spray.Rate = 60
	spray.Speed = NumberRange.new(12, 16)
	spray.SpreadAngle = Vector2.new(14, 14)
	spray.Acceleration = Vector3.new(0, -32, 0)
	spray.Lifetime = NumberRange.new(1, 1.3)
	spray.Color = ColorSequence.new(Color3.fromRGB(200, 235, 255))
	spray.Size = NumberSequence.new(0.5, 0.2)
	spray.Transparency = NumberSequence.new(0.2, 1)
	spray.Parent = bowl
end

local function splashTower(parent, position)
	local color = Color3.fromRGB(255, 184, 77)
	for _, offset in { Vector3.new(-3, 0, -3), Vector3.new(3, 0, -3), Vector3.new(-3, 0, 3), Vector3.new(3, 0, 3) } do
		part(parent, Vector3.new(0.8, 12, 0.8), CFrame.new(position + offset + Vector3.new(0, 6, 0)), color)
	end
	part(parent, Vector3.new(8, 0.6, 8), CFrame.new(position + Vector3.new(0, 12, 0)), Color3.fromRGB(94, 196, 255))
	local bucket = part(
		parent,
		Vector3.new(4, 5, 5),
		CFrame.new(position + Vector3.new(0, 15, 0)) * CFrame.Angles(0, 0, math.rad(115)),
		Color3.fromRGB(255, 99, 99),
		Enum.Material.SmoothPlastic,
		{ Shape = Enum.PartType.Cylinder }
	)
	local pour = Instance.new("ParticleEmitter")
	pour.EmissionDirection = Enum.NormalId.Right
	pour.Rate = 40
	pour.Speed = NumberRange.new(4, 6)
	pour.SpreadAngle = Vector2.new(20, 20)
	pour.Acceleration = Vector3.new(0, -40, 0)
	pour.Lifetime = NumberRange.new(0.8, 1.2)
	pour.Color = ColorSequence.new(Color3.fromRGB(190, 230, 255))
	pour.Size = NumberSequence.new(0.7, 0.3)
	pour.Transparency = NumberSequence.new(0.2, 1)
	pour.Parent = bucket
end

local function dumpster(parent, position, lookAt)
	local cf = facing(position, lookAt)
	local model = Instance.new("Model")
	model.Name = "Dumpster"
	model.Parent = parent
	part(model, Vector3.new(7, 4.5, 4.5), cf * CFrame.new(0, 2.25, 0), Color3.fromRGB(46, 125, 72), Enum.Material.Metal)
	part(model, Vector3.new(7.4, 0.5, 4.9), cf * CFrame.new(0, 4.75, 0), Color3.fromRGB(35, 95, 55), Enum.Material.Metal)
	local pad = part(
		model,
		Vector3.new(9, 0.3, 7),
		cf * CFrame.new(0, 0.15, -6.5),
		Color3.fromRGB(80, 255, 140),
		Enum.Material.Neon,
		{ Name = "SellPad", CanCollide = false, Transparency = 0.35 }
	)
	billboard(pad, "🗑 EMPTY BUCKET HERE", Color3.fromRGB(120, 255, 160), Vector3.new(0, 6, 0))
	table.insert(World.dumpsterPads, pad)
	return pad
end

-- A white fence from a to b (points on the ground), plus an invisible wall so nobody jumps out.
local function fence(parent, a, b)
	local mid = (a + b) / 2
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt(mid, b)
	part(parent, Vector3.new(0.5, 1, length), cf + Vector3.new(0, 2.6, 0), WHITE, Enum.Material.WoodPlanks)
	part(parent, Vector3.new(0.5, 1, length), cf + Vector3.new(0, 1.2, 0), WHITE, Enum.Material.WoodPlanks)
	local posts = math.floor(length / 8)
	for i = 0, posts do
		local p = a + (b - a) * (i / math.max(posts, 1))
		part(parent, Vector3.new(0.8, 3.6, 0.8), CFrame.new(p + Vector3.new(0, 1.8, 0)), WHITE, Enum.Material.WoodPlanks)
	end
	part(parent, Vector3.new(0.5, 20, length), cf + Vector3.new(0, 10, 0), WHITE, nil, { Transparency = 1, Name = "InvisibleWall" })
end

-- A glowing barrier across the edge of a locked zone. `toward` is the direction players see it from.
local function gate(parent, zoneId, a, b, toward)
	local zone = Config.Zones[zoneId]
	local cost = 0
	for _, up in Config.ParkUpgrades do
		if up.Kind == "zone" and up.Zone == zoneId then
			cost = up.Cost
		end
	end

	local model = Instance.new("Model")
	model.Name = "Gate" .. zoneId
	model.Parent = parent

	local mid = (a + b) / 2 + Vector3.new(0, 8, 0)
	local cf = CFrame.lookAt(mid, mid + toward)
	part(model, Vector3.new((b - a).Magnitude, 16, 1), cf, Color3.fromRGB(255, 170, 60), Enum.Material.ForceField, {
		Transparency = 0.2,
		Name = "Barrier",
	})
	local sign = part(model, Vector3.new(26, 6, 0.6), cf * CFrame.new(0, 1, -0.9), Color3.fromRGB(28, 30, 46))
	surfaceText(
		sign,
		Enum.NormalId.Front,
		string.format("🔒 %s\nOpens with %s Park Fund", zone.Name, Config.formatNumber(cost)),
		Color3.fromRGB(255, 214, 120),
		24
	)
	World.gates[zoneId] = model
end

local function arch(parent, z)
	local color = Color3.fromRGB(255, 99, 99)
	for _, x in { -11, 11 } do
		part(parent, Vector3.new(2.5, 16, 2.5), CFrame.new(x, 8, z), color)
		ball(parent, 3, Vector3.new(x, 16.5, z), Color3.fromRGB(255, 214, 120), Enum.Material.Neon)
	end
	local beam = part(parent, Vector3.new(26, 4, 2.5), CFrame.new(0, 13.5, z), Color3.fromRGB(28, 30, 46))
	surfaceText(beam, Enum.NormalId.Front, "SPILL PATROL", Color3.fromRGB(255, 214, 120), 30)
	surfaceText(beam, Enum.NormalId.Back, "SPILL PATROL", Color3.fromRGB(255, 214, 120), 30)
end

local function howToBoard(parent, position, lookAt)
	local cf = facing(position, lookAt)
	for _, x in { -8, 8 } do
		part(parent, Vector3.new(0.6, 9, 0.6), cf * CFrame.new(x, 4.5, 0.4), METAL, Enum.Material.Metal)
	end
	local board = part(parent, Vector3.new(18, 8, 0.4), cf * CFrame.new(0, 5.5, 0), Color3.fromRGB(28, 30, 46))
	surfaceText(
		board,
		Enum.NormalId.Front,
		"HOW TO PLAY\n"
			.. "1. Hold click on a spill to scrub it\n"
			.. "2. Bucket full? Stand on a green Dumpster pad\n"
			.. "3. Selling also grows the shared Park Fund\n"
			.. "4. Spend the fund together: new areas + robots",
		Color3.new(1, 1, 1),
		30
	)
end

---------------------------------------------------------------- lighting

local function setupLighting()
	Lighting.ClockTime = 17.2
	Lighting.Brightness = 2.5
	Lighting.Ambient = Color3.fromRGB(70, 60, 80)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 135, 150)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.GlobalShadows = true

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.3
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(255, 214, 180)
	atmosphere.Decay = Color3.fromRGB(190, 120, 150)
	atmosphere.Glare = 0.2
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.6
	bloom.Size = 28
	bloom.Threshold = 1.2
	bloom.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.12
	grade.Contrast = 0.05
	grade.Parent = Lighting
end

---------------------------------------------------------------- build

function World.build()
	setupLighting()

	local root = Instance.new("Folder")
	root.Name = "Park"
	root.Parent = workspace

	local decor = Instance.new("Folder")
	decor.Name = "Decor"
	decor.Parent = root

	part(root, Vector3.new(800, 1, 800), CFrame.new(60, -0.56, -60), Color3.fromRGB(96, 160, 80), Enum.Material.Grass, {
		Name = "Ground",
	})

	for _, zone in Config.Zones do
		local floor = part(
			root,
			Vector3.new(zone.Size.X, 1, zone.Size.Y),
			CFrame.new(zone.Center - Vector3.new(0, 0.5, 0)),
			zone.FloorColor,
			zone.FloorMaterial,
			{ Name = "Floor_" .. zone.Name }
		)
		floor:SetAttribute("ZoneId", zone.Id)
		World.floors[zone.Id] = floor
	end

	-- Outer fence. Zone 1: x -60..60, z -60..60. Zone 2: x -60..60, z -180..-60. Zone 3: x 60..180, z -180..-60.
	local fences = Instance.new("Folder")
	fences.Name = "Fences"
	fences.Parent = root
	local corners = {
		{ Vector3.new(-60, 0, 60), Vector3.new(-12.5, 0, 60) }, -- south, left of the entrance arch
		{ Vector3.new(12.5, 0, 60), Vector3.new(60, 0, 60) }, -- south, right of the arch
		{ Vector3.new(-60, 0, 60), Vector3.new(-60, 0, -180) }, -- west
		{ Vector3.new(-60, 0, -180), Vector3.new(180, 0, -180) }, -- north
		{ Vector3.new(180, 0, -180), Vector3.new(180, 0, -60) }, -- east of zone 3
		{ Vector3.new(180, 0, -60), Vector3.new(60, 0, -60) }, -- south of zone 3
		{ Vector3.new(60, 0, -60), Vector3.new(60, 0, 60) }, -- east of zone 1
	}
	for _, seg in corners do
		fence(fences, seg[1], seg[2])
	end
	-- The arch gap is closed by an invisible wall: the park is "closed" to guests.
	part(fences, Vector3.new(25, 20, 0.5), CFrame.new(0, 10, 60), WHITE, nil, { Transparency = 1, Name = "InvisibleWall" })

	gate(root, 2, Vector3.new(-60, 0, -60), Vector3.new(60, 0, -60), Vector3.new(0, 0, 1))
	gate(root, 3, Vector3.new(60, 0, -60), Vector3.new(60, 0, -180), Vector3.new(-1, 0, 0))

	-- Zone 1: Entry Plaza
	arch(decor, 60)
	fountain(decor, Vector3.new(0, 0, 0))
	howToBoard(decor, Vector3.new(0, 0, 25), Vector3.new(0, 0, 40))
	for _, p in { Vector3.new(-17, 0, -17), Vector3.new(17, 0, -17), Vector3.new(-17, 0, 17), Vector3.new(17, 0, 17) } do
		lamp(decor, p)
	end
	for _, p in { Vector3.new(-26, 0, 0), Vector3.new(26, 0, 0), Vector3.new(0, 0, -26) } do
		bench(decor, p, Vector3.new(0, 0, 0))
	end
	for _, p in { Vector3.new(-50, 0, -50), Vector3.new(50, 0, -50), Vector3.new(-50, 0, 0), Vector3.new(50, 0, -8), Vector3.new(-50, 0, 50) } do
		tree(decor, p)
	end
	stall(decor, Vector3.new(-42, 0, 32), Vector3.new(0, 0, 32), PALETTE[1], "SODA")
	stall(decor, Vector3.new(-42, 0, -30), Vector3.new(0, 0, -30), PALETTE[6], "ICE CREAM")
	dumpster(decor, Vector3.new(42, 0, 34), Vector3.new(0, 0, 34))

	-- Zone 2: Food Court
	local foods = { "BURGERS", "FRIES", "PIZZA", "TACOS" }
	for i, z in { -82, -107, -132, -157 } do
		stall(decor, Vector3.new(-50, 0, z), Vector3.new(0, 0, z), PALETTE[(i % #PALETTE) + 1], foods[i])
	end
	stall(decor, Vector3.new(50, 0, -95), Vector3.new(0, 0, -95), PALETTE[5], "SHAKES")
	stall(decor, Vector3.new(50, 0, -125), Vector3.new(0, 0, -125), PALETTE[3], "HOT DOGS")
	for _, x in { -24, 0, 24 } do
		for _, z in { -92, -120, -148 } do
			picnicTable(decor, Vector3.new(x, 0, z), PALETTE[rng:NextInteger(1, #PALETTE)])
		end
	end
	for _, p in { Vector3.new(-36, 0, -72), Vector3.new(36, 0, -72), Vector3.new(-36, 0, -168), Vector3.new(36, 0, -168) } do
		lamp(decor, p)
	end
	dumpster(decor, Vector3.new(46, 0, -160), Vector3.new(0, 0, -160))

	-- Zone 3: Splash Zone
	pool(decor, Vector3.new(105, 0, -95), 34, 22)
	pool(decor, Vector3.new(150, 0, -148), 30, 26)
	splashTower(decor, Vector3.new(160, 0, -84))
	for _, p in { Vector3.new(72, 0, -72), Vector3.new(170, 0, -112), Vector3.new(125, 0, -170), Vector3.new(100, 0, -168), Vector3.new(135, 0, -70) } do
		palm(decor, p)
	end
	lamp(decor, Vector3.new(120, 0, -125))
	dumpster(decor, Vector3.new(74, 0, -150), Vector3.new(120, 0, -150))

	-- Spawn: just inside the arch, facing the fountain (north, -Z).
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, 0.5, 42)
	spawn.Color = Color3.fromRGB(94, 196, 255)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = root

	local messes = Instance.new("Folder")
	messes.Name = "Messes"
	messes.Parent = workspace
	World.messesFolder = messes

	local robots = Instance.new("Folder")
	robots.Name = "Robots"
	robots.Parent = workspace
	World.robotsFolder = robots
end

function World.openGate(zoneId)
	local model = World.gates[zoneId]
	if not model then
		return
	end
	World.gates[zoneId] = nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			TweenService:Create(d, TweenInfo.new(1), { Transparency = 1 }):Play()
		elseif d:IsA("SurfaceGui") then
			d.Enabled = false
		end
	end
	Debris:AddItem(model, 1.2)
end

return World
