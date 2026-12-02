-- ReplicatedStorage/RunnerShared/Config
-- 서버/클라이언트 공용 설정값. 숫자만 바꿔서 밸런스 조절하세요.

local Config = {}

Config.GAME_TITLE = "SKY DASH"
Config.MAP_NAME = "RunnerMap"

-- 로비/대기열은 협업자 시스템(workspace.Lobby, LobbyPortals)을 사용. QueueMode 속성만 읽음

-- 로비 / 라운드 흐름
Config.MIN_PLAYERS = 1          -- 대기실에 이 인원 이상이면 카운트다운 (1 = 혼자 테스트 가능)
Config.QUEUE_COUNTDOWN = 10     -- 대기실 카운트다운(초)
Config.QUICK_START_COUNTDOWN = 3 -- '바로 시작' 버튼 눌렀을 때(초)
Config.GATE_HOLD_TIME = 3       -- 하늘 문 위 대기(초)
Config.ROUND_TIME_LIMIT = 300    -- 맵은 약 3분 분량, 제한은 5분
Config.MAP_VOTE_TIME = 12       -- 맵 투표 시간(초)
Config.SPEED_MAP_LENGTH = 7200  -- 스피드전 맵 길이(스터드) ≈ 2분 30초 (고속)
Config.ITEM_MAP_LENGTH = 6000   -- 아이템전 맵 길이
Config.RESULTS_TIME = 8

-- 이동
Config.LOBBY_WALK_SPEED = 16
Config.FALL_STEER_SPEED = 14
Config.RUN_SPEED = 38           -- [v4] 기본 전진 속도 상향 (고속 레이싱)
Config.STRAFE_SPEED = 26        -- 좌우 이동 속도 (전진 속도와 별도)
-- 드리프트: 달리는 중 CTRL + 방향키 꾹. 오래 할수록 부스트 단계 상승
Config.DRIFT_LATERAL = 34       -- [v5] 커브 안쪽 드리프트 중 옆 이동 (직선에서는 ×0.45). 앞으로 달리는 중에만 가능
Config.CORNER_SLIP = 0.16       -- [v5] 커브를 빠르게 돌 때 바깥으로 밀려나는 정도 (드리프트로 막기)
Config.DRIFT_KICK = 14          -- 드리프트 시작 순간 옆으로 확 꺾이는 속도
Config.DRIFT_GRIP = 2.2         -- 낮을수록 미끄럽고 조작이 어려움
Config.DRIFT_WOBBLE = 5         -- 드리프트 중 좌우 흔들림
Config.DRIFT_RECOVER = 2.4      -- 드리프트를 놓은 뒤 옆 미끄러짐이 사라지는 속도
Config.DRIFT_MIN_SPEED = 44
Config.DRIFT_SUCCESS = 0.4      -- 이 시간(초) 이상 드리프트하면 '성공' → 떼는 순간 미니 부스트 자동 발동
Config.DRIFT_TIER1 = 0.8         -- 이 시간(초) 이상 드리프트 후 놓으면 1단 부스트
Config.DRIFT_TIER2 = 1.5
Config.DRIFT_BOOST0 = 50
Config.DRIFT_BOOST1 = 58
Config.DRIFT_BOOST2 = 68
-- 공중 부스트: 2단 점프 후 착지 전 SHIFT (점프당 1회)
Config.AIR_BOOST_SPEED = 62
Config.AIR_BOOST_TIME = 0.9
-- 드리프트 부스터 게이지: 드리프트 중 차오름 → 100% 이면 부스터 1개(최대 2) → ↑ 키로 사용
Config.DRIFT_GAUGE_RATE = 45      -- 초당 충전(%)
Config.BOOSTER_MAX = 2
Config.BOOSTER_SPEED = 72
Config.BOOSTER_TIME = 1.8
-- 순간 부스트: 드리프트(CTRL) 중 또는 끝낸 직후 SHIFT
Config.INSTANT_BOOST_WINDOW = 0.45
Config.INSTANT_BOOST_SPEED = 66
Config.INSTANT_BOOST_TIME = 1.0
Config.INSTANT_GAUGE = 12
-- 점프 패드
Config.JUMP_PAD_EXTRA = 7         -- 목표 높이보다 이만큼 더 높이 뜨기
-- 전력 질주 (Shift 누르고 있는 동안 스태미나 소모)
Config.SPRINT_SPEED = 46
Config.STAMINA_MAX = 100
Config.STAMINA_DRAIN = 38       -- 초당 소모
Config.STAMINA_REGEN = 16       -- 초당 회복
Config.STAMINA_MIN_START = 12   -- 이만큼은 있어야 다시 질주 시작
-- 착지 대시: 착지 순간(전후 WINDOW초)에 대시키 → 감속 없이 최고 속도
Config.LANDING_DASH_SPEED = 56
Config.LANDING_DASH_DURATION = 0.9
Config.LANDING_DASH_WINDOW = 0.22
-- 분노(Fury): 게이지 100%에서 Z/R → 무적 + 최고 속도 + 오라
Config.FURY_DURATION = 5
Config.FURY_SPEED = 70
Config.FURY_PER_SECOND = 3.5    -- 달리는 동안 초당 충전
Config.FURY_BOOST_PAD = 12
Config.FURY_LANDING_DASH = 8
Config.FURY_START_BOOST = 15
Config.FURY_STOMP = 15
Config.FURY_HIT = 6             -- 맞으면 조금 차오름
-- 피격/밟기
Config.STUMBLE_TIME = 1.0       -- 넘어졌다 일어나는 시간
Config.STOMP_BOUNCE = 48
-- 카메라
Config.FOV_MIN = 70
Config.FOV_MAX = 92
Config.BOOST_SPEED = 64         -- 빠른 발판
Config.BOOST_DURATION = 1.6     -- 연속 밟으면 끊김 없이 이어짐
Config.START_BOOST_SPEED = 66   -- 착지 순간 점프 시작 부스트
Config.START_BOOST_DURATION = 2.2
Config.START_BOOST_WINDOW = 0.35 -- 착지 전후 이 시간(초) 안에 점프하면 성공
Config.SLIDE_DURATION = 0.9
Config.SLIDE_COOLDOWN = 0.3
Config.JUMP_POWER = 55
Config.DOUBLE_JUMP_VELOCITY = 58
Config.FALL_TIMEOUT = 12
Config.VOID_DEPTH = 30 -- [v2] 기본 트랙 높이보다 이만큼 아래로 떨어지면 체크포인트 복귀

-- 아이템전 (슬롯 1칸 — 미사용 시 새 상자를 먹어도 덮어쓰기 안 됨, Z 키로 사용)
Config.ITEM_SLOTS = 1
Config.ITEM_BOX_RESPAWN = 3
Config.SPIN_CYCLE = 24 -- 놀이공원 맵: 세상 회전 주기(초)
Config.SPIN_TIME = 6 -- 그중 한 바퀴 도는 시간
Config.FINISH_CUTOFF = 15 -- 스피드전: 1등 도착 후 이 시간 안에 못 들어오면 탈락
Config.ITEM_BOOST_SPEED = 66
Config.ITEM_BOOST_TIME = 2.2
Config.ROCKET_SPEED = 76
Config.ROCKET_TIME = 3.2
Config.STUNGUN_TIME = 1.6
Config.BUBBLE_TIME = 2.1
Config.SHIELD_TIME = 6
Config.SLOW_TIME = 1.4
Config.ItemOrder = { "rocket", "stungun", "waterballoon", "shield", "ink", "lightning", "trap" }
Config.Items = {
	rocket = { name = "로켓 탑승", icon = "🚀", desc = "초고속 비행 + 무적" },
	stungun = { name = "스턴건", icon = "🔫", desc = "앞 주자 감전 정지" },
	waterballoon = { name = "물풍선", icon = "🫧", desc = "비눗방울에 가두기" },
	shield = { name = "방패", icon = "🛡️", desc = "공격 1회 방어" },
	ink = { name = "먹물탄", icon = "🦑", desc = "시야 가림 + 감속" },
	lightning = { name = "번개", icon = "⚡", desc = "앞선 주자 전원 감전" },
	trap = { name = "모래 함정", icon = "🌪️", desc = "뒤에 함정 설치" },
	booster = { name = "부스터", icon = "🔥", desc = "순간 가속" },
}
--           -- 둘길 표면보다 이만큼 아래(구덩이 물)면 체크포인트 복귀

-- 몬스터
Config.OCTOPUS_RANGE_AHEAD = 70   -- 문어 앞쪽(다가오는 쪽) 감지 거리
Config.OCTOPUS_RANGE_BEHIND = 10
Config.OCTOPUS_COOLDOWN = 2.6
Config.INK_FLIGHT_TIME = 0.9
Config.INK_SPLASH_RADIUS = 8
Config.INK_SCREEN_TIME = 3.0      -- 화면 먹물 유지 시간
Config.GIANT_INK_COOLDOWN = 2.2
Config.GIANT_SLAM_INTERVAL = 1.1  -- 촉수 사이 간격
Config.KNOCKBACK_FORCE = 75

-- 트랙 좌표계 (-Z 방향으로 뻗은 이집트풍 둘길)
Config.TRACK_ORIGIN = Vector3.new(0, 50, -130) -- 공중 코스 (떨어지면 아래 협곡)
Config.TRACK_FORWARD = Vector3.new(0, 0, -1)
Config.TRACK_RIGHT = Vector3.new(1, 0, 0)
Config.TRACK_WIDTH = 40
Config.GATE_HEIGHT = 200        -- 하늘 문 높이 (트랙 기준)
Config.GATE_OFFSET = 12
Config.FINISH_DISTANCE = 900    -- (서버가 맵을 지을 때 실제 결승선 거리로 덮어씀)

Config.Tags = {
	Ground = "RunnerGround",
	Finish = "RunnerFinish",
	Checkpoint = "RunnerCheckpoint",
	Boost = "RunnerBoost",
	SlideBar = "RunnerSlideBar",
	Hazard = "RunnerHazard",       -- 닿으면 넉백 (대왕 문어 촉수)
	Octopus = "InkOctopus",        -- 먹물 문어 (Distance 속성)
	JumpPad = "RunnerJumpPad",     -- 밟으면 위로 발사 (Rise 속성)
	ItemBox = "RunnerItemBox",     -- 아이템전 상자
	Trap = "RunnerTrap",           -- 아이템: 모래 함정
	Mover = "RunnerMover",         -- 움직이는 장애물 (MoverType/BaseCFrame/Amplitude/Period/Phase)
}

Config.CollisionGroups = {
	Sliding = "RunnerSliding",   -- 슬라이딩 중 HumanoidRootPart (바닥은 닿고 바는 통과)
	SlideBar = "RunnerSlideBar",
	Ghost = "RunnerGhost",       -- 슬라이딩 중 나머지 몸 (아무와도 안 부딪혀 핀링 방지)
}

Config.States = {
	Lobby = "Lobby",
	Countdown = "Countdown",
	MapVote = "MapVote",
	Dropping = "Dropping",
	Running = "Running",
	Results = "Results",
}

Config.MapModes = { Speed = "Speed", Item = "Item", Challenge = "Challenge" }

-- 도전 모드: 뒤에서 보스가 쫓아옴. 잡히면 즉시 탈락(부활 불가)
Config.CHASE_DELAY = 8          -- 출발 후 보스가 움직이기 시작하는 시간(초)
Config.CHASE_START_D = -70
Config.CHASE_BASE = 28          -- 보스 기본 속도
Config.CHASE_ACCEL = 0.16       -- 초당 속도 증가
Config.CHASE_MAX = 54
Config.CHASE_CATCHUP_GAP = 140  -- 꼴찌와 이보다 멀면 빨리 따라붙음
Config.CATCH_RADIUS = 6

-- 내리막 빙판 맵 (눈 테마)
Config.ICE_STRAFE_ACCEL = 2.2    -- 좌우 관성 (작을수록 미끄러움)
Config.ICE_SLOPE_BONUS = 140    -- 내리막 기울기 × 이 값만큼 속도 증가
Config.ICE_MAX_BONUS = 30
Config.ICE_FORWARD_ACCEL = 1.4  -- 빙판: 전진 속도도 서서히 붙고 서서히 줄음 (미끄러지는 관성)
Config.ICE_CORNER_SLIP = 0.45   -- 빙판 커브에서 바깥쪽으로 밀려나는 정도 (드리프트로 잡기)

Config.Modes = {
	Solo = "Solo",
	Team = "Team",
	Ranked = "Ranked", -- [v5] 경쟁전 (개인전 + 스피드맵 자동 선택 + 티어/LP)
}

Config.RunStates = {
	Lobby = "Lobby",
	Gate = "Gate",
	Falling = "Falling",
	Running = "Running",
	Finished = "Finished",
	Eliminated = "Eliminated", -- 도전 모드에서 보스에게 잡힘 (관전)
}

-- 효과음 (Creator Store 무료 오디오). 막히면 다른 ID로 교체하세요.
-- [v6] 점프 목소리 (사람 기합 소리: "헛!", "핫!", "흑!" 랜덤 재생)
Config.VoiceSounds = {
	Jump = {
		"rbxassetid://9120413475",
		"rbxassetid://136527206567132",
		"rbxassetid://79325669008079",
		"rbxassetid://139688511838985",
		"rbxassetid://139540283473798",
	},
	DoubleJump = {
		"rbxassetid://9120416707",
		"rbxassetid://9120415730",
		"rbxassetid://139688511838985",
	},
}
Config.VOICE_VOLUME = 1.15

Config.Sounds = {
	Jump = "rbxassetid://135162567109750",
	DoubleJump = "rbxassetid://138269694368715",
	Boost = "rbxassetid://137081214744553",
	StartBoost = "rbxassetid://137081214744553",
	InkShoot = "rbxassetid://138890894929151",
	InkSplat = "rbxassetid://12222152",
	Roar = "rbxassetid://9113980319",
	Slam = "rbxassetid://74149238738530",
}

-- [v6] 맵 테마별 배경음악 (Roblox 공식 APMOfficial 무료 라이선스 트랙 — 원하면 ID만 교체 가능)
Config.BGM_VOLUME = 0.45
Config.MapBGM = {
	lobby = { id = "rbxassetid://9045602734", title = "스피어 돔 로비", volume = 0.38 },
	desert = { id = "rbxassetid://9046992352", title = "이집트 피라미드", volume = 0.46 },
	snow = { id = "rbxassetid://9038469957", title = "설산 빙판", volume = 0.48 },
	beach = { id = "rbxassetid://1839578771", title = "열대 해변", volume = 0.48 },
	jungle = { id = "rbxassetid://1836343846", title = "정글 유적", volume = 0.46 },
	neon = { id = "rbxassetid://9044884387", title = "네온 시티", volume = 0.46 },
	hell = { id = "rbxassetid://9038837607", title = "지옥 불바다", volume = 0.50 },
	factory = { id = "rbxassetid://1847003828", title = "태엽 공장", volume = 0.46 },
	pirate = { id = "rbxassetid://9043602056", title = "해적 항구", volume = 0.48 },
	space = { id = "rbxassetid://1837596925", title = "별빛 우주정거장", volume = 0.46 },
	candy = { id = "rbxassetid://1835450413", title = "과자 왕국", volume = 0.46 },
	carnival = { id = "rbxassetid://1838686530", title = "피에로 놀이공원", volume = 0.46 },
	results = { id = "rbxassetid://1839181181", title = "라운드 결과", volume = 0.44 },
}

-- [v3] 굽은 트랙: 모든 좌표 변환은 TrackMath(중심선 적분)를 사용
local TrackMath = require(script.Parent:WaitForChild("TrackMath"))
Config.TrackMath = TrackMath

function Config.trackPoint(distance: number, lateral: number?, height: number?): Vector3
	return TrackMath.point(distance, lateral, height)
end

function Config.trackCFrame(distance: number, lateral: number?, height: number?): CFrame
	return TrackMath.cframe(distance, lateral, height)
end

-- 트랙 d 지점의 (앞, 오른쪽) 수평 방향
function Config.trackAxes(distance: number): (Vector3, Vector3)
	local _, f, r = TrackMath.frame(distance)
	return f, r
end

-- 월드 위치 → 트랙 진행 거리 (key: 플레이어 등, 검색 가속용)
function Config.distanceOf(pos: Vector3, key: any?): number
	local d = TrackMath.project(pos, key)
	return d
end

function Config.trackCoords(pos: Vector3, key: any?): (number, number)
	return TrackMath.project(pos, key)
end

return Config
