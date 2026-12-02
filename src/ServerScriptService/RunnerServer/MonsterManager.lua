-- ServerScriptService/RunnerServer/MonsterManager (v3)
-- 테마별 몬스터(RunnerMonster) / 보스(RunnerBoss) / 도전 모드 추격 보스(RunnerChaser) 의 스킬 실행
-- 피격 효과는 GameManager 가 넘겨주는 hit(player, effect, text, arg) 로 처리 (방패/분노 판정 포함)
--   effect: "ink" | "slow" | "stun" | "knock"
-- 장판형 장애물(파도/눈덩이/레이저)은 RunnerHazard 태그 → 클라이언트가 닿으면 넘어짐

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("RunnerShared"):WaitForChild("Config"))
local Tags = Config.Tags
local C3 = Color3.fromRGB
local V = Vector3.new

export type Runner = { player: Player, hrp: BasePart }

local MonsterManager = {}

local active = false
local ctx: { runners: () -> { Runner }, hit: (Player, string, string?, any?) -> (), effect: RemoteEvent, chaserMoved: ((number) -> ())?, caught: ((Player) -> ())?, kill: ((Player, string) -> ())? }
local layout = nil
local effects: Folder
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.RespectCanCollide = true

local minions = {}
local boss = nil
local arms = {}
local chaser = nil

---------------------------------------------------------------- 스킬 스타일

local STYLE = {
	poison = { kind = "proj", color = C3(120, 220, 60), size = 1.4, arc = 8, flight = 0.9, radius = 7, effect = "slow", text = "☠️ 독에 중독! 느려져요" },
	snow = { kind = "proj", color = C3(245, 250, 255), size = 1.8, arc = 10, flight = 1, radius = 8, effect = "slow", text = "❄️ 눈덩이! 꽁꽁 얼었어요" },
	ink = { kind = "proj", color = C3(18, 10, 28), size = 1.6, arc = 8, flight = 0.9, radius = 8, effect = "ink" },
	fire = { kind = "proj", color = C3(255, 120, 20), size = 1.6, arc = 6, flight = 0.8, radius = 6, effect = "knock", text = "🔥 불덩이에 맞았어요!", neon = true },
	bolt = { kind = "proj", color = C3(255, 200, 0), size = 1, arc = 3, flight = 0.6, radius = 5, effect = "slow", text = "🔩 볼트에 맞았어요!", neon = true },
	cannon = { kind = "proj", color = C3(30, 30, 35), size = 1.8, arc = 12, flight = 1.05, radius = 7, effect = "knock", text = "💣 대포알 직격!" },
	jelly = { kind = "proj", color = C3(255, 110, 190), size = 1.6, arc = 8, flight = 0.9, radius = 8, effect = "slow", text = "🍬 끈적한 젤리!" },
	eel = { kind = "zap", color = C3(255, 240, 60), effect = "stun", dur = 1.3, text = "⚡ 감전! 움직일 수 없어요" },
	laserbolt = { kind = "zap", color = C3(255, 60, 80), effect = "stun", dur = 0.9, text = "🔴 레이저에 맞았어요!" },
	ray = { kind = "zap", color = C3(120, 255, 120), effect = "stun", dur = 1, text = "👽 마비 광선!" },
	pie = { kind = "proj", color = C3(255, 235, 240), size = 1.8, arc = 9, flight = 0.9, radius = 7, effect = "ink" }, -- 크림 파이 = 화면 가림
}

-- [v4] 몬스터마다 다른 공격 패턴(pattern) + 공격 모션(motion)
--   pattern: fan(부채꼴 3발) / roll(굴러오는 눈덩이) / lob(포물선) / zap(감전) / tongue(혀 휘두르기)
--            sweepLaser(레이저 2줄) / pillar(기둥) / burst(연사) / mortar(경고 후 포탄) / beam(납치 광선) / quake(충격파)
--            breath(불·독·모래 뿜기) / efield(전기장 관문: 빈틈으로 못 지나가면 감전사 → 체크포인트 리스폰)
--   pattern 을 여러 개 주면 번갈아 사용
local MINION = {
	anubis = { cd = 4.2, style = "bolt", pattern = { "efield", "fan" }, motion = "staff", color = C3(80, 200, 255) },
	pharaoh = { cd = 3.4, style = "poison", pattern = { "pillar", "breath" }, motion = "staff", strike = "pillar", breath = C3(240, 200, 110), breathEffect = "slow" },
	scorpion = { cd = 2.8, style = "poison", pattern = { "fan" }, motion = "sting" },
	yeti = { cd = 3.2, style = "snow", pattern = { "roll", "lob" }, motion = "throw" },
	octopus = { cd = 2.6, style = "ink", pattern = { "lob" }, motion = "spin" },
	eel = { cd = 3.4, style = "eel", pattern = { "zap", "efield" }, motion = "surge", color = C3(255, 240, 60) },
	lizard = { cd = 2.8, style = "poison", pattern = { "tongue", "breath" }, motion = "lunge", breath = C3(120, 230, 60), breathEffect = "slow" },
	drone = { cd = 3.2, style = "laserbolt", pattern = { "sweepLaser", "efield" }, motion = "strafe", color = C3(255, 60, 200) },
	imp = { cd = 3, style = "fire", pattern = { "lob" }, motion = "hop" },
	satan = { cd = 3, style = "fire", pattern = { "breath", "pillar" }, motion = "flythrust", strike = "firepillar", breath = C3(255, 110, 20) },
	robot = { cd = 3, style = "bolt", pattern = { "burst", "efield" }, motion = "spinGun", color = C3(255, 200, 0) },
	skeleton = { cd = 3.4, style = "cannon", pattern = { "mortar" }, motion = "recoil" },
	alien = { cd = 3.2, style = "ray", pattern = { "beam", "efield" }, motion = "blink", color = C3(120, 255, 120) },
	gummy = { cd = 2.8, style = "jelly", pattern = { "quake" }, motion = "bounce" },
	clown = { cd = 3, style = "pie", pattern = { "fan", "balloon" }, motion = "hop" },
	bunny = { cd = 3.6, style = "jelly", pattern = { "scare", "quake" }, motion = "lunge" },
}

-- 모션: a(0~1) → Root 기준 추가 CFrame. 모델 크기(s)에 비례
local function ease(a: number): number
	return if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 / 2
end
local MOTION = {
	sting = function(a, s) -- 꼬리를 치켜들었다 내리꽂기
		local p = if a < 0.55 then math.sin(a / 0.55 * math.pi / 2) * 0.45 else 0.45 - (a - 0.55) / 0.45 * 0.75
		return CFrame.new(0, 0, -math.max(0, -p) * 2 * s) * CFrame.Angles(math.max(p, -0.3), 0, 0)
	end,
	throw = function(a, s) -- 점프하며 뒤로 제쳤다 앞으로 던지기
		return CFrame.new(0, math.sin(a * math.pi) * 2.2 * s, 0) * CFrame.Angles(if a < 0.5 then a * 0.8 else (1 - a) * 0.8 - 0.5 * math.sin((a - 0.5) * 2 * math.pi), 0, 0)
	end,
	spin = function(a, s) -- 빙글 돌며 부풀었다 뿜기
		return CFrame.new(0, math.sin(a * math.pi) * 1.2 * s, 0) * CFrame.Angles(0, ease(a) * math.pi * 2, 0)
	end,
	surge = function(a, s) -- 물에서 솟아오르며 부르르
		return CFrame.new(math.sin(a * 40) * 0.15 * s, math.sin(a * math.pi) * 3 * s, 0)
	end,
	lunge = function(a, s) -- 앞으로 횡 뛰어나가며 머리 숙이기
		local k = math.sin(a * math.pi)
		return CFrame.new(0, k * 0.6 * s, -k * 2.4 * s) * CFrame.Angles(-k * 0.35, 0, 0)
	end,
	strafe = function(a, s) -- 옆으로 미끄러지며 기울기
		local x = math.sin(a * math.pi * 2)
		return CFrame.new(x * 4 * s, 0, 0) * CFrame.Angles(0, 0, -x * 0.5)
	end,
	hop = function(a, s)
		return CFrame.new(0, math.abs(math.sin(a * math.pi * 2)) * 1.6 * s, 0)
	end,
	flythrust = function(a, s) -- 날아올랐다 삼지창 내리찌기 (날갯짓 흔들림)
		local up = math.sin(math.min(1, a * 1.4) * math.pi)
		return CFrame.new(0, up * 3.2 * s, 0) * CFrame.Angles(if a > 0.55 then -math.sin((a - 0.55) / 0.45 * math.pi) * 0.6 else a * 0.4, 0, math.sin(a * 30) * 0.12)
	end,
	spinGun = function(a, s) -- 팔을 돌리며 연사 반동
		return CFrame.new(0, 0, (math.abs(math.sin(a * math.pi * 6)) * 0.5) * s) * CFrame.Angles(0, math.sin(a * math.pi * 2) * 0.5, 0)
	end,
	recoil = function(a, s) -- 대포 반동으로 뒤로 밀렸다 복귀
		local k = if a < 0.15 then a / 0.15 else math.max(0, 1 - (a - 0.15) / 0.6)
		return CFrame.new(0, 0, k * 1.8 * s) * CFrame.Angles(k * 0.35, 0, 0)
	end,
	blink = function(a, s) -- 순간이동처럼 위로 튜었다 내려옴 + 회전
		local k = if a < 0.2 then a / 0.2 elseif a < 0.7 then 1 else 1 - (a - 0.7) / 0.3
		return CFrame.new(0, k * 5 * s, 0) * CFrame.Angles(0, k * math.pi, 0)
	end,
	bounce = function(a, s) -- 높이 튕겨 올랐다 쿵 착지
		return CFrame.new(0, math.sin(a * math.pi) * 5 * s, 0) * CFrame.Angles(0, a * math.pi * 2, 0)
	end,
	-- 보스용
	windup = function(a, s) -- 몸을 일으켜 뒤로 젖혔다 앞으로 덮치기
		local p = if a < 0.45 then math.sin(a / 0.45 * math.pi / 2) * 0.32 else 0.32 - math.sin((a - 0.45) / 0.55 * math.pi) * 0.5
		return CFrame.new(0, math.max(p, 0) * 3 * s, -math.max(-p, 0) * 3 * s) * CFrame.Angles(p, 0, 0)
	end,
	roarUp = function(a, s) -- 상체를 들고 부르르 떨며 포효
		local k = math.sin(a * math.pi)
		return CFrame.new(math.sin(a * 60) * 0.06 * s, k * 1.5 * s, 0) * CFrame.Angles(k * 0.4, 0, 0)
	end,
	slamDown = function(a, s) -- 몸을 낮췄다 쿵
		local k = if a < 0.6 then a / 0.6 else 1 - (a - 0.6) / 0.4
		return CFrame.new(0, -k * 1.2 * s + (if a < 0.4 then math.sin(a / 0.4 * math.pi) * 1.5 * s else 0), 0) * CFrame.Angles(-k * 0.2, 0, 0)
	end,
	staff = function(a, s) -- 지팡이를 치켜들며 떠올랐다 내리찍기
		local k = math.sin(a * math.pi)
		return CFrame.new(0, k * 1.4 * s, 0) * CFrame.Angles(if a < 0.6 then k * 0.3 else -math.sin((a - 0.6) / 0.4 * math.pi) * 0.4, math.sin(a * math.pi * 2) * 0.3, 0)
	end,
	breathe = function(a, s) -- 고개를 젖혔다 내밀며 좌우로 휘두르기 (불 뿜기)
		local back = if a < 0.25 then a / 0.25 else 0
		return CFrame.new(0, 0, back * 0.6 * s) * CFrame.Angles(back * 0.3 - (if a >= 0.25 then 0.15 else 0), if a >= 0.25 then math.sin((a - 0.25) / 0.75 * math.pi * 2) * 0.35 else 0, 0)
	end,
	sweepYaw = function(a, s) -- 고개를 좌우로 휘두르기 (레이저/파도)
		local _ = s
		return CFrame.Angles(0, math.sin(a * math.pi * 2) * 0.45, 0)
	end,
}

-- 모션 재생 (Heartbeat 에서 base * idle * action 으로 갱신 + 클라이언트 공격 전조 알림)
local animated = {}
local function playMotion(src, name: string, dur: number, color: Color3?)
	if src and MOTION[name] then
		src.action = { fn = MOTION[name], t0 = os.clock(), dur = dur }
		if src.model then
			src.model:SetAttribute("AttackDur", math.min(dur, 0.85))
			if color then
				src.model:SetAttribute("AttackColor", color)
			end
			src.model:SetAttribute("AttackAt", workspace:GetServerTimeNow())
		end
	end
end

-- 보스 스킬 로테이션
local BOSS = {
	sphinx = { "strike:pillar", "efield:sand", "breath:sand", "sweep:sand", "volley:poison", "roar" },
	bigyeti = { "boulder", "strike:icicle", "volley:snow", "roar", "slam" },
	giantocto = { "volley:ink", "slam", "sweep:tide", "zap:eel" },
	lizardking = { "laser:tongue", "volley:poison", "slam", "roar" },
	dragon = { "laser:neon", "breath:neon", "strike:lightning", "efield:neon", "volley:fire" },
	hellbeast = { "strike:meteor", "sweep:fire", "volley:fire", "roar", "slam" },
	cerberus = { "tri:fire", "breath:fire", "strike:meteor", "roar", "tri:fire", "efield:fire", "slam" },
	titan = { "laser:red", "efield:bolt", "strike:hammer", "slam", "volley:bolt" },
	ghostcaptain = { "volley:cannon", "strike:barrage", "sweep:ghost" },
	mothership = { "laser:beam", "efield:beam", "strike:beam", "zap:ray" },
	jellyking = { "strike:candy", "sweep:choco", "volley:jelly", "roar" },
	jester = { "volley:pie", "strike:jackbox", "balloon", "efield:neon", "laser:red", "tri:pie", "roar" },
}

local STRIKE = {
	pillar = { color = C3(230, 200, 140), radius = 9, effect = "knock", text = "🏜️ 모래 기둥에 튕겨났어요!", fall = false },
	icicle = { color = C3(150, 220, 255), radius = 7, effect = "knock", text = "🧊 고드름 낙하!", fall = true },
	lightning = { color = C3(255, 240, 80), radius = 7, effect = "stun", dur = 1.2, text = "⚡ 낙뢰! 감전됐어요", bolt = true },
	meteor = { color = C3(255, 90, 20), radius = 10, effect = "knock", text = "☄️ 운석 충돌!", fall = true, fire = true },
	hammer = { color = C3(150, 150, 165), radius = 9, effect = "knock", text = "🔨 강철 망치!", fall = true },
	firepillar = { color = C3(255, 100, 20), radius = 6, effect = "knock", text = "🔱 사탄의 불기둥!", fire = true },
	abduct = { color = C3(140, 255, 140), radius = 5, effect = "stun", dur = 1, text = "👽 납치 광선! 마비", bolt = true },
	mortar = { color = C3(40, 40, 45), radius = 7, effect = "knock", text = "💣 해골 대포 직격!", fall = true },
	barrage = { color = C3(40, 40, 45), radius = 8, effect = "knock", text = "💣 포격!", fall = true },
	beam = { color = C3(160, 255, 160), radius = 8, effect = "stun", dur = 1.2, text = "🛸 납치 광선! 마비", bolt = true },
	candy = { color = C3(255, 120, 200), radius = 9, effect = "knock", text = "🍭 사탕 바위!", fall = true },
	scare = { color = C3(255, 60, 90), radius = 7, effect = "stun", dur = 1.1, text = "😱 토끼 인형이 덮쳤다!", bolt = true },
	jackbox = { color = C3(160, 70, 220), radius = 9, effect = "knock", text = "🤡 깜짝 상자!", fall = true },
}

local SWEEP = {
	sand = C3(225, 190, 130),
	tide = C3(60, 180, 230),
	fire = C3(255, 100, 20),
	ghost = C3(120, 255, 210),
	choco = C3(110, 60, 40),
}

local LASER = {
	tongue = C3(255, 110, 150),
	neon = C3(200, 60, 255),
	red = C3(255, 40, 40),
	beam = C3(160, 255, 160),
}

---------------------------------------------------------------- 공용

local function newFx(props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = effects
	return p
end

local function runnersBetween(runners: { Runner }, d0: number, d1: number): { Runner }
	local list = {}
	for _, r in runners do
		local d = Config.distanceOf(r.hrp.Position, r.player)
		if d >= d0 and d <= d1 then
			table.insert(list, r)
		end
	end
	return list
end

local function floorAt(pos: Vector3): Vector3
	local hit = workspace:Raycast(pos + V(0, 8, 0), V(0, -40, 0), groundParams)
	return if hit then hit.Position else pos - V(0, 3, 0)
end

local function hitArea(center: Vector3, radius: number, effect: string, text: string?, arg: any?)
	for _, r in ctx.runners() do
		local d = r.hrp.Position - center
		if V(d.X, 0, d.Z).Magnitude <= radius and math.abs(d.Y) < 12 then
			ctx.hit(r.player, effect, text, arg)
		end
	end
end

local function ring(at: Vector3, color: Color3, size: number)
	local p = newFx({ Shape = Enum.PartType.Cylinder, Size = V(0.3, 4, 4), CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2), Color = color, Material = Enum.Material.Neon, Transparency = 0.25 })
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = math.clamp(size * 0.8, 12, 40)
	l.Brightness = 2.2
	l.Parent = p
	TweenService:Create(l, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	TweenService:Create(p, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = V(0.12, size, size), Transparency = 1 }):Play()
	Debris:AddItem(p, 0.6)
end

local function impactSparks(at: Vector3, color: Color3, count: number, size: number?, speed: number?)
	local p = newFx({ Size = V(0.5, 0.5, 0.5), CFrame = CFrame.new(at), Transparency = 1 })
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	pe.LightEmission = 1
	pe.Size = NumberSequence.new(size or 1.4, 0)
	pe.Transparency = NumberSequence.new(0.1, 1)
	pe.Lifetime = NumberRange.new(0.35, 0.75)
	pe.Speed = NumberRange.new((speed or 16) * 0.5, speed or 16)
	pe.SpreadAngle = Vector2.new(180, 65)
	pe.Acceleration = V(0, -28, 0)
	pe.Rate = 0
	pe.Parent = p
	pe:Emit(count)
	Debris:AddItem(p, 1.0)
end

local function predict(r: Runner, t: number): Vector3
	local v = r.hrp.AssemblyLinearVelocity
	return r.hrp.Position + V(v.X, 0, v.Z) * t - V(0, 2.5, 0)
end

---------------------------------------------------------------- 투사체 / 감전 / 낙하 강타

local function projectile(muzzle: Attachment, sound: Sound?, target: Runner, style, mult: number?, offset: Vector3?, flightMul: number?)
	mult = mult or 1
	local from = muzzle.WorldPosition
	local flight = style.flight * (if mult > 1 then 1.15 else 1) * (flightMul or 1)
	local to = predict(target, flight) + (offset or Vector3.zero)
	local puff = muzzle:FindFirstChild("Puff")
	if puff then
		(puff :: ParticleEmitter).Color = ColorSequence.new(style.color);
		(puff :: ParticleEmitter):Emit(10)
	end
	if sound then
		sound:Play()
	end
	local size = style.size * mult
	local ball = newFx({ Name = "Shot", Shape = Enum.PartType.Ball, Size = Vector3.one * size, Color = style.color, Material = if style.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic, CFrame = CFrame.new(from) })
	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Range = 14 * mult
	light.Brightness = if style.neon then 2.4 else 1.2
	light.Parent = ball
	local a0 = Instance.new("Attachment")
	a0.Position = V(0, size * 0.35, 0)
	a0.Parent = ball
	local a1 = Instance.new("Attachment")
	a1.Position = V(0, -size * 0.35, 0)
	a1.Parent = ball
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), style.color)
	trail.LightEmission = if style.neon then 1 else 0.4
	trail.Lifetime = 0.3
	trail.Transparency = NumberSequence.new(0.15, 1)
	trail.Parent = ball
	task.spawn(function()
		local start = os.clock()
		local pos = from
		while ball.Parent do
			local t = (os.clock() - start) / flight
			if t >= 1 then
				pos = to
				break
			end
			pos = from:Lerp(to, t) + V(0, style.arc * mult * 4 * t * (1 - t), 0)
			ball.CFrame = CFrame.new(pos) * CFrame.Angles(t * 10, t * 7, 0)
			RunService.Heartbeat:Wait()
		end
		ball:Destroy()
		local fp = floorAt(pos)
		local radius = style.radius * (if mult > 1 then 1.4 else 1)
		local puddle = newFx({ Name = "Splat", Shape = Enum.PartType.Cylinder, Size = V(0.15, radius * 1.5, radius * 1.5), CFrame = CFrame.new(fp + V(0, 0.08, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = style.color, Material = if style.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic })
		TweenService:Create(puddle, TweenInfo.new(2.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.8), { Transparency = 1 }):Play()
		Debris:AddItem(puddle, 3.2)
		ring(fp + V(0, 0.16, 0), style.color, radius * 2.1)
		impactSparks(fp + V(0, 0.5, 0), style.color, math.floor(14 * mult), 1.1 * mult, 18)
		local snd = Instance.new("Sound")
		snd.SoundId = if style.effect == "knock" then Config.Sounds.Slam else Config.Sounds.InkSplat
		snd.RollOffMaxDistance = 120
		snd.Volume = 0.8
		snd.Parent = puddle
		snd:Play()
		hitArea(fp, radius, style.effect, style.text, if style.effect == "ink" then mult else style.color)
	end)
end

-- 감전 광선: 0.45초 충전(번쩍임) → 예측 지점에 번개. 차선을 바꾸면 피할 수 있음
local function zap(muzzle: Attachment, sound: Sound?, target: Runner, style)
	local to = predict(target, 0.45) + V(0, 2.5, 0)
	local glow = newFx({ Shape = Enum.PartType.Ball, Size = Vector3.one * 1.5, CFrame = CFrame.new(muzzle.WorldPosition), Color = style.color, Material = Enum.Material.Neon, Transparency = 0.2 })
	TweenService:Create(glow, TweenInfo.new(0.45), { Size = Vector3.one * 3.5 }):Play()
	Debris:AddItem(glow, 0.5)
	task.delay(0.45, function()
		if sound then
			sound:Play()
		end
		local from = muzzle.WorldPosition
		local pts = { from }
		for i = 1, 5 do
			table.insert(pts, from:Lerp(to, i / 6) + V(math.random(-12, 12) / 10, math.random(-12, 12) / 10, math.random(-12, 12) / 10))
		end
		table.insert(pts, to)
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			local seg = newFx({ Size = V(0.5, 0.5, (b - a).Magnitude), CFrame = CFrame.lookAt((a + b) / 2, b), Color = style.color, Material = Enum.Material.Neon })
			TweenService:Create(seg, TweenInfo.new(0.3), { Transparency = 1 }):Play()
			Debris:AddItem(seg, 0.35)
		end
		ring(to - V(0, 2.4, 0), style.color, 8)
		hitArea(to, 5, style.effect, style.text, style.dur)
	end)
end

-- 지면 강타: 빨간 경고 원 + 수축 타이밍 링 1.1초 → 낙하물/지그재그 번개/기둥 + 파편 폭발
local function strike(at: Vector3, s)
	local fp = floorAt(at + V(0, 2.5, 0))
	local warn = newFx({ Shape = Enum.PartType.Cylinder, Size = V(0.16, s.radius * 2, s.radius * 2), CFrame = CFrame.new(fp + V(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(255, 50, 50), Material = Enum.Material.Neon, Transparency = 0.55 })
	local inner = newFx({ Shape = Enum.PartType.Cylinder, Size = V(0.2, s.radius * 2, s.radius * 2), CFrame = CFrame.new(fp + V(0, 0.18, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = s.color, Material = Enum.Material.Neon, Transparency = 0.25 })
	TweenService:Create(warn, TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.82 }):Play()
	TweenService:Create(inner, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = V(0.2, 1.2, 1.2), Transparency = 0.05 }):Play()
	local obj
	if s.fall then
		obj = newFx({ Shape = Enum.PartType.Ball, Size = Vector3.one * s.radius * 0.9, CFrame = CFrame.new(fp + V(0, 72, 0)), Color = s.color, Material = if s.fire then Enum.Material.Neon else Enum.Material.Slate })
		local ol = Instance.new("PointLight")
		ol.Color = s.color
		ol.Range = 28
		ol.Brightness = 2.5
		ol.Parent = obj
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = if s.fire then "rbxasset://textures/particles/fire_main.dds" else "rbxasset://textures/particles/smoke_main.dds"
		pe.Color = ColorSequence.new(Color3.new(1, 1, 1), s.color)
		pe.LightEmission = if s.fire then 1 else 0.4
		pe.Size = NumberSequence.new(s.radius * 0.45, 0.4)
		pe.Rate = 45
		pe.Speed = NumberRange.new(2, 6)
		pe.Lifetime = NumberRange.new(0.3, 0.55)
		pe.Parent = obj
		task.delay(0.72, function()
			TweenService:Create(obj, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(fp + V(0, s.radius * 0.4, 0)) * CFrame.Angles(2.4, 1.6, 0.8) }):Play()
		end)
	end
	task.delay(1.1, function()
		warn:Destroy()
		inner:Destroy()
		if obj then
			TweenService:Create(obj, TweenInfo.new(0.35), { Transparency = 1, Size = obj.Size * 1.45 }):Play()
			Debris:AddItem(obj, 0.4)
		elseif s.bolt then
			-- 지그재그 다단 낙뢰 번개
			local top = fp + V(0, 82, 0)
			local pts = { top }
			for i = 1, 6 do
				table.insert(pts, top:Lerp(fp, i / 7) + V(math.random(-4, 4), 0, math.random(-4, 4)))
			end
			table.insert(pts, fp)
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				local seg = newFx({ Size = V(1.1, 1.1, (b - a).Magnitude + 0.5), CFrame = CFrame.lookAt((a + b) / 2, b), Color = s.color, Material = Enum.Material.Neon })
				TweenService:Create(seg, TweenInfo.new(0.35), { Transparency = 1 }):Play()
				Debris:AddItem(seg, 0.4)
			end
		else
			local col = newFx({ Shape = Enum.PartType.Cylinder, Size = V(1, s.radius * 1.6, s.radius * 1.6), CFrame = CFrame.new(fp) * CFrame.Angles(0, 0, math.pi / 2), Color = s.color, Material = if s.fire then Enum.Material.Neon else Enum.Material.Sand })
			if s.fire then
				local pe = Instance.new("ParticleEmitter")
				pe.Texture = "rbxasset://textures/particles/fire_main.dds"
				pe.Size = NumberSequence.new(5, 1)
				pe.Speed = NumberRange.new(10, 20)
				pe.Lifetime = NumberRange.new(0.4, 0.7)
				pe.Rate = 0
				pe.Parent = col
				pe:Emit(40)
			end
			TweenService:Create(col, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Size = V(16, s.radius * 1.6, s.radius * 1.6), CFrame = CFrame.new(fp + V(0, 8, 0)) * CFrame.Angles(0, 0, math.pi / 2) }):Play()
			TweenService:Create(col, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.4), { Transparency = 1 }):Play()
			Debris:AddItem(col, 1)
		end
		ring(fp + V(0, 0.2, 0), s.color, s.radius * 2.8)
		impactSparks(fp + V(0, 0.8, 0), s.color, 26, 1.5, 22)
		local snd = Instance.new("Sound")
		snd.SoundId = Config.Sounds.Slam
		snd.RollOffMaxDistance = 200
		snd.Parent = effects
		snd:Play()
		Debris:AddItem(snd, 3)
		hitArea(fp, s.radius, s.effect, s.text, s.dur)
	end)
end

---------------------------------------------------------------- 움직이는 장판 (Hazard: 닿으면 넝백, 점프로 피함)

-- 트랙을 따라 d 가 변하는 물체 (파도·눈덩이). update(part, d) 로 매 프레임 위치 갱신
local function travel(part: BasePart, d0: number, d1: number, speed: number, place: (BasePart, number, number) -> ())
	CollectionService:AddTag(part, Tags.Hazard)
	task.spawn(function()
		local t0 = os.clock()
		local dist = math.abs(d1 - d0)
		local dir = if d1 > d0 then 1 else -1
		while part.Parent do
			local moved = (os.clock() - t0) * speed
			if moved >= dist then
				break
			end
			place(part, d0 + dir * moved, moved)
			RunService.Heartbeat:Wait()
		end
		TweenService:Create(part, TweenInfo.new(0.3), { Transparency = 1 }):Play()
		Debris:AddItem(part, 0.35)
	end)
end

local function sweep(dStart: number, color: Color3, length: number?)
	local _, _, w = layout.sample(dStart)
	local wave = newFx({ Name = "Wave", Size = V(w + 4, 2.4, 2.2), Color = color, Material = Enum.Material.Neon, Transparency = 0.15 })
	local crest = Instance.new("ParticleEmitter")
	crest.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	crest.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	crest.LightEmission = 1
	crest.Size = NumberSequence.new(1.5, 0)
	crest.Lifetime = NumberRange.new(0.3, 0.55)
	crest.Speed = NumberRange.new(5, 12)
	crest.SpreadAngle = Vector2.new(40, 40)
	crest.Rate = 45
	crest.Parent = wave
	local wl = Instance.new("PointLight")
	wl.Color = color
	wl.Range = 28
	wl.Brightness = 2
	wl.Parent = wave
	travel(wave, dStart, dStart - (length or 120), 32, function(p, d)
		local lat, h, ww = layout.sample(d)
		p.Size = V(ww + 4, 2.4, 2.2)
		p.CFrame = Config.trackCFrame(d, lat, h + 1.2)
	end)
end

local function boulder(dStart: number)
	local lat0 = math.random(-10, 10)
	local ball = newFx({ Name = "Boulder", Shape = Enum.PartType.Ball, Size = Vector3.one * 12, Color = C3(245, 250, 255), Material = Enum.Material.Snow })
	travel(ball, dStart, dStart - 160, 36, function(p, d, moved)
		local lat, h = layout.sample(d)
		p.CFrame = Config.trackCFrame(d, lat + lat0, h + 6) * CFrame.Angles(moved / 6, 0, 0)
	end)
end

-- 레이저/혀: 트랙 앞쪽에서 좌→우로 휩쓰기 (점프하거나 피하기)
local function laser(d: number, color: Color3, dur: number?, depth: number?)
	dur = dur or 1.8
	local lat, h, w = layout.sample(d)
	local side = if math.random() < 0.5 then -1 else 1
	local beam = newFx({ Name = "Laser", Size = V(1.6, 2.2, depth or 16), Color = color, Material = Enum.Material.Neon, Transparency = 0.1 })
	local line = newFx({ Name = "LaserWarn", Size = V(w, 0.12, depth or 16), CFrame = Config.trackCFrame(d, lat, h + 0.1), Color = color, Material = Enum.Material.Neon, Transparency = 0.6 })
	Debris:AddItem(line, dur + 0.1)
	CollectionService:AddTag(beam, Tags.Hazard)
	task.spawn(function()
		local t0 = os.clock()
		while beam.Parent do
			local k = (os.clock() - t0) / dur
			if k >= 1 then
				break
			end
			beam.CFrame = Config.trackCFrame(d, lat + side * (w / 2) * (1 - 2 * k), h + 1.3)
			RunService.Heartbeat:Wait()
		end
		beam:Destroy()
	end)
end

---------------------------------------------------------------- 팔/촉수 내리찍기

-- 불/독/모래 뿜기: 입에서 트랙을 따라 다가오는 불길(닿으면 넘어짐, 점프/옆으로 피하기)
local function breath(src, target: Runner, color: Color3, dur: number?, reach: number?, effect: string?)
	dur = dur or 1.2
	reach = reach or 48
	local _, tl = Config.trackCoords(target.hrp.Position, target.player)
	local d0 = src.distance - 2
	local big = (src.scale or 1) >= 3
	local t0 = os.clock()
	if src.shoot then
		src.shoot:Play()
	end
	task.spawn(function()
		while os.clock() - t0 < dur and active do
			local k = (os.clock() - t0) / dur
			local from = src.muzzle and src.muzzle.WorldPosition or src.root.Position
			local _, mlat = Config.trackCoords(from)
			local sway = math.sin(k * math.pi * 2) * (if big then 10 else 5)
			local size = if big then 7 else 4
			local puff = newFx({ Name = "Breath", Shape = Enum.PartType.Ball, Size = Vector3.one * 2, CFrame = CFrame.new(from), Color = color, Material = Enum.Material.Neon, Transparency = 0.25 })
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = "rbxasset://textures/particles/fire_main.dds"
			pe.Color = ColorSequence.new(Color3.new(1, 1, 0.8), color)
			pe.LightEmission = 1
			pe.Size = NumberSequence.new(size * 0.6, size * 0.2)
			pe.Lifetime = NumberRange.new(0.2, 0.35)
			pe.Rate = 30
			pe.Parent = puff
			if effect ~= "slow" then
				CollectionService:AddTag(puff, Tags.Hazard)
			end
			local startPos = from
			task.spawn(function()
				local s0 = os.clock()
				local hitDone = false
				while puff.Parent do
					local a = (os.clock() - s0) / 0.7
					if a >= 1 then
						break
					end
					local d = d0 - reach * a
					local _, h = layout.sample(d)
					local lat = mlat + (tl + sway - mlat) * math.min(1, a * 1.3)
					local goal = Config.trackPoint(d, lat, h + 2.2)
					local pos = startPos:Lerp(goal, math.min(1, a * 3))
					if a > 0.33 then
						pos = goal
					end
					puff.Size = Vector3.one * (2 + size * a)
					puff.Transparency = 0.25 + a * 0.6
					puff.CFrame = CFrame.new(pos)
					if effect == "slow" and not hitDone then
						for _, r in ctx.runners() do
							if (r.hrp.Position - pos).Magnitude < puff.Size.X * 0.6 + 1.5 then
								hitDone = true
								ctx.hit(r.player, "slow", "🌪️ 숨결에 맞아 느려져요!", color)
							end
						end
					end
					RunService.Heartbeat:Wait()
				end
				puff:Destroy()
			end)
			task.wait(0.07)
		end
	end)
end

-- 전기장 관문: 트랙을 가로지르는 전기벽 + 빈틈 1곳. 경고(1초) 후 켜져서 ACTIVE 초 유지
--   켜진 동안 빈틈이 아닌 곳으로 통과하면 감전사 → 체크포인트에서 리스폰 (방패가 있으면 막음)
local fields = {}
local function efield(dAt: number, color: Color3?, active_: number?)
	color = color or C3(90, 200, 255)
	local lat, h, w = layout.sample(dAt)
	local gapW = 9
	local gapLat = lat + (math.random() * 2 - 1) * math.max(0, w / 2 - gapW / 2 - 2)
	local f = { d = dAt, gapL = gapLat - gapW / 2, gapR = gapLat + gapW / 2, on = false, parts = {}, last = {} }
	local function wall(l0: number, l1: number, warn: boolean)
		if l1 - l0 < 0.5 then
			return
		end
		local p = newFx({ Name = "EField", Size = V(l1 - l0, if warn then 0.2 else 9, if warn then 3 else 0.8), CFrame = Config.trackCFrame(dAt, (l0 + l1) / 2, h + (if warn then 0.12 else 4.5)), Color = color, Material = Enum.Material.Neon, Transparency = if warn then 0.4 else 0.35 })
		table.insert(f.parts, p)
		return p
	end
	-- 양쪽 전극 기둥 + 빈틈 표시(초록) + 상단 번개 아크 빔
	local orbs = {}
	for _, s in { -1, 1 } do
		local pole = newFx({ Name = "EPylon", Size = V(1.4, 11, 1.4), CFrame = Config.trackCFrame(dAt, lat + s * (w / 2 + 0.8), h + 5.5), Color = C3(60, 60, 70), Material = Enum.Material.Metal })
		table.insert(f.parts, pole)
		local orb = newFx({ Name = "EOrb", Shape = Enum.PartType.Ball, Size = Vector3.one * 2.2, CFrame = Config.trackCFrame(dAt, lat + s * (w / 2 + 0.8), h + 11.5), Color = color, Material = Enum.Material.Neon })
		local ol = Instance.new("PointLight")
		ol.Color = color
		ol.Range = 22
		ol.Brightness = 2
		ol.Parent = orb
		table.insert(f.parts, orb)
		table.insert(orbs, orb)
	end
	if #orbs == 2 then
		local a0 = Instance.new("Attachment")
		a0.Parent = orbs[1]
		local a1 = Instance.new("Attachment")
		a1.Parent = orbs[2]
		local beam = Instance.new("Beam")
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
		beam.LightEmission = 1
		beam.Width0 = 0.9
		beam.Width1 = 0.9
		beam.CurveSize0 = 3
		beam.CurveSize1 = -3
		beam.FaceCamera = true
		beam.Parent = orbs[1]
	end
	local gapMark = newFx({ Name = "EGap", Size = V(gapW, 0.2, 4), CFrame = Config.trackCFrame(dAt, gapLat, h + 0.14), Color = C3(80, 255, 120), Material = Enum.Material.Neon, Transparency = 0.2 })
	table.insert(f.parts, gapMark)
	local arrow = newFx({ Name = "EGapArrow", Size = V(0.6, 6, 0.6), CFrame = Config.trackCFrame(dAt, gapLat, h + 10), Color = C3(80, 255, 120), Material = Enum.Material.Neon })
	table.insert(f.parts, arrow)
	local warnL = wall(lat - w / 2, f.gapL, true)
	local warnR = wall(f.gapR, lat + w / 2, true)
	for _, p in { warnL, warnR } do
		if p then
			TweenService:Create(p, TweenInfo.new(0.15, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.9 }):Play()
		end
	end
	table.insert(fields, f)
	task.delay(1.0, function()
		if not active then
			return
		end
		f.on = true
		for _, p in { warnL, warnR } do
			if p then
				p:Destroy()
			end
		end
		for _, seg in { { lat - w / 2, f.gapL }, { f.gapR, lat + w / 2 } } do
			local p = wall(seg[1], seg[2], false)
			if p then
				local pe = Instance.new("ParticleEmitter")
				pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
				pe.Color = ColorSequence.new(color)
				pe.LightEmission = 1
				pe.Size = NumberSequence.new(0.8, 0)
				pe.Lifetime = NumberRange.new(0.15, 0.3)
				pe.Speed = NumberRange.new(4, 9)
				pe.SpreadAngle = Vector2.new(180, 180)
				pe.Rate = 40
				pe.Parent = p
				TweenService:Create(p, TweenInfo.new(0.07, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.6 }):Play()
			end
		end
		local snd = Instance.new("Sound")
		snd.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		snd.PlaybackSpeed = 0.5
		snd.Volume = 1
		snd.RollOffMaxDistance = 150
		snd.Parent = gapMark
		snd:Play()
		task.delay(active_ or 3.2, function()
			f.on = false
			for _, p in f.parts do
				if p.Parent then
					TweenService:Create(p, TweenInfo.new(0.25), { Transparency = 1 }):Play()
					Debris:AddItem(p, 0.3)
				end
			end
			local i = table.find(fields, f)
			if i then
				table.remove(fields, i)
			end
		end)
	end)
end

-- 전기장 통과 판정 (서버)
RunService.Heartbeat:Connect(function()
	if #fields == 0 or not ctx then
		return
	end
	local runners = ctx.runners()
	for _, f in fields do
		for _, r in runners do
			local d, lat = Config.trackCoords(r.hrp.Position, r.player)
			local prev = f.last[r.player]
			f.last[r.player] = d
			if f.on and prev and ((prev < f.d and d >= f.d) or math.abs(d - f.d) < 0.6) then
				local _, h = layout.sample(f.d)
				local yOk = r.hrp.Position.Y - (Config.TRACK_ORIGIN.Y + h) < 11 -- 전기벽 높이(9) 위로 넘으면 통과
				if yOk and (lat < f.gapL or lat > f.gapR) then
					f.last[r.player] = nil
					if ctx.kill then
						ctx.kill(r.player, "⚡ 전기장에 감전! 체크포인트에서 다시 출발")
					end
				end
			end
		end
	end
end)

-- 풍선: 트랙 앞에서 풍선이 두둥실 떠서 다가옴 (닿으면 평! 넘어짐)
local BALLOON_COLORS = { C3(255, 60, 80), C3(80, 200, 255), C3(255, 220, 60), C3(150, 255, 120), C3(200, 100, 255) }
local function balloons(dAt: number, count: number)
	local lat0, _, w = layout.sample(dAt)
	for i = 1, count do
		local l = lat0 + (i - (count + 1) / 2) * (w / (count + 1)) + math.random(-2, 2)
		local b = newFx({ Name = "Balloon", Shape = Enum.PartType.Ball, Size = V(3.4, 4, 3.4), Color = BALLOON_COLORS[math.random(#BALLOON_COLORS)], Material = Enum.Material.Glass, Transparency = 0.1 })
		local str = newFx({ Name = "BalloonString", Size = V(0.1, 3, 0.1), Color = C3(255, 255, 255) })
		CollectionService:AddTag(b, Tags.Hazard)
		local phase = math.random() * 6
		travel(b, dAt, dAt - 70, 14, function(p, d, moved)
			local _, h = layout.sample(d)
			local cf = Config.trackCFrame(d, l + math.sin(moved / 6 + phase) * 3, h + 3 + math.sin(moved / 4 + phase) * 0.8)
			p.CFrame = cf
			if str.Parent then
				str.CFrame = cf * CFrame.new(0, -3.4, 0)
			end
		end)
		task.delay(5.2, function()
			str:Destroy()
		end)
	end
end

local function slamArm(t)
	t.busy = true
	local root: BasePart = t.root
	if t.warn then
		t.warn.Enabled = true
	end
	TweenService:Create(root, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { CFrame = root:GetAttribute("WindupCFrame") }):Play()
	task.wait(0.75)
	local down = TweenService:Create(root, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = root:GetAttribute("SlamCFrame") })
	down:Play()
	down.Completed:Wait()
	if t.warn then
		t.warn.Enabled = false
	end
	if t.sound then
		t.sound:Play()
	end
	ring(Config.trackPoint(t.distance, 0, t.height + 0.15), C3(255, 225, 170), 48)
	task.wait(1.0)
	TweenService:Create(root, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { CFrame = root:GetAttribute("RaisedCFrame") }):Play()
	task.wait(0.6)
	t.busy = false
end

---------------------------------------------------------------- 스킬 실행

local function roar(src, center: Vector3)
	if src.roar then
		src.roar:Play()
	end
	local col = (src.model and src.model:GetAttribute("AccentColor")) or C3(255, 240, 200)
	for i = 0, 2 do
		task.delay(i * 0.12, function()
			ring(center, if i == 0 then C3(255, 255, 255) else col, 70 + i * 24)
		end)
	end
	impactSparks(center, col, 35, 2.2, 28)
	for _, r in ctx.runners() do
		if (r.hrp.Position - center).Magnitude < 170 then
			ctx.effect:FireClient(r.player, "shake", 1.4)
			ctx.hit(r.player, "slow", "😱 포효에 움츠러들었어요!")
		end
	end
end

local function cast(src, skill: string, targets: { Runner })
	if #targets == 0 then
		return
	end
	local kind, arg = string.match(skill, "^(%a+):?(%a*)$")
	local first = targets[math.random(#targets)]
	local td = Config.distanceOf(first.hrp.Position, first.player)
	local BOSS_MOTION = { volley = "windup", tri = "windup", zap = "windup", boulder = "windup", strike = "slamDown", slam = "slamDown", sweep = "sweepYaw", laser = "sweepYaw", roar = "roarUp", breath = "breathe", efield = "roarUp" }
	playMotion(src, BOSS_MOTION[kind] or "windup", if kind == "laser" then 1.8 elseif kind == "breath" then 1.8 else 1.1)
	local BREATH_COLOR = { fire = C3(255, 110, 20), sand = C3(240, 200, 120), neon = C3(200, 60, 255) }
	if kind == "tri" then
		local _, right = Config.trackAxes(td)
		for k = -1, 1 do
			task.delay(0.35 + (k + 1) * 0.08, function()
				if first.hrp.Parent then
					projectile(src.muzzle, src.shoot, first, STYLE[arg] or STYLE.fire, 1.5, right * k * 9)
				end
			end)
		end
		return
	elseif kind == "breath" then
		task.delay(0.4, function()
			if first.hrp.Parent then
				local saved = src.distance
				src.distance = math.min(saved, td + 70) -- 보스는 옆에 있으니 주자 앞쪽부터 뿜음
				breath(src, first, BREATH_COLOR[arg] or C3(255, 110, 20), 1.4, 60, if arg == "sand" then "slow" else nil)
				src.distance = saved
			end
		end)
		return
	elseif kind == "balloon" then
		balloons(td + 50, 5)
		task.delay(0.9, function()
			balloons(td + 70, 4)
		end)
		return
	elseif kind == "efield" then
		local EF = { fire = C3(255, 120, 40), sand = C3(255, 220, 120), neon = C3(255, 60, 220), bolt = C3(255, 220, 0), beam = C3(140, 255, 140) }
		efield(td + 45, EF[arg], 3.4)
		return
	end
	if kind == "volley" then
		local style = STYLE[arg]
		for i = 1, math.min(3, #targets) do
			local r = targets[i]
			task.delay((i - 1) * 0.25, function()
				if r.hrp.Parent then
					projectile(src.muzzle, src.shoot, r, style, 1.6)
				end
			end)
		end
	elseif kind == "zap" then
		for i = 1, math.min(2, #targets) do
			zap(src.muzzle, src.shoot, targets[i], STYLE[arg])
		end
	elseif kind == "strike" then
		local s = STRIKE[arg]
		for i = 1, math.min(3, #targets) do
			strike(predict(targets[i], 1.1), s)
		end
	elseif kind == "sweep" then
		sweep(td + 70, SWEEP[arg] or C3(255, 255, 255))
	elseif kind == "boulder" then
		boulder(td + 90)
	elseif kind == "laser" then
		laser(td + 22, LASER[arg] or C3(255, 40, 40))
	elseif kind == "roar" then
		roar(src, src.root.Position)
	elseif kind == "slam" then
		local free = {}
		for _, t in arms do
			if not t.busy then
				table.insert(free, t)
			end
		end
		if #free > 0 then
			task.spawn(slamArm, free[math.random(#free)])
		else
			cast(src, "volley:" .. (if src.kind == "titan" then "bolt" else "poison"), targets)
		end
	end
end

-- 일반 몬스터 공격: 모션 재생 → 타이밍에 맞춰 패턴 실행 (패턴이 여러 개면 번갈아)
local function minionAttack(m, target: Runner, def)
	local style = STYLE[def.style]
	local list = def.pattern or { "lob" }
	m.pIdx = (m.pIdx or math.random(0, #list - 1)) % #list + 1
	local pattern = list[m.pIdx]
	local function later(t: number, fn: () -> ())
		task.delay(t, function()
			if active and m.root.Parent and target.hrp.Parent then
				fn()
			end
		end)
	end
	local td = Config.distanceOf(target.hrp.Position, target.player)
	if pattern == "fan" then
		playMotion(m, def.motion, 0.9)
		later(0.45, function()
			local _, right = Config.trackAxes(td)
			for k = -1, 1 do
				projectile(m.muzzle, if k == 0 then m.shoot else nil, target, style, 0.8, right * k * 6, 0.7)
			end
		end)
	elseif pattern == "roll" then
		playMotion(m, def.motion, 1.0)
		later(0.5, function()
			if m.shoot then
				m.shoot:Play()
			end
			local _, tl = Config.trackCoords(target.hrp.Position, target.player)
			local _, mlat = Config.trackCoords(m.root.Position)
			local ball = newFx({ Name = "Snowball", Shape = Enum.PartType.Ball, Size = Vector3.one * 6, Color = C3(245, 250, 255), Material = Enum.Material.Snow })
			local d0 = m.distance - 3
			travel(ball, d0, d0 - 90, 34, function(p, d, moved)
				local _, h = layout.sample(d)
				local k = math.clamp(moved / 40, 0, 1)
				p.CFrame = Config.trackCFrame(d, mlat + (tl - mlat) * k, h + 3) * CFrame.Angles(moved / 3, 0, 0)
			end)
		end)
	elseif pattern == "zap" then
		playMotion(m, def.motion, 1.0)
		later(0.3, function()
			zap(m.muzzle, m.shoot, target, STYLE.eel)
		end)
	elseif pattern == "tongue" then
		playMotion(m, def.motion, 0.8)
		later(0.2, function()
			laser(math.max(td + 10, m.distance - 30), C3(255, 110, 150), 0.8, 4)
		end)
	elseif pattern == "sweepLaser" then
		playMotion(m, def.motion, 1.4)
		later(0.2, function()
			laser(td + 20, style.color, 1.4, 6)
		end)
		later(0.8, function()
			laser(td + 34, style.color, 1.4, 6)
		end)
	elseif pattern == "pillar" then
		playMotion(m, def.motion, 1.1)
		later(0.4, function()
			if m.shoot then
				m.shoot:Play()
			end
			strike(predict(target, 1.1), STRIKE[def.strike or "firepillar"])
		end)
	elseif pattern == "breath" then
		playMotion(m, "breathe", 1.5)
		later(0.35, function()
			breath(m, target, def.breath or C3(255, 110, 20), 1.1, 46, def.breathEffect)
		end)
	elseif pattern == "efield" then
		playMotion(m, def.motion, 1.2)
		later(0.3, function()
			efield(math.min(m.distance - 6, td + 38), def.color, 3.0)
		end)
	elseif pattern == "balloon" then
		playMotion(m, def.motion, 0.9)
		later(0.3, function()
			balloons(math.min(m.distance - 6, td + 40), 3)
		end)
	elseif pattern == "scare" then
		playMotion(m, "blink", 0.9)
		later(0.5, function()
			strike(predict(target, 1.0), STRIKE.scare)
		end)
	elseif pattern == "burst" then
		playMotion(m, def.motion, 1.0)
		for i = 0, 2 do
			later(0.2 + i * 0.2, function()
				projectile(m.muzzle, m.shoot, target, style, 0.8, nil, 0.6)
			end)
		end
	elseif pattern == "mortar" then
		playMotion(m, def.motion, 0.9)
		later(0.05, function()
			if m.shoot then
				m.shoot:Play()
			end
			local puff = m.muzzle and m.muzzle:FindFirstChild("Puff")
			if puff then
				puff:Emit(16)
			end
			strike(predict(target, 1.1), STRIKE.mortar)
		end)
	elseif pattern == "beam" then
		playMotion(m, def.motion, 1.2)
		later(0.25, function()
			strike(predict(target, 1.1), STRIKE.abduct)
		end)
	elseif pattern == "quake" then
		playMotion(m, def.motion, 0.9)
		later(0.85, function()
			ring(m.root.Position - V(0, 3, 0), style.color, 24)
			sweep(m.distance - 4, style.color, 70)
		end)
	else -- lob
		playMotion(m, def.motion, 0.9)
		later(0.4, function()
			if style.kind == "zap" then
				zap(m.muzzle, m.shoot, target, style)
			else
				projectile(m.muzzle, m.shoot, target, style)
			end
		end)
	end
end

-- 현재 자세 = 둥실 + 부드러운 시선 추적(±32°) + 공격 모션
local function poseOffset(e, now: number): CFrame
	local yaw = e.lookYaw or 0
	local cf = CFrame.new(0, math.sin(now * 2 * math.pi / e.period + e.phase) * e.bobH, 0) * CFrame.Angles(0, yaw, 0)
	local act = e.action
	if act then
		local a = (now - act.t0) / act.dur
		if a >= 1 then
			e.action = nil
		else
			cf *= act.fn(math.max(a, 0), e.scale)
		end
	end
	return cf
end

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	local runners = if active and ctx then ctx.runners() else nil
	for _, e in animated do
		if e.root.Parent then
			-- 다가오는 가장 가까운 주자 쪽으로 자연스럽게 고개/몸을 살짝 돌림
			local targetYaw = 0
			if runners and #runners > 0 then
				local bestDist, bestPos = 140, nil
				local basePos = e.base.Position
				for _, r in runners do
					if r.hrp.Parent then
						local dist = (r.hrp.Position - basePos).Magnitude
						if dist < bestDist then
							bestDist, bestPos = dist, r.hrp.Position
						end
					end
				end
				if bestPos then
					local loc = e.base:PointToObjectSpace(bestPos)
					if loc.Z < -1 then
						targetYaw = math.clamp(math.atan2(-loc.X, -loc.Z), -0.58, 0.58)
					end
				end
			end
			e.lookYaw = (e.lookYaw or 0) + (targetYaw - (e.lookYaw or 0)) * (1 - math.exp(-dt * 4.5))
			e.root.CFrame = e.base * poseOffset(e, now)
		end
	end
end)

---------------------------------------------------------------- 루프

local function minionLoop()
	while true do
		task.wait(0.1)
		if not active then
			continue
		end
		local runners = ctx.runners()
		if #runners == 0 then
			continue
		end
		local now = os.clock()
		for _, m in minions do
			if now >= m.nextT and m.root.Parent then
				local list = runnersBetween(runners, m.distance - 80, m.distance + 10)
				if #list > 0 then
					local def = MINION[m.kind] or MINION.octopus
					local target = list[math.random(#list)]
					minionAttack(m, target, def)
					m.nextT = now + def.cd + math.random() * 1.2
				end
			end
		end
	end
end

local function bossLoop()
	while true do
		task.wait(0.2)
		if not (active and boss and boss.root.Parent) then
			continue
		end
		local now = os.clock()
		if now < boss.nextT then
			continue
		end
		local list = runnersBetween(ctx.runners(), Config.FINISH_DISTANCE - 160, Config.FINISH_DISTANCE + 5)
		if #list > 0 then
			if not boss.roared then
				boss.roared = true
				roar(boss, boss.root.Position)
			else
				local skills = BOSS[boss.kind] or BOSS.giantocto
				boss.idx = boss.idx % #skills + 1
				cast(boss, skills[boss.idx], list)
			end
			boss.nextT = now + 1.7 + math.random() * 0.5
		end
	end
end

-- 도전 모드 추격: 출발 후 CHASE_DELAY 부터 점점 빨라짐. 꼴찌가 너무 멀면 따라붙음. 닿으면 caught
local function chaseStep(dt: number)
	if not (active and chaser and chaser.root.Parent) then
		return
	end
	local now = os.clock()
	local elapsed = now - chaser.t0 - Config.CHASE_DELAY
	local runners = ctx.runners()
	if elapsed > 0 then
		local speed = math.min(Config.CHASE_MAX, Config.CHASE_BASE + Config.CHASE_ACCEL * elapsed)
		local lastD = math.huge
		for _, r in runners do
			lastD = math.min(lastD, Config.distanceOf(r.hrp.Position, r.player))
		end
		if lastD < math.huge and lastD - chaser.d > Config.CHASE_CATCHUP_GAP then
			speed += (lastD - chaser.d - Config.CHASE_CATCHUP_GAP) * 0.3
		end
		chaser.d = math.min(chaser.d + speed * dt, Config.FINISH_DISTANCE + 30)
	end
	local lat, h = layout.sample(chaser.d)
	chaser.root.CFrame = Config.trackCFrame(chaser.d, lat, h + 9) * poseOffset(chaser, now)
	if ctx.chaserMoved then
		ctx.chaserMoved(chaser.d)
	end
	if elapsed > 0 and ctx.caught then
		for _, r in runners do
			if Config.distanceOf(r.hrp.Position, r.player) <= chaser.d + Config.CATCH_RADIUS then
				ctx.caught(r.player)
			end
		end
		-- 추격 중 스킬
		if now >= chaser.nextT then
			local list = runnersBetween(runners, chaser.d, chaser.d + 220)
			if #list > 0 then
				local skills = BOSS[chaser.kind] or BOSS.giantocto
				local pick = skills[math.random(#skills)]
				if pick == "slam" then
					pick = "roar"
				end
				cast(chaser, pick, list)
			end
			chaser.nextT = now + 3.2 + math.random() * 1.2
		end
	end
end

---------------------------------------------------------------- public

local function wrap(model: Model)
	local root = model.PrimaryPart :: BasePart
	return {
		model = model,
		root = root,
		base = root.CFrame,
		scale = root.Size.X,
		bobH = 0.5,
		period = 1.2,
		phase = math.random() * 6.28,
		action = nil,
		kind = model:GetAttribute("Kind"),
		distance = model:GetAttribute("Distance") or Config.distanceOf(root.Position),
		muzzle = root:FindFirstChild("Muzzle"),
		shoot = root:FindFirstChild("ShootSound"),
		roar = root:FindFirstChild("RoarSound"),
		nextT = 0,
		idx = 0,
	}
end

-- 맵을 새로 지을 때마다 호출
function MonsterManager.load(map: Instance, L)
	layout = L
	table.clear(minions)
	table.clear(arms)
	table.clear(animated)
	table.clear(fields)
	boss, chaser = nil, nil
	groundParams.FilterDescendantsInstances = { map:WaitForChild("Track") }
	effects = map:FindFirstChild("Effects") or Instance.new("Folder")
	effects.Name = "Effects"
	effects.Parent = map
	local monsters = map:WaitForChild("Monsters")
	for _, model in monsters:GetChildren() do
		if not (model:IsA("Model") and model.PrimaryPart) then
			continue
		end
		if CollectionService:HasTag(model, "RunnerMonster") then
			local m = wrap(model)
			table.insert(minions, m)
			m.bobH = if m.kind == "drone" or m.kind == "alien" or m.kind == "satan" then 1.2 else 0.5
			m.period = 1.1 + math.random() * 0.4
			table.insert(animated, m)
		elseif CollectionService:HasTag(model, "RunnerBoss") then
			boss = wrap(model)
			boss.bobH, boss.period = 1.5, 2.4
			table.insert(animated, boss)
		elseif CollectionService:HasTag(model, "RunnerChaser") then
			chaser = wrap(model)
			chaser.bobH, chaser.period = 1.2, 2.1
			chaser.d = Config.CHASE_START_D
		elseif string.find(model.Name, "^SlamArm") then
			local root = model.PrimaryPart
			root.CFrame = root:GetAttribute("RaisedCFrame")
			table.insert(arms, {
				root = root,
				warn = model:FindFirstChild("Warn"),
				sound = root:FindFirstChild("SlamSound"),
				distance = Config.distanceOf(root:GetAttribute("SlamCFrame").Position),
				height = root:GetAttribute("SurfaceHeight") or 0,
				busy = false,
			})
		end
	end
end

function MonsterManager.init(map: Instance, L, c)
	ctx = c
	MonsterManager.load(map, L)
	task.spawn(minionLoop)
	task.spawn(bossLoop)
	RunService.Heartbeat:Connect(chaseStep)
end

function MonsterManager.setActive(on: boolean)
	active = on
	local now = os.clock()
	for _, m in minions do
		m.nextT = now + 1 + math.random() * 1.5
	end
	if boss then
		boss.roared = false
		boss.nextT = now
	end
	if chaser then
		chaser.d = Config.CHASE_START_D
		chaser.t0 = now
		chaser.nextT = now + Config.CHASE_DELAY + 2
	end
	if not on then
		table.clear(fields)
	end
	if not on and effects then
		for _, e in effects:GetChildren() do
			if not CollectionService:HasTag(e, Tags.Trap) then
				e:Destroy()
			end
		end
	end
end

function MonsterManager.chaserDistance(): number?
	return if chaser then chaser.d else nil
end

return MonsterManager
