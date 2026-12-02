-- ServerScriptService/RunnerServer/Economy
-- 코인 경제 + 로비 상점 + 코스메틱(신발/반짝이/부스터 이펙트/이단점프 이펙트) + 펫 + 런닝머신 + 맵 코인
--   저장: DataStore "SkyDashShopV1" (Studio 에서 API 접근이 꺼져 있으면 세션 동안만 유지)
--   클라이언트로는 플레이어 속성으로 복제: Coins, S_owned(JSON), S_jump/S_shoe/S_boost/S_trail/S_pet
--   구매/장착: RemoteFunction Remotes.ShopAction(action, id)
--   로비 시설은 Workspace.RunnerShopZone 에 따로 지음 (협업자 Lobby 폴더는 건드리지 않음)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Shop = require(Shared:WaitForChild("ShopCatalog"))

local V = Vector3.new
local C3 = Color3.fromRGB
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, C3(255, 60, 60)),
	ColorSequenceKeypoint.new(0.2, C3(255, 170, 40)),
	ColorSequenceKeypoint.new(0.4, C3(255, 240, 60)),
	ColorSequenceKeypoint.new(0.6, C3(80, 230, 100)),
	ColorSequenceKeypoint.new(0.8, C3(60, 160, 255)),
	ColorSequenceKeypoint.new(1, C3(180, 90, 255)),
})

local Economy = {}

local ctx: { isRacer: (Player) -> boolean, effect: RemoteEvent }? = nil
local store = nil
pcall(function()
	store = DataStoreService:GetDataStore("SkyDashShopV1")
end)

type Data = { coins: number, owned: { [string]: boolean }, eq: { [string]: string } }
local data: { [Player]: Data } = {}
local loaded: { [Player]: boolean } = {}
local dirty: { [Player]: boolean } = {}
local devs: { [Player]: boolean } = {}

-- [v5] 제작자 모드: Studio 테스트 또는 게임 제작자(그룹 게임이면 그룹 소유자)는 코인 무제한
local function isDev(p: Player): boolean
	if not Shop.DEV_UNLIMITED then
		return false
	end
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User then
		return p.UserId == game.CreatorId
	end
	local ok, rank = pcall(function()
		return p:GetRankInGroup(game.CreatorId)
	end)
	return ok and rank >= 255
end

---------------------------------------------------------------- 데이터

local function defaultData(): Data
	local d: Data = { coins = 0, owned = {}, eq = {} }
	for cat, id in Shop.Default do
		d.owned[id] = true
		d.eq[cat] = id
	end
	return d
end

local function publish(p: Player)
	local d = data[p]
	if not d then
		return
	end
	p:SetAttribute("Coins", d.coins)
	local owned = {}
	for id in d.owned do
		table.insert(owned, id)
	end
	p:SetAttribute("S_owned", HttpService:JSONEncode(owned))
	for _, c in Shop.Categories do
		p:SetAttribute(c.attr, d.eq[c.id] or Shop.Default[c.id])
	end
end

local function save(p: Player)
	if not (store and loaded[p] and data[p]) then
		return
	end
	local d = data[p]
	local owned = {}
	for id in d.owned do
		table.insert(owned, id)
	end
	pcall(function()
		store:SetAsync("u_" .. p.UserId, { coins = if devs[p] then (d.realCoins or 0) else d.coins, owned = owned, eq = d.eq })
	end)
	dirty[p] = nil
end

local function load(p: Player)
	local d = defaultData()
	if store then
		local ok, saved = false, nil
		for _ = 1, 2 do
			ok, saved = pcall(function()
				return store:GetAsync("u_" .. p.UserId)
			end)
			if ok then
				break
			end
			task.wait(1)
		end
		if ok then
			loaded[p] = true
			if type(saved) == "table" then
				d.coins = math.max(0, math.floor(tonumber(saved.coins) or 0))
				for _, id in (saved.owned or {}) do
					if Shop.ById[id] then
						d.owned[id] = true
					end
				end
				for cat, id in (saved.eq or {}) do
					if d.owned[id] and Shop.ById[id] and Shop.ById[id].cat == cat then
						d.eq[cat] = id
					end
				end
			end
		else
			warn("[Economy] 데이터를 불러오지 못했어요(이번 세션만 유지): ", saved)
		end
	end
	if isDev(p) then
		devs[p] = true
		d.coins = Shop.DEV_COINS
		p:SetAttribute("DevMode", true)
	end
	data[p] = d
	publish(p)
end

function Economy.addCoins(p: Player, n: number, reason: string?)
	local d = data[p]
	if not d or n == 0 then
		return
	end
	d.coins = math.max(0, d.coins + math.floor(n))
	if devs[p] then
		d.coins = Shop.DEV_COINS
	end
	dirty[p] = true
	p:SetAttribute("Coins", d.coins)
	if ctx and reason then
		ctx.effect:FireClient(p, "coins", n, reason)
	end
end

function Economy.coins(p: Player): number
	return if data[p] then data[p].coins else 0
end

---------------------------------------------------------------- 코스메틱

local function equipped(p: Player, cat: string)
	local d = data[p]
	local id = d and d.eq[cat] or Shop.Default[cat]
	return Shop.ById[id]
end

local function clearTagged(char: Model, prefix: string)
	for _, d in char:GetDescendants() do
		if string.sub(d.Name, 1, #prefix) == prefix then
			d:Destroy()
		end
	end
end

local function emitter(parent: Instance, name: string, props: { [string]: any }): ParticleEmitter
	local pe = Instance.new("ParticleEmitter")
	pe.Name = name
	pe.LightEmission = 1
	for k, v in props do
		(pe :: any)[k] = v
	end
	pe.Parent = parent
	return pe
end

local function att(parent: BasePart, name: string, pos: Vector3): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = pos
	a.Parent = parent
	return a
end

local function weldPart(parent: Instance, to: BasePart, props: { [string]: any }, offset: CFrame): Part
	local p = Instance.new("Part")
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.CFrame = to.CFrame * offset
	local w = Instance.new("WeldConstraint")
	w.Part0 = to
	w.Part1 = p
	w.Parent = p
	p.Parent = parent
	return p
end

-- 신발: 발에 신발 파트를 덧씌움 (R15 = 발, R6 = 다리 끝)
local rainbowShoes: { [BasePart]: boolean } = {}
local function applyShoes(p: Player, char: Model)
	clearTagged(char, "RS_Shoe")
	local it = equipped(p, "shoe")
	if not it or it.price == 0 then
		return
	end
	local feet = {}
	for _, n in { "LeftFoot", "RightFoot" } do
		local f = char:FindFirstChild(n)
		if f and f:IsA("BasePart") then
			table.insert(feet, { part = f, size = f.Size * 1.15 + V(0.05, 0.05, 0.15), off = CFrame.new(0, 0, -0.05) })
		end
	end
	if #feet == 0 then
		for _, n in { "Left Leg", "Right Leg" } do
			local f = char:FindFirstChild(n)
			if f and f:IsA("BasePart") then
				table.insert(feet, { part = f, size = V(1.08, 0.55, 1.25), off = CFrame.new(0, -f.Size.Y / 2 + 0.25, -0.1) })
			end
		end
	end
	for _, f in feet do
		local shoe = weldPart(char, f.part, {
			Name = "RS_Shoe",
			Size = f.size,
			Color = it.color or C3(255, 255, 255),
			Material = if it.neon then Enum.Material.Neon elseif it.metal then Enum.Material.Metal else Enum.Material.SmoothPlastic,
			Reflectance = if it.metal then 0.25 else 0,
		}, f.off)
		if it.rainbow then
			rainbowShoes[shoe] = true
		end
		if it.fire then
			emitter(shoe, "RS_ShoeFire", { Texture = FIRE, Color = ColorSequence.new(C3(255, 220, 80), C3(255, 60, 10)), Size = NumberSequence.new(0.9, 0.1), Lifetime = NumberRange.new(0.25, 0.45), Speed = NumberRange.new(1, 3), Rate = 24, EmissionDirection = Enum.NormalId.Top })
		end
		if it.sparkle then
			emitter(shoe, "RS_ShoeSpark", { Texture = SPARKLE, Color = ColorSequence.new(C3(255, 240, 150)), Size = NumberSequence.new(0.5, 0), Lifetime = NumberRange.new(0.3, 0.6), Speed = NumberRange.new(1, 2), SpreadAngle = Vector2.new(180, 180), Rate = 8 })
		end
	end
end

-- 반짝이 (달릴 때만 켜짐) + 부스터 이펙트 (빠르게 달릴 때만 켜짐)
local movers: { [Player]: { trail: { Instance }, boost: { Instance }, wings: { BasePart } } } = {}
local function applyTrailAndBoost(p: Player, char: Model)
	clearTagged(char, "RS_Trail")
	clearTagged(char, "RS_Boost")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	local set = { trail = {}, boost = {}, wings = {} }
	movers[p] = set
	-- 반짝이
	local tr = equipped(p, "trail")
	if tr and tr.style then
		local a0 = att(hrp, "RS_TrailA0", V(0, 0.6, 0.4))
		local a1 = att(hrp, "RS_TrailA1", V(0, -2.4, 0.4))
		local feet = att(hrp, "RS_TrailFeet", V(0, -2.8, 0.6))
		local col = tr.color or C3(255, 255, 255)
		if tr.style == "glitter" then
			table.insert(set.trail, emitter(feet, "RS_TrailFx", { Texture = SPARKLE, Color = ColorSequence.new(col), Size = NumberSequence.new(0.6, 0), Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(0.5, 2), SpreadAngle = Vector2.new(60, 60), Rate = 25 }))
		elseif tr.style == "hearts" then
			table.insert(set.trail, emitter(feet, "RS_TrailFx", { Texture = SPARKLE, Color = ColorSequence.new(col, C3(255, 200, 230)), Size = NumberSequence.new(1.1, 0.2), Lifetime = NumberRange.new(0.6, 1.1), Speed = NumberRange.new(2, 4), Acceleration = V(0, 4, 0), SpreadAngle = Vector2.new(40, 40), Rate = 16 }))
		else
			local t = Instance.new("Trail")
			t.Name = "RS_TrailBeam"
			t.Attachment0, t.Attachment1 = a0, a1
			t.Lifetime = if tr.style == "aurora" then 0.8 else 0.45
			t.LightEmission = 1
			t.Transparency = NumberSequence.new(0.3, 1)
			t.Color = if tr.style == "rainbow" then RAINBOW elseif tr.style == "aurora" then ColorSequence.new(C3(80, 255, 180), C3(140, 80, 255)) else ColorSequence.new(col)
			t.WidthScale = NumberSequence.new(1, 0.2)
			t.Parent = hrp
			table.insert(set.trail, t)
			table.insert(set.trail, emitter(feet, "RS_TrailFx", { Texture = SPARKLE, Color = if tr.style == "rainbow" then RAINBOW else ColorSequence.new(col), Size = NumberSequence.new(0.7, 0), Lifetime = NumberRange.new(0.5, 1), Speed = NumberRange.new(1, 3), SpreadAngle = Vector2.new(90, 90), Rate = if tr.style == "aurora" then 30 else 18 }))
		end
	end
	-- 부스터 이펙트
	local bo = equipped(p, "boost")
	if bo and bo.style then
		local back = att(hrp, "RS_BoostAtt", V(0, 0, 1.1))
		back.Orientation = V(0, 180, 0)
		local col = bo.color or C3(255, 255, 255)
		if bo.style == "jet" or bo.style == "phoenix" then
			table.insert(set.boost, emitter(back, "RS_BoostFx", { Texture = FIRE, Color = ColorSequence.new(C3(255, 255, 255), col), Size = NumberSequence.new(1.8, 0.2), Lifetime = NumberRange.new(0.25, 0.4), Speed = NumberRange.new(14, 20), SpreadAngle = Vector2.new(12, 12), Rate = 60, EmissionDirection = Enum.NormalId.Back }))
		elseif bo.style == "bubble" then
			table.insert(set.boost, emitter(back, "RS_BoostFx", { Texture = SPARKLE, Color = ColorSequence.new(col), Size = NumberSequence.new(0.8, 1.6), Transparency = NumberSequence.new(0.2, 1), Lifetime = NumberRange.new(0.6, 1), Speed = NumberRange.new(4, 8), SpreadAngle = Vector2.new(30, 30), Rate = 30, EmissionDirection = Enum.NormalId.Back }))
		elseif bo.style == "lightning" then
			table.insert(set.boost, emitter(back, "RS_BoostFx", { Texture = SPARKLE, Color = ColorSequence.new(col, C3(255, 255, 255)), Size = NumberSequence.new(1.2, 0), Lifetime = NumberRange.new(0.15, 0.3), Speed = NumberRange.new(10, 22), SpreadAngle = Vector2.new(45, 45), Rate = 80, EmissionDirection = Enum.NormalId.Back }))
		elseif bo.style == "rainbow" then
			local a0 = att(hrp, "RS_BoostA0", V(0, 1.2, 0.6))
			local a1 = att(hrp, "RS_BoostA1", V(0, -1.2, 0.6))
			local t = Instance.new("Trail")
			t.Name = "RS_BoostTrail"
			t.Attachment0, t.Attachment1 = a0, a1
			t.Lifetime = 0.7
			t.LightEmission = 1
			t.Color = RAINBOW
			t.Transparency = NumberSequence.new(0.1, 1)
			t.Parent = hrp
			table.insert(set.boost, t)
			table.insert(set.boost, emitter(back, "RS_BoostFx", { Texture = SPARKLE, Color = RAINBOW, Size = NumberSequence.new(1, 0), Lifetime = NumberRange.new(0.4, 0.8), Speed = NumberRange.new(8, 14), SpreadAngle = Vector2.new(30, 30), Rate = 50, EmissionDirection = Enum.NormalId.Back }))
		end
		if bo.style == "phoenix" then
			for _, s in { -1, 1 } do
				local wing = weldPart(char, hrp, { Name = "RS_BoostWing", Size = V(0.2, 1.6, 3.6), Color = col, Material = Enum.Material.Neon, Transparency = 1, Shape = Enum.PartType.Block }, CFrame.new(s * 1.6, 0.8, 0.9) * CFrame.Angles(0, s * 0.5, s * -0.6))
				emitter(wing, "RS_BoostWingFire", { Texture = FIRE, Color = ColorSequence.new(C3(255, 220, 90), col), Size = NumberSequence.new(1, 0.1), Lifetime = NumberRange.new(0.2, 0.4), Speed = NumberRange.new(1, 3), Rate = 0 })
				table.insert(set.wings, wing)
			end
		end
	end
	for _, i in set.trail do
		(i :: any).Enabled = false
	end
	for _, i in set.boost do
		(i :: any).Enabled = false
	end
end

-- 펫

local pets: { [Player]: { model: Model, weld: Weld, item: any, nextAt: number, base: CFrame } } = {}

local PET_BUILD = {}
local function petAdd(model: Model, root: BasePart)
	return function(shape: Enum.PartType, size: Vector3, off: Vector3 | CFrame, color: Color3, mat: Enum.Material?)
		local p = Instance.new("Part")
		p.Shape = shape
		p.Size = size
		p.Color = color
		p.Material = mat or Enum.Material.SmoothPlastic
		p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		local cf = if typeof(off) == "Vector3" then CFrame.new(off) else off
		p.CFrame = root.CFrame * cf
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = root, p
		w.Parent = p
		p.Parent = model
		return p
	end
end
local BALL, BLOCK, WEDGE, CYL = Enum.PartType.Ball, Enum.PartType.Block, Enum.PartType.Wedge, Enum.PartType.Cylinder
local function petEyes(add, y: number, z: number, x: number)
	for _, s in { -1, 1 } do
		add(BALL, V(0.32, 0.32, 0.32), V(s * x, y, z), C3(20, 20, 25))
		add(BALL, V(0.12, 0.12, 0.12), V(s * x + 0.05, y + 0.07, z - 0.12), C3(255, 255, 255))
	end
end
function PET_BUILD.chick(add)
	local y = C3(255, 220, 60)
	add(BALL, V(1.5, 1.4, 1.5), V(0, 0, 0), y)
	add(BALL, V(1.1, 1.1, 1.1), V(0, 0.95, -0.2), y)
	add(WEDGE, V(0.3, 0.25, 0.4), CFrame.new(0, 0.9, -0.85) * CFrame.Angles(math.rad(90), 0, 0), C3(255, 140, 30))
	petEyes(add, 1.1, -0.65, 0.25)
	for _, s in { -1, 1 } do
		add(BALL, V(0.3, 0.7, 0.9), V(s * 0.75, 0.05, 0.1), C3(255, 200, 40))
		add(BLOCK, V(0.15, 0.4, 0.15), V(s * 0.3, -0.85, 0), C3(255, 140, 30))
	end
	add(BALL, V(0.3, 0.4, 0.3), V(0, 1.55, -0.1), y)
end
function PET_BUILD.puppy(add)
	local b, d = C3(200, 140, 80), C3(140, 90, 50)
	add(BALL, V(1.3, 1.1, 2), V(0, 0, 0), b)
	add(BALL, V(1.2, 1.1, 1.1), V(0, 0.75, -0.95), b)
	add(BALL, V(0.6, 0.45, 0.6), V(0, 0.55, -1.5), C3(240, 220, 200))
	add(BALL, V(0.25, 0.2, 0.2), V(0, 0.7, -1.8), C3(30, 20, 20))
	petEyes(add, 0.95, -1.45, 0.28)
	for _, s in { -1, 1 } do
		add(BALL, V(0.35, 0.8, 0.5), CFrame.new(s * 0.6, 0.6, -0.9) * CFrame.Angles(0, 0, s * 0.3), d)
		for _, z in { -0.6, 0.6 } do
			add(CYL, V(0.6, 0.35, 0.35), CFrame.new(s * 0.4, -0.6, z) * CFrame.Angles(0, 0, math.pi / 2), b)
		end
	end
	add(CYL, V(0.8, 0.22, 0.22), CFrame.new(0, 0.4, 1.1) * CFrame.Angles(0.6, math.pi / 2, 0), d)
	add(BLOCK, V(1.25, 0.18, 0.2), V(0, 0.35, -0.55), C3(230, 40, 50))
end
function PET_BUILD.cat(add)
	local g, w = C3(150, 150, 160), C3(240, 240, 245)
	add(BALL, V(1.2, 1, 1.9), V(0, 0, 0), g)
	add(BALL, V(1.2, 1.05, 1.05), V(0, 0.7, -0.9), g)
	add(BALL, V(0.55, 0.4, 0.4), V(0, 0.5, -1.35), w)
	add(BALL, V(0.15, 0.12, 0.12), V(0, 0.65, -1.45), C3(255, 130, 160))
	for _, s in { -1, 1 } do
		add(WEDGE, V(0.15, 0.5, 0.45), CFrame.new(s * 0.38, 1.3, -0.85), g)
		add(BALL, V(0.32, 0.32, 0.32), V(s * 0.27, 0.9, -1.38), C3(120, 230, 90), Enum.Material.Neon)
		for _, z in { -0.6, 0.6 } do
			add(CYL, V(0.55, 0.3, 0.3), CFrame.new(s * 0.35, -0.55, z) * CFrame.Angles(0, 0, math.pi / 2), w)
		end
	end
	add(CYL, V(1.4, 0.2, 0.2), CFrame.new(0, 0.7, 1.2) * CFrame.Angles(1.1, math.pi / 2, 0), g)
end
function PET_BUILD.babydragon(add)
	local g, belly = C3(70, 190, 90), C3(240, 220, 140)
	add(BALL, V(1.4, 1.3, 1.8), V(0, 0, 0), g)
	add(BALL, V(0.9, 0.9, 0.5), V(0, -0.05, -0.75), belly)
	add(BALL, V(1.2, 1.1, 1.3), V(0, 0.9, -0.8), g)
	add(BALL, V(0.7, 0.5, 0.6), V(0, 0.75, -1.45), g)
	petEyes(add, 1.1, -1.3, 0.3)
	for _, s in { -1, 1 } do
		add(WEDGE, V(0.2, 0.5, 0.25), CFrame.new(s * 0.3, 1.55, -0.6) * CFrame.Angles(-0.4, 0, 0), C3(255, 240, 200))
		add(WEDGE, V(0.1, 1, 1.4), CFrame.new(s * 0.95, 0.6, 0.2) * CFrame.Angles(0, s * 0.4, s * -0.7), C3(255, 140, 60))
	end
	add(CYL, V(1.2, 0.3, 0.3), CFrame.new(0, -0.1, 1.3) * CFrame.Angles(0.3, math.pi / 2, 0), g)
	local nose = add(BALL, V(0.2, 0.2, 0.2), V(0, 0.8, -1.8), C3(255, 120, 40), Enum.Material.Neon)
	emitter(nose, "PetSmoke", { Texture = SMOKE, Color = ColorSequence.new(C3(255, 200, 150)), Size = NumberSequence.new(0.3, 0.8), Transparency = NumberSequence.new(0.4, 1), Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(1, 2), Rate = 3, LightEmission = 0 })
end
function PET_BUILD.unicorn(add)
	local w = C3(250, 250, 255)
	add(BALL, V(1.3, 1.2, 2.1), V(0, 0, 0), w)
	add(BALL, V(0.9, 1.1, 1), CFrame.new(0, 0.9, -1) * CFrame.Angles(0.4, 0, 0), w)
	add(BALL, V(0.6, 0.5, 0.7), V(0, 0.75, -1.5), C3(255, 220, 235))
	petEyes(add, 1.15, -1.4, 0.28)
	add(WEDGE, V(0.18, 0.9, 0.18), CFrame.new(0, 1.75, -1.15) * CFrame.Angles(-0.4, 0, 0), C3(255, 220, 80), Enum.Material.Neon)
	local mane = { C3(255, 80, 80), C3(255, 180, 60), C3(255, 240, 80), C3(90, 220, 120), C3(80, 160, 255), C3(170, 100, 255) }
	for i, c in mane do
		add(BALL, V(0.35, 0.35, 0.35), V(0, 1.45 - i * 0.12, -0.75 + i * 0.12), c, Enum.Material.Neon)
	end
	for _, s in { -1, 1 } do
		for _, z in { -0.65, 0.65 } do
			add(CYL, V(0.7, 0.3, 0.3), CFrame.new(s * 0.4, -0.65, z) * CFrame.Angles(0, 0, math.pi / 2), w)
		end
	end
	local tail = add(BALL, V(0.4, 0.4, 0.8), V(0, 0.3, 1.2), mane[5], Enum.Material.Neon)
	emitter(tail, "PetSparkle", { Texture = SPARKLE, Color = RAINBOW, Size = NumberSequence.new(0.4, 0), Lifetime = NumberRange.new(0.5, 1), Speed = NumberRange.new(0.5, 1.5), SpreadAngle = Vector2.new(180, 180), Rate = 8 })
end

local PET_OFFSET = CFrame.new(2.8, -1.9, 1.2)

local function applyPet(p: Player, char: Model)
	local old = pets[p]
	if old and old.model.Parent then
		old.model:Destroy()
	end
	pets[p] = nil
	clearTagged(char, "RS_Pet")
	local it = equipped(p, "pet")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (it and it.kind and hrp) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "RS_Pet"
	local root = Instance.new("Part")
	root.Name = "PetRoot"
	root.Size = V(0.4, 0.4, 0.4)
	root.Transparency = 1
	root.CanCollide, root.CanQuery, root.CanTouch, root.Massless = false, false, false, true
	root.CFrame = hrp.CFrame * PET_OFFSET
	root.Parent = model
	model.PrimaryPart = root
	;(PET_BUILD[it.kind] or PET_BUILD.chick)(petAdd(model, root))
	local weld = Instance.new("Weld")
	weld.Name = "PetWeld"
	weld.Part0 = hrp
	weld.Part1 = root
	weld.C0 = PET_OFFSET
	weld.Parent = root
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(120, 20)
	tag.StudsOffset = V(0, 2, 0)
	tag.MaxDistance = 40
	tag.Parent = root
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.4
	l.Text = it.name
	l.Parent = tag
	model.Parent = char
	pets[p] = { model = model, weld = weld, item = it, nextAt = os.clock() + 3, base = PET_OFFSET }
end

function Economy.applyCosmetics(p: Player)
	local char = p.Character
	if not char then
		return
	end
	applyShoes(p, char)
	applyTrailAndBoost(p, char)
	applyPet(p, char)
end

-- 이단점프 순간 이펙트 (모두에게 보임). 모션은 클라이언트가 S_jump 로 재생
function Economy.onTumble(p: Player)
	local char = p.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	local it = equipped(p, "jump")
	if not it then
		return
	end
	local a = att(hrp, "RS_JumpFx", V(0, -1.5, 0))
	Debris:AddItem(a, 2)
	local col = it.color or C3(255, 255, 255)
	if it.fx == "puff" then
		emitter(a, "Fx", { Texture = SMOKE, Color = ColorSequence.new(col), Size = NumberSequence.new(1, 2.5), Transparency = NumberSequence.new(0.4, 1), Lifetime = NumberRange.new(0.4, 0.6), Speed = NumberRange.new(4, 7), SpreadAngle = Vector2.new(180, 20), Rate = 0, LightEmission = 0 }):Emit(10)
	elseif it.fx == "wind" then
		emitter(a, "Fx", { Texture = SPARKLE, Color = ColorSequence.new(col), Size = NumberSequence.new(0.8, 0), Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(10, 16), SpreadAngle = Vector2.new(180, 10), Rate = 0 }):Emit(30)
	elseif it.fx == "ring" or it.fx == "galaxy" or it.fx == "stars" or it.fx == "fire" then
		local ring = Instance.new("Part")
		ring.Shape = Enum.PartType.Cylinder
		ring.Anchored, ring.CanCollide, ring.CanQuery, ring.CanTouch = true, false, false, false
		ring.Material = Enum.Material.Neon
		ring.Color = col
		ring.Transparency = 0.2
		ring.Size = V(0.2, 2, 2)
		ring.CFrame = CFrame.new(hrp.Position - V(0, 2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		ring.Parent = workspace
		TweenService:Create(ring, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { Size = V(0.2, 16, 16), Transparency = 1 }):Play()
		Debris:AddItem(ring, 0.55)
		if it.fx == "stars" then
			emitter(a, "Fx", { Texture = SPARKLE, Color = ColorSequence.new(col, C3(255, 255, 255)), Size = NumberSequence.new(1.4, 0), Lifetime = NumberRange.new(0.6, 1), Speed = NumberRange.new(8, 14), SpreadAngle = Vector2.new(180, 180), Rate = 0 }):Emit(40)
		elseif it.fx == "fire" then
			emitter(a, "Fx", { Texture = FIRE, Color = ColorSequence.new(C3(255, 230, 100), col), Size = NumberSequence.new(2.2, 0.3), Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(6, 12), SpreadAngle = Vector2.new(180, 180), RotSpeed = NumberRange.new(-200, 200), Rate = 0 }):Emit(45)
		elseif it.fx == "galaxy" then
			emitter(a, "Fx", { Texture = SPARKLE, Color = ColorSequence.new(C3(120, 200, 255), col), Size = NumberSequence.new(1.6, 0), Lifetime = NumberRange.new(0.8, 1.4), Speed = NumberRange.new(6, 16), SpreadAngle = Vector2.new(180, 180), Rate = 0, Acceleration = V(0, 3, 0) }):Emit(70)
			emitter(a, "Fx2", { Texture = SMOKE, Color = ColorSequence.new(C3(80, 40, 160), C3(20, 10, 60)), Size = NumberSequence.new(2, 5), Transparency = NumberSequence.new(0.5, 1), Lifetime = NumberRange.new(0.8, 1.2), Speed = NumberRange.new(2, 5), SpreadAngle = Vector2.new(180, 180), Rate = 0, LightEmission = 0.6 }):Emit(14)
		end
	end
end

---------------------------------------------------------------- 구매 / 장착

local function shopAction(p: Player, action: any, id: any): (boolean, string)
	local d = data[p]
	local it = typeof(id) == "string" and Shop.ById[id]
	if not (d and it) then
		return false, "알 수 없는 물품"
	end
	if action == "buy" then
		if d.owned[id] then
			return false, "이미 가지고 있어요"
		end
		if d.coins < it.price then
			return false, string.format("코인이 %d개 부족해요", it.price - d.coins)
		end
		if not devs[p] then
			d.coins -= it.price
		end
		d.owned[id] = true
		d.eq[it.cat] = id -- 사면 바로 장착
		dirty[p] = true
		publish(p)
		Economy.applyCosmetics(p)
		task.spawn(save, p)
		return true, it.name .. " 구매 완료!"
	elseif action == "equip" then
		if not d.owned[id] then
			return false, "먼저 구매해 주세요"
		end
		d.eq[it.cat] = id
		dirty[p] = true
		publish(p)
		Economy.applyCosmetics(p)
		return true, it.name .. " 장착!"
	end
	return false, "?"
end

---------------------------------------------------------------- 맵 코인 (플레이어마다 각자 줍음)

-- [v5] 맵 코인: 서버가 거리로 판정 (Touched 는 빠르게 달리면 놓침). 플레이어마다 각자 1번
local collected: { [Player]: { [Instance]: boolean } } = {}
local coinList: { Instance } = {}
local coinParams = OverlapParams.new()
coinParams.FilterType = Enum.RaycastFilterType.Include
local function refreshCoins()
	coinList = CollectionService:GetTagged("RunnerCoin")
	coinParams.FilterDescendantsInstances = coinList
end
local function coinTick()
	if not ctx or #coinList == 0 then
		return
	end
	for _, p in Players:GetPlayers() do
		if not ctx.isRacer(p) then
			continue
		end
		local char = p.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then
			continue
		end
		local set = collected[p]
		if not set then
			set = {}
			collected[p] = set
		end
		for _, part in workspace:GetPartBoundsInRadius(hrp.Position, 5, coinParams) do
			if not set[part] then
				set[part] = true
				Economy.addCoins(p, Shop.Rewards.pickup)
				ctx.effect:FireClient(p, "coinGot", part)
			end
		end
	end
end

function Economy.resetRound()
	table.clear(collected)
end

-- 라운드 보상
function Economy.reward(p: Player, rank: number?)
	local n = Shop.Rewards.play
	if rank then
		n += Shop.Rewards.finish[rank] or Shop.Rewards.finishOther
	end
	Economy.addCoins(p, n, if rank then string.format("%d등 완주 보상", rank) else "참가 보상")
end

---------------------------------------------------------------- 로비: 런닝머신 + 상점

local ZONE_ORIGIN = V(16, 0, 88) -- 프라자 남쪽
local treadmills: { BasePart } = {}
local BELT_SPEED = Config.LOBBY_WALK_SPEED

local function zp(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function sign(part: BasePart, text: string, face: Enum.NormalId, color: Color3?, ppu: number?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = ppu or 30
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = color or Color3.new(1, 1, 1)
	l.Text = text
	l.Parent = sg
	sg.Parent = part
end

local function billboard(parent: Instance, lines: { { string } }, offset: Vector3, size: UDim2)
	local bb = Instance.new("BillboardGui")
	bb.Name = "TreadBoard"
	bb.Size = size
	bb.StudsOffset = offset
	bb.MaxDistance = 140
	bb.LightInfluence = 0
	local list = Instance.new("UIListLayout")
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = bb
	for i, ln in lines do
		local l = Instance.new("TextLabel")
		l.Name = ln[3] or ("L" .. i)
		l.Size = UDim2.new(1, 0, tonumber(ln[2]) or 0.33, 0)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0
		l.Text = ln[1]
		l.LayoutOrder = i
		l.Parent = bb
	end
	bb.Parent = parent
	return bb
end

-- [v7] 로블록스 헬스/시뮬레이터 스타일 리얼 런닝머신 (모터 후드 · 경사 프레임 · 핸드레일 · 디지털 LED 콘솔 · START/STOP 버튼 · 컵홀더 · 흐르는 화살표 벨트)
local function buildTreadmill(parent: Instance, it, x: number, z: number)
	local m = Instance.new("Model")
	m.Name = "Treadmill_" .. it.id
	local col = it.color
	local darkMetal = C3(30, 32, 42)
	local midMetal = C3(58, 62, 76)
	local accentMat = if it.perStep >= 15 then Enum.Material.Metal else Enum.Material.SmoothPlastic
	local W, Lz = 11, 22
	local beltY = 1.35

	-- 하단 안정 받침 프레임 + 은은한 등급 언더글로우
	zp(m, { Name = "Base", Size = V(W + 3.2, 0.9, Lz + 4.5), CFrame = CFrame.new(x, 0.45, z - 0.6), Color = darkMetal, Material = Enum.Material.Metal })
	for _, s in { -1, 1 } do
		zp(m, { Name = "SideGlow", Size = V(0.35, 0.25, Lz + 3.2), CFrame = CFrame.new(x + s * (W / 2 + 1.45), 0.72, z - 0.4), Color = col, Material = Enum.Material.Neon, Transparency = 0.2 })
		-- 미끄럼 방지 발판 사이드 레일
		zp(m, { Name = "SideRail", Size = V(1.3, 0.55, Lz + 0.6), CFrame = CFrame.new(x + s * (W / 2 + 0.7), beltY + 0.15, z), Color = C3(46, 48, 58), Material = Enum.Material.DiamondPlate })
		zp(m, { Name = "SideAccent", Size = V(0.35, 0.75, Lz + 1.0), CFrame = CFrame.new(x + s * (W / 2 + 1.4), beltY + 0.08, z), Color = col, Material = accentMat })
		-- 경사진 전면 이중 기둥 (Upright)
		local frontZ = z - Lz / 2 - 1.2
		zp(m, { Name = "Upright", Size = V(0.85, 9.2, 1.1), CFrame = CFrame.new(x + s * (W / 2 + 0.9), 5.3, frontZ + 0.7) * CFrame.Angles(math.rad(-16), 0, 0), Color = midMetal, Material = Enum.Material.Metal })
		zp(m, { Name = "UprightTrim", Size = V(0.2, 8.2, 0.35), CFrame = CFrame.new(x + s * (W / 2 + 1.35), 5.3, frontZ + 0.7) * CFrame.Angles(math.rad(-16), 0, 0), Color = col, Material = Enum.Material.Neon, Transparency = 0.3 })
		-- 인체공학 곡선 사이드 손잡이 + 폼 그립 + 심박 센서
		zp(m, { Name = "HandleArm", Size = V(0.6, 0.6, 8.6), CFrame = CFrame.new(x + s * (W / 2 + 0.85), 6.2, frontZ + 5.2) * CFrame.Angles(math.rad(-8), 0, 0), Color = C3(205, 210, 222), Material = Enum.Material.Metal })
		zp(m, { Name = "GripPad", Size = V(0.75, 0.75, 4.2), CFrame = CFrame.new(x + s * (W / 2 + 0.85), 5.95, frontZ + 6.8) * CFrame.Angles(math.rad(-8), 0, 0), Color = C3(26, 26, 32), Material = Enum.Material.Rubber })
		zp(m, { Name = "PulseSensor", Size = V(0.78, 0.78, 0.9), CFrame = CFrame.new(x + s * (W / 2 + 0.85), 6.42, frontZ + 3.6) * CFrame.Angles(math.rad(-8), 0, 0), Color = C3(235, 240, 250), Material = Enum.Material.Metal, Reflectance = 0.45 })
		zp(m, { Name = "HandlePost", Size = V(0.55, 4.5, 0.55), CFrame = CFrame.new(x + s * (W / 2 + 0.85), 3.6, frontZ + 9.1), Color = midMetal, Material = Enum.Material.Metal })
	end

	-- 전면 모터 후드 커버 + 방열 슬릿 + 앞/뒤 롤러
	local hoodZ = z - Lz / 2 - 1.4
	zp(m, { Name = "MotorHood", Size = V(W + 2.4, 2.0, 3.2), CFrame = CFrame.new(x, 1.55, hoodZ), Color = col:Lerp(darkMetal, 0.45), Material = accentMat })
	zp(m, { Name = "MotorCap", Size = V(W + 2.0, 0.35, 2.4), CFrame = CFrame.new(x, 2.6, hoodZ - 0.1), Color = darkMetal, Material = Enum.Material.Metal })
	for k = -2, 2 do
		zp(m, { Name = "Vent", Size = V(1.1, 0.12, 1.2), CFrame = CFrame.new(x + k * 2.0, 2.8, hoodZ), Color = C3(18, 20, 26), Material = Enum.Material.SmoothPlastic })
	end
	for _, e in { -1, 1 } do
		zp(m, { Name = "Roller", Shape = Enum.PartType.Cylinder, Size = V(W, 1.3, 1.3), CFrame = CFrame.new(x, beltY - 0.25, z + e * (Lz / 2)), Color = C3(22, 22, 28), Material = Enum.Material.Metal })
	end

	-- 러닝 벨트 (컨베이어: +Z 로 흐름 → -Z 로 달리면 제자리)
	local belt = zp(m, { Name = "Belt", Size = V(W, 0.45, Lz), CFrame = CFrame.new(x, beltY, z), Color = C3(24, 24, 30), Material = Enum.Material.Rubber })
	belt.AssemblyLinearVelocity = V(0, 0, BELT_SPEED)
	belt:SetAttribute("BeltSpeed", BELT_SPEED)
	belt:SetAttribute("BeltLen", Lz)
	belt:SetAttribute("TreadId", it.id)
	belt:SetAttribute("PerStep", it.perStep)
	belt:SetAttribute("Price", it.price)
	CollectionService:AddTag(belt, "RunnerTreadmill")
	local tex = Instance.new("Texture")
	tex.Name = "BeltTex"
	tex.Face = Enum.NormalId.Top
	tex.Texture = "rbxasset://textures/terrain/plastic.png"
	tex.StudsPerTileU = W
	tex.StudsPerTileV = 2
	tex.Color3 = C3(42, 44, 54)
	tex.Parent = belt

	-- 벨트 위 흐르는 V자 쉐브론(>>>) 속도 화살표 라인
	local halfL = Lz / 2 - 1.5
	for k = -2, 2 do
		local sz = z + k * 3.8
		local stripe = zp(m, { Name = "BeltStripe", Size = V(W - 1.8, 0.04, 0.35), CFrame = CFrame.new(x, beltY + 0.25, sz), Color = col, Material = Enum.Material.Neon, Transparency = 0.45, CanCollide = false, CanQuery = false })
		stripe:SetAttribute("StripeBase", sz)
		stripe:SetAttribute("BeltZ", z)
		stripe:SetAttribute("BeltHalf", halfL)
		CollectionService:AddTag(stripe, "RunnerTreadStripe")
	end

	-- 상단 디지털 피트니스 콘솔 대시보드 (기울어진 계기판 + 버튼 + 안전키 + 컵홀더)
	local cz = z - Lz / 2 - 0.1
	local consoleCf = CFrame.new(x, 9.6, cz) * CFrame.Angles(math.rad(-26), 0, 0)
	local console = zp(m, { Name = "Console", Size = V(W + 3.0, 4.4, 1.3), CFrame = consoleCf, Color = darkMetal, Material = Enum.Material.Metal })
	zp(m, { Name = "ConsoleTrim", Size = V(W + 3.2, 0.3, 1.45), CFrame = consoleCf * CFrame.new(0, 2.25, 0), Color = col, Material = Enum.Material.Neon, Transparency = 0.15 })
	-- 중앙 디지털 LED 모니터
	local screen = zp(m, { Name = "Screen", Size = V(W - 2.2, 2.4, 0.12), CFrame = consoleCf * CFrame.new(0, 0.65, 0.68), Color = C3(10, 16, 26), Material = Enum.Material.Glass })
	sign(screen, string.format("%s\nSPEED %.0f km/h  ·  +%d 💰/걸음", it.name, BELT_SPEED * 1.1, it.perStep), Enum.NormalId.Back, col, 22)
	-- 하단 조작 버튼 (START 초록 / STOP 빨강 / 속도 -,+ 파랑 / 빨간 안전키)
	zp(m, { Name = "BtnStart", Size = V(1.6, 0.65, 0.22), CFrame = consoleCf * CFrame.new(-2.4, -1.25, 0.68), Color = C3(55, 220, 110), Material = Enum.Material.Neon })
	zp(m, { Name = "BtnStop", Size = V(1.6, 0.65, 0.22), CFrame = consoleCf * CFrame.new(2.4, -1.25, 0.68), Color = C3(235, 65, 75), Material = Enum.Material.Neon })
	zp(m, { Name = "SafetyKey", Size = V(0.7, 0.75, 0.28), CFrame = consoleCf * CFrame.new(0, -1.25, 0.72), Color = C3(255, 45, 55), Material = Enum.Material.SmoothPlastic })
	for _, bx in { -0.95, 0.95 } do
		zp(m, { Name = "BtnSpeed", Size = V(0.85, 0.55, 0.2), CFrame = consoleCf * CFrame.new(bx, -1.25, 0.68), Color = C3(80, 185, 255), Material = Enum.Material.Neon })
	end
	-- 좌우 컵홀더 포켓
	for _, s in { -1, 1 } do
		zp(m, { Name = "CupHolder", Shape = Enum.PartType.Cylinder, Size = V(0.9, 1.35, 1.35), CFrame = consoleCf * CFrame.new(s * (W / 2 + 0.55), -0.9, 0.45) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(20, 22, 28), Material = Enum.Material.SmoothPlastic })
	end

	-- 상단 플로팅 등급 배너
	local head = zp(m, { Name = "Header", Size = V(1, 1, 1), CFrame = CFrame.new(x, 15.2, cz), Transparency = 1, CanCollide = false, CanQuery = false })
	billboard(head, {
		{ string.format("+%d 💰", it.perStep), 0.48, "Reward" },
		{ it.name .. " · 걸음마다", 0.24, "Sub" },
		{ if it.price > 0 then string.format("🔒 💰 %d", it.price) else "✅ 무료 이용", 0.28, "Price" },
	}, V(0, 0, 0), UDim2.fromOffset(300, 145))
	local rl = head.TreadBoard:FindFirstChild("Reward") :: TextLabel
	rl.TextColor3 = col
	if it.perStep >= 5 then
		local a = Instance.new("Attachment")
		a.Parent = head
		emitter(a, "TreadSpark", { Texture = SPARKLE, Color = ColorSequence.new(col, Color3.new(1, 1, 1)), Size = NumberSequence.new(0.9, 0), Lifetime = NumberRange.new(0.8, 1.4), Speed = NumberRange.new(1.5, 4), SpreadAngle = Vector2.new(180, 180), Rate = if it.perStep >= 50 then 22 elseif it.perStep >= 15 then 12 else 5 })
	end
	local light = Instance.new("PointLight")
	light.Color = col
	light.Range = 20
	light.Brightness = 0.75
	light.Parent = console

	-- 잠긴 머신: 앞에 구매 프롬프트
	if it.price > 0 then
		local gate = zp(m, { Name = "Gate", Size = V(W + 3.4, 8, Lz + 3.4), CFrame = CFrame.new(x, 5.0, z), Transparency = 1, CanCollide = false, CanQuery = false })
		gate:SetAttribute("TreadId", it.id)
		CollectionService:AddTag(gate, "RunnerTreadGate")
		local pp = Instance.new("ProximityPrompt")
		pp.Name = "RunnerTreadBuy"
		pp.ActionText = string.format("구매 💰 %d", it.price)
		pp.ObjectText = it.name .. string.format(" (+%d/걸음)", it.perStep)
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0.4
		pp.MaxActivationDistance = 24
		pp.RequiresLineOfSight = false
		pp:SetAttribute("TreadId", it.id)
		local anchor = zp(m, { Name = "BuyAnchor", Size = V(1, 1, 1), CFrame = CFrame.new(x, 3.8, z + Lz / 2 + 2.6), Transparency = 1, CanCollide = false, CanQuery = false })
		pp.Parent = anchor
		pp.Triggered:Connect(function(p)
			local ok, msg = shopAction(p, "buy", it.id)
			if ctx then
				ctx.effect:FireClient(p, "shopMsg", (if ok then "✅ " else "⚠️ ") .. msg)
			end
		end)
	end
	-- 뒤쪽 경사 진입 스텝
	zp(m, { Name = "Step", Size = V(W + 0.8, 0.75, 2.6), CFrame = CFrame.new(x, 0.38, z + Lz / 2 + 2.4), Color = midMetal, Material = Enum.Material.DiamondPlate })
	m.PrimaryPart = belt
	m.Parent = parent
	table.insert(treadmills, belt)
end

local function buildZone()
	local old = workspace:FindFirstChild("RunnerShopZone")
	if old then
		old:Destroy()
	end
	table.clear(treadmills)
	local zone = Instance.new("Folder")
	zone.Name = "RunnerShopZone"
	local O = ZONE_ORIGIN
	-- 바닥
	zp(zone, { Name = "ZoneFloor", Size = V(176, 0.6, 64), CFrame = CFrame.new(O + V(0, 0.3, 0)), Color = C3(48, 52, 80), Material = Enum.Material.Marble })
	zp(zone, { Name = "ZoneTrim", Size = V(177, 0.2, 65), CFrame = CFrame.new(O + V(0, 0.1, 0)), Color = C3(255, 210, 90), Material = Enum.Material.Neon })

	-- 런닝머신 4대 (오른쪽, 실제 헬스장처럼 깔끔한 간격 배치)
	local tm = Instance.new("Folder")
	tm.Name = "Treadmills"
	tm.Parent = zone
	for i, it in Shop.Treadmills do
		buildTreadmill(tm, it, O.X - 18 + (i - 1) * 24, O.Z + 2)
	end
	local tmSign = zp(zone, { Name = "TreadmillSign", Size = V(60, 6, 0.6), CFrame = CFrame.new(O.X + 23, 26, O.Z - 22), Color = C3(25, 25, 45) })
	sign(tmSign, "🏃 런닝머신 — 올라가면 자동으로 달리며 코인!", Enum.NormalId.Back, C3(255, 220, 80))
	sign(tmSign, "🏃 런닝머신 — 올라가면 자동으로 달리며 코인!", Enum.NormalId.Front, C3(255, 220, 80))

	-- 상점 (왼쪽)
	local shop = Instance.new("Folder")
	shop.Name = "Shop"
	shop.Parent = zone
	local sx = O.X - 64
	local sz = O.Z - 6
	zp(shop, { Name = "ShopBack", Size = V(40, 18, 1.5), CFrame = CFrame.new(sx, 9.5, sz + 16), Color = C3(255, 240, 220) })
	for _, s in { -1, 1 } do
		zp(shop, { Name = "ShopSide", Size = V(1.5, 18, 24), CFrame = CFrame.new(sx + s * 20, 9.5, sz + 4.5), Color = C3(255, 240, 220) })
	end
	for k = 0, 9 do
		local awn = zp(shop, { Name = "Awning", Size = V(4, 0.5, 8), CFrame = CFrame.new(sx - 18 + k * 4, 17.5, sz - 9) * CFrame.Angles(math.rad(18), 0, 0), Color = if k % 2 == 0 then C3(235, 60, 90) else C3(255, 255, 255) })
		awn.CanCollide = false
	end
	zp(shop, { Name = "ShopRoof", Size = V(42, 1.2, 26), CFrame = CFrame.new(sx, 19, sz + 4), Color = C3(120, 60, 170) })
	local board = zp(shop, { Name = "ShopSign", Size = V(26, 4.5, 0.8), CFrame = CFrame.new(sx, 22, sz - 8), Color = C3(120, 60, 170) })
	sign(board, "🛒 코인 상점", Enum.NormalId.Front, C3(255, 220, 80))
	sign(board, "🛒 코인 상점", Enum.NormalId.Back, C3(255, 220, 80))
	local counter = zp(shop, { Name = "Counter", Size = V(22, 3.6, 3), CFrame = CFrame.new(sx, 2.8, sz - 2), Color = C3(150, 90, 50), Material = Enum.Material.Wood })
	zp(shop, { Name = "CounterTop", Size = V(23, 0.4, 3.6), CFrame = CFrame.new(sx, 4.8, sz - 2), Color = C3(255, 210, 90), Material = Enum.Material.Neon })
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RunnerShopPrompt"
	prompt.ActionText = "상점 열기"
	prompt.ObjectText = "코인 상점"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	local kinds = { "chick", "puppy", "cat", "babydragon", "unicorn" }
	for i, k in kinds do
		local px = sx - 16 + (i - 1) * 8
		zp(shop, { Name = "Pedestal", Shape = Enum.PartType.Cylinder, Size = V(3, 3.4, 3.4), CFrame = CFrame.new(px, 1.5, sz + 11) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(240, 230, 255) })
		local m = Instance.new("Model")
		m.Name = "PetPreview"
		local root = zp(m, { Name = "Root", Size = V(0.4, 0.4, 0.4), CFrame = CFrame.new(px, 4.4, sz + 11) * CFrame.Angles(0, math.pi, 0), Transparency = 1, CanCollide = false })
		;(PET_BUILD[k])(petAdd(m, root))
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and d ~= root then
				d.Anchored = true
			end
		end
		m.PrimaryPart = root
		m:SetAttribute("SpinAxis", "Y")
		m:SetAttribute("SpinSpeed", 0.8)
		CollectionService:AddTag(m, "RunnerSpin")
		m.Parent = shop
	end
	local light = Instance.new("PointLight")
	light.Range = 30
	light.Brightness = 1.5
	light.Color = C3(255, 230, 200)
	light.Parent = board
	zone.Parent = workspace
end

-- 런닝머신 보상: 벨트 위에 있으면(클라이언트가 자동으로 달림) 한 걸음(stepEvery 초)마다 PerStep 코인
local treadT: { [Player]: number } = {}
local beltParams = RaycastParams.new()
beltParams.FilterType = Enum.RaycastFilterType.Include
local function treadmillTick(dt: number)
	beltParams.FilterDescendantsInstances = treadmills
	for _, p in Players:GetPlayers() do
		local char = p.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local onId = nil
		local per = 0
		if hum and hrp and hum.Health > 0 and p:GetAttribute("RunState") == Config.RunStates.Lobby then
			local hit = workspace:Raycast(hrp.Position, V(0, -7, 0), beltParams)
			if hit then
				local id = hit.Instance:GetAttribute("TreadId")
				local d = data[p]
				if id and d and d.owned[id] then
					onId = id
					per = hit.Instance:GetAttribute("PerStep") or 1
				end
			end
		end
		if p:GetAttribute("OnTreadmill") ~= onId then
			p:SetAttribute("OnTreadmill", onId)
		end
		if onId then
			treadT[p] = (treadT[p] or 0) + dt
			if treadT[p] >= Shop.Rewards.stepEvery then
				treadT[p] -= Shop.Rewards.stepEvery
				Economy.addCoins(p, per)
				if ctx then
					ctx.effect:FireClient(p, "coinPop", per)
				end
			end
		else
			treadT[p] = 0
		end
	end
end

---------------------------------------------------------------- 루프: 반짝이/부스터 켜기, 무지개 신발, 펫 방해

local function setEnabled(list: { Instance }, on: boolean)
	for _, i in list do
		if i.Parent and (i :: any).Enabled ~= on then
			(i :: any).Enabled = on
		end
	end
end

local function petLunge(pet, toward: Vector3)
	local hrp = pet.weld.Part0 :: BasePart
	if not hrp then
		return
	end
	local localDir = hrp.CFrame:VectorToObjectSpace(toward - hrp.Position)
	local flat = V(localDir.X, 0, localDir.Z)
	if flat.Magnitude < 0.1 then
		return
	end
	local target = CFrame.new(flat.Unit * math.min(flat.Magnitude, 6) + V(0, -1.2, 0)) * CFrame.Angles(0, math.atan2(-flat.X, -flat.Z), 0)
	local out = TweenService:Create(pet.weld, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = target })
	out:Play()
	out.Completed:Once(function()
		if pet.weld.Parent then
			TweenService:Create(pet.weld, TweenInfo.new(0.35, Enum.EasingStyle.Back), { C0 = pet.base }):Play()
		end
	end)
end

local acc = 0
local hue = 0
local function loop(dt: number)
	acc += dt
	treadmillTick(dt)
	coinTick()
	if acc < 0.2 then
		return
	end
	local step = acc
	acc = 0
	hue = (hue + step * 0.4) % 1
	local rc = Color3.fromHSV(hue, 0.8, 1)
	for shoe in rainbowShoes do
		if shoe.Parent then
			shoe.Color = rc
		else
			rainbowShoes[shoe] = nil
		end
	end
	local now = os.clock()
	for p, set in movers do
		local char = p.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not (p.Parent and hrp) then
			movers[p] = nil
			continue
		end
		local v = hrp.AssemblyLinearVelocity
		local flat = V(v.X, 0, v.Z).Magnitude
		local racing = ctx ~= nil and ctx.isRacer(p)
		setEnabled(set.trail, flat > 8)
		local boosting = flat > (if racing then Config.RUN_SPEED + 6 else 26)
		setEnabled(set.boost, boosting)
		for _, w in set.wings do
			if w.Parent then
				w.Transparency = if boosting then 0.2 else 1
				local f = w:FindFirstChildOfClass("ParticleEmitter")
				if f then
					f.Rate = if boosting then 30 else 0
				end
			end
		end
	end
	-- 펫 방해: 경기 중 근처 상대를 살짝 밀치거나 느리게
	if not ctx then
		return
	end
	for owner, pet in pets do
		if not (owner.Parent and pet.model.Parent) then
			pets[owner] = nil
			continue
		end
		if now < pet.nextAt or not ctx.isRacer(owner) then
			continue
		end
		local oh = pet.weld.Part0 :: BasePart
		if not oh then
			continue
		end
		local best, bestD = nil, pet.item.range
		for _, other in Players:GetPlayers() do
			if other ~= owner and ctx.isRacer(other) and not (owner.Team and owner.Team == other.Team and not owner.Neutral) then
				local c = other.Character
				local th = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
				if th then
					local dist = (th.Position - oh.Position).Magnitude
					if dist < bestD then
						best, bestD = other, dist
					end
				end
			end
		end
		if best then
			pet.nextAt = now + pet.item.cd
			local th = (best.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
			petLunge(pet, th.Position)
			local dir = th.Position - oh.Position
			dir = V(dir.X, 0, dir.Z)
			dir = if dir.Magnitude > 0.1 then dir.Unit else V(1, 0, 0)
			local eff = pet.item.effect
			local text = string.format("%s의 %s에게 %s!", owner.DisplayName, pet.item.name, if eff == "slow" then "발이 걸렸어요" else "밀렸어요")
			if eff == "push" or eff == "both" then
				ctx.effect:FireClient(best, "petPush", dir * pet.item.power, text)
			end
			if eff == "slow" or eff == "both" then
				ctx.effect:FireClient(best, "monsterSlow", "🐾 " .. text)
			end
			ctx.effect:FireClient(owner, "petHit", pet.item.name, best.DisplayName)
		end
	end
end

---------------------------------------------------------------- 시작

function Economy.init(c)
	ctx = c
	local Remotes = Shared:WaitForChild("Remotes")
	local rf = Remotes:FindFirstChild("ShopAction")
	if not rf then
		rf = Instance.new("RemoteFunction")
		rf.Name = "ShopAction"
		rf.Parent = Remotes
	end
	local last: { [Player]: number } = {}
	;(rf :: RemoteFunction).OnServerInvoke = function(p, action, id)
		if (last[p] or 0) > os.clock() then
			return false, "잠시 후 다시"
		end
		last[p] = os.clock() + 0.25
		return shopAction(p, action, id)
	end

	local function onPlayer(p: Player)
		p.CharacterAdded:Connect(function(char)
			char:WaitForChild("HumanoidRootPart", 10)
			char:WaitForChild("Humanoid", 10)
			task.wait(0.5) -- 아바타 외형 적용 후
			if p.Parent and p.Character == char then
				Economy.applyCosmetics(p)
			end
		end)
		task.spawn(function()
			load(p)
			if p.Character then
				Economy.applyCosmetics(p)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		save(p)
		data[p], loaded[p], dirty[p], collected[p], movers[p], pets[p], treadT[p], last[p], devs[p] = nil, nil, nil, nil, nil, nil, nil, nil, nil
	end)
	game:BindToClose(function()
		for _, p in Players:GetPlayers() do
			save(p)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(90)
			for p in dirty do
				save(p)
			end
		end
	end)

	refreshCoins()
	CollectionService:GetInstanceAddedSignal("RunnerCoin"):Connect(refreshCoins)
	CollectionService:GetInstanceRemovedSignal("RunnerCoin"):Connect(refreshCoins)

	-- [v5] 로벅스 코인 충전 (Developer Product). productId 가 0 이 아닌 팩만 처리
	local MarketplaceService = game:GetService("MarketplaceService")
	local receipts = nil
	pcall(function()
		receipts = DataStoreService:GetDataStore("SkyDashReceiptsV1")
	end)
	local packById: { [number]: any } = {}
	for _, pk in Shop.CoinPacks do
		if pk.productId and pk.productId ~= 0 then
			packById[pk.productId] = pk
		end
	end
	if next(packById) then
		MarketplaceService.ProcessReceipt = function(info)
			local pk = packById[info.ProductId]
			local p = Players:GetPlayerByUserId(info.PlayerId)
			if not (pk and p and data[p]) then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			-- 같은 영수증 중복 지급 방지
			local key = "r_" .. info.PurchaseId
			if receipts then
				local okGet, done = pcall(function()
					return receipts:GetAsync(key)
				end)
				if not okGet then
					return Enum.ProductPurchaseDecision.NotProcessedYet
				end
				if done then
					return Enum.ProductPurchaseDecision.PurchaseGranted
				end
			end
			Economy.addCoins(p, pk.coins, pk.name .. " 충전 완료!")
			save(p)
			if receipts then
				local okSet = pcall(function()
					receipts:SetAsync(key, true)
				end)
				if not okSet then
					return Enum.ProductPurchaseDecision.NotProcessedYet
				end
			end
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end

	-- 로비 돔(스피어) + 넓어진 광장
	local okDome, errDome = pcall(function()
		require(script.Parent:WaitForChild("LobbyDome")).build()
	end)
	if not okDome then
		warn("[LobbyDome] ", errDome)
	end
	buildZone()
	RunService.Heartbeat:Connect(loop)
end

return Economy
