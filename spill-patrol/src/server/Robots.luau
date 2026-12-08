-- Robo-Sweepers: bought with the Park Fund. Each one drives to the nearest spill it
-- can handle, scrubs it, pays the Park Fund and tips every player a share as coins.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local World = require(script.Parent.World)
local Park = require(script.Parent.Park)
local Messes = require(script.Parent.Messes)
local PlayerData = require(script.Parent.PlayerData)

local Robots = {}

local robots = {}
local claimed = {} -- [messPart] = robot, so two robots don't chase the same spill

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))

local function piece(model, size, offset, color, material, shape)
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = offset
	p.Parent = model
	return p
end

local function buildRobot(index, position)
	local model = Instance.new("Model")
	model.Name = "RoboSweeper" .. index

	-- Built around the origin, then moved into place with PivotTo.
	local root = piece(model, Vector3.new(3, 0.2, 3), CFrame.new(0, 0.1, 0), Color3.new(1, 1, 1))
	root.Transparency = 1
	root.Name = "Root"
	model.PrimaryPart = root

	piece(model, Vector3.new(0.4, 3.8, 3.8), CFrame.new(0, 0.3, 0) * UPRIGHT, Color3.fromRGB(40, 60, 120), nil, Enum.PartType.Cylinder)
	piece(model, Vector3.new(1.8, 3.4, 3.4), CFrame.new(0, 1.4, 0) * UPRIGHT, Color3.fromRGB(245, 245, 240), nil, Enum.PartType.Cylinder)
	piece(model, Vector3.new(2.8, 2.8, 2.8), CFrame.new(0, 2.4, 0), Color3.fromRGB(255, 170, 60), nil, Enum.PartType.Ball)
	piece(model, Vector3.new(1.4, 0.45, 0.3), CFrame.new(0, 2.6, -1.25), Color3.fromRGB(90, 230, 255), Enum.Material.Neon)
	piece(model, Vector3.new(1.2, 0.15, 0.15), CFrame.new(0, 4, 0) * UPRIGHT, Color3.fromRGB(60, 64, 76), Enum.Material.Metal, Enum.PartType.Cylinder)
	local bulb = piece(model, Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 4.7, 0), Color3.fromRGB(255, 90, 90), Enum.Material.Neon, Enum.PartType.Ball)

	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(160, 30)
	tag.StudsOffset = Vector3.new(0, 1.5, 0)
	tag.MaxDistance = 60
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(90, 230, 255)
	label.TextStrokeTransparency = 0.4
	label.Text = "Robo-Sweeper #" .. index
	label.Parent = tag
	tag.Parent = bulb

	model:PivotTo(CFrame.new(position))
	model.Parent = World.robotsFolder
	return model
end

local function findTarget(robot)
	local best, bestDistance = nil, math.huge
	for p, data in Messes.active do
		if data.minPower <= Config.Robot.Power and (claimed[p] == nil or claimed[p] == robot) then
			local d = (p.Position - robot.position).Magnitude
			if d < bestDistance then
				best, bestDistance = p, d
			end
		end
	end
	return best
end

local function payout(value)
	Park.addFund(value)
	local tip = math.max(1, math.floor(value * Config.Robot.TipShare))
	for _, player in Players:GetPlayers() do
		PlayerData.addCoins(player, tip)
	end
end

local function addRobot()
	local index = #robots + 1
	local home = World.robotHome + Vector3.new((index - 1) % 4 * 5, 0, math.floor((index - 1) / 4) * 5)
	table.insert(robots, {
		model = buildRobot(index, home),
		position = home,
		home = home,
		facing = Vector3.new(0, 0, -1),
		target = nil,
		scrubTimer = 0,
		clock = math.random() * 10,
	})
end

local function step(dt)
	for _, robot in robots do
		if robot.target and not Messes.active[robot.target] then
			claimed[robot.target] = nil
			robot.target = nil
		end
		if not robot.target then
			robot.target = findTarget(robot)
			if robot.target then
				claimed[robot.target] = robot
			end
		end

		local goal = if robot.target then robot.target.Position else robot.home
		local flat = Vector3.new(goal.X - robot.position.X, 0, goal.Z - robot.position.Z)
		local distance = flat.Magnitude
		if distance > 2 then
			local move = math.min(distance - 1.5, Config.Robot.Speed * dt)
			robot.position += flat.Unit * move
			robot.facing = flat.Unit
			robot.scrubTimer = 0
		elseif robot.target then
			robot.scrubTimer += dt
			if robot.scrubTimer >= Config.Robot.ScrubInterval then
				robot.scrubTimer = 0
				local target = robot.target
				local value = Messes.damage(target, Config.Robot.Power)
				if value then
					claimed[target] = nil
					robot.target = nil
					payout(value)
				end
			end
		end

		robot.clock += dt
		local bob = math.sin(robot.clock * 6) * 0.08
		local cf = CFrame.lookAt(robot.position, robot.position + robot.facing)
		robot.model:PivotTo(cf + Vector3.new(0, bob, 0))
	end
end

function Robots.start()
	local function sync()
		local wanted = Park.get("Robot") or 0
		while #robots < wanted do
			addRobot()
		end
	end
	Park.state:GetAttributeChangedSignal("Robot"):Connect(sync)
	sync()
	RunService.Heartbeat:Connect(step)
end

return Robots
