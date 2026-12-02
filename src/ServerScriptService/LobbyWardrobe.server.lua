-- 꾸미기 룸: workspace.Lobby.Wardrobe.Stations 의 발판(Kind/Value 속성)을 밟으면 외형 적용.
-- 선택은 플레이어 속성(W_Hat, W_Shirt, W_Pants, W_Trail)에 저장 → 리스폰해도 유지.
-- DataStore "WardrobeV1"에 영구 저장 (나갈 때·서버 종료 시). Studio 테스트는 게임 설정 > 보안 > Studio API 접근 허용 필요.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SS = game:GetService("ServerStorage")

local stations = workspace:WaitForChild("Lobby"):WaitForChild("Wardrobe"):WaitForChild("Stations")
local HATS = SS:WaitForChild("WardrobeHats")

local TORSO = {"UpperTorso", "LowerTorso", "Torso", "LeftUpperArm", "RightUpperArm"}
local LEGS = {"LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg", "Left Leg", "Right Leg"}
local original = {} -- [player] = HumanoidDescription (리셋용)

---------------- 영구 저장 ----------------
local DataStoreService = game:GetService("DataStoreService")
local okStore, store = pcall(function() return DataStoreService:GetDataStore("WardrobeV1") end)
if not okStore then warn("[Wardrobe] DataStore 사용 불가:", store); store = nil end
local SAVE_KEYS = {"W_Hat", "W_Shirt", "W_Pants", "W_Trail", "W_Back", "W_Aura"}
local loaded = {} -- [player] = true 이면 불러오기 성공 → 저장 허용 (실패 시 저장 안 해서 기존 기록 보호)

-- DataStore는 Color3/ColorSequence를 못 담아서 표/숫자로 변환
local function encode(v)
	if typeof(v) == "Color3" then return {c = {v.R, v.G, v.B}} end
	if typeof(v) == "ColorSequence" then
		local k = {}
		for _, p in v.Keypoints do table.insert(k, {p.Time, p.Value.R, p.Value.G, p.Value.B}) end
		return {s = k}
	end
	return v
end
local function decode(v)
	if type(v) ~= "table" then return v end
	if v.c then return Color3.new(v.c[1], v.c[2], v.c[3]) end
	if v.s then
		local k = {}
		for _, p in v.s do table.insert(k, ColorSequenceKeypoint.new(p[1], Color3.new(p[2], p[3], p[4]))) end
		return ColorSequence.new(k)
	end
end

local function save(plr)
	if not (store and loaded[plr]) then return end
	local data = {}
	for _, k in SAVE_KEYS do data[k] = encode(plr:GetAttribute(k)) end
	local ok, err = pcall(function() store:SetAsync(tostring(plr.UserId), data) end)
	if not ok then warn("[Wardrobe] 저장 실패:", plr.Name, err) end
end

local function paint(char, names, color, clothingClass)
	local cloth = char:FindFirstChildOfClass(clothingClass)
	if cloth then cloth.Color3 = color end -- 옷 텍스처 색조
	for _, n in names do
		local p = char:FindFirstChild(n)
		if p then p.Color = color end
	end
end

local function setTrail(char, seq)
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local old = root:FindFirstChild("WardrobeTrail")
	if old then old.Attachment0:Destroy(); old.Attachment1:Destroy(); old:Destroy() end
	if not seq then return end
	local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.8, 0); a0.Parent = root
	local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.8, 0); a1.Parent = root
	local t = Instance.new("Trail")
	t.Name = "WardrobeTrail"; t.Attachment0 = a0; t.Attachment1 = a1
	t.Color = seq; t.Lifetime = 0.5; t.LightEmission = 0.8
	t.Transparency = NumberSequence.new(0.1, 1)
	t.Parent = root
end

local function setHat(char, name)
	for _, a in char:GetChildren() do
		if a:IsA("Accessory") and a:GetAttribute("Wardrobe") and not a:GetAttribute("WardrobeBack") then a:Destroy() end
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local tpl = name and HATS:FindFirstChild(name)
	if hum and tpl then
		local acc = tpl:Clone()
		acc:SetAttribute("Wardrobe", true)
		hum:AddAccessory(acc)
	end
end

local function setBack(char, name)
	for _, a in char:GetChildren() do
		if a:IsA("Accessory") and a:GetAttribute("WardrobeBack") then a:Destroy() end
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local tpl = name and HATS:FindFirstChild(name)
	if hum and tpl and tpl:GetAttribute("WardrobeBack") then
		local acc = tpl:Clone()
		acc:SetAttribute("WardrobeBack", true)
		hum:AddAccessory(acc)
	end
end

local function setAura(char, name)
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local old = root:FindFirstChild("WardrobeAura")
	if old then old:Destroy() end
	local colors = {
		["반짝이"] = Color3.fromRGB(255, 235, 160),
		["하트"] = Color3.fromRGB(255, 160, 200),
		["눈송이"] = Color3.fromRGB(185, 225, 255),
	}
	local color = colors[name]
	if not color then return end
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "WardrobeAura"; pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(color); pe.Rate = 6; pe.Lifetime = NumberRange.new(0.8, 1.3)
	pe.Speed = NumberRange.new(0.4, 1); pe.SpreadAngle = Vector2.new(180, 180)
	pe.Size = NumberSequence.new(0.3, 0); pe.Transparency = NumberSequence.new(0.25, 1)
	pe.LightEmission = 0.7; pe.Parent = root
end

local function applyAll(plr)
	local char = plr.Character
	if not char then return end
	setHat(char, plr:GetAttribute("W_Hat"))
	setBack(char, plr:GetAttribute("W_Back"))
	setAura(char, plr:GetAttribute("W_Aura"))
	local shirt, pants = plr:GetAttribute("W_Shirt"), plr:GetAttribute("W_Pants")
	if shirt then paint(char, TORSO, shirt, "Shirt") end
	if pants then paint(char, LEGS, pants, "Pants") end
	setTrail(char, plr:GetAttribute("W_Trail"))
end

local function celebrate(char)
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Rate = 60; pe.Lifetime = NumberRange.new(0.5, 0.9); pe.Speed = NumberRange.new(4, 8)
	pe.SpreadAngle = Vector2.new(180, 180); pe.Size = NumberSequence.new(0.6, 0); pe.LightEmission = 1
	pe.Parent = root
	local snd = Instance.new("Sound")
	snd.SoundId = "rbxasset://sounds/electronicpingshort.wav"; snd.Volume = 0.5; snd.PlaybackSpeed = 1.3
	snd.Parent = root
	snd:Play()
	task.delay(0.35, function() pe.Enabled = false end)
	task.delay(1.5, function() pe:Destroy(); snd:Destroy() end)
end

local ATTR = {Hat = "W_Hat", Shirt = "W_Shirt", Pants = "W_Pants", Trail = "W_Trail", Back = "W_Back", Aura = "W_Aura"}
local lastTouch = {} -- [player] = {pad, clock}

local function onPad(pad, plr)
	local kind = pad:GetAttribute("Kind")
	local value = pad:GetAttribute("Value")
	if kind == "Reset" then
		for _, a in ATTR do plr:SetAttribute(a, nil) end
		local char, hum = plr.Character, plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
		if hum and original[plr] then hum:ApplyDescription(original[plr]) end
		if char then setHat(char, nil); setBack(char, nil); setAura(char, nil); setTrail(char, nil) end
	else
		local attr = ATTR[kind]
		if not attr or plr:GetAttribute(attr) == value then return end
		plr:SetAttribute(attr, value)
		applyAll(plr)
	end
	if plr.Character then celebrate(plr.Character) end
end

for _, pad in stations:GetChildren() do
	if pad:IsA("BasePart") and pad:GetAttribute("Kind") then
		pad.Touched:Connect(function(hit)
			local char = hit:FindFirstAncestorOfClass("Model")
			local plr = char and Players:GetPlayerFromCharacter(char)
			if not plr then return end
			local last = lastTouch[plr]
			if last and last[1] == pad and os.clock() - last[2] < 1 then return end -- 같은 발판 연타 방지
			lastTouch[plr] = {pad, os.clock()}
			onPad(pad, plr)
		end)
	end
end

-- 전시용 모자 천천히 회전
local displays = {}
for _, m in stations:GetChildren() do
	if m:IsA("Model") and m:GetAttribute("Spin") then table.insert(displays, {m, m:GetPivot()}) end
end
local t = 0
RunService.Heartbeat:Connect(function(dt)
	t += dt
	for i, d in displays do
		d[1]:PivotTo(d[2] * CFrame.new(0, math.sin(t * 2 + i) * 0.2, 0) * CFrame.Angles(0, t * 1.2, 0))
	end
end)

local function load(plr)
	if not store then return end
	local ok, data = pcall(function() return store:GetAsync(tostring(plr.UserId)) end)
	if not ok then warn("[Wardrobe] 불러오기 실패:", plr.Name, data); return end
	if data then
		for _, k in SAVE_KEYS do
			-- 불러오는 동안 이미 새로 고른 게 있으면 그걸 유지
			if plr:GetAttribute(k) == nil and data[k] ~= nil then plr:SetAttribute(k, decode(data[k])) end
		end
		applyAll(plr)
	end
	loaded[plr] = true
end

local function onCharacter(plr, char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and not original[plr] then original[plr] = hum:GetAppliedDescription() end
	applyAll(plr)
end
local function onPlayer(plr)
	task.spawn(load, plr)
	plr.CharacterAppearanceLoaded:Connect(function(char) onCharacter(plr, char) end)
	if plr.Character then task.spawn(onCharacter, plr, plr.Character) end
end
Players.PlayerAdded:Connect(onPlayer)
for _, p in Players:GetPlayers() do onPlayer(p) end
Players.PlayerRemoving:Connect(function(plr)
	save(plr)
	loaded[plr] = nil
	original[plr] = nil
	lastTouch[plr] = nil
end)

game:BindToClose(function()
	for _, plr in Players:GetPlayers() do task.spawn(save, plr) end
	task.wait(3)
end)
