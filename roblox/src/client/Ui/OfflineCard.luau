--!strict
-- "Sen yokken kazanç" kartı (Hud kurar ve her durumda günceller): ekranın ortasında küçük beyaz kart; başlık
-- "Sen yokken otobüslerin $X kazandı", kısa açıklama (sayılan süre) ve tek düğme "Al" (ClaimOffline). Kazanç
-- bekliyorsa (PlayerState.offline.pending > 0) ve ekran boşsa (panel, hat seçimi ya da şehir kartı yok) görünür;
-- açıkken günlük ödül kartı ve ipucu balonu bekler. Alınmazsa sunucu birazdan kendiliğinden kasaya koyar (kart da
-- kapanır): kazanç hiç kaybolmaz. Tutarı ve alımı sunucu belirler; istemci yalnız ister.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Controllers = script.Parent.Parent.Controllers
local Store = require(Controllers.Store)

type Widgets = {
	card: Frame,
	scale: UIScale,
	title: TextButton,
	subtitle: TextButton,
	claim: Components.Button,
}

local MAX_WIDTH = 360
local MIN_WIDTH = 260
local SIDE_MARGIN = 24
local PAD = 16
local TITLE_SIZE = 20
local SUBTITLE_SIZE = 14
local BUTTON_HEIGHT = 46 -- dokunmaya rahat
local GAP = 12
local ENTER_SCALE = 0.94

local OfflineCard = {}

--- Kart kapandı ("Al" ya da kazanç kendiliğinden kasaya geçti): Hud ipucu balonunu ve günlük kartı yeniden çizer.
local closed: Signal.Signal<()> = Signal.new()
OfflineCard.closed = closed

local widgets: Widgets? = nil
local screenGui: ScreenGui? = nil
local connections: { RBXScriptConnection } = {}
local shown = false
local claimedAt = -1 -- "Al"a basılan bekleyen tutar: yeni durum gelene dek kart yeniden açılmaz

-- Sayılan ayrılık süresi: "2 sa 5 dk" / "40 dk"
local function awayText(seconds: number): string
	local minutes = math.max(math.floor(seconds / 60 + 0.5), 1)
	if minutes >= 60 and minutes % 60 == 0 then
		return Text.fill(Text.Offline.hoursOnly, { h = minutes // 60 })
	elseif minutes >= 60 then
		return Text.fill(Text.Offline.hours, { h = minutes // 60, m = minutes % 60 })
	end
	return Text.fill(Text.Offline.minutes, { m = minutes })
end

-- Sarılan yazı kutusu (TextButton: Components.fitText ölçer); dokunulmaz
local function wrapped(name: string, font: Enum.Font, size: number, color: Color3): TextButton
	local box = Instance.new("TextButton")
	box.Name = name
	box.AutoButtonColor = false
	box.Active = false
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Font = font
	box.TextSize = size
	box.TextColor3 = color
	box.TextWrapped = true
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextYAlignment = Enum.TextYAlignment.Top
	box.Text = ""
	return box
end

local function layout()
	local w, screen = widgets, screenGui
	if not w or not screen then
		return
	end
	local width = math.clamp(screen.AbsoluteSize.X - SIDE_MARGIN, MIN_WIDTH, MAX_WIDTH)
	local inner = width - PAD * 2
	local y = PAD
	for _, box in { w.title, w.subtitle } do
		Components.fitText(box, inner, 0, 0, box.TextSize + 4)
		box.Size = UDim2.fromOffset(inner, box.Size.Y.Offset)
		box.Position = UDim2.fromOffset(PAD, y)
		y += box.Size.Y.Offset + (if box == w.title then 4 else GAP)
	end
	w.claim.instance.Position = UDim2.fromOffset(PAD, y)
	w.claim.instance.Size = UDim2.fromOffset(inner, BUTTON_HEIGHT)
	y += BUTTON_HEIGHT + PAD
	w.card.Size = UDim2.fromOffset(width, y)
end

local function setShown(value: boolean)
	local w = widgets
	if shown == value then
		return
	end
	shown = value
	if not w then
		return
	end
	w.card.Visible = value
	if value then
		w.scale.Scale = ENTER_SCALE
		Components.tween(w.scale, Theme.Tween.open, { Scale = 1 })
	else
		closed.fire()
	end
end

local function onClaim()
	local state = Store.get()
	claimedAt = if state then state.offline.pending else -1
	Store.send("ClaimOffline") -- tutarı sunucu bildirir
	setShown(false)
end

local function fill(info: Types.OfflineInfo)
	local w = widgets
	if not w then
		return
	end
	w.title.Text = Text.fill(Text.Offline.title, { amount = Format.money(info.pending) })
	w.subtitle.Text = Text.fill(Text.Offline.subtitle, { away = awayText(info.away) })
	layout()
end

--- Kartı duruma göre günceller. `free` false ise (panel, hat seçimi ya da şehir kartı açık) kart gizlenir; kazanç
--- beklemeye devam eder. Kart görünüyorsa true döner (Hud o sırada günlük kartı ve ipucu balonunu bekletir).
function OfflineCard.update(state: Types.PlayerState?, free: boolean): boolean
	local info = if state then state.offline else nil
	local pending = if info then info.pending else 0
	if pending <= 0 then
		claimedAt = -1
	end
	local want = info ~= nil and pending > 0 and free and pending ~= claimedAt
	if want and info then
		fill(info)
	end
	setShown(want)
	return shown
end

--- Kart açık mı?
function OfflineCard.isShown(): boolean
	return shown
end

--- Kartı kurar: ekranın ortasında, günlük ödül kartıyla aynı katta.
function OfflineCard.mount(screen: ScreenGui)
	if widgets then
		return
	end
	local card = Components.card("SenYokken")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(MAX_WIDTH, 160) -- layout boyutlar
	card.ZIndex = 8
	card.Active = true -- karta dokunmak arkadaki haritaya geçmesin
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card

	local title = wrapped("Baslik", Theme.Fonts.title, TITLE_SIZE, Theme.Colors.text)
	title.Parent = card
	local subtitle = wrapped("Aciklama", Theme.Fonts.body, SUBTITLE_SIZE, Theme.Colors.textSoft)
	subtitle.Parent = card

	local claim = Components.button(Text.Offline.claim, "primary", onClaim)
	claim.instance.Name = "KazancAl" -- günlük kartın "Al" düğmesiyle karışmasın
	claim.instance.Parent = card

	card.Parent = screen
	widgets = { card = card, scale = scale, title = title, subtitle = subtitle, claim = claim }
	screenGui = screen
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
end

--- Kartı kaldırır (test/yeniden kurulum için).
function OfflineCard.destroy()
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
	claimedAt = -1
end

return OfflineCard
