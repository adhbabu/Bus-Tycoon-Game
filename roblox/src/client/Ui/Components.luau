--!strict
-- Ortak arayüz parçaları: kart, hap, yazı, düğme, yuvarlak düğme, düz şekilli simgeler, kaydırmalı liste,
-- ilerleme çubuğu, küçük animasyonlar. Görünüm sade: düz renk, 1 piksellik soluk çizgi, gölge ve renk geçişi yok;
-- üstüne gelince ya da basınca zemin hafifçe koyulaşır. Düğmeye dokununca yumuşak bir "tok" çalar (Ui/Sfx; aynı
-- anda panel sesi gibi başka bir efekt çalarsa dokunuş sesi o efektin içinde kaybolur, SoundController karar verir).
-- Yardımcılar örneği ebeveynlemez: çağıran boyutu/konumu ayarlar, Parent'ı en son verir.

local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local Sfx = require(script.Parent.Sfx)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Components = {}

export type ButtonStyle = "primary" | "secondary" | "danger" | "success" | "ghost"

export type Button = {
	instance: TextButton,
	setText: (text: string) -> (),
	setEnabled: (enabled: boolean) -> (),
	setStyle: (style: ButtonStyle) -> (),
	isEnabled: () -> boolean,
}

export type Progress = {
	instance: Frame,
	set: (fraction: number) -> (),
}

type StyleColors = { background: Color3, text: Color3, outlined: boolean }

local CLICK_COOLDOWN = 0.25 -- aynı düğmeye art arda dokunma koruması (sn)
local HOVER_SHADE = 0.05 -- üstüne gelince zemin bu oranda koyulaşır
local PRESS_SHADE = 0.11 -- basılıyken
local PRESS_SCALE = 0.97
local BLACK = Color3.new(0, 0, 0)
local CIRCLE = UDim.new(1, 0)

-- Örnek başına çalışan tween: yenisi başlarken eskisi iptal edilir (zayıf tablo: örnek silinince düşer)
local activeTweens: { [Instance]: Tween } = setmetatable({}, { __mode = "k" }) :: any

--- Önceki tween'i iptal edip yenisini oynatır.
function Components.tween(instance: Instance, info: TweenInfo, goals: { [string]: any }): Tween
	local previous = activeTweens[instance]
	if previous then
		previous:Cancel()
	end
	local tween = TweenService:Create(instance, info, goals)
	activeTweens[instance] = tween
	tween:Play()
	return tween
end

function Components.corner(parent: GuiObject, radius: UDim?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or Theme.RADIUS
	corner.Parent = parent
	return corner
end

--- İnce çizgi (varsayılan: 1 piksel, soluk gri).
function Components.stroke(parent: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border -- yazıya değil çerçeveye
	stroke.Thickness = thickness or Theme.STROKE
	stroke.Color = color or Theme.Colors.stroke
	stroke.Parent = parent
	return stroke
end

function Components.padding(parent: GuiObject, pixels: number): UIPadding
	local padding = Instance.new("UIPadding")
	local value = UDim.new(0, pixels)
	padding.PaddingTop = value
	padding.PaddingBottom = value
	padding.PaddingLeft = value
	padding.PaddingRight = value
	padding.Parent = parent
	return padding
end

function Components.listLayout(parent: GuiObject, direction: Enum.FillDirection, gap: number): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, gap)
	layout.Parent = parent
	return layout
end

function Components.textLimit(label: TextLabel | TextButton, minSize: number, maxSize: number): UITextSizeConstraint
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	return constraint
end

function Components.aspect(parent: GuiObject, ratio: number): UIAspectRatioConstraint
	local constraint = Instance.new("UIAspectRatioConstraint")
	constraint.AspectRatio = ratio
	constraint.Parent = parent
	return constraint
end

--- Rengi siyaha doğru koyulaştırır (0: aynı, 1: siyah). Üstüne gelme ve basma durumları için.
function Components.shade(color: Color3, amount: number): Color3
	if amount <= 0 then
		return color
	end
	return color:Lerp(BLACK, amount)
end

--- Verilen zeminde okunan simge/yazı rengi: açık zeminde (sarı, turuncu…) koyu mürekkep, koyu zeminde beyaz.
function Components.inkOn(background: Color3): Color3
	local brightness = background.R * 0.299 + background.G * 0.587 + background.B * 0.114
	return if brightness > 0.56 then Theme.Colors.text else Theme.Colors.white
end

--- Yuvarlak renk noktası (hat rengi, bildirim türü, para). Boyut piksel.
function Components.dot(color: Color3, size: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Nokta"
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromOffset(size, size)
	Components.corner(frame, CIRCLE)
	return frame
end

--- Beyaz kart: yumuşak köşeli, ince çizgili; gölge yok.
function Components.card(name: string, color: Color3?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color or Theme.Colors.cream
	frame.BorderSizePixel = 0
	Components.corner(frame)
	Components.stroke(frame)
	return frame
end

--- Saydam zeminli yazı. Boyutu çağıran verir.
function Components.label(text: string, font: Enum.Font, size: number, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Text = text
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color or Theme.Colors.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Size = UDim2.new(1, 0, 0, size + 6)
	return label
end

--- Ekrana göre ölçeklenen yazı (TextScaled + sınırlar).
function Components.scaledLabel(text: string, font: Enum.Font, minSize: number, maxSize: number): TextLabel
	local label = Components.label(text, font, maxSize)
	label.TextScaled = true
	label.TextTruncate = Enum.TextTruncate.None
	Components.textLimit(label, minSize, maxSize)
	return label
end

--- Genişliği yazısına göre ayarlanan tek satırlık yazı (hap ve yatay dizilimler için).
--- Yazılı düğmeyi yazısına göre boyutlar. TextWrapped ile AutomaticSize XY birlikte Roblox'ta eni ilk sözcüğe göre
--- bırakabiliyor (yazının geri kalanı kesilir); bu yüzden boyut yazıdan ölçülür. `maxWidth` dolgular dahil en geniş
--- en, `padX`/`padY` iki yandaki dolguların toplamı, `minHeight` en az yükseklik (piksel).
function Components.fitText(button: TextButton, maxWidth: number, padX: number, padY: number, minHeight: number)
	local inner = math.max(maxWidth - padX, 1)
	local bounds = TextService:GetTextSize(button.Text, button.TextSize, button.Font, Vector2.new(inner, math.huge))
	button.AutomaticSize = Enum.AutomaticSize.None
	button.Size = UDim2.fromOffset(
		math.min(math.ceil(bounds.X) + padX + 2, maxWidth),
		math.max(minHeight, math.ceil(bounds.Y) + padY)
	)
end

function Components.inlineLabel(text: string, font: Enum.Font, size: number, color: Color3?): TextLabel
	local label = Components.label(text, font, size, color)
	label.TextTruncate = Enum.TextTruncate.None
	label.Size = UDim2.fromOffset(0, size + 6)
	label.AutomaticSize = Enum.AutomaticSize.X
	return label
end

--- Hap biçimli beyaz kutu: tam yuvarlak uçlu, ince çizgili, genişliği içeriğine göre. Çocuklar yatay dizilir
--- (LayoutOrder sırasıyla, dikeyde ortalı); boyları piksel olmalı.
function Components.pill(name: string, height: number, gap: number): (Frame, UIListLayout)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Theme.Colors.cream
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromOffset(0, height)
	frame.AutomaticSize = Enum.AutomaticSize.X
	Components.corner(frame, CIRCLE)
	Components.stroke(frame)
	local layout = Components.listLayout(frame, Enum.FillDirection.Horizontal, gap)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	local padding = Instance.new("UIPadding")
	local side = UDim.new(0, math.floor(height * 0.4))
	padding.PaddingLeft = side
	padding.PaddingRight = side
	padding.Parent = frame
	return frame, layout
end

-- ---------------------------------------------------------------- simgeler

-- Simgeler birkaç düz şekilden çizilir (kare tuval, oranlı ölçüler). "Ink" parçalar simgenin rengini, "Cut"
-- parçalar zeminin rengini alır (oyuk gibi görünür); paintGlyph ikisini ayrı ayrı boyar.
local GLYPH_NAME = "Simge"
local GLYPH_INK = "Ink"
local GLYPH_CUT = "Cut"
local SOFT = UDim.new(0, 3)
local TINY = UDim.new(0, 1)

local function piece(parent: Frame, role: string, x: number, y: number, w: number, h: number, radius: UDim): Frame
	local part = Instance.new("Frame")
	part.Name = role
	part.BorderSizePixel = 0
	part.Position = UDim2.fromScale(x, y)
	part.Size = UDim2.fromScale(w, h)
	part.ZIndex = if role == GLYPH_CUT then 2 else 1 -- oyuklar gövdenin üstünde
	Components.corner(part, radius)
	part.Parent = parent
	return part
end

local function ring(part: Frame, role: string, thickness: number)
	local stroke = Instance.new("UIStroke")
	stroke.Name = role
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = thickness
	stroke.Parent = part
end

local GLYPHS: { [string]: (canvas: Frame) -> () } = {
	-- galeri: yandan otobüs (gövde, pencere şeridi, iki teker)
	gallery = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.08, 0.22, 0.84, 0.46, SOFT)
		piece(canvas, GLYPH_CUT, 0.17, 0.32, 0.66, 0.14, TINY)
		for _, x in { 0.19, 0.61 } do
			local wheel = piece(canvas, GLYPH_INK, x, 0.58, 0.2, 0.2, CIRCLE)
			wheel.ZIndex = 3
			ring(wheel, GLYPH_CUT, 1.5)
		end
	end,
	-- hatlar: iki durak (haritadaki gibi açık daire, koyu halka) ve aralarında şerit
	lines = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.22, 0.43, 0.56, 0.14, TINY)
		for _, x in { 0.06, 0.6 } do
			local stop = piece(canvas, GLYPH_CUT, x, 0.33, 0.34, 0.34, CIRCLE)
			ring(stop, GLYPH_INK, 2)
		end
	end,
	-- filo: önden otobüs (ön cam, farlar, tekerler)
	fleet = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.22, 0.1, 0.56, 0.66, SOFT)
		piece(canvas, GLYPH_CUT, 0.3, 0.2, 0.4, 0.22, TINY)
		for _, x in { 0.3, 0.6 } do
			piece(canvas, GLYPH_CUT, x, 0.55, 0.1, 0.1, CIRCLE)
			piece(canvas, GLYPH_INK, x - 0.02, 0.72, 0.14, 0.16, TINY)
		end
	end,
	-- garaj: park levhası
	garage = function(canvas: Frame)
		local sign = piece(canvas, GLYPH_INK, 0.12, 0.12, 0.76, 0.76, SOFT)
		local letter = Instance.new("TextLabel")
		letter.Name = GLYPH_CUT
		letter.BackgroundTransparency = 1
		letter.BorderSizePixel = 0
		letter.Size = UDim2.fromScale(1, 1)
		letter.Font = Theme.Fonts.title
		letter.Text = Text.Icons.parking
		letter.TextScaled = true
		letter.ZIndex = 2
		letter.Parent = sign
	end,
	-- mağaza: alışveriş çantası (sap ve gövde)
	passes = function(canvas: Frame)
		local handle = piece(canvas, GLYPH_INK, 0.33, 0.12, 0.34, 0.36, CIRCLE)
		handle.BackgroundTransparency = 1
		ring(handle, GLYPH_INK, 2)
		local bag = piece(canvas, GLYPH_INK, 0.16, 0.32, 0.68, 0.56, SOFT)
		bag.ZIndex = 2
	end,
	-- hedefler: kupa (iki kulp, gövde, parıltı, sap ve taban)
	goals = function(canvas: Frame)
		for _, x in { 0.1, 0.62 } do
			local handle = piece(canvas, GLYPH_INK, x, 0.16, 0.28, 0.28, CIRCLE)
			handle.BackgroundTransparency = 1
			ring(handle, GLYPH_INK, 2)
		end
		local cup = piece(canvas, GLYPH_INK, 0.24, 0.1, 0.52, 0.44, SOFT)
		cup.ZIndex = 2 -- kulpların iç yarısı gövdenin altında kalsın
		local shine = piece(canvas, GLYPH_CUT, 0.36, 0.2, 0.1, 0.16, TINY)
		shine.ZIndex = 3
		piece(canvas, GLYPH_INK, 0.44, 0.52, 0.12, 0.2, TINY)
		piece(canvas, GLYPH_INK, 0.28, 0.72, 0.44, 0.14, TINY)
	end,
	-- rebirth: dönüş oku (açık halka; sağ üstte boşluk ve ok başı)
	rebirth = function(canvas: Frame)
		local loop = piece(canvas, GLYPH_INK, 0.16, 0.16, 0.68, 0.68, CIRCLE)
		loop.BackgroundTransparency = 1
		ring(loop, GLYPH_INK, 2.5)
		piece(canvas, GLYPH_CUT, 0.54, 0.06, 0.34, 0.3, TINY)
		local head = piece(canvas, GLYPH_INK, 0.5, 0.08, 0.22, 0.22, TINY)
		head.Rotation = 45
		head.ZIndex = 3
	end,
	-- şehir: harita iğnesi (yuvarlak baş, sivri uç, ortada delik)
	city = function(canvas: Frame)
		local tip = piece(canvas, GLYPH_INK, 0.35, 0.44, 0.3, 0.3, TINY)
		tip.Rotation = 45
		local head = piece(canvas, GLYPH_INK, 0.22, 0.08, 0.56, 0.56, CIRCLE)
		head.ZIndex = 2
		local hole = piece(canvas, GLYPH_CUT, 0.39, 0.25, 0.22, 0.22, CIRCLE)
		hole.ZIndex = 3
	end,
	-- garaja dön: ev (çatı, gövde, kapı)
	home = function(canvas: Frame)
		local roof = piece(canvas, GLYPH_INK, 0.3, 0.24, 0.4, 0.4, TINY)
		roof.Rotation = 45
		piece(canvas, GLYPH_INK, 0.24, 0.46, 0.52, 0.38, TINY)
		piece(canvas, GLYPH_CUT, 0.44, 0.62, 0.12, 0.22, TINY)
	end,
	zoomIn = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.18, 0.43, 0.64, 0.14, TINY)
		piece(canvas, GLYPH_INK, 0.43, 0.18, 0.14, 0.64, TINY)
	end,
	zoomOut = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.18, 0.43, 0.64, 0.14, TINY)
	end,
	-- ses: hoparlör (gövde ve koni) ve iki ses dalgası (halkaların sol yarısı oyukla örtülür)
	sound = function(canvas: Frame)
		for _, size in { 0.4, 0.72 } do
			local wave = piece(canvas, GLYPH_INK, 0.44 - size / 2, 0.5 - size / 2, size, size, CIRCLE)
			wave.BackgroundTransparency = 1
			ring(wave, GLYPH_INK, 2)
		end
		piece(canvas, GLYPH_CUT, 0, 0, 0.5, 1, TINY)
		local body = piece(canvas, GLYPH_INK, 0.08, 0.37, 0.18, 0.26, TINY)
		body.ZIndex = 3
		local cone = piece(canvas, GLYPH_INK, 0.22, 0.2, 0.2, 0.6, SOFT)
		cone.ZIndex = 3
	end,
	-- sessiz: hoparlör ve yanında çarpı
	mute = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.08, 0.37, 0.18, 0.26, TINY)
		piece(canvas, GLYPH_INK, 0.22, 0.2, 0.2, 0.6, SOFT)
		for _, angle in { 45, -45 } do
			local bar = piece(canvas, GLYPH_INK, 0.52, 0.45, 0.38, 0.1, TINY)
			bar.Rotation = angle
		end
	end,
	-- arkadaşlar: iki kişi (arkadaki küçük; öndekinin çevresinde ince oyuk, ikisi ayrı görünsün)
	friends = function(canvas: Frame)
		piece(canvas, GLYPH_INK, 0.56, 0.1, 0.28, 0.28, CIRCLE)
		piece(canvas, GLYPH_INK, 0.48, 0.44, 0.46, 0.36, UDim.new(0.5, 0))
		local head = piece(canvas, GLYPH_INK, 0.12, 0.18, 0.34, 0.34, CIRCLE)
		head.ZIndex = 3
		ring(head, GLYPH_CUT, 1.5)
		local body = piece(canvas, GLYPH_INK, 0.02, 0.56, 0.54, 0.38, UDim.new(0.5, 0))
		body.ZIndex = 3
		ring(body, GLYPH_CUT, 1.5)
	end,
	-- kapat: çarpı
	close = function(canvas: Frame)
		for _, angle in { 45, -45 } do
			local bar = piece(canvas, GLYPH_INK, 0.14, 0.44, 0.72, 0.12, TINY)
			bar.Rotation = angle
		end
	end,
}

--- Simgeyi yeniden boyar: ink çizgilere, cutout oyuklara (nil verilen renk olduğu gibi kalır).
function Components.paintGlyph(glyph: Frame, ink: Color3?, cutout: Color3?)
	for _, part in glyph:GetDescendants() do
		local color = if part.Name == GLYPH_CUT then cutout else ink
		if not color then
			continue
		end
		if part:IsA("UIStroke") then
			local stroke = part :: UIStroke
			stroke.Color = color
		elseif part:IsA("TextLabel") then
			local letter = part :: TextLabel
			letter.TextColor3 = color
		elseif part:IsA("Frame") then
			local shape = part :: Frame
			shape.BackgroundColor3 = color
		end
	end
end

--- Düz şekillerden küçük simge: ebeveynini doldurur, kare kalır ve ortalanır. Türler: gallery, lines, fleet,
--- garage, passes, goals, rebirth, city, home, zoomIn, zoomOut, sound, mute, friends, close (bilinmeyen tür: nokta). Renkler: simge ve oyuk
--- (zemin).
function Components.glyph(kind: string, ink: Color3?, cutout: Color3?): Frame
	local canvas = Instance.new("Frame")
	canvas.Name = GLYPH_NAME
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	canvas.Position = UDim2.fromScale(0.5, 0.5)
	canvas.Size = UDim2.fromScale(1, 1)
	Components.aspect(canvas, 1)
	local draw = GLYPHS[kind]
	if draw then
		draw(canvas)
	else
		piece(canvas, GLYPH_INK, 0.35, 0.35, 0.3, 0.3, CIRCLE)
	end
	Components.paintGlyph(canvas, ink or Theme.Colors.text, cutout or Theme.Colors.cream)
	return canvas
end

-- ---------------------------------------------------------------- düğmeler

local STYLE_COLORS: { [string]: StyleColors } = {
	primary = { background = Theme.Colors.primary, text = Theme.Colors.white, outlined = false },
	secondary = { background = Theme.Colors.cream, text = Theme.Colors.text, outlined = true },
	danger = { background = Theme.Colors.danger, text = Theme.Colors.white, outlined = false },
	success = { background = Theme.Colors.money, text = Theme.Colors.white, outlined = false },
	ghost = { background = Theme.Colors.creamDark, text = Theme.Colors.text, outlined = false },
}

local function isPress(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

--- Düz düğme: basınca hafifçe küçülüp koyulaşır, devre dışı kalabilir. Yazı kutuya sığacak kadar küçülür.
function Components.button(text: string, style: ButtonStyle, onClick: () -> ()): Button
	local instance = Instance.new("TextButton")
	instance.Name = "Button"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.Text = text
	instance.Font = Theme.Fonts.bold
	instance.TextScaled = true
	instance.TextWrapped = true
	instance.Size = UDim2.fromOffset(120, 44)
	Components.corner(instance, Theme.RADIUS_SMALL)
	local stroke = Components.stroke(instance)
	Components.textLimit(instance, 10, 17)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.Parent = instance
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	local enabled = true
	local currentStyle: ButtonStyle = style
	local lastClick = 0
	local hovered = false
	local pressed = false

	local function paint()
		if enabled then
			local colors = STYLE_COLORS[currentStyle] or STYLE_COLORS.primary
			local amount = if pressed then PRESS_SHADE elseif hovered then HOVER_SHADE else 0
			instance.BackgroundColor3 = Components.shade(colors.background, amount)
			instance.TextColor3 = colors.text
			stroke.Transparency = if colors.outlined then 0 else 1
		else
			instance.BackgroundColor3 = Theme.Colors.disabled
			instance.TextColor3 = Theme.Colors.disabledText
			stroke.Transparency = 1
		end
	end
	paint()

	instance.MouseEnter:Connect(function()
		hovered = true
		paint()
	end)
	instance.MouseLeave:Connect(function()
		hovered = false
		pressed = false
		paint()
	end)
	instance.InputBegan:Connect(function(input: InputObject)
		if enabled and isPress(input) then
			pressed = true
			paint()
			Components.tween(scale, Theme.Tween.fast, { Scale = PRESS_SCALE })
		end
	end)
	instance.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			pressed = false
			if input.UserInputType == Enum.UserInputType.Touch then
				hovered = false -- dokunmatikte "üstünde" durumu kalmasın
			end
			paint()
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
	instance.Activated:Connect(function()
		if not enabled then
			return
		end
		local now = os.clock()
		if now - lastClick < CLICK_COOLDOWN then
			return
		end
		lastClick = now
		Sfx.play("tap")
		onClick()
	end)

	return {
		instance = instance,
		setText = function(value: string)
			if instance.Text ~= value then
				instance.Text = value
			end
		end,
		setEnabled = function(value: boolean)
			if enabled ~= value then
				enabled = value
				pressed = false
				paint()
			end
		end,
		setStyle = function(value: ButtonStyle)
			if currentStyle ~= value then
				currentStyle = value
				paint()
			end
		end,
		isEnabled = function(): boolean
			return enabled
		end,
	}
end

--- Yuvarlak simge düğmesi: beyaz daire, ince çizgi, koyu simge. İçine Components.glyph konabilir (oyukları
--- zeminle birlikte boyanır). Basınca küçülür, art arda dokunulabilir. Boyutu çağıran verir.
function Components.roundButton(icon: string, onClick: () -> ()): TextButton
	local instance = Instance.new("TextButton")
	instance.Name = "RoundButton"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.BackgroundColor3 = Theme.Colors.cream
	instance.Text = icon
	instance.Font = Theme.Fonts.bold
	instance.TextColor3 = Theme.Colors.text
	instance.TextScaled = true
	instance.Size = UDim2.fromOffset(44, 44)
	Components.corner(instance, CIRCLE)
	local stroke = Components.stroke(instance)
	Components.textLimit(instance, 12, 24)
	Components.padding(instance, 11)
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	local hovered = false
	local pressed = false

	local function paint()
		local amount = if pressed then PRESS_SHADE elseif hovered then HOVER_SHADE else 0
		local background = Components.shade(Theme.Colors.cream, amount)
		instance.BackgroundColor3 = background
		stroke.Color = if hovered or pressed then Theme.Colors.strokeStrong else Theme.Colors.stroke
		local glyph = instance:FindFirstChild(GLYPH_NAME)
		if glyph then
			Components.paintGlyph(glyph :: Frame, nil, background)
		end
	end

	instance.MouseEnter:Connect(function()
		hovered = true
		paint()
	end)
	instance.MouseLeave:Connect(function()
		hovered = false
		pressed = false
		paint()
	end)
	instance.InputBegan:Connect(function(input: InputObject)
		if isPress(input) then
			pressed = true
			paint()
			Components.tween(scale, Theme.Tween.fast, { Scale = 0.94 })
		end
	end)
	instance.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			pressed = false
			if input.UserInputType == Enum.UserInputType.Touch then
				hovered = false
			end
			paint()
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
	instance.Activated:Connect(function()
		Sfx.play("tap")
		onClick()
	end)
	return instance
end

-- ---------------------------------------------------------------- liste, çubuk, animasyon

--- Dikey kaydırmalı liste (içerik boyu kendiliğinden). Satırlar LayoutOrder ile sıralanır.
function Components.scroll(gap: number): (ScrollingFrame, UIListLayout)
	local frame = Instance.new("ScrollingFrame")
	frame.Name = "List"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.CanvasSize = UDim2.new()
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ScrollBarThickness = 4
	frame.ScrollBarImageColor3 = Theme.Colors.textSoft
	frame.ScrollBarImageTransparency = 0.55
	frame.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	local layout = Components.listLayout(frame, Enum.FillDirection.Vertical, gap)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 4)
	padding.Parent = frame
	return frame, layout
end

--- İnce ilerleme çubuğu (0..1): düz iz, düz dolgu. Değer değişmediyse yeni geçiş başlatmaz (paneller her durumda
--- set çağırır; Hedefler'de bu saniyede onlarca boşa geçiş demekti).
function Components.progress(color: Color3): Progress
	local frame = Instance.new("Frame")
	frame.Name = "Progress"
	frame.BackgroundColor3 = Theme.Colors.creamDark
	frame.BorderSizePixel = 0
	frame.Size = UDim2.new(1, 0, 0, 8)
	Components.corner(frame, CIRCLE)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	Components.corner(fill, CIRCLE)
	fill.Parent = frame
	local shown = 0 -- dolgunun gittiği son değer
	return {
		instance = frame,
		set = function(fraction: number)
			local value = if fraction ~= fraction then 0 else math.clamp(fraction, 0, 1)
			if value == shown then
				return
			end
			shown = value
			Components.tween(fill, Theme.Tween.slide, { Size = UDim2.fromScale(value, 1) })
		end,
	}
end

--- Kazanç hissi: kısa büyüyüp geri dönme.
function Components.pop(scale: UIScale, amount: number)
	local tween = Components.tween(scale, Theme.Tween.popOut, { Scale = amount })
	tween.Completed:Connect(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed then
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
end

--- Boş durum: ortada yumuşak renkli yazı ve isteğe bağlı düğme.
function Components.emptyState(message: string, buttonText: string?, onClick: (() -> ())?): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Empty"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	local layout = Components.listLayout(frame, Enum.FillDirection.Vertical, 14)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	local label = Components.label(message, Theme.Fonts.body, 18, Theme.Colors.textSoft)
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Size = UDim2.new(0.86, 0, 0, 52)
	label.LayoutOrder = 1
	label.Parent = frame
	if buttonText and onClick then
		local button = Components.button(buttonText, "primary", onClick)
		button.instance.Size = UDim2.fromOffset(200, 46)
		button.instance.LayoutOrder = 2
		button.instance.Parent = frame
	end
	return frame
end

return Components
