-- StarterPlayer/StarterPlayerScripts/RunnerController
-- 러너 조작 전부 (클라이언트):
--   자동 전진 / 2단 점프(덤블링) / 시작 부스트(착지 순간 SPACE)
--   [조작] ←→ 좌우 · SPACE 점프(×2 덤블링) · CTRL+←→ 드리프트(성공하면 미니 부스트 + 게이지)
--          SHIFT = 드리프트 중/직후 또는 2단 점프 공중에서만 부스트 (평소엔 아무 일 없음)
--          ↑ 부스터 사용 · ↓ 슬라이딩 · X 아이템 · Z 분노 · (로비) C 앉기
--   굽은 트랙: GameState.TrackTurns → TrackMath, 내 위치의 진행 방향으로 자동 전진 / 내리막 빙판 맵은 관성+가속
--   점프 패드 / 아이템 사용(E, 아이템전) / 방패 / 2단 점프 공중제비 이펙트
--   피격 넘어짐 / 밟기 / 빠른 발판 / 움직이는 장애물 애니메이션 / 추적 카메라(FOV)
-- HUD용 값은 LocalPlayer의 로컬 속성으로 내보냄: Stamina, Fury, SpeedFX, Banner/BannerAt, FuryActiveUntil

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local Remotes = Shared:WaitForChild("Remotes")
local GameState = Shared:WaitForChild("GameState")
local States, RunStates, Tags = Config.States, Config.RunStates, Config.Tags

-- 좌우 입력: 키보드/게임패드는 직접 읽고, 터치는 기본 조작이 만든 MoveDirection을 참고
-- (새 PlayerModule 구조와 무관하게 동작)
-- [v5] 키 상태를 이벤트로도 추적 (IsKeyDown 이 놓치는 환경 대비). A/D 도 보조로 허용
local heldKeys: { [Enum.KeyCode]: boolean } = {}
UserInputService.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Keyboard then
		heldKeys[input.KeyCode] = true
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Keyboard then
		heldKeys[input.KeyCode] = nil
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(heldKeys)
end)
local function keyHeld(k: Enum.KeyCode): boolean
	return heldKeys[k] == true or UserInputService:IsKeyDown(k)
end

local function lateralInput(hum: Humanoid): number
	local x = 0
	-- 경기 중 좌우는 방향키(←→)로 조작 (A/D 보조)
	if UserInputService:GetFocusedTextBox() == nil then
		if keyHeld(Enum.KeyCode.Right) or keyHeld(Enum.KeyCode.D) then
			x += 1
		end
		if keyHeld(Enum.KeyCode.Left) or keyHeld(Enum.KeyCode.A) then
			x -= 1
		end
	end
	if x == 0 then
		for _, input in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
			if input.KeyCode == Enum.KeyCode.Thumbstick1 and math.abs(input.Position.X) > 0.2 then
				x = input.Position.X
			end
		end
	end
	if x == 0 and UserInputService.TouchEnabled then
		x = hum.MoveDirection:Dot(workspace.CurrentCamera.CFrame.RightVector)
	end
	return math.clamp(x, -1, 1)
end

-- 협업자 이동 모듈(ReplicatedStorage.Movement: DoubleJump/Dash/CrouchSlide)이 있으면
-- 로비에서는 그쪽이 담당하고, 경기 중에는 서버가 MovementDisabled=true 로 꺼서 이 스크립트가 담당
local function collaboratorMovementActive(): boolean
	return ReplicatedStorage:FindFirstChild("Movement") ~= nil and player:GetAttribute("MovementDisabled") ~= true
end

local FORWARD, RIGHT, UP = Config.TRACK_FORWARD, Config.TRACK_RIGHT, Vector3.yAxis
local HttpService = game:GetService("HttpService")

-- 굽은 트랙: 서버가 보낸 중심선(TrackTurns)으로 TrackMath 설정 → 내 위치의 진행/오른쪽 방향을 매 프레임 갱신
local function syncTrack()
	local ok, turns = pcall(function()
		return HttpService:JSONDecode(GameState:GetAttribute("TrackTurns") or "[]")
	end)
	Config.TrackMath.set(if ok then turns else {}, Config.TRACK_ORIGIN)
end
GameState:GetAttributeChangedSignal("TrackTurns"):Connect(syncTrack)
syncTrack()

local function axesAt(pos: Vector3, key: any?): (Vector3, Vector3)
	local d = Config.distanceOf(pos, key)
	return Config.trackAxes(d + 3)
end

local function updateAxes()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp then
		FORWARD, RIGHT = axesAt((hrp :: BasePart).Position, "me")
	end
end

local function downhillMap(): boolean
	return GameState:GetAttribute("MapStyle") == "Downhill"
end

---------------------------------------------------------------- state

local runState = player:GetAttribute("RunState") or RunStates.Lobby
local stamina = Config.STAMINA_MAX
local fury = 0
local furyUntil = 0
local sprintHeld, sprinting = false, false
local boosts: { { speed: number, t: number } } = {}
local stunUntil, invulnUntil = 0, 0
local sliding, slideUntil, slideReadyAt = false, 0, 0
local rootMotor: Motor6D?, rootC0: CFrame? = nil, nil
local airJumpUsed = false
local lastJumpRequest, lastJumpPress, lastDashPress = 0, -10, -10
local leftGroundAt, landedAt = 0, -10
local awaitingStart, startPending = false, false
local landingDashUntil = 0
local wasOnBoost = false
local stompReadyAt = 0
local shakeAmp = 0
local lastLaunch = -10 -- 의도한 상승(점프/패드/밟기) 시각: 계단 튕김 방지용
local ctrlHeld, ctrlPressedAt = false, -10
local drifting, driftDir, driftStart, driftLat, driftAir = false, 1, 0, 0, 0
local driftFx: Attachment? = nil
local slowUntil = 0
local boostGauge, boosterCount, instantUntil, lastShiftPress = 0, 0, 0, -10
local pushVel = Vector3.zero -- [v5] 펫에게 밀린 옆 방향 속도 (점점 줄어듦)
local cornerTurn = 0 -- [v5] 앞쪽 커브 방향/세기 (+ = 우회전)
local iceLat, slopeBonus = 0, 0
local airBoostReady = false -- 2단 점프 후 착지 전까지 SHIFT = 공중 부스트
local iceFwd = 0 -- 빙판 전진 속도(관성)
local ctrlCas, ctrlKey, shiftKeyWas = false, false, false
local FLIP_TIME = 0.62
local TIER_COLORS = { [0] = Color3.fromRGB(230, 240, 255), [1] = Color3.fromRGB(255, 170, 40), [2] = Color3.fromRGB(200, 90, 255) }

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local hazardParams = OverlapParams.new()
hazardParams.FilterType = Enum.RaycastFilterType.Include

local function getCharacter()
	local char = player.Character
	if not char then
		return nil, nil, nil
	end
	return char, char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function now()
	return os.clock()
end

-- [v5] 분노(Z) 스킬 삭제: 게이지가 더 이상 차지 않음 (Z 키는 아이템 사용)
local function addFury(_amount: number) end

local function banner(text: string)
	player:SetAttribute("Banner", text)
	player:SetAttribute("BannerAt", now())
end

---------------------------------------------------------------- sounds & fx

local sounds: { [string]: Sound } = {}
for name, id in Config.Sounds do
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.Volume = 0.7
	s.Parent = script
	sounds[name] = s
end
local function play(name: string)
	local s = sounds[name]
	if s then
		SoundService:PlayLocalSound(s)
	end
end

-- [v5] 점프 목소리: 캐릭터 몸에서 나는 3D 소리 (매번 음높이를 살짝 바꿈)
local lastVoice = 0
local function voice(kind: string, char: Model?)
	char = char or player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local id = Config.VoiceSounds and Config.VoiceSounds[kind]
	if not (hrp and id) then
		return
	end
	if char == player.Character then
		if os.clock() - lastVoice < 0.18 then
			return
		end
		lastVoice = os.clock()
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = Config.VOICE_VOLUME or 0.8
	s.PlaybackSpeed = 0.95 + math.random() * 0.15
	s.RollOffMaxDistance = 80
	s.Parent = hrp
	s:Play()
	Debris:AddItem(s, 3)
end

-- 로컬 전용 이펙트 (카메라 아래에 두면 나만 보임)
local function ringBurst(pos: Vector3, color: Color3, size: number, duration: number)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(0.2, 2, 2)
	p.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = 0.15
	p.Parent = camera
	TweenService:Create(p, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.2, size, size), Transparency = 1 }):Play()
	Debris:AddItem(p, duration + 0.1)
end

local function particleBurst(pos: Vector3, color: Color3, count: number, texture: string, speed: number, size: number)
	local p = Instance.new("Part")
	p.Size = Vector3.one * 0.2
	p.CFrame = CFrame.new(pos)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Parent = camera
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = texture
	pe.Color = ColorSequence.new(color)
	pe.Size = NumberSequence.new(size, size * 2)
	pe.Transparency = NumberSequence.new(0.2, 1)
	pe.Lifetime = NumberRange.new(0.4, 0.8)
	pe.Speed = NumberRange.new(speed * 0.5, speed)
	pe.SpreadAngle = Vector2.new(180, 30)
	pe.Acceleration = Vector3.new(0, -10, 0)
	pe.Rate = 0
	pe.Parent = p
	pe:Emit(count)
	Debris:AddItem(p, 1.5)
end

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function feetPos(): Vector3?
	local _, hum, hrp = getCharacter()
	if not (hum and hrp) then
		return nil
	end
	return hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2 - 0.1, 0)
end

local function shake(amount: number)
	shakeAmp = math.max(shakeAmp, amount)
end

---------------------------------------------------------------- speed

local function addBoost(speed: number, duration: number)
	table.insert(boosts, { speed = speed, t = now() + duration })
end

local function pushForward(speed: number)
	local _, _, hrp = getCharacter()
	if hrp then
		local v = hrp.AssemblyLinearVelocity
		local flat = FORWARD * speed
		hrp.AssemblyLinearVelocity = Vector3.new(flat.X, v.Y, flat.Z)
	end
end

local function grantStartBoost()
	startPending = false
	addBoost(Config.START_BOOST_SPEED, Config.START_BOOST_DURATION)
	pushForward(Config.START_BOOST_SPEED)
	addFury(Config.FURY_START_BOOST)
	play("StartBoost")
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(255, 210, 60), 22, 0.5)
		particleBurst(f + UP, Color3.fromRGB(255, 230, 120), 40, SPARKLE, 18, 0.8)
	end
	banner("START BOOST!")
end

local function landingDash()
	landingDashUntil = 0
	addBoost(Config.LANDING_DASH_SPEED, Config.LANDING_DASH_DURATION)
	pushForward(Config.LANDING_DASH_SPEED)
	addFury(Config.FURY_LANDING_DASH)
	play("Boost")
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(120, 230, 255), 14, 0.35)
	end
	banner("착지 대시!")
end

---------------------------------------------------------------- double-jump flip (공중제비)

-- 덤블링: 몸통 앞구르기 360° + 무릎·팔을 모으는 웅크림 자세 → 펼치며 착지 자세
-- 다른 플레이어 화면에도 보이도록 Remotes.Tumble 로 알림 → 각 클라이언트가 같은 연출 재생
local tumbles: { [Model]: { t0: number, motors: { any } } } = {}

local function restoreTumble(char: Model)
	local tb = tumbles[char]
	if tb then
		for _, e in tb.motors do
			if e.m.Parent then
				e.m.C0 = e.c0
			end
		end
		tumbles[char] = nil
	end
end

local function cancelFlip()
	local c = player.Character
	if c then
		restoreTumble(c)
	end
end

local function playTumble(char: Model?)
	if not char then
		return
	end
	restoreTumble(char)
	local list = {}
	local function add(partName: string, motorName: string, kind: string)
		-- (R6/R15 모두 지원)
		local p = char:FindFirstChild(partName)
		local m = p and p:FindFirstChild(motorName)
		if m and m:IsA("Motor6D") then
			table.insert(list, { m = m, c0 = m.C0, kind = kind })
		end
	end
	add("LowerTorso", "Root", "root")
	if #list == 0 then
		add("HumanoidRootPart", "RootJoint", "root")
	end
	add("LeftUpperLeg", "LeftHip", "hip")
	add("RightUpperLeg", "RightHip", "hip")
	add("LeftLowerLeg", "LeftKnee", "knee")
	add("RightLowerLeg", "RightKnee", "knee")
	add("LeftUpperArm", "LeftShoulder", "arm")
	add("RightUpperArm", "RightShoulder", "arm")
	add("LeftLowerArm", "LeftElbow", "elbow")
	add("RightLowerArm", "RightElbow", "elbow")
	-- R6
	add("Torso", "Left Hip", "hip6")
	add("Torso", "Right Hip", "hip6")
	add("Torso", "Left Shoulder", "arm6")
	add("Torso", "Right Shoulder", "arm6")
	-- [v5] 상점에서 산 이단점프 모션 (주인 플레이어의 S_jump)
	local owner = Players:GetPlayerFromCharacter(char)
	local item = owner and ShopCatalog.ById[owner:GetAttribute("S_jump") or ""]
	tumbles[char] = { t0 = now(), motors = list, motion = item and item.motion or "flip" }
end

-- 모션별 몸통 회전 (e = 0~1)
local TUMBLE_ROT = {
	flip = function(e)
		return CFrame.Angles(-e * 2 * math.pi, 0, math.sin(e * math.pi) * 0.25)
	end,
	spin = function(e)
		return CFrame.Angles(math.sin(e * math.pi) * 0.3, e * 2 * math.pi, 0)
	end,
	twist = function(e)
		return CFrame.Angles(0, 0, e * 2 * math.pi)
	end,
	double = function(e)
		return CFrame.Angles(-e * 4 * math.pi, 0, 0)
	end,
	cork = function(e)
		return CFrame.Angles(-e * 2 * math.pi, e * 2 * math.pi, 0)
	end,
	triple = function(e)
		return CFrame.Angles(-e * 6 * math.pi, 0, math.sin(e * math.pi) * 0.4)
	end,
}

RunService.RenderStepped:Connect(function()
	for char, tb in tumbles do
		local a = (now() - tb.t0) / FLIP_TIME
		if a >= 1 or not char.Parent then
			restoreTumble(char)
		else
			-- 덤블링(앞공중돌기): 팔 뻗기 → 웅크리며 360° 회전 → 팔다리 펼치며 착지 자세
			local e = if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 / 2 -- ease in-out
			local tuck = math.clamp(math.sin(math.pi * math.clamp((a - 0.08) / 0.8, 0, 1)), 0, 1)
			local reach = math.clamp(1 - a * 5, 0, 1) -- 시작할 때 팔을 위로 뻗음
			for _, m in tb.motors do
				if m.m.Parent then
					if m.kind == "root" then
						-- 허리(몸 중심)를 축으로 한 바퀴 + 살짝 비틀기
						m.m.C0 = m.c0 * CFrame.new(0, 0.3, 0) * (TUMBLE_ROT[tb.motion] or TUMBLE_ROT.flip)(e) * CFrame.new(0, -0.3, 0)
					elseif m.kind == "hip" then
						m.m.C0 = m.c0 * CFrame.Angles(tuck * 1.9, 0, 0)
					elseif m.kind == "knee" then
						m.m.C0 = m.c0 * CFrame.Angles(-tuck * 2.3, 0, 0)
					elseif m.kind == "elbow" then
						m.m.C0 = m.c0 * CFrame.Angles(tuck * 1.2, 0, 0)
					elseif m.kind == "hip6" then
						m.m.C0 = m.c0 * CFrame.Angles(0, 0, (if m.m.Name == "Left Hip" then -1 else 1) * tuck * 1.6)
					elseif m.kind == "arm6" then
						m.m.C0 = m.c0 * CFrame.Angles(0, 0, (if m.m.Name == "Left Shoulder" then -1 else 1) * (tuck * 1.3 + reach * 2.6))
					else
						m.m.C0 = m.c0 * CFrame.Angles(tuck * 1.4 + reach * 2.8, 0, 0)
					end
				end
			end
		end
	end
end)

Remotes:WaitForChild("Tumble").OnClientEvent:Connect(function(who)
	if typeof(who) == "Instance" and who:IsA("Player") and who ~= player then
		playTumble(who.Character)
		voice("DoubleJump", who.Character)
	end
end)

-- 잠깐 따라다니는 빛 꼬리 (내 화면 전용)
local function trailBurst(hrp: BasePart, color: Color3, duration: number)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.2, 0)
	a0.Parent = hrp
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.6, 0)
	a1.Parent = hrp
	local tr = Instance.new("Trail")
	tr.Attachment0, tr.Attachment1 = a0, a1
	tr.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	tr.Transparency = NumberSequence.new(0.2, 1)
	tr.LightEmission = 1
	tr.Lifetime = 0.35
	tr.FaceCamera = true
	tr.Parent = hrp
	task.delay(duration, function()
		tr.Enabled = false
	end)
	Debris:AddItem(tr, duration + 0.5)
	Debris:AddItem(a0, duration + 0.5)
	Debris:AddItem(a1, duration + 0.5)
end

---------------------------------------------------------------- slide / sit

-- 슬라이딩 중: HumanoidRootPart 만 바닥과 충돌(바와는 통과), 나머지 몸은 아무와도 안 부딪혀
-- (몸을 뒤로 눕히는 연출이 바닥과 겹쳐 핀링되는 문제 방지)
local function setSlideCollision(char: Model, enabled: boolean)
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			if not enabled then
				d.CollisionGroup = "Default"
			elseif d.Name == "HumanoidRootPart" then
				d.CollisionGroup = Config.CollisionGroups.Sliding
			else
				d.CollisionGroup = Config.CollisionGroups.Ghost
			end
		end
	end
end

local function isUnderSlideBar(char: Model, hrp: BasePart): boolean
	rayParams.FilterDescendantsInstances = { char }
	local r = workspace:Raycast(hrp.Position, Vector3.new(0, 4, 0), rayParams)
	return r ~= nil and CollectionService:HasTag(r.Instance, Tags.SlideBar)
end

local function endSlide()
	if not sliding then
		return
	end
	sliding = false
	slideReadyAt = now() + Config.SLIDE_COOLDOWN
	local char = player.Character
	if char then
		setSlideCollision(char, false)
	end
	if rootMotor and rootC0 and rootMotor.Parent then
		TweenService:Create(rootMotor, TweenInfo.new(0.15), { C0 = rootC0 }):Play()
	end
	rootMotor, rootC0 = nil, nil
end

local function startSlide()
	local char, hum = getCharacter()
	if not (char and hum) or sliding or drifting or now() < slideReadyAt or now() < stunUntil then
		return
	end
	cancelFlip()
	sliding = true
	slideUntil = now() + Config.SLIDE_DURATION
	setSlideCollision(char, true)
	local lowerTorso = char:FindFirstChild("LowerTorso")
	local motor = lowerTorso and lowerTorso:FindFirstChild("Root")
	if motor and motor:IsA("Motor6D") then
		rootMotor = motor
		rootC0 = motor.C0
		TweenService:Create(motor, TweenInfo.new(0.12), { C0 = motor.C0 * CFrame.new(0, -0.9, 0) * CFrame.Angles(math.rad(65), 0, 0) }):Play()
	end
	local f = feetPos()
	if f then
		particleBurst(f, Color3.fromRGB(230, 200, 150), 10, SMOKE, 6, 1)
	end
end

---------------------------------------------------------------- drift (Ctrl + 방향) / 부스터 게이지 / 순간 부스트

local function addGauge(amount: number)
	boostGauge += amount
	while boostGauge >= 100 do
		if boosterCount < Config.BOOSTER_MAX then
			boosterCount += 1
			boostGauge -= 100
			play("Boost")
			banner("🔥 부스터 충전! (↑ 사용)")
		else
			boostGauge = 100
			break
		end
	end
end

local function instantBoost()
	instantUntil = 0
	addBoost(Config.INSTANT_BOOST_SPEED, Config.INSTANT_BOOST_TIME)
	pushForward(Config.INSTANT_BOOST_SPEED)
	addGauge(Config.INSTANT_GAUGE)
	addFury(4)
	play("Boost")
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(120, 230, 255), 14, 0.3)
		particleBurst(f + UP, Color3.fromRGB(160, 240, 255), 20, SPARKLE, 14, 0.6)
	end
	banner("⚡ 순간 부스트!")
end

local function useBooster()
	if boosterCount <= 0 or now() < stunUntil then
		return
	end
	boosterCount -= 1
	addBoost(Config.BOOSTER_SPEED, Config.BOOSTER_TIME)
	pushForward(Config.BOOSTER_SPEED)
	play("StartBoost")
	local _, _, hrp = getCharacter()
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(255, 140, 40), 18, 0.4)
	end
	shake(0.5)
	banner("🚀 부스터!")
	if hrp then
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 1.2, 0)
		a0.Parent = hrp
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -1.6, 0)
		a1.Parent = hrp
		local tr = Instance.new("Trail")
		tr.Attachment0, tr.Attachment1 = a0, a1
		tr.Color = ColorSequence.new(Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 80, 20))
		tr.LightEmission = 1
		tr.Lifetime = 0.35
		tr.Parent = hrp
		Debris:AddItem(tr, Config.BOOSTER_TIME)
		Debris:AddItem(a0, Config.BOOSTER_TIME)
		Debris:AddItem(a1, Config.BOOSTER_TIME)
	end
end

-- 2단 점프 공중에서 SHIFT: 공중 부스트 (점프 한 번에 1회)
local function airBoost()
	airBoostReady = false
	local _, _, hrp = getCharacter()
	addBoost(Config.AIR_BOOST_SPEED, Config.AIR_BOOST_TIME)
	pushForward(Config.AIR_BOOST_SPEED)
	if hrp then
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y, 8), v.Z)
		lastLaunch = now()
		trailBurst(hrp, Color3.fromRGB(120, 230, 255), Config.AIR_BOOST_TIME)
		ringBurst(hrp.Position, Color3.fromRGB(150, 235, 255), 12, 0.3)
	end
	addGauge(Config.INSTANT_GAUGE)
	play("Boost")
	shake(0.4)
	banner("💨 공중 부스트!")
end

-- 드리프트 성공 보상: CTRL 을 떼는 순간 단계별 미니 부스트가 바로 나감
local function driftMiniBoost(tier: number)
	local speed = if tier >= 2 then Config.DRIFT_BOOST2 elseif tier == 1 then Config.DRIFT_BOOST1 else Config.DRIFT_BOOST0
	local dur = if tier >= 2 then 1.1 elseif tier == 1 then 0.8 else 0.55
	addBoost(speed, dur)
	pushForward(speed)
	play("Boost")
	local f = feetPos()
	if f then
		ringBurst(f, TIER_COLORS[tier], 10 + tier * 3, 0.3)
	end
	local _, _, hrp = getCharacter()
	if hrp and tier >= 1 then
		trailBurst(hrp, TIER_COLORS[tier], dur)
	end
	banner(if tier >= 2 then "🔥 슈퍼 드리프트 부스트!" elseif tier == 1 then "✨ 드리프트 부스트!" else "드리프트 성공!")
end

local function driftTier(t: number): number
	local c = t - driftStart
	return if c >= Config.DRIFT_TIER2 then 2 elseif c >= Config.DRIFT_TIER1 then 1 else 0
end

local function startDrift(dir: number)
	local char, hum, hrp = getCharacter()
	if not (char and hum and hrp) or drifting or sliding or now() < stunUntil then
		return
	end
	if hum.FloorMaterial == Enum.Material.Air then
		return
	end
	cancelFlip()
	drifting = true
	driftDir = dir
	driftStart = now()
	driftAir = 0
	-- [v5] 드리프트 시작 = 옆으로 확 꺾임 (킥)
	driftLat = hrp.AssemblyLinearVelocity:Dot(RIGHT) + dir * Config.DRIFT_KICK
	local lowerTorso = char:FindFirstChild("LowerTorso")
	local motor = lowerTorso and lowerTorso:FindFirstChild("Root")
	if motor and motor:IsA("Motor6D") then
		rootMotor = motor
		rootC0 = motor.C0
		TweenService:Create(motor, TweenInfo.new(0.12), { C0 = motor.C0 * CFrame.new(0, -0.5, 0) * CFrame.Angles(0, -dir * math.rad(35), dir * math.rad(-18)) }):Play()
	end
	local att = Instance.new("Attachment")
	att.Name = "DriftSparks"
	att.Position = Vector3.new(0, -(hum.HipHeight + hrp.Size.Y / 2) + 0.3, 0.8)
	att.Parent = hrp
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "Sparks"
	pe.Texture = SPARKLE
	pe.LightEmission = 1
	pe.Color = ColorSequence.new(TIER_COLORS[0])
	pe.Size = NumberSequence.new(0.55, 0)
	pe.Lifetime = NumberRange.new(0.2, 0.4)
	pe.Speed = NumberRange.new(8, 14)
	pe.SpreadAngle = Vector2.new(45, 45)
	pe.EmissionDirection = Enum.NormalId.Back
	pe.Acceleration = Vector3.new(0, -30, 0)
	pe.Rate = 70
	pe.Parent = att
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = SMOKE
	dust.Color = ColorSequence.new(Color3.fromRGB(230, 220, 200))
	dust.Size = NumberSequence.new(0.8, 2.4)
	dust.Transparency = NumberSequence.new(0.4, 1)
	dust.Lifetime = NumberRange.new(0.4, 0.7)
	dust.Speed = NumberRange.new(2, 4)
	dust.EmissionDirection = Enum.NormalId.Back
	dust.Rate = 24
	dust.Parent = att
	driftFx = att
end

local function endDrift(release: boolean)
	if not drifting then
		return
	end
	drifting = false
	local t = now()
	local tier = driftTier(t)
	if rootMotor and rootC0 and rootMotor.Parent then
		TweenService:Create(rootMotor, TweenInfo.new(0.15), { C0 = rootC0 }):Play()
	end
	rootMotor, rootC0 = nil, nil
	if driftFx then
		driftFx:Destroy()
		driftFx = nil
	end
	-- 드리프트 성공(DRIFT_SUCCESS 초 이상) → 즉시 미니 부스트. 직후 SHIFT 를 누르면 순간 부스트로 더 강하게
	if release and t - driftStart >= Config.DRIFT_SUCCESS and runState == RunStates.Running and t >= stunUntil then
		driftMiniBoost(tier)
		if t - lastShiftPress <= 0.2 then
			instantBoost()
		else
			instantUntil = t + Config.INSTANT_BOOST_WINDOW
		end
	end
end

---------------------------------------------------------------- jump pad

local function launchPad(pad: Instance, hum: Humanoid, hrp: BasePart)
	lastLaunch = now()
	local rise = pad:GetAttribute("Rise") or 24
	local vy = math.sqrt(2 * workspace.Gravity * (rise + Config.JUMP_PAD_EXTRA))
	endSlide()
	endDrift(false)
	airJumpUsed = false
	hum:ChangeState(Enum.HumanoidStateType.Freefall)
	local v = hrp.AssemblyLinearVelocity
	hrp.AssemblyLinearVelocity = Vector3.new(v.X, vy, v.Z)
	addBoost(math.max(Config.RUN_SPEED + 10, 40), 1.4)
	play("StartBoost")
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(255, 90, 200), 16, 0.45)
		particleBurst(f, Color3.fromRGB(255, 160, 230), 30, SPARKLE, 20, 0.8)
	end
	trailBurst(hrp, Color3.fromRGB(255, 90, 200), 0.8)
	shake(0.6)
	banner("점프 패드!")
end

local function toggleSit()
	local _, hum = getCharacter()
	if hum and hum.Health > 0 then
		hum.Sit = not hum.Sit
	end
end

---------------------------------------------------------------- stumble (피격/밟힘)

local function stumble(knockback: boolean, reason: string)
	local t = now()
	if t < invulnUntil or furyUntil > t then
		return
	end
	local _, hum, hrp = getCharacter()
	if not (hum and hrp) then
		return
	end
	endSlide()
	endDrift(false)
	cancelFlip()
	lastLaunch = t
	stunUntil = t + Config.STUMBLE_TIME
	invulnUntil = t + Config.STUMBLE_TIME + 0.8
	table.clear(boosts)
	sprinting = false
	if knockback then
		hrp.AssemblyLinearVelocity = -FORWARD * Config.KNOCKBACK_FORCE * 0.6 + UP * 38
		play("Slam")
	else
		hrp.AssemblyLinearVelocity = Vector3.new(0, -20, 0)
	end
	hum:ChangeState(Enum.HumanoidStateType.FallingDown)
	task.delay(Config.STUMBLE_TIME, function()
		if hum.Parent and hum.Health > 0 then
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end)
	addFury(Config.FURY_HIT)
	shake(1.2)
	banner(reason)
end

Remotes:WaitForChild("Stumble").OnClientEvent:Connect(function(byName, reason)
	if runState == RunStates.Running then
		stumble(false, if typeof(reason) == "string" then reason else ("꽈당! " .. tostring(byName) .. "에게 밟혔어요"))
	end
end)

---------------------------------------------------------------- fury

local function activateFury()
	if fury < 100 or furyUntil > now() or runState ~= RunStates.Running then
		return
	end
	fury = 0
	furyUntil = now() + Config.FURY_DURATION
	player:SetAttribute("FuryActiveUntil", furyUntil)
	Remotes:WaitForChild("Fury"):FireServer()
	stunUntil = 0
	addBoost(Config.FURY_SPEED, Config.FURY_DURATION)
	play("StartBoost")
	local f = feetPos()
	if f then
		ringBurst(f, Color3.fromRGB(255, 120, 30), 30, 0.6)
		particleBurst(f + UP * 2, Color3.fromRGB(255, 160, 40), 50, SPARKLE, 22, 1)
	end
	shake(0.8)
	banner("분노 폭발!!")
end

---------------------------------------------------------------- jump / dash input

local function doubleJump()
	local _, hum, hrp = getCharacter()
	if not (hum and hrp) then
		return
	end
	airJumpUsed = true
	lastLaunch = now()
	endSlide()
	endDrift(false)
	local v = hrp.AssemblyLinearVelocity
	hrp.AssemblyLinearVelocity = Vector3.new(v.X, Config.DOUBLE_JUMP_VELOCITY, v.Z)
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	play("DoubleJump")
	voice("DoubleJump")
	airBoostReady = runState == RunStates.Running -- 착지 전까지 SHIFT = 공중 부스트
	-- 이펙트: 덤블링(공중제비) + 격파 링 2개 + 깃털 반짝이 + 빛 꼬리
	playTumble(player.Character)
	Remotes:WaitForChild("Tumble"):FireServer()
	local f = feetPos()
	if f then
		ringBurst(f, Color3.new(1, 1, 1), 11, 0.3)
		task.delay(0.08, function()
			ringBurst(f - UP * 0.6, Color3.fromRGB(140, 220, 255), 16, 0.4)
		end)
		particleBurst(f, Color3.fromRGB(200, 240, 255), 22, SPARKLE, 10, 0.6)
		particleBurst(f, Color3.new(1, 1, 1), 10, SMOKE, 6, 0.9)
	end
	trailBurst(hrp, Color3.fromRGB(120, 210, 255), 0.45)
end

-- [v5] 즉시 점프: Humanoid 의 Landed 대기 없이 바로 뛰어오름
local jumpBufferUntil = 0
local lastForceJump = -10
local function forceJump(hum: Humanoid)
	local _, _, hrp = getCharacter()
	if not hrp or now() - lastForceJump < 0.12 then
		return
	end
	lastForceJump = now()
	lastLaunch = now()
	local vy = if hum.UseJumpPower then hum.JumpPower else math.sqrt(2 * workspace.Gravity * hum.JumpHeight)
	hum.Jump = true
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	local v = hrp.AssemblyLinearVelocity
	hrp.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y, vy), v.Z)
	airJumpUsed = false
	leftGroundAt = now()
end

local function onJumpPressed()
	local t = now()
	local _, hum = getCharacter()
	if not hum or hum.Health <= 0 or t < stunUntil then
		return
	end
	if runState == RunStates.Gate then
		return
	end
	if runState == RunStates.Falling and awaitingStart then
		-- 낙하 중: 점프 이펙트 + 소리 (실제 점프는 없음), 착지 타이밍 판정용 기록
		lastJumpPress = t
		play("Jump")
		local f = feetPos()
		if f then
			ringBurst(f, Color3.fromRGB(255, 240, 180), 7, 0.3)
			particleBurst(f, Color3.fromRGB(255, 240, 180), 10, SPARKLE, 6, 0.5)
		end
		return
	end
	lastJumpPress = t
	if startPending and t - landedAt <= Config.START_BOOST_WINDOW then
		grantStartBoost()
	end
	if hum.Sit then
		return -- 앉아 있으면 기본 동작(일어서기)
	end
	local airborne = hum.FloorMaterial == Enum.Material.Air
	if runState ~= RunStates.Running and collaboratorMovementActive() then
		-- 로비: 점프 힘은 협업자 DoubleJump 모듈이 처리, 덤블링 모션/이펙트만 여기서 재생
		if airborne and not airJumpUsed and t - leftGroundAt > 0.12 then
			airJumpUsed = true
			voice("DoubleJump")
			playTumble(player.Character)
			Remotes:WaitForChild("Tumble"):FireServer()
		end
		return
	end
	if not airborne then
		-- [v5] 땅에 있으면 바로 점프 (착지 직후 Humanoid 자체 점프 지연 우회)
		forceJump(hum)
	elseif t - landedAt < 0.12 then
		forceJump(hum) -- 코요테 타임: 방금 땅에 닿았다면 점프로 인정
	elseif not airJumpUsed and t - leftGroundAt > 0.12 then
		doubleJump()
	else
		jumpBufferUntil = t + 0.22 -- 착지 직전에 누른 점프는 기억했다가 착지 즉시 점프
	end
end

UserInputService.JumpRequest:Connect(function()
	local t = now()
	local fresh = t - lastJumpRequest > 0.15 -- 꾹 누르고 있을 때 연속 발생 방지
	lastJumpRequest = t
	lastLaunch = t -- 점프 의도 (튕김 방지 제한에서 제외)
	if fresh then
		-- 땅에서 뛸 때 목소리 (2단 점프는 doubleJump 에서)
		local _, hum = getCharacter()
		if hum and hum.Health > 0 and not hum.Sit and (hum.FloorMaterial ~= Enum.Material.Air or now() - landedAt < 0.12) and runState ~= RunStates.Gate and runState ~= RunStates.Falling and t >= stunUntil then
			voice("Jump")
		end
		onJumpPressed()
	end
end)

-- SHIFT: 드리프트 중(또는 드리프트 직후) / 2단 점프 공중에서만 부스트. 그 외에는 아무 일 없음
local function onDashPressed()
	local t = now()
	lastDashPress = t
	lastShiftPress = t
	if runState ~= RunStates.Running or t < stunUntil then
		return
	end
	if drifting then
		if t - driftStart >= Config.DRIFT_SUCCESS then
			endDrift(true) -- 드리프트 성공 보상 + 순간 부스트 (lastShiftPress 가 방금이라 바로 발동)
		else
			endDrift(false)
			instantBoost()
		end
		return
	end
	if t <= instantUntil then
		instantBoost()
		return
	end
	if airBoostReady then
		airBoost()
	end
end

---------------------------------------------------------------- landing

local function onLanded()
	local t = now()
	local airTime = t - leftGroundAt
	landedAt = t
	airJumpUsed = false
	airBoostReady = false
	-- [v5] 착지 직전에 누른 점프 → 착지하자마자 점프
	if t <= jumpBufferUntil and runState == RunStates.Running and not awaitingStart then
		jumpBufferUntil = 0
		local _, hum = getCharacter()
		if hum and t >= stunUntil then
			task.defer(forceJump, hum)
		end
	end
	if awaitingStart then
		-- 출발선 착지: 카메라 흔들림 + 먼지/바람
		awaitingStart = false
		shake(1.6)
		local f = feetPos()
		if f then
			ringBurst(f, Color3.fromRGB(240, 215, 165), 18, 0.45)
			particleBurst(f + UP * 0.5, Color3.fromRGB(225, 195, 145), 30, SMOKE, 16, 1.6)
		end
		play("Slam")
		if t - lastJumpPress <= Config.START_BOOST_WINDOW then
			grantStartBoost()
		else
			startPending = true
			task.delay(Config.START_BOOST_WINDOW, function()
				startPending = false
			end)
		end
		return
	end
	local _ = airTime -- (착지 대시는 SHIFT 규칙 변경으로 제거)
end

local function hookHumanoid(char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end
	hum.StateChanged:Connect(function(old, new)
		if new == Enum.HumanoidStateType.Freefall or new == Enum.HumanoidStateType.Jumping then
			if old ~= Enum.HumanoidStateType.Freefall and old ~= Enum.HumanoidStateType.Jumping then
				leftGroundAt = now()
			end
		elseif old == Enum.HumanoidStateType.Freefall and (new == Enum.HumanoidStateType.Landed or new == Enum.HumanoidStateType.Running or new == Enum.HumanoidStateType.RunningNoPhysics) then
			onLanded()
		end
	end)
end

player.CharacterAdded:Connect(function(char)
	sliding = false
	drifting = false
	driftFx = nil
	slowUntil = 0
	iceLat, slopeBonus = 0, 0
	rootMotor, rootC0 = nil, nil
	stunUntil = 0
	table.clear(boosts)
	task.spawn(hookHumanoid, char)
end)
if player.Character then
	task.spawn(hookHumanoid, player.Character)
end

---------------------------------------------------------------- actions (키 바인딩)

-- 키보드 SHIFT/CTRL 은 매 프레임 IsKeyDown 으로 직접 읽음 (다른 스크립트가 CAS 로 키를 가로채도 동작)
-- 아래 CAS 액션은 모바일 버튼/게임패드용
local function isKeyboard(input: InputObject?): boolean
	return input ~= nil and input.UserInputType == Enum.UserInputType.Keyboard
end

-- SHIFT: 드리프트 중/직후, 2단 점프 공중에서만 부스트
local function onDashAction(_, inputState, input)
	if inputState == Enum.UserInputState.Begin and not isKeyboard(input) then
		onDashPressed()
	end
	return Enum.ContextActionResult.Sink
end

-- CTRL(+←→): 드리프트. 누른 채로 방향키를 누르면 시작, 떼면 끝 (빙판 맵 포함 모든 맵)
local function onDriftAction(_, inputState, input)
	if isKeyboard(input) then
		return Enum.ContextActionResult.Sink
	end
	if inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		ctrlCas = false
	elseif inputState == Enum.UserInputState.Begin and runState == RunStates.Running then
		ctrlCas = true
		ctrlPressedAt = now()
	end
	return Enum.ContextActionResult.Sink
end

-- ↓ / C: 슬라이딩 (로비에서는 C = 앉기)
local function onSlideAction(_, inputState)
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	if runState == RunStates.Running then
		startSlide()
	elseif runState == RunStates.Lobby then
		toggleSit()
	else
		return Enum.ContextActionResult.Pass
	end
	return Enum.ContextActionResult.Sink
end

-- ↑: 모아둔 부스터 사용
local function onBoosterAction(_, inputState)
	if inputState == Enum.UserInputState.Begin and runState == RunStates.Running then
		useBooster()
	end
	return Enum.ContextActionResult.Sink
end

local function onItemAction(_, inputState)
	if inputState == Enum.UserInputState.Begin and runState == RunStates.Running and (player:GetAttribute("Items") or "") ~= "" then
		Remotes:WaitForChild("UseItem"):FireServer()
	end
	return Enum.ContextActionResult.Sink
end

local itemBound = false
local slideMode = "" -- "" | "run" | "lobby"
local racingBound = false
local runBound = false
local function updateBindings()
	local running = runState == RunStates.Running
	local wantItem = running and GameState:GetAttribute("MapMode") == Config.MapModes.Item
	if wantItem ~= itemBound then
		itemBound = wantItem
		if wantItem then
			ContextActionService:BindAction("RunnerItem", onItemAction, true, Enum.KeyCode.Z, Enum.KeyCode.ButtonY)
			ContextActionService:SetTitle("RunnerItem", "아이템")
			ContextActionService:SetPosition("RunnerItem", UDim2.new(1, -240, 1, -160))
		else
			ContextActionService:UnbindAction("RunnerItem")
		end
	end
	-- 슬라이딩/앉기: 경기 중 ↓·C, 로비(협업자 이동 모듈 없을 때만) C. Ctrl 은 로비에서 쓰지 않음(협업자 CrouchSlide 와 충돌 방지)
	local wantSlide = if running then "run" elseif runState == RunStates.Lobby and not collaboratorMovementActive() then "lobby" else ""
	if wantSlide ~= slideMode then
		slideMode = wantSlide
		ContextActionService:UnbindAction("RunnerSlide")
		if wantSlide == "run" then
			ContextActionService:BindAction("RunnerSlide", onSlideAction, true, Enum.KeyCode.Down, Enum.KeyCode.C, Enum.KeyCode.ButtonB)
			ContextActionService:SetTitle("RunnerSlide", "슬라이드")
		elseif wantSlide == "lobby" then
			ContextActionService:BindAction("RunnerSlide", onSlideAction, true, Enum.KeyCode.C)
			ContextActionService:SetTitle("RunnerSlide", "앉기")
		end
		if wantSlide ~= "" then
			ContextActionService:SetPosition("RunnerSlide", UDim2.new(1, -240, 1, -90))
		end
	end
	if running ~= runBound then
		runBound = running
		if running then
			ContextActionService:BindAction("RunnerDrift", onDriftAction, true, Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl, Enum.KeyCode.ButtonL1)
			ContextActionService:SetTitle("RunnerDrift", "드리프트")
			ContextActionService:SetPosition("RunnerDrift", UDim2.new(1, -310, 1, -90))
			ContextActionService:BindAction("RunnerBooster", onBoosterAction, true, Enum.KeyCode.Up, Enum.KeyCode.ButtonR2)
			ContextActionService:SetTitle("RunnerBooster", "부스터")
			ContextActionService:SetPosition("RunnerBooster", UDim2.new(1, -310, 1, -160))
		else
			ContextActionService:UnbindAction("RunnerDrift")
			ContextActionService:UnbindAction("RunnerBooster")
			ctrlHeld, ctrlCas = false, false
		end
	end
	local racing = runState == RunStates.Falling or running
	if racing == racingBound then
		return
	end
	racingBound = racing
	if racing then
		ContextActionService:BindAction("RunnerDash", onDashAction, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonX)
		ContextActionService:SetTitle("RunnerDash", "부스트")
		ContextActionService:SetPosition("RunnerDash", UDim2.new(1, -170, 1, -150))
	else
		ContextActionService:UnbindAction("RunnerDash")
		sprintHeld = false
	end
end

local function onRunStateChanged()
	local prev = runState
	runState = player:GetAttribute("RunState") or RunStates.Lobby
	updateBindings()
	if runState == RunStates.Falling then
		awaitingStart = true
		startPending = false
		lastJumpPress, lastDashPress = -10, -10
		stamina = Config.STAMINA_MAX
		fury = 0
		furyUntil = 0
		boostGauge, boosterCount, instantUntil = 0, 0, 0
		airBoostReady = false
		iceLat, slopeBonus = 0, 0
		table.clear(boosts)
	elseif runState == RunStates.Running and prev ~= RunStates.Falling and prev ~= RunStates.Running then
		awaitingStart = false -- 라운드 중 부활
	elseif runState ~= RunStates.Running then
		endSlide()
		endDrift(false)
		ctrlHeld = false
		table.clear(boosts)
		sprinting = false
		if runState == RunStates.Lobby then
			furyUntil = 0
			fury = 0
		end
	end
end
player:GetAttributeChangedSignal("RunState"):Connect(onRunStateChanged)
player:GetAttributeChangedSignal("MovementDisabled"):Connect(updateBindings)
GameState:GetAttributeChangedSignal("MapMode"):Connect(updateBindings)
onRunStateChanged()

---------------------------------------------------------------- moving obstacles (서버 시간 기준 동기화)

local movers: { [BasePart]: { [string]: any } } = {}
local hazards: { Instance } = {}

local function refreshHazards()
	hazards = CollectionService:GetTagged(Tags.Hazard)
	hazardParams.FilterDescendantsInstances = hazards
end
local function addMover(p: Instance)
	if p:IsA("BasePart") then
		movers[p] = {
			base = p:GetAttribute("BaseCFrame") or p.CFrame,
			kind = p:GetAttribute("MoverType") or "Slide",
			amp = p:GetAttribute("Amplitude") or 8,
			period = math.max(0.2, p:GetAttribute("Period") or 2.5),
			phase = p:GetAttribute("Phase") or 0,
		}
	end
end
for _, p in CollectionService:GetTagged(Tags.Mover) do
	addMover(p)
end
CollectionService:GetInstanceAddedSignal(Tags.Mover):Connect(addMover)
CollectionService:GetInstanceRemovedSignal(Tags.Mover):Connect(function(p)
	movers[p :: BasePart] = nil
end)
refreshHazards()
CollectionService:GetInstanceAddedSignal(Tags.Hazard):Connect(refreshHazards)
CollectionService:GetInstanceRemovedSignal(Tags.Hazard):Connect(refreshHazards)

RunService.Stepped:Connect(function()
	local t = workspace:GetServerTimeNow()
	for p, m in movers do
		local w = 2 * math.pi * t / m.period + m.phase
		if m.kind == "Spin" then
			p.CFrame = m.base * CFrame.Angles(0, w, 0)
		else
			p.CFrame = m.base * CFrame.new(math.sin(w) * m.amp, 0, 0)
		end
	end
end)

---------------------------------------------------------------- per-frame run logic
-- Stepped: 모든 입력/RenderStep 처리 후 물리 직전에 실행 → Humanoid:Move 를 마지막에 덮어씀 (좌우만 입력, 전진은 자동)
RunService.Stepped:Connect(function(_, dt)
	local t = now()
	local char, hum, hrp = getCharacter()
	updateAxes() -- 굽은 트랙: 내 위치의 진행/오른쪽 방향

	-- 키보드 CTRL/SHIFT 직접 읽기
	local typing = UserInputService:GetFocusedTextBox() ~= nil
	local racingNow = runState == RunStates.Running
	ctrlKey = racingNow and not typing and (keyHeld(Enum.KeyCode.LeftControl) or keyHeld(Enum.KeyCode.RightControl))
	if ctrlKey and not ctrlHeld then
		ctrlPressedAt = t
	end
	ctrlHeld = ctrlKey or (ctrlCas and racingNow)
	local shiftNow = not typing and (keyHeld(Enum.KeyCode.LeftShift) or keyHeld(Enum.KeyCode.RightShift))
	if shiftNow and not shiftKeyWas then
		onDashPressed()
	end
	shiftKeyWas = shiftNow

	-- 스태미나
	local canRun = runState == RunStates.Running and char and hum and hrp and hum.Health > 0
	if canRun and sprintHeld and t >= stunUntil and (sprinting or stamina >= Config.STAMINA_MIN_START) and stamina > 0 then
		sprinting = true
		stamina = math.max(0, stamina - Config.STAMINA_DRAIN * dt)
	else
		sprinting = false
		stamina = math.min(Config.STAMINA_MAX, stamina + Config.STAMINA_REGEN * dt)
	end

	local speedFX = 0
	if canRun and char and hum and hrp then
		-- 빠른 발판 / 점프 패드
		rayParams.FilterDescendantsInstances = { char }
		local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -6, 0), rayParams)
		if hit and CollectionService:HasTag(hit.Instance, Tags.JumpPad) and t - lastLaunch > 0.6 and t >= stunUntil then
			launchPad(hit.Instance, hum, hrp)
		end
		local onBoost = hit ~= nil and CollectionService:HasTag(hit.Instance, Tags.Boost)
		if onBoost then
			if not wasOnBoost then
				play("Boost")
				addFury(Config.FURY_BOOST_PAD)
				ringBurst(hit.Position, Color3.fromRGB(60, 240, 255), 12, 0.35)
			end
			addBoost(Config.BOOST_SPEED, Config.BOOST_DURATION)
		end
		wasOnBoost = onBoost

		-- 속도 계산
		local speed = Config.RUN_SPEED
		for i = #boosts, 1, -1 do
			if boosts[i].t <= t then
				table.remove(boosts, i)
			else
				speed = math.max(speed, boosts[i].speed)
			end
		end
		if sprinting then
			speed = math.max(speed, Config.SPRINT_SPEED)
		end
		if furyUntil > t then
			speed = Config.FURY_SPEED
		elseif slowUntil > t then
			speed = math.min(speed, 18) -- 먹물탄/독/눈덩이 감속
		end
		-- 내리막 빙판: 경사가 기울수록 빨라짐
		local downhill = downhillMap()
		if downhill then
			local bonus = 0
			if hit then
				bonus = math.clamp(hit.Normal:Dot(FORWARD) * Config.ICE_SLOPE_BONUS, 0, Config.ICE_MAX_BONUS)
			end
			slopeBonus += (bonus - slopeBonus) * (1 - math.exp(-dt * 1.5))
			if slowUntil <= t then
				speed += slopeBonus
			end
			-- 빙판 관성: 빨라질 때는 빠르게, 느려질 때는 천천히 (주르륵 미끄러지는 느낌)
			if iceFwd <= 0 then
				iceFwd = speed
			end
			local rate = if speed > iceFwd then 3 else Config.ICE_FORWARD_ACCEL * 0.5
			iceFwd += (speed - iceFwd) * (1 - math.exp(-dt * rate))
			speed = iceFwd
		else
			iceFwd = 0
		end

		-- 이동: 전진은 자동, 좌우는 별도 속도(STRAFE_SPEED). 드리프트 중에는 관성 있는 옆 미끄러짐
		if t < stunUntil then
			hum:Move(Vector3.zero, false) -- 넘어진 동안에는 조작 불가
			hum.WalkSpeed = speed
		else
			local lateral = lateralInput(hum)
			-- Ctrl 먼저 누르고 곧바로 방향키 → 드리프트로 전환
			local fwdSpeed = hrp.AssemblyLinearVelocity:Dot(FORWARD)
			if ctrlHeld and not drifting and not sliding and math.abs(lateral) > 0.3 and fwdSpeed > Config.RUN_SPEED * 0.6 then
				startDrift(if lateral > 0 then 1 else -1) -- CTRL 을 누른 채 방향키를 누르면 드리프트 시작
			end
			local side
			if drifting then
				if not ctrlHeld then
					endDrift(true)
				elseif hum.FloorMaterial == Enum.Material.Air then
					driftAir += dt
					if driftAir > 0.35 then
						endDrift(false)
					end
				else
					driftAir = 0
				end
			end
			if drifting then
				-- [v5] 드리프트: 옆으로 빠르게 꺾이지만 관성이 커서 조작이 어려움
				-- 반대 방향키로는 조금만 늦출 수 있고, 방향을 바꿀 수 없으며, 몸이 흔들림
				local tight = math.clamp(1 + 0.3 * lateral * driftDir, 0.7, 1.3)
				local wobble = math.sin(t * 9.5) * Config.DRIFT_WOBBLE
				-- 직선에서는 가벼운 옆 미끄러짐, 커브 안쪽으로 하면 더 깊게 꺾임
				local inCurve = math.abs(cornerTurn) > 0.02 and math.sign(cornerTurn) == driftDir
				local base = if inCurve then Config.DRIFT_LATERAL else Config.DRIFT_LATERAL * 0.45
				local targetLat = driftDir * base * tight + wobble
				driftLat += (targetLat - driftLat) * (1 - math.exp(-dt * Config.DRIFT_GRIP))
				side = driftLat
				speed = math.max(speed, Config.DRIFT_MIN_SPEED)
				if hum.FloorMaterial ~= Enum.Material.Air then
					addGauge(Config.DRIFT_GAUGE_RATE * dt) -- 드리프트하면 부스터 게이지 충전
				end
				if driftFx then
					local pe = driftFx:FindFirstChild("Sparks") :: ParticleEmitter?
					if pe then
						pe.Color = ColorSequence.new(TIER_COLORS[driftTier(t)])
					end
				end
			else
				local target = lateral * Config.STRAFE_SPEED
				if downhill then
					-- 빙판: 좌우가 미끄러지듯 천천히 반응
					iceLat += (target - iceLat) * (1 - math.exp(-dt * Config.ICE_STRAFE_ACCEL))
					side = iceLat
				else
					iceLat = target
					side = target
				end
				-- [v5] 드리프트를 끝낸 뒤에도 잠시 옆으로 밀려남 (주르륵)
				if math.abs(driftLat) > 0.5 then
					side += driftLat
					driftLat *= math.exp(-dt * Config.DRIFT_RECOVER)
				else
					driftLat = 0
				end
			end
			-- 빙판 커브: 바깥쪽으로 밀려남 → 안쪽 방향키/드리프트로 버티기
			-- [v5] 커브: 빠르게 돌면 바깥으로 밀려남 (모든 맵, 빙판은 더 심함)
			-- 커브 안쪽으로 드리프트하면 안 밀리고 미끄러지듯 커브를 돌아나감 (안쪽으로 살짝 당겨줌)
			if hrp then
				local d = Config.distanceOf(hrp.Position, "me")
				local f0 = Config.trackAxes(d + 2)
				local f1 = Config.trackAxes(d + 14)
				local turn = math.asin(math.clamp(f0:Cross(f1).Y * -1, -1, 1)) -- + = 우회전
				cornerTurn = turn
				if math.abs(turn) > 0.02 then
					local curv = turn / 12
					local k = if downhill then Config.ICE_CORNER_SLIP * 0.6 else Config.CORNER_SLIP
					local slip = curv * speed * speed * k
					if drifting and driftDir == math.sign(turn) then
						slip = -math.sign(turn) * math.min(math.abs(curv) * speed * speed * 0.05, 8) -- 안쪽으로 감기듯
					end
					side -= math.clamp(slip, -24, 24)
				end
			end
			if pushVel.Magnitude > 0.5 then
				side += pushVel:Dot(RIGHT)
				pushVel *= math.exp(-dt * 3.5)
			else
				pushVel = Vector3.zero
			end
			local vel = FORWARD * speed + RIGHT * side
			hum:Move(vel.Unit, false)
			hum.WalkSpeed = vel.Magnitude
		end
		speedFX = math.clamp((speed - Config.RUN_SPEED) / (Config.FURY_SPEED - Config.RUN_SPEED), 0, 1)

		-- 계단/경사 끝에서 의도치 않게 튕겨 오르는 것 방지
		local v = hrp.AssemblyLinearVelocity
		if v.Y > 22 and hum.FloorMaterial == Enum.Material.Air and t - lastLaunch > 0.45 then
			hrp.AssemblyLinearVelocity = Vector3.new(v.X, 10, v.Z)
		end

		-- 분노 게이지: 달리는 동안 충전
		if t >= stunUntil then
			addFury(Config.FURY_PER_SECOND * dt)
		end

		-- 장애물 피격 (움직이는 장애물, 대왕 문어 촉수)
		if t >= invulnUntil and furyUntil <= t and #hazards > 0 then
			local touching = workspace:GetPartBoundsInBox(hrp.CFrame, Vector3.new(3.6, 5.5, 3.6), hazardParams)
			if #touching > 0 then
				stumble(true, "꽈당! 장애물에 부딪혔어요")
			end
		end

		-- 밟기: 내가 떨어지면서 다른 주자 머리 위에 닿으면
		if hrp.AssemblyLinearVelocity.Y < -4 and t >= stompReadyAt then
			for _, other in Players:GetPlayers() do
				if other ~= player and other:GetAttribute("RunState") == RunStates.Running and other.Character then
					local ohrp = other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if ohrp then
						local diff = hrp.Position - ohrp.Position
						if Vector3.new(diff.X, 0, diff.Z).Magnitude < 2.6 and diff.Y > 2.5 and diff.Y < 6 then
							stompReadyAt = t + 0.6
							lastLaunch = t
							local v = hrp.AssemblyLinearVelocity
							hrp.AssemblyLinearVelocity = Vector3.new(v.X, Config.STOMP_BOUNCE, v.Z)
							airJumpUsed = false
							Remotes:WaitForChild("Stomp"):FireServer(other)
							addFury(Config.FURY_STOMP)
							play("DoubleJump")
							ringBurst(ohrp.Position + UP * 2, Color3.fromRGB(255, 255, 140), 8, 0.3)
							banner("밟기! " .. other.DisplayName)
							break
						end
					end
				end
			end
		end

		-- 슬라이딩 종료
		if sliding and t >= slideUntil then
			if isUnderSlideBar(char, hrp) then
				slideUntil = t + 0.1
			else
				endSlide()
			end
		end
	end

	if furyUntil > 0 and furyUntil <= t then
		furyUntil = 0
		player:SetAttribute("FuryActiveUntil", 0)
	end
	player:SetAttribute("Stamina", math.floor(stamina))
	player:SetAttribute("BoosterGauge", math.floor(boostGauge))
	player:SetAttribute("BoosterCount", boosterCount)
	player:SetAttribute("InstantReady", instantUntil > t)
	player:SetAttribute("Fury", math.floor(fury))
	player:SetAttribute("SpeedFX", speedFX)
end)

---------------------------------------------------------------- items (아이템전 연출)

local function inkProjectile(from: BasePart, to: BasePart)
	local ball = Instance.new("Part")
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * 2
	ball.Color = Color3.fromRGB(20, 10, 30)
	ball.Material = Enum.Material.SmoothPlastic
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.Parent = camera
	local t0 = now()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local a = (now() - t0) / 0.6
		if a >= 1 or not (from.Parent and to.Parent) then
			conn:Disconnect()
			ball:Destroy()
			return
		end
		local p = from.Position:Lerp(to.Position, a) + UP * math.sin(a * math.pi) * 10
		ball.CFrame = CFrame.new(p)
	end)
end

local function lightningBolt(target: BasePart)
	local top = target.Position + UP * 60
	local pts = { top }
	for i = 1, 5 do
		table.insert(pts, top:Lerp(target.Position, i / 6) + Vector3.new(math.random(-3, 3), 0, math.random(-3, 3)))
	end
	table.insert(pts, target.Position)
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local seg = Instance.new("Part")
		seg.Size = Vector3.new(0.6, 0.6, (b - a).Magnitude)
		seg.CFrame = CFrame.lookAt((a + b) / 2, b)
		seg.Color = Color3.fromRGB(255, 240, 120)
		seg.Material = Enum.Material.Neon
		seg.Anchored = true
		seg.CanCollide = false
		seg.CanQuery = false
		seg.CanTouch = false
		seg.Parent = camera
		TweenService:Create(seg, TweenInfo.new(0.35), { Transparency = 1 }):Play()
		Debris:AddItem(seg, 0.4)
	end
end

-- 감전/마비 스턴: 넘어지지는 않고 잠깐 조작 불가 + 전기 스파크
local function applyStun(dur: number, text: string)
	local t = now()
	if furyUntil > t then
		return
	end
	local char, _, hrp = getCharacter()
	endSlide()
	endDrift(false)
	stunUntil = math.max(stunUntil, t + dur)
	table.clear(boosts)
	if hrp and char then
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = SPARKLE
		pe.Color = ColorSequence.new(Color3.fromRGB(255, 240, 80))
		pe.LightEmission = 1
		pe.Size = NumberSequence.new(0.9, 0)
		pe.Lifetime = NumberRange.new(0.15, 0.3)
		pe.Speed = NumberRange.new(6, 12)
		pe.SpreadAngle = Vector2.new(180, 180)
		pe.Rate = 80
		pe.Parent = hrp
		Debris:AddItem(pe, dur)
		local hl = Instance.new("Highlight")
		hl.FillColor = Color3.fromRGB(255, 240, 80)
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.FillTransparency = 0.5
		hl.Parent = char
		TweenService:Create(hl, TweenInfo.new(0.1, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true), { FillTransparency = 0.9 }):Play()
		Debris:AddItem(hl, dur)
	end
	play("Slam")
	shake(0.8)
	banner(text)
end

Remotes:WaitForChild("ItemEffect").OnClientEvent:Connect(function(kind, a, b)
	if kind == "monsterSlow" then
		slowUntil = now() + Config.SLOW_TIME
		endDrift(false)
		banner(tostring(a or "느려졌어요!"))
		return
	elseif kind == "stun" then
		applyStun(tonumber(b) or 1.2, tostring(a or "스턴!"))
		return
	elseif kind == "shake" then
		shake(tonumber(a) or 1)
		return
	elseif kind == "eliminated" then
		if a == player then
			banner("💀 보스에게 잡혔어요! 탈락")
			shake(2)
		end
		return
	elseif kind == "petPush" then
		-- 상대 펫에게 밀림: 옆으로 확 밀렸다가 서서히 복구
		if typeof(a) == "Vector3" then
			pushVel = a
			endDrift(false)
		end
		shake(0.5)
		play("Slam")
		banner("🐾 " .. tostring(b or "펫에게 밀렸어요!"))
		return
	elseif kind == "petHit" then
		banner("🐾 내 " .. tostring(a) .. "이(가) " .. tostring(b) .. "을(를) 방해!")
		return
	elseif kind == "coins" or kind == "coinGot" or kind == "coinPop" or kind == "shopMsg" then
		return -- RunnerShop 이 처리
	end
	local _, _, hrp = getCharacter()
	local info = Config.Items[a]
	if kind == "got" and info then
		play("DoubleJump")
		local f = feetPos()
		if f then
			particleBurst(f + UP * 3, Color3.fromRGB(255, 210, 60), 14, SPARKLE, 10, 0.5)
		end
	elseif kind == "booster" then
		addBoost(Config.ITEM_BOOST_SPEED, Config.ITEM_BOOST_TIME)
		pushForward(Config.ITEM_BOOST_SPEED)
		play("StartBoost")
		local f = feetPos()
		if f then
			ringBurst(f, Color3.fromRGB(255, 120, 40), 18, 0.4)
		end
		if hrp then
			trailBurst(hrp, Color3.fromRGB(255, 140, 40), Config.ITEM_BOOST_TIME)
		end
		shake(0.5)
		banner("🚀 부스터!")
	elseif kind == "trapPlaced" then
		play("Jump")
	elseif kind == "slow" then
		slowUntil = now() + Config.SLOW_TIME
		endDrift(false)
		banner("🦑 " .. tostring(a) .. "의 먹물탄!")
	elseif kind == "hit" then
		banner("명중! " .. tostring(a))
	elseif kind == "noTarget" then
		banner("앞에 아무도 없어요")
	elseif kind == "shield" then
		play("Boost")
		banner("🛡️ 방패!")
	elseif kind == "shieldBlock" then
		play("Slam")
		local f = feetPos()
		if f then
			ringBurst(f + UP * 2, Color3.fromRGB(120, 220, 255), 14, 0.4)
		end
		banner("🛡️ 방패가 막았어요!")
	elseif kind == "inkShot" and typeof(a) == "Instance" and typeof(b) == "Instance" then
		local fromHrp = a.Character and a.Character:FindFirstChild("HumanoidRootPart")
		local toHrp = b.Character and b.Character:FindFirstChild("HumanoidRootPart")
		if fromHrp and toHrp then
			inkProjectile(fromHrp, toHrp)
		end
	elseif kind == "lightning" and typeof(a) == "Instance" then
		local mine = player:GetAttribute("Progress") or 0
		for _, o in Players:GetPlayers() do
			if o ~= a and (o:GetAttribute("Progress") or 0) > ((a :: Player):GetAttribute("Progress") or 0) then
				local ohrp = o.Character and o.Character:FindFirstChild("HumanoidRootPart")
				if ohrp then
					lightningBolt(ohrp)
				end
			end
		end
		if a ~= player and mine > 0 then
			shake(1)
		end
	end
end)

-- 방패 보호막 (내 화면)
local shieldBubble: BasePart? = nil
local function updateShield()
	local on = (player:GetAttribute("ShieldUntil") or 0) > workspace:GetServerTimeNow()
	local _, _, hrp = getCharacter()
	if on and hrp and not shieldBubble then
		local b = Instance.new("Part")
		b.Name = "ShieldBubble"
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.one * 8
		b.Color = Color3.fromRGB(120, 220, 255)
		b.Material = Enum.Material.ForceField
		b.Transparency = 0.2
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.Massless = true
		b.CFrame = hrp.CFrame
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = hrp, b
		w.Parent = b
		b.Parent = hrp
		shieldBubble = b
	elseif (not on or not hrp) and shieldBubble then
		shieldBubble:Destroy()
		shieldBubble = nil
	end
end
player:GetAttributeChangedSignal("ShieldUntil"):Connect(function()
	updateShield()
	local untilT = player:GetAttribute("ShieldUntil") or 0
	local left = untilT - workspace:GetServerTimeNow()
	if left > 0 then
		task.delay(left + 0.05, updateShield)
	end
end)
player.CharacterAdded:Connect(function()
	shieldBubble = nil
end)

-- 아이템 상자 빙글빙글 (로컬 연출)
local itemBoxes: { [BasePart]: CFrame } = {}
local function addBox(b: Instance)
	if b:IsA("BasePart") then
		itemBoxes[b] = b:GetAttribute("BaseCFrame") or b.CFrame
	end
end
for _, b in CollectionService:GetTagged(Tags.ItemBox) do
	addBox(b)
end
CollectionService:GetInstanceAddedSignal(Tags.ItemBox):Connect(addBox)
CollectionService:GetInstanceRemovedSignal(Tags.ItemBox):Connect(function(b)
	itemBoxes[b :: BasePart] = nil
end)
RunService.RenderStepped:Connect(function()
	if next(itemBoxes) == nil then
		return
	end
	local t = os.clock()
	local cam = camera.CFrame.Position
	for b, base in itemBoxes do
		if (base.Position - cam).Magnitude < 260 then
			b.CFrame = CFrame.new(base.Position + UP * math.sin(t * 3 + base.Position.X) * 0.4) * CFrame.Angles(0.6, t * 2, 0)
		end
	end
end)

---------------------------------------------------------------- camera
-- 로비: 기본 카메라. 라운드: 등 뒤 약간 위에서 전방을 넓게 비추는 추적 카메라 + 속도 비례 FOV

local camMode: string? = nil
local camOffset, camLook = Vector3.zero, Vector3.zero
local fov = Config.FOV_MIN

-- 도전 모드 탈락 후 관전: 아직 달리는 선두를 따라감
local function spectateTarget(): BasePart?
	local best, bestP = nil, -1
	for _, o in Players:GetPlayers() do
		if o ~= player and o:GetAttribute("RunState") == RunStates.Running and o.Character then
			local ohrp = o.Character:FindFirstChild("HumanoidRootPart")
			local p = o:GetAttribute("Progress") or 0
			if ohrp and p > bestP then
				best, bestP = ohrp, p
			end
		end
	end
	return best
end

RunService:BindToRenderStep("RunnerCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local _, hum, hrp = getCharacter()
	if runState == RunStates.Eliminated then
		hrp = spectateTarget()
		if hrp then
			FORWARD, RIGHT = axesAt(hrp.Position, "spec")
		end
	else
		updateAxes()
	end
	local offset, look, stiffness
	if hrp then
		if runState == RunStates.Gate then
			offset, look, stiffness = -FORWARD * 22 + UP * 13, FORWARD * 6 - UP * 6, 3
		elseif runState == RunStates.Falling then
			offset, look, stiffness = -FORWARD * 12 + UP * 14, FORWARD * 10 - UP * 30, 5
		elseif runState == RunStates.Running or runState == RunStates.Eliminated then
			offset, look, stiffness = -FORWARD * 17 + UP * 9, FORWARD * 22 + UP * 1, 6
		elseif runState == RunStates.Finished then
			offset, look, stiffness = FORWARD * 14 + UP * 5 + RIGHT * 5, UP * 1.5, 3
		end
	end

	-- FOV: 빠를수록 넓게 (70 → 88)
	local targetFov = Config.FOV_MIN
	if runState == RunStates.Running and hrp then
		local v = hrp.AssemblyLinearVelocity
		local flat = Vector3.new(v.X, 0, v.Z).Magnitude
		local k = math.clamp((flat - Config.RUN_SPEED * 0.9) / (Config.FURY_SPEED - Config.RUN_SPEED * 0.9), 0, 1)
		targetFov = Config.FOV_MIN + (Config.FOV_MAX - Config.FOV_MIN) * k
	end
	fov += (targetFov - fov) * (1 - math.exp(-dt * 4))
	camera.FieldOfView = fov

	if offset and hrp then
		local p = hrp.Position
		if camMode ~= "follow" then
			camMode = "follow"
			camOffset = camera.CFrame.Position - p
			camLook = camera.CFrame.Position + camera.CFrame.LookVector * 30 - p
		end
		local alpha = 1 - math.exp(-dt * stiffness)
		camOffset = camOffset:Lerp(offset, alpha)
		camLook = camLook:Lerp(look, alpha)
		local cf = CFrame.lookAt(p + camOffset, p + camLook)
		-- [v5] 놀이공원 맵: 세상이 빙글빙글 (24초마다 6초 동안 한 바퀴 + 평소에는 살짝 흔들림). 조작 방향은 트랙 기준 그대로
		if GameState:GetAttribute("MapSpin") and runState == RunStates.Running then
			local t = workspace:GetServerTimeNow()
			local cyc = t % Config.SPIN_CYCLE
			local roll = math.sin(t * 0.6) * 0.14
			local s0 = Config.SPIN_CYCLE - Config.SPIN_TIME
			if cyc > s0 then
				local a = (cyc - s0) / Config.SPIN_TIME
				roll += (if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 / 2) * math.pi * 2
			end
			cf *= CFrame.Angles(0, 0, roll)
		end
		if shakeAmp > 0.01 then
			local r = Random.new()
			cf *= CFrame.new(r:NextNumber(-1, 1) * shakeAmp * 0.5, r:NextNumber(-1, 1) * shakeAmp * 0.5, 0)
				* CFrame.Angles(0, 0, r:NextNumber(-1, 1) * shakeAmp * 0.02)
			shakeAmp *= math.exp(-dt * 7)
		else
			shakeAmp = 0
		end
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = cf
	elseif camMode ~= nil then
		camMode = nil
		shakeAmp = 0
		camera.CameraType = Enum.CameraType.Custom
		if hum then
			camera.CameraSubject = hum
		end
	end
end)
