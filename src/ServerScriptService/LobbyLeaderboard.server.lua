-- Lobby leaderboard integration contract:
-- From a server script, fire ServerStorage.ReportRaceTime:Fire(player, seconds).
-- player must be a Player and seconds must satisfy 0 < seconds < 3600.
-- Times are stored as integer milliseconds; only a faster time replaces a record.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ServerStorage = game:GetService("ServerStorage")
local report = ServerStorage:FindFirstChild("ReportRaceTime")
if not report then
 report = Instance.new("BindableEvent")
 report.Name = "ReportRaceTime"
 report.Parent = ServerStorage
end
local rows = workspace:WaitForChild("Lobby"):WaitForChild("Leaderboard"):WaitForChild("Display"):WaitForChild("LeaderboardGui"):WaitForChild("Rows")
local names = {}
local store
local storeOk = pcall(function() store = DataStoreService:GetOrderedDataStore("SkyDashBestTimes") end)
local function clearRows(message)
 for i = 1, 10 do
  rows["Row"..i].Text = i == 1 and message or string.format("%02d    —", i)
 end
end
local function resolveName(userId)
 if names[userId] then return names[userId] end
 local ok, name = pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
 if ok then names[userId] = name; return name end
 return "User "..tostring(userId)
end
local function refresh()
 if not storeOk then clearRows("기록을 불러올 수 없어요"); return end
 local ok, page = pcall(function() return store:GetSortedAsync(true, 10):GetCurrentPage() end)
 if not ok then clearRows("기록을 불러올 수 없어요"); return end
 for i=1,10 do
  local entry=page[i]
  local userId=entry and tonumber(entry.key)
  if userId and type(entry.value)=="number" then
   local ms=entry.value
   local minutes=math.floor(ms/60000)
   local seconds=math.floor(ms/1000)%60
   local hundredths=math.floor(ms/10)%100
   rows["Row"..i].Text=string.format("%02d    %s    %d:%02d.%02d",i,resolveName(userId),minutes,seconds,hundredths)
  else
   rows["Row"..i].Text=string.format("%02d    —",i)
  end
 end
end
if report:IsA("BindableEvent") then
 report.Event:Connect(function(player, seconds)
  if typeof(player)~="Instance" or not player:IsA("Player") or type(seconds)~="number" or seconds~=seconds or seconds<=0 or seconds>=3600 or not storeOk then return end
  local milliseconds=math.max(1, math.floor(seconds*1000+0.5))
  pcall(function()
   store:UpdateAsync(tostring(player.UserId), function(old)
    if type(old)=="number" then return math.min(old,milliseconds) end
    return milliseconds
   end)
  end)
 end)
end
while true do
 refresh()
 task.wait(60)
end
