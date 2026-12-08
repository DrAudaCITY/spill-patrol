-- The Scrubber: a long-handled brush every player holds. Built from parts at
-- startup and handed out (and equipped) on every spawn.

local ScrubberTool = { NAME = "Scrubber" }

local function weld(a, b)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

local function toolPart(tool, name, size, cframe, color, material)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.CanCollide = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = tool
	return p
end

local function build()
	local tool = Instance.new("Tool")
	tool.Name = ScrubberTool.NAME
	tool.ToolTip = "Hold click on a spill to scrub it"
	tool.CanBeDropped = false
	tool.RequiresHandle = true

	local handle = toolPart(tool, "Handle", Vector3.new(0.3, 0.3, 3.4), CFrame.new(), Color3.fromRGB(255, 200, 60))
	local head = toolPart(tool, "Brush", Vector3.new(1.8, 0.5, 1), CFrame.new(0, -0.15, -1.9), Color3.fromRGB(80, 170, 255))
	local bristles = toolPart(tool, "Bristles", Vector3.new(1.7, 0.3, 0.9), CFrame.new(0, -0.5, -1.9), Color3.fromRGB(250, 250, 250), Enum.Material.Fabric)
	weld(handle, head)
	weld(handle, bristles)

	tool.Grip = CFrame.new(0, 0, 1.2) -- hold the back end, brush out front
	return tool
end

local template = build()

function ScrubberTool.give(player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character or not backpack then
		return
	end
	if backpack:FindFirstChild(ScrubberTool.NAME) or character:FindFirstChild(ScrubberTool.NAME) then
		return
	end
	local tool = template:Clone()
	tool.Parent = backpack
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		task.defer(function()
			if tool.Parent == backpack and humanoid.Health > 0 then
				humanoid:EquipTool(tool)
			end
		end)
	end
end

return ScrubberTool
