local folder=script.Parent
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local start=folder:WaitForChild("StartPad")
local catcher=folder:WaitForChild("FallCatcher")
local finish=folder:WaitForChild("Finish")
local moving=folder:WaitForChild("MovingPlatform")
local bar=folder:WaitForChild("SpinningBar")
local emitter=finish:WaitForChild("Celebration")
local moveBase=moving.CFrame
local barBase=bar.CFrame
local elapsed=0
RunService.Heartbeat:Connect(function(dt)
 elapsed+=dt
 moving.CFrame=moveBase*CFrame.new(0,0,2*math.sin(elapsed*0.65))
 bar.CFrame=barBase*CFrame.Angles(0,elapsed*0.8,0)
end)
local busy={}
local function playerFromHit(hit)
 local model=hit:FindFirstAncestorOfClass("Model")
 if not model then return end
 local player=Players:GetPlayerFromCharacter(model)
 local humanoid=model:FindFirstChildOfClass("Humanoid")
 local root=model:FindFirstChild("HumanoidRootPart")
 if player and humanoid and humanoid.Health>0 and root then return player,model end
end
local function sendBack(character)
 if character.Parent then character:PivotTo(start.CFrame*CFrame.new(0,4,0)) end
end
catcher.Touched:Connect(function(hit)
 local player,character=playerFromHit(hit)
 if not player or busy[player] then return end
 busy[player]=true; sendBack(character)
 task.delay(1,function() busy[player]=nil end)
end)
finish.Touched:Connect(function(hit)
 local player,character=playerFromHit(hit)
 if not player or busy[player] then return end
 busy[player]=true
 emitter:Emit(45)
 task.delay(2,function()
  if player.Character==character then sendBack(character) end
  task.delay(1,function() busy[player]=nil end)
 end)
end)
Players.PlayerRemoving:Connect(function(player) busy[player]=nil end)
