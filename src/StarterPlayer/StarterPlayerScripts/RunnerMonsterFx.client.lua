-- StarterPlayer/StarterPlayerScripts/RunnerMonsterFx
-- 클라이언트 60fps 몬스터 관절 애니메이션(Motor6D.Transform) + 공격 전조(차징 글로우/하이라이트) 연출
-- 서버는 Root 이동/스킬 판정만 담당, 날갯짓·촉수·꼬리·프로펠러·팔 움직임은 클라이언트에서 부드럽게 계산

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local cam = workspace.CurrentCamera

type JointEntry = {
	motor: Motor6D,
	part: BasePart,
	kind: string,
	speed: number,
	amp: number,
	phase: number,
	scale: number,
	model: Model?,
}

local joints: { [Motor6D]: JointEntry } = {}

local function addJoint(inst: Instance)
	if not inst:IsA("Motor6D") then
		return
	end
	local p = inst.Part1 or inst.Parent
	if not (p and p:IsA("BasePart")) then
		return
	end
	joints[inst] = {
		motor = inst,
		part = p,
		kind = inst:GetAttribute("AnimKind") or "float",
		speed = inst:GetAttribute("AnimSpeed") or 3.2,
		amp = inst:GetAttribute("AnimAmp") or 0.35,
		phase = inst:GetAttribute("AnimPhase") or 0,
		scale = inst:GetAttribute("AnimScale") or 1,
		model = inst:FindFirstAncestorOfClass("Model"),
	}
end

for _, inst in CollectionService:GetTagged("MonsterAnimJoint") do
	addJoint(inst)
end
CollectionService:GetInstanceAddedSignal("MonsterAnimJoint"):Connect(addJoint)
CollectionService:GetInstanceRemovedSignal("MonsterAnimJoint"):Connect(function(inst)
	if inst:IsA("Motor6D") then
		joints[inst] = nil
	end
end)

-- 몬스터 공격 전조 연출 (AttackAt 속성이 갱신되면 발광 하이라이트 + 머즐 플래시)
local hookedMonsters: { [Model]: RBXScriptConnection } = {}
local function playChargeTelegraph(model: Model)
	if not model.Parent then
		return
	end
	local col = model:GetAttribute("AttackColor") or model:GetAttribute("AccentColor") or Color3.fromRGB(255, 120, 60)
	local dur = model:GetAttribute("AttackDur") or 0.55

	local old = model:FindFirstChild("AttackChargeHL")
	if old then
		old:Destroy()
	end
	local hl = Instance.new("Highlight")
	hl.Name = "AttackChargeHL"
	hl.FillColor = col
	hl.OutlineColor = Color3.new(1, 1, 1)
	hl.FillTransparency = 0.82
	hl.OutlineTransparency = 0.1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = model
	TweenService:Create(hl, TweenInfo.new(dur * 0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		FillTransparency = 0.45,
		OutlineTransparency = 0,
	}):Play()
	task.delay(dur * 0.6, function()
		if hl.Parent then
			TweenService:Create(hl, TweenInfo.new(dur * 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				FillTransparency = 1,
				OutlineTransparency = 1,
			}):Play()
		end
	end)
	Debris:AddItem(hl, dur + 0.15)

	local root = model.PrimaryPart
	local muzzle = root and root:FindFirstChild("Muzzle")
	local cl = muzzle and muzzle:FindFirstChild("ChargeLight")
	if cl and cl:IsA("PointLight") then
		cl.Color = col
		cl.Brightness = 4.5
		TweenService:Create(cl, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	end
end

local function hookMonster(inst: Instance)
	if not inst:IsA("Model") or hookedMonsters[inst] then
		return
	end
	hookedMonsters[inst] = inst:GetAttributeChangedSignal("AttackAt"):Connect(function()
		playChargeTelegraph(inst)
	end)
end

for _, tag in { "RunnerMonster", "RunnerBoss", "RunnerChaser" } do
	for _, m in CollectionService:GetTagged(tag) do
		hookMonster(m)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(hookMonster)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(m)
		if m:IsA("Model") and hookedMonsters[m] then
			hookedMonsters[m]:Disconnect()
			hookedMonsters[m] = nil
		end
	end)
end

-- 60fps 관절 Transform 루프
RunService.RenderStepped:Connect(function()
	if next(joints) == nil then
		return
	end
	local t = workspace:GetServerTimeNow()
	local camPos = cam.CFrame.Position
	for motor, e in joints do
		if not motor.Parent or not e.part.Parent then
			joints[motor] = nil
			continue
		end
		if (e.part.Position - camPos).Magnitude > 360 then
			continue
		end
		-- 공격 중이면 애니메이션 속도가 일시적으로 1.7배 빨라져 생동감 증가
		local atkAt = e.model and e.model:GetAttribute("AttackAt")
		local boost = if atkAt and (t - atkAt) >= 0 and (t - atkAt) < 1.1 then 1.65 else 1
		local w = t * e.speed * boost + e.phase
		local s = e.scale
		local k = e.kind
		local cf: CFrame
		if k == "wingL" then
			cf = CFrame.Angles(0, 0, math.sin(w) * e.amp)
		elseif k == "wingR" then
			cf = CFrame.Angles(0, 0, -math.sin(w) * e.amp)
		elseif k == "tentacle" then
			cf = CFrame.new(math.cos(w) * e.amp * 0.45 * s, math.sin(w * 1.2) * e.amp * 0.7 * s, math.sin(w) * e.amp * 0.45 * s)
				* CFrame.Angles(math.sin(w) * 0.18, 0, math.cos(w) * 0.18)
		elseif k == "rotor" then
			cf = CFrame.Angles(0, (t * e.speed + e.phase) % (math.pi * 2), 0)
		elseif k == "tail" then
			cf = CFrame.new(math.sin(w) * e.amp * 0.55 * s, math.cos(w * 0.8) * e.amp * 0.25 * s, 0)
				* CFrame.Angles(0, math.sin(w) * e.amp * 0.4, 0)
		elseif k == "snake" then
			cf = CFrame.new(math.sin(w) * e.amp * 0.65 * s, math.cos(w * 0.7) * e.amp * 0.2 * s, 0)
		elseif k == "armL" then
			cf = CFrame.Angles(math.sin(w) * e.amp, 0, math.cos(w) * e.amp * 0.35)
		elseif k == "armR" then
			cf = CFrame.Angles(-math.sin(w) * e.amp, 0, -math.cos(w) * e.amp * 0.35)
		elseif k == "float" then
			cf = CFrame.new(math.cos(w * 0.7) * e.amp * 0.3 * s, math.sin(w) * e.amp * 0.7 * s, math.sin(w * 0.7) * e.amp * 0.3 * s)
				* CFrame.Angles(math.sin(w * 0.5) * 0.25, (t * 0.9 + e.phase) % (math.pi * 2), 0)
		elseif k == "spinY" then
			cf = CFrame.Angles(0, (t * e.speed + e.phase) % (math.pi * 2), 0)
		elseif k == "balloon" then
			cf = CFrame.new(math.sin(w) * e.amp * 0.8 * s, math.cos(w * 1.3) * e.amp * 0.5 * s, 0)
				* CFrame.Angles(0, 0, math.sin(w) * 0.14)
		elseif k == "jaw" then
			cf = CFrame.new(0, 0, -math.abs(math.sin(w)) * e.amp * 0.7 * s) * CFrame.Angles(math.abs(math.sin(w)) * 0.18, 0, 0)
		elseif k == "antenna" then
			cf = CFrame.Angles(math.sin(w) * e.amp, 0, math.cos(w * 0.8) * e.amp)
		else
			cf = CFrame.new(0, math.sin(w) * e.amp * 0.5 * s, 0)
		end
		motor.Transform = cf
	end
end)
