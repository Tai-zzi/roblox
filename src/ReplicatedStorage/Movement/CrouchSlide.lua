local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local M = {}

local SLIDE_THRESHOLD = 14
local SLIDE_START_SPEED = 45
local SLIDE_END_SPEED = 18
local SLIDE_DURATION = 0.75
local SLIDE_COOLDOWN = 0.6
local CROUCH_SPEED = 8
local HIP_DROP = 1.4
local CAMERA_DROP = 1.5
local HEADROOM = 3

function M.start(ctx)
	local humanoid, root, character = ctx.humanoid, ctx.root, ctx.character
	local state = ctx.state
	local held, lowered, crouched, sliding, closed = false, false, false, false, false
	local lastSlide = -math.huge
	local slideStart, slideDirection
	local savedHip, savedCamera, savedJumpHeight, savedJumpPower, savedSpeed
	local setHip, setCamera
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true

	local dustAttachment = Instance.new("Attachment")
	dustAttachment.Name = "CrouchSlideDust"
	dustAttachment.Position = Vector3.new(0, -3, 0)
	dustAttachment.Parent = root
	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Color = ColorSequence.new(Color3.fromRGB(200, 200, 200))
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1.2),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Lifetime = NumberRange.new(0.25, 0.5)
	dust.Rate = 30
	dust.Speed = NumberRange.new(1, 4)
	dust.SpreadAngle = Vector2.new(45, 45)
	dust.Enabled = false
	dust.Parent = dustAttachment

	local function lower()
		if lowered then return end
		lowered = true
		savedHip, savedCamera = humanoid.HipHeight, humanoid.CameraOffset
		savedJumpHeight, savedJumpPower = humanoid.JumpHeight, humanoid.JumpPower
		if humanoid.RigType == Enum.HumanoidRigType.R15 then
			setHip = math.max(0, savedHip - HIP_DROP)
			humanoid.HipHeight = setHip
		end
		setCamera = savedCamera + Vector3.new(0, -CAMERA_DROP, 0)
		humanoid.CameraOffset = setCamera
		humanoid.JumpHeight = 0
		humanoid.JumpPower = 0
		humanoid.Jump = false
	end

	local function stopCrouch()
		if not crouched then return end
		crouched = false
		state.crouching = false
		if humanoid.WalkSpeed == CROUCH_SPEED then
			humanoid.WalkSpeed = savedSpeed
		end
	end

	local function stand()
		stopCrouch()
		if not lowered then return end
		lowered = false
		-- HipHeight는 float32로 저장돼 == 비교가 실패함 → 오차 허용
		if setHip ~= nil and math.abs(humanoid.HipHeight - setHip) < 1e-3 then humanoid.HipHeight = savedHip end
		if humanoid.CameraOffset == setCamera then humanoid.CameraOffset = savedCamera end
		if humanoid.JumpHeight == 0 then humanoid.JumpHeight = savedJumpHeight end
		if humanoid.JumpPower == 0 then humanoid.JumpPower = savedJumpPower end
		setHip = nil
	end

	local function crouch()
		lower()
		if not crouched then
			crouched = true
			state.crouching = true
			savedSpeed = humanoid.WalkSpeed
			humanoid.WalkSpeed = CROUCH_SPEED
		end
	end

	local function blocked()
		return Workspace:Raycast(root.Position, Vector3.new(0, HEADROOM, 0), params) ~= nil
	end

	local function finishSlide()
		if not sliding then return end
		sliding = false
		state.sliding = false
		dust.Enabled = false
		if held or blocked() then crouch() else stand() end
	end

	local function action(_, inputState)
		if not ctx.enabled() then
			if held then
				held = false
				if not sliding and crouched and not blocked() then stand() end
			end
			return Enum.ContextActionResult.Pass
		end
		if inputState == Enum.UserInputState.Begin then
			if held then return Enum.ContextActionResult.Sink end
			held = true
			if humanoid.Health <= 0 or humanoid.FloorMaterial == Enum.Material.Air or state.dashing then
				return Enum.ContextActionResult.Sink
			end
			local velocity = root.AssemblyLinearVelocity
			local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
			if not crouched and horizontal.Magnitude >= SLIDE_THRESHOLD and os.clock() - lastSlide >= SLIDE_COOLDOWN then
				lastSlide = os.clock()
				slideStart = lastSlide
				slideDirection = horizontal.Unit
				sliding = true
				state.sliding = true
				lower()
				dust.Enabled = true
				root.AssemblyLinearVelocity = Vector3.new(slideDirection.X * SLIDE_START_SPEED, velocity.Y, slideDirection.Z * SLIDE_START_SPEED)
				ctx.playSound("rbxasset://sounds/swordlunge.wav", 1, 0.8)
			else
				crouch()
			end
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			held = false
			if not sliding and crouched and not blocked() then stand() end
		end
		return Enum.ContextActionResult.Sink
	end

	ctx.bindAction("CrouchSlide", action, true, Enum.KeyCode.C, Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonB)
	ctx.setButtonTitle("CrouchSlide", "앉기")
	local jumpConnection = UserInputService.JumpRequest:Connect(function()
		if sliding then
			held = false
			finishSlide()
		end
	end)
	local heartbeat = RunService.Heartbeat:Connect(function()
		if sliding then
			if humanoid.Health <= 0 or not ctx.enabled() or humanoid.Jump or humanoid:GetState() == Enum.HumanoidStateType.Jumping then
				held = false
				finishSlide()
			else
				local alpha = math.clamp((os.clock() - slideStart) / SLIDE_DURATION, 0, 1)
				local speed = SLIDE_START_SPEED + (SLIDE_END_SPEED - SLIDE_START_SPEED) * alpha
				local velocity = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = Vector3.new(slideDirection.X * speed, velocity.Y, slideDirection.Z * speed)
				if alpha >= 1 then finishSlide() end
			end
		elseif crouched and not held and not blocked() then
			stand()
		end
	end)

	return function()
		if closed then return end
		closed = true
		heartbeat:Disconnect()
		jumpConnection:Disconnect()
		sliding = false
		state.sliding = false
		stand()
		dustAttachment:Destroy()
	end
end

return M
