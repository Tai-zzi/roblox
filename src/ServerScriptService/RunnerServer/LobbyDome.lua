-- ServerScriptService/RunnerServer/LobbyDome
-- 라스베가스 스피어 느낌의 거대한 LED 돔 + 넓어진 광장 바닥
--   Workspace.RunnerDome 에 따로 지음 (협업자 Lobby 폴더는 건드리지 않음)
--   돔 패널은 충돌/그림자 없음(태양빛은 그대로 들어옴). 색 애니메이션과 경기 중 숨기기는 RunnerSpinFx(클라이언트)

local CollectionService = game:GetService("CollectionService")

local V = Vector3.new
local C3 = Color3.fromRGB

local Dome = {}

Dome.RADIUS = 210
Dome.FLOOR_RADIUS = 150
local AZ_SEG, EL_SEG = 40, 10

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function sph(a: number, b: number, r: number): Vector3
	return V(math.cos(a) * math.cos(b), math.sin(a), math.cos(a) * math.sin(b)) * r
end

function Dome.build()
	local old = workspace:FindFirstChild("RunnerDome")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "RunnerDome"
	local R = Dome.RADIUS

	-- LED 패널 (안쪽에서 보면 거대한 화면)
	local shell = Instance.new("Folder")
	shell.Name = "Shell"
	shell.Parent = root
	local dA = (math.pi / 2) / EL_SEG
	local dB = (2 * math.pi) / AZ_SEG
	for i = 0, EL_SEG - 2 do -- 맨 위 한 칸은 캡으로
		local a0, a1 = i * dA, (i + 1) * dA
		local am = (a0 + a1) / 2
		local seg = AZ_SEG
		for j = 0, seg - 1 do
			local bm = (j + 0.5) * dB
			local pos = sph(am, bm, R)
			local tAz = V(-math.sin(bm), 0, math.cos(bm))
			local tEl = V(-math.sin(am) * math.cos(bm), math.cos(am), -math.sin(am) * math.sin(bm))
			local w = 2 * R * math.cos(a0) * math.sin(dB / 2) * 1.02
			local h = 2 * R * math.sin(dA / 2) * 1.02
			local p = part(shell, {
				Name = "Panel",
				Size = V(w, h, 1.5),
				CFrame = CFrame.fromMatrix(pos, tAz, tEl),
				Color = Color3.fromHSV((j / seg + i * 0.03) % 1, 0.45, 0.24),
				Material = Enum.Material.SmoothPlastic,
			})
			p:SetAttribute("Az", bm)
			p:SetAttribute("El", am)
			CollectionService:AddTag(p, "RunnerDomePanel")
		end
	end
	-- 꼭대기 캡
	local capA = (EL_SEG - 1) * dA
	local capR = R * math.cos(capA) * 2.05
	local cap = part(shell, { Name = "Cap", Shape = Enum.PartType.Cylinder, Size = V(1.5, capR, capR), CFrame = CFrame.new(0, R * math.sin(capA) + 4, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(60, 58, 85), Material = Enum.Material.SmoothPlastic })
	cap:SetAttribute("Az", 0)
	cap:SetAttribute("El", math.pi / 2)
	CollectionService:AddTag(cap, "RunnerDomePanel")

	-- 갈비뼈 (어두운 프레임 선)
	local ribs = Instance.new("Folder")
	ribs.Name = "Ribs"
	ribs.Parent = root
	for j = 0, AZ_SEG - 1, 2 do
		local b = j * dB
		for i = 0, EL_SEG - 2 do
			local a0, a1 = i * dA, (i + 1) * dA
			local p0, p1 = sph(a0, b, R - 1.2), sph(a1, b, R - 1.2)
			part(ribs, { Name = "Rib", Size = V(1.2, 1.2, (p1 - p0).Magnitude + 1), CFrame = CFrame.lookAt((p0 + p1) / 2, p1), Color = C3(20, 22, 34), Material = Enum.Material.Metal })
		end
	end
	for _, i in { 1, 3, 5, 7 } do
		local a = i * dA
		for j = 0, AZ_SEG - 1 do
			local p0, p1 = sph(a, j * dB, R - 1.2), sph(a, (j + 1) * dB, R - 1.2)
			part(ribs, { Name = "Ring", Size = V(1, 1, (p1 - p0).Magnitude + 0.6), CFrame = CFrame.lookAt((p0 + p1) / 2, p1), Color = C3(20, 22, 34), Material = Enum.Material.Metal })
		end
	end
	-- 바닥 둑레 기단 (돔이 땅에 닿는 부분)
	local base = Instance.new("Folder")
	base.Name = "Base"
	base.Parent = root
	for j = 0, AZ_SEG - 1 do
		local b0, b1 = j * dB, (j + 1) * dB
		local p0, p1 = sph(0, b0, R), sph(0, b1, R)
		local mid = (p0 + p1) / 2
		part(base, { Name = "Footing", Size = V((p1 - p0).Magnitude + 0.5, 6, 4), CFrame = CFrame.lookAt(mid + V(0, 3, 0), V(0, 3, 0)), Color = C3(40, 42, 58), Material = Enum.Material.Concrete, CanCollide = true })
		part(base, { Name = "FootGlow", Size = V((p1 - p0).Magnitude + 0.5, 0.4, 4.2), CFrame = CFrame.lookAt(mid + V(0, 6.2, 0), V(0, 6.2, 0)), Color = C3(180, 145, 75), Material = Enum.Material.SmoothPlastic })
	end

	-- 넓어진 광장 바닥: 기존 광장(반지름 40) 바깥으로 대리석 링 + 네온 동심원 + 방사형 길
	local floor = Instance.new("Folder")
	floor.Name = "PlazaFloor"
	floor.Parent = root
	local FR = Dome.FLOOR_RADIUS
	part(floor, { Name = "Disc", Shape = Enum.PartType.Cylinder, Size = V(0.5, FR * 2, FR * 2), CFrame = CFrame.new(0, 0.25, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(58, 60, 84), Material = Enum.Material.Marble, CanCollide = true, CanQuery = true })
	part(floor, { Name = "Edge", Shape = Enum.PartType.Cylinder, Size = V(0.4, (R - 2) * 2, (R - 2) * 2), CFrame = CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(34, 36, 52), Material = Enum.Material.Slate, CanCollide = true, CanQuery = true })
	for _, r in { 56, 92, 128 } do
		local n = math.floor(r * 0.5)
		for k = 0, n - 1 do
			local b0, b1 = k / n * 2 * math.pi, (k + 1) / n * 2 * math.pi
			local p0, p1 = V(math.cos(b0) * r, 0.52, math.sin(b0) * r), V(math.cos(b1) * r, 0.52, math.sin(b1) * r)
			local seg = part(floor, { Name = "GlowRing", Size = V(0.7, 0.06, (p1 - p0).Magnitude + 0.1), CFrame = CFrame.lookAt((p0 + p1) / 2, p1), Color = if r == 92 then C3(190, 155, 85) else C3(85, 135, 185), Material = Enum.Material.Neon, Transparency = 0.45 })
			seg:SetAttribute("RingR", r)
		end
	end
	for k = 0, 11 do
		local b = k / 12 * 2 * math.pi + math.pi / 12
		local d = V(math.cos(b), 0, math.sin(b))
		part(floor, { Name = "Ray", Size = V(0.45, 0.05, FR - 46), CFrame = CFrame.lookAt(d * ((FR + 46) / 2) + V(0, 0.52, 0), d * FR + V(0, 0.52, 0)), Color = C3(145, 130, 190), Material = Enum.Material.Neon, Transparency = 0.58 })
	end
	-- 가로등 (바깥 링을 따라)
	for k = 0, 15 do
		local b = k / 16 * 2 * math.pi
		local pos = V(math.cos(b) * 110, 0, math.sin(b) * 110)
		local ok = true
		-- 건물(옷가게/포토존/연습장/상점) 위치 피하기
		if (pos.X > 25 and pos.X < 115 and pos.Z > -28 and pos.Z < 52) or (pos.X < -45 and pos.Z > -18 and pos.Z < 32) or (pos.Z > 50 and pos.Z < 126 and pos.X > -95 and pos.X < 110) then
			ok = false
		end
		if ok then
			part(floor, { Name = "LampPost", Shape = Enum.PartType.Cylinder, Size = V(14, 0.8, 0.8), CFrame = CFrame.new(pos + V(0, 7, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color = C3(40, 40, 55), Material = Enum.Material.Metal, CanCollide = true })
			local bulb = part(floor, { Name = "Lamp", Shape = Enum.PartType.Ball, Size = V(2.0, 2.0, 2.0), CFrame = CFrame.new(pos + V(0, 14.5, 0)), Color = C3(235, 200, 145), Material = Enum.Material.Neon, Transparency = 0.15 })
			local l = Instance.new("PointLight")
			l.Range = 24
			l.Brightness = 0.7
			l.Color = C3(235, 195, 140)
			l.Parent = bulb
		end
	end

	-- 경기 중 숨길 대상 표시
	CollectionService:AddTag(shell, "RunnerDomeHide")
	CollectionService:AddTag(ribs, "RunnerDomeHide")
	root.Parent = workspace
	return root
end

return Dome
