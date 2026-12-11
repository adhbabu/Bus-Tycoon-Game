--!strict
-- Ses menüsü: sağ kenardaki harita düğmelerinin altında yuvarlak bir hoparlör düğmesi (Hud kurar) ve ona dokununca
-- düğmelerin solunda açılan küçük beyaz kart: başlık ve iki satır, "Müzik" ve "Efektler". Satırın her yerine
-- dokunmak o sesi açar/kapatır (sağda yeşil/gri anahtar ve "Açık/Kapalı" yazısı; renk görmeyen de anlasın). Seçim
-- SoundController üstünden hemen uygulanır ve kayda yazılır (SetSetting). Hoparlör simgesi iki ses de kapalıysa
-- çarpılı görünür. Kart açıkken arkasındaki saydam örtüye dokunmak kartı kapatır (haritaya geçmez); hoparlöre yeniden
-- dokunmak, Esc ya da bir panelin açılması da kapatır.

local Components = require(script.Parent.Components)
local Sfx = require(script.Parent.Sfx)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local SoundController = require(script.Parent.Parent.Controllers.SoundController)

type Key = "music" | "sfx" -- Util/Settings.Key

type Row = {
	button: TextButton,
	state: TextLabel,
	track: Frame,
	knob: Frame,
}

local CARD_WIDTH = 230
local PAD = 12
local TITLE_HEIGHT = 24
local ROW_HEIGHT = 44 -- dokunmaya rahat
local ROW_GAP = 6
local TRACK_WIDTH = 40
local TRACK_HEIGHT = 24
local KNOB = 18
local STATE_WIDTH = 56
local GAP_FROM_BUTTONS = 10 -- kart ile harita düğmeleri arası
local ENTER_SCALE = 0.94

local SoundMenu = {}

local card: Frame? = nil
local cardScale: UIScale? = nil
local catcher: TextButton? = nil
local speaker: TextButton? = nil
local rows: { [string]: Row } = {}
local subscription: { disconnect: () -> () }? = nil
local open = false
local shownGlyph = ""

-- Hoparlör simgesi: iki ses de kapalıysa çarpılı
local function glyphKind(): string
	local now = SoundController.settings()
	return if now.music or now.sfx then "sound" else "mute"
end

local function paintSpeaker()
	local button = speaker
	local kind = glyphKind()
	if not button or kind == shownGlyph then
		return
	end
	shownGlyph = kind
	local old = button:FindFirstChild("Simge")
	if old then
		old:Destroy()
	end
	local glyph = Components.glyph(kind, Theme.Colors.text, button.BackgroundColor3)
	glyph:SetAttribute("Tur", kind) -- "sound" | "mute" (deneme okur)
	glyph.Parent = button
end

local function paintRow(row: Row, on: boolean)
	row.state.Text = if on then Text.Sound.on else Text.Sound.off
	row.state.TextColor3 = if on then Theme.Colors.buy else Theme.Colors.textSoft
	row.track.BackgroundColor3 = if on then Theme.Colors.buy else Theme.Colors.disabled
	local x = if on then TRACK_WIDTH - KNOB - 3 else 3
	Components.tween(row.knob, Theme.Tween.fast, { Position = UDim2.new(0, x, 0.5, 0) })
end

local function refresh()
	local now = SoundController.settings()
	local music, sfx = rows.music, rows.sfx
	if music then
		paintRow(music, now.music)
	end
	if sfx then
		paintRow(sfx, now.sfx)
	end
	paintSpeaker()
end

local function makeRow(key: Key, label: string, order: number, parent: Frame): Row
	local button = Instance.new("TextButton")
	button.Name = if key == "music" then "MuzikSatiri" else "EfektSatiri"
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = Theme.Colors.creamDark
	button.BorderSizePixel = 0
	button.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	button.LayoutOrder = order
	Components.corner(button, Theme.RADIUS_SMALL)

	local name = Components.label(label, Theme.Fonts.bold, 15, Theme.Colors.text)
	name.Name = "Ad"
	name.Position = UDim2.fromOffset(12, 0)
	name.Size = UDim2.new(1, -(12 + STATE_WIDTH + TRACK_WIDTH + 18), 1, 0)
	name.Parent = button

	local state = Components.label("", Theme.Fonts.bold, 13, Theme.Colors.textSoft)
	state.Name = "Durum"
	state.TextXAlignment = Enum.TextXAlignment.Right
	state.AnchorPoint = Vector2.new(1, 0)
	state.Position = UDim2.new(1, -(TRACK_WIDTH + 18), 0, 0)
	state.Size = UDim2.new(0, STATE_WIDTH, 1, 0)
	state.Parent = button

	local track = Instance.new("Frame")
	track.Name = "Anahtar"
	track.AnchorPoint = Vector2.new(1, 0.5)
	track.Position = UDim2.new(1, -10, 0.5, 0)
	track.Size = UDim2.fromOffset(TRACK_WIDTH, TRACK_HEIGHT)
	track.BackgroundColor3 = Theme.Colors.buy
	track.BorderSizePixel = 0
	Components.corner(track, UDim.new(1, 0))
	track.Parent = button

	local knob = Components.dot(Theme.Colors.white, KNOB)
	knob.Name = "Topuz"
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Position = UDim2.new(0, TRACK_WIDTH - KNOB - 3, 0.5, 0)
	knob.Parent = track

	button.MouseEnter:Connect(function()
		button.BackgroundColor3 = Components.tint(Theme.Colors.creamDark, 0.06)
	end)
	button.MouseLeave:Connect(function()
		button.BackgroundColor3 = Theme.Colors.creamDark
	end)
	button.Activated:Connect(function()
		Sfx.play("tap") -- efektler kapatılıyorsa çalmaz (karar karenin sonunda)
		local now = SoundController.settings()
		local value = if key == "music" then now.music else now.sfx
		SoundController.set(key, not value)
		refresh()
	end)
	button.Parent = parent
	return { button = button, state = state, track = track, knob = knob }
end

local function setOpen(value: boolean, quiet: boolean?)
	local frame, scale, cover = card, cardScale, catcher
	if not frame or not scale or not cover or open == value then
		return
	end
	open = value
	frame.Visible = value
	cover.Visible = value
	if value then
		refresh()
		scale.Scale = ENTER_SCALE
		Components.tween(scale, Theme.Tween.open, { Scale = 1 })
	end
	if not quiet then
		Sfx.play(if value then "open" else "close")
	end
end

--- Kart açık mı?
function SoundMenu.isOpen(): boolean
	return open
end

function SoundMenu.toggle()
	setOpen(not open)
end

--- Kartı kapatır. quiet: kapanış sesi çalmasın (yerine başka bir şey açılıyor).
function SoundMenu.close(quiet: boolean?)
	setOpen(false, quiet)
end

--- Hoparlör düğmesi (harita düğmeleriyle aynı yuvarlak düğme); Hud yerleştirir. `size` piksel.
function SoundMenu.button(size: number): TextButton
	local button = Components.roundButton("", SoundMenu.toggle)
	button.Name = "Ses"
	button.Size = UDim2.fromOffset(size, size)
	speaker = button
	shownGlyph = ""
	paintSpeaker()
	return button
end

--- Kartı kurar: ekranın sağında, harita düğmelerinin solunda dikeyde ortalı. `rightInset` düğmelerin sağ kenardan
--- uzaklığı ile eninin toplamı (piksel).
function SoundMenu.mount(screen: ScreenGui, rightInset: number)
	if card then
		return
	end
	-- arkadaki saydam örtü: karta dışarıdan dokunmak kartı kapatır, haritaya geçmez. Örtü ve kart günlük ödül
	-- kartının (ZIndex 8) üstünde durur: dar ekranda ikisi üst üste binince ses kartı altta kalmasın.
	local cover = Instance.new("TextButton")
	cover.Name = "SesMenusuOrtu"
	cover.AutoButtonColor = false
	cover.Text = ""
	cover.BackgroundTransparency = 1
	cover.BorderSizePixel = 0
	cover.Size = UDim2.fromScale(1, 1)
	cover.ZIndex = 9
	cover.Visible = false
	cover.Activated:Connect(function()
		SoundMenu.close()
	end)
	cover.Parent = screen

	local frame = Components.card("SesMenusu")
	frame.AnchorPoint = Vector2.new(1, 0.5)
	frame.Position = UDim2.new(1, -(rightInset + GAP_FROM_BUTTONS), 0.5, 0)
	frame.Size = UDim2.fromOffset(CARD_WIDTH, PAD * 2 + TITLE_HEIGHT + 8 + ROW_HEIGHT * 2 + ROW_GAP)
	frame.ZIndex = 10
	frame.Active = true -- karta dokunmak arkadaki örtüye geçmesin
	frame.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	Components.accentBar(frame, Theme.Colors.info) -- üst kenarda camgöbeği neon şerit

	local title = Components.label(Text.Sound.title, Theme.Fonts.title, 17, Theme.Colors.text)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD, PAD)
	title.Size = UDim2.new(1, -PAD * 2, 0, TITLE_HEIGHT)
	title.Parent = frame

	local list = Instance.new("Frame")
	list.Name = "Satirlar"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(PAD, PAD + TITLE_HEIGHT + 8)
	list.Size = UDim2.new(1, -PAD * 2, 0, ROW_HEIGHT * 2 + ROW_GAP)
	Components.listLayout(list, Enum.FillDirection.Vertical, ROW_GAP)
	list.Parent = frame

	rows.music = makeRow("music", Text.Sound.music, 1, list)
	rows.sfx = makeRow("sfx", Text.Sound.sfx, 2, list)

	frame.Parent = screen
	card = frame
	cardScale = scale
	catcher = cover
	subscription = SoundController.changed.connect(refresh)
	refresh()
end

--- Kaldırır (test/yeniden kurulum için).
function SoundMenu.destroy()
	local connection = subscription
	if connection then
		connection.disconnect()
	end
	subscription = nil
	local frame, cover = card, catcher
	if frame then
		frame:Destroy()
	end
	if cover then
		cover:Destroy()
	end
	card = nil
	cardScale = nil
	catcher = nil
	speaker = nil
	table.clear(rows)
	open = false
	shownGlyph = ""
end

return SoundMenu
