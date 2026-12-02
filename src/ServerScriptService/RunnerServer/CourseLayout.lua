-- ServerScriptService/RunnerServer/CourseLayout
-- 코스 설계도. 숫자만 고치면 TrackBuilder가 그대로 만듭니다.
--   d       : 출발선부터의 거리(스터드, 트랙 진행 방향)
--   lateral : 좌우 위치 (+ = 오른쪽), 트랙 기본 폭은 Config.TRACK_WIDTH (28)
--   h       : 둘길 표면 기준 높이
-- 바꾼 뒤 맵을 다시 만들려면 Workspace.RunnerMap.Track 을 지우고 플레이 (없는 부분만 생성됨)
-- 수동으로 맵을 꾸밀 때는 같은 태그(Config.Tags)만 붙이면 진행도/착지/완주가 그대로 동작

local Layout = {}

-- [v2] 하늘에 떠 있는 굽은 코스. 경로 노드를 잇는 발판이 자동 생성됨
--   path 노드: d(거리), lat(좌우 중심), h(높이), w(폭), gap=true 이면 다음 노드까지 비움(구덩이)
--   같은 d 로 노드 두 개를 연속 배치하면 절벽 낙차(드롭)
--   아이템의 lateral 은 그 지점 경로 중심 기준 오프셋, h 를 안 주면 경로 높이 사용
--   (아래 v1 floors/blocks/ramps 표는 더 이상 사용 안 함)

-- 구간 이름 (HUD에 현재 구간 표시)
Layout.sections = {
	{ from = -20, to = 200, name = "초반 · S자 커브 가속" },
	{ from = 200, to = 395, name = "오르막 · 공중 다리" },
	{ from = 395, to = 600, name = "하늘 정원 · 점프 패드" },
	{ from = 600, to = 785, name = "석주 점프 & 지름길" },
	{ from = 785, to = 970, name = "결승 스퍼트 · 대왕 문어" },
}

Layout.path = {
	-- 초반: S자 커브
	{ d = -16, lat = 0, h = 0, w = 40 },
	{ d = 60, lat = 0, h = 0, w = 40 },
	{ d = 110, lat = -16, h = 0, w = 34 },
	{ d = 160, lat = 14, h = 0, w = 34 },
	{ d = 200, lat = 0, h = 0, w = 40 },
	-- 오르막: 경사로 → 좁은 공중 다리 → 구덩이
	{ d = 225, lat = 0, h = 0, w = 36 },
	{ d = 265, lat = 0, h = 12, w = 30 },
	{ d = 290, lat = -10, h = 12, w = 22 },
	{ d = 322, lat = 10, h = 18, w = 20 },
	{ d = 345, lat = 10, h = 18, w = 24, gap = true },
	{ d = 357, lat = 4, h = 18, w = 22 },
	{ d = 378, lat = -4, h = 18, w = 26 },
	{ d = 392, lat = 0, h = 18, w = 32, gap = true }, -- 점프 패드로만 넘어가는 낭떠러지
	-- 하늘 정원 (위층)
	{ d = 404, lat = 0, h = 44, w = 32 },
	{ d = 440, lat = 0, h = 44, w = 32 },
	{ d = 475, lat = -14, h = 44, w = 26 },
	{ d = 510, lat = 12, h = 44, w = 26 },
	{ d = 540, lat = 0, h = 44, w = 32 },
	{ d = 580, lat = 0, h = 20, w = 30 },
	{ d = 600, lat = 0, h = 20, w = 30 },
	{ d = 600, lat = 0, h = 0, w = 36 }, -- 절벽 드롭
	-- 석주 점프 구간 (석주는 islands)
	{ d = 640, lat = 0, h = 0, w = 36, gap = true },
	{ d = 706, lat = 0, h = 0, w = 34 },
	{ d = 740, lat = 0, h = 0, w = 34 },
	{ d = 762, lat = -12, h = 0, w = 30 },
	{ d = 785, lat = 0, h = 0, w = 40 },
	-- 결승 스퍼트
	{ d = 962, lat = 0, h = 0, w = 40 },
}

-- 따로 떠 있는 발판/다리 (경로와 별개). lat/h 는 절대값(트랙 중심 기준)
Layout.islands = {
	{ from = 652, to = 662, lat = -8, h = 4, w = 12 },
	{ from = 670, to = 680, lat = 6, h = 8, w = 12 },
	{ from = 688, to = 698, lat = -3, h = 4, w = 13 },
}
-- 지름길 공중 다리 (632 옆길 점프 패드로 올라감)
Layout.bridges = {
	{ { d = 650, lat = 13, h = 26, w = 11 }, { d = 735, lat = 13, h = 26, w = 11 } },
}

-- 경로 샘플링: 거리 d 지점의 중심 lat, 높이 h, 폭 w, 진행 방향(수평)
local FWD = Vector3.new(0, 0, -1)
function Layout.sample(d: number)
	local path = Layout.path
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
		return n.lat, n.h, n.w, FWD
	end
	local a, b = path[best], path[best + 1]
	local k = (d - a.d) / (b.d - a.d)
	local lat = a.lat + (b.lat - a.lat) * k
	local h = a.h + (b.h - a.h) * k
	local w = a.w + (b.w - a.w) * k
	local dir = Vector3.new(b.lat - a.lat, 0, -(b.d - a.d)).Unit
	return lat, h, w, dir
end

-- 바닥 (지면까지 채워진 둘길). 빈 곳 = 물 구덩이(빠지면 체크포인트 복귀)
Layout.floors = {
	-- 초반
	{ from = -16, to = 185, width = 28, color = "floorA", parapet = true },
	-- 중반: 점점 좁아지는 다리
	{ from = 185, to = 222, width = 16, color = "stoneLight" },
	{ from = 222, to = 258, width = 10, color = "stoneLight" },
	-- (258~266 구덩이)
	{ from = 266, to = 337, width = 28, color = "floorB", parapet = true },
	-- 물 위 석주 점프
	{ from = 344, to = 354, width = 12, lateral = -5, color = "stoneLight" },
	{ from = 361, to = 371, width = 12, lateral = 5, color = "stoneLight" },
	{ from = 378, to = 388, width = 12, lateral = -5, color = "stoneLight" },
	{ from = 395, to = 403, width = 12, lateral = 0, color = "stoneLight" },
	{ from = 409, to = 505, width = 28, color = "floorA", parapet = true },
	-- 후반: 결승 스퍼트 직선
	{ from = 505, to = 700, width = 28, color = "floorB", parapet = true },
}

-- 올라서는 블록 (낮은 발판, 고지대). h = 윗면 높이
Layout.blocks = {
	{ from = 92, to = 100, lateral = -7, width = 10, h = 1.5, color = "stoneLight" },
	{ from = 103, to = 111, lateral = 7, width = 10, h = 1.5, color = "stoneLight" },
	{ from = 114, to = 122, lateral = -7, width = 10, h = 1.5, color = "stoneLight" },
	{ from = 460, to = 490, width = 28, h = 6, color = "floorB", parapet = true },
}

Layout.ramps = {
	{ from = 440, to = 460, h0 = 0, h1 = 6 },
	{ from = 490, to = 505, h0 = 6, h1 = 0 },
}

-- 장애물/마커
--   boost      : 빠른 발판
--   hurdle     : 허들 (height 기본 3)
--   slideBar   : 슬라이딩으로만 통과
--   laneWall   : 피해야 하는 벽
--   mover      : 움직이는 장애물  kind = "Slide"(좌우 왕복) | "Spin"(회전 막대)
--   checkpoint : 부활 지점 (index 순서대로)
--   finish     : 결승선 (진행도 100% 기준)
--   jumpPad    : 밟으면 위로 발사 (rise = 올라갈 높이, width)
Layout.items = {
	-- 초반: S자 커브 + 낮은 허들
	{ type = "boost", d = 20 },
	{ type = "hurdle", d = 48, height = 2 },
	{ type = "boost", d = 100, lateral = 6 },
	{ type = "hurdle", d = 135, height = 2 },
	{ type = "slideBar", d = 185 },
	{ type = "checkpoint", d = 210, index = 1 },
	-- 오르막 + 공중 다리
	{ type = "boost", d = 228 },
	{ type = "mover", kind = "Slide", d = 300, width = 6, height = 5, amplitude = 6, period = 2.2 },
	{ type = "checkpoint", d = 368, index = 2 },
	{ type = "jumpPad", d = 385, rise = 26, width = 30 },
	-- 하늘 정원
	{ type = "checkpoint", d = 418, index = 3 },
	{ type = "boost", d = 450, lateral = -8 },
	{ type = "boost", d = 450, lateral = 8 },
	{ type = "mover", kind = "Slide", d = 492, width = 7, height = 6, amplitude = 8, period = 2.4 },
	{ type = "mover", kind = "Spin", d = 528, length = 28, period = 3.2 },
	{ type = "slideBar", d = 555 },
	-- 석주 점프 + 옆길 지름길
	{ type = "checkpoint", d = 615, index = 4 },
	{ type = "jumpPad", d = 630, lateral = 12, rise = 26, width = 9 },
	{ type = "boost", d = 668, abs = true, lat = 13, h = 26 },
	{ type = "boost", d = 705, abs = true, lat = 13, h = 26 },
	{ type = "mover", kind = "Slide", d = 722, width = 8, height = 6, amplitude = 10, period = 2.6 },
	{ type = "mover", kind = "Slide", d = 750, width = 8, height = 6, amplitude = 9, period = 2.6, phase = math.pi },
	-- 결승 스퍼트 (결승선 앞 대왕 문어)
	{ type = "checkpoint", d = 792, index = 5 },
	{ type = "boost", d = 815 },
	{ type = "boost", d = 845, lateral = -8 },
	{ type = "finish", d = 900 },
	{ type = "endWall", d = -17 },
	{ type = "endWall", d = 963 },
}

-- 작은 먹물 문어 (side: -1 왼쪽 / 1 오른쪽 항아리)
Layout.octopi = {
	{ d = 120, side = -1 },
	{ d = 250, side = 1 },
	{ d = 470, side = 1 },
	{ d = 545, side = -1 },
	{ d = 745, side = -1 },
	{ d = 830, side = 1 },
}

-- 대왕 문어 (오른쪽 호수) + 내리찍는 촉수 위치
Layout.giant = { d = 874, slams = { 852, 870, 888 } }
Layout.lake = { from = 834, to = 918 } -- 이 구간 오른쪽은 건물 대신 호수

return Layout
