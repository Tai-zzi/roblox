-- ReplicatedStorage/RunnerShared/MapCatalog
-- 맵 목록 (투표 UI + 서버 공용). 실제 코스 모양은 ServerScriptService.RunnerServer.MapLayouts 가 id로 생성
-- 테마 11개 × (스피드전 1 + 아이템전 1) + 도전 모드. 모두 오리지널 코스
-- indoor = 실내 맵 스타일 (벽·천장·실내 장식): pyramid / factory / station / subway / cavern / temple

local Catalog = {}

Catalog.Themes = {
	desert = { name = "이집트 피라미드", color = Color3.fromRGB(232, 184, 96) },
	snow = { name = "설산 빙판", color = Color3.fromRGB(170, 220, 255) },
	beach = { name = "열대 해변", color = Color3.fromRGB(80, 210, 200) },
	jungle = { name = "정글 유적", color = Color3.fromRGB(80, 170, 70) },
	neon = { name = "네온 시티", color = Color3.fromRGB(200, 90, 255) },
	hell = { name = "지옥 불바다", color = Color3.fromRGB(220, 50, 40) },
	factory = { name = "태엽 공장", color = Color3.fromRGB(160, 160, 175) },
	pirate = { name = "해적 항구", color = Color3.fromRGB(150, 105, 60) },
	space = { name = "별빛 우주정거장", color = Color3.fromRGB(90, 120, 255) },
	candy = { name = "과자 왕국", color = Color3.fromRGB(255, 140, 190) },
	carnival = { name = "피에로 놀이공원", color = Color3.fromRGB(170, 70, 220) },
}

Catalog.ThemeOrder = { "desert", "snow", "beach", "jungle", "neon", "hell", "factory", "pirate", "space", "candy", "carnival" }

-- 테마별 몬스터 (투표 카드/HUD 표시용 이름)
Catalog.Monsters = {
	desert = { minion = "아누비스 · 파라오", boss = "스핑크스" },
	snow = { minion = "설인 예티", boss = "대왕 예티" },
	beach = { minion = "먹물 문어", boss = "대왕 문어" },
	jungle = { minion = "독 도마뱀", boss = "고대 도마뱀 왕" },
	neon = { minion = "경비 드론", boss = "사이버 드래곤" },
	hell = { minion = "꼬마 사탄", boss = "켈베로스" },
	factory = { minion = "미니 로봇", boss = "강철 거신" },
	pirate = { minion = "해골 해적", boss = "유령 선장" },
	space = { minion = "꼬마 외계인", boss = "우주 모선" },
	candy = { minion = "젤리 곰", boss = "젤리 킹" },
	carnival = { minion = "웃는 피에로 · 낡은 토끼 탈", boss = "대왕 광대" },
}

-- difficulty: 1~3 (별)
Catalog.Maps = {
	-- 스피드전: 좋은 라인 + 드리프트 + 부스터 발판, 지름길
	{ id = "desert_speed", theme = "desert", mode = "Speed", name = "피라미드 횜랑", difficulty = 1, desc = "피라미드 안 횟불 회랑을 질주", indoor = "pyramid" },
	{ id = "snow_speed", theme = "snow", mode = "Speed", name = "설산 빙판 활강", difficulty = 2, desc = "빙판 내리막 자동 활강, 동굴 갈림길", downhill = true },
	{ id = "beach_speed", theme = "beach", mode = "Speed", name = "파도 다리", difficulty = 1, desc = "섬과 섬을 잇는 다리와 석주 점프" },
	{ id = "jungle_speed", theme = "jungle", mode = "Speed", name = "덩굴 유적 레이스", difficulty = 1, desc = "오르내리는 유적 계단길" },
	{ id = "neon_speed", theme = "neon", mode = "Speed", name = "고가도로 러시", difficulty = 2, desc = "길고 빠른 고가도로, 지름길 다수" },
	{ id = "hell_speed", theme = "hell", mode = "Speed", name = "불지옥 순환로", difficulty = 3, desc = "용암 위 좁은 다리와 낙차" },
	{ id = "factory_speed", theme = "factory", mode = "Speed", name = "컨베이어 러시", difficulty = 2, desc = "거대한 공장 안, 움직이는 기계 사이", indoor = "factory" },
	{ id = "pirate_speed", theme = "pirate", mode = "Speed", name = "돛대 점프", difficulty = 2, desc = "배 갑판에서 배 갑판로 점프" },
	{ id = "space_speed", theme = "space", mode = "Speed", name = "궤도 회랑", difficulty = 3, desc = "높은 골 점프 패드 연속" },
	{ id = "candy_speed", theme = "candy", mode = "Speed", name = "초코 폭포 질주", difficulty = 1, desc = "달콤한 내리막과 S자 커브" },
	{ id = "carnival_speed", theme = "carnival", mode = "Speed", name = "빙글빙글 회전 레일", difficulty = 2, desc = "세상이 빙글 도는 밤의 놀이공원", spin = true },
	-- 아이템전: 넓은 길 + 아이템 상자 줄
	{ id = "desert_item", theme = "desert", mode = "Item", name = "파라오의 무덤", difficulty = 1, desc = "무덤 속 넓은 방에서 난투", indoor = "pyramid" },
	{ id = "snow_item", theme = "snow", mode = "Item", name = "눈사람 활강 마을", difficulty = 1, desc = "빙판 내리막에서 아이템 난투", downhill = true },
	{ id = "beach_item", theme = "beach", mode = "Item", name = "야자수 섬", difficulty = 1, desc = "섬 위를 도는 넓은 모래길" },
	{ id = "jungle_item", theme = "jungle", mode = "Item", name = "고대 신전 골목", difficulty = 2, desc = "덩굴 드리운 신전 내부", indoor = "temple" },
	{ id = "neon_item", theme = "neon", mode = "Item", name = "지하철 터미널", difficulty = 2, desc = "지하 터널 속 직선 대결", indoor = "subway" },
	{ id = "hell_item", theme = "hell", mode = "Item", name = "마계 동굴", difficulty = 3, desc = "용암 폭포가 흐르는 동굴", indoor = "cavern" },
	{ id = "factory_item", theme = "factory", mode = "Item", name = "톱니 정비소", difficulty = 2, desc = "회전 막대와 아이템", indoor = "factory" },
	{ id = "pirate_item", theme = "pirate", mode = "Item", name = "보물섬 부두", difficulty = 2, desc = "부두와 다리, 역전의 번개" },
	{ id = "space_item", theme = "space", mode = "Item", name = "우주정거장 내부", difficulty = 3, desc = "창밖으로 별이 보이는 정거장 복도", indoor = "station" },
	{ id = "candy_item", theme = "candy", mode = "Item", name = "사탕 성", difficulty = 1, desc = "넓고 달콤한 성 둘레길" },
	{ id = "carnival_item", theme = "carnival", mode = "Item", name = "유령 회전목마", difficulty = 2, desc = "자정의 놀이공원, 빙글빙글 난투", spin = true },
}

-- 도전 모드: 스피드전 코스 + 뒤에서 보스 추격 (잡히면 탈락)
local speedMaps = {}
for _, m in Catalog.Maps do
	if m.mode == "Speed" then
		table.insert(speedMaps, m)
	end
end
for _, m in speedMaps do
	table.insert(Catalog.Maps, {
		id = m.theme .. "_challenge",
		base = m.id,
		theme = m.theme,
		mode = "Challenge",
		name = m.name,
		difficulty = math.min(3, m.difficulty + 1),
		desc = Catalog.Monsters[m.theme].boss .. " 추격! 잡히면 탈락",
		downhill = m.downhill,
		indoor = m.indoor,
		spin = m.spin,
	})
end

Catalog.ById = {}
for _, m in Catalog.Maps do
	Catalog.ById[m.id] = m
end
Catalog.DEFAULT = "desert_speed"

function Catalog.fullName(id: string): string
	local m = Catalog.ById[id]
	if not m then
		return tostring(id)
	end
	return Catalog.Themes[m.theme].name .. " · " .. m.name
end

return Catalog
