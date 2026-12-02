-- ReplicatedStorage/RunnerShared/RankTiers
-- 경쟁전 티어표 (리그오브레전드 방식)
--   아이언 ~ 다이아몬드: IV → I, 디비전마다 LP 0~100. 100 LP 가 되면 승급, 0 LP 에서 지면 강등
--   마스터 이상은 디비전 없이 LP 가 계속 쌓임 (그랜드마스터 500LP+, 챌린저 1000LP+)
--   points = 티어별 누적 점수 (아이언 IV 0LP = 0, 다이아 I 99LP = 2799, 마스터 0LP = 2800)
--   숨겨진 MMR(Elo) 로 승패를 계산하고, MMR 이 현재 티어보다 높으면 LP 를 더 얻고 덜 잃음

local R = {}

R.Tiers = {
	{ id = "iron", name = "아이언", color = Color3.fromRGB(120, 110, 105), icon = "⚙️", reward = 1000 },
	{ id = "bronze", name = "브론즈", color = Color3.fromRGB(175, 110, 70), icon = "🥉", reward = 3000 },
	{ id = "silver", name = "실버", color = Color3.fromRGB(190, 200, 215), icon = "🥈", reward = 6000 },
	{ id = "gold", name = "골드", color = Color3.fromRGB(240, 195, 70), icon = "🥇", reward = 12000 },
	{ id = "platinum", name = "플래티넘", color = Color3.fromRGB(80, 200, 190), icon = "💠", reward = 20000 },
	{ id = "emerald", name = "에메랄드", color = Color3.fromRGB(40, 200, 110), icon = "💚", reward = 30000 },
	{ id = "diamond", name = "다이아몬드", color = Color3.fromRGB(110, 160, 255), icon = "💎", reward = 50000 },
	{ id = "master", name = "마스터", color = Color3.fromRGB(190, 90, 230), icon = "🔮", reward = 80000, apex = true },
	{ id = "grandmaster", name = "그랜드마스터", color = Color3.fromRGB(230, 60, 70), icon = "🔥", reward = 120000, apex = true },
	{ id = "challenger", name = "챌린저", color = Color3.fromRGB(120, 230, 255), icon = "👑", reward = 200000, apex = true },
}
R.DIVISIONS = { "IV", "III", "II", "I" }
R.MASTER_POINTS = 2800
R.GM_LP = 500
R.CHALLENGER_LP = 1000
R.START_POINTS = 800 -- 실버 IV 0LP
R.START_MMR = 1200
R.PLACEMENT_GAMES = 5 -- 배치고사: LP 변동 크게

-- points → { tier, tierIndex, division("IV".."I" 또는 nil), lp, label }
function R.fromPoints(points: number)
	points = math.max(0, math.floor(points))
	if points >= R.MASTER_POINTS then
		local lp = points - R.MASTER_POINTS
		local idx = if lp >= R.CHALLENGER_LP then 10 elseif lp >= R.GM_LP then 9 else 8
		local t = R.Tiers[idx]
		return { tier = t, index = idx, division = nil, lp = lp, label = string.format("%s %d LP", t.name, lp), short = t.name }
	end
	local idx = math.floor(points / 400) + 1
	local within = points % 400
	local div = math.floor(within / 100) + 1
	local lp = within % 100
	local t = R.Tiers[idx]
	return { tier = t, index = idx, division = R.DIVISIONS[div], lp = lp, label = string.format("%s %s · %d LP", t.name, R.DIVISIONS[div], lp), short = t.name .. " " .. R.DIVISIONS[div] }
end

-- MMR 에 맞는 기대 points
function R.mmrToPoints(mmr: number): number
	return math.max(0, (mmr - 400) * 1.0)
end

-- 주간 번호 (한국 시간 월요일 00:00 기준으로 바뀜)
function R.weekIndex(t: number?): number
	local now = (t or os.time()) + 9 * 3600 -- KST
	-- 1970-01-01 은 목요일 → 월요일 기준으로 3일 보정
	return math.floor((now + 3 * 86400) / (7 * 86400))
end

return R
