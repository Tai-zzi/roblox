-- StarterPlayerScripts/RunnerShop
-- 코인 HUD + 로비 상점 창 + 맵 코인 줍기 연출 + 런닝머신 벨트 애니메이션
--   상점 열기: 상점 카운터의 ProximityPrompt(RunnerShopPrompt, F) 또는 코인 HUD 클릭(로비에서만)
--   구매/장착: Remotes.ShopAction:InvokeServer("buy"|"equip", id)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local Shop = require(Shared:WaitForChild("ShopCatalog"))
local Remotes = Shared:WaitForChild("Remotes")

local C3 = Color3.fromRGB
local FONT = Enum.Font.FredokaOne
local FONT_REG = Enum.Font.GothamMedium
local COL = {
	bg = C3(24, 26, 40),
	panel = C3(36, 38, 60),
	card = C3(50, 54, 84),
	accent = C3(255, 205, 60),
	green = C3(70, 210, 120),
	red = C3(235, 80, 90),
	text = C3(255, 255, 255),
	sub = C3(175, 180, 210),
}

local function make(class: string, props: { [string]: any }, children: { Instance }?)
	local i = Instance.new(class)
	for k, v in props do
		if k ~= "Parent" then
			(i :: any)[k] = v
		end
	end
	for _, c in children or {} do
		c.Parent = i
	end
	i.Parent = props.Parent
	return i
end
local function corner(r: number)
	return make("UICorner", { CornerRadius = UDim.new(0, r) })
end
local function stroke(c: Color3, t: number)
	return make("UIStroke", { Color = c, Thickness = t, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
local function text(props)
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or FONT
	props.TextColor3 = props.TextColor3 or COL.text
	return make("TextLabel", props)
end

local gui = make("ScreenGui", { Name = "RunnerShopGui", ResetOnSpawn = false, IgnoreGuiInset = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 5, Parent = player:WaitForChild("PlayerGui") })

---------------------------------------------------------------- 코인 HUD (항상)

local coinBtn = make("TextButton", {
	Name = "CoinHud",
	AnchorPoint = Vector2.new(0, 0),
	Position = UDim2.new(0, 16, 0, 60),
	Size = UDim2.fromOffset(150, 40),
	BackgroundColor3 = COL.bg,
	BackgroundTransparency = 0.2,
	Text = "",
	AutoButtonColor = true,
	Parent = gui,
}, { corner(12), stroke(COL.accent, 2) })
local coinLabel = text({ Size = UDim2.new(1, -10, 1, 0), Position = UDim2.fromOffset(8, 0), Text = "💰 0", TextSize = 24, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COL.accent, Parent = coinBtn })
local shownCoins = player:GetAttribute("Coins") or 0
local function refreshCoins()
	local c = player:GetAttribute("Coins") or 0
	coinLabel.Text = if player:GetAttribute("DevMode") then "💰 ∞ 제작자" else "💰 " .. tostring(c)
	if c > shownCoins then
		local sc = coinBtn:FindFirstChildOfClass("UIScale") or make("UIScale", { Parent = coinBtn })
		sc.Scale = 1.15
		TweenService:Create(sc, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	shownCoins = c
end
player:GetAttributeChangedSignal("Coins"):Connect(refreshCoins)
player:GetAttributeChangedSignal("DevMode"):Connect(refreshCoins)
refreshCoins()

-- "+N" 팝업
local function popup(msg: string, color: Color3?, big: boolean?)
	local l = text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 172, 0, 80),
		Size = UDim2.fromOffset(320, if big then 34 else 26),
		Text = msg,
		TextSize = if big then 26 else 20,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = color or COL.accent,
		TextStrokeTransparency = 0.3,
		Parent = gui,
	})
	TweenService:Create(l, TweenInfo.new(1.1, Enum.EasingStyle.Quad), { Position = UDim2.new(0, 172, 0, 44), TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(1.2, function()
		l:Destroy()
	end)
end

-- [v5] 내 화면에서 코인 숨기기 (서버 응답 전에도 가까이 가면 바로 사라짐)
local hiddenCoins: { [BasePart]: boolean } = {}
local function hideCoin(a: BasePart)
	if hiddenCoins[a] then
		return
	end
	hiddenCoins[a] = true
	local t0 = a.CFrame
	local ghost = a:Clone()
	CollectionService:RemoveTag(ghost, "RunnerCoin")
	ghost.CanTouch = false
	ghost.Parent = workspace.CurrentCamera
	TweenService:Create(ghost, TweenInfo.new(0.3), { CFrame = t0 * CFrame.new(0, 3, 0), Transparency = 1 }):Play()
	task.delay(0.32, function()
		ghost:Destroy()
	end)
	a.Transparency = 1
	a.CanTouch = false
end
RunService.Heartbeat:Connect(function()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or player:GetAttribute("RunState") ~= Config.RunStates.Running then
		return
	end
	for _, c in CollectionService:GetTagged("RunnerCoin") do
		if not hiddenCoins[c] and (c.Position - hrp.Position).Magnitude < 4.5 then
			hideCoin(c)
		end
	end
end)
CollectionService:GetInstanceRemovedSignal("RunnerCoin"):Connect(function(c)
	hiddenCoins[c] = nil
end)

-- [v5] 경쟁전 티어 HUD (코인 아래) + 결과 카드
local rankHud = text({ Position = UDim2.new(0, 16, 0, 104), Size = UDim2.fromOffset(260, 22), Text = "", TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0.4, Parent = gui })
local Tiers = require(Shared:WaitForChild("RankTiers"))
local function refreshRank()
	local pts = player:GetAttribute("RankPoints")
	if not pts then
		rankHud.Text = ""
		return
	end
	local info = Tiers.fromPoints(pts)
	rankHud.Text = "🏆 " .. info.tier.icon .. " " .. tostring(player:GetAttribute("RankLabel") or info.label)
	rankHud.TextColor3 = info.tier.color
end
player:GetAttributeChangedSignal("RankPoints"):Connect(refreshRank)
player:GetAttributeChangedSignal("RankLabel"):Connect(refreshRank)
refreshRank()

local function showRankResult(r)
	local card = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 70), Size = UDim2.fromOffset(420, 120), BackgroundColor3 = COL.bg, BackgroundTransparency = 0.05, ZIndex = 50, Parent = gui }, { corner(16), stroke(r.color or COL.accent, 3) })
	local head = if r.promo == "up" then "⬆️ 승급!" elseif r.promo == "down" then "⬇️ 강등" elseif r.placement then "배치고사" else "경쟁전 결과"
	text({ Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -32, 0, 30), Text = string.format("🏆 %s · %d등", head, r.rank or 0), TextSize = 24, TextColor3 = COL.accent, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 51, Parent = card })
	text({ Position = UDim2.fromOffset(16, 42), Size = UDim2.new(1, -32, 0, 36), Text = string.format("%s %s", r.icon or "", r.label or ""), TextSize = 26, TextColor3 = r.color or COL.text, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 51, Parent = card })
	local lp = tonumber(r.lp) or 0
	text({ Position = UDim2.fromOffset(16, 80), Size = UDim2.new(1, -32, 0, 30), Text = string.format("%s%d LP", if lp >= 0 then "+" else "", lp), TextSize = 26, TextColor3 = if lp >= 0 then COL.green else COL.red, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 51, Parent = card })
	local sc = make("UIScale", { Scale = 0.6, Parent = card })
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(6, function()
		TweenService:Create(sc, TweenInfo.new(0.25), { Scale = 0 }):Play()
		task.wait(0.3)
		card:Destroy()
	end)
end

-- 코인 줍는 소리
local coinSound = make("Sound", { SoundId = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.4, PlaybackSpeed = 1.6, Parent = gui })

Remotes:WaitForChild("ItemEffect").OnClientEvent:Connect(function(kind, a, b)
	if kind == "coinGot" then
		-- 내 화면에서만 코인 숨기기 (다른 사람은 자기 코인을 따로 줍음)
		if typeof(a) == "Instance" and a:IsA("BasePart") then
			hideCoin(a)
		end
		coinSound.PlaybackSpeed = 1.5 + math.random() * 0.3
		coinSound:Play()
		popup("+1 💰")
	elseif kind == "coinPop" then
		coinSound:Play()
		popup("+" .. tostring(a) .. " 💰 런닝머신")
	elseif kind == "coins" then
		popup(string.format("+%d 💰 %s", tonumber(a) or 0, tostring(b or "")), COL.accent, true)
	elseif kind == "shopMsg" then
		popup(tostring(a), COL.text, true)
	elseif kind == "rankResult" and type(a) == "table" then
		showRankResult(a)
	elseif kind == "rankWeekly" then
		popup(string.format("🏆 주간 경쟁전 보상 (%s) +%s 💰", tostring(a), tostring(b)), COL.accent, true)
	end
end)

-- 새 맵이 지어지면 코인이 새로 생기므로 따로 초기화 불필요

---------------------------------------------------------------- 런닝머신 벨트 애니메이션 + 달리기 표시

RunService.RenderStepped:Connect(function(dt)
	for _, belt in CollectionService:GetTagged("RunnerTreadmill") do
		local tex = belt:FindFirstChild("BeltTex")
		if tex and tex:IsA("Texture") then
			tex.OffsetStudsV = (tex.OffsetStudsV - dt * (belt:GetAttribute("BeltSpeed") or 16)) % 2
		end
	end
	-- 벨트 위 네온 줄이 벨트 길이에 맞춰 부드럽게 흐름
	local tt = os.clock()
	for _, s in CollectionService:GetTagged("RunnerTreadStripe") do
		local bz = s:GetAttribute("BeltZ") or 0
		local base = s:GetAttribute("StripeBase") or bz
		local half = s:GetAttribute("BeltHalf") or 10
		local span = half * 2
		local off = ((base - bz + half + tt * 16) % span) - half
		s.CFrame = CFrame.new(s.Position.X, s.Position.Y, bz + off)
	end
end)

-- [v5] 런닝머신: 올라가면 자동으로 달림 (벨트 속도만큼 앞으로 걸어서 제자리)
local ownedSet: { [string]: boolean } = {}
local function readOwned()
	table.clear(ownedSet)
	local ok, list = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute("S_owned") or "[]")
	if ok and type(list) == "table" then
		for _, id in list do
			ownedSet[id] = true
		end
	end
end
local beltRay = RaycastParams.new()
beltRay.FilterType = Enum.RaycastFilterType.Include
RunService.Stepped:Connect(function()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (hum and hrp) or hum.Health <= 0 then
		return
	end
	local rs = player:GetAttribute("RunState")
	if rs ~= nil and rs ~= Config.RunStates.Lobby then
		return
	end
	beltRay.FilterDescendantsInstances = CollectionService:GetTagged("RunnerTreadmill")
	local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -7, 0), beltRay)
	if not hit then
		return
	end
	local id = hit.Instance:GetAttribute("TreadId")
	if (hit.Instance:GetAttribute("Price") or 0) > 0 and not ownedSet[id] then
		return
	end
	-- 좌우 방향키로 내려올 수 있게 옆 입력만 섞음
	local side = 0
	if UserInputService:IsKeyDown(Enum.KeyCode.Left) or UserInputService:IsKeyDown(Enum.KeyCode.A) then
		side -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.Right) or UserInputService:IsKeyDown(Enum.KeyCode.D) then
		side += 1
	end
	local speed = hit.Instance:GetAttribute("BeltSpeed") or 16
	hum.WalkSpeed = speed
	hum:Move(Vector3.new(side * 0.8, 0, -1).Unit, false)
end)

-- 잠긴 런닝머신: 내 화면에서만 투명 벽으로 막고, 산 뒤에는 구매 프롬프트 숨김
local localWalls: { [Instance]: BasePart } = {}
local function refreshGates()
	readOwned()
	for _, gate in CollectionService:GetTagged("RunnerTreadGate") do
		local id = gate:GetAttribute("TreadId")
		local owned = ownedSet[id] == true
		local wall = localWalls[gate]
		if not owned and not wall then
			wall = Instance.new("Part")
			wall.Name = "LockedWall"
			wall.Anchored = true
			wall.Size = gate.Size
			wall.CFrame = gate.CFrame
			wall.Color = Color3.fromRGB(255, 90, 90)
			wall.Material = Enum.Material.ForceField
			wall.Transparency = 0.6
			wall.CanQuery = false
			wall.Parent = workspace.CurrentCamera
			localWalls[gate] = wall
		elseif owned and wall then
			wall:Destroy()
			localWalls[gate] = nil
		end
		local model = gate.Parent
		if model then
			for _, d in model:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "RunnerTreadBuy" then
					d.Enabled = not owned
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = if owned then "✅ 보유" else string.format("🔒 💰 %d", (gate.Parent :: Model).PrimaryPart and (gate.Parent :: Model).PrimaryPart:GetAttribute("Price") or 0)
				end
			end
		end
	end
end
player:GetAttributeChangedSignal("S_owned"):Connect(refreshGates)
CollectionService:GetInstanceAddedSignal("RunnerTreadGate"):Connect(function()
	task.defer(refreshGates)
end)
CollectionService:GetInstanceRemovedSignal("RunnerTreadGate"):Connect(function(g)
	if localWalls[g] then
		localWalls[g]:Destroy()
		localWalls[g] = nil
	end
end)
task.defer(refreshGates)

---------------------------------------------------------------- 상점 창

local shopFrame = make("Frame", {
	Name = "Shop",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.72, 0.74),
	BackgroundColor3 = COL.bg,
	BackgroundTransparency = 0.05,
	Visible = false,
	Parent = gui,
}, { corner(18), stroke(COL.accent, 3), make("UISizeConstraint", { MinSize = Vector2.new(560, 380), MaxSize = Vector2.new(980, 640) }) })

text({ Position = UDim2.fromOffset(20, 10), Size = UDim2.new(1, -200, 0, 40), Text = "🛒 코인 상점", TextSize = 32, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COL.accent, Parent = shopFrame })
local shopCoins = text({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -70, 0, 14), Size = UDim2.fromOffset(180, 34), Text = "💰 0", TextSize = 26, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = COL.accent, Parent = shopFrame })
local closeBtn = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 12), Size = UDim2.fromOffset(42, 38), BackgroundColor3 = COL.red, Text = "✕", Font = FONT, TextSize = 24, TextColor3 = COL.text, Parent = shopFrame }, { corner(10) })
local hintLabel = text({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 20, 1, -8), Size = UDim2.new(1, -40, 0, 22), Text = "코인 벌기: 런닝머신에서 ↑ 달리기 · 경기 중 코인 줍기 · 완주 보상 (1등 +60)", TextSize = 15, Font = FONT_REG, TextColor3 = COL.sub, TextXAlignment = Enum.TextXAlignment.Left, Parent = shopFrame })

local tabs = make("Frame", { Position = UDim2.fromOffset(16, 58), Size = UDim2.new(1, -32, 0, 40), BackgroundTransparency = 1, Parent = shopFrame }, {
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }),
})
local grid = make("ScrollingFrame", {
	Position = UDim2.fromOffset(16, 106),
	Size = UDim2.new(1, -32, 1, -142),
	BackgroundTransparency = 1,
	ScrollBarThickness = 8,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	Parent = shopFrame,
}, {
	make("UIGridLayout", { CellSize = UDim2.fromOffset(200, 150), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	make("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }),
})

local currentCat = "jump"
local tabButtons = {}
local busy = false

local function owned(): { [string]: boolean }
	local set = {}
	local ok, list = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute("S_owned") or "[]")
	if ok and type(list) == "table" then
		for _, id in list do
			set[id] = true
		end
	end
	return set
end

local function swatch(it): string
	if it.cat == "jump" then
		return ({ flip = "🤸", spin = "🌀", twist = "💫", double = "⭐", cork = "🔥", triple = "🌌" })[it.motion] or "🤸"
	elseif it.cat == "shoe" then
		return if it.fire then "🔥" elseif it.rainbow then "🌈" elseif it.price == 0 then "👟" else "👟"
	elseif it.cat == "boost" then
		return ({ jet = "💨", bubble = "🫧", lightning = "⚡", phoenix = "🐦‍🔥", rainbow = "🌈" })[it.style or ""] or "➖"
	elseif it.cat == "trail" then
		return ({ glitter = "✨", hearts = "💖", stars = "🌟", rainbow = "🌈", aurora = "🌌" })[it.style or ""] or "➖"
	elseif it.cat == "pet" then
		return ({ chick = "🐤", puppy = "🐶", cat = "🐱", babydragon = "🐲", unicorn = "🦄" })[it.kind or ""] or "➖"
	end
	return "?"
end

local render
local function act(action: string, id: string)
	if busy then
		return
	end
	busy = true
	local ok, msg = Remotes:WaitForChild("ShopAction"):InvokeServer(action, id)
	busy = false
	hintLabel.Text = (if ok then "✅ " else "⚠️ ") .. tostring(msg)
	hintLabel.TextColor3 = if ok then COL.green else COL.red
	task.delay(0.05, render)
end

local MarketplaceService = game:GetService("MarketplaceService")
local function renderPacks()
	for i, pk in Shop.CoinPacks do
		local card = make("Frame", { BackgroundColor3 = COL.card, LayoutOrder = i, Parent = grid }, { corner(12), stroke(C3(90, 200, 120), 2) })
		local sw = make("Frame", { Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = C3(255, 215, 90), Parent = card }, { corner(10) })
		text({ Size = UDim2.fromScale(1, 1), Text = pk.icon, TextScaled = true, Parent = sw })
		text({ Position = UDim2.fromOffset(66, 8), Size = UDim2.new(1, -72, 0, 24), Text = pk.name, TextSize = 17, TextXAlignment = Enum.TextXAlignment.Left, Parent = card })
		text({ Position = UDim2.fromOffset(66, 34), Size = UDim2.new(1, -72, 0, 24), Text = string.format("💰 %s 코인", tostring(pk.coins)), TextSize = 16, TextColor3 = COL.accent, TextXAlignment = Enum.TextXAlignment.Left, Parent = card })
		local ready = (pk.productId or 0) ~= 0
		local btn = make("TextButton", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(1, -20, 0, 40), BackgroundColor3 = if ready then COL.green else C3(110, 110, 130), Text = if ready then string.format("R$ %d", pk.robux) else "준비 중", Font = FONT, TextSize = 20, TextColor3 = COL.text, Parent = card }, { corner(10) })
		btn.Activated:Connect(function()
			if ready then
				MarketplaceService:PromptProductPurchase(player, pk.productId)
			else
				hintLabel.Text = "⚠️ 로벅스 상품이 아직 등록되지 않았어요 (ShopCatalog.CoinPacks 의 productId 설정 필요)"
				hintLabel.TextColor3 = COL.red
			end
		end)
	end
end

function render()
	local dev = player:GetAttribute("DevMode") == true
	shopCoins.Text = if dev then "💰 무제한 (제작자)" else "💰 " .. tostring(player:GetAttribute("Coins") or 0)
	for id, b in tabButtons do
		b.BackgroundColor3 = if id == currentCat then COL.accent else COL.card
		b.TextColor3 = if id == currentCat then COL.bg else COL.text
	end
	for _, c in grid:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	if currentCat == "robux" then
		renderPacks()
		return
	end
	local have = owned()
	local cat
	for _, c in Shop.Categories do
		if c.id == currentCat then
			cat = c
		end
	end
	local eq = player:GetAttribute(cat.attr)
	local coins = player:GetAttribute("Coins") or 0
	local order = 0
	for _, it in Shop.Items do
		if it.cat ~= currentCat then
			continue
		end
		order += 1
		local isOwned = have[it.id] == true
		local isEq = eq == it.id
		local card = make("Frame", { BackgroundColor3 = COL.card, LayoutOrder = order, Parent = grid }, { corner(12), stroke(if isEq then COL.green elseif it.price >= 2500 then COL.accent else C3(90, 95, 140), if isEq then 3 else 1.5) })
		local sw = make("Frame", { Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = it.color or COL.panel, Parent = card }, { corner(10) })
		if it.rainbow or it.style == "rainbow" or it.kind == "unicorn" then
			make("UIGradient", { Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, C3(255, 70, 70)), ColorSequenceKeypoint.new(0.5, C3(255, 240, 70)), ColorSequenceKeypoint.new(1, C3(80, 150, 255)) }), Parent = sw })
			sw.BackgroundColor3 = Color3.new(1, 1, 1)
		end
		text({ Size = UDim2.fromScale(1, 1), Text = swatch(it), TextScaled = true, Parent = sw })
		text({ Position = UDim2.fromOffset(66, 8), Size = UDim2.new(1, -72, 0, 24), Text = it.name, TextSize = 17, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = card })
		text({ Position = UDim2.fromOffset(66, 32), Size = UDim2.new(1, -72, 0, 30), Text = it.desc or "", TextSize = 12, Font = FONT_REG, TextWrapped = true, TextColor3 = COL.sub, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = card })
		if it.cat == "pet" and it.power then
			text({ Position = UDim2.fromOffset(10, 66), Size = UDim2.new(1, -20, 0, 18), Text = string.format("방해력 %s · %d초마다 · 범위 %d", string.rep("★", math.clamp(math.floor(it.power / 6), 1, 5)), it.cd, it.range), TextSize = 12, Font = FONT_REG, TextColor3 = COL.accent, TextXAlignment = Enum.TextXAlignment.Left, Parent = card })
		end
		local label, color, action
		if isEq then
			label, color, action = "✔ 장착 중", COL.green, nil
		elseif isOwned then
			label, color, action = "장착하기", C3(80, 140, 255), "equip"
		else
			label = "💰 " .. tostring(it.price)
			color = if coins >= it.price then COL.accent else C3(110, 110, 130)
			action = "buy"
		end
		local btn = make("TextButton", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(1, -20, 0, 40), BackgroundColor3 = color, Text = label, Font = FONT, TextSize = 20, TextColor3 = if action == "buy" and coins >= it.price then COL.bg else COL.text, AutoButtonColor = action ~= nil, Parent = card }, { corner(10) })
		if action then
			btn.Activated:Connect(function()
				act(action, it.id)
			end)
		end
	end
end

local tabList = table.clone(Shop.Categories)
table.insert(tabList, { id = "robux", name = "코인 충전", icon = "💎" })
for i, c in tabList do
	local b = make("TextButton", { Size = UDim2.fromOffset(130, 38), BackgroundColor3 = COL.card, Text = c.icon .. " " .. c.name, Font = FONT, TextSize = 16, TextColor3 = COL.text, LayoutOrder = i, Parent = tabs }, { corner(10) })
	tabButtons[c.id] = b
	b.Activated:Connect(function()
		currentCat = c.id
		render()
	end)
end

local function inLobby(): boolean
	local rs = player:GetAttribute("RunState")
	return rs == nil or rs == Config.RunStates.Lobby
end

local function openShop()
	if not inLobby() then
		return
	end
	hintLabel.Text = "코인 벌기: 런닝머신에서 ↑ 달리기 · 경기 중 코인 줍기 · 완주 보상 (1등 +60)"
	hintLabel.TextColor3 = COL.sub
	shopFrame.Visible = true
	local sc = shopFrame:FindFirstChildOfClass("UIScale") or make("UIScale", { Parent = shopFrame })
	sc.Scale = 0.85
	TweenService:Create(sc, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	render()
end
local function closeShop()
	shopFrame.Visible = false
end

closeBtn.Activated:Connect(closeShop)
coinBtn.Activated:Connect(function()
	if shopFrame.Visible then
		closeShop()
	else
		openShop()
	end
end)
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who == player and prompt.Name == "RunnerShopPrompt" then
		openShop()
	end
end)
UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == Enum.KeyCode.Escape and shopFrame.Visible then
		closeShop()
	end
end)
player:GetAttributeChangedSignal("RunState"):Connect(function()
	if not inLobby() then
		closeShop()
	end
end)
for _, a in { "Coins", "S_owned", "S_jump", "S_shoe", "S_boost", "S_trail", "S_pet" } do
	player:GetAttributeChangedSignal(a):Connect(function()
		if shopFrame.Visible then
			render()
		end
	end)
end

-- 런닝머신 위에서 달리는 중 표시
local treadLabel = text({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 120), Size = UDim2.fromOffset(420, 36), Text = "", TextSize = 22, TextStrokeTransparency = 0.3, Visible = false, Parent = gui })
player:GetAttributeChangedSignal("OnTreadmill"):Connect(function()
	local id = player:GetAttribute("OnTreadmill")
	local it = id and Shop.ById[id]
	treadLabel.Visible = it ~= nil
	if it then
		treadLabel.Text = string.format("🏃 %s — 걸음마다 +%d 💰 (←→ 로 내리기)", it.name, it.perStep)
	end
end)
