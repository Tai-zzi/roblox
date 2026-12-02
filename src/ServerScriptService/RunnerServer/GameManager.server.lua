-- ServerScriptService/RunnerServer/GameManager
-- 라운드 상태: Lobby(대기열) → Countdown → Dropping(하늘 문) → Running → Results → Lobby
-- 협업자 시스템 연동 (스크립트 수정 없이 약속된 인터페이스만 사용)
--   대기열   : player:GetAttribute("QueueMode") = "Solo"|"Team" (LobbyPortals). 라운드에 데려갈 때 nil 로 설정
--   리더보드 : ServerStorage.ReportRaceTime:Fire(player, seconds) (LobbyLeaderboard)
--   이동 모듈 : player:SetAttribute("MovementDisabled", true) 로 경기 중 로비 이동기능 끄기 (MovementLoader)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Teams = game:GetService("Teams")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Catalog = require(Shared:WaitForChild("MapCatalog"))
local TrackBuilder = require(script.Parent:WaitForChild("TrackBuilder"))
local MonsterManager = require(script.Parent:WaitForChild("MonsterManager"))
local ItemManager = require(script.Parent:WaitForChild("ItemManager"))
local Economy = require(script.Parent:WaitForChild("Economy"))
local Ranked = require(script.Parent:WaitForChild("Ranked"))

local States, Modes, RunStates, Tags = Config.States, Config.Modes, Config.RunStates, Config.Tags

local function ensure(parent: Instance, className: string, name: string): any
	local inst = parent:FindFirstChild(name)
	if not inst then
		inst = Instance.new(className)
		inst.Name = name
		inst.Parent = parent
	end
	return inst
end

local Remotes = ensure(Shared, "Folder", "Remotes")
local RequestStart: RemoteEvent = ensure(Remotes, "RemoteEvent", "RequestStart")
local RoundResults: RemoteEvent = ensure(Remotes, "RemoteEvent", "RoundResults")
local InkSplat: RemoteEvent = ensure(Remotes, "RemoteEvent", "InkSplat")
local StompRemote: RemoteEvent = ensure(Remotes, "RemoteEvent", "Stomp") -- C→S: 내가 누구를 밟음
local Stumble: RemoteEvent = ensure(Remotes, "RemoteEvent", "Stumble") -- S→C: 너 밟혔어 (넘어짐)
local FuryRemote: RemoteEvent = ensure(Remotes, "RemoteEvent", "Fury") -- C→S: 분노 폭발
local VoteMap: RemoteEvent = ensure(Remotes, "RemoteEvent", "VoteMap") -- C→S: 맵 투표 (id | "random")
local UseItem: RemoteEvent = ensure(Remotes, "RemoteEvent", "UseItem") -- C→S: 아이템 사용
local ItemEffect: RemoteEvent = ensure(Remotes, "RemoteEvent", "ItemEffect") -- S→C: 아이템 연출
local TumbleRemote: RemoteEvent = ensure(Remotes, "RemoteEvent", "Tumble") -- C→S→다른 클라: 2단 점프 덤블링 연출
local GameState: Folder = ensure(Shared, "Folder", "GameState")

local tumbleCd: { [Player]: number } = {}
TumbleRemote.OnServerEvent:Connect(function(p)
	if (tumbleCd[p] or 0) > os.clock() then
		return
	end
	tumbleCd[p] = os.clock() + 0.3
	Economy.onTumble(p) -- 장착한 이단점프 이펙트
	for _, o in Players:GetPlayers() do
		if o ~= p then
			TumbleRemote:FireClient(o, p)
		end
	end
end)
Players.PlayerRemoving:Connect(function(p)
	tumbleCd[p] = nil
end)

Players.RespawnTime = 2

local map, layout = TrackBuilder.ensure()
local track = map:WaitForChild("Track")
local gate = map:WaitForChild("SkyGate")
local doors = { gate:WaitForChild("DoorLeft"), gate:WaitForChild("DoorRight") }
local ring = gate:FindFirstChild("Ring")

for i, door in doors do
	if door:GetAttribute("ClosedCFrame") == nil then
		door:SetAttribute("ClosedCFrame", door.CFrame)
	end
	if door:GetAttribute("OpenDirection") == nil then
		door:SetAttribute("OpenDirection", if i == 1 then -1 else 1)
	end
end

local function ensureTeam(name: string, color: BrickColor): Team
	local team = Teams:FindFirstChild(name) :: Team?
	if not team then
		local t = Instance.new("Team")
		t.Name = name
		t.TeamColor = color
		t.AutoAssignable = false
		t.Parent = Teams
		team = t
	end
	return team :: Team
end
local RED = ensureTeam("Red", BrickColor.new("Bright red"))
local BLUE = ensureTeam("Blue", BrickColor.new("Bright blue"))

GameState:SetAttribute("State", States.Lobby)
GameState:SetAttribute("Mode", Modes.Solo)
GameState:SetAttribute("Countdown", 0)
GameState:SetAttribute("Message", "")
GameState:SetAttribute("RoundEndsAt", 0)
GameState:SetAttribute("QueueSolo", 0)
GameState:SetAttribute("QueueTeam", 0)

local participants: { [Player]: boolean } = {}
local fallStart: { [Player]: number } = {}
local finishOrder: { Player } = {}
local quickStart: { [string]: boolean } = {}
local roundActive = false
local roundStartClock = 0

-- 코인/상점/펫 (Economy): 경기 중인지 판단만 알려줌
Economy.init({
	isRacer = function(p: Player): boolean
		return roundActive and participants[p] == true and p:GetAttribute("RunState") == RunStates.Running
	end,
	effect = ItemEffect,
})
Ranked.init({ economy = Economy, effect = ItemEffect })

---------------------------------------------------------------- helpers

local function setState(state: string, message: string?)
	GameState:SetAttribute("State", state)
	if message ~= nil then
		GameState:SetAttribute("Message", message)
	end
end

local function getCharacterParts(player: Player)
	local char = player.Character
	if not char then
		return nil, nil, nil
	end
	return char, char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function checkpointCFrame(index: number?): CFrame
	if index and index > 0 then
		for _, cp in CollectionService:GetTagged(Tags.Checkpoint) do
			if cp:GetAttribute("Index") == index and cp:IsDescendantOf(track) then
				return Config.trackCFrame(cp:GetAttribute("Distance"), cp:GetAttribute("Lateral") or 0, (cp:GetAttribute("Height") or 0) + 3.5)
			end
		end
	end
	local lat, h = layout.sample(4)
	return Config.trackCFrame(4, lat, h + 3.5)
end

local function placeAt(player: Player, cf: CFrame)
	local char, _, hrp = getCharacterParts(player)
	if not (char and hrp) then
		return
	end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	char:PivotTo(cf)
end

local function applyTeamVisual(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local old = char:FindFirstChild("TeamHighlight")
	if old then
		old:Destroy()
	end
	if GameState:GetAttribute("Mode") ~= Modes.Team or not player.Team then
		return
	end
	local h = Instance.new("Highlight")
	h.Name = "TeamHighlight"
	h.FillColor = player.Team.TeamColor.Color
	h.OutlineColor = player.Team.TeamColor.Color
	h.FillTransparency = 0.7
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Parent = char
end

local function setRunning(player: Player)
	local _, hum = getCharacterParts(player)
	if not hum then
		return
	end
	fallStart[player] = nil
	hum.UseJumpPower = true
	hum.WalkSpeed = Config.RUN_SPEED
	hum.JumpPower = Config.JUMP_POWER
	player:SetAttribute("RunState", RunStates.Running)
end

local function playerFromHit(hit: BasePart): Player?
	local model = hit:FindFirstAncestorOfClass("Model")
	return model and Players:GetPlayerFromCharacter(model)
end

---------------------------------------------------------------- sky gate

local function closeGate()
	for _, door in doors do
		door.CFrame = door:GetAttribute("ClosedCFrame")
		door.Transparency = 0
		door.CanCollide = true
	end
end

local function openGate()
	for _, door in doors do
		local dir = door:GetAttribute("OpenDirection")
		local closed: CFrame = door:GetAttribute("ClosedCFrame")
		local target: CFrame = door:GetAttribute("OpenCFrame") or closed * CFrame.new(dir * 13, -1, 0)
		door.CanCollide = false -- 즉시 낙하, 문은 양쪽으로 활짝 열리는 연출
		TweenService:Create(door, TweenInfo.new(0.7, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = target }):Play()
	end
	for _, d in gate:GetDescendants() do
		if d:IsA("ParticleEmitter") and d.Name == "GateSparkle" then
			d:Emit(40) -- 빛 파티클 폭발
		end
	end
	if ring then
		for _, part in ring:GetChildren() do
			if part:IsA("BasePart") then
				local original = part.Color
				local tween = TweenService:Create(part, TweenInfo.new(0.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 3, true), { Color = Color3.new(1, 1, 1) })
				tween.Completed:Once(function()
					part.Color = original
				end)
				tween:Play()
			end
		end
	end
end

---------------------------------------------------------------- lobby queue (협업자 LobbyPortals 연동)

local ServerStorage = game:GetService("ServerStorage")
local quickSolo: { [Player]: boolean } = {} -- 대기열 없이 '바로 시작' 누른 사람 (혼자 테스트용)

local function queueOf(p: Player): string?
	if p:GetAttribute("RunState") ~= RunStates.Lobby then
		return nil
	end
	local q = p:GetAttribute("QueueMode")
	if q == Modes.Solo or q == Modes.Team or q == Modes.Ranked then
		return q
	end
	if quickSolo[p] then
		return Modes.Solo
	end
	return nil
end

local function queueMembers(mode: string): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if queueOf(p) == mode then
			table.insert(list, p)
		end
	end
	return list
end

local function queueCounts(): { [string]: number }
	local counts = { Solo = #queueMembers(Modes.Solo), Team = #queueMembers(Modes.Team), Ranked = #queueMembers(Modes.Ranked) }
	GameState:SetAttribute("QueueSolo", counts.Solo)
	GameState:SetAttribute("QueueTeam", counts.Team)
	GameState:SetAttribute("QueueRanked", counts.Ranked)
	return counts
end

local function reportRaceTime(p: Player, seconds: number)
	local ev = ServerStorage:FindFirstChild("ReportRaceTime")
	if ev and ev:IsA("BindableEvent") and seconds > 0 and seconds < 3600 then
		ev:Fire(p, seconds)
	end
end

---------------------------------------------------------------- players

local function onCharacterAdded(player: Player, char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end
	hum.UseJumpPower = true
	local rs = player:GetAttribute("RunState")
	if roundActive and participants[player] and rs == RunStates.Eliminated then
		-- 도전 모드 탈락: 로비에서 관전 (부활 불가)
		hum.WalkSpeed = Config.LOBBY_WALK_SPEED
		hum.JumpPower = 50
		player:SetAttribute("MovementDisabled", nil)
	elseif roundActive and participants[player] and rs ~= RunStates.Finished then
		char:WaitForChild("HumanoidRootPart", 10)
		task.wait()
		placeAt(player, checkpointCFrame(player:GetAttribute("Checkpoint")))
		applyTeamVisual(player)
		setRunning(player)
	else
		hum.WalkSpeed = Config.LOBBY_WALK_SPEED
		hum.JumpPower = 50
	end
end

local function onPlayerAdded(player: Player)
	player:SetAttribute("RunState", RunStates.Lobby)
	player:SetAttribute("Checkpoint", 0)
	player.Neutral = true
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end
Players.PlayerRemoving:Connect(function(player)
	participants[player] = nil
	fallStart[player] = nil
	quickSolo[player] = nil
end)

-- '바로 시작' (테스트 편의): 대기열에 있으면 그 대기열을 3초 후 출발, 없으면 혼자 개인전
RequestStart.OnServerEvent:Connect(function(player)
	local state = GameState:GetAttribute("State")
	if state ~= States.Lobby and state ~= States.Countdown then
		return
	end
	if player:GetAttribute("RunState") ~= RunStates.Lobby then
		return
	end
	if queueOf(player) == nil then
		quickSolo[player] = true
	end
	local q = queueOf(player)
	if q then
		quickStart[q] = true
	end
end)

---------------------------------------------------------------- triggers

-- 맵을 새로 지어도 동작하도록 태그 추가 신호로 연결
local function hookCheckpoint(cp: Instance)
	if not cp:IsA("BasePart") then
		return
	end
	cp.Touched:Connect(function(hit)
		local p = playerFromHit(hit)
		if not (p and roundActive and participants[p]) then
			return
		end
		local idx = cp:GetAttribute("Index") or 0
		if idx > (p:GetAttribute("Checkpoint") or 0) then
			p:SetAttribute("Checkpoint", idx)
		end
	end)
end
for _, cp in CollectionService:GetTagged(Tags.Checkpoint) do
	hookCheckpoint(cp)
end
CollectionService:GetInstanceAddedSignal(Tags.Checkpoint):Connect(hookCheckpoint)

local function hookFinish(fin: Instance)
	if not fin:IsA("BasePart") then
		return
	end
	fin.Touched:Connect(function(hit)
		local p = playerFromHit(hit)
		if not (p and roundActive and participants[p]) then
			return
		end
		if p:GetAttribute("RunState") ~= RunStates.Running then
			return
		end
		table.insert(finishOrder, p)
		p:SetAttribute("FinishRank", #finishOrder)
		-- 스피드전: 1등 도착 후 CUTOFF 초 안에 못 들어오면 탈락
		if #finishOrder == 1 and layout.mode ~= Config.MapModes.Item then
			GameState:SetAttribute("CutoffEndsAt", workspace:GetServerTimeNow() + Config.FINISH_CUTOFF)
			GameState:SetAttribute("Message", "🏁 " .. p.DisplayName .. " 1등 도착! " .. Config.FINISH_CUTOFF .. "초 안에 들어오지 못하면 탈락!")
		end
		local finishTime = os.clock() - roundStartClock
		p:SetAttribute("FinishTime", finishTime)
		p:SetAttribute("RunState", RunStates.Finished)
		reportRaceTime(p, finishTime)
		local _, hum = getCharacterParts(p)
		if hum then
			hum.WalkSpeed = 10
		end
	end)
end
for _, fin in CollectionService:GetTagged(Tags.Finish) do
	hookFinish(fin)
end
CollectionService:GetInstanceAddedSignal(Tags.Finish):Connect(hookFinish)

---------------------------------------------------------------- fury / stomp

local function isFury(p: Player): boolean
	return (p:GetAttribute("FuryUntil") or 0) > workspace:GetServerTimeNow()
end

local function setAura(p: Player, on: boolean)
	local char = p.Character
	if not char then
		return
	end
	for _, name in { "FuryAura", "FuryFire" } do
		local old = char:FindFirstChild(name, true)
		if old then
			old:Destroy()
		end
	end
	if not on then
		return
	end
	local h = Instance.new("Highlight")
	h.Name = "FuryAura"
	h.FillColor = Color3.fromRGB(255, 120, 30)
	h.OutlineColor = Color3.fromRGB(255, 230, 80)
	h.FillTransparency = 0.45
	h.Parent = char
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp then
		local fire = Instance.new("ParticleEmitter")
		fire.Name = "FuryFire"
		fire.Texture = "rbxasset://textures/particles/fire_main.dds"
		fire.Color = ColorSequence.new(Color3.fromRGB(255, 200, 60), Color3.fromRGB(255, 60, 20))
		fire.LightEmission = 1
		fire.Size = NumberSequence.new(2.5, 0.5)
		fire.Transparency = NumberSequence.new(0.2, 1)
		fire.Lifetime = NumberRange.new(0.4, 0.7)
		fire.Speed = NumberRange.new(2, 5)
		fire.SpreadAngle = Vector2.new(180, 180)
		fire.Rate = 60
		fire.Parent = hrp
	end
end

FuryRemote.OnServerEvent:Connect(function(p)
	if not (roundActive and participants[p]) or p:GetAttribute("RunState") ~= RunStates.Running or isFury(p) then
		return
	end
	-- 게이지는 클라이언트가 관리(기초 구조). 서버는 연타 방지만.
	if (p:GetAttribute("FuryReadyAt") or 0) > os.clock() then
		return
	end
	p:SetAttribute("FuryReadyAt", os.clock() + Config.FURY_DURATION + 5)
	p:SetAttribute("FuryUntil", workspace:GetServerTimeNow() + Config.FURY_DURATION)
	setAura(p, true)
	task.delay(Config.FURY_DURATION, function()
		if p.Parent and not isFury(p) then
			setAura(p, false)
		end
	end)
end)

-- 밟기: 클라이언트가 "내가 target 머리를 밟았다" 보고 → 서버가 거리/높이 검증 후 대상에게 넘어짐 전달
local stompCooldown: { [Player]: number } = {}
StompRemote.OnServerEvent:Connect(function(p, target)
	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == p then
		return
	end
	if not (roundActive and participants[p] and participants[target]) then
		return
	end
	if (stompCooldown[target] or 0) > os.clock() or isFury(target) then
		return
	end
	local _, _, a = getCharacterParts(p)
	local _, _, b = getCharacterParts(target)
	if not (a and b) then
		return
	end
	local diff = a.Position - b.Position
	if Vector3.new(diff.X, 0, diff.Z).Magnitude > 6 or diff.Y < 1 or diff.Y > 9 then
		return
	end
	stompCooldown[target] = os.clock() + 2
	ItemManager.tryHit(target, p.DisplayName, "꽈당! " .. p.DisplayName .. "에게 밟혔어요")
end)

---------------------------------------------------------------- monsters

-- 도전 모드: 보스에게 잡히면 즉시 탈락 (부활 불가)
local function eliminate(p: Player)
	if not (roundActive and participants[p]) or p:GetAttribute("RunState") ~= RunStates.Running then
		return
	end
	p:SetAttribute("RunState", RunStates.Eliminated)
	p:SetAttribute("EliminatedAt", os.clock() - roundStartClock)
	local _, hum, hrp = getCharacterParts(p)
	if hrp then
		local ex = Instance.new("Explosion")
		ex.Position = hrp.Position
		ex.BlastPressure = 0
		ex.BlastRadius = 0
		ex.DestroyJointRadiusPercent = 0
		ex.Parent = workspace
	end
	ItemEffect:FireAllClients("eliminated", p)
	if hum then
		hum.Health = 0
	end
end

MonsterManager.init(map, layout, {
	runners = function()
		local list = {}
		for p in participants do
			if p:GetAttribute("RunState") == RunStates.Running then
				local _, hum, hrp = getCharacterParts(p)
				if hum and hrp and hum.Health > 0 then
					table.insert(list, { player = p, hrp = hrp })
				end
			end
		end
		return list
	end,
	-- 몬스터 피격: 분노 중 무적, 방패가 있으면 한 번 막음
	hit = function(p: Player, effect: string, text: string?, arg: any?)
		if not (roundActive and participants[p]) or isFury(p) then
			return
		end
		if ItemManager.isShielded(p) then
			p:SetAttribute("ShieldUntil", 0)
			ItemEffect:FireClient(p, "shieldBlock")
			return
		end
		if effect == "ink" then
			InkSplat:FireClient(p, arg or 1)
		elseif effect == "slow" then
			ItemEffect:FireClient(p, "monsterSlow", text)
			InkSplat:FireClient(p, 0.5, if typeof(arg) == "Color3" then arg else nil)
		elseif effect == "stun" then
			ItemEffect:FireClient(p, "stun", text, if typeof(arg) == "number" then arg else 1.2)
		elseif effect == "knock" then
			Stumble:FireClient(p, "", text)
		end
	end,
	effect = ItemEffect,
	chaserMoved = function(d: number)
		GameState:SetAttribute("ChaserD", math.floor(d))
	end,
	caught = eliminate,
	-- 전기장 감전사: 죽고 체크포인트에서 리스폰 (방패면 막음)
	kill = function(p: Player, text: string)
		if not (roundActive and participants[p]) or p:GetAttribute("RunState") ~= RunStates.Running then
			return
		end
		if ItemManager.isShielded(p) then
			p:SetAttribute("ShieldUntil", 0)
			ItemEffect:FireClient(p, "shieldBlock")
			return
		end
		local char, hum, hrp = getCharacterParts(p)
		if not (hum and hrp) or hum.Health <= 0 then
			return
		end
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		pe.Color = ColorSequence.new(Color3.fromRGB(120, 220, 255))
		pe.LightEmission = 1
		pe.Size = NumberSequence.new(1.5, 0)
		pe.Speed = NumberRange.new(10, 25)
		pe.SpreadAngle = Vector2.new(180, 180)
		pe.Rate = 0
		pe.Parent = hrp
		pe:Emit(60)
		local hl = Instance.new("Highlight")
		hl.FillColor = Color3.fromRGB(150, 230, 255)
		hl.FillTransparency = 0.2
		hl.Parent = char
		ItemEffect:FireClient(p, "stun", text, 1.5)
		task.delay(0.35, function()
			if hum.Parent then
				hum.Health = 0 -- RespawnTime 후 onCharacterAdded 가 체크포인트에 배치
			end
		end)
	end,
})

---------------------------------------------------------------- items (아이템전)

ItemManager.init({
	isRunner = function(p: Player): boolean
		return roundActive and participants[p] == true and p:GetAttribute("RunState") == RunStates.Running
	end,
	runners = function(): { Player }
		local l = {}
		for p in participants do
			if p.Parent and p:GetAttribute("RunState") == RunStates.Running then
				table.insert(l, p)
			end
		end
		return l
	end,
	parts = getCharacterParts,
	stumble = Stumble,
	ink = InkSplat,
	effect = ItemEffect,
	use = UseItem,
	folder = function(): Instance
		local f = map:FindFirstChild("Effects")
		if not f then
			f = Instance.new("Folder")
			f.Name = "Effects"
			f.Parent = map
		end
		return f
	end,
})

---------------------------------------------------------------- progress / rank
-- 진행도 = 출발선~결승선 거리 비율 (0~100). 결승선 위치는 RunnerFinish 태그 파트에서 읽음(수동 맵도 OK)

local finishDistance = Config.FINISH_DISTANCE
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.RespectCanCollide = true

-- 맵이 바뀔 때마다: 결승선 거리/착지 판정/몬스터 다시 설정
local function applyMap(L)
	layout = L
	track = map:WaitForChild("Track")
	groundParams.FilterDescendantsInstances = { track }
	finishDistance = L.finish or Config.FINISH_DISTANCE
	Config.FINISH_DISTANCE = finishDistance -- MonsterManager(대왕 문어 구간)도 이 값을 씁음
	GameState:SetAttribute("FinishDistance", finishDistance)
	GameState:SetAttribute("MapId", L.id)
	GameState:SetAttribute("MapName", L.name)
	GameState:SetAttribute("MapMode", L.mode)
	GameState:SetAttribute("MapStyle", if L.downhill then "Downhill" else "")
	GameState:SetAttribute("MapTheme", L.themeId)
	GameState:SetAttribute("MapSpin", L.spin == true)
	GameState:SetAttribute("MapIndoor", L.indoor)
	GameState:SetAttribute("ChaserD", if L.challenge then Config.CHASE_START_D else nil)
	-- 굽은 트랙 중심선을 클라이언트에 전달 (자동 전진 방향/카메라가 커브를 따라감)
	GameState:SetAttribute("TrackTurns", map:GetAttribute("TrackTurns") or "[]")
end
applyMap(layout)

local function updateProgress()
	local list = {}
	for p in participants do
		local pct = 0
		if p:GetAttribute("RunState") == RunStates.Finished and p:GetAttribute("FinishRank") then
			pct = 100
		elseif p:GetAttribute("RunState") == RunStates.Eliminated then
			pct = p:GetAttribute("Progress") or 0
		else
			local _, _, hrp = getCharacterParts(p)
			if hrp then
				pct = math.clamp(Config.distanceOf(hrp.Position, p) / finishDistance * 100, 0, 99.9)
			end
		end
		p:SetAttribute("Progress", math.floor(pct * 10) / 10)
		table.insert(list, { p = p, pct = pct, fin = p:GetAttribute("FinishRank") })
	end
	table.sort(list, function(a, b)
		if a.fin and b.fin then
			return a.fin < b.fin
		elseif a.fin or b.fin then
			return a.fin ~= nil
		end
		return a.pct > b.pct
	end)
	local teamSum, teamN = { Red = 0, Blue = 0 }, { Red = 0, Blue = 0 }
	for i, e in list do
		e.p:SetAttribute("Rank", i)
		local t = e.p:GetAttribute("TeamName")
		if t and teamSum[t] then
			teamSum[t] += e.pct
			teamN[t] += 1
		end
	end
	GameState:SetAttribute("RunnerCount", #list)
	GameState:SetAttribute("RedProgress", if teamN.Red > 0 then math.floor(teamSum.Red / teamN.Red) else 0)
	GameState:SetAttribute("BlueProgress", if teamN.Blue > 0 then math.floor(teamSum.Blue / teamN.Blue) else 0)
end

---------------------------------------------------------------- landing / void

local function updateRunners()
	local now = os.clock()
	for player in participants do
		local _, hum, hrp = getCharacterParts(player)
		if not (hum and hrp) or hum.Health <= 0 then
			continue
		end
		local state = player:GetAttribute("RunState")
		-- 낙사 판정: 그 지점 트랙 표면 높이보다 VOID_DEPTH 아래 (내리막 맵도 동일)
		local voidY = -math.huge
		if state ~= RunStates.Eliminated then
			local d = Config.distanceOf(hrp.Position, player)
			local _, h = layout.sample(d)
			voidY = Config.TRACK_ORIGIN.Y + h - Config.VOID_DEPTH
		end
		if state == RunStates.Falling then
			local legs = if hum.RigType == Enum.HumanoidRigType.R6 then 3 else hum.HipHeight + hrp.Size.Y / 2
			local result = workspace:Raycast(hrp.Position, Vector3.new(0, -(legs + 2), 0), groundParams)
			if result and CollectionService:HasTag(result.Instance, Tags.Ground) then
				setRunning(player)
			elseif now - (fallStart[player] or now) > Config.FALL_TIMEOUT or hrp.Position.Y < voidY then
				placeAt(player, checkpointCFrame(0))
				setRunning(player)
			end
		elseif state == RunStates.Running or state == RunStates.Finished then
			if hrp.Position.Y < voidY then
				placeAt(player, checkpointCFrame(player:GetAttribute("Checkpoint")))
			end
		end
	end
end

---------------------------------------------------------------- round

local function assignTeams(list: { Player }, mode: string)
	if mode == Modes.Team then
		for i = #list, 2, -1 do
			local j = math.random(i)
			list[i], list[j] = list[j], list[i]
		end
		for i, p in list do
			local team = if i % 2 == 1 then RED else BLUE
			p.Neutral = false
			p.Team = team
			p:SetAttribute("TeamName", team.Name)
		end
	else
		for _, p in list do
			p.Team = nil
			p.Neutral = true
			p:SetAttribute("TeamName", nil)
		end
	end
end

local function returnToLobby(list: { Player })
	for _, p in list do
		if p.Parent then
			p:SetAttribute("RunState", RunStates.Lobby)
			p:SetAttribute("MovementDisabled", nil) -- 로비에서는 협업자 이동 모듈 다시 켜기
			p:SetAttribute("Progress", nil)
			p:SetAttribute("Rank", nil)
			p.Team = nil
			p.Neutral = true
			p:SetAttribute("TeamName", nil)
			task.spawn(p.LoadCharacter, p)
		end
	end
end

---------------------------------------------------------------- map vote
-- 출발 인원이 확정되면 맵 투표: 스피드전 10 + 아이템전 10 (+ 랜덤). 최다 득표, 동률이면 무작위

local voters: { [Player]: boolean } = {}
local votes: { [Player]: string } = {}

local function publishVotes()
	local counts = {}
	for _, id in votes do
		counts[id] = (counts[id] or 0) + 1
	end
	GameState:SetAttribute("MapVotes", HttpService:JSONEncode(counts))
end

VoteMap.OnServerEvent:Connect(function(p, id)
	if GameState:GetAttribute("State") ~= States.MapVote or not voters[p] or GameState:GetAttribute("SelectedMap") ~= "" then
		return
	end
	if typeof(id) ~= "string" or (id ~= "random" and not Catalog.ById[id]) then
		return
	end
	votes[p] = id
	publishVotes()
end)

local function runMapVote(list: { Player }): string
	table.clear(votes)
	table.clear(voters)
	for _, p in list do
		voters[p] = true
		p:SetAttribute("MapVoting", true)
	end
	publishVotes()
	GameState:SetAttribute("SelectedMap", "")
	GameState:SetAttribute("VoteEndsAt", workspace:GetServerTimeNow() + Config.MAP_VOTE_TIME)
	setState(States.MapVote, "맵을 골라 주세요!")
	local t0 = os.clock()
	while os.clock() - t0 < Config.MAP_VOTE_TIME do
		task.wait(0.25)
		local all = true
		for p in voters do
			if p.Parent and not votes[p] then
				all = false
			end
		end
		if all and os.clock() - t0 > 1.5 then
			break
		end
	end
	-- 집계 (랜덤 표는 무작위 맵 한 곳에 투표한 것으로)
	local counts = {}
	for p, id in votes do
		if p.Parent then
			if id == "random" then
				id = Catalog.Maps[math.random(#Catalog.Maps)].id
			end
			counts[id] = (counts[id] or 0) + 1
		end
	end
	local best, bestN = {}, 0
	for id, n in counts do
		if n > bestN then
			best, bestN = { id }, n
		elseif n == bestN then
			table.insert(best, id)
		end
	end
	local chosen = if #best > 0 then best[math.random(#best)] else Catalog.Maps[math.random(#Catalog.Maps)].id
	GameState:SetAttribute("SelectedMap", chosen)
	GameState:SetAttribute("Message", "맵 결정: " .. Catalog.fullName(chosen))
	return chosen
end

local function endMapVote()
	for p in voters do
		if p.Parent then
			p:SetAttribute("MapVoting", nil)
		end
	end
	table.clear(voters)
end

local function runRound(candidates: { Player }, mode: string)
	local list = {}
	for _, p in candidates do
		local _, hum = getCharacterParts(p)
		if not hum or hum.Health <= 0 then
			p:LoadCharacter()
		end
		if p.Parent and p.Character then
			table.insert(list, p)
		end
	end
	if #list == 0 then
		return
	end

	-- 맵 투표 → 선택된 맵 짓기 (결정 화면을 보여주는 동안 생성)
	local chosen
	if mode == Modes.Ranked then
		-- 경쟁전: 투표 없이 스피드전 맵 중 무작위 (공정성)
		local pool = {}
		for _, m in Catalog.Maps do
			if m.mode == "Speed" then
				table.insert(pool, m.id)
			end
		end
		chosen = pool[math.random(#pool)]
		GameState:SetAttribute("SelectedMap", chosen)
		setState(States.MapVote, "🏆 경쟁전 맵: " .. Catalog.fullName(chosen))
	else
		chosen = runMapVote(list)
	end
	local t0 = os.clock()
	if map:GetAttribute("MapId") ~= chosen then
		local _, L = TrackBuilder.build(chosen)
		applyMap(L)
		MonsterManager.load(map, L)
		Economy.resetRound()
	else
		applyMap(layout)
	end
	task.wait(math.max(0, 2.5 - (os.clock() - t0)))
	endMapVote()
	for i = #list, 1, -1 do
		local p = list[i]
		if not (p.Parent and p.Character) then
			table.remove(list, i)
		end
	end
	if #list == 0 then
		return
	end
	local itemMode = layout.mode == Config.MapModes.Item

	table.clear(participants)
	table.clear(fallStart)
	table.clear(finishOrder)
	GameState:SetAttribute("Mode", mode)
	assignTeams(list, mode)
	closeGate()
	roundActive = true
	setState(States.Dropping, "하늘 문이 곧 열립니다!")

	local n = #list
	local cols = math.max(1, math.ceil(math.sqrt(n)))
	local rows = math.ceil(n / cols)
	local spacing = math.min(4, 20 / cols)
	for i, p in list do
		participants[p] = true
		quickSolo[p] = nil
		p:SetAttribute("QueueMode", nil) -- 계약: 매치에 데려가면 nil
		p:SetAttribute("MovementDisabled", true) -- 협업자 이동 모듈 끄기 (러너 조작으로 전환)
		p:SetAttribute("Checkpoint", 0)
		p:SetAttribute("FinishRank", nil)
		p:SetAttribute("FinishTime", nil)
		p:SetAttribute("Progress", 0)
		p:SetAttribute("Rank", i)
		p:SetAttribute("FuryUntil", nil)
		local char = p.Character :: Model
		local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
		char:WaitForChild("HumanoidRootPart", 5)
		local col = (i - 1) % cols
		local row = (i - 1) // cols
		local lateral = (col - (cols - 1) / 2) * spacing
		local forward = (row - (rows - 1) / 2) * spacing
		if hum then
			hum.Sit = false
			hum.UseJumpPower = true
			hum.WalkSpeed = 0
			hum.JumpPower = 0
		end
		placeAt(p, Config.trackCFrame(Config.GATE_OFFSET + forward, lateral, Config.GATE_HEIGHT + 3.5))
		applyTeamVisual(p)
		p:SetAttribute("RunState", RunStates.Gate)
	end

	for i = Config.GATE_HOLD_TIME, 1, -1 do
		GameState:SetAttribute("Countdown", i)
		task.wait(1)
	end
	GameState:SetAttribute("Countdown", 0)

	openGate()
	roundStartClock = os.clock()
	for p in participants do
		local _, hum = getCharacterParts(p)
		if hum then
			hum.WalkSpeed = Config.FALL_STEER_SPEED
		end
		fallStart[p] = roundStartClock
		p:SetAttribute("RunState", RunStates.Falling)
	end
	GameState:SetAttribute("RoundEndsAt", workspace:GetServerTimeNow() + Config.ROUND_TIME_LIMIT)
	GameState:SetAttribute("CutoffEndsAt", 0)
	setState(States.Running, if itemMode then "아이템전! 상자를 먹고 Z 로 사용" else "착지 순간 점프하면 시작 부스트!")
	MonsterManager.setActive(true)
	ItemManager.setEnabled(itemMode, list)
	task.delay(3, function()
		if GameState:GetAttribute("State") == States.Running then
			GameState:SetAttribute("Message", "")
		end
	end)

	local heartbeat = RunService.Heartbeat:Connect(updateRunners)
	while true do
		task.wait(0.25)
		updateProgress()
		local remaining = 0
		for p in participants do
			local rs = p:GetAttribute("RunState")
			if rs ~= RunStates.Finished and rs ~= RunStates.Eliminated then
				remaining += 1
			end
		end
		if remaining == 0 or os.clock() - roundStartClock >= Config.ROUND_TIME_LIMIT then
			break
		end
		-- 놀이공원: 회전 2초 전 경고
		if layout.spin then
			local cyc = workspace:GetServerTimeNow() % Config.SPIN_CYCLE
			local s0 = Config.SPIN_CYCLE - Config.SPIN_TIME
			if cyc >= s0 - 2 and cyc < s0 - 1.75 then
				GameState:SetAttribute("Message", "🎡 세상이 빙글빙글 돈다!")
			elseif cyc >= s0 + 2 and cyc < s0 + 2.25 and GameState:GetAttribute("Message") == "🎡 세상이 빙글빙글 돈다!" then
				GameState:SetAttribute("Message", "")
			end
		end
		-- 스피드전 컷오프: 1등 도착 15초 후 남은 사람 전원 탈락
		local cut = GameState:GetAttribute("CutoffEndsAt") or 0
		if cut > 0 and workspace:GetServerTimeNow() >= cut then
			for p in participants do
				local rs = p:GetAttribute("RunState")
				if rs ~= RunStates.Finished and rs ~= RunStates.Eliminated then
					p:SetAttribute("RunState", RunStates.Eliminated)
					p:SetAttribute("TimeOut", true)
					ItemEffect:FireClient(p, "stun", "⏰ 시간 초과! 탈락", 2)
					local _, hum = getCharacterParts(p)
					if hum then
						hum.WalkSpeed = 0
					end
				end
			end
			GameState:SetAttribute("CutoffEndsAt", 0)
			task.wait(1.5)
			break
		end
	end
	heartbeat:Disconnect()
	GameState:SetAttribute("CutoffEndsAt", 0)
	MonsterManager.setActive(false)
	ItemManager.setEnabled(false, list)
	roundActive = false
	updateProgress()
	for p in participants do
		p:SetAttribute("FuryUntil", nil)
		setAura(p, false)
	end

	local total = 0
	for _ in participants do
		total += 1
	end
	local entries = {}
	local teamScores = { Red = 0, Blue = 0 }
	for rank, p in finishOrder do
		if p.Parent then
			local teamName = p:GetAttribute("TeamName")
			table.insert(entries, { name = p.DisplayName, rank = rank, time = p:GetAttribute("FinishTime"), team = teamName })
			if teamName and teamScores[teamName] then
				teamScores[teamName] += (total - rank + 1)
			end
		end
	end
	for p in participants do
		if p:GetAttribute("RunState") == RunStates.Eliminated then
			table.insert(entries, { name = p.DisplayName, team = p:GetAttribute("TeamName"), out = true, timeout = p:GetAttribute("TimeOut"), progress = p:GetAttribute("Progress") })
			p:SetAttribute("TimeOut", nil)
		elseif p:GetAttribute("RunState") ~= RunStates.Finished then
			table.insert(entries, { name = p.DisplayName, team = p:GetAttribute("TeamName"), progress = p:GetAttribute("Progress") })
			p:SetAttribute("RunState", RunStates.Finished)
			local _, hum = getCharacterParts(p)
			if hum then
				hum.WalkSpeed = 0
			end
		end
	end
	-- 코인 보상 (완주 순위별 + 참가)
	for p in participants do
		if p.Parent then
			Economy.reward(p, p:GetAttribute("FinishRank"))
		end
	end
	-- 경쟁전: 최종 순위로 MMR/LP 반영
	if mode == Modes.Ranked then
		updateProgress()
		local list = {}
		for p in participants do
			if p.Parent then
				table.insert(list, { p = p, rank = p:GetAttribute("Rank") or 99, finished = p:GetAttribute("FinishRank") ~= nil })
			end
		end
		local ok, err = pcall(Ranked.applyMatch, list)
		if not ok then
			warn("[Ranked] ", err)
		end
	end
	Economy.resetRound()

	local winner
	if mode == Modes.Team then
		winner = if teamScores.Red > teamScores.Blue then "Red" elseif teamScores.Blue > teamScores.Red then "Blue" else "Draw"
	else
		local first = finishOrder[1]
		winner = if first and first.Parent then first.DisplayName else nil
	end
	local results = { mode = mode, entries = entries, winner = winner, teamScores = teamScores, mapName = layout.name }
	for p in participants do
		if p.Parent then
			RoundResults:FireClient(p, results)
		end
	end
	setState(States.Results, "")
	task.wait(Config.RESULTS_TIME)

	closeGate()
	local back = {}
	for p in participants do
		table.insert(back, p)
	end
	table.clear(participants)
	returnToLobby(back)
end

---------------------------------------------------------------- main loop

while true do
	GameState:SetAttribute("Countdown", 0)
	setState(States.Lobby, "")
	table.clear(quickStart)
	local mode: string? = nil
	local endsAt = 0

	while true do
		task.wait(0.2)
		local counts = queueCounts()
		local now = os.clock()
		if not mode then
			for q, flag in quickStart do
				if flag and counts[q] > 0 then
					mode = q
					endsAt = now + Config.QUICK_START_COUNTDOWN
				end
			end
			if not mode then
				local best = if counts.Solo >= counts.Team then Modes.Solo else Modes.Team
				if counts.Ranked > counts[best] then
					best = Modes.Ranked
				end
				if counts[best] >= Config.MIN_PLAYERS then
					mode = best
					endsAt = now + Config.QUEUE_COUNTDOWN
				end
			end
			if mode then
				GameState:SetAttribute("Mode", mode)
				setState(States.Countdown)
			end
		elseif counts[mode] == 0 then
			mode = nil
			GameState:SetAttribute("Countdown", 0)
			setState(States.Lobby)
		else
			if quickStart[mode] then
				endsAt = math.min(endsAt, now + Config.QUICK_START_COUNTDOWN)
			end
			GameState:SetAttribute("Countdown", math.max(0, math.ceil(endsAt - now)))
			if now >= endsAt then
				break
			end
		end
		table.clear(quickStart)
	end

	local chosen = mode :: string
	local ok, err = pcall(runRound, queueMembers(chosen), chosen)
	if not ok then
		warn("[GameManager] 라운드 오류:", err)
		endMapVote()
		ItemManager.setEnabled(false)
		MonsterManager.setActive(false)
		roundActive = false
		closeGate()
		local back = {}
		for p in participants do
			table.insert(back, p)
		end
		table.clear(participants)
		returnToLobby(back)
	end
end
