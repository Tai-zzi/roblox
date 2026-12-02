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

-- 맵 분위기 조명 (로컨에서만, 경기 중에만): 놀이공원 = 한밤, 실내 = 어둑게. 끝나면 원래대로
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local GameState = game:GetService("ReplicatedStorage"):WaitForChild("RunnerShared"):WaitForChild("GameState")
local player = Players.LocalPlayer
local saved = nil
local function applyMood()
	local rs = player:GetAttribute("RunState")
	local inRace = rs ~= nil and rs ~= "Lobby"
	local mood = nil
	if inRace then
		if GameState:GetAttribute("MapTheme") == "carnival" then
			mood = { ClockTime = 0, Ambient = Color3.fromRGB(90, 60, 120), OutdoorAmbient = Color3.fromRGB(110, 70, 150), Brightness = 1.2 }
		elseif GameState:GetAttribute("MapIndoor") then
			mood = { ClockTime = 14, Ambient = Color3.fromRGB(70, 60, 55), OutdoorAmbient = Color3.fromRGB(80, 70, 60), Brightness = 0.6 }
		end
	end
	if mood and not saved then
		saved = { ClockTime = Lighting.ClockTime, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, Brightness = Lighting.Brightness }
	end
	local target = mood or saved
	if target then
		for k, v in target do
			(Lighting :: any)[k] = v
		end
	end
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

-- 화면 패턴: 무지개 물결 → 우주(별) → 눈동자 → 불꽃, 20초마다 바뀜
local PATTERNS = {
	function(az, el, t) -- 무지개 물결
		return Color3.fromHSV((az / (2 * math.pi) + t * 0.04 + el * 0.25) % 1, 0.75, 0.55 + 0.25 * math.sin(t * 2 + el * 6))
	end,
	function(az, el, t) -- 우주
		local tw = math.sin(az * 37 + el * 91 + t * 3) > 0.92
		return if tw then Color3.new(1, 1, 1) else Color3.fromHSV(0.68 + el * 0.08, 0.8, 0.18 + el * 0.25)
	end,
	function(az, el, t) -- 눈동자 (미소)
		local r = el / (math.pi / 2)
		local ring = math.sin(r * 18 - t * 3)
		return Color3.fromHSV(0.12 + 0.05 * ring, 0.85, 0.35 + 0.5 * math.max(0, ring))
	end,
	function(az, el, t) -- 불꽃
		local f = math.sin(az * 6 + t * 4) * 0.5 + 0.5
		return Color3.fromHSV(0.02 + 0.08 * f * (1 - el), 0.9, 0.4 + 0.45 * f)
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
