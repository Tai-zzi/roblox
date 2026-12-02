--[[
Lobby queue contract:
Read player:GetAttribute("QueueMode"): "Solo", "Team", or nil.
Listen to ServerStorage.LobbyQueueChanged.Event for (player, mode), including nil on leaving.
The game manager owns round starting and teleporting.
Waiting rooms: joining a portal teleports the player to workspace.Lobby.WaitingRooms.<Mode>.Arrival;
the room's ExitPad (Kind="Leave") clears QueueMode and returns them to the lobby.
While QueueMode is set, a respawned character is placed back in its waiting room,
so the game manager MUST set QueueMode = nil when it takes a player into a match.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local fx = ReplicatedStorage:FindFirstChild("LobbyPortalsFx")
if not fx then
	fx = Instance.new("RemoteEvent")
	fx.Name = "LobbyPortalsFx"
	fx.Parent = ReplicatedStorage
end
local changed = ServerStorage:FindFirstChild("LobbyQueueChanged")
if not changed then
	changed = Instance.new("BindableEvent")
	changed.Name = "LobbyQueueChanged"
	changed.Parent = ServerStorage
end

local portals = workspace:WaitForChild("Lobby"):WaitForChild("Portals")
local triggers = portals:WaitForChild("Triggers")
local labels = {}
local LOBBY_RETURN = CFrame.new(0, 4, 8)

local function room(mode)
	local rooms = workspace.Lobby:FindFirstChild("WaitingRooms")
	return rooms and rooms:FindFirstChild(mode)
end

local function sendToRoom(player, mode)
	local r = room(mode)
	local arrival = r and r:FindFirstChild("Arrival")
	local char = player.Character
	if arrival and char then
		local offset = Vector3.new(math.random(-4, 4), 0, math.random(-4, 4)) -- 여러 명이 겹치지 않게
		char:PivotTo(CFrame.new(arrival.Position + offset))
	end
end

local function sendToLobby(player)
	local char = player.Character
	if char then char:PivotTo(LOBBY_RETURN + Vector3.new(math.random(-4, 4), 0, 0)) end
end
local lastJoin = {}

local function updateCounts()
	local counts = {Solo = 0, Team = 0}
	for _, player in Players:GetPlayers() do
		local mode = player:GetAttribute("QueueMode")
		if counts[mode] then
			counts[mode] += 1
		end
	end
	for mode, label in labels do
		label.Text = "대기 " .. counts[mode] .. "명"
	end
	for mode in counts do
		local r = room(mode)
		local board = r and r:FindFirstChild("RoomCount")
		local count = board and board:FindFirstChild("Count", true)
		if count then count.Text = "대기 " .. counts[mode] .. "명" end
	end
end

for _, mode in {"Solo", "Team"} do
	task.spawn(function()
		local building = portals:WaitForChild("Building")
		local board = building:WaitForChild(mode .. "Count")
		local gui = board:WaitForChild("SurfaceGui")
		labels[mode] = gui:WaitForChild("Count")
		updateCounts()
	end)
end

local function watchPlayer(player)
	player.CharacterAdded:Connect(function(char)
		local mode = player:GetAttribute("QueueMode")
		if mode then
			char:WaitForChild("HumanoidRootPart", 10)
			task.wait()
			sendToRoom(player, mode)
		end
	end)
	player:GetAttributeChangedSignal("QueueMode"):Connect(function()
		local mode = player:GetAttribute("QueueMode")
		updateCounts()
		changed:Fire(player, mode)
		if mode == "Solo" or mode == "Team" then
			fx:FireClient(player, "joined", mode)
		elseif mode == nil then
			fx:FireClient(player, "left")
		end
	end)
end
Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerRemoving:Connect(function(player)
	lastJoin[player] = nil
	if player:GetAttribute("QueueMode") ~= nil then
		player:SetAttribute("QueueMode", nil)
	end
end)

local function connectTrigger(part)
	if not part:IsA("BasePart") then return end
	local kind = part:GetAttribute("Kind")
	if kind ~= "Join" and kind ~= "Leave" then return end
	part.Touched:Connect(function(hit)
		local character = hit:FindFirstAncestorOfClass("Model")
		local player = character and Players:GetPlayerFromCharacter(character)
		if not player then return end
		if kind == "Join" then
			local mode = part:GetAttribute("Mode")
			if mode ~= "Solo" and mode ~= "Team" then return end
			local now = os.clock()
			if lastJoin[player] and now - lastJoin[player] < 1 then return end
			lastJoin[player] = now
			player:SetAttribute("QueueMode", mode)
			sendToRoom(player, mode)
		else
			if player:GetAttribute("QueueMode") == nil then return end
			player:SetAttribute("QueueMode", nil)
			local rooms = workspace.Lobby:FindFirstChild("WaitingRooms")
			if rooms and part:IsDescendantOf(rooms) then sendToLobby(player) end
		end
	end)
end
for _, part in triggers:GetChildren() do
	connectTrigger(part)
end
triggers.ChildAdded:Connect(connectTrigger)
-- 대기실 나가기 발판 (대기실은 나중에 지어질 수 있음)
local connected = {}
local function connectRoomPart(part)
	if part:IsA("BasePart") and part:GetAttribute("Kind") == "Leave" and not connected[part] then
		connected[part] = true
		connectTrigger(part)
	end
end
task.spawn(function()
	local rooms = workspace.Lobby:WaitForChild("WaitingRooms")
	for _, d in rooms:GetDescendants() do connectRoomPart(d) end
	rooms.DescendantAdded:Connect(connectRoomPart)
end)
updateCounts()
