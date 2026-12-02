-- StarterPlayerScripts/RunnerSpinFx
-- 놀이공원 맵 회전 연출 (클라이언트 전용, 충돌 없는 장식만)
--   태그 RunnerSpin 인 Model 을 피벗 기준으로 회전: SpinAxis = "X"|"Y"|"Z" (모델 로컬 축), SpinSpeed = rad/s
--   SpinSwing = true 면 한 바퀴 돌지 않고 좌우로 흔들림 (바닥이 비어있는 링)

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local entries: { [Model]: { base: CFrame, axis: Vector3, speed: number, swing: boolean } } = {}

local AXES = { X = Vector3.xAxis, Y = Vector3.yAxis, Z = Vector3.zAxis }

local function add(m: Instance)
	if not m:IsA("Model") then
		return
	end
	local function setup()
		if not m.PrimaryPart then
			return false
		end
		entries[m] = {
			base = m:GetPivot(),
			axis = AXES[m:GetAttribute("SpinAxis") or "Y"] or Vector3.yAxis,
			speed = m:GetAttribute("SpinSpeed") or 0.5,
			swing = m:GetAttribute("SpinSwing") == true,
		}
		return true
	end
	if not setup() then
		task.delay(1, setup)
	end
end

for _, m in CollectionService:GetTagged("RunnerSpin") do
	add(m)
end
CollectionService:GetInstanceAddedSignal("RunnerSpin"):Connect(add)
CollectionService:GetInstanceRemovedSignal("RunnerSpin"):Connect(function(m)
	entries[m] = nil
end)

-- 맵 분위기 조명 + 테마별 날씨/환경 파티클 (로컬 전용, 경기 중에만 적용 후 로비 복귀 시 원복)
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local GameState = game:GetService("ReplicatedStorage"):WaitForChild("RunnerShared"):WaitForChild("GameState")
local player = Players.LocalPlayer
local saved = nil

local THEME_MOODS = {
	desert = { ClockTime = 15.5, Ambient = Color3.fromRGB(145, 115, 78), OutdoorAmbient = Color3.fromRGB(185, 145, 95), Brightness = 2.4, fx = { col = Color3.fromRGB(245, 210, 145), rate = 18, speed = NumberRange.new(3, 7), accel = Vector3.new(6, -1, 0), size = 0.45, tex = "rbxasset://textures/particles/smoke_main.dds" } },
	snow = { ClockTime = 11.5, Ambient = Color3.fromRGB(130, 155, 190), OutdoorAmbient = Color3.fromRGB(165, 195, 225), Brightness = 2.1, fx = { col = Color3.fromRGB(240, 248, 255), rate = 42, speed = NumberRange.new(4, 9), accel = Vector3.new(-3, -12, 0), size = 0.55, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	beach = { ClockTime = 13.5, Ambient = Color3.fromRGB(125, 165, 175), OutdoorAmbient = Color3.fromRGB(155, 200, 210), Brightness = 2.6, fx = { col = Color3.fromRGB(200, 245, 255), rate = 14, speed = NumberRange.new(2, 5), accel = Vector3.new(4, 1, 0), size = 0.4, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	jungle = { ClockTime = 10.5, Ambient = Color3.fromRGB(95, 130, 88), OutdoorAmbient = Color3.fromRGB(115, 155, 100), Brightness = 1.9, fx = { col = Color3.fromRGB(170, 255, 120), rate = 24, speed = NumberRange.new(1, 4), accel = Vector3.new(0, 2.5, 0), size = 0.5, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	neon = { ClockTime = 21.5, Ambient = Color3.fromRGB(70, 45, 115), OutdoorAmbient = Color3.fromRGB(95, 65, 155), Brightness = 1.4, fx = { col = Color3.fromRGB(0, 255, 245), rate = 26, speed = NumberRange.new(3, 8), accel = Vector3.new(0, 5, 0), size = 0.45, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	hell = { ClockTime = 18.6, Ambient = Color3.fromRGB(130, 48, 34), OutdoorAmbient = Color3.fromRGB(165, 65, 38), Brightness = 1.6, fx = { col = Color3.fromRGB(255, 125, 35), rate = 38, speed = NumberRange.new(5, 11), accel = Vector3.new(2, 9, 0), size = 0.6, tex = "rbxasset://textures/particles/fire_main.dds" } },
	factory = { ClockTime = 16.5, Ambient = Color3.fromRGB(105, 100, 95), OutdoorAmbient = Color3.fromRGB(125, 120, 115), Brightness = 1.4, fx = { col = Color3.fromRGB(255, 200, 90), rate = 18, speed = NumberRange.new(3, 8), accel = Vector3.new(0, -8, 0), size = 0.4, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	pirate = { ClockTime = 17.6, Ambient = Color3.fromRGB(130, 100, 82), OutdoorAmbient = Color3.fromRGB(170, 125, 92), Brightness = 1.9, fx = { col = Color3.fromRGB(150, 245, 220), rate = 16, speed = NumberRange.new(2, 5), accel = Vector3.new(3, 1.5, 0), size = 0.55, tex = "rbxasset://textures/particles/smoke_main.dds" } },
	space = { ClockTime = 0, Ambient = Color3.fromRGB(55, 70, 125), OutdoorAmbient = Color3.fromRGB(70, 90, 160), Brightness = 1.2, fx = { col = Color3.fromRGB(170, 205, 255), rate = 32, speed = NumberRange.new(1, 3), accel = Vector3.new(0, 0.5, 0), size = 0.55, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	candy = { ClockTime = 13.0, Ambient = Color3.fromRGB(175, 130, 165), OutdoorAmbient = Color3.fromRGB(210, 165, 195), Brightness = 2.4, fx = { col = Color3.fromRGB(255, 185, 230), rate = 26, speed = NumberRange.new(2, 5), accel = Vector3.new(0, -3, 0), size = 0.55, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
	carnival = { ClockTime = 0, Ambient = Color3.fromRGB(90, 60, 120), OutdoorAmbient = Color3.fromRGB(110, 70, 150), Brightness = 1.2, fx = { col = Color3.fromRGB(220, 110, 255), rate = 28, speed = NumberRange.new(2, 6), accel = Vector3.new(0, 2, 0), size = 0.5, tex = "rbxasset://textures/particles/sparkles_main.dds" } },
}

local weatherPart: BasePart? = nil
local function clearWeather()
	if weatherPart then
		weatherPart:Destroy()
		weatherPart = nil
	end
end
local function setupWeather(fx)
	clearWeather()
	if not fx then
		return
	end
	local p = Instance.new("Part")
	p.Name = "ThemeWeatherFX"
	p.Size = Vector3.new(80, 24, 80)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Parent = workspace.CurrentCamera
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = fx.tex
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), fx.col)
	pe.LightEmission = 0.85
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, fx.size), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(0.25, 0.2), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(1.8, 3.2)
	pe.Speed = fx.speed
	pe.Acceleration = fx.accel
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Rate = fx.rate
	pe.Parent = p
	weatherPart = p
end

local function applyMood()
	local rs = player:GetAttribute("RunState")
	local inRace = rs ~= nil and rs ~= "Lobby"
	local mood = nil
	if inRace then
		local theme = GameState:GetAttribute("MapTheme") or ""
		local base = THEME_MOODS[theme]
		if GameState:GetAttribute("MapIndoor") then
			mood = {
				ClockTime = if base then base.ClockTime else 14,
				Ambient = if base then base.Ambient:Lerp(Color3.fromRGB(65, 58, 55), 0.55) else Color3.fromRGB(70, 60, 55),
				OutdoorAmbient = if base then base.OutdoorAmbient:Lerp(Color3.fromRGB(75, 68, 60), 0.55) else Color3.fromRGB(80, 70, 60),
				Brightness = 0.75,
				fx = base and base.fx or nil,
			}
		elseif base then
			mood = base
		end
	end
	if mood and not saved then
		saved = { ClockTime = Lighting.ClockTime, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, Brightness = Lighting.Brightness }
	end
	local target = mood or saved
	if target then
		for _, k in { "ClockTime", "Ambient", "OutdoorAmbient", "Brightness" } do
			if target[k] ~= nil then
				(Lighting :: any)[k] = target[k]
			end
		end
	end
	setupWeather(if mood then mood.fx else nil)
	if not mood then
		saved = nil
	end
end
player:GetAttributeChangedSignal("RunState"):Connect(applyMood)
GameState:GetAttributeChangedSignal("MapTheme"):Connect(applyMood)
GameState:GetAttributeChangedSignal("MapIndoor"):Connect(applyMood)
applyMood()

local cam = workspace.CurrentCamera
RunService.RenderStepped:Connect(function()
	local t = workspace:GetServerTimeNow()
	local camPos = cam.CFrame.Position
	if weatherPart and weatherPart.Parent then
		weatherPart.CFrame = CFrame.new(camPos + cam.CFrame.LookVector * 36 + Vector3.new(0, 10, 0))
	end
	for m, e in entries do
		if not m.Parent then
			entries[m] = nil
		elseif (e.base.Position - camPos).Magnitude < 900 then
			local ang = if e.swing then math.sin(t * math.abs(e.speed)) * 0.9 * math.sign(e.speed) else t * e.speed
			m:PivotTo(e.base * CFrame.fromAxisAngle(e.axis, ang % (math.pi * 2)))
		end
	end
end)

-- [v5] 로비 돔(스피어) LED 애니메이션 + 경기 중에는 돔 숨기기 (트랙을 가리지 않게)
local panels: { BasePart } = {}
local function refreshPanels()
	panels = CollectionService:GetTagged("RunnerDomePanel")
end
refreshPanels()
CollectionService:GetInstanceAddedSignal("RunnerDomePanel"):Connect(refreshPanels)
CollectionService:GetInstanceRemovedSignal("RunnerDomePanel"):Connect(refreshPanels)

local domeHidden = false
local function setDomeHidden(h: boolean)
	if h == domeHidden then
		return
	end
	domeHidden = h
	for _, f in CollectionService:GetTagged("RunnerDomeHide") do
		for _, p in f:GetDescendants() do
			if p:IsA("BasePart") then
				p.LocalTransparencyModifier = if h then 1 else 0
			end
		end
	end
end

-- 화면 패턴 (눈이 편안한 차분한 톤): 파스텔 오로라 → 깊은 밤하늘 별 → 은은한 황금 링 → 잔잔한 노을, 20초마다 바뀜
local PATTERNS = {
	function(az, el, t) -- 차분한 오로라 물결
		return Color3.fromHSV((az / (2 * math.pi) + t * 0.03 + el * 0.2) % 1, 0.48, 0.22 + 0.10 * math.sin(t * 1.5 + el * 5))
	end,
	function(az, el, t) -- 깊은 밤하늘 별
		local tw = math.sin(az * 37 + el * 91 + t * 2.4) > 0.94
		return if tw then Color3.fromRGB(205, 215, 235) else Color3.fromHSV(0.66 + el * 0.06, 0.55, 0.11 + el * 0.12)
	end,
	function(az, el, t) -- 은은한 앰버 링
		local r = el / (math.pi / 2)
		local ring = math.sin(r * 16 - t * 2.2)
		return Color3.fromHSV(0.11 + 0.04 * ring, 0.55, 0.16 + 0.16 * math.max(0, ring))
	end,
	function(az, el, t) -- 잔잔한 노을
		local f = math.sin(az * 5 + t * 2.5) * 0.5 + 0.5
		return Color3.fromHSV(0.03 + 0.07 * f * (1 - el), 0.6, 0.16 + 0.16 * f)
	end,
}

local domeAcc = 0
RunService.Heartbeat:Connect(function(dt)
	local rs = player:GetAttribute("RunState")
	local inRace = rs ~= nil and rs ~= "Lobby"
	setDomeHidden(inRace)
	if inRace or #panels == 0 then
		return
	end
	domeAcc += dt
	if domeAcc < 0.06 then
		return
	end
	domeAcc = 0
	local t = workspace:GetServerTimeNow()
	local pat = PATTERNS[math.floor(t / 20) % #PATTERNS + 1]
	for _, p in panels do
		p.Color = pat(p:GetAttribute("Az") or 0, p:GetAttribute("El") or 0, t)
	end
end)
