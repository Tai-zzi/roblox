local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local player = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.Name = "LobbyPortalsGui"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function panel(name, size, position, anchor)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.AnchorPoint = anchor
	label.BackgroundColor3 = Color3.fromRGB(24, 27, 36)
	label.BackgroundTransparency = 0.2
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 18
	label.TextWrapped = true
	label.Visible = false
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = label
	return label
end

local toastLabel = panel("Toast", UDim2.new(0, 390, 0, 48), UDim2.new(0.5, 0, 0, 24), Vector2.new(0.5, 0))
local badge = panel("Badge", UDim2.new(0, 190, 0, 40), UDim2.new(0, 16, 1, -16), Vector2.new(0, 1))
local sound = Instance.new("Sound")
sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
sound.Parent = gui

local toastVersion = 0
local function toast(message)
	toastVersion += 1
	local version = toastVersion
	toastLabel.Text = message
	toastLabel.Visible = true
	task.delay(3, function()
		if toastVersion == version then toastLabel.Visible = false end
	end)
end

local function updateBadge()
	local mode = player:GetAttribute("QueueMode")
	badge.Visible = mode == "Solo" or mode == "Team"
	if mode == "Solo" then
		badge.Text = "🏃 개인전 대기"
	elseif mode == "Team" then
		badge.Text = "👥 다인전 대기"
	end
end
player:GetAttributeChangedSignal("QueueMode"):Connect(updateBadge)
updateBadge()

ReplicatedStorage:WaitForChild("LobbyPortalsFx").OnClientEvent:Connect(function(action, mode)
	if action == "joined" then
		if mode == "Solo" then
			toast("개인전 대기 중 · 참가 취소는 흰 발판")
		elseif mode == "Team" then
			toast("다인전 대기 중 · 친구 초대는 금색 발판")
		else
			return
		end
		sound:Play()
	elseif action == "left" then
		toast("참가를 취소했어요")
	end
end)

local lastInvite = -math.huge
local function onInviteTouched()
	local now = os.clock()
	if now - lastInvite < 3 then return end
	lastInvite = now
	local ok, allowed = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if ok and allowed then
		SocialService:PromptGameInvite(player)
	else
		toast("여기선 친구 초대를 못 해요 (게시된 게임에서 가능)")
	end
end
-- Humanoid.Touched: 로비·다인전 대기실의 InvitePad 모두, 스트리밍으로 늦게 로드돼도 동작
local function hookCharacter(character)
	local hum = character:WaitForChild("Humanoid")
	hum.Touched:Connect(function(part)
		if part.Name == "InvitePad" and part:GetAttribute("Kind") == "Invite" then onInviteTouched() end
	end)
end
player.CharacterAdded:Connect(hookCharacter)
if player.Character then task.spawn(hookCharacter, player.Character) end
