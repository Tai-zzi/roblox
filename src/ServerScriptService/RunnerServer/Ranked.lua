-- ServerScriptService/RunnerServer/Ranked
-- 경쟁전(승급제): 숨겨진 MMR(Elo) + 보이는 티어/LP (리그오브레전드 방식, RankTiers)
--   저장: DataStore "SkyDashRankedV1" { mmr, points, games, wins, week, weekPeak, weekGames }
--   플레이어 속성: RankPoints, RankLabel, RankTier(id), RankGames
--   매주(월 00:00 KST) 지난주 최고 티어 보상 코인 지급 (지난주에 경쟁전을 1판 이상 했을 때)
--   로비: Workspace.RunnerRankedZone 의 경쟁전 포털 위에 서면 QueueMode = "Ranked"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Tiers = require(Shared:WaitForChild("RankTiers"))

local V = Vector3.new
local C3 = Color3.fromRGB

local Ranked = {}

local ctx: { economy: any, effect: RemoteEvent }? = nil
local store = nil
pcall(function()
	store = DataStoreService:GetDataStore("SkyDashRankedV1")
end)

type RData = { mmr: number, points: number, games: number, wins: number, week: number, weekPeak: number, weekGames: number }
local data: { [Player]: RData } = {}
local loaded: { [Player]: boolean } = {}

local function publish(p: Player)
	local d = data[p]
	if not d then
		return
	end
	local info = Tiers.fromPoints(d.points)
	p:SetAttribute("RankPoints", d.points)
	p:SetAttribute("RankLabel", if d.games < Tiers.PLACEMENT_GAMES then string.format("배치고사 %d/%d · %s", d.games, Tiers.PLACEMENT_GAMES, info.label) else info.label)
	p:SetAttribute("RankTier", info.tier.id)
	p:SetAttribute("RankGames", d.games)
	p:SetAttribute("RankWins", d.wins)
end

local function save(p: Player)
	local d = data[p]
	if store and loaded[p] and d then
		pcall(function()
			store:SetAsync("u_" .. p.UserId, d)
		end)
	end
end

-- 주간 보상: 주가 바뀌었으면 지난주 최고 티어 기준으로 코인 지급
local function checkWeek(p: Player)
	local d = data[p]
	if not d then
		return
	end
	local w = Tiers.weekIndex()
	if d.week == w then
		return
	end
	if d.weekGames > 0 then
		local info = Tiers.fromPoints(d.weekPeak)
		local coins = info.tier.reward
		if ctx then
			ctx.economy.addCoins(p, coins, string.format("주간 경쟁전 보상 (%s %s)", info.tier.icon, info.short))
			ctx.effect:FireClient(p, "rankWeekly", info.tier.name, coins)
		end
	end
	d.week = w
	d.weekPeak = d.points
	d.weekGames = 0
	task.spawn(save, p)
end

local function load(p: Player)
	local d: RData = { mmr = Tiers.START_MMR, points = Tiers.START_POINTS, games = 0, wins = 0, week = Tiers.weekIndex(), weekPeak = Tiers.START_POINTS, weekGames = 0 }
	if store then
		local ok, saved = pcall(function()
			return store:GetAsync("u_" .. p.UserId)
		end)
		if ok then
			loaded[p] = true
			if type(saved) == "table" then
				for k, v in saved do
					if type(v) == "number" and (d :: any)[k] ~= nil then
						(d :: any)[k] = v
					end
				end
			end
		end
	end
	data[p] = d
	checkWeek(p)
	publish(p)
end

-- 머리 위 티어 표시
local function badge(p: Player)
	local char = p.Character
	local head = char and char:FindFirstChild("Head")
	local d = data[p]
	if not (head and d) then
		return
	end
	local old = head:FindFirstChild("RankBadge")
	if old then
		old:Destroy()
	end
	if d.games == 0 then
		return
	end
	local info = Tiers.fromPoints(d.points)
	local bb = Instance.new("BillboardGui")
	bb.Name = "RankBadge"
	bb.Size = UDim2.fromOffset(160, 24)
	bb.StudsOffset = V(0, 2.6, 0)
	bb.MaxDistance = 60
	bb.LightInfluence = 0
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = info.tier.color
	l.TextStrokeTransparency = 0.2
	l.Text = info.tier.icon .. " " .. info.short
	l.Parent = bb
	bb.Parent = head
end

-- 한 판 결과 반영. list = { { p = Player, rank = number, finished = boolean } } (rank 1 = 1등)
function Ranked.applyMatch(list)
	local n = #list
	if n == 0 then
		return
	end
	table.sort(list, function(a, b)
		return a.rank < b.rank
	end)
	local changes = {}
	for i, e in list do
		local d = data[e.p]
		if not d then
			continue
		end
		local S, E
		if n == 1 then
			-- 혼자 한 경쟁전: 같은 실력의 가상 상대와 비교 (완주 = 승)
			S, E = if e.finished then 1 else 0, 0.5
		else
			S = (n - i) / (n - 1)
			local sum = 0
			for j, o in list do
				if j ~= i then
					local od = data[o.p]
					local om = if od then od.mmr else Tiers.START_MMR
					sum += 1 / (1 + 10 ^ ((om - d.mmr) / 400))
				end
			end
			E = sum / (n - 1)
		end
		local placement = d.games < Tiers.PLACEMENT_GAMES
		local K = if placement then 64 else 32
		local mmrDelta = K * (S - E) * 2
		-- LP: MMR 변화 + (MMR 이 티어보다 높으면 보너스 / 낮으면 패널티)
		local gap = math.clamp((Tiers.mmrToPoints(d.mmr) - d.points) / 100 * 4, -8, 8)
		local lp = math.floor(mmrDelta * 0.7 + gap + 0.5)
		if S > E then
			lp = math.max(lp, 8)
		elseif S < E then
			lp = math.min(lp, -6)
		end
		lp = math.clamp(lp, -30, 35)
		if placement then
			lp = math.floor(lp * 1.6)
		end
		local before = Tiers.fromPoints(d.points)
		d.mmr = math.max(0, d.mmr + mmrDelta)
		d.points = math.max(0, d.points + lp)
		d.games += 1
		if S >= 0.5 then
			d.wins += 1
		end
		d.weekGames += 1
		d.weekPeak = math.max(d.weekPeak, d.points)
		local after = Tiers.fromPoints(d.points)
		publish(e.p)
		badge(e.p)
		local promo = if after.index > before.index or (after.index == before.index and after.division ~= before.division and lp > 0) then "up" elseif after.index < before.index or (after.index == before.index and after.division ~= before.division and lp < 0) then "down" else nil
		if ctx then
			ctx.effect:FireClient(e.p, "rankResult", { lp = lp, label = after.label, tier = after.tier.name, icon = after.tier.icon, color = after.tier.color, promo = promo, rank = i, placement = placement })
		end
		changes[e.p] = lp
		task.spawn(save, e.p)
	end
	return changes
end

---------------------------------------------------------------- 로비: 경쟁전 포털 + 티어표

local ZONE_CENTER = V(-84, 0, -62)
local PAD_R = 11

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

local function buildZone()
	local old = workspace:FindFirstChild("RunnerRankedZone")
	if old then
		old:Destroy()
	end
	local z = Instance.new("Folder")
	z.Name = "RunnerRankedZone"
	local O = ZONE_CENTER
	-- 포털 발판
	zp(z, { Name = "PadBase", Shape = Enum.PartType.Cylinder, Size = V(1.2, PAD_R * 2 + 4, PAD_R * 2 + 4), CFrame = CFrame.new(O + V(0, 0.6, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(30, 24, 50), Material = Enum.Material.Slate })
	local pad = zp(z, { Name = "Pad", Shape = Enum.PartType.Cylinder, Size = V(0.3, PAD_R * 2, PAD_R * 2), CFrame = CFrame.new(O + V(0, 1.3, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(170, 90, 255), Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false })
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(C3(220, 170, 255), C3(255, 220, 120))
	pe.Size = NumberSequence.new(1, 0)
	pe.Lifetime = NumberRange.new(1, 2)
	pe.Speed = NumberRange.new(4, 9)
	pe.EmissionDirection = Enum.NormalId.Right -- 실린더 축 = 위
	pe.Rate = 25
	pe.LightEmission = 1
	pe.Parent = pad
	-- 아치
	for _, s in { -1, 1 } do
		zp(z, { Name = "Pillar", Size = V(2.4, 22, 2.4), CFrame = CFrame.new(O + V(s * (PAD_R + 1), 11, 0)), Color = C3(60, 40, 100), Material = Enum.Material.Marble })
		zp(z, { Name = "PillarGlow", Size = V(0.6, 22, 2.6), CFrame = CFrame.new(O + V(s * (PAD_R + 1) - s * 1.3, 11, 0)), Color = C3(255, 200, 80), Material = Enum.Material.Neon })
	end
	local arch = zp(z, { Name = "Arch", Size = V(PAD_R * 2 + 5, 5, 2.4), CFrame = CFrame.new(O + V(0, 24, 0)), Color = C3(60, 40, 100), Material = Enum.Material.Marble })
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.PixelsPerStud = 30
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(1, 1)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextColor3 = C3(255, 215, 90)
		l.Text = "🏆 경쟁전 (승급전)"
		l.Parent = sg
		sg.Parent = arch
	end
	-- 티어표 보드
	local board = zp(z, { Name = "TierBoard", Size = V(26, 30, 1), CFrame = CFrame.new(O + V(0, 15.5, -PAD_R - 8)), Color = C3(20, 18, 34) })
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Back
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 24
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 4)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = sg
	local function row(text: string, color: Color3, h: number)
		local l = Instance.new("TextLabel")
		l.Size = UDim2.new(0.94, 0, 0, h)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextColor3 = color
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.Text = text
		l.LayoutOrder = #sg:GetChildren()
		l.Parent = sg
	end
	row("🏆 티어표 · 매주 보상", C3(255, 215, 90), 60)
	row("포털에 들어가면 경쟁전 대기 · 순위로 LP 획득/차감", C3(200, 200, 230), 32)
	for i = #Tiers.Tiers, 1, -1 do
		local t = Tiers.Tiers[i]
		row(string.format("%s %s%s  —  💰 %s", t.icon, t.name, if t.apex then "" else " IV~I", tostring(t.reward)), t.color, 46)
	end
	row("매주 월요일 0시, 지난주 최고 티어 보상 지급", C3(200, 200, 230), 30)
	sg.Parent = board
	local light = Instance.new("PointLight")
	light.Color = C3(190, 120, 255)
	light.Range = 40
	light.Brightness = 2
	light.Parent = pad
	z.Parent = workspace
end

-- 포털 위/근처 체크: 발판에 서면 대기, 구역(35)을 벗어나면 취소
local function zoneTick()
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("RunState") ~= Config.RunStates.Lobby then
			continue
		end
		local char = p.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then
			continue
		end
		local off = hrp.Position - ZONE_CENTER
		local flat = V(off.X, 0, off.Z).Magnitude
		local q = p:GetAttribute("QueueMode")
		if flat < PAD_R and off.Y < 10 and q ~= Config.Modes.Ranked then
			p:SetAttribute("QueueMode", Config.Modes.Ranked)
			if ctx then
				ctx.effect:FireClient(p, "shopMsg", "🏆 경쟁전 대기열 참가! (포털 근처를 벗어나면 취소)")
			end
		elseif q == Config.Modes.Ranked and flat > 35 then
			p:SetAttribute("QueueMode", nil)
			if ctx then
				ctx.effect:FireClient(p, "shopMsg", "경쟁전 대기 취소")
			end
		end
	end
end

function Ranked.init(c)
	ctx = c
	local function onPlayer(p: Player)
		p.CharacterAdded:Connect(function(char)
			char:WaitForChild("Head", 10)
			task.wait(0.6)
			badge(p)
		end)
		task.spawn(function()
			load(p)
			badge(p)
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		save(p)
		data[p], loaded[p] = nil, nil
	end)
	game:BindToClose(function()
		for _, p in Players:GetPlayers() do
			save(p)
		end
	end)
	buildZone()
	task.spawn(function()
		local acc = 0
		while true do
			task.wait(0.25)
			zoneTick()
			acc += 0.25
			if acc >= 300 then -- 접속 중 주가 바뀌어도 보상
				acc = 0
				for _, p in Players:GetPlayers() do
					checkWeek(p)
				end
			end
		end
	end)
end

local _ = RunService
return Ranked
