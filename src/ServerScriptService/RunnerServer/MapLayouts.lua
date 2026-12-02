-- ServerScriptService/RunnerServer/MapLayouts (v4)
-- [v4] 레이싱 코스: 진행 방향을 0° / ±90° 로만 꺾는 90° 코너(드리프트 구간) + 부스터 발판 연속 배치
--      방향이 항상 -90°~+90° 라 트랙은 계단식으로 계속 앞(-Z)으로만 나아가고 스스로 겹치지 않음
-- 맵 id → 코스 설계도(layout). 같은 id 는 항상 같은 코스 (시드 고정)
--   path    : 트랙 좌표 노드 {d, lat, h, w, gap}
--   turns   : 중심선 좌/우회전 {from, to, angle(도, + = 우회전)}  → TrackMath
--   islands / bridges / caves / items / minions / boss / arena
-- 눈 테마 = 내리막 빙판 활강(downhill). 도전 모드 = 스피드전 코스 + 추격 보스

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Catalog = require(Shared:WaitForChild("MapCatalog"))

local C3 = Color3.fromRGB
local M = Enum.Material

local MapLayouts = {}

MapLayouts.Themes = {
	desert = { floorA = C3(234, 208, 160), floorB = C3(218, 186, 136), trim = C3(232, 184, 64), pillar = C3(190, 152, 102), bldA = C3(226, 196, 146), bldB = C3(244, 226, 188), accent = C3(38, 78, 168), ground = C3(236, 205, 150), groundMat = M.Sand, floorMat = M.Sandstone, water = C3(60, 176, 200), cloud = C3(255, 255, 255), prop = "palm", landmark = "pyramid", minions = { "anubis", "pharaoh" }, boss = "sphinx" },
	snow = { floorA = C3(225, 240, 255), floorB = C3(200, 225, 248), trim = C3(120, 200, 255), pillar = C3(160, 190, 215), bldA = C3(240, 245, 252), bldB = C3(130, 160, 190), accent = C3(90, 170, 255), ground = C3(245, 250, 255), groundMat = M.Snow, floorMat = M.Ice, water = C3(150, 210, 240), cloud = C3(240, 248, 255), prop = "pine", landmark = "peak", minions = { "yeti" }, boss = "bigyeti", caveColor = C3(170, 200, 230), caveMat = M.Glacier, crystal = C3(120, 220, 255) },
	beach = { floorA = C3(245, 225, 180), floorB = C3(196, 150, 104), trim = C3(255, 120, 90), pillar = C3(140, 98, 58), bldA = C3(255, 240, 210), bldB = C3(80, 200, 190), accent = C3(255, 90, 120), ground = C3(50, 170, 210), groundMat = M.SmoothPlastic, floorMat = M.WoodPlanks, water = C3(40, 190, 210), cloud = C3(255, 255, 255), prop = "palm", landmark = "island", minions = { "octopus", "eel" }, boss = "giantocto" },
	jungle = { floorA = C3(128, 140, 104), floorB = C3(104, 118, 86), trim = C3(220, 190, 90), pillar = C3(92, 100, 72), bldA = C3(120, 132, 98), bldB = C3(62, 120, 52), accent = C3(230, 80, 60), ground = C3(56, 118, 48), groundMat = M.Grass, floorMat = M.Slate, water = C3(60, 150, 120), cloud = C3(235, 255, 235), prop = "palm", landmark = "pyramid", minions = { "lizard" }, boss = "lizardking" },
	neon = { floorA = C3(48, 48, 70), floorB = C3(34, 34, 52), trim = C3(0, 255, 240), pillar = C3(60, 60, 80), bldA = C3(34, 34, 56), bldB = C3(255, 60, 200), accent = C3(255, 230, 0), ground = C3(20, 20, 30), groundMat = M.Asphalt, floorMat = M.SmoothPlastic, water = C3(0, 200, 255), cloud = C3(120, 90, 200), prop = "lamp", landmark = "tower", glow = true, minions = { "drone" }, boss = "dragon" },
	hell = { floorA = C3(74, 34, 32), floorB = C3(52, 22, 22), trim = C3(255, 80, 20), pillar = C3(42, 16, 16), bldA = C3(62, 22, 22), bldB = C3(255, 60, 10), accent = C3(255, 160, 40), ground = C3(210, 50, 10), groundMat = M.CrackedLava, floorMat = M.Basalt, water = C3(255, 90, 10), cloud = C3(70, 24, 20), prop = "rock", landmark = "peak", glow = true, minions = { "satan" }, boss = "cerberus" },
	factory = { floorA = C3(150, 150, 160), floorB = C3(112, 112, 122), trim = C3(255, 200, 0), pillar = C3(90, 90, 100), bldA = C3(120, 120, 130), bldB = C3(200, 100, 40), accent = C3(255, 200, 0), ground = C3(70, 70, 75), groundMat = M.Concrete, floorMat = M.DiamondPlate, water = C3(90, 200, 120), cloud = C3(200, 200, 200), prop = "gear", landmark = "tower", minions = { "robot" }, boss = "titan" },
	pirate = { floorA = C3(176, 126, 80), floorB = C3(140, 95, 55), trim = C3(230, 190, 80), pillar = C3(100, 70, 40), bldA = C3(200, 170, 130), bldB = C3(120, 40, 40), accent = C3(230, 190, 80), ground = C3(30, 110, 160), groundMat = M.SmoothPlastic, floorMat = M.WoodPlanks, water = C3(30, 140, 180), cloud = C3(255, 255, 255), prop = "mast", landmark = "island", minions = { "skeleton" }, boss = "ghostcaptain" },
	space = { floorA = C3(200, 210, 230), floorB = C3(150, 160, 190), trim = C3(90, 200, 255), pillar = C3(100, 110, 140), bldA = C3(170, 180, 210), bldB = C3(90, 120, 255), accent = C3(255, 120, 220), ground = C3(15, 15, 35), groundMat = M.SmoothPlastic, floorMat = M.Metal, water = C3(120, 90, 255), cloud = C3(150, 120, 255), prop = "crystal", landmark = "planet", glow = true, minions = { "alien" }, boss = "mothership" },
	candy = { floorA = C3(255, 205, 225), floorB = C3(255, 240, 205), trim = C3(255, 90, 150), pillar = C3(140, 90, 60), bldA = C3(255, 230, 240), bldB = C3(120, 200, 255), accent = C3(255, 220, 90), ground = C3(110, 70, 50), groundMat = M.SmoothPlastic, floorMat = M.SmoothPlastic, water = C3(110, 60, 40), cloud = C3(255, 230, 245), prop = "lollipop", landmark = "cake", minions = { "gummy" }, boss = "jellyking" },
	carnival = { floorA = C3(225, 50, 75), floorB = C3(250, 240, 230), trim = C3(255, 210, 60), pillar = C3(110, 60, 150), bldA = C3(120, 50, 160), bldB = C3(255, 90, 150), accent = C3(80, 220, 255), ground = C3(40, 30, 55), groundMat = M.SmoothPlastic, floorMat = M.SmoothPlastic, water = C3(120, 60, 200), cloud = C3(90, 70, 130), prop = "tent", landmark = "ferris", glow = true, minions = { "clown", "bunny" }, boss = "jester" },
}

-- 맵별 조각 비율 (w = 기본 폭, A = 좌우 흔들림, rise = 점프 패드 높이, turn = 커브 빈도, turnMax = 최대 각도)
local Recipes = {
	desert_speed = { w = 38, A = 10, rise = 24, turn = 0.6, turnMax = 55, pool = { straight = 2, scurve = 2, climb = 2, descent = 2, pad = 2, islands = 1, shortcut = 1, boostline = 2, hurdles = 1, slidebar = 1, movers = 1, pit = 1, drop = 1 } },
	snow_speed = { w = 36, A = 10, turn = 0.65, turnMax = 50, downhill = true, pool = { slope = 5, flat = 1, cave = 2, pit = 1, hurdles = 1, scurve = 2, boostline = 2, movers = 1 } },
	beach_speed = { w = 36, A = 10, rise = 22, turn = 0.6, turnMax = 50, pool = { straight = 2, islands = 3, pit = 2, narrow = 2, scurve = 2, boostline = 2, pad = 1, hurdles = 1, shortcut = 1 } },
	jungle_speed = { w = 38, A = 10, rise = 22, turn = 0.7, turnMax = 60, pool = { climb = 3, descent = 3, scurve = 2, hurdles = 2, straight = 2, boostline = 2, pad = 1, movers = 1, drop = 1, cave = 1 } },
	neon_speed = { w = 34, A = 12, rise = 26, turn = 0.6, turnMax = 60, pool = { straight = 3, boostline = 3, shortcut = 2, scurve = 2, zigzag = 1, pad = 1, drop = 1, spinner = 1, slidebar = 1, climb = 1, descent = 1 } },
	hell_speed = { w = 30, A = 10, rise = 24, turn = 0.7, turnMax = 60, pool = { narrow = 3, pit = 3, islands = 2, zigzag = 2, drop = 2, climb = 2, descent = 1, pad = 1, boostline = 1, spinner = 1, cave = 1 } },
	factory_speed = { w = 36, A = 10, rise = 22, turn = 0.55, turnMax = 50, pool = { movers = 3, spinner = 3, slidebar = 2, straight = 1, scurve = 1, boostline = 2, pit = 1, climb = 1, descent = 1, narrow = 1 } },
	pirate_speed = { w = 34, A = 10, rise = 24, turn = 0.6, turnMax = 55, pool = { pit = 3, islands = 2, pad = 2, narrow = 2, scurve = 2, boostline = 2, drop = 1, climb = 1, descent = 1, movers = 1 } },
	space_speed = { w = 34, A = 12, rise = 28, turn = 0.6, turnMax = 60, pool = { pad = 4, descent = 2, drop = 2, islands = 2, zigzag = 2, boostline = 2, shortcut = 1, spinner = 1, pit = 1 } },
	candy_speed = { w = 40, A = 12, rise = 22, turn = 0.75, turnMax = 60, pool = { scurve = 3, descent = 2, climb = 2, boostline = 2, hurdles = 1, straight = 2, drop = 1, pad = 1, slidebar = 1 } },

	desert_item = { w = 46, A = 10, rise = 22, turn = 0.55, turnMax = 50, pool = { straight = 3, scurve = 2, hurdles = 2, movers = 1, climb = 1, descent = 1, pad = 1, spinner = 1 } },
	snow_item = { w = 44, A = 10, turn = 0.6, turnMax = 45, downhill = true, pool = { slope = 5, flat = 2, cave = 2, scurve = 2, hurdles = 1 } },
	beach_item = { w = 44, A = 8, rise = 22, turn = 0.55, turnMax = 45, pool = { straight = 3, scurve = 2, islands = 1, pit = 1, hurdles = 1, boostline = 1, pad = 1 } },
	jungle_item = { w = 42, A = 10, rise = 22, turn = 0.65, turnMax = 55, pool = { climb = 2, descent = 2, scurve = 2, straight = 2, narrow = 1, shortcut = 1, hurdles = 1, cave = 1 } },
	neon_item = { w = 44, A = 8, rise = 24, turn = 0.55, turnMax = 55, pool = { straight = 4, boostline = 2, slidebar = 1, spinner = 1, scurve = 1, shortcut = 1, climb = 1, descent = 1 } },
	hell_item = { w = 40, A = 10, rise = 22, turn = 0.6, turnMax = 55, pool = { scurve = 2, pit = 2, drop = 1, climb = 1, descent = 1, spinner = 1, movers = 1, straight = 2, cave = 1 } },
	factory_item = { w = 44, A = 8, rise = 22, turn = 0.5, turnMax = 45, pool = { spinner = 3, movers = 2, straight = 2, slidebar = 1, scurve = 1, climb = 1, descent = 1, drop = 1 } },
	pirate_item = { w = 42, A = 10, rise = 22, turn = 0.55, turnMax = 50, pool = { straight = 2, pit = 1, pad = 1, scurve = 2, narrow = 1, hurdles = 1, movers = 1 } },
	space_item = { w = 44, A = 12, rise = 26, turn = 0.55, turnMax = 55, pool = { pad = 3, descent = 2, scurve = 2, straight = 2, islands = 1 } },
	carnival_speed = { w = 36, A = 10, rise = 24, pool = { spinner = 3, movers = 3, boostline = 3, pad = 2, scurve = 2, straight = 1, hurdles = 1, drop = 1, slidebar = 1 } },
	carnival_item = { w = 44, A = 10, rise = 22, pool = { spinner = 2, movers = 2, straight = 2, scurve = 2, boostline = 1, pad = 1, hurdles = 1 } },
	candy_item = { w = 48, A = 12, rise = 22, turn = 0.7, turnMax = 60, pool = { scurve = 3, straight = 3, climb = 1, descent = 1, hurdles = 1, boostline = 1 } },
}

local MAX_H, MAX_LAT = 56, 14
local CORNER_R = 44 -- 90° 코너 반지름 (트랙 중심선 기준)
local GAP_PIECES = { pit = true, pad = true, islands = true }
local DOWNHILL_START = 150

local function seedOf(id: string): number
	local s = 7
	for i = 1, #id do
		s = (s * 31 + string.byte(id, i)) % 2147483647
	end
	return s
end

function MapLayouts.get(id: string)
	local info = Catalog.ById[id] or Catalog.ById[Catalog.DEFAULT]
	id = info.id
	local baseId = info.base or id
	local recipe = Recipes[baseId]
	local isItem = info.mode == "Item"
	local challenge = info.mode == "Challenge"
	local downhill = recipe.downhill == true
	local target = if isItem then Config.ITEM_MAP_LENGTH else Config.SPEED_MAP_LENGTH
	local rng = Random.new(seedOf(baseId))
	local W0, A, RISE = recipe.w, recipe.A, recipe.rise or 22
	local theme = MapLayouts.Themes[info.theme]

	local L = {
		id = id,
		name = Catalog.fullName(id),
		mode = info.mode,
		themeId = info.theme,
		theme = theme,
		downhill = downhill,
		challenge = challenge,
		indoor = info.indoor,
		spin = info.spin,
		path = {},
		turns = {},
		islands = {},
		bridges = {},
		caves = {},
		items = {},
		minions = {},
		sections = {},
	}
	local startH = if downhill then DOWNHILL_START else 0
	L.startH = startH
	local finaleAt = target - 260

	-- 내리막 높이 프로파일: 처음 1000 은 베이스플레이트 위(높이 -10 까지), 그 뒤 계속 하강
	local function hillAt(d: number): number
		if d < 120 then
			return startH
		elseif d < 1000 then
			return startH - (startH + 10) * ((d - 120) / 880)
		end
		return -10 - 400 * math.clamp((d - 1000) / (finaleAt - 1000), 0, 1)
	end

	local cur = { d = -16, lat = 0, h = startH, w = 40 }
	table.insert(L.path, { d = cur.d, lat = 0, h = startH, w = 40 })
	local function node(dd: number, lat: number, h: number, w: number, keepH: boolean?)
		lat = math.clamp(lat, -MAX_LAT, MAX_LAT)
		w = math.max(12, w)
		local nd = cur.d + dd
		if downhill and not keepH then
			h = math.min(cur.h, hillAt(nd))
		end
		cur = { d = nd, lat = lat, h = h, w = w }
		table.insert(L.path, { d = nd, lat = lat, h = h, w = w })
	end
	local function gap()
		L.path[#L.path].gap = true
	end
	local function item(t)
		table.insert(L.items, t)
	end
	local function sideLat(w: number): number
		return rng:NextNumber(-1, 1) * math.max(0, w / 2 - 6)
	end
	local function boost(d: number, w: number)
		item({ type = "boost", d = d, lateral = sideLat(w) })
	end

	local P = {}
	function P.straight()
		local s, len = cur.d, rng:NextInteger(60, 90)
		node(len, cur.lat, cur.h, W0)
		if not isItem or rng:NextNumber() < 0.4 then
			boost(s + len * 0.3, W0)
			if not isItem then
				boost(s + len * 0.75, W0)
			end
		end
	end
	function P.scurve()
		local sgn = if rng:NextNumber() < 0.5 then -1 else 1
		if math.abs(cur.lat) > 6 then
			sgn = -math.sign(cur.lat)
		end
		local s = cur.d
		node(50, sgn * A, cur.h, W0 - 4)
		node(50, -sgn * A * 0.5, cur.h, W0 - 4)
		if not isItem then
			boost(s + 75, W0 - 6)
		end
	end
	function P.zigzag()
		local sgn = if rng:NextNumber() < 0.5 then -1 else 1
		for i = 1, 3 do
			node(40, sgn * A * (if i % 2 == 0 then -1 else 1), cur.h, W0 - 8)
		end
	end
	function P.climb()
		if downhill then
			return P.slope()
		end
		local dh = rng:NextInteger(10, 14)
		if cur.h + dh > MAX_H then
			return P.descent()
		end
		node(40, cur.lat, cur.h + dh, W0 - 4)
		node(30, cur.lat, cur.h, W0 - 4)
	end
	function P.descent()
		local dh = math.min(cur.h, rng:NextInteger(12, 18))
		if dh < 4 then
			return P.straight()
		end
		node(40, cur.lat, cur.h - dh, W0 - 2)
		node(25, cur.lat, cur.h, W0)
		if not isItem then
			boost(cur.d - 12, W0)
		end
	end
	function P.drop()
		if cur.h < 14 then
			return P.climb()
		end
		node(30, cur.lat, cur.h, W0)
		node(0, cur.lat, cur.h - math.min(cur.h, 18), W0 + 2, true)
		node(40, cur.lat, cur.h, W0)
	end
	function P.pit()
		node(20, cur.lat, cur.h, W0 - 2)
		gap()
		node(12, cur.lat, cur.h, W0 - 2)
		node(30, cur.lat, cur.h, W0)
	end
	function P.pad()
		local rise = math.min(RISE, MAX_H + 6 - cur.h)
		if rise < 12 or downhill then
			return P.descent()
		end
		local s = cur.d
		node(22, cur.lat, cur.h, W0 - 2)
		item({ type = "jumpPad", d = s + 12, rise = rise, width = W0 - 4 })
		gap()
		node(14, cur.lat, cur.h + rise, W0)
		node(50, cur.lat, cur.h, W0)
		if not isItem then
			boost(cur.d - 14, W0)
		end
	end
	function P.islands()
		node(20, cur.lat, cur.h, W0 - 2)
		gap()
		local d0, lat, h = cur.d, cur.lat, cur.h
		table.insert(L.islands, { from = d0 + 12, to = d0 + 22, lat = lat - 7, h = h + 3, w = 12 })
		table.insert(L.islands, { from = d0 + 30, to = d0 + 40, lat = lat + 6, h = h + 6, w = 12 })
		table.insert(L.islands, { from = d0 + 48, to = d0 + 58, lat = lat - 2, h = h + 3, w = 13 })
		node(66, lat, h, W0)
		node(30, lat, h, W0)
	end
	function P.narrow()
		local s = cur.d
		node(8, cur.lat, cur.h, 14)
		node(70, cur.lat, cur.h, 14)
		item({ type = "mover", kind = "Slide", d = s + 44, width = 4, height = 5, amplitude = 3, period = 1.9 })
		node(8, cur.lat, cur.h, W0)
	end
	function P.movers()
		local s = cur.d
		node(90, cur.lat, cur.h, W0)
		local amp = math.max(3, W0 / 2 - 6)
		item({ type = "mover", kind = "Slide", d = s + 30, width = 8, height = 6, amplitude = amp, period = 2.6 })
		item({ type = "mover", kind = "Slide", d = s + 62, width = 8, height = 6, amplitude = amp, period = 2.6, phase = math.pi })
	end
	function P.spinner()
		local s = cur.d
		node(70, cur.lat, cur.h, W0)
		item({ type = "mover", kind = "Spin", d = s + 35, length = W0 - 10, period = 3.2 })
	end
	function P.slidebar()
		local s = cur.d
		node(70, cur.lat, cur.h, W0)
		item({ type = "hurdle", d = s + 15, height = 2 })
		item({ type = "slideBar", d = s + 45 })
	end
	function P.hurdles()
		local s = cur.d
		node(70, cur.lat, cur.h, W0)
		item({ type = "hurdle", d = s + 20, height = 2 })
		item({ type = "hurdle", d = s + 48, height = 2.5 })
	end
	-- 부스터 연속 발판: 끊김 없이 이어 밟을 수 있는 간격(부스트 지속 시간 안). 살짝 지그재그라 좌우 조작 필요
	function P.boostline()
		local s = cur.d
		node(130, cur.lat, cur.h, W0)
		if isItem then
			boost(s + 40, W0)
			boost(s + 90, W0)
		else
			local lat = sideLat(W0) * 0.6
			local swing = math.min(7, W0 / 2 - 8)
			for i, k in { 12, 36, 60, 84, 108 } do
				item({ type = "boost", d = s + k, lateral = lat + (if i % 2 == 0 then swing else -swing) * 0.6 })
			end
		end
	end
	function P.shortcut()
		local w = math.max(W0, 36)
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local s, lat, h = cur.d, cur.lat, cur.h
		node(20, lat, h, w)
		item({ type = "jumpPad", d = s + 10, lateral = side * (w / 2 - 5), rise = 24, width = 8 })
		node(100, lat, h, w)
		item({ type = "mover", kind = "Slide", d = s + 70, width = 8, height = 6, amplitude = w / 2 - 8, period = 2.4 })
		local blat = lat + side * (w / 2 - 5)
		table.insert(L.bridges, { { d = s + 30, lat = blat, h = h + 24, w = 11 }, { d = s + 112, lat = blat, h = h + 24, w = 11 } })
		item({ type = "boost", d = s + 55, abs = true, lat = blat, h = h + 24 })
		item({ type = "boost", d = s + 90, abs = true, lat = blat, h = h + 24 })
		node(20, lat, h, w)
	end
	-- 내리막 전용
	function P.slope()
		local s, len = cur.d, rng:NextInteger(80, 120)
		node(len, cur.lat, cur.h, W0)
		if not isItem or rng:NextNumber() < 0.3 then
			boost(s + len * 0.35, W0)
			if not isItem then
				boost(s + len * 0.7, W0)
			end
		end
	end
	function P.flat()
		node(rng:NextInteger(40, 60), cur.lat, cur.h, W0, true)
	end
	-- 동굴 갈림길: 가운데 바위벽으로 나뉘고, 한쪽은 동굴 터널(부스트 있음) / 한쪽은 바깥길(장애물)
	function P.cave()
		local w = math.max(W0, 40)
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local s, lat = cur.d, cur.lat
		node(14, lat, cur.h, w)
		node(150, lat, cur.h, w)
		table.insert(L.caves, { from = s + 14, to = s + 164, side = side })
		item({ type = "boost", d = s + 60, lateral = side * w / 4 })
		item({ type = "boost", d = s + 115, lateral = side * w / 4 })
		item({ type = "mover", kind = "Slide", d = s + 70, lateral = -side * w / 4, width = 6, height = 5, amplitude = w / 4 - 4, period = 2.2 })
		item({ type = "mover", kind = "Slide", d = s + 120, lateral = -side * w / 4, width = 6, height = 5, amplitude = w / 4 - 4, period = 2.2, phase = math.pi })
		node(14, lat, cur.h, W0)
	end

	-- 가중치 뽑기 (같은 조각 연속 방지)
	local names, total = {}, 0
	for name, wgt in recipe.pool do
		table.insert(names, { name = name, w = wgt })
		total += wgt
	end
	table.sort(names, function(a, b)
		return a.name < b.name
	end)
	local last = nil
	local function pick(): string
		for _ = 1, 10 do
			local r = rng:NextNumber() * total
			for _, e in names do
				r -= e.w
				if r <= 0 then
					if e.name ~= last then
						return e.name
					end
					break
				end
			end
		end
		return if downhill then "slope" else "straight"
	end

	-- 출발 직선 (하늘 문 착지 구간, 커브 없음)
	node(76, 0, startH, 40, true)
	item({ type = "boost", d = 22 })
	item({ type = "endWall", d = -17 })

	-- 90° 코너: 진입 직선(중앙 정렬) → 반지름 CORNER_R 호(폭 넓힘, 바깥 가드레일) → 탈출 직선 + 부스터 발판 2연속
	--   heading 은 항상 -90 / 0 / +90 중 하나 → 코스가 계단식으로 앞으로만 진행(자기 교차 없음)
	local heading = 0
	local function corner()
		local target
		if heading == 0 then
			target = if rng:NextNumber() < 0.5 then -90 else 90
		else
			target = 0
		end
		local ang = target - heading
		local wc = math.max(W0 + 6, 40)
		node(26, 0, cur.h, wc)
		local s = cur.d
		local len = math.floor(CORNER_R * math.pi / 2 + 0.5)
		node(len, 0, cur.h, wc)
		table.insert(L.turns, { from = s, to = cur.d, angle = ang })
		item({ type = "corner", from = s, to = cur.d, dir = if ang > 0 then 1 else -1 })
		heading = target
		local e = cur.d
		node(34, 0, cur.h, W0)
		-- 코너 탈출 부스터 2연속 (드리프트 미니부스트와 이어짐)
		if not isItem then
			item({ type = "boost", d = e + 6, lateral = 0 })
			item({ type = "boost", d = e + 28, lateral = 0 })
		elseif rng:NextNumber() < 0.5 then
			item({ type = "boost", d = e + 12, lateral = 0 })
		end
	end
	-- 코너 간격: 옆으로 가는 구간은 짧게(연속 코너 = 드리프트 체인), 앞으로 가는 구간은 길게
	local function nextCornerGap(): number
		if heading ~= 0 then
			return if rng:NextNumber() < 0.45 then rng:NextInteger(30, 70) else rng:NextInteger(120, 240)
		end
		return rng:NextInteger(150, 300) * (if isItem then 1.2 else 1)
	end
	local lastCorner, cornerGap = 0, rng:NextInteger(140, 200)

	local cpIndex, lastCp, lastRow, lastMon = 0, 0, -100, 60
	local minionKinds = theme.minions
	local monIndex = 0
	while cur.d < finaleAt do
		local name = pick()
		if not downhill and cur.h > MAX_H - 6 and name ~= "drop" then
			name = "descent"
		end
		local doCorner = cur.d - lastCorner >= cornerGap and cur.d < finaleAt - 200
		if doCorner then
			name = "corner"
		end
		if cur.d - lastCp >= 230 then
			cpIndex += 1
			lastCp = cur.d
			item({ type = "checkpoint", d = cur.d + 4, index = cpIndex })
		end
		if isItem and cur.d - lastRow >= 115 then
			lastRow = cur.d
			item({ type = "itemRow", d = cur.d + 10 })
		end
		if not GAP_PIECES[name] and name ~= "cave" and name ~= "corner" and cur.d - lastMon >= 300 then
			lastMon = cur.d
			monIndex += 1
			table.insert(L.minions, { d = cur.d + 14, side = if rng:NextNumber() < 0.5 then -1 else 1, kind = minionKinds[(monIndex - 1) % #minionKinds + 1] })
		end
		if doCorner then
			corner()
			lastCorner = cur.d
			cornerGap = nextCornerGap()
		else
			P[name]()
		end
		last = name
	end

	-- 결승 스퍼트: 방향 펴기 → 중앙 정렬 → 긴 직선
	cpIndex += 1
	item({ type = "checkpoint", d = cur.d + 4, index = cpIndex })
	if heading ~= 0 then
		corner() -- 마지막 코너로 앞방향 복귀
	end
	node(30, 0, cur.h, 40, true)
	local f1 = cur.d
	node(220, 0, cur.h, 40, true)
	local finish = f1 + 150
	if isItem then
		item({ type = "itemRow", d = f1 + 20 })
	else
		boost(f1 + 20, 40)
		boost(f1 + 60, 40)
	end
	item({ type = "finish", d = finish })
	item({ type = "endWall", d = cur.d + 1 })
	if not challenge then
		-- 보스 아레나: 결승선 옆 떠 있는 플랫폼
		L.boss = { kind = theme.boss, d = finish - 26, slams = { finish - 48, finish - 30, finish - 12 } }
		L.arena = { from = finish - 66, to = finish + 18 }
	end
	L.finish = finish
	L.length = cur.d

	local names5 = { "출발", "초반", "중반", "후반", "결승 스퍼트" }
	for i = 1, 5 do
		table.insert(L.sections, { from = (i - 1) * finish / 5, to = i * finish / 5, name = names5[i] })
	end

	-- 경로 샘플링: d → 중심 lat, 높이 h, 폭 w
	function L.sample(d: number)
		local path = L.path
		local best
		for i = 1, #path - 1 do
			local a, b = path[i], path[i + 1]
			if b.d > a.d and d >= a.d and d <= b.d then
				best = i
				if not a.gap then
					break
				end
			end
		end
		if not best then
			local n = if d < path[1].d then path[1] else path[#path]
			return n.lat, n.h, n.w
		end
		local a, b = path[best], path[best + 1]
		local k = (d - a.d) / (b.d - a.d)
		return a.lat + (b.lat - a.lat) * k, a.h + (b.h - a.h) * k, a.w + (b.w - a.w) * k
	end

	return L
end

return MapLayouts
