--!strict
-- Durak ve mekân yazıları (yalnız bu istemcide). "BusStop" etiketli her durak modeline: adı ve bekleyen yolcu
-- sayısı (0'da gizli) yazan, ekranda hep aynı boyda duran bir tabela; platformda en çok 6 minik yolcu figürü
-- (sayı = min(6, ⌈bekleyen / 8⌉)). Ad ve sayı sunucunun yazdığı StopName / Waiting niteliklerinden okunur;
-- sonradan eklenen ve kaldırılan duraklar da izlenir.
-- Kalabalık olmasın diye kamera uzaklığına göre (bant değişince, her kare değil): ~750'den uzakta yalnız
-- kalabalık durakların (ağırlık ≥ 0,8) yazısı, ~450'den yakında figürler, ~900'den yakında ünlü mekânların
-- eğik yazılı adları görünür. Figürler kare başına birkaç durak kurulur (açılışta takılma olmasın).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))

local Camera = require(script.Parent.Camera)

local Ui = script.Parent.Parent.Ui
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
	big: boolean, -- kalabalık durak: yazısı uzaktan da görünür
	queued: boolean, -- figürleri kurulmayı bekliyor
	alive: boolean,
}

type LandmarkEntry = {
	landmark: City.Landmark,
	anchor: Part,
	billboard: BillboardGui,
	placed: boolean, -- sunucunun kurduğu modelin tepesine oturtuldu mu
}

local TAG = "BusStop"
local STOPS_FOLDER = "ClientStops"
local LABELS_FOLDER = "ClientLabels"
local MAX_FIGURES = 6
local PER_FIGURE = 8 -- her figür kaç bekleyeni temsil eder
local COLUMNS = 3 -- figürler platformda 3'lü iki sıra durur
local FIGURE_BUDGET = 4 -- kare başına figürü kurulan durak
local PLATFORM_WAIT = 10
local BIG_WEIGHT = 0.8
local FAR_BAND = 750 -- kamera bundan uzaksa yalnız kalabalık durakların yazısı
local CROWD_BAND = 450 -- figürler bundan yakında
local LANDMARK_BAND = 900 -- mekân adları bundan yakında
local HYSTERESIS = 0.04 -- bant sınırında titremeyi önleyen pay
local CHECK_INTERVAL = 0.2
local LABEL_DISTANCE = 6000 -- yazılar en uzak görünümde de çizilsin
local LABEL_LIFT = 2 -- yazının durak platformundan yüksekliği (stud)
local NAME_HEIGHT = 22
local COUNT_HEIGHT = 18
local LANDMARK_HEIGHT = 8 -- model bulunamazsa mekân yazısının yüksekliği
local SETTLE_RETRY = 5
local SETTLE_TRIES = 12 -- dünya geç kurulursa (ör. Studio'da sunucuyla aynı anda açılış) bir dakika boyunca denenir

-- Mekân türü → küçük simge (City.Landmark.kind)
local KIND_ICONS: { [number]: string } = {
	[0] = "🏰",
	[1] = "🕌",
	[2] = "🏟️",
	[3] = "🏛️",
	[4] = "🗼",
	[5] = "🛍️",
	[6] = "🎓",
	[7] = "🌳",
	[8] = "⛪",
}

local stops: { [Instance]: StopEntry } = {}
local landmarks: { LandmarkEntry } = {}
local queue: { StopEntry } = {}
local connections: { RBXScriptConnection } = {}
local crowdFolder: Folder? = nil
local labelFolder: Folder? = nil
local elapsed = 0
local showAll = true -- bütün durak yazıları (yakın bant)
local showCrowd = true
local showLandmarks = true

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
		local def = City.stopById(id)
		if def then
			return def.name
		end
	end
	return model.Name
end

-- Sınırda titremesin: açıkken sınırın biraz ötesinde kapanır, kapalıyken biraz berisinde açılır
local function within(distance: number, limit: number, current: boolean): boolean
	if current then
		return distance < limit * (1 + HYSTERESIS)
	end
	return distance < limit * (1 - HYSTERESIS)
end

-- Harita yazısı: çerçevesiz, açık renk konturlu (her zeminde okunur)
local function makeLabel(name: string, font: Enum.Font, size: number, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color
	label.TextStrokeColor3 = Theme.Colors.paper
	label.TextStrokeTransparency = 0.15
	label.Text = ""
	return label
end

local function makeBillboard(name: string, adornee: BasePart, size: UDim2): BillboardGui
	local billboard = Instance.new("BillboardGui")
	billboard.Name = name
	billboard.Adornee = adornee
	billboard.Size = size -- piksel: ekranda hep aynı boy
	billboard.SizeOffset = Vector2.new(0, 0.5) -- alt kenarı tutturulduğu noktada
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.AlwaysOnTop = true -- yapılar ve ağaçlar yazıyı örtmesin
	billboard.LightInfluence = 0
	billboard.ResetOnSpawn = false
	return billboard
end

-- index. figürün yeri: platformun üstünde, yola bakan 3'lü iki sıra (platformun −Z yüzü yola dönük)
local function slotCFrame(entry: StopEntry, platform: BasePart, index: number): CFrame
	local size = platform.Size
	local column = (index - 1) % COLUMNS
	local row = (index - 1) // COLUMNS
	local spacing = math.min(size.X / COLUMNS, 1.7)
	-- tohumla küçük oynama: dizi asker gibi durmasın
	local random = Random.new(entry.seed + index)
	local x = (column - (COLUMNS - 1) / 2) * spacing + random:NextNumber(-0.12, 0.12)
	local z = (if row == 0 then -0.25 else 0.25) * size.Z + random:NextNumber(-0.08, 0.08)
	local turn = random:NextNumber(-0.4, 0.4)
	return platform.CFrame * CFrame.new(x, size.Y / 2, z) * CFrame.Angles(0, turn, 0)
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
		figure:ScaleTo(City.BUS_SCALE)
		local lift = ModelKit.pivotLift(figure)
		figure:PivotTo(slotCFrame(entry, platform, index) * CFrame.new(0, lift, 0))
		figure.Parent = folder
		table.insert(entry.figures, figure)
	end
end

-- Figürler hemen değil, sırayla kurulur (kare başına FIGURE_BUDGET durak; uzak bantta bekler)
local function enqueue(entry: StopEntry)
	if not entry.queued then
		entry.queued = true
		table.insert(queue, entry)
	end
end

local function updateSign(entry: StopEntry)
	local nameLabel, countLabel = entry.nameLabel, entry.countLabel
	if nameLabel then
		nameLabel.Text = stopNameOf(entry.model)
	end
	if countLabel then
		local waiting = waitingOf(entry.model)
		local text = tostring(waiting)
		countLabel.Text = `{Text.Icons.people} {text}`
		countLabel.Size = UDim2.fromOffset(34 + 8 * #text, COUNT_HEIGHT)
		countLabel.Visible = waiting > 0
	end
end

local function buildSign(entry: StopEntry, platform: BasePart)
	local billboard = makeBillboard("DurakYazisi", platform, UDim2.fromOffset(200, NAME_HEIGHT + COUNT_HEIGHT + 2))
	billboard.StudsOffsetWorldSpace = Vector3.new(0, LABEL_LIFT, 0)
	billboard.Enabled = showAll or entry.big

	-- ad en altta (durağın hemen üstünde); bekleyen sayısı adın üstünde küçük bir hap
	local font = if entry.big then Theme.Fonts.title else Theme.Fonts.bold
	local name = makeLabel("Ad", font, if entry.big then 17 else 14, Theme.Colors.text)
	name.AnchorPoint = Vector2.new(0, 1)
	name.Position = UDim2.fromScale(0, 1)
	name.Size = UDim2.new(1, 0, 0, NAME_HEIGHT)
	name.Parent = billboard

	local count = makeLabel("Bekleyen", Theme.Fonts.bold, 13, Theme.Colors.money)
	count.AnchorPoint = Vector2.new(0.5, 1)
	count.Position = UDim2.new(0.5, 0, 1, -NAME_HEIGHT - 2)
	count.BackgroundTransparency = 0.05
	count.BackgroundColor3 = Theme.Colors.cream
	count.TextStrokeTransparency = 1
	count.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = count
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 1.5
	stroke.Color = Theme.Colors.ink
	stroke.Parent = count
	count.Parent = billboard

	-- yalnız bu istemcide var (sunucuya yansımaz); durak silinince onunla gider
	billboard.Parent = platform
	entry.billboard = billboard
	entry.nameLabel = name
	entry.countLabel = count
end

local function onWaitingChanged(entry: StopEntry)
	updateSign(entry)
	enqueue(entry)
end

local function setup(entry: StopEntry, platform: BasePart)
	if not entry.alive or entry.platform then
		return
	end
	entry.platform = platform
	buildSign(entry, platform)
	local model = entry.model
	local waitingChanged = model:GetAttributeChangedSignal("Waiting"):Connect(function()
		onWaitingChanged(entry)
	end)
	table.insert(entry.connections, waitingChanged)
	local nameChanged = model:GetAttributeChangedSignal("StopName"):Connect(function()
		updateSign(entry)
	end)
	table.insert(entry.connections, nameChanged)
	onWaitingChanged(entry)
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
	local key: string = if typeof(id) == "string" then id else model.Name
	local seed = 0
	for i = 1, #key do
		seed += string.byte(key, i) * i
	end
	local def = City.stopById(key)
	local entry: StopEntry = {
		model = model,
		platform = nil,
		billboard = nil,
		nameLabel = nil,
		countLabel = nil,
		figures = {},
		connections = {},
		seed = seed,
		big = if def then def.weight >= BIG_WEIGHT else false,
		queued = false,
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

-- Ünlü mekânların adları: her biri için görünmez bir tutturma parçası ve eğik yazılı küçük tabela
local function buildLandmarks(parent: Folder)
	for _, landmark in City.LANDMARKS do
		local anchor = Instance.new("Part")
		anchor.Name = landmark.name
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CastShadow = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = CFrame.new(landmark.x, LANDMARK_HEIGHT, landmark.z)

		local billboard = makeBillboard("MekanYazisi", anchor, UDim2.fromOffset(240, 20))
		billboard.Enabled = showLandmarks
		local label = makeLabel("Ad", Enum.Font.SourceSansItalic, 16, Theme.Colors.textSoft)
		label.Size = UDim2.fromScale(1, 1)
		local icon = KIND_ICONS[landmark.kind]
		label.Text = if icon then `{icon} {landmark.name}` else landmark.name
		label.Parent = billboard
		billboard.Parent = anchor
		anchor.Parent = parent

		local entry: LandmarkEntry = { landmark = landmark, anchor = anchor, billboard = billboard, placed = false }
		table.insert(landmarks, entry)
	end
end

-- Yazıları sunucunun kurduğu modellerin tepesine oturtur (model veri noktasından kaydırılmış ya da yüksek
-- olabilir). Hepsi oturduysa true.
local function settleLandmarks(): boolean
	local city = workspace:FindFirstChild("City")
	local folder = if city then city:FindFirstChild("Landmarks") else nil
	if not folder then
		return false
	end
	local all = true
	for _, entry in landmarks do
		if not entry.placed then
			local model = folder:FindFirstChild(entry.landmark.name)
			if model and model:IsA("Model") then
				local box, size = model:GetBoundingBox()
				local centre = box.Position
				entry.anchor.CFrame = CFrame.new(centre.X, centre.Y + size.Y / 2 + 0.5, centre.Z)
				entry.placed = true
			else
				all = false
			end
		end
	end
	return all
end

-- Kamera uzaklığına göre neyin görüneceği; yalnız bant değişince iş yapar (force: ilk kurulum)
local function refreshBands(force: boolean)
	local distance = Camera.distance()
	local all = within(distance, FAR_BAND, showAll)
	if all ~= showAll or force then
		showAll = all
		for _, entry in stops do
			local billboard = entry.billboard
			if billboard then
				billboard.Enabled = all or entry.big
			end
		end
	end
	local crowd = within(distance, CROWD_BAND, showCrowd)
	if crowd ~= showCrowd or force then
		showCrowd = crowd
		local folder = crowdFolder
		if folder then
			folder.Parent = if crowd then workspace else nil
		end
	end
	local marks = within(distance, LANDMARK_BAND, showLandmarks)
	if marks ~= showLandmarks or force then
		showLandmarks = marks
		for _, entry in landmarks do
			entry.billboard.Enabled = marks
		end
	end
end

local function onHeartbeat(dt: number)
	elapsed += dt
	if elapsed >= CHECK_INTERVAL then
		elapsed = 0
		refreshBands(false)
	end
	if showCrowd then
		for _ = 1, math.min(#queue, FIGURE_BUDGET) do
			local entry = table.remove(queue)
			if entry then
				entry.queued = false
				syncFigures(entry)
			end
		end
	end
end

function StopVisuals.init()
	for _, name in { STOPS_FOLDER, LABELS_FOLDER } do
		local existing = workspace:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end
	local crowd = Instance.new("Folder")
	crowd.Name = STOPS_FOLDER
	crowd.Parent = workspace
	crowdFolder = crowd
	local labels = Instance.new("Folder")
	labels.Name = LABELS_FOLDER
	labels.Parent = workspace
	labelFolder = labels
end

-- Dünya geç geldiyse yazılar aralıklarla yeniden oturtulur: hepsi oturunca, deneme bitince ya da yıkılınca durur
local function settleLater(triesLeft: number)
	task.delay(SETTLE_RETRY, function()
		if labelFolder and not settleLandmarks() and triesLeft > 1 then
			settleLater(triesLeft - 1)
		end
	end)
end

function StopVisuals.start()
	local labels = labelFolder
	if labels then
		buildLandmarks(labels)
		if not settleLandmarks() then
			settleLater(SETTLE_TRIES)
		end
	end
	table.insert(connections, CollectionService:GetInstanceAddedSignal(TAG):Connect(attach))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(TAG):Connect(detach))
	for _, instance in CollectionService:GetTagged(TAG) do
		attach(instance)
	end
	refreshBands(true)
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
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
	table.clear(queue)
	table.clear(landmarks)
	local crowd = crowdFolder
	if crowd then
		crowd:Destroy()
	end
	crowdFolder = nil
	local labels = labelFolder
	if labels then
		labels:Destroy()
	end
	labelFolder = nil
end

return StopVisuals
