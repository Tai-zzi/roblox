-- ReplicatedStorage/RunnerShared/TrackMath
-- 굽은 트랙 좌표계. 트랙 좌표 (d = 중심선 따라간 거리, lat = 오른쪽(+) 오프셋, h = 높이) ↔ 월드 좌표
-- 중심선은 turns 목록({from, to, angle(도, + = 우회전)})을 적분해서 만듦. 서버/클라이언트가 같은 turns 로 같은 결과
-- 서버는 맵을 지을 때 set(), 클라이언트는 GameState "TrackTurns"(JSON) 를 받아 set()

local TrackMath = {}

local STEP = 2
local DMIN = -400
local ORIGIN = Vector3.new(0, 50, -130)

local turns = {}
local px, pz, ang = {}, {}, {}
local count = 0
local version = 0

local function headingAt(d: number): number
	local a = 0
	for _, t in turns do
		if d > t.from then
			local k = math.clamp((d - t.from) / (t.to - t.from), 0, 1)
			a += math.rad(t.angle) * k
		end
	end
	return a
end

function TrackMath.set(list: { any }?, origin: Vector3?, maxD: number?)
	turns = list or {}
	ORIGIN = origin or ORIGIN
	local last = 0
	for _, t in turns do
		last = math.max(last, t.to)
	end
	local dmax = math.max(last, maxD or 0) + 1200
	count = math.floor((dmax - DMIN) / STEP) + 1
	table.clear(px)
	table.clear(pz)
	table.clear(ang)
	-- d = 0 을 기준으로 앞뒤로 적분
	local i0 = math.floor((0 - DMIN) / STEP) + 1
	px[i0], pz[i0], ang[i0] = ORIGIN.X, ORIGIN.Z, headingAt(0)
	for i = i0 + 1, count do
		local d = DMIN + (i - 1) * STEP
		local a = headingAt(d - STEP / 2)
		px[i] = px[i - 1] + math.sin(a) * STEP
		pz[i] = pz[i - 1] - math.cos(a) * STEP
		ang[i] = headingAt(d)
	end
	for i = i0 - 1, 1, -1 do
		local d = DMIN + (i - 1) * STEP
		local a = headingAt(d + STEP / 2)
		px[i] = px[i + 1] - math.sin(a) * STEP
		pz[i] = pz[i + 1] + math.cos(a) * STEP
		ang[i] = headingAt(d)
	end
	version += 1
end

function TrackMath.version(): number
	return version
end

function TrackMath.turns()
	return turns
end

local function sampleIndex(d: number): (number, number)
	local f = (d - DMIN) / STEP + 1
	local i = math.clamp(math.floor(f), 1, count - 1)
	return i, math.clamp(f - i, 0, 1)
end

-- 중심선 위치(높이 0) + 진행 방향 + 오른쪽 방향 (수평)
function TrackMath.frame(d: number): (Vector3, Vector3, Vector3)
	if count == 0 then
		TrackMath.set({})
	end
	local i, k = sampleIndex(d)
	local x = px[i] + (px[i + 1] - px[i]) * k
	local z = pz[i] + (pz[i + 1] - pz[i]) * k
	local a = ang[i] + (ang[i + 1] - ang[i]) * k
	-- 범위 밖은 직선 연장
	local f = (d - DMIN) / STEP + 1
	if f < 1 then
		local a0 = ang[1]
		local back = (1 - f) * STEP
		x, z, a = px[1] - math.sin(a0) * back, pz[1] + math.cos(a0) * back, a0
	elseif f > count then
		local a1 = ang[count]
		local fwd = (f - count) * STEP
		x, z, a = px[count] + math.sin(a1) * fwd, pz[count] - math.cos(a1) * fwd, a1
	end
	return Vector3.new(x, ORIGIN.Y, z), Vector3.new(math.sin(a), 0, -math.cos(a)), Vector3.new(math.cos(a), 0, math.sin(a))
end

function TrackMath.point(d: number, lat: number?, h: number?): Vector3
	local p, _, r = TrackMath.frame(d)
	return p + r * (lat or 0) + Vector3.new(0, h or 0, 0)
end

-- 진행 방향을 바라보는 CFrame (-Z = 앞, +X = 오른쪽)
function TrackMath.cframe(d: number, lat: number?, h: number?): CFrame
	local p, f, r = TrackMath.frame(d)
	local pos = p + r * (lat or 0) + Vector3.new(0, h or 0, 0)
	return CFrame.fromMatrix(pos, r, Vector3.yAxis, -f)
end

-- 월드 위치 → (d, lat). key 별로 직전 위치를 기억해 빠르게 찾음
local hints = setmetatable({}, { __mode = "k" })
local function dist2(i: number, x: number, z: number): number
	local dx, dz = px[i] - x, pz[i] - z
	return dx * dx + dz * dz
end

function TrackMath.project(pos: Vector3, key: any?): (number, number)
	if count == 0 then
		TrackMath.set({})
	end
	local x, z = pos.X, pos.Z
	local best, bestD = 1, math.huge
	local hint = key and hints[key]
	if hint and hint.v == version then
		local i0 = hint.i
		for i = math.max(1, i0 - 40), math.min(count, i0 + 40) do
			local dd = dist2(i, x, z)
			if dd < bestD then
				best, bestD = i, dd
			end
		end
		-- 창 가장자리면(순간이동 등) 전체 다시 탐색
		if best == math.max(1, i0 - 40) or best == math.min(count, i0 + 40) then
			hint = nil
		end
	end
	if not (hint and hint.v == version) then
		bestD = math.huge
		for i = 1, count, 8 do
			local dd = dist2(i, x, z)
			if dd < bestD then
				best, bestD = i, dd
			end
		end
		local c = best
		for i = math.max(1, c - 8), math.min(count, c + 8) do
			local dd = dist2(i, x, z)
			if dd < bestD then
				best, bestD = i, dd
			end
		end
	end
	if key then
		hints[key] = { i = best, v = version }
	end
	local a = ang[best]
	local dx, dz = x - px[best], z - pz[best]
	local along = dx * math.sin(a) - dz * math.cos(a)
	local lat = dx * math.cos(a) + dz * math.sin(a)
	return DMIN + (best - 1) * STEP + along, lat
end

return TrackMath
