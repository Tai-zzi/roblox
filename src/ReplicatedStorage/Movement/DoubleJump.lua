local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local MAX_AIR_JUMPS = 1
local AIR_JUMP_VELOCITY = 50
local MIN_AIRBORNE_TIME = 0.12
local REQUEST_DEBOUNCE = 0.2

local M = {}

function M.start(ctx)
	local humanoid = ctx.humanoid
	local root = ctx.root
	local state = ctx.state
	local airborneSince = nil
	local lastRequest = -math.huge
	local attachments = {}

	local function isAirborne(humanoidState)
		return humanoidState == Enum.HumanoidStateType.Jumping
			or humanoidState == Enum.HumanoidStateType.Freefall
	end

	if isAirborne(humanoid:GetState()) then
		airborneSince = os.clock()
	end

	local stateConnection = humanoid.StateChanged:Connect(function(oldState, newState)
		if isAirborne(newState) then
			if not isAirborne(oldState) or not airborneSince then
				airborneSince = os.clock()
			end
		else
			airborneSince = nil
		end

		if newState == Enum.HumanoidStateType.Landed
			or newState == Enum.HumanoidStateType.Running
			or newState == Enum.HumanoidStateType.RunningNoPhysics
			or newState == Enum.HumanoidStateType.Swimming
			or newState == Enum.HumanoidStateType.Climbing then
			state.airJumpsUsed = 0
		end
	end)

	local jumpConnection = UserInputService.JumpRequest:Connect(function()
		local now = os.clock()
		if now - lastRequest < REQUEST_DEBOUNCE then
			return
		end
		lastRequest = now

		if not isAirborne(humanoid:GetState())
			or not airborneSince
			or now - airborneSince <= MIN_AIRBORNE_TIME
			or not ctx.enabled()
			or state.sliding
			or state.airJumpsUsed >= MAX_AIR_JUMPS then
			return
		end

		state.airJumpsUsed += 1
		local velocity = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, AIR_JUMP_VELOCITY, velocity.Z)

		local attachment = Instance.new("Attachment")
		attachment.Position = Vector3.new(0, -humanoid.HipHeight - root.Size.Y / 2, 0)
		attachment.Parent = root
		table.insert(attachments, attachment)

		local puff = Instance.new("ParticleEmitter")
		puff.Texture = "rbxasset://textures/particles/smoke_main.dds"
		puff.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 220, 255))
		puff.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(1, 1.1),
		})
		puff.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		puff.Lifetime = NumberRange.new(0.25, 0.4)
		puff.Speed = NumberRange.new(3, 6)
		puff.SpreadAngle = Vector2.new(180, 180)
		puff.Rate = 0
		puff.Parent = attachment
		puff:Emit(15)
		Debris:AddItem(attachment, 1)
		ctx.playSound("rbxasset://sounds/action_jump.mp3", 1, 1.3)
	end)

	return function()
		jumpConnection:Disconnect()
		stateConnection:Disconnect()
		for _, attachment in attachments do
			attachment:Destroy()
		end
	end
end

return M