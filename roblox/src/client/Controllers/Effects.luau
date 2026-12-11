--!strict
-- Kazanç efektleri (yalnız bu istemcide; düzeyi oyuncunun "Efektler" ayarı: SoundController.effects, kuralları
-- Util/Fx). Earned gelince seferin bittiği yerde:
--   * Parlayan "+$76" yazısı: UIScale 0 → 1,2 → 1 ile "pıt" diye belirir (Back), yükselir ve silinir (1,6 sn).
--     Kademesi oyuncunun son kazançlarının ortalamasına göre (Fx.tier): beyaz (hattın renginde neon kontur), altın
--     (altın geçişli, büyük) ya da gökkuşağı (renkleri dönen, en büyük). Aynı duraktaki kazançlar 0,45 sn içinde tek
--     yazıda toplanır (yazı yeniden "pıt" der); aynı anda en çok 8 yazı (az: 4), fazlası atlanır (para yine sayılır).
--   * Durakta küçük bir altın madeni para kıvılcımı (8 para dışa saçılıp söner; az: 4).
--   * Ara sıra (en çok 0,6 sn'de bir; az: 1,2 sn) 3–5 madeni para otobüsün ekrandaki yerinden saçılıp sol üstteki para
--     hapına uçar (Components.moneyTarget); varınca hap vurulur (Components.moneyLanded → Hud.pop). Tutar hapta
--     NumberValue ile sayarak artar (Hud).
-- Başkalarının kazancı: küçük, soluk, kademesiz ve kıvılcımsız; yalnız kameranın baktığı yere yakınsa ve harita çok
-- uzaktan görülmüyorsa. "Kapalı" düzeyde yalnız sade, parlamayan "+$" yazısı kalır (eskisi gibi; bilgi olarak).
-- Yazılar ekranda hep aynı boydadır (piksel ölçülü BillboardGui); yükselme kameraya göre yukarıdır ve kamera
-- uzaklığıyla ölçeklenir. Her şey havuzdan gelir (yazı, kıvılcım, uçan para); kare başına Lua işi yok (hepsi tween).
-- Garaj binası bir üst seviyeye büyüyünce (yalnız sahibinin ekranında): garajın üstünde yükselip silinen büyük
-- "<bina> açıldı!" yazısı ve yerde yayılıp kaybolan iki altın halka (2,6 sn; fanfarı SoundController, konfetiyi
-- Celebrate çalar).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Fx = require(Shared:WaitForChild("Util"):WaitForChild("Fx"))
local Net = require(Shared:WaitForChild("Net"))
local Palette = require(Shared:WaitForChild("Models"):WaitForChild("Palette"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local SoundController = require(script.Parent.SoundController)
local Store = require(script.Parent.Store)
local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local Effects = {}

type Floater = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	gradient: UIGradient,
	scale: UIScale,
	busy: boolean,
	token: number,
}

type Burst = {
	part: Part,
	billboard: BillboardGui,
	coins: { Frame },
	busy: boolean,
	token: number,
}

type Coin = {
	frame: Frame,
	busy: boolean,
	token: number,
}

local FOLDER_NAME = "ClientEffects"
local SCREEN_NAME = "EfektEkrani"
local POOL_LIMIT = 10 -- yazı havuzu (Fx bütçesinin en büyüğü 8 + başkalarının payı, Fx.otherPopups en çok 2)
local LIFETIME = Fx.POPUP_LIFE
local FADE_TIME = 0.7 -- ömrün sonundaki silinme
local FADE_DELAY = LIFETIME - FADE_TIME
local BASE_Y = City.ROAD_Y + 1.2 -- şeritlerin ve durak simgelerinin üstü
local LIFT_RATIO = 0.009 -- başlangıç kayması (kameraya göre yukarı) = kamera uzaklığı × bu
local LIFT_MIN = 1
local RISE_RATIO = 0.022 -- yükselme = kamera uzaklığı × bu (ekranda hep aynı yol, ~%5 ekran boyu)
local RISE_MIN = 2
local LABEL_DISTANCE = 20000 -- en uzak görünümde de çizilsin
local OTHER_ZOOM = 1760 -- kamera bundan uzaksa başkalarının kazancı gösterilmez
local OTHER_RATIO = 0.4 -- başkalarının kazancı: bakılan noktaya kamera uzaklığı × bu kadar yakınsa (≈ ekran)
local OTHER_MIN = 330
local OWN_WIDTH = 220 -- yazının eni (piksel); boyu kademeden (Fx.tierSize)
local OTHER_SIZE = UDim2.fromOffset(84, 18)
local OTHER_FADE = 0.35 -- başkalarının yazısı bu kadar saydam başlar (soluk ama gece zemininde okunur)
local UNKNOWN_COLOR = Style.map.glow -- açık lavanta: başkalarının yazısı, hattı bulunamayan kendi yazısı
local WHITE = Color3.fromRGB(255, 255, 255)
local DARK_STROKE = Color3.fromHex("#0B1022")
local GOLD_STROKE = Color3.fromHex("#6A3F00")
local RAINBOW_STROKE = Color3.fromHex("#1A0E3A")
local GOLD_TEXT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF6C4")),
	ColorSequenceKeypoint.new(0.55, Color3.fromHex("#FFD54A")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#FFA81F")),
})
local POP_IN = TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POP_SETTLE = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP_PEAK = 1.2
local RISE_INFO = TweenInfo.new(LIFETIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local FADE_INFO = TweenInfo.new(FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, FADE_DELAY)
local RAINBOW_INFO = TweenInfo.new(LIFETIME, Enum.EasingStyle.Linear)

-- Durak kıvılcımı (madeni paralar dışa saçılır)
local BURST_POOL = 4
local BURST_SIZE = 150 -- piksel
local BURST_TIME = 0.75
local COIN_PIXELS = 11
local BURST_OUT = TweenInfo.new(BURST_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local BURST_FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, BURST_TIME - 0.35)

-- Para hapına uçan madeni paralar (ekran)
local FLIGHT_POOL = 15 -- en çok 3 sefer × 5 para
local FLIGHT_COIN = 24 -- piksel
local SCATTER_TIME = 0.22
local FLY_TIME = 0.5
local FLY_STAGGER = 0.06
local SCATTER_INFO = TweenInfo.new(SCATTER_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FLY_INFO = TweenInfo.new(FLY_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local COIN_FILL = Color3.fromHex("#FFC531")
local COIN_EDGE = Color3.fromHex("#A86A00")

-- Garaj kutlaması
type Celebration = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	rings: { Part },
	token: number,
}

local PARTY_TIME = 2.6
local PARTY_FADE = 0.9
local PARTY_SIZE = UDim2.fromOffset(300, 46)
local PARTY_HEIGHT = 14 -- yazının garajın üstündeki yüksekliği (en büyük binanın üstü)
local RING_TIME = 1.3
local RING_SIZES = { 14, 6 } -- halkaların başlangıç çapı (stud); ikisi de RING_END'e yayılır
local RING_END = 78 -- arsadan biraz geniş
local RING_GAP = 0.3 -- ikinci halkanın gecikmesi (sn)
local RING_Y = City.ROAD_Y + 0.6
local RING_UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindirin ekseni dik: yere yatık disk
local PARTY_RISE_INFO = TweenInfo.new(PARTY_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local PARTY_FADE_INFO =
	TweenInfo.new(PARTY_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, PARTY_TIME - PARTY_FADE)

local pool: { Floater } = {}
local bursts: { Burst } = {}
local coins: { Coin } = {}
local slots: { Fx.Slot } = {} -- kendi kazançlarının yazıları
local otherSlots: { Fx.Slot } = {} -- başka oyuncularınki (ayrı, küçük sınır)
local floaterOf: { [Fx.Slot]: Floater } = {}
local connections: { RBXScriptConnection } = {}
local folder: Folder? = nil
local screen: ScreenGui? = nil
local counter = 0
local average = 0 -- kendi kazançlarının ortalaması (kademe)
local flightGate = Fx.gate()
local celebration: Celebration? = nil
local storeConnection: { disconnect: () -> () }? = nil
local lastLevel: number? = nil
local lastGarage = 0
local random = Random.new()

local function invisiblePart(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Parent = parent
	return part
end

local function create(parent: Folder): Floater
	local part = invisiblePart("KazancYazisi", parent)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yazi"
	billboard.Adornee = part
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.Size = UDim2.fromOffset(OWN_WIDTH, Fx.tierSize(1)) -- piksel: ekranda hep aynı boy
	billboard.Enabled = false

	local label = Instance.new("TextLabel")
	label.Name = "Tutar"
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Theme.Fonts.number
	label.TextScaled = true
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = DARK_STROKE
	stroke.Thickness = 2.5
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = label
	local gradient = Instance.new("UIGradient")
	gradient.Enabled = false
	gradient.Rotation = 90
	gradient.Parent = label
	local scale = Instance.new("UIScale")
	scale.Parent = label
	label.Parent = billboard
	billboard.Parent = part
	return {
		part = part,
		billboard = billboard,
		label = label,
		stroke = stroke,
		gradient = gradient,
		scale = scale,
		busy = false,
		token = 0,
	}
end

local function acquire(): Floater?
	for _, floater in pool do
		if not floater.busy then
			return floater
		end
	end
	local parent = folder
	if not parent or #pool >= POOL_LIMIT then
		return nil -- çok kalabalık: bu yazıyı atla
	end
	local floater = create(parent)
	table.insert(pool, floater)
	return floater
end

-- Kendi aracının hattının rengi (araç anahtarı "<UserId>:<busId>"); bilinmiyorsa açık mürekkep
local function colorOf(key: string): Color3
	local state = Store.get()
	local busId = string.match(key, ":(.+)$")
	if not state or not busId then
		return UNKNOWN_COLOR
	end
	for _, bus in state.buses do
		if bus.id == busId then
			local line = bus.line
			if line and line ~= "" then
				return Style.lineColorFor(line)
			end
			break
		end
	end
	return UNKNOWN_COLOR
end

-- Yazının görünüşü: kademe (1 beyaz, 2 altın, 3 gökkuşağı), sahibi ve düzey
local function paint(floater: Floater, amount: number, tier: number, own: boolean, color: Color3, plain: boolean)
	local billboard, label, stroke, gradient = floater.billboard, floater.label, floater.stroke, floater.gradient
	label.Text = `+{Format.compact(amount)}`
	label.Font = Theme.numberFont(label.Text)
	gradient.Enabled = false
	gradient.Rotation = 90
	if not own then
		billboard.Size = OTHER_SIZE
		label.TextColor3 = UNKNOWN_COLOR
		stroke.Color = DARK_STROKE
		stroke.Thickness = 1.5
		return
	end
	if plain then
		-- "Kapalı": eskisi gibi sade yazı (hattın renginde, ince koyu kontur)
		billboard.Size = UDim2.fromOffset(120, 26)
		label.TextColor3 = color
		stroke.Color = DARK_STROKE
		stroke.Thickness = 2
		return
	end
	billboard.Size = UDim2.fromOffset(OWN_WIDTH, Fx.tierSize(tier))
	label.TextColor3 = WHITE
	if tier >= 3 then
		gradient.Color = Theme.RAINBOW
		gradient.Rotation = 0
		gradient.Enabled = true
		stroke.Color = RAINBOW_STROKE
		stroke.Thickness = 3.5
	elseif tier == 2 then
		gradient.Color = GOLD_TEXT
		gradient.Enabled = true
		stroke.Color = GOLD_STROKE
		stroke.Thickness = 3
	else
		-- beyaz yazı, hattın renginde neon kontur (koyulaştırılmış: yazı okunur kalır)
		stroke.Color = color:Lerp(DARK_STROKE, 0.35)
		stroke.Thickness = 3
	end
end

-- Yazıyı (yeniden) oynatır: "pıt" (0 → 1,2 → 1), yükselme, silinme; gökkuşağı döner
local function play(floater: Floater, own: boolean, plain: boolean, tier: number)
	counter += 1
	local token = counter
	floater.busy = true
	floater.token = token
	local distance = Camera.distance()
	local lift = math.max(distance * LIFT_RATIO, LIFT_MIN)
	local rise = math.max(distance * RISE_RATIO, RISE_MIN)
	local billboard, label, stroke, scale = floater.billboard, floater.label, floater.stroke, floater.scale
	local start = if own then 0 else OTHER_FADE
	billboard.StudsOffset = Vector3.new(0, lift, 0)
	label.TextTransparency = start
	stroke.Transparency = start
	billboard.Enabled = true

	if own and not plain then
		scale.Scale = 0
		local grow = TweenService:Create(scale, POP_IN, { Scale = POP_PEAK })
		grow:Play()
		task.delay(POP_IN.Time, function()
			if floater.token == token then
				TweenService:Create(scale, POP_SETTLE, { Scale = 1 }):Play()
			end
		end)
		if tier >= 3 then
			TweenService:Create(floater.gradient, RAINBOW_INFO, { Rotation = 360 }):Play()
		end
	else
		scale.Scale = 1
	end
	-- yükselme kameraya göre yukarı (StudsOffset): dik bakışta da ekranda yükselir
	TweenService:Create(billboard, RISE_INFO, { StudsOffset = Vector3.new(0, lift + rise, 0) }):Play()
	TweenService:Create(label, FADE_INFO, { TextTransparency = 1 }):Play()
	TweenService:Create(stroke, FADE_INFO, { Transparency = 1 }):Play()
	task.delay(LIFETIME, function()
		if floater.token == token then
			floater.billboard.Enabled = false
			floater.busy = false
			for slot, owner in floaterOf do
				if owner == floater then
					floaterOf[slot] = nil
				end
			end
		end
	end)
end

-- ---------------------------------------------------------------- durak kıvılcımı

local function createBurst(parent: Folder): Burst
	local part = invisiblePart("Kivilcim", parent)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Paralar"
	billboard.Adornee = part
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.Size = UDim2.fromOffset(BURST_SIZE, BURST_SIZE)
	billboard.Enabled = false
	local list: { Frame } = {}
	for index = 1, Fx.BUDGETS.full.sparkles do
		local coin = Instance.new("Frame")
		coin.Name = `Para{index}`
		coin.AnchorPoint = Vector2.new(0.5, 0.5)
		coin.Position = UDim2.fromScale(0.5, 0.5)
		coin.Size = UDim2.fromOffset(COIN_PIXELS, COIN_PIXELS)
		coin.BackgroundColor3 = if index % 4 == 0 then WHITE else COIN_FILL
		coin.BorderSizePixel = 0
		coin.Visible = false
		Components.corner(coin, UDim.new(1, 0))
		local edge = Instance.new("UIStroke")
		edge.Color = COIN_EDGE
		edge.Thickness = 1.5
		edge.Parent = coin
		coin.Parent = billboard
		table.insert(list, coin)
	end
	billboard.Parent = part
	return { part = part, billboard = billboard, coins = list, busy = false, token = 0 }
end

local function sparkle(x: number, z: number, count: number)
	local parent = folder
	if not parent or count <= 0 then
		return
	end
	local burst: Burst? = nil
	for _, candidate in bursts do
		if not candidate.busy then
			burst = candidate
			break
		end
	end
	if not burst and #bursts < BURST_POOL then
		local created = createBurst(parent)
		table.insert(bursts, created)
		burst = created
	end
	if not burst then
		return
	end
	local active = burst
	counter += 1
	local token = counter
	active.busy = true
	active.token = token
	active.part.CFrame = CFrame.new(x, BASE_Y, z)
	active.billboard.Enabled = true
	local step = math.pi * 2 / count
	for index, coin in active.coins do
		if index > count then
			coin.Visible = false
			continue
		end
		local angle = step * index + random:NextNumber(-0.3, 0.3)
		local reach = random:NextNumber(0.28, 0.46) -- billboard boyunun oranı
		coin.Position = UDim2.fromScale(0.5, 0.5)
		coin.Size = UDim2.fromOffset(COIN_PIXELS, COIN_PIXELS)
		coin.BackgroundTransparency = 0
		coin.Visible = true
		local goal = UDim2.fromScale(0.5 + math.cos(angle) * reach, 0.5 + math.sin(angle) * reach - 0.08)
		TweenService:Create(coin, BURST_OUT, { Position = goal, Size = UDim2.fromOffset(5, 5) }):Play()
		TweenService:Create(coin, BURST_FADE, { BackgroundTransparency = 1 }):Play()
	end
	task.delay(BURST_TIME, function()
		if active.token == token then
			active.billboard.Enabled = false
			active.busy = false
		end
	end)
end

-- ---------------------------------------------------------------- para hapına uçan paralar

local function createCoin(parent: ScreenGui, index: number): Coin
	local frame = Instance.new("Frame")
	frame.Name = "UcanPara"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = UDim2.fromOffset(FLIGHT_COIN, FLIGHT_COIN)
	frame.BackgroundColor3 = COIN_FILL
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = 2
	frame.LayoutOrder = index
	Components.corner(frame, UDim.new(1, 0))
	local edge = Instance.new("UIStroke")
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Color = COIN_EDGE
	edge.Thickness = 2
	edge.Parent = frame
	Components.gloss(frame)
	local symbol = Instance.new("TextLabel")
	symbol.Name = "Simge"
	symbol.BackgroundTransparency = 1
	symbol.Size = UDim2.fromScale(1, 1)
	symbol.Text = "$"
	symbol.Font = Theme.Fonts.number
	symbol.TextSize = 15
	symbol.TextColor3 = COIN_EDGE
	symbol.ZIndex = 3
	symbol.Parent = frame
	frame.Parent = parent
	return { frame = frame, busy = false, token = 0 }
end

local function freeCoin(): Coin?
	for _, coin in coins do
		if not coin.busy then
			return coin
		end
	end
	local parent = screen
	if not parent or #coins >= FLIGHT_POOL then
		return nil
	end
	local coin = createCoin(parent, #coins + 1)
	table.insert(coins, coin)
	return coin
end

-- Otobüsün ekrandaki yerinden para hapına `count` madeni para
local function fly(x: number, z: number, count: number, amount: number)
	local camera = workspace.CurrentCamera
	local target = Components.moneyTarget()
	if not camera or not target or count <= 0 then
		return
	end
	local point, visible = camera:WorldToViewportPoint(Vector3.new(x, City.ROAD_Y, z))
	if not visible then
		return
	end
	local landed = false
	for index = 1, count do
		local coin = freeCoin()
		if not coin then
			break
		end
		local active = coin
		counter += 1
		local token = counter
		active.busy = true
		active.token = token
		local frame = active.frame
		frame.Position = UDim2.fromOffset(point.X, point.Y)
		frame.Size = UDim2.fromOffset(FLIGHT_COIN, FLIGHT_COIN)
		frame.Visible = true
		local angle = random:NextNumber(0, math.pi * 2)
		local reach = random:NextNumber(26, 58)
		local scatter = UDim2.fromOffset(point.X + math.cos(angle) * reach, point.Y + math.sin(angle) * reach)
		TweenService:Create(frame, SCATTER_INFO, { Position = scatter }):Play()
		local wait = SCATTER_TIME + (index - 1) * FLY_STAGGER
		task.delay(wait, function()
			if active.token ~= token then
				return
			end
			TweenService:Create(frame, FLY_INFO, {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(FLIGHT_COIN * 0.7, FLIGHT_COIN * 0.7),
			}):Play()
		end)
		task.delay(wait + FLY_TIME, function()
			if active.token ~= token then
				return
			end
			frame.Visible = false
			active.busy = false
			if not landed then
				landed = true
				Components.moneyLanded.fire(amount) -- hap vurulur (Hud)
			end
		end)
	end
end

-- ---------------------------------------------------------------- garaj kutlaması

local function createCelebration(parent: Folder): Celebration
	local part = invisiblePart("GarajKutlama", parent)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Yazi"
	billboard.Adornee = part
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = LABEL_DISTANCE
	billboard.Size = PARTY_SIZE
	billboard.Enabled = false

	local label = Instance.new("TextLabel")
	label.Name = "Bina"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextScaled = true
	label.TextColor3 = Palette.gold
	label.TextStrokeTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = Style.map.ink
	stroke.Thickness = 2.5
	stroke.Parent = label
	label.Parent = billboard
	billboard.Parent = part

	local rings: { Part } = {}
	for index in RING_SIZES do
		local ring = Instance.new("Part")
		ring.Name = `KutlamaHalkasi{index}`
		ring.Shape = Enum.PartType.Cylinder
		ring.Material = Enum.Material.Neon
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.Color = Palette.gold
		ring.Transparency = 1
		ring.Size = Vector3.new(0.2, RING_END, RING_END)
		ring.Parent = parent
		table.insert(rings, ring)
	end
	return { part = part, billboard = billboard, label = label, stroke = stroke, rings = rings, token = 0 }
end

-- Garajın (index) üstünde "<bina> açıldı!" yazısı ve yayılan halkalar
local function celebrate(index: number, level: number)
	local depot = City.depot(index)
	local parent = folder
	if not depot or not parent then
		return
	end
	local party = celebration or createCelebration(parent)
	celebration = party
	party.token += 1
	local token = party.token
	local x, z = depot.plotX, depot.plotZ
	local distance = Camera.distance()
	local lift = math.max(distance * LIFT_RATIO, LIFT_MIN)
	local rise = math.max(distance * RISE_RATIO, RISE_MIN)
	party.part.CFrame = CFrame.new(x, BASE_Y + PARTY_HEIGHT, z)
	party.billboard.StudsOffset = Vector3.new(0, lift, 0)
	party.label.Text = Text.fill(Text.Garage.grew, { name = Config.garageLevelName(level, Text.lang) })
	party.label.TextTransparency = 0
	party.stroke.Transparency = 0
	party.billboard.Enabled = true
	TweenService:Create(party.billboard, PARTY_RISE_INFO, { StudsOffset = Vector3.new(0, lift + rise, 0) }):Play()
	TweenService:Create(party.label, PARTY_FADE_INFO, { TextTransparency = 1 }):Play()
	TweenService:Create(party.stroke, PARTY_FADE_INFO, { Transparency = 1 }):Play()
	for k, ring in party.rings do
		local start = RING_SIZES[k]
		ring.CFrame = CFrame.new(x, RING_Y + k * 0.05, z) * RING_UPRIGHT
		ring.Size = Vector3.new(0.2, start, start)
		ring.Transparency = 0.3
		local info =
			TweenInfo.new(RING_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, (k - 1) * RING_GAP)
		TweenService:Create(ring, info, { Size = Vector3.new(0.2, RING_END, RING_END), Transparency = 1 }):Play()
	end
	task.delay(PARTY_TIME, function()
		if party.token == token then
			party.billboard.Enabled = false
			for _, ring in party.rings do
				ring.Transparency = 1
			end
		end
	end)
end

-- Kendi garajı bir üst seviyeye çıktı mı (ilk durumda ve garaj değişince kutlama yok)
local function onState(state: Types.PlayerState)
	local previous = lastLevel
	local garage = state.garageIndex
	if previous and garage > 0 and garage == lastGarage and state.garageLevel > previous then
		celebrate(garage, state.garageLevel)
	end
	lastLevel = state.garageLevel
	lastGarage = garage
end

-- ---------------------------------------------------------------- kazanç

local function finite(value: any): boolean
	return typeof(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function show(amount: number, x: number, z: number, own: boolean, color: Color3)
	local level: Fx.Level = SoundController.effects()
	local budget = Fx.budget(level)
	local plain = level == "off"
	local now = os.clock()
	local key = (if own then "o" else "x") .. Fx.popupKey(x, z)
	local tier = 1
	if own then
		tier = Fx.tier(amount, average)
		average = Fx.average(average, amount)
	end
	local list = if own then slots else otherSlots
	local cap = if own then budget.popups else Fx.otherPopups(budget)
	local verdict, index = Fx.place(list, key, amount, now, cap)
	if verdict == "skip" then
		return
	end
	local slot = if index then list[index] else nil
	if not slot then
		return
	end
	local floater: Floater? = floaterOf[slot]
	local fresh = floater == nil
	if not floater then
		floater = acquire()
		if not floater then
			return
		end
		floaterOf[slot] = floater
		floater.part.CFrame = CFrame.new(x, BASE_Y, z)
	end
	local active = floater :: Floater
	if own and verdict == "merge" then
		tier = math.max(tier, Fx.tier(slot.amount, average))
	end
	paint(active, slot.amount, tier, own, color, plain)
	play(active, own, plain, tier)
	if not own or plain then
		return
	end
	if fresh then
		sparkle(x, z, budget.sparkles)
	end
	if Fx.pass(flightGate, now, budget.flightGap) then
		fly(x, z, Fx.tierCoins(tier, budget), slot.amount)
	end
end

local function onEarned(raw: any)
	if typeof(raw) ~= "table" then
		return
	end
	local key, amount, x, z = raw.key, raw.amount, raw.x, raw.z
	if typeof(key) ~= "string" or not finite(amount) or not finite(x) or not finite(z) or amount <= 0 then
		return
	end
	if Store.isOwnKey(key) then
		show(amount, x, z, true, colorOf(key))
		return
	end
	local distance = Camera.distance()
	if distance > OTHER_ZOOM then
		return
	end
	local fx, fz = Camera.focus()
	local dx, dz = fx - x, fz - z
	local reach = math.max(distance * OTHER_RATIO, OTHER_MIN)
	if dx * dx + dz * dz <= reach * reach then
		show(amount, x, z, false, UNKNOWN_COLOR)
	end
end

--- Deneme için: (görünen yazı, meşgul uçan para, havuzdaki örnek sayısı).
function Effects.stats(): (number, number, number)
	local shown, flying = 0, 0
	for _, floater in pool do
		if floater.busy then
			shown += 1
		end
	end
	for _, coin in coins do
		if coin.busy then
			flying += 1
		end
	end
	return shown, flying, #pool + #bursts + #coins
end

function Effects.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	folder = created

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	do
		local old = playerGui:FindFirstChild(SCREEN_NAME)
		if old then
			old:Destroy()
		end
		local gui = Instance.new("ScreenGui")
		gui.Name = SCREEN_NAME
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true -- kamera ekran noktası ve Components.moneyTarget doğrudan konum olur
		gui.DisplayOrder = 20 -- Hud'un (10) üstünde: paralar hapın üstüne konar; bildirimlerin (50) altında
		gui.Parent = playerGui
		screen = gui
	end
end

function Effects.start()
	table.insert(connections, Net.event("Earned").OnClientEvent:Connect(onEarned))
	storeConnection = Store.changed.connect(onState)
end

function Effects.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local connection = storeConnection
	if connection then
		connection.disconnect()
	end
	storeConnection = nil
	celebration = nil
	lastLevel = nil
	table.clear(pool)
	table.clear(bursts)
	table.clear(coins)
	table.clear(slots)
	table.clear(otherSlots)
	table.clear(floaterOf)
	average = 0
	flightGate = Fx.gate()
	local parent = folder
	if parent then
		parent:Destroy()
	end
	folder = nil
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen = nil
end

return Effects
