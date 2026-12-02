local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local zone = script.Parent
local confetti = zone:WaitForChild("Confetti source"):WaitForChild("Confetti")
local lastUse = {}
local emotes = {Dance = "dance", Wave = "wave", Cheer = "cheer", Encourage = "cheer"}
Players.PlayerRemoving:Connect(function(player) lastUse[player] = nil end)
for padName, emoteName in pairs(emotes) do
 local pad = zone:WaitForChild(padName)
 pad.Touched:Connect(function(hit)
  local character = hit:FindFirstAncestorOfClass("Model")
  local player = character and Players:GetPlayerFromCharacter(character)
  local humanoid = character and character:FindFirstChildOfClass("Humanoid")
  if not player or not humanoid or humanoid.Health <= 0 then return end
  local now = os.clock()
  if lastUse[player] and now - lastUse[player] < 2 then return end
  lastUse[player] = now
  confetti:Emit(45)
  local animate = character:FindFirstChild("Animate")
  local group = animate and animate:FindFirstChild(emoteName)
  local animation = group and (group:IsA("Animation") and group or group:FindFirstChildWhichIsA("Animation", true))
  local animator = humanoid:FindFirstChildOfClass("Animator")
  if animation and animator then
   local ok, track = pcall(function() return animator:LoadAnimation(animation) end)
   if ok and track then
    track.Looped = false
    track:Play()
    track.Stopped:Once(function() track:Destroy() end)
    return
   end
  end
  local root = character:FindFirstChild("HumanoidRootPart")
  if root then
   local sparkle = Instance.new("Sparkles")
   sparkle.SparkleColor = Color3.fromRGB(255, 190, 240)
   sparkle.Parent = root
   Debris:AddItem(sparkle, 1.5)
  end
 end)
end
