-- ServerScriptService/RunnerServer/ItemManager
-- 아이템전: 아이템 상자(RunnerItemBox) → 슬롯 2칸(player 속성 "Items" = "booster,trap")
--   사용: 클라이언트 E 키 → Remotes.UseItem → 서버가 판정/실행 → Remotes.ItemEffect 로 연출 전달
--   방패(ShieldUntil 속성)는 함정/먹물탄/번개/밟기를 한 번 막음

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("RunnerShared"):WaitForChild("Config"))
local Tags = Config.Tags

export type Ctx = {
	isRunner: (Player) -> boolean,
	runners: () -> { Player },
	parts: (Player) -> (Model?, Humanoid?, BasePart?),
	stumble: RemoteEvent,
	ink: RemoteEvent,
	effect: RemoteEvent,
	use: RemoteEvent,
	folder: () -> Instance,
}

local ItemManager = {}
local ctx: Ctx
local enabled = false
local useCooldown: { [Player]: number } = {}
local hooked: { [Instance]: boolean } = {}

local function now()
	return workspace:GetServerTimeNow()
end

local function getItems(p: Player): { string }
	local list = {}
	for name in string.gmatch(p:GetAttribute("Items") or "", "[^,]+") do
		table.insert(list, name)
	end
	return list
end

local function setItems(p: Player, list: { string })
	p:SetAttribute("Items", table.concat(list, ","))
end

function ItemManager.isShielded(p: Player): boolean
	return (p:GetAttribute("ShieldUntil") or 0) > now()
end

function ItemManager.isRocket(p: Player): boolean
	return (p:GetAttribute("RocketUntil") or 0) > now()
end

-- 로켓 탑승 중 무적 / 방패가 있으면 막고(소모) false, 없으면 넘어뜨리고 true
function ItemManager.tryHit(p: Player, byName: string, reason: string): boolean
	if ItemManager.isRocket(p) then
		return false
	end
	if ItemManager.isShielded(p) then
		p:SetAttribute("ShieldUntil", 0)
		ctx.effect:FireClient(p, "shieldBlock")
		return false
	end
	ctx.stumble:FireClient(p, byName, reason)
	return true
end

-- 순위가 낮을수록 역전 아이템(로켓·번개·스턴건)이 잘 나옴
local function roll(p: Player): string
	local total = #ctx.runners()
	local rank = p:GetAttribute("Rank") or 1
	local pos = if total <= 1 then 0.5 else (rank - 1) / (total - 1)
	local w
	if pos < 0.34 then
		w = { rocket = 1, stungun = 2, waterballoon = 3, shield = 3, ink = 2, lightning = 0, trap = 3 }
	elseif pos < 0.67 then
		w = { rocket = 3, stungun = 3, waterballoon = 3, shield = 2, ink = 2, lightning = 1, trap = 2 }
	else
		w = { rocket = 5, stungun = 3, waterballoon = 3, shield = 1, ink = 2, lightning = 3, trap = 1 }
	end
	if total <= 1 then
		w.lightning = 0
	end
	local sum = 0
	for _, name in Config.ItemOrder do
		sum += (w[name] or 1)
	end
	local r = math.random() * sum
	for _, name in Config.ItemOrder do
		r -= (w[name] or 1)
		if r <= 0 then
			return name
		end
	end
	return "rocket"
end

local function setBoxVisible(box: BasePart, visible: boolean)
	box.Transparency = if visible then 0.25 else 1
	for _, sg in box:GetChildren() do
		if sg:IsA("SurfaceGui") then
			sg.Enabled = visible
		end
	end
	box:SetAttribute("Hidden", not visible)
end

local function onBoxTouched(box: BasePart, hit: BasePart)
	if not enabled or box:GetAttribute("Hidden") then
		return
	end
	local model = hit:FindFirstAncestorOfClass("Model")
	local p = model and Players:GetPlayerFromCharacter(model)
	if not (p and ctx.isRunner(p)) then
		return
	end
	-- [v7] 이미 아이템을 보유 중이면 다른 상자를 먹어도 바뀌지 않음! 아이템을 사용(Z)해 슬롯이 비었을 때만 획득
	local items = getItems(p)
	if #items >= Config.ITEM_SLOTS then
		return
	end
	setBoxVisible(box, false)
	task.delay(Config.ITEM_BOX_RESPAWN, function()
		if box.Parent then
			setBoxVisible(box, true)
		end
	end)
	local it = roll(p)
	table.insert(items, it)
	setItems(p, items)
	ctx.effect:FireClient(p, "got", it)
end

local function hookBox(box: Instance)
	if hooked[box] or not box:IsA("BasePart") then
		return
	end
	hooked[box] = true
	box.Touched:Connect(function(hit)
		onBoxTouched(box :: BasePart, hit)
	end)
	box.Destroying:Connect(function()
		hooked[box] = nil
	end)
end

---------------------------------------------------------------- 아이템 효과

local function progressOf(p: Player): number
	return p:GetAttribute("Progress") or 0
end

local function runnerAhead(p: Player): Player?
	local mine = progressOf(p)
	local best, bestGap = nil, math.huge
	for _, o in ctx.runners() do
		if o ~= p then
			local gap = progressOf(o) - mine
			if gap >= 0 and gap < bestGap then
				best, bestGap = o, gap
			end
		end
	end
	return best
end

local function nearestOther(p: Player): Player?
	local ahead = runnerAhead(p)
	if ahead then
		return ahead
	end
	local mine = progressOf(p)
	local best, bestGap = nil, math.huge
	for _, o in ctx.runners() do
		if o ~= p then
			local gap = math.abs(progressOf(o) - mine)
			if gap < bestGap then
				best, bestGap = o, gap
			end
		end
	end
	return best
end

local function spawnTrap(owner: Player, hrp: BasePart)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { owner.Character :: Instance }
	local fwd = Config.trackAxes(Config.distanceOf(hrp.Position, owner)) -- 굽은 트랙의 그 지점 진행 방향
	local from = hrp.Position - fwd * 5
	local hit = workspace:Raycast(from, Vector3.new(0, -14, 0), params)
	if not hit then
		return
	end
	local trap = Instance.new("Part")
	trap.Name = "SandTrap"
	trap.Shape = Enum.PartType.Cylinder
	trap.Size = Vector3.new(0.4, 7, 7)
	trap.CFrame = CFrame.new(hit.Position + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	trap.Color = Color3.fromRGB(214, 170, 90)
	trap.Material = Enum.Material.Sand
	trap.Anchored = true
	trap.CanCollide = false
	trap.CanQuery = false
	trap.CanTouch = true
	local swirl = Instance.new("ParticleEmitter")
	swirl.Texture = "rbxasset://textures/particles/smoke_main.dds"
	swirl.Color = ColorSequence.new(Color3.fromRGB(230, 195, 130))
	swirl.Size = NumberSequence.new(1.5, 3)
	swirl.Transparency = NumberSequence.new(0.3, 1)
	swirl.Lifetime = NumberRange.new(0.6, 1)
	swirl.Speed = NumberRange.new(2, 4)
	swirl.RotSpeed = NumberRange.new(180, 360)
	swirl.Rate = 14
	swirl.Parent = trap
	CollectionService:AddTag(trap, Tags.Trap)
	trap.Parent = ctx.folder()
	local born = os.clock()
	local used = false
	trap.Touched:Connect(function(h)
		if used or not enabled then
			return
		end
		local model = h:FindFirstAncestorOfClass("Model")
		local victim = model and Players:GetPlayerFromCharacter(model)
		if not (victim and ctx.isRunner(victim)) then
			return
		end
		if victim == owner and os.clock() - born < 2 then
			return -- 깔 직후 내 함정에 안 걸리게
		end
		used = true
		ItemManager.tryHit(victim, owner.DisplayName, "🌪️ 모래 함정에 빠졌어요!")
		TweenService:Create(trap, TweenInfo.new(0.3), { Size = Vector3.new(0.4, 12, 12), Transparency = 1 }):Play()
		Debris:AddItem(trap, 0.35)
	end)
	Debris:AddItem(trap, 30)
end

local function useItem(p: Player)
	if not enabled or not ctx.isRunner(p) then
		return
	end
	if (useCooldown[p] or 0) > os.clock() then
		return
	end
	local items = getItems(p)
	if #items == 0 then
		return
	end
	useCooldown[p] = os.clock() + 0.4
	local it = table.remove(items, 1)
	setItems(p, items)
	local _, _, hrp = ctx.parts(p)
	if not hrp then
		return
	end
	if it == "rocket" then
		local dur = Config.ROCKET_TIME or 3.2
		p:SetAttribute("RocketUntil", now() + dur)
		ctx.effect:FireAllClients("rocketRide", p, dur)
	elseif it == "stungun" then
		local target = nearestOther(p)
		if target then
			ctx.effect:FireAllClients("stunShot", p, target)
			task.delay(0.18, function()
				if not ctx.isRunner(target) or ItemManager.isRocket(target) then
					return
				end
				if ItemManager.isShielded(target) then
					target:SetAttribute("ShieldUntil", 0)
					ctx.effect:FireClient(target, "shieldBlock")
				else
					ctx.effect:FireClient(target, "stun", "🔫 " .. p.DisplayName .. "의 스턴건! 잠시 정지!", Config.STUNGUN_TIME or 1.6)
					ctx.effect:FireClient(p, "hit", "🔫 " .. target.DisplayName .. " 감전!")
				end
			end)
		else
			ctx.effect:FireClient(p, "noTarget")
		end
	elseif it == "waterballoon" then
		local target = nearestOther(p)
		if target then
			ctx.effect:FireAllClients("waterShot", p, target)
			task.delay(0.55, function()
				if not ctx.isRunner(target) or ItemManager.isRocket(target) then
					return
				end
				if ItemManager.isShielded(target) then
					target:SetAttribute("ShieldUntil", 0)
					ctx.effect:FireClient(target, "shieldBlock")
				else
					ctx.effect:FireAllClients("bubbleTrap", target, Config.BUBBLE_TIME or 2.1)
					ctx.effect:FireClient(p, "hit", "🫧 " .. target.DisplayName .. " 비눗방울 가둠!")
				end
			end)
		else
			ctx.effect:FireClient(p, "noTarget")
		end
	elseif it == "booster" then
		ctx.effect:FireClient(p, "booster")
	elseif it == "trap" then
		spawnTrap(p, hrp)
		ctx.effect:FireClient(p, "trapPlaced")
	elseif it == "ink" then
		local target = runnerAhead(p)
		if target then
			ctx.effect:FireAllClients("inkShot", p, target)
			task.delay(0.6, function()
				if not ctx.isRunner(target) or ItemManager.isRocket(target) then
					return
				end
				if ItemManager.isShielded(target) then
					target:SetAttribute("ShieldUntil", 0)
					ctx.effect:FireClient(target, "shieldBlock")
				else
					ctx.ink:FireClient(target, 1.4)
					ctx.effect:FireClient(target, "slow", p.DisplayName)
					ctx.effect:FireClient(p, "hit", target.DisplayName)
				end
			end)
		else
			ctx.effect:FireClient(p, "noTarget")
		end
	elseif it == "shield" then
		p:SetAttribute("ShieldUntil", now() + Config.SHIELD_TIME)
		ctx.effect:FireClient(p, "shield")
	elseif it == "lightning" then
		local mine = progressOf(p)
		ctx.effect:FireAllClients("lightning", p)
		for _, o in ctx.runners() do
			if o ~= p and progressOf(o) > mine then
				ItemManager.tryHit(o, p.DisplayName, "⚡ 번개에 맞았어요!")
			end
		end
	end
end

---------------------------------------------------------------- public

function ItemManager.init(c: Ctx)
	ctx = c
	for _, box in CollectionService:GetTagged(Tags.ItemBox) do
		hookBox(box)
	end
	CollectionService:GetInstanceAddedSignal(Tags.ItemBox):Connect(hookBox)
	ctx.use.OnServerEvent:Connect(useItem)
	Players.PlayerRemoving:Connect(function(p)
		useCooldown[p] = nil
	end)
end

-- 라운드 시작/종료 시 호출
function ItemManager.setEnabled(on: boolean, list: { Player }?)
	enabled = on
	for _, p in list or {} do
		p:SetAttribute("Items", nil)
		p:SetAttribute("ShieldUntil", nil)
		p:SetAttribute("RocketUntil", nil)
	end
	for _, trap in CollectionService:GetTagged(Tags.Trap) do
		trap:Destroy()
	end
	for _, box in CollectionService:GetTagged(Tags.ItemBox) do
		if box:IsA("BasePart") then
			setBoxVisible(box, true)
		end
	end
end

return ItemManager
