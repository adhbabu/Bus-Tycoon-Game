--!strict
-- Ses menüsü: sağ kenardaki harita düğmelerinin altında yuvarlak bir hoparlör düğmesi (Hud kurar) ve ona dokununca
-- düğmelerin solunda açılan küçük beyaz kart: başlık ve iki satır, "Müzik" ve "Efektler". Satırın her yerine
-- dokunmak o sesi açar/kapatır (sağda yeşil/gri anahtar ve "Açık/Kapalı" yazısı; renk görmeyen de anlasın). Seçim
-- SoundController üstünden hemen uygulanır ve kayda yazılır (SetSetting). Hoparlör simgesi iki ses de kapalıysa
-- çarpılı görünür. Kart açıkken arkasındaki saydam örtüye dokunmak kartı kapatır (haritaya geçmez); hoparlöre yeniden
-- dokunmak, Esc ya da bir panelin açılması da kapatır.
-- Üçüncü satır "Yoğun saat": sunucu çapındaki yoğun saat bildirimlerini susturur (durak halkası yine görünür;
-- Controllers/RushHour). Dördüncü satır "Kod gir": dokununca altında kod kutusu açılır (yazı kutusu + "Kullan" düğmesi
-- + sonuç yazısı); kutu açıkken üç ses satırı gizlenir, kart kısalır (alçak telefonda üst çubuğun altına sığsın:
-- 844×390'da 390 − 58 = 332 px). "Kod gir"e yeniden dokunmak ya da kartı kapatmak satırları geri getirir.
-- Kodu sunucu dener (RedeemCode, Systems/Codes); sonucu CodeResult ile gelir. Düğme gönderimden sonra 3 sn kapalı
-- kalır (sunucunun hız sınırı da 3 sn'de bir).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Settings = require(Shared:WaitForChild("Util"):WaitForChild("Settings"))

local Components = require(script.Parent.Components)
local Sfx = require(script.Parent.Sfx)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local SoundController = require(script.Parent.Parent.Controllers.SoundController)
local Store = require(script.Parent.Parent.Controllers.Store)

type Key = "music" | "sfx" | "rush" -- Util/Settings.Key (bu kartta gösterilenler)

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
local ROW_COUNT = 4 -- müzik, efektler, yoğun saat, kod gir
local ROW_NAMES: { [Key]: string } = { music = "MuzikSatiri", sfx = "EfektSatiri", rush = "YogunSaatSatiri" }
local TRACK_WIDTH = 40
local TRACK_HEIGHT = 24
local KNOB = 18
local STATE_WIDTH = 56
local GAP_FROM_BUTTONS = 10 -- kart ile harita düğmeleri arası
local ENTER_SCALE = 0.94
local SUBMIT_WIDTH = 84
local RESULT_HEIGHT = 34
local CODE_COOLDOWN = 3 -- sn; sunucunun hız sınırıyla aynı
local CODE_MAX = 40 -- gönderilen en uzun metin

local SoundMenu = {}

local card: Frame? = nil
local cardScale: UIScale? = nil
local catcher: TextButton? = nil
local speaker: TextButton? = nil
local rows: { [string]: Row } = {}
local subscription: { disconnect: () -> () }? = nil
local open = false
local shownGlyph = ""
local list: Frame? = nil
local codeMark: TextLabel? = nil
local codeBox: Frame? = nil
local codeInput: TextBox? = nil
local codeButton: Components.Button? = nil
local codeResult: TextLabel? = nil
local codeOpen = false
local codeReady = 0 -- os.clock: düğmenin yeniden açılacağı an
local resultConnection: RBXScriptConnection? = nil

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
	row.state.TextColor3 = if on then Theme.Colors.money else Theme.Colors.textSoft
	row.track.BackgroundColor3 = if on then Theme.Colors.money else Theme.Colors.disabled
	local x = if on then TRACK_WIDTH - KNOB - 3 else 3
	Components.tween(row.knob, Theme.Tween.fast, { Position = UDim2.new(0, x, 0.5, 0) })
end

local function refresh()
	local now = SoundController.settings()
	for key, row in rows do
		paintRow(row, Settings.get(now, key))
	end
	paintSpeaker()
end

local function makeRow(key: Key, label: string, order: number, parent: Frame): Row
	local button = Instance.new("TextButton")
	button.Name = ROW_NAMES[key]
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
	track.BackgroundColor3 = Theme.Colors.money
	track.BorderSizePixel = 0
	Components.corner(track, UDim.new(1, 0))
	track.Parent = button

	local knob = Components.dot(Theme.Colors.white, KNOB)
	knob.Name = "Topuz"
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Position = UDim2.new(0, TRACK_WIDTH - KNOB - 3, 0.5, 0)
	knob.Parent = track

	button.MouseEnter:Connect(function()
		button.BackgroundColor3 = Components.shade(Theme.Colors.creamDark, 0.04)
	end)
	button.MouseLeave:Connect(function()
		button.BackgroundColor3 = Theme.Colors.creamDark
	end)
	button.Activated:Connect(function()
		Sfx.play("tap") -- efektler kapatılıyorsa çalmaz (karar karenin sonunda)
		SoundController.set(key, not Settings.get(SoundController.settings(), key))
		refresh()
	end)
	button.Parent = parent
	return { button = button, state = state, track = track, knob = knob }
end

-- Kartın ve satır listesinin yüksekliği. Kod kutusu açıkken ses satırları gizlenir: yalnız "Kod gir", kutu ve sonuç
local function layout()
	local shown = if codeOpen then 1 else ROW_COUNT
	local rowsHeight = ROW_HEIGHT * shown + ROW_GAP * (shown - 1)
	if codeOpen then
		rowsHeight += ROW_GAP + ROW_HEIGHT + ROW_GAP + RESULT_HEIGHT
	end
	for _, row in rows do
		row.button.Visible = not codeOpen
	end
	local frame, rowsFrame = card, list
	if frame then
		frame.Size = UDim2.fromOffset(CARD_WIDTH, PAD * 2 + TITLE_HEIGHT + 8 + rowsHeight)
	end
	if rowsFrame then
		rowsFrame.Size = UDim2.new(1, -PAD * 2, 0, rowsHeight)
	end
	local box, result, mark = codeBox, codeResult, codeMark
	if box then
		box.Visible = codeOpen
	end
	if result then
		result.Visible = codeOpen
	end
	if mark then
		mark.Text = if codeOpen then "-" else "+"
	end
end

local function setCodeOpen(value: boolean)
	codeOpen = value
	local result = codeResult
	if result and not value then
		result.Text = ""
	end
	layout()
end

local function submitCode()
	local input, button = codeInput, codeButton
	if not input or not button or os.clock() < codeReady then
		return
	end
	local text = string.sub(input.Text, 1, CODE_MAX)
	if not string.find(text, "%S") then
		return
	end
	codeReady = os.clock() + CODE_COOLDOWN
	button.setEnabled(false)
	Store.send("RedeemCode", text)
	task.delay(CODE_COOLDOWN, function()
		if codeButton == button then
			button.setEnabled(true)
		end
	end)
end

-- Sunucunun yanıtı: (durum, para, dakika)
local function onCodeResult(status: any, money: any, minutes: any)
	local result = codeResult
	if not result then
		return
	end
	local ok = status == "ok"
	local text = Text.Code.unknown
	if ok then
		local parts: { string } = {}
		if typeof(money) == "number" and money > 0 then
			table.insert(parts, Text.fill(Text.Code.money, { amount = Format.money(money) }))
		end
		if typeof(minutes) == "number" and minutes > 0 then
			table.insert(parts, Text.fill(Text.Code.boost, { minutes = math.floor(minutes) }))
		end
		text = table.concat(parts, "\n")
		local input = codeInput
		if input then
			input.Text = ""
		end
	elseif status == "used" then
		text = Text.Code.used
	elseif status == "expired" then
		text = Text.Code.expired
	elseif status == "full" then
		text = Text.Code.full
	end
	result.Text = text
	result.TextColor3 = if ok then Theme.Colors.money else Theme.Colors.danger
	Sfx.play(if ok then "open" else "tap")
end

local function makeCode(parent: Frame)
	local row = Instance.new("TextButton")
	row.Name = "KodSatiri"
	row.AutoButtonColor = false
	row.Text = ""
	row.BackgroundColor3 = Theme.Colors.creamDark
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.LayoutOrder = 4
	Components.corner(row, Theme.RADIUS_SMALL)

	local name = Components.label(Text.Code.row, Theme.Fonts.bold, 15, Theme.Colors.text)
	name.Name = "Ad"
	name.Position = UDim2.fromOffset(12, 0)
	name.Size = UDim2.new(1, -(12 + 40), 1, 0)
	name.Parent = row

	local mark = Components.label("+", Theme.Fonts.title, 20, Theme.Colors.textSoft)
	mark.Name = "Isaret"
	mark.TextXAlignment = Enum.TextXAlignment.Center
	mark.AnchorPoint = Vector2.new(1, 0)
	mark.Position = UDim2.new(1, -10, 0, 0)
	mark.Size = UDim2.new(0, 24, 1, 0)
	mark.Parent = row

	row.MouseEnter:Connect(function()
		row.BackgroundColor3 = Components.shade(Theme.Colors.creamDark, 0.04)
	end)
	row.MouseLeave:Connect(function()
		row.BackgroundColor3 = Theme.Colors.creamDark
	end)
	row.Activated:Connect(function()
		Sfx.play("tap")
		setCodeOpen(not codeOpen)
	end)
	row.Parent = parent

	local box = Instance.new("Frame")
	box.Name = "KodKutusu"
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	box.LayoutOrder = 5
	box.Visible = false
	box.Parent = parent

	local input = Instance.new("TextBox")
	input.Name = "Kod"
	input.Text = ""
	input.PlaceholderText = Text.Code.placeholder
	input.PlaceholderColor3 = Theme.Colors.textSoft
	input.ClearTextOnFocus = false
	input.Font = Theme.Fonts.bold
	input.TextSize = 16
	input.TextColor3 = Theme.Colors.text
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.BackgroundColor3 = Theme.Colors.cream
	input.BorderSizePixel = 0
	input.Size = UDim2.new(1, -(SUBMIT_WIDTH + ROW_GAP), 1, 0)
	Components.corner(input, Theme.RADIUS_SMALL)
	Components.stroke(input)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = input
	input.FocusLost:Connect(function(enter: boolean)
		if enter then
			submitCode()
		end
	end)
	input.Parent = box

	local button = Components.button(Text.Code.submit, "primary", submitCode)
	button.instance.Name = "Kullan"
	button.instance.AnchorPoint = Vector2.new(1, 0)
	button.instance.Position = UDim2.fromScale(1, 0)
	button.instance.Size = UDim2.fromOffset(SUBMIT_WIDTH, ROW_HEIGHT)
	button.instance.Parent = box

	local result = Components.label("", Theme.Fonts.bold, 13, Theme.Colors.textSoft)
	result.Name = "Sonuc"
	result.TextWrapped = true
	result.TextTruncate = Enum.TextTruncate.None
	result.TextYAlignment = Enum.TextYAlignment.Top
	result.Size = UDim2.new(1, 0, 0, RESULT_HEIGHT)
	result.LayoutOrder = 6
	result.Visible = false
	result.Parent = parent

	codeMark = mark
	codeBox = box
	codeInput = input
	codeButton = button
	codeResult = result
end

local function setOpen(value: boolean, quiet: boolean?)
	local frame, scale, cover = card, cardScale, catcher
	if not frame or not scale or not cover or open == value then
		return
	end
	open = value
	frame.Visible = value
	cover.Visible = value
	if not value then
		setCodeOpen(false)
	end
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
	frame.Size =
		UDim2.fromOffset(CARD_WIDTH, PAD * 2 + TITLE_HEIGHT + 8 + ROW_HEIGHT * ROW_COUNT + ROW_GAP * (ROW_COUNT - 1))
	frame.ZIndex = 10
	frame.Active = true -- karta dokunmak arkadaki örtüye geçmesin
	frame.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = frame

	local title = Components.label(Text.Sound.title, Theme.Fonts.title, 17, Theme.Colors.text)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD, PAD)
	title.Size = UDim2.new(1, -PAD * 2, 0, TITLE_HEIGHT)
	title.Parent = frame

	local rowsFrame = Instance.new("Frame")
	rowsFrame.Name = "Satirlar"
	rowsFrame.BackgroundTransparency = 1
	rowsFrame.Position = UDim2.fromOffset(PAD, PAD + TITLE_HEIGHT + 8)
	rowsFrame.Size = UDim2.new(1, -PAD * 2, 0, ROW_HEIGHT * ROW_COUNT + ROW_GAP * (ROW_COUNT - 1))
	Components.listLayout(rowsFrame, Enum.FillDirection.Vertical, ROW_GAP)
	rowsFrame.Parent = frame

	rows.music = makeRow("music", Text.Sound.music, 1, rowsFrame)
	rows.sfx = makeRow("sfx", Text.Sound.sfx, 2, rowsFrame)
	rows.rush = makeRow("rush", Text.Sound.rush, 3, rowsFrame)
	makeCode(rowsFrame)

	frame.Parent = screen
	card = frame
	cardScale = scale
	catcher = cover
	list = rowsFrame
	subscription = SoundController.changed.connect(refresh)
	resultConnection = Net.event("CodeResult").OnClientEvent:Connect(onCodeResult)
	layout()
	refresh()
end

--- Kaldırır (test/yeniden kurulum için).
function SoundMenu.destroy()
	local connection = subscription
	if connection then
		connection.disconnect()
	end
	subscription = nil
	local results = resultConnection
	if results then
		results:Disconnect()
	end
	resultConnection = nil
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
	list = nil
	codeMark = nil
	codeBox = nil
	codeInput = nil
	codeButton = nil
	codeResult = nil
	codeOpen = false
	codeReady = 0
	speaker = nil
	table.clear(rows)
	open = false
	shownGlyph = ""
end

return SoundMenu
