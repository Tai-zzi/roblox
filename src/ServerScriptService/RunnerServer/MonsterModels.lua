-- ServerScriptService/RunnerServer/MonsterModels
-- 테마별 몬스터/보스 모델 (파트 조립). 모두 Root(고정, 투명)에 용접 → Root 만 움직이면 통째로 이동
-- build(kind, cf, scale) → model, root, muzzle(Attachment: 발사 위치)
-- 앞 = Root 의 -Z

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("RunnerShared"):WaitForChild("Config"))

local V = Vector3.new
local BALL, BLOCK, CYL, WEDGE = Enum.PartType.Ball, Enum.PartType.Block, Enum.PartType.Cylinder, Enum.PartType.Wedge
local NEON, SMOOTH, METAL, GLASS = Enum.Material.Neon, Enum.Material.SmoothPlastic, Enum.Material.Metal, Enum.Material.Glass
local SANDSTONE, ICE, SNOW, GRANITE, CRACKEDLAVA, DIAMONDPLATE = Enum.Material.Sandstone, Enum.Material.Ice, Enum.Material.Snow, Enum.Material.Granite, Enum.Material.CrackedLava, Enum.Material.DiamondPlate
local C3 = Color3.fromRGB
local BLACK, WHITE = C3(15, 15, 20), C3(255, 255, 255)

local MonsterModels = {}

-- 만들기 도우미: add(shape, size, offset(CFrame 또는 Vector3), color, material?, extra?)
-- extra.anim = { kind = "wingL"|"wingR"|"tentacle"|"rotor"|"tail"|"snake"|"armL"|"armR"|"float"|"spinY"|"balloon"|"jaw"|"frill"|"antenna", speed?, amp?, phase? }
--   지정 시 Motor6D 로 연결되어 클라이언트 RunnerMonsterFx 가 60fps 로 자연스럽게 관절 애니메이션 재생
local function builder(model: Model, root: BasePart, cf: CFrame, s: number)
	return function(shape, size: Vector3, offset, color: Color3, material: Enum.Material?, extra: { [string]: any }?)
		local p = Instance.new("Part")
		p.Shape = shape
		p.Size = size * s
		local off = if typeof(offset) == "Vector3" then CFrame.new(offset) else offset
		local localCf = CFrame.new(off.Position * s) * off.Rotation
		p.CFrame = cf * localCf
		p.Color = color
		p.Material = material or SMOOTH
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		local anim = nil
		if extra then
			for k, v in extra do
				if k == "anim" then
					anim = v
				else
					(p :: any)[k] = v
				end
			end
		end
		if anim then
			local m = Instance.new("Motor6D")
			m.Name = "AnimJoint"
			m.Part0 = root
			m.Part1 = p
			m.C0 = localCf
			m.C1 = CFrame.new()
			m:SetAttribute("AnimKind", if typeof(anim) == "table" then anim.kind else tostring(anim))
			m:SetAttribute("AnimSpeed", if typeof(anim) == "table" and anim.speed then anim.speed else 3.2)
			m:SetAttribute("AnimAmp", if typeof(anim) == "table" and anim.amp then anim.amp else 0.35)
			m:SetAttribute("AnimPhase", if typeof(anim) == "table" and anim.phase then anim.phase else 0)
			m:SetAttribute("AnimScale", s)
			m.Parent = p
			CollectionService:AddTag(m, "MonsterAnimJoint")
		else
			local w = Instance.new("WeldConstraint")
			w.Part0 = root
			w.Part1 = p
			w.Parent = p
		end
		p.Parent = model
		return p
	end
end

local function eyes(add, y: number, z: number, x: number, r: number, color: Color3?, glow: boolean?)
	for _, sx in { -1, 1 } do
		add(BALL, V(r, r, r), V(sx * x, y, z), color or WHITE, if glow then NEON else nil)
		if not glow then
			add(BALL, V(r * 0.5, r * 0.5, r * 0.5), V(sx * x, y, z - r * 0.4), BLACK)
		end
	end
end

local function rot(x: number, y: number, z: number, p: Vector3): CFrame
	return CFrame.new(p) * CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
end

local function fire(part: BasePart, size: number, rate: number, color0: Color3?, color1: Color3?)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/fire_main.dds"
	pe.Color = ColorSequence.new(color0 or C3(255, 200, 60), color1 or C3(255, 50, 10))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new(size, size * 0.2)
	pe.Transparency = NumberSequence.new(0.2, 1)
	pe.Lifetime = NumberRange.new(0.4, 0.8)
	pe.Speed = NumberRange.new(2, 6)
	pe.SpreadAngle = Vector2.new(40, 40)
	pe.Rate = rate
	pe.Parent = part
end

local function sparks(part: BasePart, color: Color3, rate: number)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(color)
	pe.LightEmission = 1
	pe.Size = NumberSequence.new(0.8, 0)
	pe.Lifetime = NumberRange.new(0.3, 0.6)
	pe.Speed = NumberRange.new(3, 8)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Rate = rate
	pe.Parent = part
end

local Kinds = {}

function Kinds.scorpion(add, boss)
	local c, dark = C3(176, 120, 60), C3(120, 76, 36)
	add(BALL, V(3, 1.4, 3.8), V(0, 0, 0), c)
	add(BALL, V(2, 1.2, 1.8), V(0, 0.1, -2), c)
	eyes(add, 0.5, -2.7, 0.45, 0.4, BLACK)
	for _, sx in { -1, 1 } do
		local armAnim = { kind = if sx < 0 then "armL" else "armR", speed = 3.4, amp = 0.25 }
		add(BLOCK, V(0.5, 0.5, 2.2), V(sx * 1.6, 0, -2.6), dark, nil, { anim = armAnim })
		add(BALL, V(1.3, 0.8, 1.4), V(sx * 1.9, 0, -3.9), dark, nil, { anim = armAnim })
		for k = -1, 1 do
			add(BLOCK, V(1.8, 0.25, 0.3), rot(0, 0, sx * -25, V(sx * 2, -0.5, k * 1.1)), dark, nil, { anim = { kind = "tentacle", speed = 5.5, amp = 0.16, phase = k * 1.1 + sx } })
		end
	end
	local tail = { V(0, 0.6, 2.2), V(0, 1.6, 2.8), V(0, 2.8, 2.6), V(0, 3.8, 1.8), V(0, 4.3, 0.8) }
	for i, p in tail do
		add(BALL, V(1, 1, 1) * (1.2 - i * 0.09), p, c, nil, { anim = { kind = "tail", speed = 3.6, amp = 0.08 * i, phase = i * 0.45 } })
	end
	local stinger = add(BALL, V(0.8, 0.8, 0.8), V(0, 4.3, -0.1), if boss then C3(80, 255, 120) else C3(255, 200, 60), NEON, { anim = { kind = "tail", speed = 3.6, amp = 0.45, phase = 2.5 } })
	sparks(stinger, if boss then C3(80, 255, 120) else C3(255, 200, 60), 8)
	return V(0, 4.3, -0.5)
end

function Kinds.sphinx(add)
	local c, gold, blue = C3(224, 190, 130), C3(232, 184, 64), C3(38, 78, 168)
	add(BLOCK, V(5, 3.4, 9), V(0, 0, 1), c)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(1.4, 1.2, 4), V(sx * 1.8, -1.2, -4.2), c)
	end
	add(BLOCK, V(3, 3.4, 2.6), V(0, 2.8, -3), c)
	for i = 0, 4 do
		add(BLOCK, V(4.4, 0.6, 2.8), V(0, 4.2 - i * 0.6, -2.6), if i % 2 == 0 then gold else blue)
	end
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.9, 3.6, 2.8), V(sx * 2.1, 2.2, -2.6), if sx < 0 then gold else blue)
	end
	eyes(add, 3.2, -4.35, 0.6, 0.5, C3(80, 255, 255), true)
	add(BLOCK, V(0.6, 1.4, 0.4), V(0, 1.4, -4.4), C3(40, 30, 20))
	return V(0, 2.6, -4.6)
end

function Kinds.yeti(add, boss)
	local fur, face = C3(242, 246, 255), C3(140, 165, 200)
	add(BALL, V(3.6, 4, 3), V(0, 0, 0), fur)
	add(BALL, V(2.6, 2.6, 2.6), V(0, 2.8, 0), fur)
	add(BALL, V(1.8, 1.5, 0.6), V(0, 2.6, -1.1), face)
	eyes(add, 3, -1.4, 0.45, 0.45, if boss then C3(80, 220, 255) else WHITE, boss)
	add(BLOCK, V(1, 0.3, 0.3), V(0, 2.1, -1.4), BLACK)
	for _, sx in { -1, 1 } do
		add(BALL, V(1.3, 3.2, 1.3), rot(0, 0, sx * 15, V(sx * 2.2, 0.2, 0)), fur, SNOW, { anim = { kind = if sx < 0 then "armL" else "armR", speed = 2.8, amp = 0.32 } })
		add(BALL, V(1.4, 1, 1.8), V(sx * 1, -2.2, -0.4), fur, SNOW)
	end
	if boss then
		for _, sx in { -1, 1 } do
			add(BLOCK, V(0.8, 0.25, 0.3), rot(0, 0, sx * -20, V(sx * 0.5, 3.5, -1.3)), BLACK)
		end
		for i = 0, 4 do
			local a = (i - 2) * 0.45
			add(BLOCK, V(0.4, 1.4, 0.4), rot(0, 0, -math.deg(a), V(math.sin(a) * 1, 4.3, 0)), C3(140, 220, 255), GLASS, { Transparency = 0.2 })
		end
	end
	add(BALL, V(1.4, 1.4, 1.4), V(2.4, -1.2, -0.8), WHITE)
	return V(2.4, -1.2, -1.4)
end

function Kinds.octopus(add, boss)
	local color = if boss then C3(150, 38, 92) else C3(198, 86, 170)
	add(BALL, V(3.2, 3.2, 3.2), V(0, 0, 0), color)
	add(BALL, V(2.9, 2.9, 2.9), V(0, 1.35, 0.6), color)
	eyes(add, 0.35, -1.25, 0.75, 1.05)
	if boss then
		for _, sx in { -1, 1 } do
			add(BLOCK, V(1.2, 0.28, 0.3), rot(0, 0, sx * -25, V(sx * 0.75, 1, -1.5)), BLACK)
		end
	end
	add(CYL, V(1.3, 0.7, 0.7), rot(0, 90, 0, V(0, -0.55, -1.5)), color:Lerp(WHITE, 0.25))
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		for j = 1, 3 do
			local r = 1.1 + j * 0.6
			local sz = 0.95 - j * 0.17
			add(BALL, V(sz, sz, sz), V(math.cos(a) * r, -1.2 - j * 0.45, math.sin(a) * r), color, nil, { anim = { kind = "tentacle", speed = 3.8, amp = 0.14 * j, phase = a + j * 0.6 } })
		end
	end
	return V(0, -0.55, -2.2)
end
Kinds.giantocto = function(add)
	return Kinds.octopus(add, true)
end

-- 전기뱀장어: 물기둥에서 S자로 솟아오름, 노란 전기 무늬
function Kinds.eel(add)
	local body, glow = C3(40, 70, 140), C3(255, 240, 60)
	for i = 0, 7 do
		local p = V(0, i * 0.9, math.sin(i * 0.9) * 0.8)
		local segAnim = { kind = "snake", speed = 4.5, amp = 0.32, phase = i * 0.65 }
		add(BALL, V(1.5, 1.5, 1.5) * (1 - i * 0.04), p, body, nil, { anim = segAnim })
		if i % 2 == 0 then
			add(BALL, V(0.5, 0.5, 0.5), p + V(0.6, 0, 0), glow, NEON, { anim = segAnim })
			add(BALL, V(0.5, 0.5, 0.5), p + V(-0.6, 0, 0), glow, NEON, { anim = segAnim })
		end
	end
	add(BALL, V(1.8, 1.4, 2.6), V(0, 7.6, -0.6), body)
	eyes(add, 7.9, -1.6, 0.5, 0.45, glow, true)
	add(BLOCK, V(1.2, 0.2, 1.2), V(0, 7.1, -1.6), C3(255, 120, 140))
	add(BLOCK, V(0.15, 1.4, 1.6), V(0, 8.4, 0.2), glow, NEON, { Transparency = 0.3 })
	local tip = add(BALL, V(0.6, 0.6, 0.6), V(0, 7.6, -2), glow, NEON)
	sparks(tip, glow, 8)
	return V(0, 7.6, -2.2)
end

function Kinds.lizard(add, boss)
	local c, belly, eye = C3(70, 160, 60), C3(170, 210, 110), C3(255, 220, 40)
	if boss then
		c = C3(40, 110, 50)
	end
	add(BALL, V(2.2, 1.5, 4.6), V(0, 0, 0), c)
	add(BALL, V(1.8, 0.6, 3.6), V(0, -0.5, 0), belly)
	add(BALL, V(1.7, 1.2, 2.2), V(0, 0.3, -3), c)
	eyes(add, 0.85, -3.3, 0.65, 0.55, eye, false)
	add(BLOCK, V(0.3, 0.1, 1.4), V(0, 0, -4.4), C3(255, 110, 140), nil, { anim = { kind = "jaw", speed = 5, amp = 0.35 } })
	for i = 1, 4 do
		add(BALL, V(1.3, 1, 1.6) * (1.1 - i * 0.18), V(0, 0, 2 + i * 1.2), c, nil, { anim = { kind = "snake", speed = 3.8, amp = 0.18 * i, phase = i * 0.55 } })
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1.4, 1.3 } do
			add(BLOCK, V(0.5, 1.3, 0.5), rot(0, 0, sx * 30, V(sx * 1.2, -0.6, sz)), c)
		end
	end
	for i = -2, 2 do
		add(WEDGE, V(0.2, 0.7, 0.7), V(0, 0.9, i * 0.8), C3(255, 140, 40))
	end
	if boss then
		for i = -2, 2 do
			add(BLOCK, V(0.35, 0.9, 0.35), V(i * 0.35, 1.2, -3), C3(232, 184, 64), METAL)
		end
	end
	return V(0, 0.3, -4.4)
end
Kinds.lizardking = function(add)
	return Kinds.lizard(add, true)
end

function Kinds.drone(add)
	add(CYL, V(0.7, 4, 4), rot(0, 0, 90, V(0, 0, 0)), C3(50, 50, 64), DIAMONDPLATE)
	add(CYL, V(0.3, 4.6, 4.6), rot(0, 0, 90, V(0, -0.1, 0)), C3(0, 255, 240), NEON)
	local eye = add(BALL, V(1.2, 1.2, 1.2), V(0, -0.3, -1.6), C3(255, 40, 60), NEON)
	for i, p in { V(2, 0.5, 2), V(-2, 0.5, 2), V(2, 0.5, -2), V(-2, 0.5, -2) } do
		add(BLOCK, V(1.8, 0.1, 0.3), CFrame.new(p) * CFrame.Angles(0, 0.6, 0), C3(200, 200, 210), METAL, { anim = { kind = "rotor", speed = 22, phase = i * 0.8 } })
	end
	sparks(eye, C3(255, 80, 100), 6)
	return V(0, -0.3, -2.2)
end

function Kinds.dragon(add)
	local c, glow = C3(60, 20, 90), C3(200, 60, 255)
	for i = 0, 6 do
		local p = V(math.sin(i * 0.8) * 1.4, -i * 0.5, i * 1.6)
		local sAnim = if i > 0 then { kind = "snake", speed = 3.6, amp = 0.22 * i, phase = i * 0.6 } else nil
		add(BALL, V(2.4, 2.4, 2.4) * (1 - i * 0.08), p, c, METAL, if sAnim then { anim = sAnim } else nil)
		add(BLOCK, V(0.3, 1, 0.3), p + V(0, 1.2, 0), glow, NEON, if sAnim then { anim = sAnim } else nil)
	end
	add(BLOCK, V(2.4, 1.8, 3.4), V(0, 0.6, -2.2), c, METAL)
	add(BLOCK, V(2, 0.6, 2.4), V(0, -0.5, -2.6), c, METAL, { anim = { kind = "jaw", speed = 2.8, amp = 0.18 } })
	eyes(add, 1.2, -3.9, 0.7, 0.55, C3(255, 230, 60), true)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.4, 0.4, 2.2), rot(30, sx * 15, 0, V(sx * 0.8, 1.9, -1.4)), glow, NEON)
		add(BLOCK, V(5, 0.2, 3), rot(0, 0, sx * -20, V(sx * 3.4, 1.4, 1.5)), glow, NEON, { Transparency = 0.35, anim = { kind = if sx < 0 then "wingL" else "wingR", speed = 3.8, amp = 0.38 } })
	end
	return V(0, 0, -4.2)
end

function Kinds.imp(add)
	local c = C3(200, 40, 30)
	add(BALL, V(2.2, 2.4, 2), V(0, 0, 0), c)
	add(BALL, V(1.9, 1.8, 1.8), V(0, 1.7, 0), c)
	eyes(add, 1.9, -0.8, 0.45, 0.45, C3(255, 230, 60), true)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.35, 1.2, 0.35), rot(0, 0, sx * -25, V(sx * 0.6, 2.8, 0)), BLACK)
		add(BLOCK, V(2.4, 1.6, 0.1), rot(0, sx * 25, sx * -15, V(sx * 1.8, 1, 0.8)), C3(70, 10, 10), nil, { anim = { kind = if sx < 0 then "wingL" else "wingR", speed = 6.5, amp = 0.45 } })
	end
	add(BLOCK, V(0.25, 0.25, 2), rot(-30, 0, 0, V(0, -0.6, 1.6)), c)
	local hand = add(BALL, V(0.9, 0.9, 0.9), V(1.4, 0.2, -0.8), C3(255, 140, 30), NEON)
	fire(hand, 0.8, 12)
	return V(1.4, 0.2, -1.3)
end

-- 지옥의 마수 (지옥 보스): 거대한 뿔, 불타는 등, 용암 균열
function Kinds.hellbeast(add)
	local c, dark, lava = C3(90, 22, 20), C3(40, 10, 10), C3(255, 110, 20)
	add(BALL, V(6, 5, 7.5), V(0, 0, 0.5), c)
	add(BLOCK, V(3.8, 3.2, 3.6), V(0, 1.2, -3.6), c)
	add(BLOCK, V(3.4, 1, 2.4), V(0, -0.4, -4.4), dark)
	for k = -1, 1, 2 do
		for i = 0, 2 do
			add(WEDGE, V(0.3, 0.8, 0.4), rot(180, 0, 0, V(k * (0.4 + i * 0.5), -0.2, -5.4)), WHITE)
		end
	end
	eyes(add, 2, -5.45, 1, 0.8, C3(255, 210, 40), true)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.7, 3, 0.7), rot(-30, 0, sx * -35, V(sx * 1.8, 3.6, -3.4)), BLACK)
		add(BLOCK, V(0.5, 1.6, 0.5), rot(-70, 0, sx * -35, V(sx * 2.7, 5, -4.2)), BLACK)
		add(BLOCK, V(1.6, 3.2, 1.6), rot(0, 0, sx * 8, V(sx * 2.6, -2.4, -2)), c)
		add(BLOCK, V(1.6, 3.2, 1.6), rot(0, 0, sx * 8, V(sx * 2.4, -2.4, 2.8)), c)
		for i = -1, 1 do
			add(WEDGE, V(0.3, 0.6, 0.8), V(sx * 2.6 + i * 0.4, -4.1, -2.9), WHITE)
		end
	end
	for i = 0, 4 do
		local spike = add(WEDGE, V(0.5, 1.6, 1.2), V(0, 2.8, -1 + i * 1.3), dark)
		if i % 2 == 0 then
			fire(spike, 1.6, 10)
		end
	end
	for i = 0, 3 do
		add(BLOCK, V(0.15, 0.2, 3), rot(0, (i - 1.5) * 30, 0, V((i - 1.5) * 1.3, 0.8 - i * 0.4, 0.5)), lava, NEON)
	end
	local tail = add(BALL, V(1.2, 1.2, 1.2), V(0, 1.6, 5), lava, NEON)
	fire(tail, 1.2, 14)
	return V(0, 0.2, -5.6)
end

function Kinds.robot(add, boss)
	local c, dark = C3(150, 155, 165), C3(80, 82, 92)
	add(BLOCK, V(2.4, 2.6, 1.8), V(0, 0, 0), c, METAL)
	add(BLOCK, V(1.8, 1.4, 1.6), V(0, 2.1, 0), c, METAL)
	add(BLOCK, V(1.4, 0.35, 0.1), V(0, 2.2, -0.82), C3(255, 50, 50), NEON)
	add(BLOCK, V(0.15, 1, 0.15), V(0.5, 3.2, 0), dark)
	add(BALL, V(0.4, 0.4, 0.4), V(0.5, 3.8, 0), C3(255, 200, 0), NEON)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.8, 2.4, 0.8), V(sx * 1.7, -0.1, 0), dark, DIAMONDPLATE, { anim = { kind = if sx < 0 then "armL" else "armR", speed = 2.6, amp = 0.25 } })
		add(BLOCK, V(0.9, 1.6, 0.9), V(sx * 0.6, -2.1, 0), dark, METAL)
		if boss then
			add(BLOCK, V(1.6, 0.8, 1.6), V(sx * 1.8, 1.3, 0), C3(255, 200, 0), DIAMONDPLATE)
		end
	end
	add(CYL, V(1.6, 0.7, 0.7), rot(0, 90, 0, V(1.7, -0.8, -1)), dark, METAL)
	return V(1.7, -0.8, -1.9)
end
Kinds.titan = function(add)
	return Kinds.robot(add, true)
end

function Kinds.skeleton(add, boss)
	local bone = if boss then C3(140, 255, 230) else C3(235, 230, 210)
	local mat = if boss then Enum.Material.ForceField else nil
	add(BALL, V(1.8, 1.8, 1.8), V(0, 2.4, 0), bone, mat)
	add(BLOCK, V(1.2, 0.6, 1.2), V(0, 1.5, -0.2), bone, mat)
	eyes(add, 2.5, -0.75, 0.4, 0.5, if boss then C3(80, 255, 200) else BLACK, boss)
	add(BLOCK, V(2.2, 0.5, 2.2), V(0, 3.3, 0), BLACK)
	add(BLOCK, V(1.5, 0.8, 1.5), V(0, 3.7, 0), BLACK)
	add(BLOCK, V(0.8, 0.5, 0.1), V(0, 3.7, -0.76), WHITE)
	for i = 0, 3 do
		add(BLOCK, V(1.8 - i * 0.2, 0.2, 1), V(0, 0.9 - i * 0.45, 0), bone, mat)
	end
	add(BLOCK, V(0.3, 2.4, 0.3), V(0, 0.2, 0.3), bone, mat)
	add(BLOCK, V(1.8, 0.4, 0.8), V(0, 0.9, 0), C3(170, 30, 30))
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.25, 2.2, 0.25), V(sx * 0.4, -1.6, 0), bone, mat)
	end
	add(CYL, V(1.8, 0.8, 0.8), rot(0, 90, 0, V(1.1, 0.4, -0.8)), C3(40, 40, 45), METAL)
	return V(1.1, 0.4, -1.8)
end
Kinds.ghostcaptain = function(add)
	return Kinds.skeleton(add, true)
end

function Kinds.alien(add)
	local c = C3(120, 230, 110)
	add(BALL, V(2.4, 2.6, 2.4), V(0, 1.6, 0), c)
	for _, sx in { -1, 1 } do
		add(BALL, V(0.8, 1.1, 0.4), rot(0, 0, sx * -20, V(sx * 0.55, 1.8, -1.05)), BLACK)
		local antAnim = { kind = "antenna", speed = 5.2, amp = 0.22, phase = sx }
		add(BLOCK, V(0.12, 1.2, 0.12), rot(0, 0, sx * -20, V(sx * 0.5, 3.2, 0)), c, nil, { anim = antAnim })
		add(BALL, V(0.4, 0.4, 0.4), V(sx * 0.75, 3.8, 0), C3(255, 80, 220), NEON, { anim = antAnim })
	end
	add(BALL, V(1.4, 1.8, 1.2), V(0, -0.2, 0), c)
	add(CYL, V(1.2, 0.5, 0.5), rot(0, 90, 0, V(0.9, 0, -0.8)), C3(200, 200, 220), METAL)
	return V(0.9, 0, -1.5)
end

function Kinds.mothership(add)
	add(CYL, V(1.6, 12, 12), rot(0, 0, 90, V(0, 0, 0)), C3(170, 180, 200), METAL)
	add(CYL, V(0.8, 8, 8), rot(0, 0, 90, V(0, -1, 0)), C3(110, 120, 140), METAL)
	add(BALL, V(6, 4, 6), V(0, 1.4, 0), C3(140, 220, 255), GLASS, { Transparency = 0.35 })
	add(BALL, V(2, 2.4, 2), V(0, 1.4, 0), C3(120, 230, 110))
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		add(BALL, V(0.7, 0.7, 0.7), V(math.cos(a) * 5.6, -0.2, math.sin(a) * 5.6), if i % 2 == 0 then C3(255, 120, 220) else C3(90, 200, 255), NEON)
	end
	local beam = add(CYL, V(0.4, 3, 3), rot(0, 0, 90, V(0, -1.5, 0)), C3(160, 255, 160), NEON)
	sparks(beam, C3(160, 255, 160), 10)
	return V(0, -1.8, -1)
end

function Kinds.gummy(add, boss)
	local palette = { C3(255, 90, 120), C3(255, 190, 60), C3(120, 220, 90), C3(110, 160, 255) }
	local c = if boss then C3(200, 60, 160) else palette[math.random(#palette)]
	local jelly = { Transparency = 0.2 }
	add(BALL, V(2.6, 3, 2.4), V(0, 0, 0), c, GLASS, jelly)
	add(BALL, V(2.2, 2, 2), V(0, 2.2, 0), c, GLASS, jelly)
	for _, sx in { -1, 1 } do
		add(BALL, V(0.8, 0.8, 0.8), V(sx * 0.9, 3.2, 0), c, GLASS, jelly)
		add(BALL, V(0.9, 1.4, 0.9), V(sx * 1.4, 0.3, -0.3), c, GLASS, jelly)
		add(BALL, V(1, 0.9, 1.2), V(sx * 0.7, -1.4, -0.2), c, GLASS, jelly)
	end
	eyes(add, 2.4, -0.95, 0.45, 0.35, BLACK)
	if boss then
		for i = 0, 4 do
			local a = i / 5 * math.pi * 2
			add(BLOCK, V(0.35, 0.9, 0.35), V(math.cos(a) * 0.7, 3.6, math.sin(a) * 0.7), C3(255, 220, 90), METAL)
		end
	end
	return V(0, 2, -1.2)
end
Kinds.jellyking = function(add)
	return Kinds.gummy(add, true)
end
Kinds.bigyeti = function(add)
	return Kinds.yeti(add, true)
end

---------------------------------------------------------------- [v4] 새 몬스터 / 디테일 보스

local GOLD, LAPIS = C3(232, 184, 64), C3(38, 78, 168)

local function glowLight(part: BasePart, color: Color3, range: number, brightness: number?)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness or 2
	l.Parent = part
end

local function aura(part: BasePart, color: Color3, rate: number, size: number, texture: string?)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = texture or "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(color)
	pe.LightEmission = 0.8
	pe.Size = NumberSequence.new(size, 0)
	pe.Transparency = NumberSequence.new(0.2, 1)
	pe.Lifetime = NumberRange.new(0.8, 1.6)
	pe.Speed = NumberRange.new(1, 3)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Rate = rate
	pe.Parent = part
end

-- 꼬마 사탄 (지옥 일반 몬스터): 뿔, 박쥐 날개, 삼지창, 화살촉 꼬리
function Kinds.satan(add)
	local red, dark, horn = C3(205, 30, 30), C3(90, 10, 14), C3(30, 20, 20)
	add(BALL, V(1.8, 2.2, 1.6), V(0, 0, 0), red)
	add(BALL, V(1.2, 1.2, 0.5), V(0, 0.1, -0.6), C3(235, 70, 60))
	add(BALL, V(1.7, 1.6, 1.6), V(0, 1.75, 0), red)
	add(BALL, V(1.1, 0.8, 0.6), V(0, 1.45, -0.6), C3(225, 55, 45))
	eyes(add, 1.95, -0.72, 0.38, 0.38, C3(255, 230, 60), true)
	add(BLOCK, V(0.9, 0.12, 0.12), rot(0, 0, 0, V(0, 1.35, -0.86)), BLACK)
	for _, sx in { -1, 1 } do
		add(WEDGE, V(0.12, 0.2, 0.15), rot(180, 0, 0, V(sx * 0.3, 1.25, -0.88)), WHITE)
		add(BLOCK, V(0.5, 0.12, 0.12), rot(0, 0, sx * 20, V(sx * 0.38, 2.25, -0.75)), BLACK) -- 눈썹
		-- 뿔 (2단으로 휘어짐)
		add(BLOCK, V(0.32, 0.9, 0.32), rot(0, 0, sx * -25, V(sx * 0.55, 2.65, -0.1)), horn)
		add(BLOCK, V(0.22, 0.7, 0.22), rot(-20, 0, sx * -60, V(sx * 0.95, 3.1, -0.15)), horn)
		-- 박쥐 날개 (뼈대 + 막)
		local wingAnim = { kind = if sx < 0 then "wingL" else "wingR", speed = 6.2, amp = 0.42 }
		add(BLOCK, V(0.15, 0.15, 2.4), rot(0, sx * 60, sx * -25, V(sx * 1.4, 1.3, 0.8)), horn, nil, { anim = wingAnim })
		for k = 0, 2 do
			add(WEDGE, V(0.08, 1.4 - k * 0.25, 0.9), rot(0, sx * 70, sx * (-10 + k * 25), V(sx * (1.2 + k * 0.45), 0.7 - k * 0.1, 0.9 + k * 0.2)), dark, nil, { anim = wingAnim })
		end
		-- 팔다리
		add(BALL, V(0.55, 1.3, 0.55), rot(0, 0, sx * 25, V(sx * 1.05, 0.1, 0)), red)
		add(BALL, V(0.6, 1.2, 0.6), V(sx * 0.5, -1.4, 0), red)
		add(BALL, V(0.65, 0.4, 0.9), V(sx * 0.5, -2.05, -0.15), horn)
	end
	add(WEDGE, V(0.3, 0.5, 0.25), rot(180, 0, 0, V(0, 1.0, -0.72)), horn) -- 염소수염
	-- 화살촉 꼬리
	for i = 1, 4 do
		add(BALL, V(0.25, 0.25, 0.25) * 1.4, V(math.sin(i) * 0.3, -0.8 + i * 0.15, 0.7 + i * 0.4), red)
	end
	add(WEDGE, V(0.1, 0.6, 0.6), rot(-90, 0, 0, V(0.2, -0.1, 2.5)), dark)
	-- 삼지창
	add(CYL, V(4.2, 0.18, 0.18), rot(0, 0, 90, V(1.35, 0.7, -0.45)), C3(60, 50, 50), METAL)
	add(BLOCK, V(0.9, 0.15, 0.15), V(1.35, 2.75, -0.45), C3(60, 50, 50), METAL)
	for _, x in { -0.4, 0, 0.4 } do
		local tip = add(BLOCK, V(0.14, 0.75, 0.14), V(1.35 + x, 3.15, -0.45), C3(255, 140, 30), NEON)
		if x == 0 then
			fire(tip, 0.6, 14)
		end
	end
	add(BALL, V(0.55, 0.5, 0.55), V(1.2, 0.6, -0.45), red) -- 손
	return V(1.35, 3.4, -0.6)
end

-- 켈베로스 (지옥 보스): 머리 3개, 가시 목걸이, 불타는 갈기, 뱀 꼬리, 용암 균열
function Kinds.cerberus(add)
	local c, dark, lava, metal = C3(62, 22, 22), C3(32, 10, 10), C3(255, 110, 20), C3(70, 70, 78)
	add(BALL, V(5.4, 4.4, 8), V(0, 0, 1.2), c)
	add(BALL, V(5, 4.8, 4.2), V(0, 0.7, -2.2), c)
	add(BALL, V(4.4, 3.4, 3.6), V(0, 0.2, 4.4), c)
	-- 용암 균열
	for i = 0, 5 do
		add(BLOCK, V(0.16, 0.2, 2.6), rot(0, (i - 2.5) * 22, (i % 2) * 30 - 15, V((i - 2.5) * 0.9, 1.4 - math.abs(i - 2.5) * 0.3, 0.8 + (i % 2) * 1.2)), lava, NEON)
	end
	-- 다리 4개 + 발톱
	for _, sz in { -2.3, 3.6 } do
		for _, sx in { -1, 1 } do
			add(BALL, V(1.9, 2.4, 2.2), V(sx * 2.1, -1.2, sz), c)
			add(BLOCK, V(1.3, 2.6, 1.3), V(sx * 2.1, -3, sz), c)
			add(BALL, V(1.8, 1, 2.3), V(sx * 2.1, -4.3, sz - 0.3), dark)
			for k = -1, 1 do
				add(WEDGE, V(0.25, 0.4, 0.7), rot(90, 0, 0, V(sx * 2.1 + k * 0.5, -4.5, sz - 1.5)), WHITE)
			end
		end
	end
	-- 머리 3개
	local heads = { { x = -2.5, yaw = 28, z = -5.2, y = 3 }, { x = 0, yaw = 0, z = -5.9, y = 3.6 }, { x = 2.5, yaw = -28, z = -5.2, y = 3 } }
	for _, hd in heads do
		local hx, hy, hz = hd.x, hd.y, hd.z
		add(BLOCK, V(1.8, 1.8, 3), rot(-35, hd.yaw, 0, V(hx * 0.6, hy - 1.4, hz + 2)), c)
		-- 가시 목걸이
		add(CYL, V(0.7, 2.7, 2.7), rot(55, hd.yaw, 0, V(hx * 0.7, hy - 1.6, hz + 2.4)) * CFrame.Angles(0, math.rad(90), 0), metal, METAL)
		for k = 0, 3 do
			local a = k / 4 * math.pi * 2
			add(WEDGE, V(0.25, 0.6, 0.4), V(hx * 0.7 + math.cos(a) * 1.35, hy - 1.6 + math.sin(a) * 1.1, hz + 2.4), C3(200, 200, 210), METAL)
		end
		add(BALL, V(2.5, 2.3, 2.7), V(hx, hy, hz), c)
		add(BLOCK, V(1.5, 1.1, 2), V(hx, hy - 0.45, hz - 1.7), c)
		add(BALL, V(0.65, 0.5, 0.45), V(hx, hy - 0.05, hz - 2.7), BLACK)
		add(BLOCK, V(1.4, 0.4, 1.7), V(hx, hy - 1.15, hz - 1.5), dark)
		add(BLOCK, V(1.2, 0.1, 1.4), V(hx, hy - 0.92, hz - 1.6), lava, NEON) -- 입 안 불빛
		for _, sx in { -1, 1 } do
			add(WEDGE, V(0.18, 0.45, 0.2), rot(180, 0, 0, V(hx + sx * 0.5, hy - 0.85, hz - 2.4)), WHITE)
			add(WEDGE, V(0.15, 0.35, 0.18), V(hx + sx * 0.45, hy - 1.0, hz - 2.25), WHITE)
			local eye = add(BALL, V(0.5, 0.42, 0.42), V(hx + sx * 0.6, hy + 0.45, hz - 1.15), C3(255, 210, 40), NEON)
			local _ = eye
			add(BLOCK, V(0.7, 0.18, 0.2), rot(0, 0, sx * -18, V(hx + sx * 0.55, hy + 0.75, hz - 1.2)), BLACK)
			add(WEDGE, V(0.3, 1.3, 0.9), rot(-10, 0, sx * -15, V(hx + sx * 0.85, hy + 1.45, hz + 0.3)), dark)
		end
	end
	-- 불타는 갈기
	for i = 0, 5 do
		local spike = add(WEDGE, V(0.5, 1.6 - i * 0.12, 1.2), V(0, 2.9 - i * 0.15, -2.4 + i * 1.2), dark)
		if i % 2 == 0 then
			fire(spike, 1.8, 12)
		end
	end
	-- 뱀 꼬리
	for i = 1, 7 do
		add(BALL, V(1, 1, 1) * (1.2 - i * 0.08), V(math.sin(i * 0.9) * 0.8, 1 + i * 0.45, 5.6 + i * 0.55), C3(40, 90, 40), GRANITE, { anim = { kind = "snake", speed = 4.2, amp = 0.18 * i, phase = i * 0.5 } })
	end
	add(BALL, V(0.9, 0.7, 1.2), V(math.sin(7.2) * 0.8, 4.4, 9.8), C3(40, 90, 40), GRANITE, { anim = { kind = "snake", speed = 4.2, amp = 1.4, phase = 4 } })
	local snakeEye = add(BALL, V(0.25, 0.25, 0.25), V(math.sin(7.2) * 0.8 + 0.3, 4.6, 9.3), C3(120, 255, 80), NEON)
	local _ = snakeEye
	local core = add(BALL, V(1.2, 1.2, 1.2), V(0, 0.8, -4.2), lava, NEON, { Transparency = 0.3 })
	glowLight(core, C3(255, 120, 40), 30, 3)
	return V(0, 3.0, -8.2)
end

-- 대왕 예티 (설산 보스): 덥수룩한 털, 얼음 뿔/건틀릿/등가시, 빛나는 눈, 눈보라 아우라
Kinds.bigyeti = function(add)
	local fur, shade, face, ice = C3(240, 246, 255), C3(205, 220, 240), C3(120, 150, 190), C3(140, 220, 255)
	add(BALL, V(5, 5.6, 4.2), V(0, 0, 0), fur, SNOW)
	add(BALL, V(3.6, 3.8, 1.2), V(0, -0.3, -1.75), shade, SNOW)
	for _, sx in { -1, 1 } do
		local yArm = { kind = if sx < 0 then "armL" else "armR", speed = 2.4, amp = 0.28 }
		add(BALL, V(2.7, 2.5, 2.7), V(sx * 2.4, 1.9, 0), fur, SNOW)
		add(BALL, V(1.9, 3.8, 1.9), rot(0, 0, sx * 18, V(sx * 3.4, -0.1, -0.3)), fur, SNOW, { anim = yArm })
		add(BALL, V(2.5, 2.3, 2.5), V(sx * 3.9, -2.3, -0.6), shade, SNOW, { anim = yArm })
		add(BLOCK, V(2.7, 1, 2.7), V(sx * 3.9, -1.5, -0.6), ice, ICE, { Transparency = 0.2, anim = yArm })
		for k = -1, 1 do
			add(BLOCK, V(0.35, 0.9, 0.35), rot(-25, 0, 0, V(sx * 3.9 + k * 0.7, -1.0, -1.7)), ice, GLASS, { Transparency = 0.2 })
		end
		add(BALL, V(2.1, 2.3, 2.3), V(sx * 1.3, -3.2, 0), fur)
		add(BALL, V(2.1, 1, 2.9), V(sx * 1.3, -4.3, -0.4), shade)
		add(BLOCK, V(0.7, 2.2, 0.7), rot(-20, 0, sx * -30, V(sx * 1.2, 5.1, -0.2)), ice, GLASS, { Transparency = 0.15 })
		add(BLOCK, V(0.45, 1.4, 0.45), rot(-45, 0, sx * -55, V(sx * 1.9, 6.0, -0.5)), ice, GLASS, { Transparency = 0.15 })
		add(BALL, V(0.55, 0.45, 0.4), V(sx * 0.55, 3.75, -2.05), ice, NEON)
		add(BLOCK, V(0.9, 0.3, 0.3), rot(0, 0, sx * -15, V(sx * 0.55, 4.15, -1.95)), shade)
		add(WEDGE, V(0.25, 0.45, 0.2), rot(180, 0, 0, V(sx * 0.4, 2.65, -2.15)), WHITE)
	end
	add(BALL, V(3.1, 2.9, 2.9), V(0, 3.6, -0.4), fur)
	add(BALL, V(2.3, 1.9, 0.7), V(0, 3.3, -1.8), face)
	add(BLOCK, V(1.3, 0.5, 0.2), V(0, 2.8, -2.12), C3(30, 40, 70))
	-- 등 얼음 가시
	for i = 0, 5 do
		add(BLOCK, V(0.5, 1.6 - math.abs(i - 2.5) * 0.2, 0.5), rot(30, 0, (i - 2.5) * 14, V((i - 2.5) * 0.7, 2.2 + math.cos((i - 2.5) * 0.5) * 0.6, 1.9)), ice, GLASS, { Transparency = 0.15 })
	end
	-- 털 뭉치
	local tuft = Random.new(11)
	for _ = 1, 14 do
		local a, y = tuft:NextNumber(0, math.pi * 2), tuft:NextNumber(-2.4, 2.2)
		add(BALL, V(1, 1, 1) * tuft:NextNumber(0.9, 1.4), V(math.cos(a) * 2.3, y, math.sin(a) * 1.9), if tuft:NextNumber() < 0.5 then fur else shade)
	end
	local head = add(BALL, V(0.6, 0.6, 0.6), V(0, 5.2, 0), ice, NEON, { Transparency = 0.6 })
	aura(head, C3(220, 240, 255), 10, 1.2)
	glowLight(head, ice, 26, 2)
	return V(0, 2.8, -2.5)
end

-- 스핑크스 골렘 (사막 보스): 네메스 두건, 황금 날개, 빛나는 균열, 떠 있는 바위
Kinds.sphinx = function(add)
	local stone, dark = C3(214, 182, 124), C3(160, 130, 85)
	add(BLOCK, V(5, 3.6, 9), V(0, 0, 1.2), stone, SANDSTONE)
	add(BALL, V(5.2, 4, 4), V(0, 0.4, 4.4), stone, SANDSTONE)
	add(BLOCK, V(4.2, 4.2, 2.6), V(0, 1.6, -2.6), stone, SANDSTONE)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(1.6, 3, 1.6), V(sx * 1.8, -1.6, -2.8), stone)
		add(BLOCK, V(1.8, 1, 3), V(sx * 1.8, -2.8, -3.8), dark)
		for k = -1, 1 do
			add(WEDGE, V(0.3, 0.45, 0.6), rot(90, 0, 0, V(sx * 1.8 + k * 0.5, -2.95, -5.3)), WHITE)
		end
		add(BLOCK, V(1.4, 3.4, 1.4), V(sx * 1.9, -1.4, 4.6), stone)
		-- 네메스 옆 판 (금/청 줄무늬)
		for i = 0, 4 do
			add(BLOCK, V(0.9, 0.7, 2.4), V(sx * 2.05, 4.6 - i * 0.7, -3.0), if i % 2 == 0 then GOLD else LAPIS)
		end
		-- 황금 날개 (깃털 5장)
		for i = 0, 4 do
			add(BLOCK, V(0.35, 4.4 - i * 0.4, 1.2), rot(-15 - i * 8, 0, sx * -(18 + i * 13), V(sx * (2.9 + i * 0.55), 2.6 + i * 0.5, 0.4 + i * 0.75)), if i % 2 == 0 then GOLD else LAPIS, if i % 2 == 0 then METAL else nil, { anim = { kind = if sx < 0 then "wingL" else "wingR", speed = 2.6, amp = 0.24, phase = i * 0.22 } })
		end
		add(BALL, V(0.6, 0.5, 0.4), V(sx * 0.65, 4.2, -4.55), C3(80, 255, 255), NEON)
		local rock = add(BALL, V(1.4, 1.2, 1.4), V(sx * 4.8, 4.8, -2.4), dark, Enum.Material.Slate, { anim = { kind = "float", speed = 2.2, amp = 1.0, phase = sx } })
		local _ = rock
		add(BALL, V(1, 0.9, 1), V(sx * 5.2, 2.2, 2.6), dark, Enum.Material.Slate, { anim = { kind = "float", speed = 2.6, amp = 0.9, phase = sx + 2 } })
	end
	add(BLOCK, V(3, 3.2, 2.6), V(0, 3.9, -3.3), stone)
	for i = 0, 3 do
		add(BLOCK, V(3.4, 0.5, 2.8), V(0, 5.5 - i * 0.5, -3.1), if i % 2 == 0 then GOLD else LAPIS)
	end
	add(BLOCK, V(0.6, 0.6, 0.4), V(0, 5.9, -4.4), GOLD, METAL) -- 코브라 장식
	add(BLOCK, V(0.7, 1.6, 0.5), V(0, 1.9, -4.7), GOLD, METAL) -- 턴수염
	add(BLOCK, V(1, 0.15, 0.2), V(0, 3.0, -4.62), C3(40, 30, 20))
	-- 가슴 앙크 + 빛나는 균열
	local ankh = add(BLOCK, V(0.4, 1.6, 0.2), V(0, 1.2, -3.95), C3(80, 255, 255), NEON)
	add(BLOCK, V(1.2, 0.35, 0.2), V(0, 1.5, -3.95), C3(80, 255, 255), NEON)
	add(CYL, V(0.2, 0.8, 0.8), rot(0, 90, 0, V(0, 2.25, -3.95)), C3(80, 255, 255), NEON)
	for i = 0, 4 do
		add(BLOCK, V(0.12, 1.4, 0.12), rot(0, 0, (i - 2) * 25, V((i - 2) * 1.1, 0.6, -0.1 + (i % 2) * 2)), C3(80, 255, 255), NEON)
	end
	glowLight(ankh, C3(80, 255, 255), 28, 2)
	aura(ankh, C3(240, 210, 150), 8, 1.4, "rbxasset://textures/particles/smoke_main.dds")
	return V(0, 3.0, -4.9)
end

-- 대왕 문어 (해변 보스): 왕관, 휘어 오르는 촉수 8개 + 빨판, 반짝이는 물방울
Kinds.giantocto = function(add)
	local color, light = C3(150, 38, 92), C3(235, 150, 190)
	add(BALL, V(3.4, 3.2, 3.2), V(0, 0, 0), color)
	add(BALL, V(3.2, 3.4, 3.2), V(0, 1.6, 0.7), color)
	for k = 0, 4 do
		add(BALL, V(0.5, 0.5, 0.3), V(-1 + k * 0.5, 2.6 + math.sin(k) * 0.3, -0.6), light) -- 점무늬
	end
	eyes(add, 0.4, -1.3, 0.78, 1.1)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(1.3, 0.3, 0.3), rot(0, 0, sx * -25, V(sx * 0.78, 1.05, -1.55)), BLACK)
	end
	add(CYL, V(1.4, 0.8, 0.8), rot(0, 90, 0, V(0, -0.6, -1.6)), color:Lerp(WHITE, 0.3))
	-- 왕관
	add(CYL, V(0.5, 2.4, 2.4), rot(0, 0, 90, V(0, 3.4, 0.5)), GOLD, METAL)
	for k = 0, 5 do
		local a = k / 6 * math.pi * 2
		add(WEDGE, V(0.3, 0.8, 0.5), V(math.cos(a) * 1.05, 4.0, 0.5 + math.sin(a) * 1.05), GOLD, METAL)
		if k % 2 == 0 then
			add(BALL, V(0.3, 0.3, 0.3), V(math.cos(a) * 1.15, 3.5, 0.5 + math.sin(a) * 1.15), C3(80, 220, 255), NEON)
		end
	end
	-- 촉수: 바깥으로 뻗다가 끝이 위로 말림 (6마디 물결 애니메이션)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + 0.2
		for j = 1, 6 do
			local r = 1.0 + j * 0.62
			local y = -1.2 - math.sin(j / 6 * math.pi) * 1.2 + (if j >= 5 then (j - 4) * 0.6 else 0)
			local sz = 1.05 - j * 0.12
			local tAnim = { kind = "tentacle", speed = 3.2, amp = 0.13 * j, phase = a + j * 0.55 }
			add(BALL, V(sz, sz, sz), V(math.cos(a) * r, y, math.sin(a) * r), color, nil, { anim = tAnim })
			if j % 2 == 0 then
				add(BALL, V(sz, sz, sz) * 0.4, V(math.cos(a) * r, y - sz * 0.45, math.sin(a) * r), light, nil, { anim = tAnim })
			end
		end
	end
	local top = add(BALL, V(0.5, 0.5, 0.5), V(0, 4.5, 0.5), C3(120, 220, 255), NEON, { Transparency = 0.5 })
	aura(top, C3(140, 220, 255), 10, 0.9)
	glowLight(top, C3(120, 200, 255), 24, 1.5)
	return V(0, -0.6, -2.3)
end

-- 고대 도마뱀 왕 (정글 보스): 목 프릴, 왕관, 망토, 보석 지팡이
Kinds.lizardking = function(add)
	local m = Kinds.lizard(add, true)
	local frill = { C3(255, 120, 40), C3(230, 60, 50), C3(255, 200, 60) }
	for i = 0, 8 do
		local a = math.rad(-100 + i * 25)
		add(WEDGE, V(0.15, 1.6, 1), rot(0, 0, math.deg(a), V(math.sin(a) * 1.3, 0.4 + math.cos(a) * 1.3, -2.1)), frill[i % 3 + 1])
	end
	add(BLOCK, V(2.6, 0.12, 4.6), rot(-8, 0, 0, V(0, 1.0, 1.4)), C3(140, 20, 40), Enum.Material.Fabric)
	add(BLOCK, V(2.8, 0.3, 0.6), V(0, 1.05, -1.0), GOLD, METAL)
	add(CYL, V(3.2, 0.2, 0.2), rot(0, 0, 70, V(1.7, 0.4, -1.8)), C3(110, 80, 40))
	local gem = add(BALL, V(0.7, 0.7, 0.7), V(2.25, 1.9, -1.8), C3(80, 255, 120), NEON)
	glowLight(gem, C3(80, 255, 120), 22, 2)
	aura(gem, C3(120, 255, 140), 8, 0.6)
	for i = 1, 6 do
		add(BLOCK, V(0.5, 0.5, 0.5), rot(45, 0, 45, V(0, 1.0 - i * 0.08, -1.5 + i * 0.9)), C3(30, 80, 40)) -- 비늘 돌기
	end
	return m
end

-- 사이버 드래곤 (네온 보스): 뿔/턱/이빨, 마디 날개, 꼬리 칼날, 회로 무늬
local baseDragon = Kinds.dragon
Kinds.dragon = function(add)
	local m = baseDragon(add)
	local c, glow, cyan = C3(60, 20, 90), C3(200, 60, 255), C3(0, 255, 240)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.35, 0.35, 2.6), rot(40, sx * 20, 0, V(sx * 0.9, 2.3, -1.2)), cyan, NEON)
		for k = 0, 2 do
			add(WEDGE, V(0.15, 0.4, 0.25), rot(180, 0, 0, V(sx * (0.3 + k * 0.3), -0.2, -3.6 + k * 0.3)), WHITE)
		end
		-- 날개 뼈대 3마디 + 막
		for k = 0, 2 do
			local wAnim = { kind = if sx < 0 then "wingL" else "wingR", speed = 3.8, amp = 0.32 + k * 0.06, phase = k * 0.3 }
			add(BLOCK, V(4.2 - k * 0.8, 0.3, 0.3), rot(0, sx * (10 + k * 25), sx * -(15 + k * 10), V(sx * (2.4 + k * 0.6), 1.8 + k * 0.4, 0.6 + k * 1.2)), c, METAL, { anim = wAnim })
			add(BLOCK, V(4 - k * 0.6, 0.12, 2), rot(0, sx * (10 + k * 25), sx * -(15 + k * 10), V(sx * (2.6 + k * 0.6), 1.6 + k * 0.4, 1.4 + k * 1.2)), glow, NEON, { Transparency = 0.45, anim = wAnim })
		end
	end
	add(WEDGE, V(0.2, 2, 2), rot(0, 0, 0, V(math.sin(6 * 0.8) * 1.4, -3.5, 11)), cyan, NEON)
	for i = 0, 4 do
		add(BLOCK, V(0.1, 0.1, 1.8), V(-0.6 + i * 0.3, 1.55, -2.0 + (i % 2) * 0.6), cyan, NEON)
	end
	local head = add(BALL, V(0.6, 0.6, 0.6), V(0, 2.6, -2.2), cyan, NEON, { Transparency = 0.5 })
	aura(head, glow, 12, 0.9)
	glowLight(head, glow, 30, 2.5)
	return m
end

-- 강철 거신 (공장 보스): 가슴 코어, 바이저, 어깨 가시, 거대 망치 팔, 굴뚝 연기
Kinds.titan = function(add)
	local m = Kinds.robot(add, true)
	local dark, yellow = C3(70, 72, 82), C3(255, 200, 0)
	local core = add(BALL, V(1, 1, 0.6), V(0, 0.3, -0.95), C3(80, 220, 255), NEON)
	glowLight(core, C3(80, 220, 255), 26, 3)
	add(CYL, V(0.2, 1.4, 1.4), rot(0, 90, 0, V(0, 0.3, -0.92)), yellow, METAL)
	add(BLOCK, V(1.9, 0.5, 0.2), V(0, 2.2, -0.86), C3(255, 50, 50), NEON)
	for _, sx in { -1, 1 } do
		for k = 0, 2 do
			add(WEDGE, V(0.3, 0.8, 0.6), V(sx * (1.4 + k * 0.4), 1.95 + k * 0.15, 0), dark, METAL)
		end
		local stack = add(CYL, V(1.4, 0.5, 0.5), rot(0, 0, 90, V(sx * 0.7, 2.4, 0.95)), dark, METAL)
		aura(stack, C3(90, 90, 95), 6, 1.2, "rbxasset://textures/particles/smoke_main.dds")
		for k = 0, 2 do
			add(BLOCK, V(2.5, 0.12, 1.9), V(0, -0.8 + k * 0.6, 0), if k % 2 == 0 then yellow else BLACK) -- 경고 줄무늬
		end
	end
	add(BLOCK, V(0.4, 2.2, 0.4), V(-1.7, -2.1, -0.2), dark, METAL)
	add(BLOCK, V(1.8, 1.3, 1.3), V(-1.7, -3.4, -0.2), C3(120, 122, 132), METAL)
	add(BLOCK, V(1.9, 0.3, 1.4), V(-1.7, -3.4, -0.2), yellow, METAL)
	return m
end

-- 유령 선장 (해적 보스): 삼각모 + 해골 문장 + 깃털, 코트, 유령 꼬리, 초록 칼, 랜턴
Kinds.ghostcaptain = function(add)
	local m = Kinds.skeleton(add, true)
	local coat, ghost = C3(30, 40, 80), C3(120, 255, 210)
	add(BLOCK, V(3, 0.5, 2.6), V(0, 3.5, 0), BLACK)
	for _, sx in { -1, 1 } do
		add(WEDGE, V(0.5, 0.9, 1.6), rot(0, sx * 90, 0, V(sx * 1.4, 4.0, 0)), BLACK)
		add(BLOCK, V(0.5, 2.6, 1.4), rot(0, 0, sx * 6, V(sx * 0.95, 0.4, 0.2)), coat)
		add(BLOCK, V(0.2, 0.2, 1.5), V(sx * 0.95, 1.6, -0.5), GOLD, METAL) -- 견장
	end
	add(BLOCK, V(1.8, 2.8, 0.4), V(0, 0.2, 0.75), coat)
	add(BLOCK, V(0.6, 0.6, 0.1), V(0, 4.0, -1.0), WHITE)
	add(BLOCK, V(0.15, 1.6, 0.6), rot(0, 0, -30, V(1.0, 4.5, 0.3)), C3(200, 30, 30))
	-- 유령 꼬리 (아래로 갈수록 투명 + 물결)
	for i = 0, 4 do
		add(BALL, V(1.6 - i * 0.25, 1, 1.6 - i * 0.25), V(math.sin(i) * 0.3, -1.6 - i * 0.7, 0.2 + i * 0.2), ghost, Enum.Material.ForceField, { Transparency = 0.2 + i * 0.12, anim = { kind = "snake", speed = 3.2, amp = 0.22 * (i + 1), phase = i * 0.6 } })
	end
	local blade = add(BLOCK, V(0.15, 3, 0.4), rot(-20, 0, 15, V(-1.3, 1.0, -0.9)), ghost, NEON, { anim = { kind = "armL", speed = 2.8, amp = 0.3 } })
	glowLight(blade, ghost, 22, 2)
	add(BLOCK, V(0.6, 0.2, 0.6), V(-1.2, -0.4, -0.6), GOLD, METAL)
	local lantern = add(BALL, V(0.7, 0.9, 0.7), V(-1.6, -1.2, -0.3), ghost, NEON, { Transparency = 0.2, anim = { kind = "float", speed = 3.4, amp = 0.35 } })
	fire(lantern, 0.8, 10, ghost, C3(40, 200, 140))
	aura(blade, ghost, 10, 0.8)
	return m
end

-- 우주 모선: 바깥 지느러미, 안테나, 테두리 네온, 납치 광선 원뿔
local baseMother = Kinds.mothership
Kinds.mothership = function(add)
	local m = baseMother(add)
	local rim = C3(90, 200, 255)
	add(CYL, V(0.3, 12.6, 12.6), rot(0, 0, 90, V(0, 0.3, 0)), rim, NEON, { Transparency = 0.3 })
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		add(BLOCK, V(1.6, 0.3, 2.6), CFrame.new(math.cos(a) * 6.4, 0, math.sin(a) * 6.4) * CFrame.Angles(0, -a, 0), C3(130, 140, 160), METAL)
	end
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.15, 2.4, 0.15), rot(0, 0, sx * 20, V(sx * 1.4, 4, 0)), C3(200, 200, 220), METAL)
		add(BALL, V(0.5, 0.5, 0.5), V(sx * 1.85, 5.2, 0), C3(255, 120, 220), NEON)
	end
	local beam = add(CYL, V(6, 4, 4), rot(0, 0, 90, V(0, -4.2, 0)), C3(160, 255, 160), NEON, { Transparency = 0.8 })
	glowLight(beam, C3(160, 255, 160), 30, 2)
	return m
end

-- 젤리 킹 (과자 보스): 보석 왕관, 망토, 롤리팝 지팡이, 사탕 단추, 스프링클
Kinds.jellyking = function(add)
	local m = Kinds.gummy(add, true)
	add(CYL, V(0.5, 1.8, 1.8), rot(0, 0, 90, V(0, 3.45, 0)), GOLD, METAL)
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		add(BALL, V(0.35, 0.35, 0.35), V(math.cos(a) * 0.9, 3.5, math.sin(a) * 0.9), ({ C3(255, 60, 120), C3(80, 200, 255), C3(120, 255, 120) })[i % 3 + 1], NEON)
	end
	add(BLOCK, V(3, 3.6, 0.15), rot(-6, 0, 0, V(0, 0.6, 1.3)), C3(150, 30, 120), Enum.Material.Fabric)
	add(BLOCK, V(2.8, 0.4, 0.5), V(0, 1.7, 1.0), WHITE)
	for k = 0, 2 do
		add(BALL, V(0.4, 0.4, 0.2), V(0, 0.8 - k * 0.7, -1.25), ({ C3(255, 220, 90), C3(120, 200, 255), C3(255, 120, 200) })[k + 1], NEON)
	end
	add(CYL, V(4, 0.2, 0.2), rot(0, 0, 90, V(1.9, 0.6, -0.4)), WHITE)
	local pop = add(CYL, V(0.4, 1.8, 1.8), rot(0, 90, 0, V(1.9, 2.8, -0.4)), C3(255, 90, 160))
	add(CYL, V(0.42, 1.1, 1.1), rot(0, 90, 0, V(1.9, 2.8, -0.4)), C3(255, 240, 120))
	glowLight(pop, C3(255, 140, 200), 24, 2)
	aura(pop, C3(255, 200, 230), 10, 0.7)
	return m
end

---------------------------------------------------------------- [v5] 이집트 / 놀이동산 괴담

-- 아누비스: 검은 자칼 머리, 황금 목걸이, 전기 지팡이 (전기장 소환)
function Kinds.anubis(add)
	local skin, dark = C3(30, 30, 38), C3(15, 15, 22)
	add(BLOCK, V(1.8, 2.4, 1.1), V(0, 0, 0), skin) -- 몸통
	add(BLOCK, V(1.9, 1.3, 1.2), V(0, -1.6, 0), C3(240, 235, 215)) -- 허리천
	add(BLOCK, V(0.6, 1.3, 1.25), V(0, -1.6, -0.05), GOLD)
	add(CYL, V(0.3, 2.6, 2.6), rot(0, 0, 90, V(0, 1.2, 0)), GOLD, METAL) -- 넓은 목걸이
	add(CYL, V(0.32, 2.2, 2.2), rot(0, 0, 90, V(0, 1.22, 0)), LAPIS)
	add(BLOCK, V(1.3, 1.3, 1.4), V(0, 2.2, 0), skin) -- 머리
	add(BLOCK, V(0.7, 0.6, 1.6), V(0, 2, -1.3), skin) -- 주둥이
	add(BALL, V(0.3, 0.3, 0.3), V(0, 2.1, -2.1), dark)
	for _, sx in { -1, 1 } do
		add(WEDGE, V(0.25, 1.5, 0.7), rot(0, 0, sx * -8, V(sx * 0.42, 3.4, 0.15)), skin) -- 긴 귀
		add(WEDGE, V(0.1, 1.1, 0.4), rot(0, 0, sx * -8, V(sx * 0.42, 3.3, -0.05)), GOLD)
		add(BALL, V(0.5, 1.6, 0.5), rot(0, 0, sx * 15, V(sx * 1.15, 0.1, 0)), skin) -- 팔
		add(CYL, V(0.25, 0.6, 0.6), rot(0, 0, 90, V(sx * 1.25, -0.4, 0)), GOLD, METAL) -- 팔찌
		add(BALL, V(0.55, 1.6, 0.55), V(sx * 0.5, -2.7, 0), skin)
	end
	eyes(add, 2.4, -0.72, 0.35, 0.28, C3(80, 220, 255), true)
	-- 전기 지팡이 (우수)
	add(CYL, V(5, 0.2, 0.2), rot(0, 0, 90, V(1.35, 0.6, -0.4)), GOLD, METAL)
	add(BLOCK, V(0.6, 0.2, 0.2), rot(0, 0, 30, V(1.55, 3.2, -0.4)), GOLD, METAL)
	local orb = add(BALL, V(0.7, 0.7, 0.7), V(1.35, 3.4, -0.4), C3(80, 220, 255), NEON)
	sparks(orb, C3(120, 230, 255), 18)
	glowLight(orb, C3(80, 200, 255), 12)
	return V(1.35, 3.4, -0.6)
end

-- 파라오: 네메스 두건, 황금 가면, 광배리를 두른 미라 몸, 갈고리 지팡이
function Kinds.pharaoh(add)
	local wrap, wrap2 = C3(220, 205, 170), C3(190, 175, 140)
	add(BLOCK, V(1.9, 2.6, 1.2), V(0, 0, 0), wrap)
	for i = 0, 4 do -- 붕대 줄무늬
		add(BLOCK, V(1.95, 0.18, 1.25), rot(0, 0, (i % 2 * 2 - 1) * 6, V(0, -1.1 + i * 0.5, 0)), wrap2)
	end
	add(CYL, V(0.3, 2.8, 2.8), rot(0, 0, 90, V(0, 1.25, 0)), GOLD, METAL)
	add(BLOCK, V(1.4, 1.5, 1.4), V(0, 2.3, 0), GOLD, METAL) -- 황금 가면
	-- 네메스 (금/청 줄무늬)
	for i = 0, 3 do
		add(BLOCK, V(1.9, 0.3, 1.5), V(0, 3.05 - i * 0.3, 0.1), if i % 2 == 0 then GOLD else LAPIS)
	end
	for _, sx in { -1, 1 } do
		for i = 0, 4 do
			add(BLOCK, V(0.4, 0.32, 1.2), V(sx * 0.95, 2.6 - i * 0.32, 0.2), if i % 2 == 0 then GOLD else LAPIS)
		end
		add(BALL, V(0.5, 1.7, 0.5), rot(0, 0, sx * 12, V(sx * 1.2, 0.1, 0)), wrap)
		add(BALL, V(0.6, 1.6, 0.6), V(sx * 0.5, -2.6, 0), wrap)
	end
	add(BLOCK, V(0.25, 0.5, 0.25), V(0, 3.4, -0.6), GOLD, NEON) -- 코브라 장식
	add(BLOCK, V(0.3, 0.8, 0.15), V(0, 1.5, -0.72), LAPIS) -- 수염
	eyes(add, 2.4, -0.72, 0.32, 0.3, C3(255, 200, 60), true)
	-- 갈고리 지팡이 (우수, 금/청)
	for i = 0, 5 do
		add(CYL, V(0.6, 0.22, 0.22), rot(0, 0, 90, V(1.4, -0.6 + i * 0.6, -0.4)), if i % 2 == 0 then GOLD else LAPIS, METAL)
	end
	add(CYL, V(0.9, 0.2, 0.2), rot(0, 0, 0, V(1.2, 3.1, -0.4)), GOLD, METAL)
	local gem = add(BALL, V(0.55, 0.55, 0.55), V(1.4, 3.0, -0.4), C3(255, 170, 40), NEON)
	fire(gem, 0.5, 10, C3(255, 230, 120), C3(240, 160, 40))
	glowLight(gem, C3(255, 190, 80), 12)
	return V(1.4, 3.1, -0.6)
end

-- 피에로 (놀이동산 괴담): 하얀 얼굴, 찢어진 미소, 무지개 가발, 물방울 옷, 풍선
function Kinds.clown(add)
	local suitA, suitB = C3(200, 40, 60), C3(250, 220, 60)
	add(BALL, V(2.2, 2.6, 1.8), V(0, 0, 0), suitA)
	for i, p in { V(0.5, 0.5, -0.88), V(-0.5, -0.4, -0.88), V(0.3, -0.9, -0.85), V(-0.6, 0.7, -0.8) } do
		add(BALL, V(0.4, 0.4, 0.15), p, if i % 2 == 0 then suitB else C3(60, 180, 255))
	end
	add(CYL, V(0.5, 2.2, 2.2), rot(0, 0, 90, V(0, 1.3, 0)), WHITE) -- 러플 칼라
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		add(BALL, V(0.7, 0.4, 0.7), V(math.cos(a) * 1.05, 1.3, math.sin(a) * 1.05), if k % 2 == 0 then WHITE else C3(230, 230, 240))
	end
	add(BALL, V(1.8, 1.9, 1.7), V(0, 2.3, 0), C3(250, 248, 245)) -- 하얀 얼굴
	add(BALL, V(0.55, 0.55, 0.55), V(0, 2.25, -0.88), C3(230, 20, 30)) -- 빨간 코
	-- 찢어진 미소 (괴담스럽게 길고 날카로운 이)
	add(BLOCK, V(1.3, 0.25, 0.1), V(0, 1.8, -0.82), C3(160, 0, 20))
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.4, 0.2, 0.1), rot(0, 0, sx * 30, V(sx * 0.75, 1.95, -0.78)), C3(160, 0, 20))
	end
	for k = -2, 2 do
		add(WEDGE, V(0.08, 0.18, 0.08), rot(180, 0, 0, V(k * 0.22, 1.86, -0.86)), WHITE)
	end
	-- 눈 (검은 다이아 화장 + 빛나는 눈동자)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.35, 0.6, 0.08), rot(0, 0, 45, V(sx * 0.4, 2.6, -0.82)), C3(30, 30, 60))
	end
	eyes(add, 2.6, -0.86, 0.4, 0.22, C3(255, 40, 40), true)
	-- 무지개 고수머리
	local wig = { C3(255, 60, 60), C3(255, 160, 40), C3(80, 200, 255), C3(160, 90, 255) }
	for k = 0, 5 do
		local sx = if k < 3 then -1 else 1
		add(BALL, V(0.9, 0.9, 0.9), V(sx * (0.9 + (k % 3) * 0.2), 2.6 + (k % 3) * 0.35, 0.2 - (k % 3) * 0.2), wig[k % 4 + 1])
	end
	add(BLOCK, V(0.9, 0.9, 0.9), rot(0, 45, 0, V(0, 3.4, 0)), BLACK) -- 작은 중절모
	add(CYL, V(0.1, 1.4, 1.4), rot(0, 0, 90, V(0, 2.95, 0)), BLACK)
	for _, sx in { -1, 1 } do
		add(BALL, V(0.6, 1.6, 0.6), rot(0, 0, sx * 20, V(sx * 1.25, 0.1, 0)), suitA)
		add(BALL, V(0.55, 0.55, 0.55), V(sx * 1.5, -0.7, 0), WHITE) -- 장갑
		add(BALL, V(0.7, 1.4, 0.7), V(sx * 0.5, -1.7, 0), suitB)
		add(BALL, V(0.8, 0.5, 1.6), V(sx * 0.55, -2.4, -0.4), C3(230, 20, 30)) -- 큰 신발
	end
	-- 풍선 (왼손, 두둥실 흔들림)
	local balAnim = { kind = "balloon", speed = 2.8, amp = 0.25 }
	add(BLOCK, V(0.05, 3, 0.05), V(-1.5, 0.9, 0), WHITE, nil, { anim = balAnim })
	local balloon = add(BALL, V(1.2, 1.4, 1.2), V(-1.5, 3.1, 0), C3(230, 20, 30), Enum.Material.Glass, { Transparency = 0.1, anim = balAnim })
	glowLight(balloon, C3(255, 80, 80), 8, 1)
	return V(1.5, 0.3, -0.8)
end

-- 낡은 토끼 마스코트 (놀이동산 괴담): 분홍 털, 찢어진 귀, 단추 눈, 꿄매단 입
function Kinds.bunny(add)
	local fur, dirt, inner = C3(230, 170, 190), C3(170, 120, 135), C3(255, 210, 220)
	add(BALL, V(2.4, 2.8, 2), V(0, 0, 0), fur)
	add(BALL, V(1.5, 1.8, 0.4), V(0, -0.1, -0.85), inner) -- 배
	add(BLOCK, V(0.3, 0.6, 0.1), V(0.3, 0.3, -1.06), dirt) -- 헝기
	add(BALL, V(2.2, 2, 2), V(0, 2.3, 0), fur)
	for _, sx in { -1, 1 } do
		add(CYL, V(0.12, 0.6, 0.6), rot(0, 90, 0, V(sx * 0.45, 2.55, -0.98)), BLACK) -- 단추 눈
		add(BLOCK, V(0.4, 0.06, 0.06), rot(0, 0, 45, V(sx * 0.45, 2.55, -1.05)), C3(200, 200, 200))
		add(BLOCK, V(0.4, 0.06, 0.06), rot(0, 0, -45, V(sx * 0.45, 2.55, -1.05)), C3(200, 200, 200))
	end
	-- 오른쪽 귀는 꼿꼿, 왼쪽 귀는 꺾임
	add(BALL, V(0.6, 2.4, 0.4), rot(0, 0, -8, V(0.55, 4.2, 0)), fur)
	add(BALL, V(0.35, 1.8, 0.1), rot(0, 0, -8, V(0.55, 4.2, -0.2)), inner)
	add(BALL, V(0.6, 1.2, 0.4), rot(0, 0, 40, V(-0.8, 3.5, 0)), fur)
	add(BALL, V(0.6, 1.4, 0.4), rot(0, 0, 120, V(-1.5, 3.4, 0)), dirt)
	-- 꿄매단 입
	add(BLOCK, V(1.1, 0.08, 0.08), V(0, 1.85, -0.98), C3(80, 10, 20))
	for k = -2, 2 do
		add(BLOCK, V(0.05, 0.3, 0.05), V(k * 0.22, 1.85, -1.0), BLACK)
	end
	add(BALL, V(0.3, 0.25, 0.25), V(0, 2.1, -1.0), C3(255, 120, 150))
	for _, sx in { -1, 1 } do
		add(BALL, V(0.7, 1.8, 0.7), rot(0, 0, sx * 25, V(sx * 1.35, 0.1, 0)), fur)
		add(BALL, V(0.9, 1.4, 0.9), V(sx * 0.6, -1.8, 0), fur)
		add(BALL, V(1, 0.5, 1.5), V(sx * 0.6, -2.5, -0.3), dirt)
	end
	add(BALL, V(0.8, 0.8, 0.8), V(0, -0.6, 1.0), WHITE) -- 꼬리
	-- 깨진 가슴 속의 빨간 빛
	local core = add(BALL, V(0.5, 0.5, 0.2), V(-0.4, 0.6, -0.95), C3(255, 40, 40), NEON)
	glowLight(core, C3(255, 40, 40), 8, 1.5)
	return V(0, 2, -1.1)
end

-- 대왕 광대 (놀이동산 보스): 잭인더박스 상자에서 튀어나온 거대 광대 머리 + 스프링, 방울 모자, 풍선 다발
function Kinds.jester(add)
	local boxA, boxB = C3(120, 40, 160), C3(250, 200, 50)
	-- 상자
	add(BLOCK, V(6, 4.4, 6), V(0, -4.2, 0), boxA)
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.3, 4.5, 6.1), V(sx * 3, -4.2, 0), boxB)
		add(BLOCK, V(6.1, 4.5, 0.3), V(0, -4.2, sx * 3), boxB)
	end
	add(BLOCK, V(1.6, 1.6, 0.1), rot(0, 0, 45, V(0, -4.2, -3.1)), C3(230, 30, 40)) -- 다이아 문양
	add(BLOCK, V(6, 0.3, 6), rot(-70, 0, 0, V(0, -0.5, 4.6)), boxA) -- 열린 뚜껑
	-- 스프링
	for i = 0, 6 do
		add(CYL, V(0.35, 2.6, 2.6), rot(0, 0, 90, V(math.sin(i) * 0.2, -1.8 + i * 0.55, 0)), C3(170, 170, 180), METAL)
	end
	-- 거대한 얼굴
	add(BALL, V(5.2, 5.4, 4.8), V(0, 3.6, 0), C3(250, 246, 240))
	add(CYL, V(1, 5.8, 5.8), rot(0, 0, 90, V(0, 1.2, 0)), WHITE) -- 러플
	for k = 0, 11 do
		local a = k / 12 * math.pi * 2
		add(BALL, V(1.4, 0.9, 1.4), V(math.cos(a) * 2.8, 1.2, math.sin(a) * 2.8), if k % 2 == 0 then C3(230, 30, 40) else WHITE)
	end
	add(BALL, V(1.3, 1.3, 1.3), V(0, 3.5, -2.45), C3(230, 20, 30), NEON) -- 빛나는 코
	-- 찢어진 거대 미소 + 날카로운 이
	add(BLOCK, V(3.4, 0.8, 0.3), V(0, 2.1, -2.25), C3(80, 0, 10))
	for _, sx in { -1, 1 } do
		add(BLOCK, V(1.4, 0.5, 0.3), rot(0, sx * 20, sx * 30, V(sx * 2.0, 2.55, -2.0)), C3(80, 0, 10))
	end
	for k = -3, 3 do
		add(WEDGE, V(0.2, 0.45, 0.2), rot(180, 0, 0, V(k * 0.45, 2.4, -2.38)), WHITE)
		add(WEDGE, V(0.2, 0.4, 0.2), V(k * 0.45 + 0.2, 1.85, -2.38), WHITE)
	end
	-- 눈: 검은 화장 + 불타는 눈동자 + 울부짖은 눈석
	for _, sx in { -1, 1 } do
		add(BLOCK, V(0.9, 1.6, 0.2), rot(0, 0, 45, V(sx * 1.1, 4.4, -2.25)), C3(40, 20, 80))
		add(BLOCK, V(1.2, 0.25, 0.2), rot(0, 0, sx * -25, V(sx * 1.1, 5.4, -2.2)), BLACK)
		add(BLOCK, V(0.15, 0.9, 0.1), V(sx * 1.1, 3.6, -2.3), C3(40, 20, 80)) -- 눈물 자국
	end
	eyes(add, 4.4, -2.35, 1.1, 0.7, C3(255, 230, 40), true)
	-- 광대 모자 (3갈래 + 방울)
	add(BALL, V(5.4, 1.6, 4.8), V(0, 6, 0), C3(120, 40, 160))
	for k, info in { { -1, C3(230, 30, 40) }, { 0, C3(250, 200, 50) }, { 1, C3(60, 180, 255) } } do
		local sx = info[1]
		add(BLOCK, V(1.3, 3.2, 1.3), rot(0, 0, sx * -40, V(sx * 1.6, 7.6, 0)), info[2])
		local bell = add(BALL, V(0.9, 0.9, 0.9), V(sx * 3.0, 8.6 - (if sx == 0 then -0.5 else 0), 0), GOLD, NEON)
		if k == 2 then
			glowLight(bell, C3(255, 220, 80), 14)
		end
	end
	-- 가짜 손 (큰 흰 장갑)
	for _, sx in { -1, 1 } do
		local jArm = { kind = if sx < 0 then "armL" else "armR", speed = 3.2, amp = 0.35 }
		add(CYL, V(3, 0.5, 0.5), rot(0, 0, sx * -30, V(sx * 3.2, 1, -0.5)), C3(170, 170, 180), METAL, { anim = jArm })
		add(BALL, V(1.6, 1.8, 1.4), V(sx * 4.4, 2, -0.8), WHITE, nil, { anim = jArm })
	end
	-- 풍선 다발
	local cols = { C3(255, 60, 80), C3(80, 200, 255), C3(255, 220, 60), C3(150, 255, 120), C3(200, 100, 255) }
	for i = 1, 5 do
		local a = (i - 3) * 0.45
		local bAnim = { kind = "balloon", speed = 2.6, amp = 0.3, phase = i * 0.7 }
		add(BLOCK, V(0.05, 4, 0.05), rot(0, 0, math.deg(a), V(-4.4 + math.sin(a) * 2, 4, -0.8)), WHITE, nil, { anim = bAnim })
		add(BALL, V(1.3, 1.5, 1.3), V(-4.4 + math.sin(a) * 4, 6 + math.cos(a) * 0.5, -0.8), cols[i], Enum.Material.Glass, { Transparency = 0.1, anim = bAnim })
	end
	local core = add(BALL, V(1, 1, 1), V(0, 3.6, 2.2), C3(255, 60, 200), NEON)
	aura(core, C3(255, 120, 220), 14, 1.4)
	glowLight(core, C3(255, 80, 200), 24, 2)
	return V(0, 2.2, -2.8)
end

function MonsterModels.build(kind: string, cf: CFrame, scale: number, name: string?): (Model, BasePart, Attachment)
	local model = Instance.new("Model")
	model.Name = name or kind
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = V(1, 1, 1) * scale
	root.CFrame = cf
	root.Anchored = true
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root
	local add = builder(model, root, cf, scale)
	local fn = Kinds[kind] or Kinds.octopus
	local boss = scale >= 3
	local mpos = fn(add, boss)
	local muzzle = Instance.new("Attachment")
	muzzle.Name = "Muzzle"
	muzzle.Position = mpos * scale
	muzzle.Parent = root
	local puff = Instance.new("ParticleEmitter")
	puff.Name = "Puff"
	puff.Texture = "rbxasset://textures/particles/smoke_main.dds"
	puff.Size = NumberSequence.new(0.6 * scale, 2 * scale)
	puff.Transparency = NumberSequence.new(0.2, 1)
	puff.Lifetime = NumberRange.new(0.4, 0.7)
	puff.Speed = NumberRange.new(4, 8)
	puff.SpreadAngle = Vector2.new(30, 30)
	puff.EmissionDirection = Enum.NormalId.Front
	puff.Rate = 0
	puff.Parent = muzzle
	local snd = Instance.new("Sound")
	snd.Name = "ShootSound"
	snd.SoundId = Config.Sounds.InkShoot
	snd.RollOffMaxDistance = 220
	snd.Volume = 0.9
	snd.Parent = root
	if boss then
		local roar = Instance.new("Sound")
		roar.Name = "RoarSound"
		roar.SoundId = Config.Sounds.Roar
		roar.RollOffMaxDistance = 600
		roar.Volume = 1.2
		roar.Parent = root
	end
	-- 몬스터별 은은한 상시 오라/환경 파티클 (생동감 강화)
	local AMBIENT_COLOR = {
		anubis = C3(90, 220, 255), pharaoh = C3(245, 200, 95), scorpion = C3(230, 190, 90), sphinx = C3(90, 240, 255),
		yeti = C3(210, 240, 255), bigyeti = C3(170, 230, 255),
		octopus = C3(210, 120, 200), giantocto = C3(140, 220, 255), eel = C3(255, 240, 70),
		lizard = C3(120, 235, 80), lizardking = C3(100, 255, 120),
		drone = C3(0, 255, 240), dragon = C3(210, 80, 255),
		imp = C3(255, 120, 30), satan = C3(255, 90, 25), hellbeast = C3(255, 100, 20), cerberus = C3(255, 110, 20),
		robot = C3(255, 210, 60), titan = C3(100, 220, 255),
		skeleton = C3(180, 230, 210), ghostcaptain = C3(120, 255, 210),
		alien = C3(140, 255, 140), mothership = C3(120, 210, 255),
		gummy = C3(255, 160, 220), jellyking = C3(255, 130, 210),
		clown = C3(255, 90, 150), bunny = C3(255, 70, 90), jester = C3(220, 90, 255),
	}
	local ambCol = AMBIENT_COLOR[kind] or C3(255, 220, 140)
	local amb = Instance.new("ParticleEmitter")
	amb.Name = "AmbientAura"
	amb.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	amb.Color = ColorSequence.new(Color3.new(1, 1, 1), ambCol)
	amb.LightEmission = 0.85
	amb.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35 * scale), NumberSequenceKeypoint.new(0.5, 0.65 * scale), NumberSequenceKeypoint.new(1, 0) })
	amb.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(0.3, 0.25), NumberSequenceKeypoint.new(1, 1) })
	amb.Lifetime = NumberRange.new(1.0, 1.8)
	amb.Speed = NumberRange.new(1.2 * scale, 2.8 * scale)
	amb.SpreadAngle = Vector2.new(180, 180)
	amb.Acceleration = Vector3.new(0, 2.5, 0)
	amb.Rate = if boss then 14 else 6
	amb.Parent = root
	local chargeLight = Instance.new("PointLight")
	chargeLight.Name = "ChargeLight"
	chargeLight.Color = ambCol
	chargeLight.Range = 14 * scale
	chargeLight.Brightness = 0
	chargeLight.Parent = muzzle

	model:SetAttribute("Kind", kind)
	model:SetAttribute("AccentColor", ambCol)
	return model, root, muzzle
end

return MonsterModels
