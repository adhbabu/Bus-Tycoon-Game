--!strict
-- Durak görselleri: "BusStop" etiketli her durak modeline "{n} yolcu bekliyor" tabelası ve platformda en çok
-- 8 yolcu figürü (sayı = min(8, ⌈bekleyen / 6⌉)). Sayıyı sunucu "Waiting" özniteliğine yazar; biz yalnız çizeriz.
-- Sonradan eklenen / kaldırılan duraklar da izlenir.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityLayout = require(Shared:WaitForChild("CityLayout"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local ModelKit = require(Ui.ModelKit)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local StopVisuals = {}

type StopEntry = {
	model: Model,
	platform: BasePart?,
	billboard: BillboardGui?,
	nameLabel: TextLabel?,
	countLabel: TextLabel?,
	figures: { Model },
	connections: { RBXScriptConnection },
	seed: number,
	alive: boolean,
}

local TAG = "BusStop"
local MAX_FIGURES = 8
local PER_FIGURE = 6 -- her figür kaç bekleyeni temsil eder
local PLATFORM_WAIT = 10
local SIGN_HEIGHT = 11
local SIGN_DISTANCE = 260

local stops: { [Instance]: StopEntry } = {}
local connections: { RBXScriptConnection } = {}
local crowdFolder: Folder? = nil

local function waitingOf(model: Model): number
	local value = model:GetAttribute("Waiting")
	if typeof(value) ~= "number" or value ~= value then
		return 0
	end
	return math.max(math.floor(value), 0)
end

local function stopNameOf(model: Model): string
	local name = model:GetAttribute("StopName")
	if typeof(name) == "string" and name ~= "" then
		return name
	end
	local id = model:GetAttribute("StopId")
	if typeof(id) == "string" then
		local def = CityLayout.stopById(id)
		if def then
			return def.name
		end
	end
	return model.Name
end

-- Figürlerin bakacağı yön: durağın yol üstündeki noktası (yoksa platformun önü)
local function facingOf(model: Model, platform: BasePart): Vector3
	local id = model:GetAttribute("StopId")
	if typeof(id) == "string" then
		local def = CityLayout.stopById(id)
		if def then
			local x, z = CityLayout.stopPoint(def)
			local offset = Vector3.new(x - platform.Position.X, 0, z - platform.Position.Z)
			if offset.Magnitude > 0.1 then
				return offset.Unit
			end
		end
	end
	local look = platform.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
end

-- index. figürün yeri: platform üstünde, yola paralel 4'lü iki sıra
local function slotCFrame(entry: StopEntry, platform: BasePart, index: number): CFrame
	local facing = facingOf(entry.model, platform)
	local lateral = facing:Cross(Vector3.yAxis)
	local cf, size = platform.CFrame, platform.Size
	-- platformun yatay yarı uzunlukları (dönmüş olabilir)
	local halfLateral = math.abs(cf.RightVector:Dot(lateral)) * size.X / 2
		+ math.abs(cf.LookVector:Dot(lateral)) * size.Z / 2
	local halfDepth = math.abs(cf.RightVector:Dot(facing)) * size.X / 2 + math.abs(cf.LookVector:Dot(facing)) * size.Z / 2
	local spacing = math.clamp((halfLateral * 2 - 1.5) / 4, 1.2, 3.2)
	local column = (index - 1) % 4
	local row = (index - 1) // 4
	local depth = (if row == 0 then 0.45 else -0.45) * math.max(halfDepth - 0.8, 0)
	-- tohumla küçük oynama: dizi asker gibi durmasın
	local random = Random.new(entry.seed + index)
	local jitterX = random:NextNumber(-0.25, 0.25)
	local jitterZ = random:NextNumber(-0.2, 0.2)
	local top = cf.Position + cf.UpVector * (size.Y / 2)
	local position = top + lateral * ((column - 1.5) * spacing + jitterX) + facing * (depth + jitterZ)
	local turn = random:NextNumber(-0.35, 0.35)
	local look = CFrame.fromAxisAngle(Vector3.yAxis, turn):VectorToWorldSpace(facing)
	return CFrame.lookAt(position, position + look)
end

local function syncFigures(entry: StopEntry)
	local platform = entry.platform
	local folder = crowdFolder
	if not platform or not folder or not entry.alive then
		return
	end
	local wanted = math.min(MAX_FIGURES, math.ceil(waitingOf(entry.model) / PER_FIGURE))
	while #entry.figures > wanted do
		local figure = table.remove(entry.figures)
		if figure then
			figure:Destroy()
		end
	end
	while #entry.figures < wanted do
		local index = #entry.figures + 1
		local figure = ModelKit.passenger(entry.seed * 13 + index)
		local lift = ModelKit.pivotLift(figure)
		figure:PivotTo(slotCFrame(entry, platform, index) * CFrame.new(0, lift, 0))
		figure.Parent = folder
		table.insert(entry.figures, figure)
	end
end

local function updateSign(entry: StopEntry)
	local nameLabel, countLabel = entry.nameLabel, entry.countLabel
	if nameLabel then
		nameLabel.Text = stopNameOf(entry.model)
	end
	if countLabel then
		local waiting = waitingOf(entry.model)
		countLabel.Text = if waiting > 0 then Text.fill(Text.Stops.waiting, { n = waiting }) else Text.Stops.empty
	end
end

local function buildSign(entry: StopEntry, platform: BasePart)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "DurakTabelasi"
	billboard.Adornee = platform
	billboard.Size = UDim2.fromOffset(176, 50)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, SIGN_HEIGHT, 0)
	billboard.MaxDistance = SIGN_DISTANCE
	billboard.LightInfluence = 0

	local card = Components.card("Kart")
	card.Size = UDim2.fromScale(1, 1)
	local name = Components.label("", Theme.Fonts.title, 17, Theme.Colors.text)
	name.TextXAlignment = Enum.TextXAlignment.Center
	name.Position = UDim2.fromOffset(6, 3)
	name.Size = UDim2.new(1, -12, 0, 22)
	name.Parent = card
	local count = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.money)
	count.TextXAlignment = Enum.TextXAlignment.Center
	count.Position = UDim2.fromOffset(6, 25)
	count.Size = UDim2.new(1, -12, 0, 20)
	count.Parent = card
	card.Parent = billboard

	-- yalnız bu istemcide var (sunucuya yansımaz); durak silinince onunla gider
	billboard.Parent = platform
	entry.billboard = billboard
	entry.nameLabel = name
	entry.countLabel = count
end

local function setup(entry: StopEntry, platform: BasePart)
	if not entry.alive or entry.platform then
		return
	end
	entry.platform = platform
	buildSign(entry, platform)
	local model = entry.model
	table.insert(
		entry.connections,
		model:GetAttributeChangedSignal("Waiting"):Connect(function()
			updateSign(entry)
			syncFigures(entry)
		end)
	)
	table.insert(
		entry.connections,
		model:GetAttributeChangedSignal("StopName"):Connect(function()
			updateSign(entry)
		end)
	)
	updateSign(entry)
	syncFigures(entry)
end

local function findPlatform(model: Model): BasePart?
	local primary = model.PrimaryPart
	if primary then
		return primary
	end
	local child = model:FindFirstChild("Platform", true)
	if child and child:IsA("BasePart") then
		return child
	end
	return nil
end

local function attach(instance: Instance)
	if not instance:IsA("Model") or stops[instance] then
		return
	end
	local model = instance :: Model
	local id = model:GetAttribute("StopId")
	local key = if typeof(id) == "string" then id else model.Name
	local seed = 0
	for i = 1, #key do
		seed += string.byte(key, i) * i
	end
	local entry: StopEntry = {
		model = model,
		platform = nil,
		billboard = nil,
		nameLabel = nil,
		countLabel = nil,
		figures = {},
		connections = {},
		seed = seed,
		alive = true,
	}
	stops[instance] = entry

	local platform = findPlatform(model)
	if platform then
		setup(entry, platform)
	else
		-- platform henüz gelmediyse kısa süre bekle (ayrı iş parçacığında)
		task.spawn(function()
			local found = model:WaitForChild("Platform", PLATFORM_WAIT)
			if found and found:IsA("BasePart") then
				setup(entry, found)
			end
		end)
	end
end

local function detach(instance: Instance)
	local entry = stops[instance]
	if not entry then
		return
	end
	stops[instance] = nil
	entry.alive = false
	for _, connection in entry.connections do
		connection:Disconnect()
	end
	table.clear(entry.connections)
	for _, figure in entry.figures do
		figure:Destroy()
	end
	table.clear(entry.figures)
	local billboard = entry.billboard
	if billboard then
		billboard:Destroy()
	end
end

function StopVisuals.init()
	local existing = workspace:FindFirstChild("ClientStops")
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClientStops"
	folder.Parent = workspace
	crowdFolder = folder
end

function StopVisuals.start()
	table.insert(connections, CollectionService:GetInstanceAddedSignal(TAG):Connect(attach))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(TAG):Connect(detach))
	for _, instance in CollectionService:GetTagged(TAG) do
		attach(instance)
	end
end

function StopVisuals.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local tracked: { Instance } = {}
	for instance in stops do
		table.insert(tracked, instance)
	end
	for _, instance in tracked do
		detach(instance)
	end
	local folder = crowdFolder
	if folder then
		folder:Destroy()
	end
	crowdFolder = nil
end

return StopVisuals
