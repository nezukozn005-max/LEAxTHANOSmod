--!strict
--[[
	SoftStudioSuite.client.lua (PRO Edition)
	Target: Roblox Studio (Client-side LocalScript -> StarterPlayerScripts)
	Architecture:
	  - Mobile-compact glassmorphic top bar (draggable + screen-clamped) with spring-animated circular minimize orb (✕ -> ✦)
	  - Live 3D Character Viewport + Clown Nose & Framed Neon Glasses only (client-side)
	  - AAA Cinema-Grade Procedural + PBR Sky Engine (Fullbright-safe, 2GB RAM optimized):
	      * Normal (Restores game lighting + smart shadow-free Fullbright)
	      * Fotogerçekçi Güneş & Bulutlar (PBR Skybox, Rayleigh/Mie Atmosphere, Solar Corona, SunRays, wind-animated Terrain.Clouds)
	      * Ultra Gerçekçi Spiral Galaksi (6-arm logarithmic spiral, H-II nebula knots, circular UIGradient PSF core, companion galaxy, twinkling multi-spectral starfield)
	      * Gargantua Kara Delik (Light-isolated pitch-black Event Horizon, razor-sharp Photon Ring, Doppler-beamed Accretion Disk, upper/lower Einstein lensing arches, orbiting plasma)
	  - Enemy/Bot Hitbox Expander (1.0x - 25.0x, delta-guarded for zero physics lag, teammate-safe, Show Hitbox starts OFF)
	  - Customizable-color Medical X-Ray (Through-wall R15/R6 anatomical skeleton + joints, animated top tracer, dual counter-rotating under-foot distance stamp)
	  - Right-side Quick Toggle pills slightly above vertical center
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
-- CONFIGURATION
--------------------------------------------------------------------------------
local CONFIG = {
	MenuTitle = "SOFT",
	ToggleKey = Enum.KeyCode.RightShift,
	TeamCheck = true,
	IncludeNPCs = true,
	MaxRenderDistance = 850,
	Hitbox = {
		Enabled = false,
		ShowHitbox = false, -- Starts OFF
		Scale = 6.0,
		MinScale = 1.0,
		MaxScale = 25.0,
		BoxColor = Color3.fromRGB(255, 85, 105),
		BoxTransparency = 0.66,
	},
	XRay = {
		Enabled = false,
		ShowSkeleton = true,
		ShowTopTracer = true,
		ShowDistanceRing = true,
		Color = Color3.fromRGB(110, 235, 255),
	},
	Sky = {
		Mode = "Normal", -- "Normal" | "Realistic" | "Galaxy" | "BlackHole"
		Fullbright = true,
		StarCount = 44, -- Lightweight 2GB RAM ceiling
	},
}

local XRAY_PALETTE = {
	{ Name = "Buz Mavisi", Color = Color3.fromRGB(110, 235, 255) },
	{ Name = "Zümrüt", Color = Color3.fromRGB(85, 255, 165) },
	{ Name = "Mercan", Color = Color3.fromRGB(255, 90, 115) },
	{ Name = "Altın", Color = Color3.fromRGB(255, 210, 75) },
	{ Name = "Mor", Color = Color3.fromRGB(195, 120, 255) },
	{ Name = "Beyaz", Color = Color3.fromRGB(245, 248, 255) },
}

-- Built-in engine textures (0 KB extra download, instant load on 2GB RAM mobile)
local ENGINE_TEXTURES = {
	Sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
}

--------------------------------------------------------------------------------
-- STATE & CLEANUP REGISTRY
--------------------------------------------------------------------------------
local State = {
	MenuOpen = false,
	Minimized = false,
	ActiveTab = "Character",
	Cosmetics = {
		ClownNose = false,
		GoofyShades = false,
	},
}

type HitboxBackup = {
	Size: Vector3,
	CanCollide: boolean,
	Transparency: number,
	Massless: boolean,
}
local OriginalHitboxes: { [BasePart]: HitboxBackup } = {}
local AppliedCosmetics: { [string]: { Instance } } = {}

type VisualEntry = {
	AdornmentFolder: Folder,
	Bones: { CylinderHandleAdornment },
	Joints: { SphereHandleAdornment },
	OuterRing: CylinderHandleAdornment,
	InnerRing: CylinderHandleAdornment,
	HitboxAdornment: BoxHandleAdornment,
	TracerLine: Frame,
	DistanceTag: BillboardGui,
	DistanceLabel: TextLabel,
}
local TargetVisuals: { [Model]: VisualEntry } = {}

local SkyRigFolder: Folder? = nil
local SkyLightingEffects: { Instance } = {}
local SkyOrbitStars: { { Part: BasePart, Radius: number, Speed: number, Angle: number, Elevation: number, Phase: number } } = {}
local SkyOrbitPlasma: { { Part: BasePart, Radius: number, Speed: number, Angle: number, Tilt: number } } = {}
local SkyPivotPart: BasePart? = nil
local SkySecondaryPivot: BasePart? = nil
local SunCoronaPart: BasePart? = nil

local LightingSnapshot = {
	ClockTime = Lighting.ClockTime,
	Brightness = Lighting.Brightness,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	ColorShift_Top = Lighting.ColorShift_Top,
	ColorShift_Bottom = Lighting.ColorShift_Bottom,
	FogEnd = Lighting.FogEnd,
	GlobalShadows = Lighting.GlobalShadows,
	ExposureCompensation = Lighting.ExposureCompensation,
	EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
	EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
}
local OriginalSky: Sky? = Lighting:FindFirstChildOfClass("Sky")
local OriginalAtmosphere: Atmosphere? = Lighting:FindFirstChildOfClass("Atmosphere")
local OriginalClouds: Clouds? = Workspace.Terrain:FindFirstChildOfClass("Clouds")

--------------------------------------------------------------------------------
-- HELPERS & DRAG CONTROLLER
--------------------------------------------------------------------------------
local TWEEN_FAST = TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TWEEN_SMOOTH = TweenInfo.new(0.30, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TWEEN_SPRING = TweenInfo.new(0.36, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local function tween(obj: Instance, info: TweenInfo, props: { [string]: any }): Tween
	local t = TweenService:Create(obj, info, props)
	t:Play()
	return t
end

local function makeDraggable(handle: GuiObject, targetToMove: GuiObject, onMoved: (() -> ())?)
	local dragging = false
	local dragStart = Vector2.zero
	local startPos = UDim2.new()

	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = targetToMove.Position
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			targetToMove.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y
			)
			if onMoved then
				onMoved()
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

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
	if not model or not model.Parent or model == LocalPlayer.Character then
		return false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp or hum.Health <= 0 then
		return false
	end
	if Players:GetPlayerFromCharacter(model) == nil and not CONFIG.IncludeNPCs then
		return false
	end
	if isTeammate(model) then
		return false
	end
	return true
end

--------------------------------------------------------------------------------
-- MOBILE-COMPACT UI & ANIMATED CIRCULAR MINIMIZER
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

local TracerContainer = Instance.new("Frame")
TracerContainer.Name = "TracerLayer"
TracerContainer.Size = UDim2.fromScale(1, 1)
TracerContainer.BackgroundTransparency = 1
TracerContainer.ZIndex = 1
TracerContainer.Parent = ScreenGui

local BAR_WIDTH = 314
local BAR_HEIGHT = 36
local PANEL_WIDTH = 334
local PANEL_HEIGHT = 248

local TopBar = Instance.new("Frame")
TopBar.Name = "SoftTopBar"
TopBar.AnchorPoint = Vector2.new(0.5, 0)
TopBar.Position = UDim2.new(0.5, 0, 0, 10)
TopBar.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
TopBar.ClipsDescendants = true
TopBar.BackgroundColor3 = Color3.fromRGB(15, 18, 26)
TopBar.BackgroundTransparency = 0.10
TopBar.ZIndex = 20
TopBar.Parent = ScreenGui

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(1, 0)
topCorner.Parent = TopBar

local topStroke = Instance.new("UIStroke")
topStroke.Color = Color3.fromRGB(125, 170, 255)
topStroke.Transparency = 0.56
topStroke.Thickness = 1.2
topStroke.Parent = TopBar

local BrandLabel = Instance.new("TextLabel")
BrandLabel.Size = UDim2.new(0, 64, 1, 0)
BrandLabel.Position = UDim2.fromOffset(11, 0)
BrandLabel.BackgroundTransparency = 1
BrandLabel.Font = Enum.Font.GothamBold
BrandLabel.Text = "✦ " .. CONFIG.MenuTitle
BrandLabel.TextColor3 = Color3.fromRGB(235, 242, 255)
BrandLabel.TextSize = 11
BrandLabel.TextXAlignment = Enum.TextXAlignment.Left
BrandLabel.ZIndex = 21
BrandLabel.Parent = TopBar

local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(1, -136, 1, -8)
TabBar.Position = UDim2.fromOffset(72, 4)
TabBar.BackgroundTransparency = 1
TabBar.ZIndex = 21
TabBar.Parent = TopBar

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
tabLayout.Padding = UDim.new(0, 3)
tabLayout.Parent = TabBar

-- Up/Down panel toggle button (▾ / ▴)
local CollapseBtn = Instance.new("TextButton")
CollapseBtn.Size = UDim2.fromOffset(25, 25)
CollapseBtn.Position = UDim2.new(1, -56, 0.5, -12.5)
CollapseBtn.BackgroundColor3 = Color3.fromRGB(34, 40, 58)
CollapseBtn.BackgroundTransparency = 0.16
CollapseBtn.Font = Enum.Font.GothamBold
CollapseBtn.Text = "▾"
CollapseBtn.TextColor3 = Color3.fromRGB(205, 225, 255)
CollapseBtn.TextSize = 12
CollapseBtn.AutoButtonColor = false
CollapseBtn.ZIndex = 22
CollapseBtn.Parent = TopBar
Instance.new("UICorner", CollapseBtn).CornerRadius = UDim.new(1, 0)

-- Close / Minimize to Small Circle button (✕) right beside up/down button
local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Size = UDim2.fromOffset(25, 25)
MinimizeBtn.Position = UDim2.new(1, -28, 0.5, -12.5)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(235, 75, 95)
MinimizeBtn.BackgroundTransparency = 0.16
MinimizeBtn.Font = Enum.Font.GothamBold
MinimizeBtn.Text = "✕"
MinimizeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MinimizeBtn.TextSize = 11
MinimizeBtn.AutoButtonColor = false
MinimizeBtn.ZIndex = 22
MinimizeBtn.Parent = TopBar
Instance.new("UICorner", MinimizeBtn).CornerRadius = UDim.new(1, 0)

-- Minimized Circular Orb (appears with spring animation when ✕ is clicked, also draggable)
local MiniOrb = Instance.new("TextButton")
MiniOrb.Name = "MiniOrb"
MiniOrb.AnchorPoint = Vector2.new(0.5, 0)
MiniOrb.Position = TopBar.Position
MiniOrb.Size = UDim2.fromOffset(0, 0)
MiniOrb.Visible = false
MiniOrb.BackgroundColor3 = Color3.fromRGB(18, 22, 34)
MiniOrb.BackgroundTransparency = 0.06
MiniOrb.Font = Enum.Font.GothamBold
MiniOrb.Text = "✦"
MiniOrb.TextColor3 = Color3.fromRGB(130, 190, 255)
MiniOrb.TextSize = 16
MiniOrb.AutoButtonColor = false
MiniOrb.ZIndex = 25
MiniOrb.Parent = ScreenGui
Instance.new("UICorner", MiniOrb).CornerRadius = UDim.new(1, 0)

local orbStroke = Instance.new("UIStroke")
orbStroke.Color = Color3.fromRGB(125, 175, 255)
orbStroke.Transparency = 0.28
orbStroke.Thickness = 1.5
orbStroke.Parent = MiniOrb

-- Compact Dropdown Panel
local MainPanel = Instance.new("Frame")
MainPanel.Name = "MainPanel"
MainPanel.AnchorPoint = Vector2.new(0.5, 0)
MainPanel.Position = UDim2.new(0.5, 0, 0, 52)
MainPanel.Size = UDim2.fromOffset(PANEL_WIDTH, 0)
MainPanel.ClipsDescendants = true
MainPanel.Visible = false
MainPanel.BackgroundColor3 = Color3.fromRGB(14, 16, 24)
MainPanel.BackgroundTransparency = 0.08
MainPanel.ZIndex = 18
MainPanel.Parent = ScreenGui
Instance.new("UICorner", MainPanel).CornerRadius = UDim.new(0, 15)

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(120, 165, 255)
panelStroke.Transparency = 0.68
panelStroke.Thickness = 1.2
panelStroke.Parent = MainPanel

local function syncPanelAnchor()
	MainPanel.Position = UDim2.new(
		TopBar.Position.X.Scale,
		TopBar.Position.X.Offset,
		TopBar.Position.Y.Scale,
		TopBar.Position.Y.Offset + BAR_HEIGHT + 6
	)
	MiniOrb.Position = TopBar.Position
end
makeDraggable(BrandLabel, TopBar, syncPanelAnchor)
makeDraggable(MiniOrb, MiniOrb, function()
	TopBar.Position = MiniOrb.Position
	syncPanelAnchor()
end)

local PagesFolder = Instance.new("Folder")
PagesFolder.Name = "Pages"
PagesFolder.Parent = MainPanel

local TabButtons: { [string]: TextButton } = {}
local TabPages: { [string]: ScrollingFrame } = {}

local function createPage(name: string): ScrollingFrame
	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.Size = UDim2.new(1, -16, 1, -16)
	page.Position = UDim2.fromOffset(8, 8)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 2
	page.ScrollBarImageColor3 = Color3.fromRGB(115, 165, 255)
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.ZIndex = 19
	page.Parent = PagesFolder

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	TabPages[name] = page
	return page
end

local function setMenuOpen(open: boolean)
	State.MenuOpen = open
	syncPanelAnchor()
	if open then
		MainPanel.Visible = true
		CollapseBtn.Text = "▴"
		tween(MainPanel, TWEEN_SMOOTH, { Size = UDim2.fromOffset(PANEL_WIDTH, PANEL_HEIGHT) })
	else
		CollapseBtn.Text = "▾"
		local tw = tween(MainPanel, TWEEN_FAST, { Size = UDim2.fromOffset(PANEL_WIDTH, 0) })
		tw.Completed:Connect(function()
			if not State.MenuOpen then
				MainPanel.Visible = false
			end
		end)
	end
end

local function setMinimized(minimized: boolean)
	State.Minimized = minimized
	syncPanelAnchor()
	if minimized then
		if State.MenuOpen then
			setMenuOpen(false)
		end
		local shrink = tween(TopBar, TWEEN_FAST, {
			Size = UDim2.fromOffset(36, 36),
			BackgroundTransparency = 1,
		})
		shrink.Completed:Connect(function()
			if State.Minimized then
				TopBar.Visible = false
				MiniOrb.Visible = true
				MiniOrb.Size = UDim2.fromOffset(6, 6)
				tween(MiniOrb, TWEEN_SPRING, { Size = UDim2.fromOffset(38, 38) })
			end
		end)
	else
		local orbShrink = tween(MiniOrb, TWEEN_FAST, { Size = UDim2.fromOffset(6, 6) })
		orbShrink.Completed:Connect(function()
			if not State.Minimized then
				MiniOrb.Visible = false
				TopBar.Visible = true
				TopBar.Size = UDim2.fromOffset(38, 36)
				TopBar.BackgroundTransparency = 0.10
				tween(TopBar, TWEEN_SMOOTH, { Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT) })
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
	btn.Size = UDim2.fromOffset(41, 23)
	btn.BackgroundColor3 = Color3.fromRGB(80, 125, 235)
	btn.BackgroundTransparency = 0.85
	btn.Font = Enum.Font.GothamSemibold
	btn.Text = def.Label
	btn.TextColor3 = Color3.fromRGB(170, 182, 210)
	btn.TextSize = 9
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

MinimizeBtn.MouseButton1Click:Connect(function()
	setMinimized(true)
end)

MiniOrb.MouseButton1Click:Connect(function()
	setMinimized(false)
end)

--------------------------------------------------------------------------------
-- COMPACT UI COMPONENT BUILDERS
--------------------------------------------------------------------------------
local function addSectionTitle(parent: Instance, text: string)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 17)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = text
	lbl.TextColor3 = Color3.fromRGB(150, 185, 255)
	lbl.TextSize = 11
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
	row.Size = UDim2.new(1, 0, 0, 38)
	row.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	row.BackgroundTransparency = 0.22
	row.ZIndex = 20
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

	local tLbl = Instance.new("TextLabel")
	tLbl.Size = UDim2.new(1, -60, 0, 16)
	tLbl.Position = UDim2.fromOffset(10, 4)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamSemibold
	tLbl.Text = title
	tLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
	tLbl.TextSize = 11
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.ZIndex = 21
	tLbl.Parent = row

	local sLbl = Instance.new("TextLabel")
	sLbl.Size = UDim2.new(1, -60, 0, 13)
	sLbl.Position = UDim2.fromOffset(10, 20)
	sLbl.BackgroundTransparency = 1
	sLbl.Font = Enum.Font.Gotham
	sLbl.Text = subtitle
	sLbl.TextColor3 = Color3.fromRGB(150, 160, 185)
	sLbl.TextSize = 9
	sLbl.TextXAlignment = Enum.TextXAlignment.Left
	sLbl.ZIndex = 21
	sLbl.Parent = row

	local track = Instance.new("TextButton")
	track.Size = UDim2.fromOffset(36, 19)
	track.Position = UDim2.new(1, -46, 0.5, -9.5)
	track.BackgroundColor3 = initial and Color3.fromRGB(95, 160, 255) or Color3.fromRGB(52, 58, 76)
	track.Text = ""
	track.AutoButtonColor = false
	track.ZIndex = 21
	track.Parent = row
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(13, 13)
	knob.Position = initial and UDim2.fromOffset(20, 3) or UDim2.fromOffset(3, 3)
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
			Position = v and UDim2.fromOffset(20, 3) or UDim2.fromOffset(3, 3),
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
	row.Size = UDim2.new(1, 0, 0, 46)
	row.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	row.BackgroundTransparency = 0.22
	row.ZIndex = 20
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

	local tLbl = Instance.new("TextLabel")
	tLbl.Size = UDim2.new(0.7, 0, 0, 17)
	tLbl.Position = UDim2.fromOffset(10, 4)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamSemibold
	tLbl.Text = title
	tLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
	tLbl.TextSize = 11
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.ZIndex = 21
	tLbl.Parent = row

	local vLbl = Instance.new("TextLabel")
	vLbl.Size = UDim2.new(0.25, 0, 0, 17)
	vLbl.Position = UDim2.new(0.75, -10, 0, 4)
	vLbl.BackgroundTransparency = 1
	vLbl.Font = Enum.Font.GothamBold
	vLbl.Text = string.format("%.1fx", initial)
	vLbl.TextColor3 = Color3.fromRGB(130, 185, 255)
	vLbl.TextSize = 11
	vLbl.TextXAlignment = Enum.TextXAlignment.Right
	vLbl.ZIndex = 21
	vLbl.Parent = row

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, -20, 0, 8)
	bar.Position = UDim2.fromOffset(10, 28)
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
-- 1. CHARACTER TAB (3D Viewport + Clown Nose & Neon Glasses Only)
--------------------------------------------------------------------------------
local CharPage = TabPages["Character"]

local ViewportCard = Instance.new("Frame")
ViewportCard.Size = UDim2.new(1, 0, 0, 108)
ViewportCard.BackgroundColor3 = Color3.fromRGB(20, 24, 36)
ViewportCard.BackgroundTransparency = 0.2
ViewportCard.ZIndex = 20
ViewportCard.Parent = CharPage
Instance.new("UICorner", ViewportCard).CornerRadius = UDim.new(0, 12)

local CharViewport = Instance.new("ViewportFrame")
CharViewport.Size = UDim2.new(0, 100, 1, -10)
CharViewport.Position = UDim2.fromOffset(6, 5)
CharViewport.BackgroundColor3 = Color3.fromRGB(14, 17, 26)
CharViewport.BackgroundTransparency = 0.1
CharViewport.Ambient = Color3.fromRGB(210, 220, 240)
CharViewport.LightColor = Color3.fromRGB(255, 255, 255)
CharViewport.ZIndex = 21
CharViewport.Parent = ViewportCard
Instance.new("UICorner", CharViewport).CornerRadius = UDim.new(0, 10)

local ViewportWorld = Instance.new("WorldModel")
ViewportWorld.Parent = CharViewport

local ViewportCam = Instance.new("Camera")
ViewportCam.Parent = CharViewport
CharViewport.CurrentCamera = ViewportCam

local CharInfo = Instance.new("TextLabel")
CharInfo.Size = UDim2.new(1, -116, 1, -14)
CharInfo.Position = UDim2.fromOffset(112, 7)
CharInfo.BackgroundTransparency = 1
CharInfo.Font = Enum.Font.Gotham
CharInfo.Text = "3D Canlı Görünüm\n\nSeçilen aksesuarlar yalnızca senin ekranında görünür."
CharInfo.TextColor3 = Color3.fromRGB(205, 215, 240)
CharInfo.TextSize = 10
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

local function attachPartToHead(char: Model, part: BasePart, offset: CFrame): boolean
	local head = char:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return false
	end
	part.Massless = true
	part.CanCollide = false
	part.Anchored = false
	part.CFrame = head.CFrame * offset
	part.Parent = char
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = head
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
		if attachPartToHead(char, nose, CFrame.new(0, -0.05, -0.62)) then
			table.insert(created, nose)
		else
			nose:Destroy()
		end
	elseif key == "GoofyShades" then
		for _, side in ipairs({ -1, 1 }) do
			local lens = Instance.new("Part")
			lens.Name = "SoftCosmetic_Shade"
			lens.Size = Vector3.new(0.54, 0.36, 0.10)
			lens.Color = Color3.fromRGB(85, 200, 255)
			lens.Material = Enum.Material.Neon
			lens.Transparency = 0.15
			if attachPartToHead(char, lens, CFrame.new(side * 0.29, 0.14, -0.60)) then
				table.insert(created, lens)
			else
				lens:Destroy()
			end

			local rim = Instance.new("Part")
			rim.Name = "SoftCosmetic_ShadeRim"
			rim.Size = Vector3.new(0.58, 0.40, 0.08)
			rim.Color = Color3.fromRGB(20, 24, 34)
			rim.Material = Enum.Material.SmoothPlastic
			if attachPartToHead(char, rim, CFrame.new(side * 0.29, 0.14, -0.58)) then
				table.insert(created, rim)
			else
				rim:Destroy()
			end
		end
		local bridge = Instance.new("Part")
		bridge.Name = "SoftCosmetic_ShadeBridge"
		bridge.Size = Vector3.new(0.24, 0.07, 0.09)
		bridge.Color = Color3.fromRGB(20, 24, 34)
		bridge.Material = Enum.Material.SmoothPlastic
		if attachPartToHead(char, bridge, CFrame.new(0, 0.17, -0.60)) then
			table.insert(created, bridge)
		else
			bridge:Destroy()
		end
	end

	AppliedCosmetics[key] = created
	refreshViewportPreview()
end

addSectionTitle(CharPage, "Aksesuarlar")
addToggleRow(CharPage, "Kırmızı Palyaço Burnu", "Yüze kırmızı burun ekler/çıkarır", false, function(v)
	applyCosmetic("ClownNose", v)
end)
addToggleRow(CharPage, "Neon Gözlük", "Çerçeveli parlayan mavi gözlük takar/çıkarır", false, function(v)
	applyCosmetic("GoofyShades", v)
end)

--------------------------------------------------------------------------------
-- 2. AAA PHOTOREALISTIC SKY ENGINE (Circular PSF Shaders, PBR Skybox, 2GB RAM Safe)
--------------------------------------------------------------------------------
local SkyPage = TabPages["Sky"]

local function applyFullbrightLighting(isCustomSky: boolean)
	if CONFIG.Sky.Fullbright then
		-- Balanced Fullbright: illuminates map geometry evenly without overexposing sky HDR highlights
		Lighting.Brightness = isCustomSky and 1.75 or 2.65
		Lighting.Ambient = Color3.fromRGB(175, 185, 205)
		Lighting.OutdoorAmbient = Color3.fromRGB(185, 195, 215)
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 100000
		Lighting.ExposureCompensation = isCustomSky and -0.05 or 0.10
	end
end

local function clearCustomSky()
	if SkyRigFolder then
		SkyRigFolder:Destroy()
		SkyRigFolder = nil
	end
	SkyPivotPart = nil
	SkySecondaryPivot = nil
	SunCoronaPart = nil
	for _, obj in ipairs(SkyLightingEffects) do
		if obj and obj.Parent then
			obj:Destroy()
		end
	end
	table.clear(SkyLightingEffects)
	table.clear(SkyOrbitStars)
	table.clear(SkyOrbitPlasma)
	for _, c in ipairs(Lighting:GetChildren()) do
		if c.Name == "SoftSkyEffect" then
			c:Destroy()
		end
	end
end

local function restoreNormalSky()
	clearCustomSky()
	Lighting.ClockTime = LightingSnapshot.ClockTime
	Lighting.Brightness = LightingSnapshot.Brightness
	Lighting.Ambient = LightingSnapshot.Ambient
	Lighting.OutdoorAmbient = LightingSnapshot.OutdoorAmbient
	Lighting.ColorShift_Top = LightingSnapshot.ColorShift_Top
	Lighting.ColorShift_Bottom = LightingSnapshot.ColorShift_Bottom
	Lighting.FogEnd = LightingSnapshot.FogEnd
	Lighting.GlobalShadows = LightingSnapshot.GlobalShadows
	Lighting.ExposureCompensation = LightingSnapshot.ExposureCompensation
	Lighting.EnvironmentDiffuseScale = LightingSnapshot.EnvironmentDiffuseScale
	Lighting.EnvironmentSpecularScale = LightingSnapshot.EnvironmentSpecularScale
	if OriginalSky then
		OriginalSky.Parent = Lighting
	end
	if OriginalAtmosphere then
		OriginalAtmosphere.Parent = Lighting
	end
	if OriginalClouds then
		OriginalClouds.Parent = Workspace.Terrain
	end
	if CONFIG.Sky.Fullbright then
		applyFullbrightLighting(false)
	end
end

-- True Circular Astronomical PSF (Point Spread Function) Shader using UICorner + UIGradient
-- Zero square DropShadow artifacts, resolution-independent, LightInfluence = 0
local function attachCircularPSFGlow(
	parent: Instance,
	sizeStuds: number,
	coreColor: Color3,
	midColor: Color3,
	edgeColor: Color3,
	coreAlpha: number,
	zOffset: number
): Frame
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(sizeStuds, 0, sizeStuds, 0)
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.MaxDistance = 20000
	bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	bb.Parent = parent

	local disc = Instance.new("Frame")
	disc.Size = UDim2.fromScale(1, 1)
	disc.BackgroundColor3 = Color3.new(1, 1, 1)
	disc.BorderSizePixel = 0
	disc.ZIndex = zOffset
	disc.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = disc

	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, coreColor),
		ColorSequenceKeypoint.new(0.38, midColor),
		ColorSequenceKeypoint.new(1.0, edgeColor),
	})
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, coreAlpha),
		NumberSequenceKeypoint.new(0.28, math.min(coreAlpha + 0.22, 0.95)),
		NumberSequenceKeypoint.new(0.65, math.min(coreAlpha + 0.58, 0.98)),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	grad.Parent = disc

	return disc
end

-- Razor-sharp Circular Photon Ring / Einstein Halo Shader
local function attachPhotonRingBillboard(
	parent: Instance,
	sizeStuds: number,
	ringColor: Color3,
	secondaryColor: Color3,
	thicknessPx: number,
	transparency: number,
	zOffset: number
): Frame
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(sizeStuds, 0, sizeStuds, 0)
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.MaxDistance = 20000
	bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	bb.Parent = parent

	local ring = Instance.new("Frame")
	ring.Size = UDim2.fromScale(1, 1)
	ring.BackgroundTransparency = 1
	ring.ZIndex = zOffset
	ring.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = thicknessPx
	stroke.Transparency = transparency
	stroke.Parent = ring

	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, ringColor),
		ColorSequenceKeypoint.new(0.5, secondaryColor),
		ColorSequenceKeypoint.new(1.0, ringColor),
	})
	grad.Rotation = 25
	grad.Parent = stroke

	return ring
end

-- Light-isolated volumetric Beam ribbon (LightInfluence = 0 so Fullbright never washes it out)
local function createCosmicBeam(
	parent: Instance,
	att0: Attachment,
	att1: Attachment,
	width0: number,
	width1: number,
	curve0: number,
	curve1: number,
	colorSeq: ColorSequence,
	transSeq: NumberSequence,
	segments: number
): Beam
	local beam = Instance.new("Beam")
	beam.Attachment0 = att0
	beam.Attachment1 = att1
	beam.Width0 = width0
	beam.Width1 = width1
	beam.CurveSize0 = curve0
	beam.CurveSize1 = curve1
	beam.Color = colorSeq
	beam.Transparency = transSeq
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Segments = segments
	beam.FaceCamera = false
	beam.Texture = ENGINE_TEXTURES.Smoke
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureSpeed = 0.06
	beam.Parent = parent
	return beam
end

-- Builds a NASA/Hubble-grade 6-Arm Logarithmic Spiral Galaxy with H-II star-forming knots & companion galaxy
local function buildUltraSpiralGalaxy(pivot: BasePart, secondaryPivot: BasePart)
	-- 4-stage circular PSF galactic bulge (Population II warm gold core -> ionized rose-blue halo)
	attachCircularPSFGlow(
		pivot,
		1550,
		Color3.fromRGB(95, 135, 255),
		Color3.fromRGB(135, 95, 225),
		Color3.fromRGB(35, 45, 110),
		0.68,
		1
	)
	attachCircularPSFGlow(
		pivot,
		880,
		Color3.fromRGB(220, 175, 255),
		Color3.fromRGB(150, 185, 255),
		Color3.fromRGB(85, 110, 210),
		0.42,
		2
	)
	attachCircularPSFGlow(
		pivot,
		420,
		Color3.fromRGB(255, 240, 205),
		Color3.fromRGB(255, 195, 165),
		Color3.fromRGB(190, 140, 235),
		0.14,
		3
	)
	attachCircularPSFGlow(
		pivot,
		140,
		Color3.fromRGB(255, 255, 245),
		Color3.fromRGB(255, 235, 190),
		Color3.fromRGB(255, 210, 160),
		0.0,
		4
	)

	-- 6 Interleaved Logarithmic Spiral Arms (r = a * e^(b * theta))
	local armPalettes = {
		ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 244, 214)),
			ColorSequenceKeypoint.new(0.30, Color3.fromRGB(125, 205, 255)),
			ColorSequenceKeypoint.new(0.70, Color3.fromRGB(175, 115, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(65, 95, 195)),
		}),
		ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 228, 185)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(245, 125, 205)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(100, 180, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(55, 85, 175)),
		}),
	}
	local armAlpha = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.25),
		NumberSequenceKeypoint.new(0.40, 0.42),
		NumberSequenceKeypoint.new(0.78, 0.72),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})

	local totalArms = 6
	for armIdx = 0, totalArms - 1 do
		local baseAngle = armIdx * ((math.pi * 2) / totalArms)
		local cSeq = armPalettes[(armIdx % 2) + 1]

		-- 3 chained logarithmic curve segments per arm for smooth 320-degree astronomical sweep
		local prevAtt: Attachment? = nil
		for step = 0, 3 do
			local theta = baseAngle + step * 1.08
			local radius = 110 * math.exp(0.68 * step)
			local att = Instance.new("Attachment")
			att.Position = Vector3.new(math.cos(theta) * radius, 0, math.sin(theta) * radius)
			att.Orientation = Vector3.new(0, -math.deg(theta), 0)
			att.Parent = pivot

			if prevAtt then
				local w0 = 180 + (step - 1) * 145
				local w1 = 180 + step * 145
				local curve = radius * 0.46
				createCosmicBeam(pivot, prevAtt, att, w0, w1, curve, -curve, cSeq, armAlpha, 48)
			end
			prevAtt = att

			-- Embed luminous H-II star-forming nebula knots along the spiral arms
			if step >= 1 then
				local knot = Instance.new("Attachment")
				knot.Position = att.Position + Vector3.new(0, (step % 2 == 0 and 14 or -14), 0)
				knot.Parent = pivot
				local knotColor = (armIdx % 2 == 0) and Color3.fromRGB(130, 215, 255) or Color3.fromRGB(255, 130, 205)
				attachCircularPSFGlow(knot, 150 + step * 45, Color3.new(1, 1, 1), knotColor, Color3.fromRGB(60, 80, 180), 0.35, 3)
			end
		end
	end

	-- Companion Andromeda-Style Elliptical Galaxy in secondary sky quadrant
	attachCircularPSFGlow(
		secondaryPivot,
		780,
		Color3.fromRGB(255, 155, 205),
		Color3.fromRGB(135, 180, 255),
		Color3.fromRGB(45, 65, 145),
		0.55,
		1
	)
	attachCircularPSFGlow(
		secondaryPivot,
		220,
		Color3.fromRGB(255, 248, 225),
		Color3.fromRGB(255, 205, 170),
		Color3.fromRGB(170, 145, 235),
		0.12,
		2
	)

	-- Low-rate cosmic stardust emitter (10 particles/sec max for 2GB RAM stability)
	local dust = Instance.new("ParticleEmitter")
	dust.Rate = 10
	dust.Lifetime = NumberRange.new(5, 8)
	dust.Speed = NumberRange.new(10, 24)
	dust.SpreadAngle = Vector2.new(180, 10)
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 24),
		NumberSequenceKeypoint.new(0.5, 58),
		NumberSequenceKeypoint.new(1, 16),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.52),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Color = ColorSequence.new(Color3.fromRGB(155, 210, 255), Color3.fromRGB(245, 155, 255))
	dust.LightEmission = 1
	dust.LightInfluence = 0
	dust.Texture = ENGINE_TEXTURES.Sparkle
	dust.Parent = pivot
end

-- Builds a Gargantua / Interstellar-grade Relativistic Black Hole
local function buildUltraBlackHole(pivot: BasePart, rig: Folder)
	-- Outer relativistic gravitational glow corona behind the event horizon
	attachCircularPSFGlow(
		pivot,
		1550,
		Color3.fromRGB(255, 150, 65),
		Color3.fromRGB(220, 75, 35),
		Color3.fromRGB(70, 20, 35),
		0.56,
		1
	)
	attachCircularPSFGlow(
		pivot,
		880,
		Color3.fromRGB(255, 230, 175),
		Color3.fromRGB(255, 155, 70),
		Color3.fromRGB(160, 45, 25),
		0.24,
		2
	)

	-- 100% Pitch-Black Event Horizon (stays pure #000000 even under Fullbright)
	local shadow = Instance.new("Part")
	shadow.Name = "EventHorizon"
	shadow.Shape = Enum.PartType.Ball
	shadow.Size = Vector3.new(350, 350, 350)
	shadow.Color = Color3.new(0, 0, 0)
	shadow.Material = Enum.Material.SmoothPlastic
	shadow.Reflectance = 0
	shadow.Anchored = true
	shadow.CanCollide = false
	shadow.CastShadow = false
	shadow.Parent = pivot

	-- Pure #000000 circular mask + razor-sharp golden-white Photon Ring at exact Schwarzschild boundary
	attachCircularPSFGlow(pivot, 368, Color3.new(0, 0, 0), Color3.new(0, 0, 0), Color3.new(0, 0, 0), 0, 4)
	attachPhotonRingBillboard(
		pivot,
		382,
		Color3.fromRGB(255, 250, 230),
		Color3.fromRGB(255, 175, 80),
		2.6,
		0.08,
		5
	)

	-- Relativistic Doppler-Beamed Equatorial Accretion Disk
	-- Approaching left side = intense blue-white/gold; receding right side = molten orange/crimson
	local dopplerDiskColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(215, 242, 255)),
		ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 246, 215)),
		ColorSequenceKeypoint.new(0.60, Color3.fromRGB(255, 165, 65)),
		ColorSequenceKeypoint.new(0.88, Color3.fromRGB(215, 60, 28)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(115, 22, 35)),
	})
	local diskTrans = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.05),
		NumberSequenceKeypoint.new(0.65, 0.28),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})

	-- Multi-layered nested accretion bands (inner ISCO hot ring + outer turbulent plasma disk)
	for band = 1, 2 do
		local span = (band == 1) and 720 or 1060
		local width = (band == 1) and 210 or 320
		local curve = (band == 1) and 920 or 1360

		local leftAtt = Instance.new("Attachment")
		leftAtt.Position = Vector3.new(-span, 0, 0)
		leftAtt.Orientation = Vector3.new(0, 0, 90)
		leftAtt.Parent = pivot

		local rightAtt = Instance.new("Attachment")
		rightAtt.Position = Vector3.new(span, 0, 0)
		rightAtt.Orientation = Vector3.new(0, 180, 90)
		rightAtt.Parent = pivot

		createCosmicBeam(pivot, leftAtt, rightAtt, width, width, curve, curve, dopplerDiskColor, diskTrans, 52)
		createCosmicBeam(pivot, rightAtt, leftAtt, width, width, curve, curve, dopplerDiskColor, diskTrans, 52)
	end

	-- Upper & Lower Gravitational Lensing Einstein Arches (warped light from far side of disk)
	local lensLeft = Instance.new("Attachment")
	lensLeft.Position = Vector3.new(-425, 0, 0)
	lensLeft.Orientation = Vector3.new(0, 0, 0)
	lensLeft.Parent = pivot

	local lensRight = Instance.new("Attachment")
	lensRight.Position = Vector3.new(425, 0, 0)
	lensRight.Orientation = Vector3.new(0, 180, 0)
	lensRight.Parent = pivot

	local haloTrans = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.28),
		NumberSequenceKeypoint.new(0.5, 0.08),
		NumberSequenceKeypoint.new(1.0, 0.28),
	})
	createCosmicBeam(pivot, lensLeft, lensRight, 145, 145, 585, 585, dopplerDiskColor, haloTrans, 48)
	createCosmicBeam(pivot, lensRight, lensLeft, 145, 145, -585, -585, dopplerDiskColor, haloTrans, 48)

	-- Orbiting Relativistic Hot-Spot Plasma Knots inside the Accretion Disk
	for i = 1, 10 do
		local knot = Instance.new("Part")
		knot.Name = "AccretionHotspot"
		knot.Size = Vector3.new(1, 1, 1)
		knot.Transparency = 1
		knot.Anchored = true
		knot.CanCollide = false
		knot.CastShadow = false
		knot.Parent = rig

		local radius = 320 + (i % 5) * 115
		local isBlueShifted = (i % 2 == 0)
		attachCircularPSFGlow(
			knot,
			75 + (i % 3) * 25,
			Color3.fromRGB(255, 255, 250),
			isBlueShifted and Color3.fromRGB(165, 225, 255) or Color3.fromRGB(255, 175, 75),
			Color3.fromRGB(220, 85, 35),
			0.18,
			3
		)
		table.insert(SkyOrbitPlasma, {
			Part = knot,
			Radius = radius,
			Speed = 0.65 + (600 / radius) * 0.45,
			Angle = (i / 10) * math.pi * 2,
			Tilt = math.rad(-14),
		})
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
		-- Photorealistic Golden-Hour PBR Skybox + Rayleigh/Mie Atmosphere + Volumetric Clouds + Solar Corona
		Lighting.ClockTime = 17.15
		Lighting.EnvironmentDiffuseScale = 1
		Lighting.EnvironmentSpecularScale = 1

		local realSky = Instance.new("Sky")
		realSky.Name = "SoftSkyEffect"
		realSky.SkyboxBk = "rbxassetid://6444884337"
		realSky.SkyboxDn = "rbxassetid://6444884785"
		realSky.SkyboxFt = "rbxassetid://6444884337"
		realSky.SkyboxLf = "rbxassetid://6444884337"
		realSky.SkyboxRt = "rbxassetid://6444884337"
		realSky.SkyboxUp = "rbxassetid://6444884839"
		realSky.SunTextureId = "rbxassetid://6196665106"
		realSky.SunAngularSize = 18
		realSky.MoonTextureId = "rbxassetid://6444320592"
		realSky.CelestialBodiesShown = true
		realSky.Parent = Lighting
		table.insert(SkyLightingEffects, realSky)

		local atmo = Instance.new("Atmosphere")
		atmo.Name = "SoftSkyEffect"
		atmo.Density = 0.28
		atmo.Offset = 0.22
		atmo.Color = Color3.fromRGB(196, 222, 255)
		atmo.Decay = Color3.fromRGB(255, 174, 118)
		atmo.Glare = 0.85
		atmo.Haze = 1.35
		atmo.Parent = Lighting
		table.insert(SkyLightingEffects, atmo)

		local sunRays = Instance.new("SunRaysEffect")
		sunRays.Name = "SoftSkyEffect"
		sunRays.Intensity = 0.30
		sunRays.Spread = 0.90
		sunRays.Parent = Lighting
		table.insert(SkyLightingEffects, sunRays)

		local bloom = Instance.new("BloomEffect")
		bloom.Name = "SoftSkyEffect"
		bloom.Intensity = 0.42
		bloom.Size = 28
		bloom.Threshold = 1.08
		bloom.Parent = Lighting
		table.insert(SkyLightingEffects, bloom)

		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "SoftSkyEffect"
		cc.Contrast = 0.08
		cc.Saturation = 0.14
		cc.TintColor = Color3.fromRGB(255, 250, 244)
		cc.Parent = Lighting
		table.insert(SkyLightingEffects, cc)

		local dof = Instance.new("DepthOfFieldEffect")
		dof.Name = "SoftSkyEffect"
		dof.FarIntensity = 0.10
		dof.FocusDistance = 120
		dof.InFocusRadius = 480
		dof.NearIntensity = 0
		dof.Parent = Lighting
		table.insert(SkyLightingEffects, dof)

		local clouds = Instance.new("Clouds")
		clouds.Name = "SoftSkyEffect"
		clouds.Cover = 0.66
		clouds.Density = 0.90
		clouds.Color = Color3.fromRGB(255, 244, 232)
		clouds.Parent = Workspace.Terrain
		table.insert(SkyLightingEffects, clouds)

		-- Procedural Circular Mie Solar Corona aligned with live Sun Direction
		local corona = Instance.new("Part")
		corona.Name = "SolarCorona"
		corona.Size = Vector3.new(1, 1, 1)
		corona.Transparency = 1
		corona.Anchored = true
		corona.CanCollide = false
		corona.CastShadow = false
		corona.Parent = rig
		attachCircularPSFGlow(
			corona,
			1600,
			Color3.fromRGB(255, 248, 225),
			Color3.fromRGB(255, 195, 125),
			Color3.fromRGB(255, 145, 85),
			0.45,
			1
		)
		SunCoronaPart = corona

		applyFullbrightLighting(true)
	elseif mode == "Galaxy" or mode == "BlackHole" then
		-- Deep-Space HDR Cubemap + Horizon Atmosphere Blend + Filmic Bloom
		local spaceSky = Instance.new("Sky")
		spaceSky.Name = "SoftSkyEffect"
		spaceSky.SkyboxBk = "rbxassetid://159454299"
		spaceSky.SkyboxDn = "rbxassetid://159454296"
		spaceSky.SkyboxFt = "rbxassetid://159454293"
		spaceSky.SkyboxLf = "rbxassetid://159454286"
		spaceSky.SkyboxRt = "rbxassetid://159454300"
		spaceSky.SkyboxUp = "rbxassetid://159454288"
		spaceSky.StarCount = 5000
		spaceSky.CelestialBodiesShown = false
		spaceSky.Parent = Lighting
		table.insert(SkyLightingEffects, spaceSky)

		local cosmicAtmo = Instance.new("Atmosphere")
		cosmicAtmo.Name = "SoftSkyEffect"
		cosmicAtmo.Density = 0.14
		cosmicAtmo.Offset = 0.48
		cosmicAtmo.Color = Color3.fromRGB(105, 135, 220)
		cosmicAtmo.Decay = Color3.fromRGB(55, 70, 135)
		cosmicAtmo.Haze = 0.78
		cosmicAtmo.Glare = 0.20
		cosmicAtmo.Parent = Lighting
		table.insert(SkyLightingEffects, cosmicAtmo)

		local bloom = Instance.new("BloomEffect")
		bloom.Name = "SoftSkyEffect"
		bloom.Intensity = 0.62
		bloom.Size = 32
		bloom.Threshold = 0.96
		bloom.Parent = Lighting
		table.insert(SkyLightingEffects, bloom)

		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "SoftSkyEffect"
		cc.Contrast = 0.10
		cc.Saturation = 0.16
		cc.Parent = Lighting
		table.insert(SkyLightingEffects, cc)

		local pivot = Instance.new("Part")
		pivot.Name = "CosmicPivot"
		pivot.Size = Vector3.new(2, 2, 2)
		pivot.Transparency = 1
		pivot.Anchored = true
		pivot.CanCollide = false
		pivot.CastShadow = false
		pivot.Parent = rig
		SkyPivotPart = pivot

		local secPivot = Instance.new("Part")
		secPivot.Name = "CosmicSecondaryPivot"
		secPivot.Size = Vector3.new(2, 2, 2)
		secPivot.Transparency = 1
		secPivot.Anchored = true
		secPivot.CanCollide = false
		secPivot.CastShadow = false
		secPivot.Parent = rig
		SkySecondaryPivot = secPivot

		if mode == "Galaxy" then
			buildUltraSpiralGalaxy(pivot, secPivot)
		else
			buildUltraBlackHole(pivot, rig)
		end

		-- Multi-spectral distant twinkling starfield (circular PSF halos, 2GB RAM safe)
		local starPalette = {
			{ Core = Color3.fromRGB(235, 248, 255), Halo = Color3.fromRGB(135, 200, 255) }, -- O/B Blue Giant
			{ Core = Color3.fromRGB(255, 252, 245), Halo = Color3.fromRGB(215, 225, 255) }, -- A White Star
			{ Core = Color3.fromRGB(255, 245, 210), Halo = Color3.fromRGB(255, 205, 115) }, -- G Solar Gold
			{ Core = Color3.fromRGB(255, 225, 215), Halo = Color3.fromRGB(255, 125, 115) }, -- M Red Supergiant
		}
		for i = 1, CONFIG.Sky.StarCount do
			local star = Instance.new("Part")
			star.Name = "SoftStar"
			star.Size = Vector3.new(1, 1, 1)
			star.Transparency = 1
			star.Anchored = true
			star.CanCollide = false
			star.CastShadow = false
			star.Parent = rig

			local spec = starPalette[(i % #starPalette) + 1]
			local glintSize = (i % 6 == 0) and 54 or ((i % 2 == 0) and 34 or 22)
			attachCircularPSFGlow(star, glintSize, spec.Core, spec.Halo, Color3.fromRGB(30, 45, 95), 0.08, 2)

			table.insert(SkyOrbitStars, {
				Part = star,
				Radius = 1900 + (i % 6) * 190,
				Speed = 0.030 + (i % 4) * 0.010,
				Angle = (i / CONFIG.Sky.StarCount) * math.pi * 2,
				Elevation = 620 + (i % 5) * 280,
				Phase = i * 0.73,
			})
		end

		applyFullbrightLighting(true)
	end
end

addSectionTitle(SkyPage, "Fullbright & PRO Gökyüzü Motoru (2GB RAM)")
addToggleRow(SkyPage, "Fullbright (Tam Aydınlık)", "Haritayı gölgesiz aydınlatır, gökyüzü kontrastını korur", true, function(v)
	CONFIG.Sky.Fullbright = v
	applySkyMode(CONFIG.Sky.Mode)
end)

local SkyModeButtons: { [string]: TextButton } = {}
local function addSkyOption(mode: string, title: string, desc: string)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 40)
	btn.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	btn.BackgroundTransparency = 0.2
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 20
	btn.Parent = SkyPage
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 10)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(115, 165, 255)
	stroke.Transparency = (mode == "Normal") and 0.15 or 0.85
	stroke.Thickness = 1.4
	stroke.Parent = btn

	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, -20, 0, 16)
	t.Position = UDim2.fromOffset(10, 4)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamSemibold
	t.Text = title
	t.TextColor3 = Color3.fromRGB(240, 245, 255)
	t.TextSize = 11
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.ZIndex = 21
	t.Parent = btn

	local d = Instance.new("TextLabel")
	d.Size = UDim2.new(1, -20, 0, 13)
	d.Position = UDim2.fromOffset(10, 21)
	d.BackgroundTransparency = 1
	d.Font = Enum.Font.Gotham
	d.Text = desc
	d.TextColor3 = Color3.fromRGB(150, 160, 185)
	d.TextSize = 9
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

addSkyOption("Normal", "Normal Gökyüzü", "Orijinal gökyüzü (Fullbright açıksa harita aydınlık kalır)")
addSkyOption("Realistic", "Fotogerçekçi Güneş & Bulutlar", "PBR gökyüzü, Mie güneş halesi, huzmeler ve hareketli bulutlar")
addSkyOption("Galaxy", "Ultra Gerçekçi 6-Kollu Galaksi", "Logaritmik spiral kollar, H-II nebula düğümleri ve komşu galaksi")
addSkyOption("BlackHole", "Gargantua Kara Delik (PRO)", "Siyah olay ufku, foton halkası, Doppler disk ve Einstein yayları")

--------------------------------------------------------------------------------
-- 3. HITBOX (Up to 25x, Delta-Guarded) & X-RAY (Customizable Color)
--------------------------------------------------------------------------------
local HitboxPage = TabPages["Hitbox"]
local XRayPage = TabPages["XRay"]

local syncQuickButtons: () -> ()

local function restoreAllHitboxes()
	for hrp, backup in pairs(OriginalHitboxes) do
		if hrp and hrp.Parent then
			hrp.Size = backup.Size
			hrp.CanCollide = backup.CanCollide
			hrp.Transparency = backup.Transparency
			hrp.Massless = backup.Massless
		end
	end
	table.clear(OriginalHitboxes)
end

local function updateHitboxForModel(model: Model)
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	if CONFIG.Hitbox.Enabled then
		if not OriginalHitboxes[hrp] then
			OriginalHitboxes[hrp] = {
				Size = hrp.Size,
				CanCollide = hrp.CanCollide,
				Transparency = hrp.Transparency,
				Massless = hrp.Massless,
			}
		end
		local base = OriginalHitboxes[hrp].Size
		local side = math.max(base.X * CONFIG.Hitbox.Scale, CONFIG.Hitbox.Scale * 2.0)
		local targetSize = Vector3.new(side, side, side)
		-- Delta-guarded mutation: prevents waking physics engine on 2GB RAM mobile
		if (hrp.Size - targetSize).Magnitude > 0.05 then
			hrp.Size = targetSize
		end
		if hrp.CanCollide then
			hrp.CanCollide = false
		end
		if not hrp.Massless then
			hrp.Massless = true
		end
	else
		local backup = OriginalHitboxes[hrp]
		if backup then
			hrp.Size = backup.Size
			hrp.CanCollide = backup.CanCollide
			hrp.Transparency = backup.Transparency
			hrp.Massless = backup.Massless
			OriginalHitboxes[hrp] = nil
		end
	end
end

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

local function applyXRayColorToVisuals(v: VisualEntry)
	local col = CONFIG.XRay.Color
	for _, cyl in ipairs(v.Bones) do
		cyl.Color3 = col
	end
	v.OuterRing.Color3 = col
	v.InnerRing.Color3 = col
	v.TracerLine.BackgroundColor3 = col
	v.DistanceLabel.TextColor3 = col
end

local function updateAllXRayColors()
	for _, v in pairs(TargetVisuals) do
		applyXRayColorToVisuals(v)
	end
	if syncQuickButtons then
		syncQuickButtons()
	end
end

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

local function createTargetVisuals(model: Model): VisualEntry?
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
		cyl.Color3 = CONFIG.XRay.Color
		cyl.Transparency = 0.12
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
		sph.Color3 = Color3.fromRGB(245, 250, 255)
		sph.Transparency = 0.08
		sph.Visible = false
		sph.Parent = folder
		table.insert(joints, sph)
	end

	local outerRing = Instance.new("CylinderHandleAdornment")
	outerRing.Adornee = hrp
	outerRing.AlwaysOnTop = true
	outerRing.ZIndex = 4
	outerRing.Radius = 2.75
	outerRing.InnerRadius = 2.38
	outerRing.Height = 0.07
	outerRing.Color3 = CONFIG.XRay.Color
	outerRing.Transparency = 0.16
	outerRing.Visible = false
	outerRing.Parent = folder

	local innerRing = Instance.new("CylinderHandleAdornment")
	innerRing.Adornee = hrp
	innerRing.AlwaysOnTop = true
	innerRing.ZIndex = 4
	innerRing.Radius = 1.95
	innerRing.InnerRadius = 1.72
	innerRing.Height = 0.05
	innerRing.Color3 = CONFIG.XRay.Color
	innerRing.Transparency = 0.35
	innerRing.Visible = false
	innerRing.Parent = folder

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
	tracer.BackgroundColor3 = CONFIG.XRay.Color
	tracer.BorderSizePixel = 0
	tracer.Visible = false
	tracer.ZIndex = 2
	tracer.Parent = TracerContainer

	local distTag = Instance.new("BillboardGui")
	distTag.Adornee = hrp
	distTag.AlwaysOnTop = true
	distTag.Size = UDim2.fromOffset(86, 22)
	distTag.StudsOffset = Vector3.new(0, -3.2, 0)
	distTag.Enabled = false
	distTag.Parent = folder

	local distLbl = Instance.new("TextLabel")
	distLbl.Size = UDim2.fromScale(1, 1)
	distLbl.BackgroundTransparency = 1
	distLbl.Font = Enum.Font.GothamBold
	distLbl.TextColor3 = CONFIG.XRay.Color
	distLbl.TextStrokeTransparency = 0.3
	distLbl.TextSize = 11
	distLbl.Text = "0m"
	distLbl.Parent = distTag

	local entry: VisualEntry = {
		AdornmentFolder = folder,
		Bones = bones,
		Joints = joints,
		OuterRing = outerRing,
		InnerRing = innerRing,
		HitboxAdornment = hbBox,
		TracerLine = tracer,
		DistanceTag = distTag,
		DistanceLabel = distLbl,
	}
	TargetVisuals[model] = entry
	return entry
end

addSectionTitle(HitboxPage, "Düşman Hitbox (Takım Arkadaşı Hariç)")
local setHitboxMenuToggle = addToggleRow(HitboxPage, "Hitbox Büyütme", "Yalnızca düşman ve botların hitbox'ını devleştirir", false, function(v)
	CONFIG.Hitbox.Enabled = v
	if not v then
		restoreAllHitboxes()
	end
	if syncQuickButtons then
		syncQuickButtons()
	end
end)

addToggleRow(HitboxPage, "Hitbox Göster (Show Hitbox)", "Başlangıçta kapalıdır; açılınca kutuyu gösterir", false, function(v)
	CONFIG.Hitbox.ShowHitbox = v
end)

addSliderRow(HitboxPage, "Hitbox Büyüklük Çarpanı", CONFIG.Hitbox.MinScale, CONFIG.Hitbox.MaxScale, CONFIG.Hitbox.Scale, function(val)
	CONFIG.Hitbox.Scale = val
end)

addSectionTitle(XRayPage, "X-Ray İskelet & Renk Ayarı")
local setXRayMenuToggle = addToggleRow(XRayPage, "X-Ray İskelet Sistemi", "Duvar arkası iskelet, takip çizgisi ve mesafe damgası", false, function(v)
	CONFIG.XRay.Enabled = v
	if syncQuickButtons then
		syncQuickButtons()
	end
end)

-- Color Swatch Bar for X-Ray
local colorCard = Instance.new("Frame")
colorCard.Size = UDim2.new(1, 0, 0, 42)
colorCard.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
colorCard.BackgroundTransparency = 0.22
colorCard.ZIndex = 20
colorCard.Parent = XRayPage
Instance.new("UICorner", colorCard).CornerRadius = UDim.new(0, 10)

local colorLbl = Instance.new("TextLabel")
colorLbl.Size = UDim2.new(0, 86, 1, 0)
colorLbl.Position = UDim2.fromOffset(10, 0)
colorLbl.BackgroundTransparency = 1
colorLbl.Font = Enum.Font.GothamSemibold
colorLbl.Text = "X-Ray Rengi"
colorLbl.TextColor3 = Color3.fromRGB(240, 245, 255)
colorLbl.TextSize = 11
colorLbl.TextXAlignment = Enum.TextXAlignment.Left
colorLbl.ZIndex = 21
colorLbl.Parent = colorCard

local swatchHolder = Instance.new("Frame")
swatchHolder.Size = UDim2.new(1, -100, 1, 0)
swatchHolder.Position = UDim2.fromOffset(94, 0)
swatchHolder.BackgroundTransparency = 1
swatchHolder.ZIndex = 21
swatchHolder.Parent = colorCard

local swLayout = Instance.new("UIListLayout")
swLayout.FillDirection = Enum.FillDirection.Horizontal
swLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
swLayout.VerticalAlignment = Enum.VerticalAlignment.Center
swLayout.Padding = UDim.new(0, 5)
swLayout.Parent = swatchHolder

local SwatchStrokes: { UIStroke } = {}
for idx, item in ipairs(XRAY_PALETTE) do
	local sw = Instance.new("TextButton")
	sw.Size = UDim2.fromOffset(21, 21)
	sw.BackgroundColor3 = item.Color
	sw.Text = ""
	sw.AutoButtonColor = false
	sw.ZIndex = 22
	sw.Parent = swatchHolder
	Instance.new("UICorner", sw).CornerRadius = UDim.new(1, 0)

	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(255, 255, 255)
	st.Thickness = 2
	st.Transparency = (idx == 1) and 0 or 1
	st.Parent = sw
	table.insert(SwatchStrokes, st)

	sw.MouseButton1Click:Connect(function()
		CONFIG.XRay.Color = item.Color
		updateAllXRayColors()
		for _, otherSt in ipairs(SwatchStrokes) do
			otherSt.Transparency = 1
		end
		st.Transparency = 0
	end)
end

addToggleRow(XRayPage, "Duvar Arkası İskelet", "R15/R6 uyumlu gerçekçi kemik ve eklem çizimi", true, function(v)
	CONFIG.XRay.ShowSkeleton = v
end)

addToggleRow(XRayPage, "Üstten Takip Çizgisi", "Ekran üstünden düşmana animasyonlu takip çubuğu", true, function(v)
	CONFIG.XRay.ShowTopTracer = v
end)

addToggleRow(XRayPage, "Dönen Mesafe Damgası", "Ayak altında duvar arkası görünen çift halkalı damga", true, function(v)
	CONFIG.XRay.ShowDistanceRing = v
end)

--------------------------------------------------------------------------------
-- 4. RIGHT-SIDE QUICK TOGGLES (Slightly above vertical center)
--------------------------------------------------------------------------------
local QuickPanel = Instance.new("Frame")
QuickPanel.Name = "QuickToggles"
QuickPanel.AnchorPoint = Vector2.new(1, 0.5)
QuickPanel.Position = UDim2.new(1, -10, 0.42, 0)
QuickPanel.Size = UDim2.fromOffset(98, 72)
QuickPanel.BackgroundTransparency = 1
QuickPanel.ZIndex = 20
QuickPanel.Parent = ScreenGui

local qLayout = Instance.new("UIListLayout")
qLayout.Padding = UDim.new(0, 6)
qLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
qLayout.Parent = QuickPanel

local function makeQuickButton(label: string, onClick: () -> ()): (TextButton, Frame)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(94, 32)
	btn.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
	btn.BackgroundTransparency = 0.14
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = 21
	btn.Parent = QuickPanel
	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(115, 165, 255)
	stroke.Transparency = 0.62
	stroke.Thickness = 1.2
	stroke.Parent = btn

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(8, 8)
	dot.Position = UDim2.new(0, 10, 0.5, -4)
	dot.BackgroundColor3 = Color3.fromRGB(90, 98, 120)
	dot.ZIndex = 22
	dot.Parent = btn
	Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.new(1, -24, 1, 0)
	txt.Position = UDim2.fromOffset(22, 0)
	txt.BackgroundTransparency = 1
	txt.Font = Enum.Font.GothamBold
	txt.Text = label
	txt.TextColor3 = Color3.fromRGB(235, 242, 255)
	txt.TextSize = 11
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
		BackgroundColor3 = CONFIG.XRay.Enabled and CONFIG.XRay.Color or Color3.fromRGB(90, 98, 120),
	})
end

--------------------------------------------------------------------------------
-- RUNTIME LOOP & CLEANUP HOOKS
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

Players.PlayerRemoving:Connect(function(plr)
	if plr.Character then
		destroyTargetVisuals(plr.Character)
	end
end)

LocalPlayer.CharacterAdded:Connect(function()
	task.wait(0.4)
	for key, active in pairs(State.Cosmetics) do
		if active then
			applyCosmetic(key, true)
		end
	end
	refreshViewportPreview()
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == CONFIG.ToggleKey then
		if State.Minimized then
			setMinimized(false)
		else
			setMenuOpen(not State.MenuOpen)
		end
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	-- Keep Fullbright enforced if active
	if CONFIG.Sky.Fullbright then
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 100000
	end

	-- Wind-driven breathing animation on volumetric clouds & live solar corona tracking
	if CONFIG.Sky.Mode == "Realistic" then
		local clouds = Workspace.Terrain:FindFirstChild("SoftSkyEffect")
		if clouds and clouds:IsA("Clouds") then
			clouds.Cover = 0.65 + math.sin(now * 0.20) * 0.06
		end
		if SunCoronaPart then
			local sunDir = Lighting:GetSunDirection()
			SunCoronaPart.CFrame = CFrame.new(cam.CFrame.Position + sunDir * 4200)
		end
	end

	-- Rotate 3D character preview
	if State.MenuOpen and not State.Minimized and State.ActiveTab == "Character" and ViewportClone then
		local angle = now * 0.9
		ViewportCam.CFrame = CFrame.lookAt(
			Vector3.new(math.sin(angle) * 5.0, 1.3, math.cos(angle) * 5.0),
			Vector3.new(0, 0.4, 0)
		)
	end

	-- Animate high-altitude Spiral Galaxy / Gargantua Black Hole & Multi-Spectral Starfield
	if SkyRigFolder then
		local camPos = cam.CFrame.Position
		for _, item in ipairs(SkyOrbitStars) do
			item.Angle += item.Speed * dt
			local x = math.cos(item.Angle) * item.Radius
			local z = math.sin(item.Angle) * item.Radius
			local y = item.Elevation + math.sin(now * 1.4 + item.Phase) * 26
			item.Part.CFrame = CFrame.new(camPos + Vector3.new(x, y, z))
		end

		if SkyPivotPart then
			if CONFIG.Sky.Mode == "Galaxy" then
				local galPos = camPos + Vector3.new(0, 2150, -1850)
				SkyPivotPart.CFrame = CFrame.new(galPos) * CFrame.Angles(math.rad(54), now * 0.12, math.rad(16))
				if SkySecondaryPivot then
					SkySecondaryPivot.CFrame = CFrame.new(camPos + Vector3.new(-1700, 1900, 1450))
				end
			elseif CONFIG.Sky.Mode == "BlackHole" then
				local bhPos = camPos + Vector3.new(0, 1800, -1750)
				local bhRot = CFrame.Angles(math.rad(12), math.sin(now * 0.22) * 0.05, math.rad(-14))
				SkyPivotPart.CFrame = CFrame.new(bhPos) * bhRot

				for _, knot in ipairs(SkyOrbitPlasma) do
					knot.Angle += knot.Speed * dt
					local localOffset = Vector3.new(
						math.cos(knot.Angle) * knot.Radius,
						math.sin(knot.Angle * 2) * 14,
						math.sin(knot.Angle) * knot.Radius
					)
					knot.Part.CFrame = CFrame.new(bhPos) * bhRot * CFrame.new(localOffset)
				end
			end
		end
	end

	if now - lastScan >= 0.45 then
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

				vis.HitboxAdornment.Visible = inRange and CONFIG.Hitbox.ShowHitbox
				if vis.HitboxAdornment.Visible then
					vis.HitboxAdornment.Size = hrp.Size
				end

				local showSkel = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowSkeleton
				if showSkel then
					local isR15 = model:FindFirstChild("UpperTorso") ~= nil
					local pairsList = isR15 and R15_BONES or R6_BONES
					for i, cyl in ipairs(vis.Bones) do
						local pair = pairsList[i]
						local pA = pair and model:FindFirstChild(pair[1]) :: BasePart?
						local pB = pair and model:FindFirstChild(pair[2]) :: BasePart?
						if pA and pB then
							local mid = (pA.Position + pB.Position) * 0.5
							cyl.Height = (pA.Position - pB.Position).Magnitude
							cyl.CFrame = hrp.CFrame:ToObjectSpace(CFrame.lookAt(mid, pB.Position))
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

				local showRing = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowDistanceRing
				vis.OuterRing.Visible = showRing
				vis.InnerRing.Visible = showRing
				vis.DistanceTag.Enabled = showRing
				if showRing then
					vis.OuterRing.CFrame = CFrame.new(0, -2.9, 0) * CFrame.Angles(math.rad(90), 0, now * 2.2)
					vis.InnerRing.CFrame = CFrame.new(0, -2.88, 0) * CFrame.Angles(math.rad(90), 0, -now * 3.1)
					vis.DistanceLabel.Text = string.format("%.0f m", dist * 0.28)
				end

				local showTracer = inRange and CONFIG.XRay.Enabled and CONFIG.XRay.ShowTopTracer
				if showTracer then
					local head = (model:FindFirstChild("Head") :: BasePart?) or hrp
					local screenPos, onScreen = cam:WorldToViewportPoint(head.Position)
					if onScreen and screenPos.Z > 0 then
						local targetPt = Vector2.new(screenPos.X, screenPos.Y)
						local delta = targetPt - topCenter
						local mid = (topCenter + targetPt) * 0.5
						vis.TracerLine.Position = UDim2.fromOffset(mid.X, mid.Y)
						vis.TracerLine.Size = UDim2.fromOffset(delta.Magnitude, 1.5)
						vis.TracerLine.Rotation = math.deg(math.atan2(delta.Y, delta.X))
						vis.TracerLine.BackgroundTransparency = 0.32 + 0.25 * math.sin(now * 4)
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

-- Initialize defaults
applyFullbrightLighting(false)
switchTab("Character")
setMenuOpen(false)
syncQuickButtons()
refreshViewportPreview()
