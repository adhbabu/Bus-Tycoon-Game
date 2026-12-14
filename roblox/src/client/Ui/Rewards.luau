--!strict
-- Günlük ödül ve hedeflerin panelden bağımsız istemci parçası (Hud kurar ve her durumda günceller):
--   * Günlük ödül kartı: ekranın ortasında küçük beyaz kart; başlık, kısa açıklama, yedi günlük seri şeridi ve
--     "Ödülü al". Ödül alınabiliyorsa günde bir kez (PlayerState.daily.today değişince) kendiliğinden açılır. İlk
--     dakika rehberi sürerken açılmaz (rehber bitince ya da atlanınca açılır). Bir panel ya da hat seçimi açılınca
--     kapanır ve o gün yeniden açılmaz: alt çubuktaki Hedefler rozeti ve paneldeki şerit kalır. Oyuncu kartı kapatınca
--     (çarpı, Esc / oyun kolunda geri, "Ödülü al") Rewards.closed ateşlenir: Hud kart açıkken gizlediği ipucu
--     balonunu hemen geri getirir (yeni bir durum beklemeden).
--   * Seri şeridi (Rewards.strip): yedi kutu; alınan günler yeşil ✓, bugünün kutusu koyu (alındıysa yeşil),
--     sonrakiler soluk; 7. kutunun çevresi vurgulu (en büyük ödül). Kart ve Hedefler paneli aynı şeridi kullanır.
--   * Hedef bildirimi: durumda bir hedef "active" → "done" olunca kısa bir bildirim (ilk durumda bildirim yok).
--   * Günlük görev bildirimi: aynı gün bir görev tamamlanınca kısa bildirim (Rewards.questName görevin adını kurar).
--   * Rozet sayısı (Rewards.pending): alınabilir günlük ödül + ödülü bekleyen hedefler ve günlük görevler.
-- İstemci yalnız ister (ClaimDaily); tutarı ve seriyi sunucu belirler, alım bildirimini sunucu yollar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DailyReward = require(Shared:WaitForChild("Util"):WaitForChild("DailyReward"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Goals = require(Shared:WaitForChild("Util"):WaitForChild("Goals"))
local Quests = require(Shared:WaitForChild("Util"):WaitForChild("Quests"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Controllers = script.Parent.Parent.Controllers
local Notifications = require(Controllers.Notifications)
local Store = require(Controllers.Store)

export type Strip = {
	frame: Frame,
	set: (daily: Types.DailyInfo) -> (),
}

type Tile = {
	frame: Frame,
	stroke: UIStroke,
	day: TextLabel,
	amount: TextLabel,
}

type Widgets = {
	card: Frame,
	scale: UIScale,
	title: TextLabel,
	close: TextButton,
	subtitle: TextButton,
	strip: Strip,
	claim: Components.Button,
}

local CYCLE = DailyReward.CYCLE
local TILE_GAP = 4
local MAX_WIDTH = 400
local MIN_WIDTH = 260
local SIDE_MARGIN = 24 -- ekranın iki yanındaki boşluğun toplamı
local PAD = 16
local TITLE_HEIGHT = 26
local CLOSE_SIZE = 34
local SUBTITLE_SIZE = 14
local STRIP_HEIGHT = 54
local BUTTON_HEIGHT = 46 -- dokunmaya rahat
local GAP = 12
local ENTER_SCALE = 0.94

local Rewards = {}

--- Oyuncu kartı kapattı (çarpı, Esc / geri ya da "Ödülü al"): Hud ipucu balonunu yeniden çizer.
local closed: Signal.Signal<()> = Signal.new()
Rewards.closed = closed

local widgets: Widgets? = nil
local screenGui: ScreenGui? = nil
local connections: { RBXScriptConnection } = {}
local shown = false
local offeredDay = -1 -- kartın en son kendiliğinden açıldığı gün (günde bir kez)
local lastGoals: { Types.GoalInfo }? = nil
local lastQuests: Types.QuestsInfo? = nil

-- ---------------------------------------------------------------- seri şeridi

local function makeTile(index: number, parent: Frame): Tile
	local frame = Instance.new("Frame")
	frame.Name = `Gun{index}`
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = Theme.Colors.creamDark
	frame.Size = UDim2.new(1 / CYCLE, -TILE_GAP, 1, 0)
	frame.LayoutOrder = index
	Components.corner(frame, Theme.RADIUS_SMALL)
	local stroke = Components.stroke(frame, 2, Theme.Colors.accent)
	stroke.Transparency = if index == CYCLE then 0 else 1 -- 7. gün: en büyük ödül

	local day = Components.scaledLabel(Text.fill(Text.Daily.day, { n = index }), Theme.Fonts.bold, 7, 12)
	day.Name = "Gun"
	day.TextXAlignment = Enum.TextXAlignment.Center
	day.Position = UDim2.new(0, 2, 0.1, 0)
	day.Size = UDim2.new(1, -4, 0.32, 0)
	day.Parent = frame

	local amount = Components.scaledLabel("", Theme.Fonts.title, 8, 15)
	amount.Name = "Tutar"
	amount.TextXAlignment = Enum.TextXAlignment.Center
	amount.Position = UDim2.new(0, 2, 0.46, 0)
	amount.Size = UDim2.new(1, -4, 0.42, 0)
	amount.Parent = frame

	frame.Parent = parent
	return { frame = frame, stroke = stroke, day = day, amount = amount }
end

--- Yedi günlük seri şeridi: verilen yükseklikte, ebeveyninin genişliğinde. set(daily) kutuları boyar.
function Rewards.strip(height: number): Strip
	local frame = Instance.new("Frame")
	frame.Name = "Seri"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.new(1, 0, 0, height)
	local layout = Components.listLayout(frame, Enum.FillDirection.Horizontal, TILE_GAP)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local tiles: { Tile } = {}
	for index = 1, CYCLE do
		table.insert(tiles, makeTile(index, frame))
	end

	local function set(daily: Types.DailyInfo)
		for index, tile in tiles do
			-- alınan günler: bugünden öncekiler; bugün alındıysa bugün de
			local claimed = index < daily.day or (index == daily.day and not daily.claimable)
			local background, ink = Theme.Colors.creamDark, Theme.Colors.textSoft
			if index == daily.day then
				background = if daily.claimable then Theme.Colors.primary else Theme.Colors.money
				ink = Theme.Colors.white
			elseif claimed then
				background, ink = Theme.Colors.moneyLight, Theme.Colors.money
			end
			tile.frame.BackgroundColor3 = background
			tile.day.TextColor3 = ink
			tile.amount.TextColor3 = if index == daily.day or claimed then ink else Theme.Colors.text
			tile.amount.Text = if claimed then "✓" else Format.compact(daily.amounts[index] or 0)
		end
	end

	return { frame = frame, set = set }
end

-- ---------------------------------------------------------------- kart

-- Kartı ekrana ve yazıya göre boyutlar: açıklama Components.fitText ile ölçülür (sarılan yazı kesilmesin)
local function layout()
	local w, screen = widgets, screenGui
	if not w or not screen then
		return
	end
	local width = math.clamp(screen.AbsoluteSize.X - SIDE_MARGIN, MIN_WIDTH, MAX_WIDTH)
	local inner = width - PAD * 2
	Components.fitText(w.subtitle, inner, 0, 0, SUBTITLE_SIZE + 4)
	local subtitleHeight = w.subtitle.Size.Y.Offset
	w.subtitle.Size = UDim2.fromOffset(inner, subtitleHeight)
	local y = PAD + TITLE_HEIGHT + 4
	w.subtitle.Position = UDim2.fromOffset(PAD, y)
	y += subtitleHeight + GAP
	w.strip.frame.Position = UDim2.fromOffset(PAD, y)
	w.strip.frame.Size = UDim2.fromOffset(inner, STRIP_HEIGHT)
	y += STRIP_HEIGHT + GAP
	w.claim.instance.Position = UDim2.fromOffset(PAD, y)
	w.claim.instance.Size = UDim2.fromOffset(inner, BUTTON_HEIGHT)
	y += BUTTON_HEIGHT + PAD
	w.card.Size = UDim2.fromOffset(width, y)
end

local function setShown(value: boolean)
	local w = widgets
	shown = value
	if not w or w.card.Visible == value then
		return
	end
	w.card.Visible = value
	if value then
		w.scale.Scale = ENTER_SCALE
		Components.tween(w.scale, Theme.Tween.open, { Scale = 1 })
	end
end

-- Oyuncu kartı kapattı: kart gizlenir ve Hud'a haber verilir (kart açıkken gizlenen ipucu balonu geri gelsin)
local function dismiss()
	if not shown then
		return
	end
	setShown(false)
	closed.fire()
end

local function onClaim()
	Store.send("ClaimDaily")
	dismiss() -- tutarı sunucu bildirir; rozet ve şerit yeni durumla güncellenir
end

-- Kartın yazıları ve şeridi
local function fill(daily: Types.DailyInfo)
	local w = widgets
	if not w then
		return
	end
	w.strip.set(daily)
	if daily.claimable then
		local amount = Format.money(daily.amounts[daily.day] or 0)
		w.claim.setText(Text.fill(Text.Daily.claim, { amount = amount }))
		w.claim.setEnabled(true)
	else
		w.claim.setText(Text.fill(Text.Daily.claimed, { n = daily.day % CYCLE + 1 }))
		w.claim.setEnabled(false)
	end
end

-- Yeni tamamlanan hedefler için kısa bildirim
local function announceGoals(state: Types.PlayerState)
	for _, id in Goals.newlyDone(lastGoals, state.goals) do
		local name = Text.Goals.names[id] or id
		Notifications.show(Text.fill(Text.Goals.completed, { name = name }), "success")
	end
	lastGoals = state.goals
end

-- ---------------------------------------------------------------- dış kapı

--- Günlük görevin adı, hedefiyle: "120 yolcu taşı", "Seferlerden $12,5 B kazan".
function Rewards.questName(info: Types.QuestInfo): string
	local template = Text.Quests.names[info.id] or info.id
	return Text.fill(template, { n = Format.short(info.target), amount = Format.compact(info.target) })
end

-- Aynı gün yeni tamamlanan günlük görevler için kısa bildirim
local function announceQuests(state: Types.PlayerState)
	for _, id in Quests.newlyDone(lastQuests, state.quests) do
		for _, info in state.quests.list do
			if info.id == id then
				Notifications.show(Text.fill(Text.Quests.completed, { name = Rewards.questName(info) }), "success")
			end
		end
	end
	lastQuests = state.quests
end

--- Rozette gösterilecek sayı: alınabilir günlük ödül, ödülü bekleyen hedefler ve günlük görevler.
function Rewards.pending(state: Types.PlayerState?): number
	if not state then
		return 0
	end
	return Goals.pending(state.goals) + (if state.daily.claimable then 1 else 0) + Quests.pending(state.quests)
end

--- Kartı ve bildirimleri duruma göre günceller. `free` false ise (panel ya da hat seçimi açık) kart kapanır.
--- Kart görünüyorsa true döner (Hud o sırada ipucu balonunu gizler).
function Rewards.update(state: Types.PlayerState?, free: boolean): boolean
	if not state then
		setShown(false)
		return false
	end
	announceGoals(state)
	announceQuests(state)
	local daily = state.daily
	fill(daily)
	if shown and (not free or not daily.claimable) then
		setShown(false)
	elseif not shown and free and daily.claimable and state.tutorial ~= "active" and offeredDay ~= daily.today then
		offeredDay = daily.today -- günde bir kez: kapatılınca o gün yeniden açılmaz
		setShown(true)
	end
	return shown
end

--- Kart açık mı?
function Rewards.isShown(): boolean
	return shown
end

--- Kartı oyuncu adına kapatır (Hud: Esc / oyun kolunda geri). Kart kapalıysa hiçbir şey yapmaz; o gün yeniden açılmaz.
function Rewards.dismiss()
	dismiss()
end

--- Kartı kurar: ekranın ortasında, öbür arayüzün üstünde (panel kabuğundan önce kapanır).
function Rewards.mount(screen: ScreenGui)
	if widgets then
		return
	end
	local card = Components.card("GunlukOdul")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(MAX_WIDTH, 240) -- layout boyutlar
	card.ZIndex = 8
	card.Active = true -- karta dokunmak arkadaki haritaya geçmesin
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card

	local title = Components.label(Text.Daily.title, Theme.Fonts.title, 20, Theme.Colors.text)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD, PAD)
	title.Size = UDim2.new(1, -(PAD * 2 + CLOSE_SIZE + 8), 0, TITLE_HEIGHT)
	title.Parent = card

	local close = Components.roundButton("", dismiss)
	close.Name = "OdulKapat" -- panelin "Kapat" düğmesiyle karışmasın
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -(PAD - 4), 0, PAD - 4)
	close.Size = UDim2.fromOffset(CLOSE_SIZE, CLOSE_SIZE)
	local cross = Components.glyph("close")
	cross.Parent = close
	close.Parent = card

	-- açıklama: sarılan yazı (boyu layout'ta Components.fitText ile ölçülür); dokunulmaz
	local subtitle = Instance.new("TextButton")
	subtitle.Name = "Aciklama"
	subtitle.AutoButtonColor = false
	subtitle.Active = false
	subtitle.BackgroundTransparency = 1
	subtitle.BorderSizePixel = 0
	subtitle.Font = Theme.Fonts.body
	subtitle.TextSize = SUBTITLE_SIZE
	subtitle.TextColor3 = Theme.Colors.textSoft
	subtitle.TextWrapped = true
	subtitle.TextXAlignment = Enum.TextXAlignment.Left
	subtitle.TextYAlignment = Enum.TextYAlignment.Top
	subtitle.Text = Text.Daily.subtitle
	subtitle.Parent = card

	local strip = Rewards.strip(STRIP_HEIGHT)
	strip.frame.Parent = card

	local claim = Components.button(Text.Daily.title, "primary", onClaim)
	claim.instance.Name = "Al"
	claim.instance.Parent = card

	card.Parent = screen
	widgets = {
		card = card,
		scale = scale,
		title = title,
		close = close,
		subtitle = subtitle,
		strip = strip,
		claim = claim,
	}
	screenGui = screen
	-- dar ekranda kart ekrandan taşmasın, açıklama yeniden sarılsın
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
end

--- Kartı kaldırır (test/yeniden kurulum için).
function Rewards.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local w = widgets
	if w then
		w.card:Destroy()
	end
	widgets = nil
	screenGui = nil
	shown = false
	offeredDay = -1
	lastGoals = nil
	lastQuests = nil
end

return Rewards
