-- Spill Patrol: client. Builds the HUD, picks the spill you're aiming at,
-- sends scrub requests while you hold click, and plays the cleanup effects.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local ScrubRequest = remotes:WaitForChild("ScrubRequest")
local Notify = remotes:WaitForChild("Notify")
local CleanEffect = remotes:WaitForChild("CleanEffect")
local BuyUpgrade = remotes:WaitForChild("BuyUpgrade")
local BuyParkUpgrade = remotes:WaitForChild("BuyParkUpgrade")
local parkState = ReplicatedStorage:WaitForChild("ParkState")
local messesFolder = workspace:WaitForChild("Messes")
local mouse = player:GetMouse()
local fmt = Config.formatNumber

local C = {
	panel = Color3.fromRGB(28, 30, 46),
	row = Color3.fromRGB(42, 45, 68),
	line = Color3.fromRGB(78, 84, 122),
	text = Color3.fromRGB(255, 255, 255),
	sub = Color3.fromRGB(182, 188, 216),
	coin = Color3.fromRGB(255, 205, 70),
	good = Color3.fromRGB(96, 222, 136),
	bad = Color3.fromRGB(255, 112, 112),
	accent = Color3.fromRGB(86, 172, 255),
	event = Color3.fromRGB(255, 156, 232),
	info = Color3.fromRGB(255, 255, 255),
	off = Color3.fromRGB(74, 78, 102),
	dark = Color3.fromRGB(22, 30, 26),
}

---------------------------------------------------------------- UI helpers

local function new(className, props, children)
	local inst = Instance.new(className)
	for k, v in props do
		if k ~= "Parent" then
			inst[k] = v
		end
	end
	for _, child in children or {} do
		child.Parent = inst
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function corner(radius)
	return new("UICorner", { CornerRadius = UDim.new(0, radius or 12) })
end

local function border(color)
	return new("UIStroke", {
		Color = color or C.line,
		Thickness = 2,
		Transparency = 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function padding(px)
	return new("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

local function maxText(size)
	return new("UITextSizeConstraint", { MaxTextSize = size })
end

local function label(props, children)
	if props.BackgroundTransparency == nil then
		props.BackgroundTransparency = 1
	end
	props.Font = props.Font or Enum.Font.FredokaOne
	props.TextColor3 = props.TextColor3 or C.text
	if props.TextScaled == nil then
		props.TextScaled = true
	end
	return new("TextLabel", props, children)
end

local function button(props, children)
	props.Font = props.Font or Enum.Font.FredokaOne
	props.TextScaled = true
	props.AutoButtonColor = true
	props.TextColor3 = props.TextColor3 or C.dark
	return new("TextButton", props, children)
end

---------------------------------------------------------------- HUD

local gui = new("ScreenGui", {
	Name = "SpillPatrolHUD",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})
local uiScale = new("UIScale", { Parent = gui })
local function rescale()
	local size = workspace.CurrentCamera.ViewportSize
	uiScale.Scale = math.clamp(math.min(size.X / 1280, size.Y / 760), 0.55, 1)
end
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
rescale()

-- Top bar: coins and bucket.
local top = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 10),
	Size = UDim2.fromOffset(540, 62),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0.08,
	Parent = gui,
}, { corner(16), border() })

local coinsLabel = label({
	Position = UDim2.fromOffset(18, 12),
	Size = UDim2.fromOffset(190, 38),
	Text = "💰 0",
	TextColor3 = C.coin,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = top,
})

local bucketBack = new("Frame", {
	Position = UDim2.fromOffset(220, 14),
	Size = UDim2.fromOffset(300, 34),
	BackgroundColor3 = Color3.fromRGB(16, 17, 28),
	ClipsDescendants = true,
	Parent = top,
}, { corner(10) })
local bucketFill = new("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = C.accent,
	Parent = bucketBack,
}, { corner(10) })
local bucketText = label({
	Size = UDim2.fromScale(1, 1),
	Text = "Bucket 0 / 25",
	ZIndex = 2,
	Parent = bucketBack,
}, { padding(6), maxText(22) })

-- Toasts under the top bar.
local toastList = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 82),
	Size = UDim2.fromOffset(560, 220),
	BackgroundTransparency = 1,
	Parent = gui,
}, {
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})
local toastCount = 0
local function toast(text, kind)
	toastCount += 1
	local item = label({
		Size = UDim2.fromOffset(540, 36),
		Text = text,
		TextColor3 = C[kind] or C.info,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.12,
		LayoutOrder = toastCount,
		Parent = toastList,
	}, { corner(10), padding(7), maxText(22) })
	local shown = {}
	for _, child in toastList:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(shown, child)
		end
	end
	if #shown > 4 then
		table.sort(shown, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		shown[1]:Destroy()
	end
	task.delay(3.2, function()
		if item.Parent then
			local fade = TweenService:Create(item, TweenInfo.new(0.4), { TextTransparency = 1, BackgroundTransparency = 1 })
			fade:Play()
			fade.Completed:Wait()
			item:Destroy()
		end
	end)
end

local fullBanner = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.72),
	Size = UDim2.fromOffset(620, 44),
	Text = "BUCKET FULL! Empty it on a green Dumpster pad",
	TextColor3 = C.bad,
	Visible = false,
	Parent = gui,
}, { new("UIStroke", { Thickness = 2, Transparency = 0.2 }) })

local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
label({
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -14),
	Size = UDim2.fromOffset(640, 26),
	Text = (if touchOnly then "Tap and hold on a spill to scrub it" else "Hold click on a spill to scrub it")
		.. "   ·   ⚡ = Scrubber Power needed",
	TextColor3 = C.sub,
	Parent = gui,
}, { new("UIStroke", { Thickness = 1.5, Transparency = 0.4 }) })

---------------------------------------------------------------- rows (shared by both shops)

local function makeRow(parent, order)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 60),
		BackgroundColor3 = C.row,
		LayoutOrder = order,
		Parent = parent,
	}, { corner(12) })
	local title = label({
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.new(1, -146, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	local desc = label({
		Position = UDim2.fromOffset(12, 34),
		Size = UDim2.new(1, -146, 0, 19),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = C.sub,
		Font = Enum.Font.GothamMedium,
		Parent = row,
	})
	local buy = button({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -9, 0.5, 0),
		Size = UDim2.fromOffset(124, 42),
		BackgroundColor3 = C.good,
		Text = "",
		Parent = row,
	}, { corner(10), padding(7) })
	return { title = title, desc = desc, buy = buy }
end

local function setButton(buy, text, enabled, color)
	buy.Text = text
	buy.BackgroundColor3 = if enabled then (color or C.good) else C.off
	buy.TextColor3 = if enabled then C.dark else C.sub
end

local function panelHeader(parent, titleText, subText, titleColor)
	local header = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 0,
		Parent = parent,
	}, { new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }) })
	local title = label({ Size = UDim2.new(1, 0, 0, 30), Text = titleText, TextColor3 = titleColor, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = header })
	local sub = label({
		Size = UDim2.new(1, 0, 0, 18),
		Text = subText,
		TextColor3 = C.sub,
		Font = Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 3,
		Parent = header,
	})
	return header, title, sub
end

local function stackPanel(props)
	props.BackgroundColor3 = C.panel
	props.BackgroundTransparency = 0.06
	props.AutomaticSize = Enum.AutomaticSize.Y
	return new("Frame", props, {
		corner(16),
		border(),
		padding(12),
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }),
	})
end

---------------------------------------------------------------- gear shop (personal coins)

local shopPanel = stackPanel({
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 16, 1, -86),
	Size = UDim2.fromOffset(380, 0),
	Visible = false,
	Parent = gui,
})
panelHeader(shopPanel, "🧽 YOUR GEAR", "Bought with your own coins. Saved between visits.", C.coin)
local gearRows = {}
for i, up in Config.Upgrades do
	local row = makeRow(shopPanel, i)
	gearRows[up.Id] = row
end

local shopButton = button({
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 16, 1, -16),
	Size = UDim2.fromOffset(176, 58),
	BackgroundColor3 = C.coin,
	Text = "🛒 Upgrades",
	Parent = gui,
}, { corner(14), padding(9), border(Color3.fromRGB(255, 240, 180)) })
shopButton.Activated:Connect(function()
	shopPanel.Visible = not shopPanel.Visible
end)

---------------------------------------------------------------- park panel (shared fund)

local parkPanel = stackPanel({
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 90),
	Size = UDim2.fromOffset(340, 0),
	Parent = gui,
})
local _, parkTitle = panelHeader(parkPanel, "🎡 PARK FUND", "Shared by the whole crew. Anyone can spend it.", C.event)
local fundLabel = label({
	Size = UDim2.new(1, 0, 0, 40),
	Text = "0",
	TextColor3 = C.event,
	TextXAlignment = Enum.TextXAlignment.Left,
	LayoutOrder = 1,
	Parent = parkPanel,
})
local parkRows = {}
for i, up in Config.ParkUpgrades do
	parkRows[up.Id] = makeRow(parkPanel, 10 + i)
end

-- Tap the panel title to fold the upgrade list away on small screens.
local parkFolded = false
local foldButton = button({
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 0),
	Size = UDim2.fromOffset(34, 30),
	BackgroundColor3 = C.row,
	TextColor3 = C.sub,
	Text = "–",
	Parent = parkTitle,
}, { corner(8), padding(4) })
foldButton.Activated:Connect(function()
	parkFolded = not parkFolded
	foldButton.Text = if parkFolded then "+" else "–"
	for _, row in parkRows do
		row.title.Parent.Visible = not parkFolded
	end
end)

---------------------------------------------------------------- refresh

local function refresh()
	local coins = player:GetAttribute("Coins") or 0
	local gunk = player:GetAttribute("Gunk") or 0
	local gunkMax = player:GetAttribute("GunkMax") or 1
	coinsLabel.Text = "💰 " .. fmt(coins)
	bucketFill.Size = UDim2.fromScale(math.clamp(gunk / gunkMax, 0, 1), 1)
	bucketFill.BackgroundColor3 = if gunk >= gunkMax then C.bad else C.accent
	bucketText.Text = string.format("Bucket  %s / %s", fmt(gunk), fmt(gunkMax))
	fullBanner.Visible = gunk >= gunkMax

	for _, up in Config.Upgrades do
		local row = gearRows[up.Id]
		local level = player:GetAttribute(up.Id) or 1
		row.title.Text = string.format("%s %s  ·  Lv %d", up.Icon, up.Display, level)
		if level >= up.Max then
			row.desc.Text = "Now " .. Config.upgradeLabel(up.Id, level)
			setButton(row.buy, "MAX", false)
		else
			local cost = Config.upgradeCost(up, level)
			row.desc.Text = string.format("Next: %s", Config.upgradeLabel(up.Id, level + 1))
			setButton(row.buy, "💰 " .. fmt(cost), coins >= cost, C.coin)
		end
	end

	local fund = parkState:GetAttribute("Fund") or 0
	fundLabel.Text = fmt(fund)
	local getAttr = function(name)
		return parkState:GetAttribute(name)
	end
	for _, up in Config.ParkUpgrades do
		local row = parkRows[up.Id]
		local cost, reason = Config.parkCost(up, getAttr)
		local detail = up.Desc
		if up.Kind == "level" then
			detail = string.format("%s  (%d/%d)", up.Desc, parkState:GetAttribute(up.Id) or 0, up.Max)
		end
		row.title.Text = up.Icon .. " " .. up.Display
		row.desc.Text = detail
		if cost then
			setButton(row.buy, fmt(cost), fund >= cost, C.event)
		elseif reason == "Open" then
			setButton(row.buy, "OPEN ✓", false)
		elseif reason == "Locked" then
			setButton(row.buy, "🔒", false)
		else
			setButton(row.buy, "MAX", false)
		end
	end
end

player.AttributeChanged:Connect(refresh)
parkState.AttributeChanged:Connect(refresh)
refresh()

local busy = false
local function purchase(remote, id)
	if busy then
		return
	end
	busy = true
	local ok, result, message = pcall(function()
		return remote:InvokeServer(id)
	end)
	busy = false
	if ok then
		toast(message or "", if result then "good" else "bad")
	end
end
for _, up in Config.Upgrades do
	gearRows[up.Id].buy.Activated:Connect(function()
		purchase(BuyUpgrade, up.Id)
	end)
end
for _, up in Config.ParkUpgrades do
	parkRows[up.Id].buy.Activated:Connect(function()
		purchase(BuyParkUpgrade, up.Id)
	end)
end

Notify.OnClientEvent:Connect(function(text, kind)
	toast(text, kind)
end)

---------------------------------------------------------------- scrubbing

local holding = false
local hooked = setmetatable({}, { __mode = "k" })

local function hookTool(tool)
	if hooked[tool] then
		return
	end
	hooked[tool] = true
	tool.Activated:Connect(function()
		holding = true
	end)
	tool.Deactivated:Connect(function()
		holding = false
	end)
	tool.Unequipped:Connect(function()
		holding = false
	end)
end

local function watchCharacter(character)
	holding = false
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child.Name == "Scrubber" then
			hookTool(child)
		end
	end
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and child.Name == "Scrubber" then
			hookTool(child)
		end
	end)
end
player.CharacterAdded:Connect(watchCharacter)
if player.Character then
	watchCharacter(player.Character)
end

local function holdingScrubber()
	local character = player.Character
	return character ~= nil and character:FindFirstChild("Scrubber") ~= nil
end

local function flatDistance(a, b)
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

-- The spill under the mouse if it's in reach; otherwise the nearest one you can scrub.
local function pickTarget(rootPosition)
	local aimed = mouse.Target
	if aimed and aimed.Parent == messesFolder and flatDistance(aimed.Position, rootPosition) <= Config.ScrubRange then
		return aimed
	end
	local power = player:GetAttribute("Power") or 1
	local best, bestDistance = nil, Config.ScrubRange
	for _, spill in messesFolder:GetChildren() do
		if (spill:GetAttribute("MinPower") or 1) <= power then
			local d = flatDistance(spill.Position, rootPosition)
			if d <= bestDistance then
				best, bestDistance = spill, d
			end
		end
	end
	return best
end

local highlight = new("Highlight", {
	FillColor = Color3.new(1, 1, 1),
	FillTransparency = 0.7,
	OutlineColor = Color3.new(1, 1, 1),
	DepthMode = Enum.HighlightDepthMode.Occluded,
	Enabled = false,
	Parent = workspace.CurrentCamera,
})

-- One reusable bubble emitter for the "scrubbing" foam.
local foamAnchor = new("Part", {
	Anchored = true,
	CanCollide = false,
	CanQuery = false,
	CanTouch = false,
	Transparency = 1,
	Size = Vector3.new(1, 1, 1),
	Parent = workspace.CurrentCamera,
})
local foam = new("ParticleEmitter", {
	Rate = 0,
	Speed = NumberRange.new(2, 5),
	SpreadAngle = Vector2.new(60, 60),
	Lifetime = NumberRange.new(0.3, 0.6),
	Size = NumberSequence.new(0.6, 0),
	Color = ColorSequence.new(Color3.fromRGB(235, 248, 255)),
	Acceleration = Vector3.new(0, 4, 0),
	Parent = foamAnchor,
})

local target = nil
local pulse = 0
RunService.RenderStepped:Connect(function(dt)
	pulse += dt
	if fullBanner.Visible then
		fullBanner.TextTransparency = 0.15 + 0.15 * math.sin(pulse * 6)
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not holdingScrubber() then
		target = nil
		highlight.Enabled = false
		return
	end
	target = pickTarget(root.Position)
	if target then
		local strongEnough = (target:GetAttribute("MinPower") or 1) <= (player:GetAttribute("Power") or 1)
		highlight.Adornee = target
		highlight.OutlineColor = if strongEnough then Color3.new(1, 1, 1) else C.bad
		highlight.Enabled = true
	else
		highlight.Enabled = false
	end
end)

task.spawn(function()
	while true do
		task.wait(Config.ScrubInterval)
		if holding and target and target.Parent == messesFolder and holdingScrubber() then
			ScrubRequest:FireServer(target)
			local gunk = player:GetAttribute("Gunk") or 0
			local gunkMax = player:GetAttribute("GunkMax") or 1
			if gunk < gunkMax and (target:GetAttribute("MinPower") or 1) <= (player:GetAttribute("Power") or 1) then
				foamAnchor.CFrame = CFrame.new(target.Position + Vector3.new(0, 0.4, 0))
				foam:Emit(6)
			end
		end
	end
end)

---------------------------------------------------------------- cleanup effect

CleanEffect.OnClientEvent:Connect(function(position, color, value)
	local camera = workspace.CurrentCamera
	if (camera.CFrame.Position - position).Magnitude > 160 then
		return
	end
	local anchor = new("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(position + Vector3.new(0, 0.5, 0)),
		Parent = workspace,
	})
	local burst = new("ParticleEmitter", {
		Rate = 0,
		Speed = NumberRange.new(8, 14),
		SpreadAngle = Vector2.new(180, 180),
		Lifetime = NumberRange.new(0.4, 0.8),
		Size = NumberSequence.new(0.6, 0),
		Color = ColorSequence.new(color),
		Acceleration = Vector3.new(0, -24, 0),
		Parent = anchor,
	})
	burst:Emit(24)

	local tag = new("BillboardGui", {
		Size = UDim2.fromOffset(120, 40),
		StudsOffset = Vector3.new(0, 2, 0),
		AlwaysOnTop = true,
		Parent = anchor,
	})
	local text = label({ Size = UDim2.fromScale(1, 1), Text = "+" .. fmt(value), TextColor3 = C.coin, Parent = tag })
	local outline = new("UIStroke", { Thickness = 2, Parent = text })
	TweenService:Create(tag, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 6, 0) }):Play()
	TweenService:Create(text, TweenInfo.new(1), { TextTransparency = 1 }):Play()
	TweenService:Create(outline, TweenInfo.new(1), { Transparency = 1 }):Play()
	Debris:AddItem(anchor, 1.5)
end)

toast("Welcome to Spill Patrol! Clean the park, fill the Park Fund, open new areas.", "event")
