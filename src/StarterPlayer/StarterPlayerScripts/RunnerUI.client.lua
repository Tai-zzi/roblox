-- StarterPlayer/StarterPlayerScripts/RunnerUI
-- 대기열 출발 안내 / 하늘 문 카운트다운 / 질주 HUD(진행도·순위·스태미나·분노) / 스피드라인 / 먹물 / 결과
-- 로비와 대기열(포털·대기실·인원판)은 협업자 작품(LobbyPortals). 여기서는 QueueMode 속성만 읽음.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Catalog = require(Shared:WaitForChild("MapCatalog"))
local HttpService = game:GetService("HttpService")
local Remotes = Shared:WaitForChild("Remotes")
local GameState = Shared:WaitForChild("GameState")
local States, Modes, RunStates = Config.States, Config.Modes, Config.RunStates

local COLORS = {
	bg = Color3.fromRGB(26, 20, 14),
	card = Color3.fromRGB(52, 38, 24),
	accent = Color3.fromRGB(255, 200, 70),
	text = Color3.fromRGB(255, 248, 232),
	sub = Color3.fromRGB(220, 200, 170),
	dark = Color3.fromRGB(30, 22, 14),
	red = Color3.fromRGB(240, 80, 90),
	blue = Color3.fromRGB(70, 140, 250),
	stamina = Color3.fromRGB(70, 200, 255),
	fury = Color3.fromRGB(255, 120, 40),
	ink = Color3.fromRGB(16, 8, 26),
}
local FONT, FONT_REG, FONT_FUN = Enum.Font.GothamBold, Enum.Font.GothamMedium, Enum.Font.FredokaOne

local function create(className: string, props: { [string]: any }, children: { Instance }?): any
	local inst = Instance.new(className)
	local parent = props.Parent
	props.Parent = nil
	for k, v in props do
		(inst :: any)[k] = v
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	inst.Parent = parent
	return inst
end
local function corner(r: number?)
	return create("UICorner", { CornerRadius = UDim.new(0, r or 12) })
end
local function round()
	return create("UICorner", { CornerRadius = UDim.new(1, 0) })
end
local function outline(thickness: number?)
	return create("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = thickness or 2, Transparency = 0.35 })
end
local function border(color: Color3, thickness: number?)
	return create("UIStroke", { Color = color, Thickness = thickness or 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
local function label(props, children)
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or FONT
	props.TextColor3 = props.TextColor3 or COLORS.text
	props.TextSize = props.TextSize or 18
	return create("TextLabel", props, children)
end
local function teamColor(name: string?): Color3
	return if name == "Red" then COLORS.red elseif name == "Blue" then COLORS.blue else COLORS.text
end

local gui = create("ScreenGui", {
	Name = "RunnerUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

---------------------------------------------------------------- lobby panel (출발 카운트다운 + 테스트용 바로 시작)

local lobbyPanel = create("Frame", {
	Name = "LobbyPanel",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24),
	Size = UDim2.new(1, -32, 0, 78),
	BackgroundColor3 = COLORS.card,
	BackgroundTransparency = 0.12,
	Parent = gui,
}, {
	corner(14),
	border(COLORS.accent, 2),
	create("UISizeConstraint", { MaxSize = Vector2.new(520, 78) }),
})
local lobbyTitle = label({ Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -170, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 19, TextColor3 = COLORS.accent, TextTruncate = Enum.TextTruncate.AtEnd, Parent = lobbyPanel })
local lobbySub = label({ Position = UDim2.fromOffset(16, 40), Size = UDim2.new(1, -170, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 14, Font = FONT_REG, TextWrapped = true, Parent = lobbyPanel })
local quickBtn = create("TextButton", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -12, 0.5, 0),
	Size = UDim2.fromOffset(140, 52),
	BackgroundColor3 = COLORS.accent,
	Font = FONT,
	TextSize = 17,
	TextColor3 = COLORS.dark,
	Text = "▶ 바로 시작",
	Parent = lobbyPanel,
}, { corner(12) })
quickBtn.Activated:Connect(function()
	Remotes.RequestStart:FireServer()
end)

---------------------------------------------------------------- countdown / message / banner

local countdownLabel = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.4),
	Size = UDim2.fromOffset(300, 180),
	Font = FONT_FUN,
	TextSize = 140,
	TextColor3 = COLORS.accent,
	Visible = false,
	ZIndex = 5,
	Parent = gui,
}, { outline(4) })
local countdownScale = create("UIScale", { Parent = countdownLabel })
local messageLabel = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.57),
	Size = UDim2.new(1, -32, 0, 44),
	TextSize = 28,
	Visible = false,
	ZIndex = 5,
	Parent = gui,
}, { outline(3) })
local bannerLabel = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.33),
	Size = UDim2.new(1, -32, 0, 70),
	Font = FONT_FUN,
	TextSize = 54,
	TextColor3 = COLORS.accent,
	TextTransparency = 1,
	ZIndex = 6,
	Parent = gui,
}, { outline(3) })
local bannerScale = create("UIScale", { Parent = bannerLabel })
local bannerStroke = bannerLabel:FindFirstChildOfClass("UIStroke")
bannerLabel.Text = ""
if bannerStroke then
	bannerStroke.Transparency = 1
end

---------------------------------------------------------------- speed lines / fury vignette

local fxLayer = create("Frame", { Name = "SpeedLines", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 1, Parent = gui })
local lines = {}
for i = 1, 24 do
	local f = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(2, 60), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, BackgroundTransparency = 1, Parent = fxLayer })
	lines[i] = { frame = f, t = math.random(), a = math.random() * math.pi * 2 }
end
local furyVignette = create("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = COLORS.fury,
	BackgroundTransparency = 1,
	ZIndex = 1,
	Parent = gui,
}, {
	create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(0.25, 1),
			NumberSequenceKeypoint.new(0.75, 1),
			NumberSequenceKeypoint.new(1, 0.2),
		}),
	}),
})

---------------------------------------------------------------- HUD

local hud = create("Frame", { Name = "HUD", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 2, Parent = gui })
local timerLabel = label({
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 12),
	Size = UDim2.fromOffset(130, 40),
	BackgroundTransparency = 0.3,
	BackgroundColor3 = COLORS.bg,
	Font = FONT_FUN,
	TextSize = 26,
	Text = "--:--",
	Parent = hud,
}, { corner(10) })

local progressBar = create("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 60),
	Size = UDim2.new(0.6, 0, 0, 12),
	BackgroundColor3 = COLORS.bg,
	BackgroundTransparency = 0.3,
	Parent = hud,
}, { round(), create("UISizeConstraint", { MinSize = Vector2.new(260, 12) }) })
local progressFill = create("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = COLORS.accent, Parent = progressBar }, { round() })
label({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 22, 0.5, 0), Size = UDim2.fromOffset(20, 20), Text = "🏁", TextSize = 16, Parent = progressBar })
local dots: { [Player]: Frame } = {}
local rankLabel = label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 78), Size = UDim2.new(1, -32, 0, 26), TextSize = 20, Parent = hud }, { outline(2) })
local teamLabel = label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 104), Size = UDim2.new(1, -32, 0, 22), TextSize = 16, RichText = true, Parent = hud }, { outline(1.5) })

local function gauge(y: number, color: Color3, title: string)
	local holder = create("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 20, 1, y), Size = UDim2.fromOffset(240, 34), BackgroundTransparency = 1, Parent = hud })
	local t = label({ Size = UDim2.new(1, 0, 0, 14), Text = title, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, Parent = holder }, { outline(1.5) })
	local bar = create("Frame", { Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 14), BackgroundColor3 = COLORS.bg, BackgroundTransparency = 0.25, Parent = holder }, { round() })
	local fill = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, Parent = bar }, { round() })
	return fill, t
end
-- [v5] 분노/스태미나 게이지 → 부스터 게이지(드리프트로 충전) + 보유 개수
local boosterFill, boosterTitle = gauge(-40, COLORS.stamina, "부스터 게이지")
local boosterIcons = create("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 268, 1, -42), Size = UDim2.fromOffset(120, 30), BackgroundTransparency = 1, Parent = hud }, {
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4) }),
})
local boosterSlots = {}
for i = 1, Config.BOOSTER_MAX or 2 do
	boosterSlots[i] = label({ Size = UDim2.fromOffset(30, 30), Text = "🚀", TextSize = 22, BackgroundColor3 = COLORS.bg, BackgroundTransparency = 0.3, LayoutOrder = i, Parent = boosterIcons }, { corner(8) })
end
-- [v6] 실시간 속도계 + 드리프트 차징 / 순간부스트 표시
local speedLabel = label({
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 20, 1, -84),
	Size = UDim2.fromOffset(130, 34),
	BackgroundColor3 = COLORS.bg,
	BackgroundTransparency = 0.25,
	Font = FONT_FUN,
	TextSize = 22,
	TextColor3 = COLORS.accent,
	Text = "0 km/h",
	Parent = hud,
}, { corner(10), outline(1.5) })

local driftBox = create("Frame", {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 158, 1, -84),
	Size = UDim2.fromOffset(190, 34),
	BackgroundColor3 = COLORS.bg,
	BackgroundTransparency = 0.2,
	Visible = false,
	Parent = hud,
}, { corner(10), border(COLORS.stamina, 2) })
local driftStroke = driftBox:FindFirstChildOfClass("UIStroke")
local driftTitle = label({ Position = UDim2.fromOffset(8, 2), Size = UDim2.new(1, -16, 0, 16), Text = "DRIFT", TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, Parent = driftBox }, { outline(1.5) })
local driftBarBg = create("Frame", { Position = UDim2.new(0, 8, 1, -12), Size = UDim2.new(1, -16, 0, 7), BackgroundColor3 = Color3.fromRGB(20, 20, 28), Parent = driftBox }, { round() })
local driftFill = create("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = COLORS.stamina, Parent = driftBarBg }, { round() })

-- 스피드전 컷오프 카운트다운 (1등 도착 후 15초)
local cutoffLabel = label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 150), Size = UDim2.fromOffset(420, 46), BackgroundColor3 = Color3.fromRGB(150, 20, 30), BackgroundTransparency = 0.15, TextSize = 26, Font = FONT_FUN, Visible = false, Parent = hud }, { corner(12), outline(2) })

-- 도전 모드: 보스와의 거리 + 가까우면 빨간 경고 + 진행 바 위 보스 아이콘
local bossLabel = label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 150), Size = UDim2.fromOffset(440, 42), BackgroundColor3 = Color3.fromRGB(60, 10, 20), BackgroundTransparency = 0.25, TextSize = 22, Font = FONT_FUN, Visible = false, Parent = hud }, { corner(12), outline(2) })
local bossVignette = create("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(220, 20, 30),
	BackgroundTransparency = 1,
	ZIndex = 1,
	Parent = gui,
}, {
	create("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(0.2, 1),
			NumberSequenceKeypoint.new(0.8, 1),
			NumberSequenceKeypoint.new(1, 0.1),
		}),
	}),
})
local bossMarker = label({ AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(22, 22), Text = "💀", TextSize = 18, ZIndex = 5, Visible = false, Parent = progressBar })

label({
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -12),
	Size = UDim2.new(1, -32, 0, 20),
	TextSize = 14,
	Font = FONT_REG,
	Text = "←→ 좌우 · SPACE 점프(×2 덤블링) · CTRL 드리프트(착지 순간 CTRL=부스터) · SHIFT 슬라이딩 · ↑ 부스터 · Z 아이템",
	Name = "ControlsHint",
	Parent = hud,
}, { outline(1.5) })
local controlsHint = hud:FindFirstChild("ControlsHint") :: TextLabel
local mapNameLabel = label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 128), Size = UDim2.new(1, -32, 0, 18), TextSize = 14, Font = FONT_REG, TextColor3 = COLORS.sub, Parent = hud }, { outline(1.5) })

-- 아이템 슬롯 (오른쪽 하단 1칸 — Z 키로 사용, 비워야 새 아이템 획득)
local itemPanel = create("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -44), Size = UDim2.fromOffset(116, 128), BackgroundTransparency = 1, Visible = false, Parent = hud })
label({ Size = UDim2.new(1, 0, 0, 18), Text = "아이템 [Z]", TextSize = 14, TextColor3 = COLORS.accent, Parent = itemPanel }, { outline(1.5) })
local itemSlots = {}
for i = 1, math.max(1, Config.ITEM_SLOTS) do
	local slot = create("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -(i - 1) * 108, 1, 0),
		Size = UDim2.fromOffset(104, 104),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.16,
		Parent = itemPanel,
	}, { corner(16), border(COLORS.accent, 3) })
	local keyBadge = label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6),
		Size = UDim2.fromOffset(24, 22),
		BackgroundColor3 = COLORS.accent,
		BackgroundTransparency = 0,
		TextColor3 = COLORS.dark,
		Text = "Z",
		TextSize = 13,
		Parent = slot,
	}, { corner(6) })
	local _ = keyBadge
	local icon = label({ Position = UDim2.fromScale(0, 0.08), Size = UDim2.fromScale(1, 0.58), Text = "", TextScaled = true, Font = FONT_FUN, Parent = slot })
	local name = label({ Position = UDim2.fromScale(0, 0.68), Size = UDim2.fromScale(1, 0.26), Text = "비어 있음", TextSize = 13, Font = FONT, TextColor3 = COLORS.sub, Parent = slot })
	itemSlots[i] = { frame = slot, icon = icon, name = name }
end
local function refreshItems()
	local list = {}
	for n in string.gmatch(player:GetAttribute("Items") or "", "[^,]+") do
		table.insert(list, n)
	end
	for i, s in itemSlots do
		local info = Config.Items[list[i] or ""]
		s.icon.Text = if info then info.icon else "❔"
		s.icon.TextTransparency = if info then 0 else 0.72
		s.name.Text = if info then info.name else "비어 있음"
		s.name.TextColor3 = if info then COLORS.text else COLORS.sub
	end
end
player:GetAttributeChangedSignal("Items"):Connect(function()
	refreshItems()
	local s = itemSlots[1]
	if s and s.icon.Text ~= "" then
		local sc = s.frame:FindFirstChildOfClass("UIScale") or create("UIScale", { Parent = s.frame })
		sc.Scale = 1.3
		TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
end)
refreshItems()

-- 번개 섬광
local flash = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 0.85), BackgroundTransparency = 1, ZIndex = 9, Parent = gui })
Remotes:WaitForChild("ItemEffect").OnClientEvent:Connect(function(kind, a)
	if kind == "lightning" and a ~= player then
		flash.BackgroundTransparency = 0.3
		TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	end
end)

---------------------------------------------------------------- ink overlay

local inkLayer = create("Frame", { Name = "Ink", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 8, ClipsDescendants = true, Parent = gui })

local function blot(x: number, y: number, s: number, life: number)
	local f = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(s * 0.3, s * 0.3),
		BackgroundColor3 = COLORS.ink,
		BackgroundTransparency = 0.04,
		ZIndex = 8,
		Parent = inkLayer,
	}, { round(), create("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }) })
	for _ = 1, 4 do
		local a = math.random() * math.pi * 2
		local ds = math.random() * 0.3 + 0.15
		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + math.cos(a) * 0.55, 0.5 + math.sin(a) * 0.55),
			Size = UDim2.fromScale(ds, ds),
			BackgroundColor3 = COLORS.ink,
			BackgroundTransparency = 0.04,
			ZIndex = 8,
			Parent = f,
		}, { round() })
	end
	TweenService:Create(f, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Size = UDim2.fromScale(s, s) }):Play()
	task.delay(life, function()
		local info = TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(f, info, { BackgroundTransparency = 1, Position = UDim2.fromScale(x, y + 0.08) }):Play()
		for _, c in f:GetChildren() do
			if c:IsA("Frame") then
				TweenService:Create(c, info, { BackgroundTransparency = 1 }):Play()
			end
		end
		task.delay(1.4, function()
			f:Destroy()
		end)
	end)
end

local splatSound = Instance.new("Sound")
splatSound.SoundId = Config.Sounds.InkSplat
splatSound.Volume = 0.9
splatSound.Parent = script

Remotes:WaitForChild("InkSplat").OnClientEvent:Connect(function(intensity)
	intensity = math.clamp(tonumber(intensity) or 1, 0.5, 2)
	SoundService:PlayLocalSound(splatSound)
	for _ = 1, math.floor(6 * intensity + 0.5) do
		blot(0.2 + math.random() * 0.6, 0.18 + math.random() * 0.55, (0.22 + math.random() * 0.25) * intensity, Config.INK_SCREEN_TIME + math.random() * 0.8)
	end
end)

---------------------------------------------------------------- map vote (맵 선택)

local votePanel = create("Frame", {
	Name = "MapVote",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(780, 470),
	BackgroundColor3 = COLORS.card,
	BackgroundTransparency = 0.04,
	Visible = false,
	ZIndex = 20,
	Parent = gui,
}, { corner(18), border(COLORS.accent, 3) })
local voteScale = create("UIScale", { Parent = votePanel })
label({ Position = UDim2.fromOffset(20, 12), Size = UDim2.new(1, -200, 0, 36), Text = "🗺️ 맵 선택", Font = FONT_FUN, TextSize = 30, TextColor3 = COLORS.accent, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 21, Parent = votePanel })
local voteTimer = label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 12), Size = UDim2.fromOffset(160, 36), Font = FONT_FUN, TextSize = 28, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 21, Parent = votePanel })
local voteResult = label({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.55), Size = UDim2.new(1, -40, 0, 120), Font = FONT_FUN, TextSize = 40, TextWrapped = true, TextColor3 = COLORS.accent, Visible = false, ZIndex = 23, Parent = votePanel }, { outline(3) })

local tabSpeed = create("TextButton", { Position = UDim2.fromOffset(20, 58), Size = UDim2.fromOffset(180, 38), Font = FONT, TextSize = 17, Text = "🏁 스피드전", ZIndex = 21, Parent = votePanel }, { corner(10) })
local tabItem = create("TextButton", { Position = UDim2.fromOffset(210, 58), Size = UDim2.fromOffset(180, 38), Font = FONT, TextSize = 17, Text = "🎁 아이템전", ZIndex = 21, Parent = votePanel }, { corner(10) })
local tabChallenge = create("TextButton", { Position = UDim2.fromOffset(400, 58), Size = UDim2.fromOffset(180, 38), Font = FONT, TextSize = 17, Text = "💀 도전", ZIndex = 21, Parent = votePanel }, { corner(10) })
local randomBtn = create("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 58), Size = UDim2.fromOffset(150, 38), Font = FONT, TextSize = 17, Text = "🎲 랜덤", ZIndex = 21, Parent = votePanel }, { corner(10) })
local voteHint = label({ Position = UDim2.fromOffset(20, 100), Size = UDim2.new(1, -40, 0, 20), Text = "카드를 눌러 투표하세요 · 가장 많이 받은 맵으로 출발 (동률이면 무작위)", TextSize = 13, Font = FONT_REG, TextColor3 = COLORS.sub, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 21, Parent = votePanel })
-- 맵이 11개라 세로 스크롤 (한 화면에 5×2 칸)
local grid = create("ScrollingFrame", { Position = UDim2.fromOffset(20, 128), Size = UDim2.new(1, -40, 1, -146), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 6, ScrollBarImageColor3 = COLORS.accent, ScrollingDirection = Enum.ScrollingDirection.Y, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 21, Parent = votePanel }, {
	create("UIGridLayout", { CellSize = UDim2.fromOffset(140, 150), CellPadding = UDim2.fromOffset(9, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
})

local voteTab = "Speed"
local myVote: string? = nil
local cards: { [string]: { frame: TextButton, count: TextLabel, stroke: UIStroke } } = {}
for i, m in Catalog.Maps do
	local th = Catalog.Themes[m.theme]
	local card = create("TextButton", { Name = m.id, Text = "", AutoButtonColor = true, BackgroundColor3 = COLORS.bg, LayoutOrder = i, ZIndex = 21, Parent = grid }, { corner(12) })
	local stroke = border(th.color, 2)
	stroke.Parent = card
	create("Frame", { Size = UDim2.new(1, 0, 0, 46), BackgroundColor3 = th.color, ZIndex = 22, Parent = card }, { corner(12) })
	label({ Position = UDim2.fromOffset(6, 4), Size = UDim2.new(1, -12, 0, 18), Text = th.name, TextSize = 13, TextColor3 = COLORS.dark, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 23, Parent = card })
	label({ Position = UDim2.fromOffset(6, 22), Size = UDim2.new(1, -12, 0, 18), Text = string.rep("★", m.difficulty) .. string.rep("☆", 3 - m.difficulty), TextSize = 13, TextColor3 = COLORS.dark, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 23, Parent = card })
	label({ Position = UDim2.fromOffset(6, 52), Size = UDim2.new(1, -12, 0, 40), Text = m.name, TextSize = 16, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 23, Parent = card })
	label({ Position = UDim2.fromOffset(6, 92), Size = UDim2.new(1, -12, 0, 32), Text = m.desc, TextSize = 11, Font = FONT_REG, TextWrapped = true, TextColor3 = COLORS.sub, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 23, Parent = card })
	local count = label({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -6, 1, -4), Size = UDim2.fromOffset(60, 20), Text = "", TextSize = 14, TextColor3 = COLORS.accent, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 23, Parent = card })
	-- [v5] 실내/야외 표시
	label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 4), Size = UDim2.fromOffset(70, 18), Text = if m.indoor then "🏛️ 실내" elseif m.spin then "🎡 회전" else "☁️ 야외", TextSize = 13, TextColor3 = COLORS.dark, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 23, Parent = card })
	card.Activated:Connect(function()
		myVote = m.id
		Remotes.VoteMap:FireServer(m.id)
	end)
	cards[m.id] = { frame = card, count = count, stroke = stroke }
end

local function refreshVote()
	local counts = {}
	pcall(function()
		counts = HttpService:JSONDecode(GameState:GetAttribute("MapVotes") or "{}")
	end)
	for id, c in cards do
		local m = Catalog.ById[id]
		c.frame.Visible = m.mode == voteTab
		local n = counts[id] or 0
		c.count.Text = if n > 0 then ("🗳️ " .. n) else ""
		c.stroke.Thickness = if myVote == id then 5 else 2
		c.stroke.Color = if myVote == id then COLORS.accent else Catalog.Themes[m.theme].color
	end
	local rn = counts.random or 0
	randomBtn.Text = "🎲 랜덤" .. (if rn > 0 then (" " .. rn) else "")
	randomBtn.BackgroundColor3 = if myVote == "random" then COLORS.accent else COLORS.sub
	tabSpeed.BackgroundColor3 = if voteTab == "Speed" then COLORS.accent else COLORS.bg
	tabSpeed.TextColor3 = if voteTab == "Speed" then COLORS.dark else COLORS.text
	tabItem.BackgroundColor3 = if voteTab == "Item" then COLORS.accent else COLORS.bg
	tabItem.TextColor3 = if voteTab == "Item" then COLORS.dark else COLORS.text
	tabChallenge.BackgroundColor3 = if voteTab == "Challenge" then COLORS.red else COLORS.bg
	tabChallenge.TextColor3 = if voteTab == "Challenge" then COLORS.text else COLORS.text
	voteHint.Text = if voteTab == "Challenge"
		then "💀 도전 모드: 뒤에서 보스가 쫓아와요. 잡히면 즉시 탈락 (부활 불가)"
		else "카드를 눌러 투표하세요 · 가장 많이 받은 맵으로 출발 (동률이면 무작위)"
	local selected = GameState:GetAttribute("SelectedMap") or ""
	voteResult.Visible = selected ~= ""
	grid.Visible = selected == ""
	voteHint.Visible = selected == ""
	if selected ~= "" then
		local m = Catalog.ById[selected]
		voteResult.Text = "맵 결정!\n" .. Catalog.fullName(selected) .. (if m then ("\n" .. (if m.mode == "Item" then "🎁 아이템전" elseif m.mode == "Challenge" then "💀 도전 모드" else "🏁 스피드전")) else "")
	end
end
tabSpeed.Activated:Connect(function()
	voteTab = "Speed"
	grid.CanvasPosition = Vector2.zero
	refreshVote()
end)
tabItem.Activated:Connect(function()
	voteTab = "Item"
	grid.CanvasPosition = Vector2.zero
	refreshVote()
end)
tabChallenge.Activated:Connect(function()
	voteTab = "Challenge"
	grid.CanvasPosition = Vector2.zero
	refreshVote()
end)
randomBtn.Activated:Connect(function()
	myVote = "random"
	Remotes.VoteMap:FireServer("random")
	refreshVote()
end)
GameState:GetAttributeChangedSignal("MapVotes"):Connect(refreshVote)
GameState:GetAttributeChangedSignal("SelectedMap"):Connect(refreshVote)

---------------------------------------------------------------- results

local results = create("Frame", {
	Name = "Results",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(440, 400),
	BackgroundColor3 = COLORS.card,
	BackgroundTransparency = 0.04,
	Visible = false,
	ZIndex = 10,
	Parent = gui,
}, {
	corner(18),
	border(COLORS.accent, 3),
	create("UIPadding", { PaddingTop = UDim.new(0, 16), PaddingBottom = UDim.new(0, 16), PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }),
	create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
})
local resultsScale = create("UIScale", { Parent = results })
local resultsTitle = label({ Size = UDim2.new(1, 0, 0, 44), Font = FONT_FUN, TextSize = 34, TextColor3 = COLORS.accent, LayoutOrder = 1, ZIndex = 10, Parent = results })
local resultsSub = label({ Size = UDim2.new(1, 0, 0, 24), TextSize = 18, TextColor3 = COLORS.sub, LayoutOrder = 2, ZIndex = 10, Parent = results })
local resultsList = create("ScrollingFrame", {
	Size = UDim2.new(1, 0, 0, 280),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	CanvasSize = UDim2.new(),
	LayoutOrder = 3,
	ZIndex = 10,
	Parent = results,
}, { create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })

Remotes.RoundResults.OnClientEvent:Connect(function(data)
	for _, c in resultsList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	if data.mode == Modes.Team then
		resultsTitle.Text = if data.winner == "Draw" then "무승부!" elseif data.winner == "Red" then "레드팀 승리!" else "블루팀 승리!"
		resultsTitle.TextColor3 = if data.winner == "Draw" then COLORS.accent else teamColor(data.winner)
		resultsSub.Text = string.format("레드 %d점  vs  블루 %d점", data.teamScores.Red, data.teamScores.Blue)
	else
		resultsTitle.Text = if data.winner then ("🏆 " .. data.winner .. " 우승!") else "완주자 없음"
		resultsTitle.TextColor3 = COLORS.accent
		resultsSub.Text = "개인전 결과"
	end
	if data.mapName then
		resultsSub.Text ..= "  ·  " .. data.mapName
	end
	for i, e in data.entries do
		local row = create("Frame", { Size = UDim2.new(1, -6, 0, 34), BackgroundColor3 = COLORS.bg, BackgroundTransparency = 0.3, LayoutOrder = i, ZIndex = 10, Parent = resultsList }, { corner(8) })
		label({ Text = if e.rank then (e.rank .. "위") else "-", Size = UDim2.new(0, 56, 1, 0), TextSize = 18, TextColor3 = if e.rank == 1 then COLORS.accent else COLORS.text, ZIndex = 10, Parent = row })
		label({ Text = e.name, Position = UDim2.fromOffset(60, 0), Size = UDim2.new(1, -170, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, TextSize = 17, TextColor3 = teamColor(e.team), ZIndex = 10, Parent = row })
		label({ Text = if e.time then string.format("%.2f초", e.time) elseif e.timeout then "⏰ 시간초과 탈락" elseif e.out then "💀 탈락" else "미완주", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.new(0, 100, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 17, TextColor3 = if e.time then COLORS.text else COLORS.sub, ZIndex = 10, Parent = row })
	end
	results.Visible = true
end)

---------------------------------------------------------------- refresh

local lastCountdown: number? = nil
local function modeName(m: string?): string
	return if m == Modes.Team then "다인전" elseif m == Modes.Ranked then "🏆 경쟁전" else "개인전"
end

local function refresh()
	local state = GameState:GetAttribute("State") or States.Lobby
	local rs = player:GetAttribute("RunState") or RunStates.Lobby
	local queue = player:GetAttribute("QueueMode")
	local countdown = GameState:GetAttribute("Countdown") or 0
	local activeMode = GameState:GetAttribute("Mode")
	local inLobby = rs == RunStates.Lobby
	local lobbyPhase = state == States.Lobby or state == States.Countdown

	lobbyPanel.Visible = inLobby and state ~= States.Results
	quickBtn.Visible = lobbyPhase
	if not lobbyPhase then
		lobbyTitle.Text = "🏃 경기 진행 중"
		lobbySub.Text = "다음 라운드를 기다려 주세요"
	elseif queue then
		local n = GameState:GetAttribute(if queue == Modes.Team then "QueueTeam" elseif queue == Modes.Ranked then "QueueRanked" else "QueueSolo") or 0
		lobbyTitle.Text = string.format("%s 대기 · %d명", modeName(queue), n)
		lobbySub.Text = if state == States.Countdown and activeMode == queue
			then string.format("%d초 후 하늘 문으로 출발!", countdown)
			elseif state == States.Countdown then string.format("%s이 먼저 출발해요 (%d초)", modeName(activeMode), countdown)
			else "인원을 기다리는 중"
	else
		lobbyTitle.Text = "🚪 포털로 들어가 모드를 고르세요"
		lobbySub.Text = if state == States.Countdown
			then string.format("%s이 %d초 후 출발해요", modeName(activeMode), countdown)
			else "혼자 테스트할 땐 ▶ 바로 시작 · 🏆 경쟁전은 보라색 포털"
	end

	-- 맵 투표 화면
	local voting = state == States.MapVote and player:GetAttribute("MapVoting") == true
	if voting and not votePanel.Visible then
		myVote = nil
		voteTab = "Speed"
	end
	votePanel.Visible = voting
	if voting then
		refreshVote()
		lobbyPanel.Visible = false
	elseif state == States.MapVote and inLobby then
		lobbyTitle.Text = "🗺️ 맵 투표 중"
		lobbySub.Text = "출발 인원이 맵을 고르고 있어요"
	end

	local showCount = state == States.Dropping and not inLobby and countdown > 0
	countdownLabel.Visible = showCount
	if showCount and countdown ~= lastCountdown then
		countdownLabel.Text = tostring(countdown)
		countdownScale.Scale = 1.7
		TweenService:Create(countdownScale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	lastCountdown = if showCount then countdown else nil

	local msg = GameState:GetAttribute("Message") or ""
	messageLabel.Text = msg
	messageLabel.Visible = msg ~= "" and not inLobby and state ~= States.MapVote
	if state == States.Lobby then
		results.Visible = false
	end
end

for _, name in { "State", "Mode", "Countdown", "Message", "QueueSolo", "QueueTeam", "QueueRanked" } do
	GameState:GetAttributeChangedSignal(name):Connect(refresh)
end
for _, name in { "RunState", "QueueMode", "MapVoting" } do
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
refresh()

player:GetAttributeChangedSignal("BannerAt"):Connect(function()
	local text = player:GetAttribute("Banner") or ""
	bannerLabel.Text = text
	bannerLabel.TextColor3 = if text:find("꽈당") then COLORS.red elseif text:find("분노") then COLORS.fury else COLORS.accent
	bannerLabel.TextTransparency = 0
	if bannerStroke then
		bannerStroke.Transparency = 0.35
	end
	bannerScale.Scale = 1.6
	TweenService:Create(bannerScale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	local fade = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.9)
	TweenService:Create(bannerLabel, fade, { TextTransparency = 1 }):Play()
	if bannerStroke then
		TweenService:Create(bannerStroke, fade, { Transparency = 1 }):Play()
	end
end)

local function updateScale()
	local vp = workspace.CurrentCamera.ViewportSize
	resultsScale.Scale = math.clamp(math.min(vp.X / 480, vp.Y / 440), 0.5, 1)
	voteScale.Scale = math.clamp(math.min((vp.X - 24) / 780, (vp.Y - 24) / 470), 0.4, 1)
end
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
updateScale()

---------------------------------------------------------------- per-frame HUD

RunService.Heartbeat:Connect(function(dt)
	local state = GameState:GetAttribute("State")
	local rs = player:GetAttribute("RunState") or RunStates.Lobby
	local racing = rs ~= RunStates.Lobby and state ~= States.Results
	hud.Visible = racing

	local fx = if rs == RunStates.Running then (player:GetAttribute("SpeedFX") or 0) else 0
	fxLayer.Visible = fx > 0.12
	if fxLayer.Visible then
		for _, l in lines do
			l.t += dt * (1.6 + fx * 2.5)
			if l.t >= 1 then
				l.t -= 1
				l.a = math.random() * math.pi * 2
			end
			local r = 0.95 - l.t * 0.3
			l.frame.Position = UDim2.fromScale(0.5 + math.cos(l.a) * r * 0.55, 0.5 + math.sin(l.a) * r * 0.6)
			l.frame.Rotation = math.deg(l.a) + 90
			l.frame.Size = UDim2.fromOffset(2, 40 + fx * 90)
			l.frame.BackgroundTransparency = 1 - fx * 0.75 * (1 - l.t)
		end
	end
	local furyActive = (player:GetAttribute("FuryActiveUntil") or 0) > os.clock()
	furyVignette.BackgroundTransparency = if furyActive then 0.55 + math.sin(os.clock() * 10) * 0.1 else 1

	if votePanel.Visible then
		local left = math.max(0, (GameState:GetAttribute("VoteEndsAt") or 0) - workspace:GetServerTimeNow())
		voteTimer.Text = if (GameState:GetAttribute("SelectedMap") or "") ~= "" then "" else string.format("⏱ %d", math.ceil(left))
	end

	if not racing then
		bossVignette.BackgroundTransparency = 1
		return
	end

	local itemMode = GameState:GetAttribute("MapMode") == Config.MapModes.Item
	itemPanel.Visible = itemMode and rs == RunStates.Running
	mapNameLabel.Text = GameState:GetAttribute("MapName") or ""
	local ice = GameState:GetAttribute("MapStyle") == "Downhill"
	controlsHint.Text = (if ice then "❄️ 빙판: 자동 활강 · " else "") .. "←→ 좌우 · SPACE 점프(×2 덤블링) · CTRL 드리프트(착지 순간 CTRL=부스터) · SHIFT 슬라이딩 · ↑ 부스터" .. (if itemMode then " · Z 아이템" else "")
	local cut = GameState:GetAttribute("CutoffEndsAt") or 0
	local cutLeft = cut - workspace:GetServerTimeNow()
	cutoffLabel.Visible = cut > 0 and cutLeft > 0 and state == States.Running
	if cutoffLabel.Visible then
		cutoffLabel.Text = if rs == RunStates.Finished then string.format("🏁 남은 사람 도착까지 %d초", math.ceil(cutLeft)) else string.format("⏰ %d초 안에 들어오지 못하면 탈락!", math.ceil(cutLeft))
		cutoffLabel.BackgroundTransparency = if cutLeft < 5 and math.floor(cutLeft * 4) % 2 == 0 then 0 else 0.15
	end

	-- 도전 모드: 보스 거리
	local chaserD = GameState:GetAttribute("ChaserD")
	local challenge = GameState:GetAttribute("MapMode") == "Challenge"
	local showBoss = challenge and chaserD ~= nil and state == States.Running and (rs == RunStates.Running or rs == RunStates.Falling or rs == RunStates.Eliminated)
	local danger = 0
	if showBoss then
		local fin = GameState:GetAttribute("FinishDistance") or 1
		local mon = Catalog.Monsters and Catalog.Monsters[GameState:GetAttribute("MapTheme") or ""]
		local bossName = if mon then mon.boss else "보스"
		local gap = math.floor((player:GetAttribute("Progress") or 0) / 100 * fin - chaserD)
		if rs == RunStates.Eliminated then
			bossLabel.Text = "💀 " .. bossName .. "에게 잡혔어요 · 관전 중"
		elseif chaserD < 0 then
			bossLabel.Text = "💀 " .. bossName .. "가 깨어나고 있어요… 달려요!"
		else
			bossLabel.Text = string.format("💀 %s와의 거리 %dm", bossName, math.max(0, gap))
			danger = math.clamp(1 - (gap - 15) / 60, 0, 1)
		end
		bossLabel.BackgroundColor3 = Color3.fromRGB(60, 10, 20):Lerp(Color3.fromRGB(200, 20, 30), danger)
		bossMarker.Position = UDim2.fromScale(math.clamp(chaserD / fin, 0, 1), 0.5)
	end
	bossLabel.Visible = showBoss and not cutoffLabel.Visible
	bossMarker.Visible = showBoss and chaserD ~= nil and chaserD >= 0
	bossVignette.BackgroundTransparency = if danger > 0 and rs == RunStates.Running then 1 - danger * (0.45 + math.sin(os.clock() * 12) * 0.15) else 1

	local endsAt = GameState:GetAttribute("RoundEndsAt") or 0
	if state == States.Running and endsAt > 0 then
		local left = math.max(0, endsAt - workspace:GetServerTimeNow())
		timerLabel.Text = string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60))
	else
		timerLabel.Text = "--:--"
	end

	local myPct = player:GetAttribute("Progress") or 0
	progressFill.Size = UDim2.fromScale(myPct / 100, 1)
	local seen = {}
	for _, p in Players:GetPlayers() do
		local prs = p:GetAttribute("RunState")
		if prs and prs ~= RunStates.Lobby and p:GetAttribute("Progress") then
			seen[p] = true
			local dot = dots[p]
			if not dot then
				local me = p == player
				dot = create("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Size = if me then UDim2.fromOffset(18, 18) else UDim2.fromOffset(12, 12),
					ZIndex = if me then 4 else 3,
					Parent = progressBar,
				}, { round(), border(Color3.new(0, 0, 0), 1.5) })
				dots[p] = dot
			end
			dot.BackgroundColor3 = if p == player then COLORS.accent else teamColor(p:GetAttribute("TeamName"))
			dot.Position = UDim2.fromScale((p:GetAttribute("Progress") or 0) / 100, 0.5)
		end
	end
	for p, dot in dots do
		if not seen[p] then
			dot:Destroy()
			dots[p] = nil
		end
	end

	local rank = player:GetAttribute("Rank") or 1
	local total = GameState:GetAttribute("RunnerCount") or 1
	local teamName = player:GetAttribute("TeamName")
	local prefix = if teamName == "Red" then "[레드] " elseif teamName == "Blue" then "[블루] " else ""
	rankLabel.TextColor3 = teamColor(teamName)
	if rs == RunStates.Gate then
		rankLabel.Text = prefix .. "하늘 문 위에서 대기 중"
	elseif rs == RunStates.Falling then
		rankLabel.Text = prefix .. "낙하 중! 착지 순간 CTRL(또는 SPACE) = 순간 부스터!"
	elseif rs == RunStates.Eliminated then
		rankLabel.Text = prefix .. string.format("💀 탈락! 선두를 관전 중 · 기록 %d%%", math.floor(myPct))
	elseif rs == RunStates.Finished then
		local fr, ft = player:GetAttribute("FinishRank"), player:GetAttribute("FinishTime")
		rankLabel.Text = if fr then prefix .. string.format("완주! %d위 · %.2f초", fr, ft or 0) else prefix .. "시간 종료"
	else
		rankLabel.Text = prefix .. string.format("%d위 / %d명  ·  진행 %d%%", rank, total, math.floor(myPct))
	end
	if GameState:GetAttribute("Mode") == Modes.Team then
		teamLabel.Visible = true
		teamLabel.Text = string.format('<font color="#F0505A">레드 %d%%</font>  vs  <font color="#468CFA">블루 %d%%</font>', GameState:GetAttribute("RedProgress") or 0, GameState:GetAttribute("BlueProgress") or 0)
	else
		teamLabel.Visible = false
	end

	local kmh = player:GetAttribute("SpeedKmh") or 0
	speedLabel.Text = string.format("%d km/h", kmh)
	speedLabel.TextColor3 = if kmh >= 190 then Color3.fromRGB(255, 110, 60) elseif kmh >= 150 then COLORS.accent else COLORS.text

	local isDrifting = player:GetAttribute("Drifting") == true
	local instReady = player:GetAttribute("InstantReady") == true
	if isDrifting and rs == RunStates.Running then
		local tier = player:GetAttribute("DriftTier") or 0
		local chg = player:GetAttribute("DriftCharge") or 0
		local col = if tier >= 2 then Color3.fromRGB(210, 95, 255) elseif tier == 1 then Color3.fromRGB(255, 165, 35) else Color3.fromRGB(140, 225, 255)
		driftBox.Visible = true
		driftTitle.Text = if tier >= 2 then "🔥 SUPER DRIFT!" elseif tier == 1 then "✨ DRIFT 1단!" else "💨 DRIFT 차징..."
		driftTitle.TextColor3 = col
		driftFill.BackgroundColor3 = col
		driftFill.Size = UDim2.fromScale(math.clamp(chg / 100, 0, 1), 1)
		if driftStroke then
			driftStroke.Color = col
		end
	elseif instReady and rs == RunStates.Running then
		driftBox.Visible = true
		driftTitle.Text = "⚡ SHIFT 순간 부스트!"
		driftTitle.TextColor3 = Color3.fromRGB(120, 240, 255)
		driftFill.BackgroundColor3 = Color3.fromRGB(120, 240, 255)
		driftFill.Size = UDim2.fromScale(1, 1)
		if driftStroke then
			driftStroke.Color = Color3.fromRGB(120, 240, 255)
		end
	else
		driftBox.Visible = false
	end

	local bg = player:GetAttribute("BoosterGauge") or 0
	local bc = player:GetAttribute("BoosterCount") or 0
	boosterFill.Size = UDim2.fromScale(math.clamp(bg / 100, 0, 1), 1)
	boosterTitle.Text = if bc > 0 then string.format("부스터 %d개 — ↑ 로 사용!", bc) else "부스터 게이지 (드리프트로 충전)"
	for i, s in boosterSlots do
		local has = i <= bc
		s.TextTransparency = if has then 0 else 0.75
		s.BackgroundColor3 = if has then Color3.fromRGB(40, 120, 200) else COLORS.bg
	end
end)
