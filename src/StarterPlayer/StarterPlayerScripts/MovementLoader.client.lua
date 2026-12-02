-- 이동 기능 로더: ReplicatedStorage.Movement 안의 모든 ModuleScript(Dash, DoubleJump, CrouchSlide …)를
-- 캐릭터가 생길 때마다 start(ctx) 하고, 죽거나 리스폰하면 cleanup 한다.
-- 끄기: 서버에서 player:SetAttribute("MovementDisabled", true) (예: 다른 이동 시스템을 쓰는 경기 중)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CAS = game:GetService("ContextActionService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local folder = RS:WaitForChild("Movement")

local modules = {}
local function loadModule(m)
	if not m:IsA("ModuleScript") or modules[m] then return end
	local ok, mod = pcall(require, m)
	if ok and type(mod) == "table" and type(mod.start) == "function" then
		modules[m] = mod
	else
		warn("[Movement] 모듈 로드 실패:", m.Name, mod)
	end
end
for _, m in folder:GetChildren() do loadModule(m) end

local active = {} -- 현재 캐릭터의 cleanup 함수들
local bound = {}  -- 현재 캐릭터에서 바인딩한 액션 이름들

local function cleanupAll()
	for _, fn in active do pcall(fn) end
	table.clear(active)
	for name in bound do CAS:UnbindAction(name) end
	table.clear(bound)
end

local function makeCtx(char, hum, root, state)
	return {
		player = player, character = char, humanoid = hum, root = root, state = state,
		bindAction = function(name, handler, touch, ...)
			bound[name] = true
			CAS:BindAction(name, handler, touch, ...)
		end,
		setButtonTitle = function(name, text) CAS:SetTitle(name, text) end,
		enabled = function()
			return player:GetAttribute("MovementDisabled") ~= true and hum.Health > 0
		end,
		playSound = function(id, volume, pitch)
			local snd = Instance.new("Sound")
			snd.SoundId = id; snd.Volume = volume or 0.5; snd.PlaybackSpeed = pitch or 1
			snd.Parent = root
			snd:Play()
			snd.Ended:Once(function() snd:Destroy() end)
			task.delay(5, function() if snd.Parent then snd:Destroy() end end)
		end,
	}
end

local function startModule(m, ctx)
	local ok, cleanup = pcall(m.start, ctx)
	if ok and type(cleanup) == "function" then
		table.insert(active, cleanup)
	elseif not ok then
		warn("[Movement] start 실패:", cleanup)
	end
end

local current -- {char, ctx}
local function onCharacter(char)
	cleanupAll()
	local hum = char:WaitForChild("Humanoid")
	local root = char:WaitForChild("HumanoidRootPart")
	local state = {dashing = false, sliding = false, crouching = false, airJumpsUsed = 0}
	local ctx = makeCtx(char, hum, root, state)
	current = {char = char, ctx = ctx}
	for _, mod in modules do startModule(mod, ctx) end
	hum.Died:Once(function()
		if current and current.char == char then cleanupAll() end
	end)
end

-- 모듈이 나중에 추가돼도(Studio 편집 중) 현재 캐릭터에 바로 적용
folder.ChildAdded:Connect(function(m)
	loadModule(m)
	if modules[m] and current and current.char.Parent then startModule(modules[m], current.ctx) end
end)

player.CharacterAdded:Connect(onCharacter)
if player.Character then task.spawn(onCharacter, player.Character) end
