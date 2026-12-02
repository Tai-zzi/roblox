-- ReplicatedStorage/RunnerShared/ShopCatalog
-- 로비 상점 물품 (서버/클라이언트 공용). 더 화려할수록 비쌈
-- 코인 벌기: 로비 런닝머신(올라가면 자동으로 달리며 걸음마다 +1/+5/+15/+50) / 경기 중 코인 줍기(+5) / 완주 보상 / 경쟁전 주간 보상 / 로벅스 충전
-- 플레이어 속성(복제됨): Coins, S_owned(JSON), S_jump, S_shoe, S_boost, S_trail, S_pet

local C3 = Color3.fromRGB
local Shop = {}

Shop.Categories = {
	{ id = "jump", name = "이단점프", icon = "🤸", attr = "S_jump" },
	{ id = "shoe", name = "신발", icon = "👟", attr = "S_shoe" },
	{ id = "boost", name = "부스터 이펙트", icon = "🚀", attr = "S_boost" },
	{ id = "trail", name = "반짝이", icon = "✨", attr = "S_trail" },
	{ id = "pet", name = "펫", icon = "🐾", attr = "S_pet" },
}

-- motion: 덤블링 회전 방식 (flip=앞돌기, spin=제자리 회전, twist=옆돌기, double=2바퀴, cork=코르크스크류, triple=3바퀴)
-- fx: 점프 순간 이펙트
Shop.Items = {
	-- 이단점프 모션 + 이펙트
	{ id = "jump_flip", cat = "jump", name = "기본 덤블링", price = 0, motion = "flip", fx = "puff", color = C3(255, 255, 255), desc = "앞으로 한 바퀴" },
	{ id = "jump_spin", cat = "jump", name = "회오리 스핀", price = 3000, motion = "spin", fx = "wind", color = C3(150, 230, 255), desc = "제자리 회전 + 바람 고리" },
	{ id = "jump_twist", cat = "jump", name = "사이드 트위스트", price = 8000, motion = "twist", fx = "ring", color = C3(255, 120, 200), desc = "옆으로 한 바퀴 + 핑크 링" },
	{ id = "jump_star", cat = "jump", name = "별빛 더블 플립", price = 18000, motion = "double", fx = "stars", color = C3(255, 230, 80), desc = "두 바퀴 + 별 폭발" },
	{ id = "jump_dragon", cat = "jump", name = "화염룡 코르크", price = 35000, motion = "cork", fx = "fire", color = C3(255, 110, 30), desc = "코르크스크류 + 불꽃 회오리" },
	{ id = "jump_galaxy", cat = "jump", name = "은하수 트리플", price = 60000, motion = "triple", fx = "galaxy", color = C3(170, 100, 255), desc = "세 바퀴 + 은하수 폭발" },

	-- 신발 (발 색/재질 + 특수 효과)
	{ id = "shoe_none", cat = "shoe", name = "기본 신발", price = 0, desc = "아바타 그대로" },
	{ id = "shoe_red", cat = "shoe", name = "빨간 운동화", price = 2000, color = C3(230, 40, 50), desc = "새빨간 스니커즈" },
	{ id = "shoe_neon", cat = "shoe", name = "네온 블루", price = 6000, color = C3(40, 200, 255), neon = true, desc = "빛나는 네온 신발" },
	{ id = "shoe_gold", cat = "shoe", name = "황금 신발", price = 15000, color = C3(255, 200, 60), metal = true, sparkle = true, desc = "번쩍이는 황금" },
	{ id = "shoe_rainbow", cat = "shoe", name = "무지개 신발", price = 28000, rainbow = true, neon = true, desc = "색이 계속 바뀌어요" },
	{ id = "shoe_flame", cat = "shoe", name = "불꽃 신발", price = 45000, color = C3(255, 90, 20), neon = true, fire = true, desc = "발에서 불이 훨훨" },

	-- 부스터 이펙트 (빠르게 달릴 때 등 뒤에서)
	{ id = "boost_none", cat = "boost", name = "기본", price = 0, desc = "이펙트 없음" },
	{ id = "boost_jet", cat = "boost", name = "파란 제트", price = 4000, color = C3(80, 180, 255), style = "jet", desc = "파란 불꽃 분사" },
	{ id = "boost_bubble", cat = "boost", name = "버블 부스트", price = 9000, color = C3(150, 255, 230), style = "bubble", desc = "보글보글 비누방울" },
	{ id = "boost_lightning", cat = "boost", name = "번개 질주", price = 20000, color = C3(255, 240, 60), style = "lightning", desc = "번쩍이는 전기 꼬리" },
	{ id = "boost_phoenix", cat = "boost", name = "불사조 날개", price = 38000, color = C3(255, 120, 30), style = "phoenix", desc = "불꽃 날개 + 불 꼬리" },
	{ id = "boost_rainbow", cat = "boost", name = "무지개 로켓", price = 55000, style = "rainbow", desc = "무지개 빛줄기 + 별가루" },

	-- 달릴 때 반짝이 효과
	{ id = "trail_none", cat = "trail", name = "없음", price = 0, desc = "반짝이 없음" },
	{ id = "trail_glitter", cat = "trail", name = "반짝 글리터", price = 2500, color = C3(255, 255, 200), style = "glitter", desc = "발밑에 반짝이 가루" },
	{ id = "trail_hearts", cat = "trail", name = "하트 핑크", price = 7000, color = C3(255, 110, 170), style = "hearts", desc = "핑크빛 하트 구름" },
	{ id = "trail_stars", cat = "trail", name = "별똥별 꼬리", price = 15000, color = C3(255, 230, 80), style = "stars", desc = "별가루 + 빛 꼬리" },
	{ id = "trail_rainbow", cat = "trail", name = "무지개 꼬리", price = 26000, style = "rainbow", desc = "일곱 빛깔 긴 꼬리" },
	{ id = "trail_aurora", cat = "trail", name = "오로라 망토", price = 48000, style = "aurora", color = C3(120, 255, 200), desc = "출렁이는 오로라 + 빛가루" },

	-- 펫: 같이 달리며 근처 상대를 살짝 밀치거나 방해 (power = 밀치는 세기, cd = 재사용 초, range = 감지 거리)
	{ id = "pet_none", cat = "pet", name = "없음", price = 0, desc = "펫 없이 달리기" },
	{ id = "pet_chick", cat = "pet", name = "삐약삐약 병아리", price = 10000, kind = "chick", power = 14, cd = 9, range = 7, effect = "push", desc = "가끔 상대를 콕! 밀쳐요" },
	{ id = "pet_puppy", cat = "pet", name = "단짝 강아지", price = 20000, kind = "puppy", power = 20, cd = 8, range = 8, effect = "push", desc = "달려들어 옆으로 밀쳐요" },
	{ id = "pet_cat", cat = "pet", name = "장난꾸러기 고양이", price = 32000, kind = "cat", power = 12, cd = 9, range = 9, effect = "slow", desc = "발을 걸어 살짝 느리게" },
	{ id = "pet_dragon", cat = "pet", name = "아기 드래곤", price = 55000, kind = "babydragon", power = 26, cd = 8, range = 10, effect = "push", desc = "불을 후우! 강하게 밀쳐요" },
	{ id = "pet_unicorn", cat = "pet", name = "무지개 유니콘", price = 90000, kind = "unicorn", power = 22, cd = 7, range = 11, effect = "both", desc = "밀치고 느리게 + 무지개" },
}

-- [v5] 런닝머신 이용권 (상점 탭에는 안 보이고, 각 런닝머신 앞에서 구매). perStep = 한 걸음당 코인
Shop.Treadmills = {
	{ id = "tm_1", cat = "treadmill", name = "기본 런닝머신", price = 0, perStep = 1, color = Color3.fromRGB(80, 200, 120) },
	{ id = "tm_5", cat = "treadmill", name = "실버 런닝머신", price = 15000, perStep = 5, color = Color3.fromRGB(190, 200, 220) },
	{ id = "tm_15", cat = "treadmill", name = "골드 런닝머신", price = 80000, perStep = 15, color = Color3.fromRGB(255, 200, 50) },
	{ id = "tm_50", cat = "treadmill", name = "다이아 런닝머신", price = 400000, perStep = 50, color = Color3.fromRGB(90, 220, 255) },
}
for _, it in Shop.Treadmills do
	table.insert(Shop.Items, it)
end

-- [v5] 로벅스로 코인 충전 (개발자 상품 Developer Product)
--   Creator Dashboard → 게임 → Monetization → Developer Products 에서 상품을 만들고
--   나온 상품 ID 를 productId 에 넣으면 상점의 '코인 충전' 탭에서 바로 구매 가능 (0 = 준비 중)
--   robux 는 표시용: 실제 가격은 대시보드에서 정한 값이 적용됨
Shop.CoinPacks = {
	{ id = "pack_1", name = "코인 한 줌", coins = 10000, robux = 49, productId = 0, icon = "💰" },
	{ id = "pack_2", name = "코인 주머니", coins = 30000, robux = 129, productId = 0, icon = "👛" },
	{ id = "pack_3", name = "코인 상자", coins = 80000, robux = 299, productId = 0, icon = "📦" },
	{ id = "pack_4", name = "코인 금고", coins = 250000, robux = 799, productId = 0, icon = "🏦" },
}

-- [v5] 제작자 모드: Studio 테스트 또는 게임 제작자는 코인 무제한 (출시 전 false 로 바꾸면 끔)
Shop.DEV_UNLIMITED = true
Shop.DEV_COINS = 9999999

Shop.ById = {}
Shop.Default = {}
for _, it in Shop.Items do
	Shop.ById[it.id] = it
	if it.price == 0 then
		Shop.Default[it.cat] = it.id
	end
end

-- 코인 보상
Shop.Rewards = {
	finish = { 300, 200, 150 }, -- 1~3등 완주
	finishOther = 100, -- 4등 이하 완주
	play = 30, -- 참가만 해도
	pickup = 5, -- 맵 코인 1개
	stepEvery = 0.4, -- 런닝머신 한 걸음 간격(초)
}

return Shop
