--!strict
--[[
	SoftStudioSuite.client.lua
	Target: Roblox Studio (Client-side LocalScript -> StarterPlayerScripts)
	Features:
	  - Smooth glassmorphic top-bar menu (TweenService)
	  - 3D Character Viewport + Clown Morph & Funny Cosmetics (client-only)
	  - 2GB-RAM optimized animated Sky Pack (Realistic Sun/Clouds, Galaxy, Black Hole, Normal)
	  - Enemy/Bot Hitbox scaler & Show Hitbox toggle (starts OFF, excludes teammates)
	  - Medical/X-Ray through-wall 3D Skeleton (R15 & R6), animated Top Tracer lines,
	    and rotating under-foot Distance Ring (through-wall)
	  - Quick toggle buttons on the right side (slightly above vertical center)
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

--------------------------------------------------------------------------------
-- CONFIGURATION (Single source of truth for game-specific tuning)
--------------------------------------------------------------------------------
local CONFIG = {
	MenuTitle = "SOFT STUDIO",
	ToggleKey = Enum.KeyCode.RightShift,
	TeamCheck = true, -- Exclude teammates from Hitbox & X-Ray
	IncludeNPCs = true, -- Scan Workspace for non-player Humanoid models
	MaxRenderDistance = 500, -- Studs; keeps 2GB RAM devices smooth
	Hitbox = {
		Enabled = false,
		ShowHitbox = false, -- Starts OFF as requested
		Scale = 2.0,
		MinScale = 1.0,
		MaxScale = 6.0,
		BoxColor = Color3.fromRGB(255, 95, 110),
		BoxTransparency = 0.65,
	},
	XRay = {
		Enabled = false,
		ShowSkeleton = true,
		ShowTopTracer = true,
		ShowDistanceRing = true,
		SkeletonColor = Color3.fromRGB(120, 235, 255),
		TracerColor = Color3.fromRGB(130, 185, 255),
		RingColor = Color3.fromRGB(95, 255, 185),
	},
	Sky = {
		Mode = "Normal", -- "Normal" | "Realistic" | "Galaxy" | "BlackHole"
		StarCount = 28, -- Low part count for 2GB RAM mobile performance
	},
}

--------------------------------------------------------------------------------
-- STATE & CLEANUP REGISTRY
--------------------------------------------------------------------------------
local State = {
	MenuOpen = false,
	ActiveTab = "Character",
	ClownMorph = false,
	Cosmetics = {
		ClownNose = false,
		RainbowWig = false,
		GiantBowtie = false,
		ClownShoes = false,
		GoofyShades = false,
		PropellerHat = false,
	},
}

local OriginalHitboxSizes: { [BasePart]: Vector3 } = {}
local OriginalHitboxProps: { [BasePart]: { CanCollide: boolean, Transparency: number } } = {}
local OriginalBodyColors: { [BasePart]: Color3 } = {}
local AppliedCosmetics: { [string]: { Instance } } = {}
local TargetVisuals: { [Model]: {
	AdornmentFolder: Folder,
	Bones: { CylinderHandleAdornment },
	Joints: { SphereHandleAdornment },
	Ring: CylinderHandleAdornment,
	HitboxAdornment: BoxHandleAdornment,
	TracerLine: Frame,
	DistanceTag: BillboardGui,
	DistanceLabel: TextLabel,
} } = {}

local SkyRigFolder: Folder? = nil
local SkyObjects: { Instance } = {}
local SkyOrbitParts: { { Part: BasePart, Radius: number, Speed: number, Angle: number, Tilt: number } } = {}

-- Snapshot original Lighting so "Normal" restores cleanly
local LightingSnapshot = {
	ClockTime = Lighting.ClockTime,
	Brightness = Lighting.Brightness,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	ColorShift_Top = Lighting.ColorShift_Top,
	FogEnd = Lighting.FogEnd,
}
local OriginalSky: Sky? = Lighting:FindFirstChildOfClass("Sky")
local OriginalAtmosphere: Atmosphere? = Lighting:FindFirstChildOfClass("Atmosphere")
local OriginalClouds: Clouds? = Workspace.Terrain:FindFirstChildOfClass("Clouds")

--------------------------------------------------------------------------------
-- HELPER FUNCTIONS
--------------------------------------------------------------------------------
local function tween(obj: Instance, info: TweenInfo, props: { [string]: any }): Tween
	local t = TweenService:Create(obj, info, props)
	t:Play()
	return t
end

local TWEEN_FAST = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TWEEN_SMOOTH = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local function isTeammate(model: Model): boolean
	if not CONFIG.TeamCheck then
		return false
	end
	local plr = Players:GetPlayerFromCharacter(model)
	if plr then
		if plr == LocalPlayer then
			return true
		end
		if LocalPlayer.Team ~= nil and plr.Team == LocalPlayer.Team then
			return true
		end
	end
	return false
end

local function isValidTarget(model: Model): boolean
	if not model or not model.Parent then
		return false
	end
	if model == LocalPlayer.Character then
		return false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp or hum.Health <= 0 then
		return false
	end
	local isPlayer = Players:GetPlayerFromCharacter(model) ~= nil
	if not isPlayer and not CONFIG.IncludeNPCs then
		return false
	end
	if isTeammate(model) then
		return false
	end
	return true
end

--------------------------------------------------------------------------------
-- UI CONSTRUCTION (Soft, Smooth Glassmorphic Top-Bar)
--------------------------------------------------------------------------------
local ExistingGui = PlayerGui:FindFirstChild("SoftStudioSuiteGui")
if ExistingGui then
	ExistingGui:Destroy()
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "SoftStudioSuiteGui"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = PlayerGui

-- Tracer overlay container (behind main UI)
local TracerContainer = Instance.new("Frame")
TracerContainer.Name = "TracerLayer"
TracerContainer.Size = UDim2.fromScale(1, 1)
TracerContainer.BackgroundTransparency = 1
TracerContainer.ZIndex = 1
TracerContainer.Parent = ScreenGui

-- Top Soft Pill Bar
local TopBar = Instance.new("Frame")
TopBar.Name = "SoftTopBar"
TopBar.AnchorPoint = Vector2.new(0.5, 0)
TopBar.Position = UDim2.new(0.5, 0, 0, 14)
TopBar.Size = UDim2.fromOffset(420, 44)
TopBar.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
TopBar.BackgroundTransparency = 0.14
TopBar.ZIndex = 20
TopBar.Parent = ScreenGui

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(1, 0)
topCorner.Parent = TopBar

local topStroke = Instance.new("UIStroke")
topStroke.Color = Color3.fromRGB(130, 170, 255)
topStroke.Transparency = 0.68
topStroke.Thickness = 1.2
topStroke.Parent = TopBar

local topGradient = Instance.new("UIGradient")
topGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(28, 34, 52)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(18, 21, 32)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(28, 34, 52)),
})
topGradient.Parent = TopBar

local BrandLabel = Instance.new("TextLabel")
BrandLabel.Size = UDim2.new(0, 130, 1, 0)
BrandLabel.Position = UDim2.fromOffset(16, 0)
BrandLabel.BackgroundTransparency = 1
BrandLabel.Font = Enum.Font.GothamBold
BrandLabel.Text = "✦ " .. CONFIG.MenuTitle
BrandLabel.TextColor3 = Color3.fromRGB(235, 242, 255)
BrandLabel.TextSize = 13
BrandLabel.TextXAlignment = Enum.TextXAlignment.Left
BrandLabel.ZIndex = 21
BrandLabel.Parent = TopBar

local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(1, -196, 1, -10)
TabBar.Position = UDim2.fromOffset(142, 5)
TabBar.BackgroundTransparency = 1
TabBar.ZIndex = 21
TabBar.Parent = TopBar

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
tabLayout.Padding = UDim.new(0, 6)
tabLayout.Parent = TabBar

local CollapseBtn = Instance.new("TextButton")
CollapseBtn.Size = UDim2.fromOffset(32, 32)
CollapseBtn.Position = UDim2.new(1, -40, 0.5, -16)
CollapseBtn.BackgroundColor3 = Color3.fromRGB(36, 42, 62)
CollapseBtn.BackgroundTransparency = 0.25
CollapseBtn.Font = Enum.Font.GothamBold
CollapseBtn.Text = "▾"
CollapseBtn.TextColor3 = Color3.fromRGB(200, 220, 255)
CollapseBtn.TextSize = 14
CollapseBtn.AutoButtonColor = false
CollapseBtn.ZIndex = 22
CollapseBtn.Parent = TopBar
Instance.new("UICorner", CollapseBtn).CornerRadius = UDim.new(1, 0)

-- Main Dropdown Panel
local MainPanel = Instance.new("Frame")
MainPanel.Name = "MainPanel"
MainPanel.AnchorPoint = Vector2.new(0.5, 0)
MainPanel.Position = UDim2.new(0.5, 0, 0, 66)
MainPanel.Size = UDim2.fromOffset(540, 0)
MainPanel.ClipsDescendants = true
MainPanel.Visible = false
MainPanel.BackgroundColor3 = Color3.fromRGB(14, 16, 24)
MainPanel.BackgroundTransparency = 0.10
MainPanel.ZIndex = 18
MainPanel.Parent = ScreenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 18)
panelCorner.Parent = MainPanel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(120, 165, 255)
panelStroke.Transparency = 0.72
panelStroke.Thickness = 1.2
panelStroke.Parent = MainPanel

-- Tab Pages Container
local PagesFolder = Instance.new("Folder")
PagesFolder.Name = "Pages"
PagesFolder.Parent = MainPanel

local TabButtons: { [string]: TextButton } = {}
local TabPages: { [string]: ScrollingFrame } = {}

local function createPage(name: string): ScrollingFrame
	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.Size = UDim2.new(1, -24, 1, -24)
	page.Position = UDim2.fromOffset(12, 12)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 3
	page.ScrollBarImageColor3 = Color3.fromRGB(115, 165, 255)
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.ZIndex = 19
	page.Parent = PagesFolder

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	TabPages[name] = page
	return page
end

local function setMenuOpen(open: boolean)
	State.MenuOpen = open
	if open then
		MainPanel.Visible = true
		CollapseBtn.Text = "▴"
		tween(MainPanel, TWEEN_SMOOTH, { Size = UDim2.fromOffset(540, 350) })
	else
		CollapseBtn.Text = "▾"
		local tw = tween(MainPanel, TWEEN_FAST, { Size = UDim2.fromOffset(540, 0) })
		tw.Completed:Connect(function()
			if not State.MenuOpen then
				MainPanel.Visible = false
			end
		end)
	end
end

local function switchTab(tabName: string)
	State.ActiveTab = tabName
	for name, btn in pairs(TabButtons) do
		local active = (name == tabName)
		tween(btn, TWEEN_FAST, {
			BackgroundTransparency = active and 0.15 or 0.85,
			TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(170, 182, 210),
		})
	end
	for name, page in pairs(TabPages) do
		page.Visible = (name == tabName)
	end
	if not State.MenuOpen then
		setMenuOpen(true)
	end
end

local TAB_DEFS = {
	{ Id = "Character", Label = "Karakter" },
	{ Id = "Sky", Label = "Gökyüzü" },
	{ Id = "Hitbox", Label = "Hitbox" },
	{ Id = "XRay", Label = "X-Ray" },
}

for _, def in ipairs(TAB_DEFS) do
	createPage(def.Id)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(56, 28)
	btn.BackgroundColor3 = Color3.fromRGB(80, 125, 235)
	btn.BackgroundTransparency = 0.85
	btn.Font = Enum.Font.GothamSemibold
	btn.Text = def.Label
	btn.TextColor3 = Color3.fromRGB(170, 182, 210)
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.ZIndex = 22
	btn.Parent = TabBar
	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)
	btn.MouseButton1Click:Connect(function()
		switchTab(def.Id)
	end)
	TabButtons[def.Id] = btn
end

CollapseBtn.MouseButton1Click:Connect(function()
	setMenuOpen(not State.MenuOpen)
end)

--------------------------------------------------------------------------------
-- UI COMPONENT BUILDERS
--------------------------------------------------------------------------------
local function addSectionTitle(parent: Instance, text: string)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 22)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = text
	lbl.TextColor3 = Color3.fromRGB(150, 185, 255)
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 20
	lbl.Parent = parent
end

local function addToggleRow(
	parent: Instance,
	title: string,
	subtitle: string,
	initial: boolean,
	onChanged: (boolean) -> ()
): (boolean) -> ()
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 48)
	row.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	row.BackgroundTransparency = 0.25
	row.ZIndex = 20
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 12)

	local tLbl = Instance.new("TextLabel")
	tLbl.Size = UDim2.new(1, -76, 0, 20)
	tLbl.Position = UDim2.fromOffset(12, 6)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamSemibold
	tLbl.Text = title
	tLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
	tLbl.TextSize = 13
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.ZIndex = 21
	tLbl.Parent = row

	local sLbl = Instance.new("TextLabel")
	sLbl.Size = UDim2.new(1, -76, 0, 16)
	sLbl.Position = UDim2.fromOffset(12, 26)
	sLbl.BackgroundTransparency = 1
	sLbl.Font = Enum.Font.Gotham
	sLbl.Text = subtitle
	sLbl.TextColor3 = Color3.fromRGB(150, 160, 185)
	sLbl.TextSize = 11
	sLbl.TextXAlignment = Enum.TextXAlignment.Left
	sLbl.ZIndex = 21
	sLbl.Parent = row

	local track = Instance.new("TextButton")
	track.Size = UDim2.fromOffset(44, 24)
	track.Position = UDim2.new(1, -56, 0.5, -12)
	track.BackgroundColor3 = initial and Color3.fromRGB(95, 160, 255) or Color3.fromRGB(52, 58, 76)
	track.Text = ""
	track.AutoButtonColor = false
	track.ZIndex = 21
	track.Parent = row
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(18, 18)
	knob.Position = initial and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.ZIndex = 22
	knob.Parent = track
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local value = initial
	local function setVisual(v: boolean)
		value = v
		tween(track, TWEEN_FAST, {
			BackgroundColor3 = v and Color3.fromRGB(95, 160, 255) or Color3.fromRGB(52, 58, 76),
		})
		tween(knob, TWEEN_FAST, {
			Position = v and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3),
		})
	end

	track.MouseButton1Click:Connect(function()
		setVisual(not value)
		onChanged(value)
	end)

	return setVisual
end

local function addSliderRow(
	parent: Instance,
	title: string,
	minVal: number,
	maxVal: number,
	initial: number,
	onChanged: (number) -> ()
)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 56)
	row.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	row.BackgroundTransparency = 0.25
	row.ZIndex = 20
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 12)

	local tLbl = Instance.new("TextLabel")
	tLbl.Size = UDim2.new(0.7, 0, 0, 20)
	tLbl.Position = UDim2.fromOffset(12, 6)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamSemibold
	tLbl.Text = title
	tLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
	tLbl.TextSize = 13
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.ZIndex = 21
	tLbl.Parent = row

	local vLbl = Instance.new("TextLabel")
	vLbl.Size = UDim2.new(0.25, 0, 0, 20)
	vLbl.Position = UDim2.new(0.75, -12, 0, 6)
	vLbl.BackgroundTransparency = 1
	vLbl.Font = Enum.Font.GothamBold
	vLbl.Text = string.format("%.1fx", initial)
	vLbl.TextColor3 = Color3.fromRGB(130, 185, 255)
	vLbl.TextSize = 12
	vLbl.TextXAlignment = Enum.TextXAlignment.Right
	vLbl.ZIndex = 21
	vLbl.Parent = row

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, -24, 0, 8)
	bar.Position = UDim2.fromOffset(12, 36)
	bar.BackgroundColor3 = Color3.fromRGB(45, 50, 68)
	bar.ZIndex = 21
	bar.Parent = row
	Instance.new("UICorner", bar).CornerRadius = UDim.new(1, 0)

	local alpha0 = math.clamp((initial - minVal) / (maxVal - minVal), 0, 1)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(alpha0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(95, 160, 255)
	fill.ZIndex = 22
	fill.Parent = bar
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

	local dragging = false
	local function updateFromInput(inputX: number)
		local rel = math.clamp((inputX - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		fill.Size = UDim2.fromScale(rel, 1)
		local val = minVal + rel * (maxVal - minVal)
		val = math.floor(val * 10 + 0.5) / 10
		vLbl.Text = string.format("%.1fx", val)
		onChanged(val)
	end

	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			updateFromInput(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			updateFromInput(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

--------------------------------------------------------------------------------
-- 1. CHARACTER TAB (3D Viewport + Clown Morph + Funny Cosmetics)
--------------------------------------------------------------------------------
local CharPage = TabPages["Character"]

local ViewportCard = Instance.new("Frame")
ViewportCard.Size = UDim2.new(1, 0, 0, 160)
ViewportCard.BackgroundColor3 = Color3.fromRGB(20, 24, 36)
ViewportCard.BackgroundTransparency = 0.2
ViewportCard.ZIndex = 20
ViewportCard.Parent = CharPage
Instance.new("UICorner", ViewportCard).CornerRadius = UDim.new(0, 14)

local CharViewport = Instance.new("ViewportFrame")
CharViewport.Size = UDim2.new(0, 150, 1, -12)
CharViewport.Position = UDim2.fromOffset(8, 6)
CharViewport.BackgroundColor3 = Color3.fromRGB(14, 17, 26)
CharViewport.BackgroundTransparency = 0.1
CharViewport.Ambient = Color3.fromRGB(190, 200, 225)
CharViewport.LightColor = Color3.fromRGB(255, 255, 255)
CharViewport.ZIndex = 21
CharViewport.Parent = ViewportCard
Instance.new("UICorner", CharViewport).CornerRadius = UDim.new(0, 12)

local ViewportWorld = Instance.new("WorldModel")
ViewportWorld.Parent = CharViewport

local ViewportCam = Instance.new("Camera")
ViewportCam.Parent = CharViewport
CharViewport.CurrentCamera = ViewportCam

local CharInfo = Instance.new("TextLabel")
CharInfo.Size = UDim2.new(1, -176, 1, -20)
CharInfo.Position = UDim2.fromOffset(168, 10)
CharInfo.BackgroundTransparency = 1
CharInfo.Font = Enum.Font.Gotham
CharInfo.Text = "3D Canlı Önizleme\n\nTüm kozmetikler ve palyaço dönüşümü yalnızca senin ekranında görünür."
CharInfo.TextColor3 = Color3.fromRGB(205, 215, 240)
CharInfo.TextSize = 12
CharInfo.TextWrapped = true
CharInfo.TextXAlignment = Enum.TextXAlignment.Left
CharInfo.TextYAlignment = Enum.TextYAlignment.Top
CharInfo.ZIndex = 21
CharInfo.Parent = ViewportCard

local ViewportClone: Model? = nil
local function refreshViewportPreview()
	if ViewportClone then
		ViewportClone:Destroy()
		ViewportClone = nil
	end
	local char = LocalPlayer.Character
	if not char then
		return
	end
	local prevArch = char.Archivable
	char.Archivable = true
	local clone = char:Clone()
	char.Archivable = prevArch
	if not clone then
		return
	end
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	clone.Parent = ViewportWorld
	clone:PivotTo(CFrame.new(0, 0, 0))
	ViewportClone = clone
end

local function attachPartToLimb(char: Model, limbNames: { string }, part: BasePart, offset: CFrame): boolean
	local targetLimb: BasePart? = nil
	for _, n in ipairs(limbNames) do
		local found = char:FindFirstChild(n)
		if found and found:IsA("BasePart") then
			targetLimb = found
			break
		end
	end
	if not targetLimb then
		return false
	end
	part.Massless = true
	part.CanCollide = false
	part.Anchored = false
	part.CFrame = targetLimb.CFrame * offset
	part.Parent = char
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = targetLimb
	weld.Part1 = part
	weld.Parent = part
	return true
end

local function removeCosmetic(key: string)
	if AppliedCosmetics[key] then
		for _, inst in ipairs(AppliedCosmetics[key]) do
			if inst and inst.Parent then
				inst:Destroy()
			end
		end
		AppliedCosmetics[key] = nil
	end
end

local function applyCosmetic(key: string, enabled: boolean)
	State.Cosmetics[key] = enabled
	removeCosmetic(key)
	local char = LocalPlayer.Character
	if not char or not enabled then
		refreshViewportPreview()
		return
	end

	local created: { Instance } = {}

	if key == "ClownNose" then
		local nose = Instance.new("Part")
		nose.Name = "SoftCosmetic_ClownNose"
		nose.Shape = Enum.PartType.Ball
		nose.Size = Vector3.new(0.42, 0.42, 0.42)
		nose.Color = Color3.fromRGB(255, 45, 65)
		nose.Material = Enum.Material.SmoothPlastic
		if attachPartToLimb(char, { "Head" }, nose, CFrame.new(0, -0.05, -0.62)) then
			table.insert(created, nose)
		else
			nose:Destroy()
		end
	elseif key == "RainbowWig" then
		local colors = {
			Color3.fromRGB(255, 70, 90),
			Color3.fromRGB(255, 200, 60),
			Color3.fromRGB(80, 220, 140),
			Color3.fromRGB(90, 175, 255),
			Color3.fromRGB(200, 105, 255),
		}
		local offsets = {
			CFrame.new(-0.7, 0.45, 0),
			CFrame.new(0.7, 0.45, 0),
			CFrame.new(0, 0.72, 0),
			CFrame.new(-0.45, 0.55, 0.45),
			CFrame.new(0.45, 0.55, 0.45),
		}
		for i, off in ipairs(offsets) do
			local puff = Instance.new("Part")
			puff.Name = "SoftCosmetic_Wig_" .. i
			puff.Shape = Enum.PartType.Ball
			puff.Size = Vector3.new(0.95, 0.95, 0.95)
			puff.Color = colors[i]
			puff.Material = Enum.Material.Fabric
			if attachPartToLimb(char, { "Head" }, puff, off) then
				table.insert(created, puff)
			else
				puff:Destroy()
			end
		end
	elseif key == "GiantBowtie" then
		for _, side in ipairs({ -1, 1 }) do
			local wing = Instance.new("Part")
			wing.Name = "SoftCosmetic_Bowtie"
			wing.Size = Vector3.new(0.85, 0.55, 0.22)
			wing.Color = Color3.fromRGB(255, 215, 60)
			wing.Material = Enum.Material.Neon
			local cf = CFrame.new(side * 0.48, 0.65, -0.62) * CFrame.Angles(0, 0, side * math.rad(14))
			if attachPartToLimb(char, { "UpperTorso", "Torso" }, wing, cf) then
				table.insert(created, wing)
			else
				wing:Destroy()
			end
		end
	elseif key == "ClownShoes" then
		for _, pair in ipairs({
			{ "LeftFoot", "Left Leg" },
			{ "RightFoot", "Right Leg" },
		}) do
			local shoe = Instance.new("Part")
			shoe.Name = "SoftCosmetic_ClownShoe"
			shoe.Size = Vector3.new(0.95, 0.55, 1.9)
			shoe.Color = Color3.fromRGB(255, 95, 45)
			shoe.Material = Enum.Material.SmoothPlastic
			if attachPartToLimb(char, pair, shoe, CFrame.new(0, -0.35, -0.45)) then
				table.insert(created, shoe)
			else
				shoe:Destroy()
			end
		end
	elseif key == "GoofyShades" then
		for _, side in ipairs({ -1, 1 }) do
			local lens = Instance.new("Part")
			lens.Name = "SoftCosmetic_Shade"
			lens.Size = Vector3.new(0.55, 0.38, 0.12)
			lens.Color = Color3.fromRGB(255, 70, 210)
			lens.Material = Enum.Material.Neon
			if attachPartToLimb(char, { "Head" }, lens, CFrame.new(side * 0.3, 0.14, -0.6)) then
				table.insert(created, lens)
			else
				lens:Destroy()
			end
		end
	elseif key == "PropellerHat" then
		local cap = Instance.new("Part")
		cap.Name = "SoftCosmetic_PropCap"
		cap.Shape = Enum.PartType.Cylinder
		cap.Size = Vector3.new(0.28, 1.35, 1.35)
		cap.Color = Color3.fromRGB(90, 195, 255)
		cap.Material = Enum.Material.SmoothPlastic
		if attachPartToLimb(char, { "Head" }, cap, CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90))) then
			table.insert(created, cap)
			local blade = Instance.new("Part")
			blade.Name = "SoftCosmetic_PropBlade"
			blade.Size = Vector3.new(1.6, 0.08, 0.22)
			blade.Color = Color3.fromRGB(255, 230, 70)
			blade.Material = Enum.Material.Neon
			attachPartToLimb(char, { "Head" }, blade, CFrame.new(0, 0.85, 0))
			table.insert(created, blade)
		else
			cap:Destroy()
		end
	end

	AppliedCosmetics[key] = created
	refreshViewportPreview()
end

local function setClownMorph(enabled: boolean)
	State.ClownMorph = enabled
	local char = LocalPlayer.Character
	if not char then
		return
	end
	if enabled then
		for _, part in ipairs(char:GetDescendants()) do
			if part:IsA("BasePart") and not string.find(part.Name, "SoftCosmetic_") then
				if OriginalBodyColors[part] == nil then
					OriginalBodyColors[part] = part.Color
				end
				if part.Name == "Head" then
					part.Color = Color3.fromRGB(255, 248, 245)
				elseif string.find(part.Name, "Torso") then
					part.Color = Color3.fromRGB(255, 210, 55)
				elseif string.find(part.Name, "Arm") or string.find(part.Name, "Hand") then
					part.Color = Color3.fromRGB(95, 190, 255)
				else
					part.Color = Color3.fromRGB(255, 85, 125)
				end
			end
		end
		applyCosmetic("ClownNose", true)
		applyCosmetic("RainbowWig", true)
		applyCosmetic("GiantBowtie", true)
		applyCosmetic("ClownShoes", true)
	else
		for part, origCol in pairs(OriginalBodyColors) do
			if part and part.Parent then
				part.Color = origCol
			end
		end
		table.clear(OriginalBodyColors)
		applyCosmetic("ClownNose", false)
		applyCosmetic("RainbowWig", false)
		applyCosmetic("GiantBowtie", false)
		applyCosmetic("ClownShoes", false)
	end
	refreshViewportPreview()
end

addSectionTitle(CharPage, "Dönüşüm & Komik Kozmetikler")
addToggleRow(CharPage, "Palyaçoya Dönüş (Tam Set)", "Yüz boyası, burun, peruk, papyon ve dev ayakkabılar", false, setClownMorph)
addToggleRow(CharPage, "Kırmızı Palyaço Burnu", "Parlak kırmızı komik burun tak/çıkar", false, function(v) applyCosmetic("ClownNose", v) end)
addToggleRow(CharPage, "Gökkuşağı Afro Peruk", "5 renkli dev kabarık palyaço peruğu", false, function(v) applyCosmetic("RainbowWig", v) end)
addToggleRow(CharPage, "Dev Neon Papyon", "Parlayan büyük sarı papyon", false, function(v) applyCosmetic("GiantBowtie", v) end)
addToggleRow(CharPage, "Dev Palyaço Ayakkabıları", "Büyük turuncu komik ayakkabılar", false, function(v) applyCosmetic("ClownShoes", v) end)
addToggleRow(CharPage, "Çılgın Neon Gözlük", "Pembe parlayan parti gözlüğü", false, function(v) applyCosmetic("GoofyShades", v) end)
addToggleRow(CharPage, "Dönen Pervaneli Şapka", "Kafada sürekli dönen renkli pervane", false, function(v) applyCosmetic("PropellerHat", v) end)

--------------------------------------------------------------------------------
-- 2. SKY PACK TAB (2GB RAM Optimized Animated Skies)
--------------------------------------------------------------------------------
local SkyPage = TabPages["Sky"]

local function clearCustomSky()
	if SkyRigFolder then
		SkyRigFolder:Destroy()
		SkyRigFolder = nil
	end
	for _, obj in ipairs(SkyObjects) do
		if obj and obj.Parent then
			obj:Destroy()
		end
	end
	table.clear(SkyObjects)
	table.clear(SkyOrbitParts)
end

local function restoreNormalSky()
	clearCustomSky()
	Lighting.ClockTime = LightingSnapshot.ClockTime
	Lighting.Brightness = LightingSnapshot.Brightness
	Lighting.Ambient = LightingSnapshot.Ambient
	Lighting.OutdoorAmbient = LightingSnapshot.OutdoorAmbient
	Lighting.ColorShift_Top = LightingSnapshot.ColorShift_Top
	Lighting.FogEnd = LightingSnapshot.FogEnd
	for _, c in ipairs(Lighting:GetChildren()) do
		if c.Name == "SoftSkyEffect" then
			c:Destroy()
		end
	end
	if OriginalSky then
		OriginalSky.Parent = Lighting
	end
	if OriginalAtmosphere then
		OriginalAtmosphere.Parent = Lighting
	end
	if OriginalClouds then
		OriginalClouds.Parent = Workspace.Terrain
	end
end

local function applySkyMode(mode: string)
	CONFIG.Sky.Mode = mode
	restoreNormalSky()
	if mode == "Normal" then
		return
	end

	local rig = Instance.new("Folder")
	rig.Name = "SoftSkyRig"
	rig.Parent = Workspace.CurrentCamera
	SkyRigFolder = rig

	if mode == "Realistic" then
		Lighting.ClockTime = 16.8
		Lighting.Brightness = 2.6
		Lighting.Ambient = Color3.fromRGB(95, 110, 140)
		Lighting.OutdoorAmbient = Color3.fromRGB(130, 145, 175)

		local atmo = Instance.new("Atmosphere")
		atmo.Name = "SoftSkyEffect"
		atmo.Density = 0.34
		atmo.Offset = 0.25
		atmo.Color = Color3.fromRGB(200, 215, 255)
		atmo.Decay = Color3.fromRGB(255, 170, 115)
		atmo.Glare = 0.45
		atmo.Haze = 1.6
		atmo.Parent = Lighting
		table.insert(SkyObjects, atmo)

		local sunRays = Instance.new("SunRaysEffect")
		sunRays.Name = "SoftSkyEffect"
		sunRays.Intensity = 0.18
		sunRays.Spread = 0.75
		sunRays.Parent = Lighting
		table.insert(SkyObjects, sunRays)

		local clouds = Instance.new("Clouds")
		clouds.Name = "SoftSkyEffect"
		clouds.Cover = 0.62
		clouds.Density = 0.75
		clouds.Color = Color3.fromRGB(255, 244, 232)
		clouds.Parent = Workspace.Terrain
		table.insert(SkyObjects, clouds)
	elseif mode == "Galaxy" or mode == "BlackHole" then
		Lighting.ClockTime = 0
		Lighting.Brightness = 0.8
		Lighting.Ambient = Color3.fromRGB(38, 42, 72)
		Lighting.OutdoorAmbient = Color3.fromRGB(45, 50, 88)

		local bloom = Instance.new("BloomEffect")
		bloom.Name = "SoftSkyEffect"
		bloom.Intensity = 0.75
		bloom.Size = 22
		bloom.Threshold = 0.85
		bloom.Parent = Lighting
		table.insert(SkyObjects, bloom)

		-- Lightweight animated starfield (capped at CONFIG.Sky.StarCount for 2GB RAM)
		for i = 1, CONFIG.Sky.StarCount do
			local star = Instance.new("Part")
			star.Name = "SoftStar"
			star.Shape = Enum.PartType.Ball
			local sz = (i % 3 == 0) and 2.4 or 1.3
			star.Size = Vector3.new(sz, sz, sz)
			star.Material = Enum.Material.Neon
			star.Anchored = true
			star.CanCollide = false
			star.CastShadow = false
			star.Color = (i % 2 == 0) and Color3.fromRGB(165, 205, 255) or Color3.fromRGB(225, 175, 255)
			star.Parent = rig

			table.insert(SkyOrbitParts, {
				Part = star,
				Radius = 240 + (i % 5) * 28,
				Speed = 0.08 + (i % 4) * 0.03,
				Angle = (i / CONFIG.Sky.StarCount) * math.pi * 2,
				Tilt = ((i % 7) - 3) * 0.18,
			})
		end

		if mode == "BlackHole" then
			-- Event horizon core
			local core = Instance.new("Part")
			core.Name = "BlackHoleCore"
			core.Shape = Enum.PartType.Ball
			core.Size = Vector3.new(44, 44, 44)
			core.Color = Color3.fromRGB(2, 2, 5)
			core.Material = Enum.Material.SmoothPlastic
			core.Anchored = true
			core.CanCollide = false
			core.CastShadow = false
			core.Parent = rig

			-- Glowing accretion ring
			local disk = Instance.new("Part")
			disk.Name = "AccretionDisk"
			disk.Shape = Enum.PartType.Cylinder
			disk.Size = Vector3.new(1.5, 96, 96)
			disk.Color = Color3.fromRGB(255, 135, 55)
			disk.Material = Enum.Material.Neon
			disk.Transparency = 0.25
			disk.Anchored = true
			disk.CanCollide = false
			disk.CastShadow = false
			disk.Parent = rig
		end
	end
end

addSectionTitle(SkyPage, "Gökyüzü Modları (2GB RAM Dostu & Animasyonlu)")
local SkyModeButtons: { [string]: TextButton } = {}
local function addSkyOption(mode: string, title: string, desc: string)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 50)
	btn.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	btn.BackgroundTransparency = 0.2
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 20
	btn.Parent = SkyPage
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(115, 165, 255)
	stroke.Transparency = (mode == "Normal") and 0.2 or 0.85
	stroke.Thickness = 1.4
	stroke.Parent = btn

	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, -24, 0, 20)
	t.Position = UDim2.fromOffset(12, 6)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamSemibold
	t.Text = title
	t.TextColor3 = Color3.fromRGB(240, 245, 255)
	t.TextSize = 13
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.ZIndex = 21
	t.Parent = btn

	local d = Instance.new("TextLabel")
	d.Size = UDim2.new(1, -24, 0, 16)
	d.Position = UDim2.fromOffset(12, 26)
	d.BackgroundTransparency = 1
	d.Font = Enum.Font.Gotham
	d.Text = desc
	d.TextColor3 = Color3.fromRGB(150, 160, 185)
	d.TextSize = 11
	d.TextXAlignment = Enum.TextXAlignment.Left
	d.ZIndex = 21
	d.Parent = btn

	SkyModeButtons[mode] = btn
	btn.MouseButton1Click:Connect(function()
		applySkyMode(mode)
		for m, b in pairs(SkyModeButtons) do
			local st = b:FindFirstChildOfClass("UIStroke")
			if st then
				tween(st, TWEEN_FAST, { Transparency = (m == mode) and 0.15 or 0.85 })
			end
		end
	end)
end

addSkyOption("Normal", "Normal Gökyüzü", "Oyunun orijinal gökyüzü ve ışık ayarlarına dön")
addSkyOption("Realistic", "Gerçekçi Güneş & Bulutlar", "Hareketli bulut katmanı, güneş ışınları ve atmosfer")
addSkyOption("Galaxy", "Derin Galaksi (2GB Optimize)", "Hafif animasyonlu yıldız kümesi ve uzay atmosferi")
addSkyOption("BlackHole", "Kara Delik & Yığılma Diski", "Dönen parlak halka, olay ufku ve yörünge yıldızları")

--------------------------------------------------------------------------------
-- 3. HITBOX & X-RAY SYSTEMS (Enemy-only, Teammate-safe)
--------------------------------------------------------------------------------
local HitboxPage = TabPages["Hitbox"]
local XRayPage = TabPages["XRay"]

local syncQuickButtons: () -> ()

local function restoreAllHitboxes()
	for hrp, origSize in pairs(OriginalHitboxSizes) do
		if hrp and hrp.Parent then
			hrp.Size = origSize
			local props = OriginalHitboxProps[hrp]
			if props then
				hrp.CanCollide = props.CanCollide
				hrp.Transparency = props.Transparency
			end
		end
	end
	table.clear(OriginalHitboxSizes)
	table.clear(OriginalHitboxProps)
end

local function updateHitboxForModel(model: Model)
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	if CONFIG.Hitbox.Enabled then
		if not OriginalHitboxSizes[hrp] then
			OriginalHitboxSizes[hrp] = hrp.Size
			OriginalHitboxProps[hrp] = {
				CanCollide = hrp.CanCollide,
				Transparency = hrp.Transparency,
			}
		end
		local base = OriginalHitboxSizes[hrp]
		hrp.Size = base * CONFIG.Hitbox.Scale
		hrp.CanCollide = false
	else
		if OriginalHitboxSizes[hrp] then
			hrp.Size = OriginalHitboxSizes[hrp]
			local props = OriginalHitboxProps[hrp]
			if props then
				hrp.CanCollide = props.CanCollide
				hrp.Transparency = props.Transparency
			end
			OriginalHitboxSizes[hrp] = nil
			OriginalHitboxProps[hrp] = nil
		end
	end
end

-- R15 & R6 bone pairs for anatomical skeleton
local R15_BONES = {
	{ "Head", "UpperTorso" },
	{ "UpperTorso", "LowerTorso" },
	{ "UpperTorso", "LeftUpperArm" },
	{ "LeftUpperArm", "LeftLowerArm" },
	{ "LeftLowerArm", "LeftHand" },
	{ "UpperTorso", "RightUpperArm" },
	{ "RightUpperArm", "RightLowerArm" },
	{ "RightLowerArm", "RightHand" },
	{ "LowerTorso", "LeftUpperLeg" },
	{ "LeftUpperLeg", "LeftLowerLeg" },
	{ "LeftLowerLeg", "LeftFoot" },
	{ "LowerTorso", "RightUpperLeg" },
	{ "RightUpperLeg", "RightLowerLeg" },
	{ "RightLowerLeg", "RightFoot" },
}

local R6_BONES = {
	{ "Head", "Torso" },
	{ "Torso", "Left Arm" },
	{ "Torso", "Right Arm" },
	{ "Torso", "Left Leg" },
	{ "Torso", "Right Leg" },
}

local function destroyTargetVisuals(model: Model)
	local v = TargetVisuals[model]
	if not v then
		return
	end
	if v.AdornmentFolder then
		v.AdornmentFolder:Destroy()
	end
	if v.TracerLine then
		v.TracerLine:Destroy()
	end
	if v.DistanceTag then
		v.DistanceTag:Destroy()
	end
	TargetVisuals[model] = nil
end

local function createTargetVisuals(model: Model)
	if TargetVisuals[model] then
		return TargetVisuals[model]
	end
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return nil
	end

	local folder = Instance.new("Folder")
	folder.Name = "SoftVisuals_" .. model.Name
	folder.Parent = ScreenGui

	local bones: { CylinderHandleAdornment } = {}
	for i = 1, 14 do
		local cyl = Instance.new("CylinderHandleAdornment")
		cyl.Adornee = hrp
		cyl.AlwaysOnTop = true
		cyl.ZIndex = 5
		cyl.Radius = 0.08
		cyl.Color3 = CONFIG.XRay.SkeletonColor
		cyl.Transparency = 0.15
		cyl.Visible = false
		cyl.Parent = folder
		table.insert(bones, cyl)
	end

	local joints: { SphereHandleAdornment } = {}
	for i = 1, 10 do
		local sph = Instance.new("SphereHandleAdornment")
		sph.Adornee = hrp
		sph.AlwaysOnTop = true
		sph.ZIndex = 6
		sph.Radius = 0.13
		sph.Color3 = Color3.fromRGB(220, 250, 255)
		sph.Transparency = 0.1
		sph.Visible = false
		sph.Parent = folder
		table.insert(joints, sph)
	end

	local ring = Instance.new("CylinderHandleAdornment")
	ring.Adornee = hrp
	ring.AlwaysOnTop = true
	ring.ZIndex = 4
	ring.Radius = 2.6
	ring.InnerRadius = 2.15
	ring.Height = 0.08
	ring.Color3 = CONFIG.XRay.RingColor
	ring.Transparency = 0.2
	ring.Visible = false
	ring.Parent = folder

	local hbBox = Instance.new("BoxHandleAdornment")
	hbBox.Adornee = hrp
	hbBox.AlwaysOnTop = false
	hbBox.ZIndex = 3
	hbBox.Color3 = CONFIG.Hitbox.BoxColor
	hbBox.Transparency = CONFIG.Hitbox.BoxTransparency
	hbBox.Visible = false
	hbBox.Parent = folder

	local tracer = Instance.new("Frame")
	tracer.AnchorPoint = Vector2.new(0.5, 0.5)
	tracer.BackgroundColor3 = CONFIG.XRay.TracerColor
	tracer.BorderSizePixel = 0
	tracer.Visible = false
	tracer.ZIndex = 2
	tracer.Parent = TracerContainer

	local distTag = Instance.new("BillboardGui")
	distTag.Adornee = hrp
	distTag.AlwaysOnTop = true
	distTag.Size = UDim2.fromOffset(90, 24)
	distTag.StudsOffset = Vector3.new(0, -3.2, 0)
	distTag.Enabled = false
	distTag.Parent = folder

	local distLbl = Instance.new("TextLabel")
	distLbl.Size = UDim2.fromScale(1, 1)
	distLbl.BackgroundTransparency = 1
	distLbl.Font = Enum.Font.GothamBold
	distLbl.TextColor3 = CONFIG.XRay.RingColor
	distLbl.TextStrokeTransparency = 0.35
	distLbl.TextSize = 12
	distLbl.Text = "0m"
	distLbl.Parent = distTag

	local entry = {
		AdornmentFolder = folder,
		Bones = bones,
		Joints = joints,
		Ring = ring,
		HitboxAdornment = hbBox,
		TracerLine = tracer,
		DistanceTag = distTag,
		DistanceLabel = distLbl,
	}
	TargetVisuals[model] = entry
	return entry
end

addSectionTitle(HitboxPage, "Düşman Hitbox Ayarları (Takım Arkadaşı Hariç)")
local setHitboxMenuToggle = addToggleRow(HitboxPage, "Hitbox Büyütme", "Yalnızca düşman ve botların hitbox'ını büyütür", false, function(v)
	CONFIG.Hitbox.Enabled = v
	if not v then
		restoreAllHitboxes()
	end
	if syncQuickButtons then
		syncQuickButtons()
	end
end)

addToggleRow(HitboxPage, "Hitbox Göster (Show Hitbox)", "Başlangıçta kapalıdır; açılınca hitbox kutusunu gösterir", false, function(v)
	CONFIG.Hitbox.ShowHitbox = v
end)

addSliderRow(HitboxPage, "Hitbox Boyut Çarpanı", CONFIG.Hitbox.MinScale, CONFIG.Hitbox.MaxScale, CONFIG.Hitbox.Scale, function(val)
	CONFIG.Hitbox.Scale = val
end)

addSectionTitle(XRayPage, "Doktor X-Ray & İskelet Görünümü")
local setXRayMenuToggle = addToggleRow(XRayPage, "X-Ray İskelet Sistemi", "Duvar arkası anatomik iskelet, takip çizgisi ve mesafe damgası", false, function(v)
	CONFIG.XRay.Enabled = v
	if syncQuickButtons then
		syncQuickButtons()
	end
end)

addToggleRow(XRayPage, "Duvar Arkası İskelet", "R15/R6 uyumlu gerçekçi kemik ve eklem çizimi", true, function(v)
	CONFIG.XRay.ShowSkeleton = v
end)

addToggleRow(XRayPage, "Üstten Takip Çizgisi", "Ekran üstünden düşmana animasyonlu takip çubuğu", true, function(v)
	CONFIG.XRay.ShowTopTracer = v
end)

addToggleRow(XRayPage, "Dönen Mesafe Damgası", "Ayak altında duvar arkası görünen dönen mesafe halkası", true, function(v)
	CONFIG.XRay.ShowDistanceRing = v
end)

--------------------------------------------------------------------------------
-- 4. QUICK TOGGLE BUTTONS (Right edge, slightly above vertical center)
--------------------------------------------------------------------------------
local QuickPanel = Instance.new("Frame")
QuickPanel.Name = "QuickToggles"
QuickPanel.AnchorPoint = Vector2.new(1, 0.5)
QuickPanel.Position = UDim2.new(1, -16, 0.42, 0) -- Right side, slightly above center
QuickPanel.Size = UDim2.fromOffset(124, 86)
QuickPanel.BackgroundTransparency = 1
QuickPanel.ZIndex = 20
QuickPanel.Parent = ScreenGui

local qLayout = Instance.new("UIListLayout")
qLayout.Padding = UDim.new(0, 8)
qLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
qLayout.Parent = QuickPanel

local function makeQuickButton(label: string, onClick: () -> ()): (TextButton, Frame)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(118, 38)
	btn.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
	btn.BackgroundTransparency = 0.16
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 21
	btn.Parent = QuickPanel
	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(115, 165, 255)
	stroke.Transparency = 0.65
	stroke.Thickness = 1.2
	stroke.Parent = btn

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(10, 10)
	dot.Position = UDim2.new(0, 12, 0.5, -5)
	dot.BackgroundColor3 = Color3.fromRGB(90, 98, 120)
	dot.ZIndex = 22
	dot.Parent = btn
	Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.new(1, -30, 1, 0)
	txt.Position = UDim2.fromOffset(28, 0)
	txt.BackgroundTransparency = 1
	txt.Font = Enum.Font.GothamBold
	txt.Text = label
	txt.TextColor3 = Color3.fromRGB(235, 242, 255)
	txt.TextSize = 12
	txt.TextXAlignment = Enum.TextXAlignment.Left
	txt.ZIndex = 22
	txt.Parent = btn

	btn.MouseButton1Click:Connect(onClick)
	return btn, dot
end

local _, quickHitboxDot = makeQuickButton("Hitbox", function()
	CONFIG.Hitbox.Enabled = not CONFIG.Hitbox.Enabled
	if not CONFIG.Hitbox.Enabled then
		restoreAllHitboxes()
	end
	setHitboxMenuToggle(CONFIG.Hitbox.Enabled)
	syncQuickButtons()
end)

local _, quickXRayDot = makeQuickButton("X-Ray", function()
	CONFIG.XRay.Enabled = not CONFIG.XRay.Enabled
	setXRayMenuToggle(CONFIG.XRay.Enabled)
	syncQuickButtons()
end)

syncQuickButtons = function()
	tween(quickHitboxDot, TWEEN_FAST, {
		BackgroundColor3 = CONFIG.Hitbox.Enabled and Color3.fromRGB(255, 95, 115) or Color3.fromRGB(90, 98, 120),
	})
	tween(quickXRayDot, TWEEN_FAST, {
		BackgroundColor3 = CONFIG.XRay.Enabled and Color3.fromRGB(95, 255, 185) or Color3.fromRGB(90, 98, 120),
	})
end

--------------------------------------------------------------------------------
-- RUNTIME LOOP (Target scanning, animations, skeleton, tracers, sky orbit)
--------------------------------------------------------------------------------
local TargetList: { Model } = {}
local lastScan = 0

local function scanTargets()
	local fresh: { Model } = {}
	local seen: { [Model]: boolean } = {}

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character and isValidTarget(plr.Character) then
			table.insert(fresh, plr.Character)
			seen[plr.Character] = true
		end
	end

	if CONFIG.IncludeNPCs then
		for _, desc in ipairs(Workspace:GetChildren()) do
			if desc:IsA("Model") and not seen[desc] and isValidTarget(desc) then
				table.insert(fresh, desc)
				seen[desc] = true
			end
		end
	end

	for model in pairs(TargetVisuals) do
		if not seen[model] then
			destroyTargetVisuals(model)
		end
	end
	TargetList = fresh
end

LocalPlayer.CharacterAdded:Connect(function()
	task.wait(0.4)
	table.clear(OriginalBodyColors)
	if State.ClownMorph then
		setClownMorph(true)
	else
		for key, active in pairs(State.Cosmetics) do
			if active then
				applyCosmetic(key, true)
			end
		end
	end
	refreshViewportPreview()
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == CONFIG.ToggleKey then
		setMenuOpen(not State.MenuOpen)
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	-- Rotate 3D character preview gently
	if State.MenuOpen and State.ActiveTab == "Character" and ViewportClone then
		local angle = now * 0.9
		ViewportCam.CFrame = CFrame.lookAt(
			Vector3.new(math.sin(angle) * 5.2, 1.4, math.cos(angle) * 5.2),
			Vector3.new(0, 0.4, 0)
		)
	end

	-- Animate Propeller Hat if equipped
	if State.Cosmetics.PropellerHat and LocalPlayer.Character then
		local blade = LocalPlayer.Character:FindFirstChild("SoftCosmetic_PropBlade") :: BasePart?
		if blade then
			local weld = blade:FindFirstChildOfClass("WeldConstraint")
			if weld then
				blade.CFrame = blade.CFrame * CFrame.Angles(0, dt * 12, 0)
			end
		end
	end

	-- Animate 2GB-friendly Sky Pack
	if SkyRigFolder then
		local camPos = cam.CFrame.Position
		for _, item in ipairs(SkyOrbitParts) do
			item.Angle += item.Speed * dt
			local x = math.cos(item.Angle) * item.Radius
			local z = math.sin(item.Angle) * item.Radius
			local y = math.sin(item.Angle * 2) * (item.Radius * item.Tilt) + 60
			item.Part.CFrame = CFrame.new(camPos + Vector3.new(x, y, z))
		end
		local core = SkyRigFolder:FindFirstChild("BlackHoleCore") :: BasePart?
		local disk = SkyRigFolder:FindFirstChild("AccretionDisk") :: BasePart?
		if core and disk then
			local bhPos = camPos + Vector3.new(0, 155, -260)
			core.CFrame = CFrame.new(bhPos)
			disk.CFrame = CFrame.new(bhPos) * CFrame.Angles(math.rad(72), now * 0.65, math.rad(18))
		end
	end

	-- Periodic target discovery (0.5s) to avoid per-frame Workspace scans
	if now - lastScan >= 0.5 then
		lastScan = now
		scanTargets()
	end

	local vpSize = cam.ViewportSize
	local topCenter = Vector2.new(vpSize.X * 0.5, 4)

	for _, model in ipairs(TargetList) do
		if isValidTarget(model) then
			updateHitboxForModel(model)

			local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart
			local dist = (hrp.Position - cam.CFrame.Position).Magnitude
			local vis = createTargetVisuals(model)

			if vis then
				local inRange = dist <= CONFIG.MaxRenderDistance

				-- Show Hitbox Box
				vis.HitboxAdornment.Visible = inRange and CONFIG.Hitbox.ShowHitbox
				if vis.HitboxAdornment.Visible then
					vis.HitboxAdornment.Size = hrp.Size
				end

				-- X-Ray Skeleton
				local showSkel = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowSkeleton
				if showSkel then
					local isR15 = model:FindFirstChild("UpperTorso") ~= nil
					local pairsList = isR15 and R15_BONES or R6_BONES
					for i, cyl in ipairs(vis.Bones) do
						local pair = pairsList[i]
						local pA = pair and model:FindFirstChild(pair[1]) :: BasePart?
						local pB = pair and model:FindFirstChild(pair[2]) :: BasePart?
						if pA and pB then
							local posA = pA.Position
							local posB = pB.Position
							local mid = (posA + posB) * 0.5
							local len = (posA - posB).Magnitude
							cyl.Height = len
							cyl.CFrame = hrp.CFrame:ToObjectSpace(CFrame.lookAt(mid, posB))
							cyl.Visible = true
						else
							cyl.Visible = false
						end
					end
					for i, sph in ipairs(vis.Joints) do
						local pair = pairsList[i]
						local pA = pair and model:FindFirstChild(pair[1]) :: BasePart?
						if pA then
							sph.CFrame = hrp.CFrame:ToObjectSpace(CFrame.new(pA.Position))
							sph.Visible = true
						else
							sph.Visible = false
						end
					end
				else
					for _, cyl in ipairs(vis.Bones) do
						cyl.Visible = false
					end
					for _, sph in ipairs(vis.Joints) do
						sph.Visible = false
					end
				end

				-- Rotating under-foot Distance Ring (through walls)
				local showRing = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowDistanceRing
				vis.Ring.Visible = showRing
				vis.DistanceTag.Enabled = showRing
				if showRing then
					vis.Ring.CFrame = CFrame.new(0, -2.9, 0) * CFrame.Angles(math.rad(90), 0, now * 2.4)
					vis.DistanceLabel.Text = string.format("%.0f m", dist * 0.28)
				end

				-- Animated Top Tracer Line
				local showTracer = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowTopTracer
				if showTracer then
					local head = (model:FindFirstChild("Head") :: BasePart?) or hrp
					local screenPos, onScreen = cam:WorldToViewportPoint(head.Position)
					if onScreen and screenPos.Z > 0 then
						local targetPt = Vector2.new(screenPos.X, screenPos.Y)
						local delta = targetPt - topCenter
						local length = delta.Magnitude
						local mid = (topCenter + targetPt) * 0.5
						local pulse = 0.35 + 0.25 * math.sin(now * 4)
						vis.TracerLine.Position = UDim2.fromOffset(mid.X, mid.Y)
						vis.TracerLine.Size = UDim2.fromOffset(length, 1.5)
						vis.TracerLine.Rotation = math.deg(math.atan2(delta.Y, delta.X))
						vis.TracerLine.BackgroundTransparency = pulse
						vis.TracerLine.Visible = true
					else
						vis.TracerLine.Visible = false
					end
				else
					vis.TracerLine.Visible = false
				end
			end
		end
	end
end)

-- Initialize default tab & preview
switchTab("Character")
setMenuOpen(false)
syncQuickButtons()
refreshViewportPreview()
