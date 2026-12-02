local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local DASH_SPEED = 70
local DASH_DURATION = 0.22
local DASH_COOLDOWN = 1.2
local FOV_KICK = 10
local FOV_RETURN_TIME = 0.3
local TRAIL_LIFETIME = 0.15
local SOUND_ID = "rbxasset://sounds/Rocket whoosh 01.wav"
local SOUND_VOLUME = 1
local SOUND_PITCH = 1.6

local M = {}

function M.start(ctx)
	local humanoid, root, state = ctx.humanoid, ctx.root, ctx.state
	local lastDash = -math.huge
	local airDashUsed = false
	local alive = true
	local dashConnection
	local trail, attachment0, attachment1
	local fovTween, fovCamera, originalFov

	local function clearTrail()
		if trail then trail:Destroy(); trail = nil end
		if attachment0 then attachment0:Destroy(); attachment0 = nil end
		if attachment1 then attachment1:Destroy(); attachment1 = nil end
	end

	local function stopDash()
		if dashConnection then dashConnection:Disconnect(); dashConnection = nil end
		state.dashing = false
		clearTrail()
	end

	local function restoreFov()
		if fovTween then fovTween:Cancel(); fovTween = nil end
		if fovCamera and originalFov then
			fovCamera.FieldOfView = originalFov
		end
		fovCamera, originalFov = nil, nil
	end

	local stateConnection = humanoid.StateChanged:Connect(function(_, newState)
		if newState == Enum.HumanoidStateType.Landed or newState == Enum.HumanoidStateType.Running then
			airDashUsed = false
		end
	end)

	ctx.bindAction("Dash", function(_, inputState)
		if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
		if not alive or not ctx.enabled() or state.dashing or state.sliding or humanoid.Health <= 0
			or not root.Parent or os.clock() - lastDash < DASH_COOLDOWN then
			return Enum.ContextActionResult.Pass
		end
		local airborne = humanoid.FloorMaterial == Enum.Material.Air
		if airborne and airDashUsed then return Enum.ContextActionResult.Pass end

		local direction = humanoid.MoveDirection
		direction = Vector3.new(direction.X, 0, direction.Z)
		if direction.Magnitude < 0.01 then
			local look = root.CFrame.LookVector
			direction = Vector3.new(look.X, 0, look.Z)
		end
		if direction.Magnitude < 0.01 then return Enum.ContextActionResult.Pass end
		direction = direction.Unit

		lastDash = os.clock()
		if airborne then airDashUsed = true end
		state.dashing = true

		attachment0 = Instance.new("Attachment")
		attachment0.Position = Vector3.new(0, 1, 0)
		attachment0.Parent = root
		attachment1 = Instance.new("Attachment")
		attachment1.Position = Vector3.new(0, -1, 0)
		attachment1.Parent = root
		trail = Instance.new("Trail")
		trail.Attachment0, trail.Attachment1 = attachment0, attachment1
		trail.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(135, 206, 235))
		trail.Lifetime = TRAIL_LIFETIME
		trail.Parent = root

		restoreFov()
		fovCamera = workspace.CurrentCamera
		if fovCamera then
			originalFov = fovCamera.FieldOfView
			fovCamera.FieldOfView = originalFov + FOV_KICK
			local camera, base = fovCamera, originalFov
			local tween = TweenService:Create(camera, TweenInfo.new(FOV_RETURN_TIME), {FieldOfView = base})
			fovTween = tween
			tween.Completed:Once(function(playbackState)
				if playbackState == Enum.PlaybackState.Completed and fovTween == tween then
					camera.FieldOfView = base
					fovTween, fovCamera, originalFov = nil, nil, nil
				end
			end)
			tween:Play()
		end
		ctx.playSound(SOUND_ID, SOUND_VOLUME, SOUND_PITCH)

		local started = os.clock()
		local function applyVelocity()
			local velocity = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(direction.X * DASH_SPEED, velocity.Y, direction.Z * DASH_SPEED)
		end
		applyVelocity()
		dashConnection = RunService.Heartbeat:Connect(function()
			if not alive or not root.Parent or humanoid.Health <= 0 or os.clock() - started >= DASH_DURATION then
				stopDash()
				return
			end
			applyVelocity()
		end)
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL1)
	ctx.setButtonTitle("Dash", "대쉬")

	return function()
		alive = false
		stateConnection:Disconnect()
		stopDash()
		restoreFov()
	end
end

return M
