-- StarterPlayer/StarterPlayerScripts/RunnerBGM
-- 맵 테마별 배경음악 자동 전환 + 부드러운 크로스페이드 + 속도/보스 추격 반응형 템포 + HUD 음소거/볼륨 버튼
-- 각 트랙은 Config.MapBGM 에서 관리 (필요 시 ID 만 바꾸면 즉시 교체)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("RunnerShared")
local Config = require(Shared:WaitForChild("Config"))
local GameState = Shared:WaitForChild("GameState")
local States, RunStates = Config.States, Config.RunStates

local BGM_TABLE = Config.MapBGM or {}
local BASE_VOL = Config.BGM_VOLUME or 0.45

-- 볼륨 단계: 1(100%) → 2(50%) → 3(OFF)
local VOL_LEVELS = { 1.0, 0.45, 0.0 }
local VOL_ICONS = { "🔊", "🔉", "🔇" }
local volIdx = 1

local bgmGroup = SoundService:FindFirstChild("RunnerBGMGroup") :: SoundGroup?
if not bgmGroup then
	bgmGroup = Instance.new("SoundGroup")
	bgmGroup.Name = "RunnerBGMGroup"
	bgmGroup.Volume = 1
	bgmGroup.Parent = SoundService
end

local container = Instance.new("Folder")
container.Name = "RunnerBGMTracks"
container.Parent = script

local tracks: { [string]: Sound } = {}
for key, info in BGM_TABLE do
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = info.id
	s.Looped = true
	s.Volume = 0
	s.SoundGroup = bgmGroup
	s.Parent = container
	tracks[key] = s
end

-- 간단한 좌상단 BGM 컨트롤 칩 (클릭: 100% → 45% → 음소거)
local gui = Instance.new("ScreenGui")
gui.Name = "RunnerBGMUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 15
gui.Parent = player:WaitForChild("PlayerGui")

local btn = Instance.new("TextButton")
btn.Name = "BGMToggle"
btn.AnchorPoint = Vector2.new(0, 0)
btn.Position = UDim2.new(0, 16, 0, 134)
btn.Size = UDim2.fromOffset(186, 30)
btn.BackgroundColor3 = Color3.fromRGB(24, 20, 30)
btn.BackgroundTransparency = 0.28
btn.BorderSizePixel = 0
btn.Font = Enum.Font.GothamMedium
btn.TextSize = 13
btn.TextColor3 = Color3.fromRGB(255, 245, 225)
btn.TextXAlignment = Enum.TextXAlignment.Left
btn.TextTruncate = Enum.TextTruncate.AtEnd
btn.Text = "  🔊 BGM 준비 중..."
btn.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = btn

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 200, 70)
stroke.Thickness = 1.5
stroke.Transparency = 0.45
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Parent = btn

local currentKey: string? = nil
local currentSound: Sound? = nil
local activeTweens: { [Sound]: Tween } = {}

local function targetVolume(key: string): number
	local info = BGM_TABLE[key]
	local trackVol = if info and info.volume then info.volume else BASE_VOL
	return trackVol * VOL_LEVELS[volIdx]
end

local function updateLabel()
	local info = currentKey and BGM_TABLE[currentKey]
	local name = if info then info.title else "대기"
	local icon = VOL_ICONS[volIdx]
	btn.Text = string.format("  %s %s", icon, if volIdx == 3 then (name .. " (OFF)") else name)
	stroke.Transparency = if volIdx == 3 then 0.8 else 0.4
end

local function fadeSound(s: Sound, goalVol: number, dur: number, stopAfter: boolean)
	if activeTweens[s] then
		activeTweens[s]:Cancel()
		activeTweens[s] = nil
	end
	local tw = TweenService:Create(s, TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Volume = goalVol })
	activeTweens[s] = tw
	tw.Completed:Once(function(state)
		if activeTweens[s] == tw then
			activeTweens[s] = nil
		end
		if stopAfter and state == Enum.PlaybackState.Completed and s.Volume <= 0.01 then
			s:Stop()
		end
	end)
	tw:Play()
end

local function resolveKey(): string
	local state = GameState:GetAttribute("State") or States.Lobby
	local rs = player:GetAttribute("RunState") or RunStates.Lobby
	if state == States.Results and rs ~= RunStates.Lobby then
		return if tracks.results then "results" else "lobby"
	end
	if rs ~= RunStates.Lobby and (state == States.Dropping or state == States.Running) then
		local theme = GameState:GetAttribute("MapTheme") or ""
		if tracks[theme] then
			return theme
		end
	end
	return "lobby"
end

local function switchTrack(force: boolean?)
	local nextKey = resolveKey()
	if nextKey == currentKey and not force then
		return
	end
	local prev = currentSound
	currentKey = nextKey
	local nextSound = tracks[nextKey]
	currentSound = nextSound
	updateLabel()

	if prev and prev ~= nextSound then
		fadeSound(prev, 0, 0.9, true)
	end
	if nextSound then
		if not nextSound.IsPlaying then
			nextSound.Volume = 0
			nextSound.PlaybackSpeed = 1
			nextSound:Play()
		end
		fadeSound(nextSound, targetVolume(nextKey), 1.0, false)
	end
end

btn.Activated:Connect(function()
	volIdx = (volIdx % #VOL_LEVELS) + 1
	updateLabel()
	if currentSound and currentKey then
		fadeSound(currentSound, targetVolume(currentKey), 0.25, false)
	end
end)

player:GetAttributeChangedSignal("RunState"):Connect(function()
	switchTrack(false)
end)
GameState:GetAttributeChangedSignal("State"):Connect(function()
	switchTrack(false)
end)
GameState:GetAttributeChangedSignal("MapTheme"):Connect(function()
	switchTrack(false)
end)

switchTrack(true)

-- 속도(부스트) 및 도전 모드 보스 접근에 따라 자연스럽게 템포(PlaybackSpeed) 미세 상승
local curPitch = 1.0
RunService.Heartbeat:Connect(function(dt)
	local s = currentSound
	if not (s and s.IsPlaying) then
		return
	end
	local rs = player:GetAttribute("RunState")
	local targetPitch = 1.0
	if rs == RunStates.Running then
		local fx = player:GetAttribute("SpeedFX") or 0
		targetPitch += fx * 0.07 -- 부스트/고속 주행 시 최대 +7%
		local chaserD = GameState:GetAttribute("ChaserD")
		if chaserD and chaserD >= 0 then
			local fin = GameState:GetAttribute("FinishDistance") or 1
			local myD = (player:GetAttribute("Progress") or 0) / 100 * fin
			local danger = math.clamp(1 - (myD - chaserD - 15) / 70, 0, 1)
			targetPitch += danger * 0.09 -- 보스가 가까워질수록 긴박하게
		end
	end
	curPitch += (targetPitch - curPitch) * (1 - math.exp(-dt * 3))
	s.PlaybackSpeed = curPitch
end)
