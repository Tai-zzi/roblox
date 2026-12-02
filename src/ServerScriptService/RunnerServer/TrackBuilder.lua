-- ServerScriptService/RunnerServer/TrackBuilder (v3)
-- 맵 설계도(MapLayouts.get(id)) → Workspace.RunnerMap 에 실제 맵 생성
--   중심선은 TrackMath(좌/우회전) → Config.trackPoint/trackCFrame 이 자동으로 굽은 길을 따름
--   Track    : 발판 / 석주 / 다리 / 동굴 / 장애물 / 마커
--   Scenery  : 바닥(내리막은 경사) / 건물 / 소품 / 구름 / 랜드마크
--   Monsters : 테마 몬스터(RunnerMonster) / 보스(RunnerBoss) / 도전모드 추격 보스(Chaser)
--   SkyGate  : 출발 하늘 문 (공용)
-- 로비/조명/스폰/베이스플레이트는 협업자 영역이라 건드리지 않음

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Config = require(ReplicatedStorage:WaitForChild("RunnerShared"):WaitForChild("Config"))
local Catalog = require(ReplicatedStorage:WaitForChild("RunnerShared"):WaitForChild("MapCatalog"))
local TrackMath = Config.TrackMath
local MapLayouts = require(script.Parent:WaitForChild("MapLayouts"))
local MonsterModels = require(script.Parent:WaitForChild("MonsterModels"))

local Tags, CG = Config.Tags, Config.CollisionGroups
local BASE_Y = Config.TRACK_ORIGIN.Y
local V = Vector3.new
local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
local NEON, SMOOTH, METAL = Enum.Material.Neon, Enum.Material.SmoothPlastic, Enum.Material.Metal
local SLAB_T = 3
local SUB = 8 -- 커브 구간 발판 분할 길이

local C = {
	gold = Color3.fromRGB(232, 184, 64),
	turquoise = Color3.fromRGB(56, 196, 190),
	lapis = Color3.fromRGB(38, 78, 168),
	boost = Color3.fromRGB(50, 235, 255),
	pad = Color3.fromRGB(255, 90, 200),
	checkpoint = Color3.fromRGB(70, 225, 150),
	hurdle = Color3.fromRGB(200, 70, 60),
	bar = Color3.fromRGB(205, 120, 50),
	wall = Color3.fromRGB(120, 92, 200),
	sucker = Color3.fromRGB(245, 170, 200),
	item = Color3.fromRGB(255, 210, 60),
}

local TrackBuilder = {}
local theme = MapLayouts.Themes.desert
local layout = nil
local made = 0

---------------------------------------------------------------- helpers

local function newPart(parent: Instance?, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = SMOOTH
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	made += 1
	if made % 80 == 0 then
		task.wait()
	end
	return p
end

local function decor(p: BasePart): BasePart
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local function trigger(p: BasePart)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = true
end

local function signText(part: BasePart, text: string, faces: { Enum.NormalId }, color: Color3?)
	for _, face in faces do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 40
		local lbl = Instance.new("TextLabel")
		lbl.Name = "Label"
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.FredokaOne
		lbl.TextScaled = true
		lbl.TextColor3 = color or Color3.new(1, 1, 1)
		lbl.Text = text
		lbl.Parent = sg
		sg.Parent = part
	end
end

local function trimMat(): Enum.Material
	return if theme.glow then NEON else SMOOTH
end

-- 경로 기준 CFrame (진행 방향을 바라봄): 거리 d, 경로 중심에서 latOff, 표면에서 hOff
local function pathCF(L, d: number, latOff: number?, hOff: number?)
	local lat, h, w = L.sample(d)
	return Config.trackCFrame(d, lat + (latOff or 0), h + (hOff or 0)), w, lat, h
end

-- 바닥(지형) 높이: 내리막 맵은 트랙을 따라 내려가는 산비탈
local function groundY(d: number): number
	if layout and layout.downhill then
		local _, h = layout.sample(d)
		return math.max(-480, BASE_Y + h - 140)
	end
	return 0
end

local function surfaceY(d: number): number
	local _, h = layout.sample(d)
	return BASE_Y + h
end

-- 월드 위치가 트랙(발판)에서 margin 보다 멀리 있나
local function clearOfTrack(pos: Vector3, margin: number): boolean
	local d, lat = TrackMath.project(pos)
	local clat, _, w = layout.sample(d)
	return math.abs(lat - clat) > w / 2 + margin
end

---------------------------------------------------------------- props (테마 소품)

local Props = {}
function Props.palm(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Palm"
	local cf = CFrame.new(base) * CFrame.Angles(math.rad(rng:NextNumber(-8, 8)), rng:NextNumber(0, 6.28), 0)
	newPart(m, { Name = "Trunk", Size = V(1.4, 12 * s, 1.4), CFrame = cf * CFrame.new(0, 6 * s, 0), Color = Color3.fromRGB(140, 98, 58), Material = Enum.Material.Wood })
	for i = 1, 6 do
		decor(newPart(m, { Name = "Leaf", Size = V(1.8, 0.3, 8 * s), CFrame = cf * CFrame.new(0, 12 * s, 0) * CFrame.Angles(0, i * 1.05, 0) * CFrame.Angles(math.rad(-25), 0, 0) * CFrame.new(0, 0, -3.6 * s), Color = Color3.fromRGB(70, 152, 64), Material = Enum.Material.Grass }))
	end
	m.Parent = parent
end
function Props.pine(parent, base: Vector3, s: number)
	local m = Instance.new("Model")
	m.Name = "Pine"
	newPart(m, { Name = "Trunk", Size = V(1.4, 4 * s, 1.4), CFrame = CFrame.new(base + V(0, 2 * s, 0)), Color = Color3.fromRGB(110, 80, 50), Material = Enum.Material.Wood })
	for i = 0, 2 do
		local r = (7 - i * 2) * s
		newPart(m, { Name = "Leaves", Shape = BALL, Size = V(r, r * 0.9, r), CFrame = CFrame.new(base + V(0, (4 + i * 3.2) * s, 0)), Color = if i == 2 then Color3.new(1, 1, 1) else Color3.fromRGB(46, 120, 70), Material = Enum.Material.Grass })
	end
	m.Parent = parent
end
function Props.lamp(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "NeonSign"
	newPart(m, { Name = "Pole", Size = V(0.8, 8 * s, 0.8), CFrame = CFrame.new(base + V(0, 4 * s, 0)), Color = Color3.fromRGB(40, 40, 50), Material = METAL })
	local colors = { Color3.fromRGB(0, 255, 240), Color3.fromRGB(255, 60, 200), Color3.fromRGB(255, 230, 0) }
	decor(newPart(m, { Name = "Sign", Size = V(6 * s, 2.4 * s, 0.4), CFrame = CFrame.new(base + V(0, 8.5 * s, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Color = colors[rng:NextInteger(1, 3)], Material = NEON }))
	m.Parent = parent
end
function Props.crystal(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Crystal"
	for _ = 1, 3 do
		local h = rng:NextNumber(4, 9) * s
		decor(newPart(m, { Name = "Shard", Size = V(1.6 * s, h, 1.6 * s), CFrame = CFrame.new(base + V(rng:NextNumber(-2, 2), h / 2, rng:NextNumber(-2, 2))) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6), rng:NextNumber(-0.3, 0.3)), Color = theme.accent, Material = NEON, Transparency = 0.15 }))
	end
	m.Parent = parent
end
function Props.rock(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "LavaRock"
	newPart(m, { Name = "Rock", Size = V(5 * s, 6 * s, 5 * s), CFrame = CFrame.new(base + V(0, 3 * s, 0)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6), 0.2), Color = Color3.fromRGB(50, 40, 40), Material = Enum.Material.Basalt })
	decor(newPart(m, { Name = "Glow", Shape = BALL, Size = V(2.5, 2.5, 2.5) * s, CFrame = CFrame.new(base + V(0, 6.4 * s, 0)), Color = Color3.fromRGB(255, 120, 20), Material = NEON }))
	m.Parent = parent
end
function Props.gear(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Gear"
	local cf = CFrame.new(base + V(0, 6 * s, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	newPart(m, { Name = "Wheel", Shape = CYL, Size = V(1.5, 10 * s, 10 * s), CFrame = cf, Color = Color3.fromRGB(180, 140, 60), Material = METAL })
	for i = 0, 3 do
		decor(newPart(m, { Name = "Tooth", Size = V(1.6, 12 * s, 1.8 * s), CFrame = cf * CFrame.Angles(i * math.pi / 4, 0, 0), Color = Color3.fromRGB(150, 115, 50), Material = METAL }))
	end
	m.Parent = parent
end
function Props.mast(parent, base: Vector3, s: number)
	local m = Instance.new("Model")
	m.Name = "Mast"
	newPart(m, { Name = "Pole", Size = V(1.2, 16 * s, 1.2), CFrame = CFrame.new(base + V(0, 8 * s, 0)), Color = Color3.fromRGB(110, 75, 40), Material = Enum.Material.Wood })
	decor(newPart(m, { Name = "Sail", Size = V(9 * s, 7 * s, 0.3), CFrame = CFrame.new(base + V(0, 10 * s, 0)), Color = Color3.fromRGB(245, 240, 225), Material = Enum.Material.Fabric }))
	decor(newPart(m, { Name = "Flag", Size = V(2.4, 1.4, 0.2), CFrame = CFrame.new(base + V(1.2, 16.5 * s, 0)), Color = Color3.fromRGB(25, 25, 25) }))
	m.Parent = parent
end
function Props.lollipop(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Lollipop"
	newPart(m, { Name = "Stick", Size = V(0.7, 10 * s, 0.7), CFrame = CFrame.new(base + V(0, 5 * s, 0)), Color = Color3.new(1, 1, 1) })
	local colors = { Color3.fromRGB(255, 90, 150), Color3.fromRGB(120, 200, 255), Color3.fromRGB(255, 220, 90) }
	newPart(m, { Name = "Candy", Shape = CYL, Size = V(1.2, 7 * s, 7 * s), CFrame = CFrame.new(base + V(0, 11 * s, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Color = colors[rng:NextInteger(1, 3)] })
	m.Parent = parent
end

-- 놀이공원: 줄무늬 천막 + 깃발
function Props.tent(parent, base: Vector3, s: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Tent"
	local cols = { Color3.fromRGB(225, 50, 75), Color3.fromRGB(120, 50, 160), Color3.fromRGB(40, 150, 220) }
	local c = cols[rng:NextInteger(1, 3)]
	local r = 9 * s
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		newPart(m, { Name = "TentWall", Size = V(r * 0.8, 6 * s, 0.6), CFrame = CFrame.new(base + V(math.cos(a) * r * 0.95, 3 * s, math.sin(a) * r * 0.95)) * CFrame.Angles(0, -a + math.pi / 2, 0), Color = if k % 2 == 0 then c else Color3.fromRGB(250, 240, 230) })
	end
	for i = 0, 3 do
		local rr = r * 2.1 * (1 - i / 4)
		decor(newPart(m, { Name = "TentRoof", Shape = CYL, Size = V(1.8 * s, rr, rr), CFrame = CFrame.new(base + V(0, (6.6 + i * 1.7) * s, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = if i % 2 == 0 then c else Color3.fromRGB(250, 240, 230) }))
	end
	decor(newPart(m, { Name = "Flag", Size = V(0.3, 4 * s, 0.3), CFrame = CFrame.new(base + V(0, 15 * s, 0)), Color = Color3.fromRGB(255, 210, 60), Material = NEON }))
	m.Parent = parent
end

local function prop(parent, base: Vector3, s: number, rng: Random)
	local fn = Props[theme.prop] or Props.palm
	fn(parent, base, s, rng)
end

---------------------------------------------------------------- track pieces

local function slabBetween(parent, d0, lat0, h0, w0, d1, lat1, h1, w1, k: number, name: string)
	local p0 = Config.trackPoint(d0, lat0, h0)
	local p1 = Config.trackPoint(d1, lat1, h1)
	local len = (p1 - p0).Magnitude
	if len < 0.05 then
		return
	end
	local w = (w0 + w1) / 2
	local f0 = Config.trackAxes(d0)
	local f1 = Config.trackAxes(d1)
	local turn = math.acos(math.clamp(f0:Dot(f1), -1, 1))
	local overlap = w / 2 * math.tan(turn / 2) * 2 + 0.6 -- 커브 바깥쪽 틈 메우기
	local cf = CFrame.lookAt((p0 + p1) / 2, p1) * CFrame.new(0, -SLAB_T / 2, 0)
	local part = newPart(parent, { Name = name, Size = V(w, SLAB_T, len + overlap), CFrame = cf, Color = if k % 2 == 0 then theme.floorA else theme.floorB, Material = theme.floorMat })
	CollectionService:AddTag(part, Tags.Ground)
	for _, side in { -1, 1 } do
		decor(newPart(parent, { Name = "EdgeTrim", Size = V(0.8, 0.3, len + overlap), CFrame = cf * CFrame.new(side * (w / 2 - 0.4), SLAB_T / 2 + 0.15, 0), Color = theme.trim, Material = trimMat() }))
	end
end

-- 노드 a→b 발판. 커브(중심선 방향 변화)가 있으면 SUB 길이로 나눠 만듦
local function slab(parent, a, b, k: number, name: string)
	local f0 = Config.trackAxes(a.d)
	local f1 = Config.trackAxes(b.d)
	local fm = Config.trackAxes((a.d + b.d) / 2)
	local curved = f0:Dot(f1) < 0.9998 or f0:Dot(fm) < 0.9998
	local n = if curved then math.max(1, math.ceil((b.d - a.d) / SUB)) else 1
	for i = 0, n - 1 do
		local t0, t1 = i / n, (i + 1) / n
		local function at(t: number)
			return a.d + (b.d - a.d) * t, a.lat + (b.lat - a.lat) * t, a.h + (b.h - a.h) * t, a.w + (b.w - a.w) * t
		end
		local d0, l0, h0, w0 = at(t0)
		local d1, l1, h1, w1 = at(t1)
		slabBetween(parent, d0, l0, h0, w0, d1, l1, h1, w1, k, name)
	end
end

local function pillar(parent, d: number, lat: number, h: number, w: number)
	local gy = groundY(d)
	local p = Config.trackPoint(d, lat, h - SLAB_T)
	local height = p.Y - gy
	if height < 4 then
		return
	end
	local dia = math.clamp(w * 0.3, 4, 9)
	newPart(parent, { Name = "Pillar", Shape = CYL, Size = V(height, dia, dia), CFrame = CFrame.new(V(p.X, gy + height / 2, p.Z)) * CFrame.Angles(0, 0, math.pi / 2), Color = theme.pillar, Material = theme.floorMat })
	decor(newPart(parent, { Name = "PillarCap", Size = V(dia + 2, 1.2, dia + 2), CFrame = CFrame.new(V(p.X, p.Y - 0.6, p.Z)), Color = theme.trim, Material = trimMat() }))
end

local function hurdle(parent, cf: CFrame, w: number, height: number)
	newPart(parent, { Name = "Hurdle", Size = V(w, height, 1), CFrame = cf * CFrame.new(0, height / 2, 0), Color = C.hurdle, Material = theme.floorMat })
	decor(newPart(parent, { Name = "HurdleStripe", Size = V(w, 0.5, 1.1), CFrame = cf * CFrame.new(0, height - 0.3, 0), Color = C.gold, Material = NEON }))
end

local function slideBar(parent, cf: CFrame, w: number)
	local bar = newPart(parent, { Name = "SlideBar", Size = V(w + 2, 18, 1.6), CFrame = cf * CFrame.new(0, 3.6 + 9, 0), Color = C.bar, Material = theme.floorMat, CollisionGroup = CG.SlideBar })
	CollectionService:AddTag(bar, Tags.SlideBar)
	decor(newPart(parent, { Name = "SlideBarBand", Size = V(w + 2, 0.4, 1.7), CFrame = cf * CFrame.new(0, 3.8, 0), Color = C.turquoise, Material = NEON }))
	local sign = decor(newPart(parent, { Name = "SlideBarSign", Size = V(math.min(w - 4, 16), 2.4, 1.7), CFrame = cf * CFrame.new(0, 6.4, 0), Color = theme.accent }))
	signText(sign, "SLIDE ↓", { Enum.NormalId.Back, Enum.NormalId.Front }, Color3.new(1, 1, 1))
end

local function boostPad(parent, cf: CFrame)
	cf *= CFrame.new(0, 0.12, 0)
	local pad = newPart(parent, { Name = "BoostPad", Size = V(10, 0.24, 12), CFrame = cf, Color = C.boost, Material = NEON, CanCollide = false, CanTouch = false })
	CollectionService:AddTag(pad, Tags.Boost)
	for _, z in { -3, 1.5 } do
		for _, s in { -1, 1 } do
			decor(newPart(parent, { Name = "BoostArrow", Size = V(0.7, 0.1, 4), CFrame = cf * CFrame.new(V(s * 1.41, 0.1, z - 1.5 + 1.41)) * CFrame.Angles(0, math.rad(s * 45), 0), Color = Color3.new(1, 1, 1), Material = NEON }))
		end
	end
end

local function jumpPad(parent, cf: CFrame, width: number, rise: number)
	cf *= CFrame.new(0, 0.15, 0)
	local pad = newPart(parent, { Name = "JumpPad", Size = V(width, 0.3, 8), CFrame = cf, Color = C.pad, Material = NEON, CanCollide = false, CanTouch = false })
	pad:SetAttribute("Rise", rise)
	CollectionService:AddTag(pad, Tags.JumpPad)
	local n = math.max(1, math.floor(width / 8))
	for i = 1, n do
		local x = (i - (n + 1) / 2) * (width / n)
		for _, s in { -1, 1 } do
			decor(newPart(parent, { Name = "PadChevron", Size = V(0.6, 0.12, 3.2), CFrame = cf * CFrame.new(x + s * 1.1, 0.12, 0.6) * CFrame.Angles(0, math.rad(s * 45), 0), Color = Color3.new(1, 1, 1), Material = NEON }))
		end
	end
	local att = Instance.new("Attachment")
	att.Parent = pad
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(C.pad, Color3.new(1, 1, 1))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new(0.8, 0)
	pe.Lifetime = NumberRange.new(0.6, 1)
	pe.Speed = NumberRange.new(14, 22)
	pe.SpreadAngle = Vector2.new(12, 12)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Rate = 18
	pe.Parent = att
	local sign = decor(newPart(parent, { Name = "PadSign", Size = V(math.min(width, 14), 2.2, 0.4), CFrame = cf * CFrame.new(0, 7, 4.5), Color = C.pad, Material = NEON, Transparency = 0.2 }))
	signText(sign, "▲ JUMP", { Enum.NormalId.Back }, Color3.new(1, 1, 1))
end

local function itemBox(parent, cf: CFrame)
	local box = newPart(parent, { Name = "ItemBox", Size = V(3.4, 3.4, 3.4), CFrame = cf * CFrame.new(0, 2.6, 0) * CFrame.Angles(0.6, 0.6, 0), Color = C.item, Material = Enum.Material.Glass, Transparency = 0.25, CanCollide = false, CanQuery = false, CanTouch = true })
	box:SetAttribute("BaseCFrame", box.CFrame)
	signText(box, "?", { Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right, Enum.NormalId.Top }, Color3.fromRGB(255, 90, 160))
	CollectionService:AddTag(box, Tags.ItemBox)
end

local function checkpoint(parent, L, index: number, d: number)
	local cf, w, lat, h = pathCF(L, d)
	local cp = newPart(parent, { Name = "Checkpoint" .. index, Size = V(w + 14, 14, 3), CFrame = cf * CFrame.new(0, 6, 0) })
	trigger(cp)
	cp:SetAttribute("Index", index)
	cp:SetAttribute("Distance", d)
	cp:SetAttribute("Height", h)
	cp:SetAttribute("Lateral", lat)
	CollectionService:AddTag(cp, Tags.Checkpoint)
	decor(newPart(parent, { Name = "CheckpointLine", Size = V(w, 0.1, 1), CFrame = cf * CFrame.new(0, 0.05, 0), Color = C.checkpoint, Material = NEON }))
	for _, side in { -1, 1 } do
		decor(newPart(parent, { Name = "CheckpointFlame", Size = V(1, 2.2, 1), CFrame = cf * CFrame.new(side * (w / 2 - 0.6), 1.1, 0), Color = C.checkpoint, Material = NEON }))
	end
end

local function finishLine(parent, L, d: number)
	local cf, w = pathCF(L, d)
	for _, side in { -1, 1 } do
		newPart(parent, { Name = "FinishPylon", Size = V(6, 22, 6), CFrame = cf * CFrame.new(side * (w / 2 + 3), 11, 0), Color = theme.pillar, Material = theme.floorMat })
		decor(newPart(parent, { Name = "FinishPylonCap", Size = V(6.6, 1.4, 6.6), CFrame = cf * CFrame.new(side * (w / 2 + 3), 22.7, 0), Color = C.gold, Material = METAL }))
	end
	local banner = newPart(parent, { Name = "FinishBanner", Size = V(w + 12, 4, 1.5), CFrame = cf * CFrame.new(0, 18, 0), Color = C.lapis })
	signText(banner, "FINISH", { Enum.NormalId.Back, Enum.NormalId.Front }, C.gold)
	for row = 0, 1 do
		for i = 0, math.floor(w / 4) - 1 do
			decor(newPart(parent, { Name = "FinishTile", Size = V(4, 0.1, 2), CFrame = cf * CFrame.new(-w / 2 + 2 + i * 4, 0.05, -1 + row * 2), Color = if (i + row) % 2 == 0 then Color3.fromRGB(25, 25, 25) else Color3.new(1, 1, 1) }))
		end
	end
	local fin = newPart(parent, { Name = "FinishTrigger", Size = V(w + 10, 16, 6), CFrame = cf * CFrame.new(0, 8, 0) })
	trigger(fin)
	CollectionService:AddTag(fin, Tags.Finish)
end

local function mover(parent, L, it)
	local cf = pathCF(L, it.d, it.lateral or 0)
	local p
	if it.kind == "Spin" then
		p = newPart(parent, { Name = "Spinner", Size = V(it.length or 30, 1.6, 1.6), CFrame = cf * CFrame.new(0, 1.5, 0), Color = C.hurdle, Material = theme.floorMat })
		newPart(parent, { Name = "SpinnerHub", Shape = CYL, Size = V(4, 3, 3), CFrame = cf * CFrame.new(0, 2, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = C.gold, Material = METAL })
	else
		local height = it.height or 6
		p = newPart(parent, { Name = "Slider", Size = V(it.width or 7, height, 3), CFrame = cf * CFrame.new(0, height / 2, 0), Color = C.wall, Material = theme.floorMat })
	end
	p:SetAttribute("MoverType", it.kind or "Slide")
	p:SetAttribute("BaseCFrame", p.CFrame)
	p:SetAttribute("Amplitude", it.amplitude or 8)
	p:SetAttribute("Period", it.period or 2.5)
	p:SetAttribute("Phase", it.phase or 0)
	CollectionService:AddTag(p, Tags.Mover)
	CollectionService:AddTag(p, Tags.Hazard)
end

-- 동굴 갈림길: 가운데 바위벽 + 한쪽에 더은 터널(천장·바깥벽·고드름/수정)
local function cave(parent, L, cv, rng: Random)
	local color = theme.caveColor or theme.pillar
	local mat = theme.caveMat or theme.floorMat
	local glow = theme.crystal or theme.accent
	local step = 12
	local d = cv.from
	while d < cv.to do
		local d1 = math.min(d + step, cv.to)
		local mid = (d + d1) / 2
		local len = d1 - d + 1.2
		local cf, w = pathCF(L, mid)
		local half = w / 2
		local s = cv.side
		-- 가운데 벽 (입구/출구는 조금 비움)
		if mid > cv.from + 6 and mid < cv.to - 6 then
			newPart(parent, { Name = "CaveDivider", Size = V(2.4, 12, len), CFrame = cf * CFrame.new(0, 6, 0), Color = color, Material = mat })
		end
		-- 터널 쪽 바깥벽 + 천장
		newPart(parent, { Name = "CaveWall", Size = V(3, 15, len), CFrame = cf * CFrame.new(s * (half + 1.5), 7.5, 0), Color = color, Material = mat })
		newPart(parent, { Name = "CaveCeiling", Size = V(half + 4, 3, len), CFrame = cf * CFrame.new(s * (half / 2 + 1), 13.5, 0), Color = color:Lerp(Color3.new(0, 0, 0), 0.15), Material = mat })
		-- 고드름/수정 (빛나는 장식)
		if rng:NextNumber() < 0.8 then
			local x = s * rng:NextNumber(3, half - 2)
			decor(newPart(parent, { Name = "Icicle", Size = V(0.8, rng:NextNumber(1.5, 3.5), 0.8), CFrame = cf * CFrame.new(x, 11.2, rng:NextNumber(-4, 4)), Color = glow, Material = NEON, Transparency = 0.2 }))
		end
		d = d1
	end
	-- 입구 아치 + 표지
	local cf, w = pathCF(L, cv.from)
	local arch = newPart(parent, { Name = "CaveArch", Size = V(w / 2 + 6, 4, 3), CFrame = cf * CFrame.new(cv.side * (w / 4 + 1), 16, 0), Color = color, Material = mat })
	decor(newPart(parent, { Name = "CaveSign", Size = V(10, 2.4, 0.4), CFrame = cf * CFrame.new(cv.side * (w / 4), 11, 2), Color = glow, Material = NEON }))
	signText(arch, "CAVE", { Enum.NormalId.Back }, glow)
end

-- 90° 코너: 바깥쪽 가드레일(뛰어내리지 않게) + 빛나는 화살표 표지 + 진입 'DRIFT' 간판 + 안쪽 연석(레이싱 커브)
local function cornerDecor(parent, L, it)
	local outer = -it.dir -- 우회전(dir=1)이면 바깥은 왼쪽
	local step = 6
	local d = it.from - 18
	local k = 0
	while d < it.to + 14 do
		local d1 = math.min(d + step, it.to + 14)
		local mid = (d + d1) / 2
		local cf, w = pathCF(L, mid)
		local len = (d1 - d) * (1 + (w / 2) / 44) + 0.8
		k += 1
		local rail = newPart(parent, { Name = "CornerRail", Size = V(1.2, 3.2, len), CFrame = cf * CFrame.new(outer * (w / 2 + 0.6), 1.6, 0), Color = if k % 2 == 0 then Color3.fromRGB(235, 40, 40) else Color3.new(1, 1, 1), Material = SMOOTH })
		rail.CanQuery = false
		-- 안쪽 연석(빨/흰 줄무늬 판)
		decor(newPart(parent, { Name = "Kerb", Size = V(2.4, 0.12, len), CFrame = cf * CFrame.new(-outer * (w / 2 - 1.2), 0.08, 0), Color = if k % 2 == 0 then Color3.fromRGB(235, 40, 40) else Color3.new(1, 1, 1), Material = SMOOTH }))
		d = d1
	end
	-- 바깥 벽 화살표 표지 (커브 방향)
	for i = 0, 3 do
		local dd = it.from + (it.to - it.from) * (i + 0.5) / 4
		local cf, w = pathCF(L, dd)
		local sign = decor(newPart(parent, { Name = "Chevron", Size = V(0.4, 3.4, 4), CFrame = cf * CFrame.new(outer * (w / 2 + 1.4), 4.6, 0), Color = Color3.fromRGB(255, 210, 40), Material = NEON }))
		signText(sign, if it.dir > 0 then "▶▶" else "◀◀", { Enum.NormalId.Left, Enum.NormalId.Right }, Color3.fromRGB(30, 30, 30))
	end
	-- 진입 간판
	local cf, w = pathCF(L, it.from - 30)
	local board = decor(newPart(parent, { Name = "DriftSign", Size = V(math.min(w, 18), 3, 0.5), CFrame = cf * CFrame.new(0, 9, 0), Color = Color3.fromRGB(30, 30, 40), Material = SMOOTH }))
	signText(board, (if it.dir > 0 then "↱ " else "↰ ") .. "CTRL DRIFT!", { Enum.NormalId.Back }, Color3.fromRGB(255, 220, 60))
	for _, side in { -1, 1 } do
		decor(newPart(parent, { Name = "DriftSignPole", Size = V(0.6, 9, 0.6), CFrame = cf * CFrame.new(side * math.min(w, 18) / 2, 4.5, 0), Color = Color3.fromRGB(60, 60, 70), Material = METAL }))
	end
end

local function segmentExists(path, i: number): boolean
	local a, b = path[i], path[i + 1]
	return a ~= nil and b ~= nil and not a.gap and b.d > a.d
end

local function buildTrack(map: Instance, L)
	local track = Instance.new("Folder")
	track.Name = "Track"
	track.Parent = map
	local obstacles = Instance.new("Folder")
	obstacles.Name = "Obstacles"
	obstacles.Parent = track
	local markers = Instance.new("Folder")
	markers.Name = "Markers"
	markers.Parent = track
	local supports = Instance.new("Folder")
	supports.Name = "Supports"
	supports.Parent = track

	local path = L.path
	local lastPillar = -1e9
	for i = 1, #path do
		if segmentExists(path, i) then
			slab(track, path[i], path[i + 1], i, "Slab" .. i)
		end
		local n = path[i]
		if i > 1 and segmentExists(path, i - 1) and segmentExists(path, i) then
			local pa, pb = path[i - 1], path[i + 1]
			local s0 = (n.lat - pa.lat) / (n.d - pa.d)
			local s1 = (pb.lat - n.lat) / (pb.d - n.d)
			if math.abs(s0 - s1) > 0.02 then
				local j = newPart(track, { Name = "Joint", Shape = CYL, Size = V(SLAB_T, n.w, n.w), CFrame = CFrame.new(Config.trackPoint(n.d, n.lat, n.h - SLAB_T / 2)) * CFrame.Angles(0, 0, math.pi / 2), Color = theme.floorA, Material = theme.floorMat })
				CollectionService:AddTag(j, Tags.Ground)
			end
		end
		local nextSame = path[i + 1] and path[i + 1].d == n.d
		if not nextSame and n.d - lastPillar >= 45 and (segmentExists(path, i) or segmentExists(path, i - 1)) then
			lastPillar = n.d
			pillar(supports, n.d, n.lat, n.h, n.w)
		end
	end
	for i, isl in L.islands do
		local mid = (isl.from + isl.to) / 2
		local cf = Config.trackCFrame(mid, isl.lat, isl.h - (SLAB_T + 1) / 2)
		local p = newPart(track, { Name = "Island" .. i, Size = V(isl.w, SLAB_T + 1, isl.to - isl.from), CFrame = cf, Color = theme.floorB, Material = theme.floorMat })
		CollectionService:AddTag(p, Tags.Ground)
		decor(newPart(track, { Name = "IslandTrim", Size = V(isl.w + 0.4, 0.4, isl.to - isl.from + 0.4), CFrame = cf * CFrame.new(0, -(SLAB_T + 1) / 2, 0), Color = theme.trim, Material = trimMat() }))
		pillar(supports, mid, isl.lat, isl.h - 1, isl.w * 0.6)
	end
	for bi, chain in L.bridges do
		for i = 1, #chain - 1 do
			slab(track, chain[i], chain[i + 1], i + 1, "Bridge" .. bi)
		end
	end
	local crng = Random.new(#L.id * 13)
	for _, cv in L.caves do
		cave(obstacles, L, cv, crng)
	end

	for _, it in L.items do
		local t = it.type
		if t == "boost" then
			if it.abs then
				boostPad(markers, Config.trackCFrame(it.d, it.lat, it.h))
			else
				boostPad(markers, (pathCF(L, it.d, it.lateral or 0)))
			end
		elseif t == "hurdle" then
			local cf, w = pathCF(L, it.d)
			hurdle(obstacles, cf, w, it.height or 2)
		elseif t == "slideBar" then
			local cf, w = pathCF(L, it.d)
			slideBar(obstacles, cf, w)
		elseif t == "mover" then
			mover(obstacles, L, it)
		elseif t == "jumpPad" then
			jumpPad(markers, (pathCF(L, it.d, it.lateral or 0)), it.width or 20, it.rise or 24)
		elseif t == "itemRow" then
			local _, w = pathCF(L, it.d)
			local n = math.clamp(math.floor(w / 8), 3, 6)
			for k = 1, n do
				itemBox(markers, (pathCF(L, it.d, (k - (n + 1) / 2) * (w - 6) / n)))
			end
		elseif t == "corner" then
			cornerDecor(obstacles, L, it)
		elseif t == "checkpoint" then
			checkpoint(markers, L, it.index, it.d)
		elseif t == "finish" then
			finishLine(markers, L, it.d)
		elseif t == "endWall" then
			local cf = pathCF(L, it.d)
			newPart(obstacles, { Name = "EndWall", Size = V(70, 44, 2), CFrame = cf * CFrame.new(0, 12, 0), Color = theme.pillar, Material = theme.floorMat })
		end
	end
	-- [v5] 코인 줄 (경기 중 코인 벌기): 90 마다 5개, 플레이어마다 각자 줍음 (Economy)
	local coins = Instance.new("Folder")
	coins.Name = "Coins"
	coins.Parent = track
	local crng2 = Random.new(#L.id * 31 + 7)
	local fin = L.finish or L.length
	for cd = 70, fin - 40, 90 do
		local _, w = pathCF(L, cd)
		local lat0 = crng2:NextNumber(-1, 1) * math.max(0, w / 2 - 5)
		local wave = crng2:NextNumber() < 0.4
		for k = 0, 4 do
			local dd = cd + k * 5
			local l = lat0 + (if wave then math.sin(k * 0.9) * 4 else 0)
			local cf = pathCF(L, dd, l, 2.6)
			local c = newPart(coins, { Name = "Coin", Shape = CYL, Size = V(0.35, 2.4, 2.4), CFrame = cf * CFrame.Angles(0, math.pi / 2, 0), Color = Color3.fromRGB(255, 205, 50), Material = Enum.Material.Neon, CanCollide = false, CanQuery = false, CanTouch = true })
			CollectionService:AddTag(c, "RunnerCoin")
		end
	end
	return track
end

---------------------------------------------------------------- scenery

local function stepPyramid(parent: Instance, center: Vector3, base: number, layers: number, c0: Color3, c1: Color3)
	local model = Instance.new("Model")
	model.Name = "Landmark"
	local h = base / layers * 0.75
	for i = 0, layers - 1 do
		local s = base * (1 - i / layers)
		decor(newPart(model, { Name = "Step", Size = V(s, h, s), CFrame = CFrame.new(center + V(0, h * i + h / 2, 0)), Color = c0:Lerp(c1, i / layers), Material = theme.floorMat }))
	end
	model.Parent = parent
end

local function landmark(parent: Instance, pos: Vector3, rng: Random)
	local kind = theme.landmark
	if kind == "pyramid" or kind == "peak" then
		stepPyramid(parent, pos, rng:NextNumber(110, 160), if kind == "peak" then 10 else 7, theme.pillar, if kind == "peak" then Color3.new(1, 1, 1) else theme.bldB)
	elseif kind == "tower" then
		local h = rng:NextNumber(120, 190)
		decor(newPart(parent, { Name = "Tower", Size = V(26, h, 26), CFrame = CFrame.new(pos + V(0, h / 2, 0)), Color = theme.bldA, Material = theme.floorMat }))
		for k = 1, 4 do
			decor(newPart(parent, { Name = "TowerBand", Size = V(26.6, 1.5, 26.6), CFrame = CFrame.new(pos + V(0, h * k / 5, 0)), Color = theme.trim, Material = NEON }))
		end
	elseif kind == "ferris" then
		-- 대관람차 (클라이언트가 RunnerSpin 태그로 회전)
		local R = rng:NextNumber(45, 65)
		local hub = pos + V(0, R + 12, 0)
		for _, sx in { -1, 1 } do
			decor(newPart(parent, { Name = "FerrisLeg", Size = V(3, R + 14, 3), CFrame = CFrame.new(pos + V(sx * R * 0.35, (R + 12) / 2, 0)) * CFrame.Angles(0, 0, sx * -0.33), Color = Color3.fromRGB(230, 230, 240), Material = METAL }))
		end
		local wheel = Instance.new("Model")
		wheel.Name = "FerrisWheel"
		local hubPart = decor(newPart(wheel, { Name = "Hub", Shape = CYL, Size = V(6, 8, 8), CFrame = CFrame.new(hub) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, 0, 0), Color = theme.trim, Material = NEON }))
		local cols = { Color3.fromRGB(255, 60, 80), Color3.fromRGB(80, 200, 255), Color3.fromRGB(255, 220, 60), Color3.fromRGB(150, 255, 120), Color3.fromRGB(200, 100, 255) }
		local n = 14
		for k = 0, n - 1 do
			local a = k / n * math.pi * 2
			local dir = V(math.cos(a), math.sin(a), 0)
			decor(newPart(wheel, { Name = "Spoke", Size = V(1, R, 1), CFrame = CFrame.new(hub + dir * R / 2) * CFrame.Angles(0, 0, a - math.pi / 2), Color = Color3.fromRGB(240, 240, 250), Material = METAL }))
			decor(newPart(wheel, { Name = "Rim", Size = V(2 * R * math.sin(math.pi / n) + 1, 1.6, 1.6), CFrame = CFrame.new(hub + dir * R) * CFrame.Angles(0, 0, a + math.pi / 2), Color = cols[k % #cols + 1], Material = NEON }))
			decor(newPart(wheel, { Name = "Cabin", Size = V(5, 5, 5), CFrame = CFrame.new(hub + dir * R + V(0, -3.5, 0)), Color = cols[(k + 2) % #cols + 1] }))
		end
		wheel.PrimaryPart = hubPart
		wheel:SetAttribute("SpinAxis", "Z")
		wheel:SetAttribute("SpinSpeed", 0.25)
		CollectionService:AddTag(wheel, "RunnerSpin")
		wheel.Parent = parent
	elseif kind == "planet" then
		local r = rng:NextNumber(60, 110)
		decor(newPart(parent, { Name = "Planet", Shape = BALL, Size = V(r, r, r), CFrame = CFrame.new(pos + V(0, BASE_Y + rng:NextNumber(60, 140), 0)), Color = theme.bldB }))
	elseif kind == "cake" then
		local y = 0
		for k = 0, 3 do
			local r, h = 120 - k * 26, 26
			decor(newPart(parent, { Name = "CakeLayer", Shape = CYL, Size = V(h, r, r), CFrame = CFrame.new(pos + V(0, y + h / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = if k % 2 == 0 then theme.bldA else theme.trim }))
			y += h
		end
	else
		local r = rng:NextNumber(120, 180)
		decor(newPart(parent, { Name = "Hill", Shape = BALL, Size = V(r, r * 0.7, r), CFrame = CFrame.new(pos), Color = if kind == "island" then Color3.fromRGB(236, 210, 150) else Color3.fromRGB(90, 160, 70), Material = Enum.Material.Grass }))
	end
end

local function building(parent: Instance, d0: number, d1: number, side: number, rng: Random)
	local len = d1 - d0 - rng:NextNumber(4, 12)
	local mid = (d0 + d1) / 2
	local depth = rng:NextNumber(16, 26)
	local front = rng:NextNumber(50, 64)
	local clat = layout.sample(mid)
	local lat = clat + side * (front + depth / 2)
	local p = Config.trackPoint(mid, lat, 0)
	if not clearOfTrack(p, depth / 2 + len / 2 * 0.5 + 6) then
		return -- 커브 안쪽에서 트랙과 겹치면 생략
	end
	local gy = groundY(mid)
	local top = surfaceY(mid) + rng:NextNumber(-16, 22)
	local H = top - gy
	if H < 6 then
		return
	end
	local _, f, r = TrackMath.frame(mid)
	local base = CFrame.fromMatrix(V(p.X, gy, p.Z), r, Vector3.yAxis, -f)
	local model = Instance.new("Model")
	model.Name = "Building"
	local body = theme.bldA:Lerp(theme.bldB, rng:NextNumber(0, 0.35))
	newPart(model, { Name = "Body", Size = V(depth, H, len), CFrame = base * CFrame.new(0, H / 2, 0), Color = body, Material = theme.floorMat })
	decor(newPart(model, { Name = "Roof", Size = V(depth + 2, 1.6, len + 2), CFrame = base * CFrame.new(0, H + 0.8, 0), Color = theme.bldB, Material = theme.floorMat }))
	for k = 1, 2 do
		local y = H - k * 9
		if y > 4 then
			decor(newPart(model, { Name = "Windows", Size = V(0.4, 2.4, len - 3), CFrame = base * CFrame.new(-side * (depth / 2 + 0.1), y, 0), Color = if theme.glow then theme.trim else theme.accent, Material = if theme.glow then NEON else SMOOTH }))
		end
	end
	if rng:NextNumber() < 0.6 then
		prop(model, (base * CFrame.new(0, H + 1.6, 0)).Position, rng:NextNumber(0.8, 1.2), rng)
	end
	model.Parent = parent
end

---------------------------------------------------------------- [v5] 실내 맵 (피라미드/공장/정거장/지하철/동굴/신전)
-- 트랙을 따라 양쪽 벽 + 천장 + 테마 장식. 벽/천장은 충돌 없음(점프패드 비행/지름길 방해 안 함)

local INTERIOR = {
	pyramid = { wall = Color3.fromRGB(196, 160, 105), wallMat = Enum.Material.Sandstone, ceil = Color3.fromRGB(150, 118, 76), band = { Color3.fromRGB(232, 184, 64), Color3.fromRGB(38, 78, 168) }, H = 46, light = Color3.fromRGB(255, 170, 80), torch = true, statue = { "anubis", "pharaoh" }, glowBand = false },
	factory = { wall = Color3.fromRGB(88, 92, 102), wallMat = Enum.Material.DiamondPlate, ceil = Color3.fromRGB(60, 62, 70), band = { Color3.fromRGB(255, 200, 0), Color3.fromRGB(25, 25, 25) }, H = 50, light = Color3.fromRGB(255, 240, 200), pipes = true, truss = true },
	station = { wall = Color3.fromRGB(225, 230, 240), wallMat = SMOOTH, ceil = Color3.fromRGB(190, 196, 210), band = { Color3.fromRGB(90, 200, 255), Color3.fromRGB(255, 120, 220) }, H = 40, light = Color3.fromRGB(150, 220, 255), windows = true, glowBand = true },
	subway = { wall = Color3.fromRGB(235, 235, 228), wallMat = Enum.Material.CeramicTiles, ceil = Color3.fromRGB(70, 70, 78), band = { Color3.fromRGB(0, 200, 120), Color3.fromRGB(40, 40, 50) }, H = 36, light = Color3.fromRGB(230, 255, 240), signs = true, glowBand = false },
	cavern = { wall = Color3.fromRGB(58, 34, 30), wallMat = Enum.Material.Basalt, ceil = Color3.fromRGB(40, 22, 20), band = { Color3.fromRGB(255, 90, 10), Color3.fromRGB(60, 20, 10) }, H = 52, light = Color3.fromRGB(255, 110, 30), lavafall = true, rocks = true, glowBand = true },
	temple = { wall = Color3.fromRGB(96, 108, 84), wallMat = Enum.Material.Slate, ceil = Color3.fromRGB(70, 80, 60), band = { Color3.fromRGB(220, 190, 90), Color3.fromRGB(62, 120, 52) }, H = 44, light = Color3.fromRGB(255, 190, 110), torch = true, vines = true },
}

local function buildInterior(folder: Instance, L, styleName: string, rng: Random)
	local S = INTERIOR[styleName] or INTERIOR.pyramid
	local step = 16
	local A0 = if L.arena then L.arena.from - 20 else 1e9
	local A1 = if L.arena then L.arena.to + 20 else -1e9
	local d = -20
	local k = 0
	while d < L.length + 30 do
		local d1 = d + step
		local mid = (d + d1) / 2
		local cf, w = pathCF(L, mid)
		local sy, gy = surfaceY(mid), groundY(mid)
		local drop = sy - gy + 4
		local H = S.H
		k += 1
		local inArena = mid > A0 and mid < A1
		for _, side in { -1, 1 } do
			local off = w / 2 + 16
			if side == 1 and inArena then
				off = 104 -- 보스 아레나는 넓은 홀
			end
			local len = step * (44 + off) / 44 + 1
			local wall = decor(newPart(folder, { Name = "InWall", Size = V(3, H + drop, len), CFrame = cf * CFrame.new(side * off, (H - drop) / 2, 0), Color = S.wall, Material = S.wallMat }))
			wall.CastShadow = false
			-- 장식 띠 (벽화/경고 줄무늬/네온 띠)
			for bi, by in { 3, H - 8 } do
				decor(newPart(folder, { Name = "InBand", Size = V(0.4, if bi == 1 then 2.2 else 1.4, len), CFrame = cf * CFrame.new(side * (off - 1.7), by, 0), Color = S.band[(k + bi) % 2 + 1], Material = if S.glowBand then NEON else S.wallMat }))
			end
			if S.windows and k % 2 == 0 then
				decor(newPart(folder, { Name = "StationWindow", Size = V(0.5, 12, step - 3), CFrame = cf * CFrame.new(side * (off - 1.6), 16, 0), Color = Color3.fromRGB(10, 10, 30), Material = Enum.Material.Glass, Transparency = 0.2, Reflectance = 0.3 }))
				for _ = 1, 3 do
					decor(newPart(folder, { Name = "Star", Shape = BALL, Size = V(0.4, 0.4, 0.4), CFrame = cf * CFrame.new(side * (off - 1.9), 16 + rng:NextNumber(-5, 5), rng:NextNumber(-6, 6)), Color = Color3.new(1, 1, 1), Material = NEON }))
				end
			end
			if S.pipes and k % 2 == 0 then
				for pi = 0, 1 do
					decor(newPart(folder, { Name = "Pipe", Shape = CYL, Size = V(len, 2.2, 2.2), CFrame = cf * CFrame.new(side * (off - 2.6), 12 + pi * 4, 0) * CFrame.Angles(0, math.pi / 2, 0), Color = if pi == 0 then Color3.fromRGB(180, 70, 40) else Color3.fromRGB(70, 140, 90), Material = METAL }))
				end
			end
			if S.vines and rng:NextNumber() < 0.5 then
				local vl = rng:NextNumber(8, 22)
				decor(newPart(folder, { Name = "Vine", Size = V(0.5, vl, 1.2), CFrame = cf * CFrame.new(side * (off - 1.8), H - vl / 2, rng:NextNumber(-6, 6)), Color = Color3.fromRGB(60, 140, 50), Material = Enum.Material.Grass }))
			end
			if S.rocks and rng:NextNumber() < 0.4 then
				local r = rng:NextNumber(6, 12)
				decor(newPart(folder, { Name = "CaveRock", Size = V(r, r * 1.4, r), CFrame = cf * CFrame.new(side * (off - r / 3), rng:NextNumber(0, H - 10), rng:NextNumber(-6, 6)) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0), Color = S.wall:Lerp(Color3.new(0, 0, 0), 0.2), Material = S.wallMat }))
			end
		end
		-- 천장
		local cw = (if inArena then 104 + w / 2 + 16 else w + 32) + 4
		local cshift = if inArena then (104 - (w / 2 + 16)) / 2 else 0
		local ceil = decor(newPart(folder, { Name = "InCeiling", Size = V(cw, 3, step * 1.9 + 1), CFrame = cf * CFrame.new(cshift, H + 1.5, 0), Color = S.ceil, Material = S.wallMat }))
		ceil.CastShadow = false
		if S.truss and k % 2 == 0 then
			decor(newPart(folder, { Name = "Truss", Size = V(cw, 2, 2), CFrame = cf * CFrame.new(cshift, H - 2, 0), Color = Color3.fromRGB(255, 200, 0), Material = METAL }))
		end
		if S.rocks and rng:NextNumber() < 0.5 then
			local sl = rng:NextNumber(4, 10)
			decor(newPart(folder, { Name = "Stalactite", Size = V(2, sl, 2), CFrame = cf * CFrame.new(rng:NextNumber(-w / 2 - 10, w / 2 + 10), H - sl / 2, 0) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), Color = S.ceil, Material = S.wallMat }))
		end
		-- 조명: 천장 형광등(공장/지하철/정거장) 또는 벽 횟불(피라미드/신전)
		if k % 4 == 0 then
			if S.torch then
				local side = if (k // 4) % 2 == 0 then -1 else 1
				local off = w / 2 + 14
				decor(newPart(folder, { Name = "TorchBracket", Size = V(1, 3, 1), CFrame = cf * CFrame.new(side * off, 9, 0), Color = Color3.fromRGB(80, 60, 40), Material = Enum.Material.Wood }))
				local flame = decor(newPart(folder, { Name = "TorchFlame", Shape = BALL, Size = V(1.4, 1.4, 1.4), CFrame = cf * CFrame.new(side * off, 11, 0), Color = Color3.fromRGB(255, 170, 60), Material = NEON }))
				local pe = Instance.new("ParticleEmitter")
				pe.Texture = "rbxasset://textures/particles/fire_main.dds"
				pe.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(255, 80, 20))
				pe.LightEmission = 1
				pe.Size = NumberSequence.new(1.6, 0.2)
				pe.Lifetime = NumberRange.new(0.3, 0.6)
				pe.Speed = NumberRange.new(2, 4)
				pe.Rate = 18
				pe.Parent = flame
				local pl = Instance.new("PointLight")
				pl.Color = S.light
				pl.Range = 34
				pl.Brightness = 2
				pl.Shadows = false
				pl.Parent = flame
			else
				local lamp = decor(newPart(folder, { Name = "CeilLamp", Size = V(math.min(w, 20), 0.6, 3), CFrame = cf * CFrame.new(0, H - 0.3, 0), Color = S.light, Material = NEON }))
				local sl = Instance.new("SurfaceLight")
				sl.Face = Enum.NormalId.Bottom
				sl.Color = S.light
				sl.Range = 40
				sl.Brightness = 1.5
				sl.Angle = 120
				sl.Shadows = false
				sl.Parent = lamp
			end
		end
		-- 용암 폭포 (동굴)
		if S.lavafall and k % 9 == 0 then
			local side = if rng:NextNumber() < 0.5 then -1 else 1
			local fall = decor(newPart(folder, { Name = "LavaFall", Size = V(1, H + drop, 8), CFrame = cf * CFrame.new(side * (w / 2 + 14.2), (H - drop) / 2, 0), Color = Color3.fromRGB(255, 110, 20), Material = NEON }))
			local pl = Instance.new("PointLight")
			pl.Color = S.light
			pl.Range = 40
			pl.Brightness = 2.5
			pl.Parent = fall
		end
		-- 지하철 역 간판
		if S.signs and k % 18 == 9 then
			local side = if (k // 18) % 2 == 0 then -1 else 1
			local sign = decor(newPart(folder, { Name = "StationSign", Size = V(0.4, 3.4, 14), CFrame = cf * CFrame.new(side * (w / 2 + 14), 14, 0), Color = Color3.fromRGB(0, 150, 90) }))
			signText(sign, "러너역 · RUNNER " .. (k // 18 + 1), { Enum.NormalId.Left, Enum.NormalId.Right })
		end
		-- 석상 (피라미드: 아누비스/파라오 금상)
		if S.statue and k % 22 == 11 and not inArena then
			for _, side in { -1, 1 } do
				local pos = (cf * CFrame.new(side * (w / 2 + 11), 9, 0)).Position
				local look = (cf * CFrame.new(0, 9, 0)).Position
				local kind = S.statue[(k // 22) % #S.statue + 1]
				local st = MonsterModels.build(kind, CFrame.lookAt(pos, look), 2.8, "Statue")
				for _, p in st:GetDescendants() do
					if p:IsA("BasePart") and p.Name ~= "Root" and p.Material ~= NEON then
						p.Color = p.Color:Lerp(Color3.fromRGB(232, 184, 64), 0.55)
						p.Material = METAL
					end
					if p:IsA("Sound") then
						p:Destroy()
					end
				end
				decor(newPart(folder, { Name = "StatueBase", Size = V(6, surfaceY(mid) - groundY(mid) + 2, 6), CFrame = CFrame.new(V(pos.X, (surfaceY(mid) + groundY(mid)) / 2, pos.Z)), Color = S.ceil, Material = S.wallMat }))
				st.Parent = folder
			end
		end
		d = d1
	end
end

-- [v5] 놀이공원: 트랙을 감싼 회전 네온 링 + 회전목마 (클라이언트가 RunnerSpin 태그로 회전)
local function buildCarnival(folder: Instance, L, rng: Random)
	local cols = { Color3.fromRGB(255, 60, 80), Color3.fromRGB(80, 200, 255), Color3.fromRGB(255, 220, 60), Color3.fromRGB(200, 100, 255) }
	for rd = 60, L.length - 100, 110 do
		local cf, w = pathCF(L, rd, 0, 9)
		local R = w / 2 + 7
		local ringM = Instance.new("Model")
		ringM.Name = "SpinRing"
		local hub = decor(newPart(ringM, { Name = "RingHub", Size = V(0.2, 0.2, 0.2), CFrame = cf, Transparency = 1 }))
		local n = 16
		for k = 0, n - 1 do
			local a = k / n * math.pi * 2
			if math.sin(a) > -0.55 then -- 바닥 부분은 비움
				decor(newPart(ringM, { Name = "RingSeg", Size = V(2 * R * math.sin(math.pi / n) + 0.6, 1.4, 1.4), CFrame = cf * CFrame.new(math.cos(a) * R, math.sin(a) * R, 0) * CFrame.Angles(0, 0, a + math.pi / 2), Color = cols[k % #cols + 1], Material = NEON }))
			end
		end
		ringM.PrimaryPart = hub
		ringM:SetAttribute("SpinAxis", "Z")
		ringM:SetAttribute("SpinSpeed", (if (rd // 110) % 2 == 0 then 1 else -1) * 1.2)
		ringM:SetAttribute("SpinSwing", true) -- 바닥 빈곳이 아래에 오도록 좌우로 흔들림
		CollectionService:AddTag(ringM, "RunnerSpin")
		ringM.Parent = folder
	end
	-- 회전목마 (트랙 옆)
	for cd = 200, L.length - 200, 520 do
		local side = if (cd // 520) % 2 == 0 then -1 else 1
		local _, w = pathCF(L, cd)
		local p = Config.trackPoint(cd, (layout.sample(cd)) + side * (w / 2 + 40), 0)
		local base = V(p.X, groundY(cd), p.Z)
		if clearOfTrack(base, 30) then
			local m = Instance.new("Model")
			m.Name = "Carousel"
			local plat = decor(newPart(m, { Name = "Platform", Shape = CYL, Size = V(3, 36, 36), CFrame = CFrame.new(base + V(0, 1.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = Color3.fromRGB(250, 240, 230) }))
			decor(newPart(m, { Name = "Pole", Shape = CYL, Size = V(20, 3, 3), CFrame = CFrame.new(base + V(0, 11, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = theme.trim, Material = METAL }))
			decor(newPart(m, { Name = "Canopy", Shape = CYL, Size = V(3, 40, 40), CFrame = CFrame.new(base + V(0, 21, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = Color3.fromRGB(225, 50, 75) }))
			decor(newPart(m, { Name = "CanopyTop", Shape = CYL, Size = V(4, 24, 24), CFrame = CFrame.new(base + V(0, 24, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = Color3.fromRGB(120, 50, 160) }))
			for k = 0, 7 do
				local a = k / 8 * math.pi * 2
				local hp = base + V(math.cos(a) * 13, 0, math.sin(a) * 13)
				decor(newPart(m, { Name = "HorsePole", Size = V(0.5, 18, 0.5), CFrame = CFrame.new(hp + V(0, 12, 0)), Color = theme.trim, Material = METAL }))
				local fwd = V(-math.sin(a), 0, math.cos(a))
				local hcf = CFrame.lookAt(hp + V(0, 7 + (k % 2) * 2, 0), hp + V(0, 7 + (k % 2) * 2, 0) + fwd)
				decor(newPart(m, { Name = "Horse", Size = V(1.6, 2.4, 5), CFrame = hcf, Color = cols[k % #cols + 1] }))
				decor(newPart(m, { Name = "HorseHead", Size = V(1.4, 3, 1.6), CFrame = hcf * CFrame.new(0, 1.6, -2.4) * CFrame.Angles(0.4, 0, 0), Color = cols[k % #cols + 1] }))
				decor(newPart(m, { Name = "HorseEye", Shape = BALL, Size = V(0.5, 0.5, 0.5), CFrame = hcf * CFrame.new(0, 2.4, -3), Color = Color3.fromRGB(255, 30, 30), Material = NEON }))
			end
			for k = 0, 11 do
				local a = k / 12 * math.pi * 2
				decor(newPart(m, { Name = "Bulb", Shape = BALL, Size = V(1, 1, 1), CFrame = CFrame.new(base + V(math.cos(a) * 19.5, 20, math.sin(a) * 19.5)), Color = cols[k % #cols + 1], Material = NEON }))
			end
			m.PrimaryPart = plat
			m:SetAttribute("SpinAxis", "Y")
			m:SetAttribute("SpinSpeed", 0.6)
			CollectionService:AddTag(m, "RunnerSpin")
			m.Parent = folder
		end
	end
	-- 떠다니는 풍선 묶음
	for bd = 100, L.length, 160 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local cf, w = pathCF(L, bd, 0, rng:NextNumber(14, 26))
		local c = cf * CFrame.new(side * (w / 2 + rng:NextNumber(6, 20)), 0, 0)
		if clearOfTrack(c.Position, 4) then
			for _ = 1, 4 do
				decor(newPart(folder, { Name = "FloatBalloon", Shape = BALL, Size = V(2.6, 3, 2.6), CFrame = c * CFrame.new(rng:NextNumber(-2, 2), rng:NextNumber(-1, 2), rng:NextNumber(-2, 2)), Color = cols[rng:NextInteger(1, #cols)], Material = Enum.Material.Glass, Transparency = 0.1 }))
			end
		end
	end
end

local function buildScenery(map: Instance, L)
	local folder = Instance.new("Folder")
	folder.Name = "Scenery"
	folder.Parent = map
	local rng = Random.new(#L.id * 97 + math.floor(L.length))
	-- 바닥: 중심선을 따라 250 단위 경사 판 (내리막은 산비탈처럼 내려감)
	local d = -120
	local k = 0
	while d < L.length + 60 do
		local d1 = d + 250
		local p0 = Config.trackPoint(d, 0, 0)
		local p1 = Config.trackPoint(d1, 0, 0)
		local a = V(p0.X, groundY(d), p0.Z)
		local b = V(p1.X, groundY(d1), p1.Z)
		k += 1
		newPart(folder, { Name = "Ground", Size = V(800, 4, (b - a).Magnitude + 60), CFrame = CFrame.lookAt((a + b) / 2, b) * CFrame.new(0, -2 + (k % 2) * 0.05, 0), Color = if L.indoor then (INTERIOR[L.indoor] or INTERIOR.pyramid).ceil else theme.ground, Material = if L.indoor then (INTERIOR[L.indoor] or INTERIOR.pyramid).wallMat else theme.groundMat, CanQuery = false })
		d = d1
	end
	if L.indoor then
		-- 실내 맵: 건물/구름/랜드마크 대신 벽·천장·실내 장식
		buildInterior(folder, L, L.indoor, rng)
		return
	end
	if L.themeId == "carnival" then
		buildCarnival(folder, L, rng)
	end
	-- 건물
	local A0 = if L.arena then L.arena.from - 10 else 1e9
	local A1 = if L.arena then L.arena.to + 10 else -1e9
	for _, side in { -1, 1 } do
		local bd = -20
		while bd < L.length do
			local bd1 = bd + rng:NextNumber(40, 75)
			if not (side == 1 and bd1 > A0 and bd < A1) then
				building(folder, bd, bd1, side, rng)
			end
			bd = bd1 + rng:NextNumber(10, 40)
		end
	end
	for ld = 300, L.length, 700 do
		local side = if (ld // 700) % 2 == 0 then -1 else 1
		local p = Config.trackPoint(ld, side * rng:NextNumber(180, 250), 0)
		local pos = V(p.X, groundY(ld), p.Z)
		if clearOfTrack(pos, 90) then
			landmark(folder, pos, rng)
		end
	end
	for cd = 0, L.length, 90 do
		for _ = 1, 2 do
			local r = rng:NextNumber(10, 22)
			local side = if rng:NextNumber() < 0.5 then -1 else 1
			local _, h = L.sample(cd)
			local cf = Config.trackCFrame(cd + rng:NextNumber(-40, 40), side * rng:NextNumber(30, 120), h + rng:NextNumber(-36, -14))
			if clearOfTrack(cf.Position, r) then
				decor(newPart(folder, { Name = "Cloud", Shape = BALL, Size = V(r * 1.6, r, r * 1.3), CFrame = cf, Color = theme.cloud, Transparency = 0.2 }))
			end
		end
	end
end

---------------------------------------------------------------- monsters

local function buildMonsters(map: Instance, L)
	local folder = Instance.new("Folder")
	folder.Name = "Monsters"
	folder.Parent = map

	-- 일반 몬스터: 발판 가장자리 받침대 위
	for i, spot in L.minions do
		local d, side = spot.d, spot.side
		local _, w = pathCF(L, d)
		local cf = pathCF(L, d, side * (w / 2 - 1.4))
		if spot.kind == "eel" then
			decor(newPart(folder, { Name = "WaterColumn", Shape = CYL, Size = V(4, 4.4, 4.4), CFrame = cf * CFrame.new(0, 2, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = theme.water, Material = Enum.Material.Glass, Transparency = 0.3 }))
		else
			newPart(folder, { Name = "Perch", Size = V(2, 5, 3), CFrame = cf * CFrame.new(0, 2.5, 0), Color = theme.pillar, Material = theme.floorMat })
		end
		local pos = (cf * CFrame.new(0, if spot.kind == "eel" then 1 else 6.5, 0)).Position
		local look = (pathCF(L, d - 30)).Position
		local model = MonsterModels.build(spot.kind, CFrame.lookAt(pos, V(look.X, pos.Y, look.Z)), 1, "Monster" .. i)
		model:SetAttribute("Distance", d)
		CollectionService:AddTag(model, "RunnerMonster")
		model.Parent = folder
	end

	-- 도전 모드: 출발선 뒤에서 쫓아오는 보스
	if L.challenge then
		local _, h = L.sample(0)
		local cf = Config.trackCFrame(Config.CHASE_START_D, 0, h + 9)
		local model = MonsterModels.build(theme.boss, cf, 3.2, "Chaser")
		model:SetAttribute("Distance", Config.CHASE_START_D)
		CollectionService:AddTag(model, "RunnerChaser")
		model.Parent = folder
		return
	end
	if not L.boss then
		return
	end

	-- 보스 아레나: 결승선 옆 플랫폼(물/용암/초코 호수)
	local B = L.boss
	local _, _, _, fh = pathCF(L, B.d)
	local len = L.arena.to - L.arena.from
	local mid = (L.arena.from + L.arena.to) / 2
	local topY = BASE_Y + fh - 4.5
	local gy = groundY(mid)
	local ap = Config.trackPoint(mid, 60, 0)
	local _, f, r = TrackMath.frame(mid)
	local base = CFrame.fromMatrix(V(ap.X, gy, ap.Z), r, Vector3.yAxis, -f)
	newPart(folder, { Name = "Arena", Size = V(74, topY - gy, len), CFrame = base * CFrame.new(0, (topY - gy) / 2, 0), Color = theme.pillar, Material = theme.floorMat })
	local lava = theme.groundMat == Enum.Material.CrackedLava
	decor(newPart(folder, { Name = "ArenaPool", Size = V(70, 1, len - 4), CFrame = base * CFrame.new(0, topY - gy + 0.3, 0), Color = theme.water, Material = if lava then NEON else Enum.Material.Glass, Transparency = 0.15 }))
	local rng = Random.new(5)
	for _ = 1, 5 do
		local pp = Config.trackPoint(L.arena.from + 4 + rng:NextNumber(0, len - 8), rng:NextNumber(30, 94), 0)
		prop(folder, V(pp.X, topY + 0.5, pp.Z), 1.1, rng)
	end
	local scale = if B.kind == "mothership" then 4.5 else 6
	local gPos = Config.trackPoint(B.d, 54, fh + 8)
	local gLook = Config.trackPoint(B.d, 0, fh + 6)
	local boss = MonsterModels.build(B.kind, CFrame.lookAt(gPos, V(gLook.X, gPos.Y, gLook.Z)), scale, "Boss")
	boss:SetAttribute("Distance", B.d)
	CollectionService:AddTag(boss, "RunnerBoss")
	boss.Parent = folder

	-- 내리찍는 팔/촉수/꼬리 (문어·도마뱀왕·강철거신·예티·마수)
	local armColor = ({ giantocto = Color3.fromRGB(150, 38, 92), lizardking = Color3.fromRGB(40, 110, 50), titan = Color3.fromRGB(120, 122, 132), bigyeti = Color3.fromRGB(240, 245, 255), hellbeast = Color3.fromRGB(90, 22, 20), cerberus = Color3.fromRGB(40, 90, 40) })[B.kind]
	if armColor then
		for i, d in B.slams do
			local tm = Instance.new("Model")
			tm.Name = "SlamArm" .. i
			local pivot = Config.trackCFrame(d, 25, fh + 2.2)
			local root = newPart(tm, { Name = "Root", Size = V(2, 2, 2), CFrame = pivot, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
			tm.PrimaryPart = root
			for k = 1, 10 do
				local dia = 4.4 - (k - 1) * 0.24
				local seg = newPart(tm, { Name = "Segment", Shape = CYL, Size = V(5, dia, dia), CFrame = pivot * CFrame.new(-(k - 0.5) * 4.6, 0, 0), Color = armColor, CanTouch = false, Material = if B.kind == "titan" then METAL else SMOOTH })
				seg.Anchored = false
				seg.Massless = true
				seg.CanCollide = false
				local wc = Instance.new("WeldConstraint")
				wc.Part0, wc.Part1 = root, seg
				wc.Parent = seg
				CollectionService:AddTag(seg, Tags.Hazard)
			end
			local warn = Instance.new("Highlight")
			warn.Name = "Warn"
			warn.FillColor = Color3.fromRGB(255, 40, 40)
			warn.OutlineColor = Color3.fromRGB(255, 200, 60)
			warn.FillTransparency = 0.4
			warn.Enabled = false
			warn.Parent = tm
			local slam = Instance.new("Sound")
			slam.Name = "SlamSound"
			slam.SoundId = Config.Sounds.Slam
			slam.RollOffMaxDistance = 250
			slam.Parent = root
			root:SetAttribute("SlamCFrame", pivot)
			root:SetAttribute("RaisedCFrame", pivot * CFrame.Angles(0, 0, math.rad(-80)))
			root:SetAttribute("WindupCFrame", pivot * CFrame.Angles(0, 0, math.rad(-100)))
			root:SetAttribute("SurfaceHeight", fh)
			tm.Parent = folder
			root.CFrame = root:GetAttribute("RaisedCFrame")
		end
	end
end

---------------------------------------------------------------- sky gate (공용)

local function sparkles(parent: BasePart, rate: number)
	local att = Instance.new("Attachment")
	att.Name = "SparkleAtt"
	att.Parent = parent
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "GateSparkle"
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 255, 255))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(1, 2)
	pe.Speed = NumberRange.new(2, 8)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Rate = rate
	pe.Parent = att
end

local function buildSkyGate(map: Instance)
	local gate = Instance.new("Model")
	gate.Name = "SkyGate"
	local d, h, size = Config.GATE_OFFSET, Config.GATE_HEIGHT, 24
	for _, side in { -1, 1 } do
		local door = newPart(gate, { Name = if side < 0 then "DoorLeft" else "DoorRight", Size = V(size / 2, 1, size), CFrame = Config.trackCFrame(d, side * size / 4, h - 0.5), Color = C.gold, Material = METAL })
		local hinge = door.CFrame * CFrame.new(side * size / 4, 0, 0)
		door:SetAttribute("ClosedCFrame", door.CFrame)
		door:SetAttribute("OpenCFrame", hinge * CFrame.Angles(0, 0, math.rad(-side * 105)) * CFrame.new(-side * size / 4, 0, 0))
		door:SetAttribute("OpenDirection", side)
	end
	local ring = Instance.new("Model")
	ring.Name = "Ring"
	ring.Parent = gate
	for _, side in { -1, 1 } do
		local fb = newPart(ring, { Name = "RingFB", Size = V(size + 4, 1.4, 2), CFrame = Config.trackCFrame(d + side * (size / 2 + 1), 0, h - 0.5), Color = Color3.fromRGB(255, 220, 120), Material = NEON })
		local lr = newPart(ring, { Name = "RingLR", Size = V(2, 1.4, size), CFrame = Config.trackCFrame(d, side * (size / 2 + 1), h - 0.5), Color = Color3.fromRGB(255, 220, 120), Material = NEON })
		sparkles(fb, 4)
		sparkles(lr, 4)
	end
	local light = Instance.new("PointLight")
	light.Range = 40
	light.Brightness = 3
	light.Color = Color3.fromRGB(255, 220, 140)
	light.Parent = ring:FindFirstChild("RingFB")
	for _, side in { -1, 1 } do
		newPart(gate, { Name = "GlassFB", Size = V(size + 4, 9, 1), CFrame = Config.trackCFrame(d + side * (size / 2 + 1), 0, h + 4.5), Color = Color3.fromRGB(255, 236, 190), Material = Enum.Material.Glass, Transparency = 0.82 })
		newPart(gate, { Name = "GlassLR", Size = V(1, 9, size), CFrame = Config.trackCFrame(d, side * (size / 2 + 1), h + 4.5), Color = Color3.fromRGB(255, 236, 190), Material = Enum.Material.Glass, Transparency = 0.82 })
	end
	for _, ad in { d - size / 2 - 1, d + size / 2 + 1 } do
		local R = 15
		for _, side in { -1, 1 } do
			newPart(gate, { Name = "ArchPillar", Size = V(2.4, 10, 2.4), CFrame = Config.trackCFrame(ad, side * R, h + 5), Color = C.gold, Material = METAL })
		end
		for k = 0, 12 do
			local a = math.pi * k / 12
			decor(newPart(gate, { Name = "ArchSeg", Size = V(2.4, 4.2, 2.4), CFrame = Config.trackCFrame(ad, math.cos(a) * R, h + 10 + math.sin(a) * R) * CFrame.Angles(0, 0, a), Color = C.gold, Material = METAL }))
		end
		local gem = decor(newPart(gate, { Name = "ArchGem", Shape = BALL, Size = V(3.4, 3.4, 3.4), CFrame = Config.trackCFrame(ad, 0, h + 10 + R), Color = C.turquoise, Material = NEON }))
		sparkles(gem, 6)
	end
	local sign = newPart(gate, { Name = "ArchSign", Size = V(16, 3, 1), CFrame = Config.trackCFrame(d - size / 2 - 1, 0, h + 20), Color = C.lapis })
	signText(sign, "SKY GATE", { Enum.NormalId.Back, Enum.NormalId.Front }, C.gold)
	local rng = Random.new(7)
	for i = 1, 14 do
		local side = if i % 2 == 0 then 1 else -1
		local r = rng:NextNumber(7, 15)
		decor(newPart(gate, { Name = "Cloud", Shape = BALL, Size = V(r, r, r), CFrame = Config.trackCFrame(d + rng:NextNumber(-20, 20), side * rng:NextNumber(18, 32), h - rng:NextNumber(2, 8)), Color = Color3.new(1, 1, 1), Transparency = 0.1 }))
	end
	gate.PrimaryPart = gate:FindFirstChild("DoorLeft") :: BasePart
	gate.Parent = map
end

---------------------------------------------------------------- public

function TrackBuilder.ensureCollisionGroups()
	for _, name in { CG.Sliding, CG.SlideBar, CG.Ghost } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	PhysicsService:CollisionGroupSetCollidable(CG.Sliding, CG.SlideBar, false)
	for _, other in { "Default", CG.Sliding, CG.SlideBar, CG.Ghost } do
		PhysicsService:CollisionGroupSetCollidable(CG.Ghost, other, false)
	end
end

local function getMap(): Folder
	local map = workspace:FindFirstChild(Config.MAP_NAME)
	if not map then
		map = Instance.new("Folder")
		map.Name = Config.MAP_NAME
		map.Parent = workspace
	end
	return map
end

-- 맵 id 로 전체 새로 짓기. 반환: map, layout
function TrackBuilder.build(mapId: string)
	TrackBuilder.ensureCollisionGroups()
	local L = MapLayouts.get(mapId)
	layout = L
	theme = L.theme
	TrackMath.set(L.turns, Config.TRACK_ORIGIN, L.length) -- 중심선 먼저 설정 (이후 모든 좌표가 굽은 길을 따름)
	local map = getMap()
	for _, name in { "Track", "Scenery", "Monsters", "Barriers", "Buildings" } do
		local old = map:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	map:SetAttribute("MapId", nil)
	buildTrack(map, L)
	buildMonsters(map, L)
	buildScenery(map, L)
	if not map:FindFirstChild("SkyGate") then
		buildSkyGate(map)
	end
	map:SetAttribute("MapId", L.id)
	map:SetAttribute("MapName", L.name)
	map:SetAttribute("MapMode", L.mode)
	map:SetAttribute("FinishDistance", L.finish)
	map:SetAttribute("TrackTurns", HttpService:JSONEncode(L.turns))
	return map, L
end

-- 서버 시작 시: 중심선 상태를 맞추기 위해 항상 기본 맵을 새로 짓음 (약 1초)
function TrackBuilder.ensure()
	return TrackBuilder.build(Catalog.DEFAULT)
end

return TrackBuilder
