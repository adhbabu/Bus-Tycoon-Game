--!strict
-- Dünya haritasında yolların koyu kenarı (yalnız dünya sunucusunda, kamera yakınken; şehirde hiçbir şey yapmaz).
-- Sunucunun otoyol ve ana yol şeritlerinin (WorldMap/Roads: "Motorway", "Major") altına her yandan biraz taşan koyu
-- bir şerit konur: otoyol sıcak sarı-turuncu, kenarı koyu kahve-turuncu (Style.world.motorwayCase); ana yol açık, kenarı
-- gri kahve (majorCase). Uzaktan kenar bir pikselden incedir: parça harcanmasın diye yalnız kamera NEAR'dan yakınken
-- odağın çevresindeki (RADIUS) şeritlere kurulur, kamera uzaklaşınca ya da odak kayınca gereksizler kaldırılır.
-- Kenarın üst yüzü yolun altında (otoyol kenarı 0,24, ana yol kenarı 0,26; yollar 0,3 ve 0,28), ülke yazılarının üstünde.
-- Kenar yolunun bölgesini taşır ("RegionTint" etiketi, Region, BaseColor, Dim): kilitli bölgede yolla birlikte
-- soluklaşır (Controllers/RegionShade boyar).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))

local Camera = require(script.Parent.Camera)

local RoadCasing = {}

local FOLDER = "ClientRoadCasing"
local NEAR = 1300 -- kamera bundan yakınken kenar çizilir
local RADIUS = 1500 -- odağın çevresinde
local MOVE = 300 -- odak bu kadar kayınca yeniden seçilir
local LIMIT = 3000 -- en çok kenar parçası
local THICK = 0.04
local INTERVAL = 0.5
local TINT_TAG = "RegionTint" -- Controllers/RegionShade.TAG

type Kind = { case: number, top: number, color: Color3 }

local KINDS: { [string]: Kind } = {
	Motorway = { case = 0.9, top = 0.24, color = Style.world.motorwayCase },
	Major = { case = 0.6, top = 0.26, color = Style.world.majorCase },
}

local casings: { [BasePart]: Part } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil
local lastX, lastZ = math.huge, math.huge
local active = false
local dirty = true
local elapsed = 0

local function roads(): Instance?
	local city = workspace:FindFirstChild("City")
	local map = city and city:FindFirstChild("WorldMap")
	return map and map:FindFirstChild("Roads")
end

local function makeCasing(road: BasePart, kind: Kind, parent: Folder): Part
	local part = Instance.new("Part")
	part.Name = "Kenar"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = kind.color
	local size = road.Size
	part.Size = Vector3.new(size.X + kind.case * 2, THICK, size.Z + kind.case * 2)
	local position = road.Position
	part.CFrame = CFrame.new(position.X, kind.top - THICK / 2, position.Z) * road.CFrame.Rotation
	local region = road:GetAttribute("Region")
	if typeof(region) == "string" and region ~= "" then
		part:SetAttribute("Region", region)
		part:SetAttribute("BaseColor", kind.color)
		local dim = road:GetAttribute("Dim")
		if typeof(dim) == "number" then
			part:SetAttribute("Dim", dim)
		end
		CollectionService:AddTag(part, TINT_TAG)
	end
	part.Parent = parent
	return part
end

local function clearAll()
	for _, part in casings do
		part:Destroy()
	end
	table.clear(casings)
end

-- Odağın çevresindeki yolların kenarlarını kurar, ötekileri kaldırır
local function refresh(x: number, z: number)
	local parent = folder
	local source = roads()
	if not parent or not source then
		return
	end
	local wanted: { [BasePart]: Kind } = {}
	local count = 0
	for _, child in source:GetChildren() do
		if count >= LIMIT then
			break
		end
		local kind = KINDS[child.Name]
		if not kind or not child:IsA("BasePart") then
			continue
		end
		local road = child :: BasePart
		local position = road.Position
		local reach = RADIUS + road.Size.Z / 2
		local dx, dz = position.X - x, position.Z - z
		if dx * dx + dz * dz <= reach * reach then
			wanted[road] = kind
			count += 1
		end
	end
	for road, part in casings do
		if not wanted[road] or road.Parent == nil then
			part:Destroy()
			casings[road] = nil
		end
	end
	for road, kind in wanted do
		if not casings[road] then
			casings[road] = makeCasing(road, kind, parent)
		end
	end
end

local function update()
	local near = Camera.distance() < NEAR
	if not near then
		if active then
			active = false
			clearAll()
			lastX, lastZ = math.huge, math.huge
		end
		return
	end
	local x, z = Camera.focus()
	local moved = (x - lastX) ^ 2 + (z - lastZ) ^ 2 > MOVE * MOVE
	if not active or moved or dirty then
		active = true
		dirty = false
		lastX, lastZ = x, z
		refresh(x, z)
	end
end

--- Kurulu kenar sayısı (denemeler okur).
function RoadCasing.count(): number
	local count = 0
	for _ in casings do
		count += 1
	end
	return count
end

function RoadCasing.init()
	if not City.IS_WORLD then
		return
	end
	local old = workspace:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	local parent = Instance.new("Folder")
	parent.Name = FOLDER
	parent.Parent = workspace
	folder = parent
end

function RoadCasing.start()
	if not City.IS_WORLD then
		return
	end
	task.spawn(function()
		-- akışla sonradan gelen yollar da kenar alsın (yeniden seçim bir sonraki denetimde)
		for _ = 1, 40 do
			local source = roads()
			if source then
				table.insert(
					connections,
					source.ChildAdded:Connect(function()
						dirty = true
					end)
				)
				dirty = true
				return
			end
			task.wait(1)
		end
	end)
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			elapsed += dt
			if elapsed < INTERVAL then
				return
			end
			elapsed = 0
			update()
		end)
	)
end

function RoadCasing.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clearAll()
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	active = false
	dirty = true
	lastX, lastZ = math.huge, math.huge
end

return RoadCasing
