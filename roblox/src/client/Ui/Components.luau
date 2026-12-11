--!strict
-- Ortak arayüz parçaları: kart, hap, yazı, düğme, yuvarlak düğme, düz şekilli simgeler, kaydırmalı liste,
-- ilerleme çubuğu ve küçük canlandırmalar. Görünüm "neon gece": koyu lacivert cam kartlar (2 px parlayan kenar,
-- üstten aydınlık renk geçişi), kalın renkli düğmeler (3 px koyu kenar, altta koyu "dudak" ile üç boyutlu görünüm,
-- koyu yazı çizgisi), basınca 0.92'ye küçülüp yaylanarak geri gelme, fareyle üstüne gelince 1.05.
-- Düğmeye dokununca yumuşak bir "tok" çalar (Ui/Sfx; aynı anda panel sesi gibi başka bir efekt çalarsa dokunuş sesi o
-- efektin içinde kaybolur, SoundController karar verir).
-- Canlandırmalar (parıltı süpürmesi, nefes alma, rozet zıplaması, gökkuşağı kenar) tek bir ortak döngüde, saniyede en
-- çok 30 kez güncellenir; her öğe için ayrı döngü ya da her karede yeni örnek yok. Silinen öğe döngüden kendiliğinden
-- düşer (Destroying).
-- Sonraki adımlar için yardımcılar: Components.moneyTarget() (para hapındaki madeni paranın ekrandaki yeri),
-- Components.moneyLanded (para hapına "para geldi" vuruşu), Components.punch / pulse / shine / bounce / badge.
-- Yardımcılar örneği ebeveynlemez: çağıran boyutu/konumu ayarlar, Parent'ı en son verir.

local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local Sfx = require(script.Parent.Sfx)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Components = {}

export type ButtonStyle =
	"primary"
	| "secondary"
	| "danger"
	| "success"
	| "ghost"
	| "gold"
	| "info"
	| "rebirth"
	| "pass"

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

export type Shine = {
	frame: Frame,
	set: (on: boolean) -> (),
}

type StyleColors = { fill: Color3, edge: Color3, text: Color3, shine: boolean, rainbow: boolean }

local CLICK_COOLDOWN = 0.25 -- aynı düğmeye art arda dokunma koruması (sn)
local HOVER_TINT = 0.08 -- üstüne gelince zemin bu oranda açılır
local PRESS_SHADE = 0.12 -- basılıyken koyulaşır
local PRESS_SCALE = 0.92 -- basınca küçülür (bırakınca yaylanarak 1'e döner)
local HOVER_SCALE = 1.05 -- fareyle üstüne gelince (yalnız masaüstü; dokunmatikte "üstünde" durumu kalmaz)
local LIP = 0.19 -- düğmenin altındaki koyu "dudak" (boyun oranı): üç boyutlu görünüm
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local CIRCLE = UDim.new(1, 0)
local ANIM_STEP = 1 / 30 -- ortak canlandırma döngüsü en çok saniyede 30 kez
local SHINE_SWEEP = 0.7 -- parıltı şeridinin bir uçtan öbürüne geçişi (sn)
local SHINE_PERIOD = 2.6 -- iki parıltı arası (sn)
local RAINBOW_SPEED = 90 -- gökkuşağı kenarın dönüşü (derece/sn)
local HOP_PERIOD = 2.2 -- rozet zıplamaları arası (sn)
local HOP_TIME = 0.32 -- bir zıplamanın süresi (sn)
local HOP_HEIGHT = 0.32 -- zıplamada ölçek artışı

-- Renk geçişleri (UIGradient rengi zeminle çarpılır: gri tonlar zemini koyulaştırır; renkler Theme'de kalır)
local function greys(points: { { number } }): ColorSequence
	local keys: { ColorSequenceKeypoint } = {}
	for _, point in points do
		local v = point[2]
		table.insert(keys, ColorSequenceKeypoint.new(point[1], Color3.new(v, v, v)))
	end
	return ColorSequence.new(keys)
end

-- düğme: üstte aydınlık, ortada hafif koyulaşma, altta keskin koyu dudak
local BUTTON_FACE = greys({ { 0, 1 }, { 0.45, 0.93 }, { 1 - LIP - 0.01, 0.86 }, { 1 - LIP, 0.6 }, { 1, 0.52 } })
-- yuvarlak düğme ve hap: yumuşak parlaklık
local GLOSS = greys({ { 0, 1 }, { 0.5, 0.9 }, { 1, 0.74 } })
-- kart: üstten aydınlık cam
local GLASS = greys({ { 0, 1 }, { 0.3, 0.9 }, { 1, 0.72 } })
-- parıltı şeridi: ortasında yarı saydam beyaz bant
local SHINE_BAND = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.4, 1),
	NumberSequenceKeypoint.new(0.5, 0.45),
	NumberSequenceKeypoint.new(0.6, 1),
	NumberSequenceKeypoint.new(1, 1),
})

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

-- ---------------------------------------------------------------- ortak canlandırma döngüsü

-- sahip örnek → adım işlevi (şimdiki zamanla çağrılır). Döngü yalnız kayıt varken bağlıdır.
local animations: { [Instance]: ((now: number) -> ())? } = {}
local watched: { [Instance]: boolean } = {}
local animationCount = 0
local animationLoop: RBXScriptConnection? = nil
local lastStep = -math.huge

local function stepAnimations()
	local now = os.clock()
	if now - lastStep < ANIM_STEP then
		return
	end
	lastStep = now
	for _, step in animations do
		if step then
			step(now)
		end
	end
end

local function animate(owner: Instance, step: ((now: number) -> ())?)
	local had = animations[owner] ~= nil
	animations[owner] = step
	if step and not had then
		animationCount += 1
		if not watched[owner] then
			watched[owner] = true
			owner.Destroying:Connect(function()
				watched[owner] = nil
				if animations[owner] then
					animations[owner] = nil
					animationCount -= 1
				end
			end)
		end
	elseif not step and had then
		animationCount -= 1
	end
	if animationCount > 0 and not animationLoop then
		animationLoop = RunService.Heartbeat:Connect(stepAnimations)
	elseif animationCount <= 0 then
		animationCount = 0
		local loop = animationLoop
		if loop then
			loop:Disconnect()
			animationLoop = nil
		end
	end
end

-- ---------------------------------------------------------------- temel parçalar

function Components.corner(parent: GuiObject, radius: UDim?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or Theme.RADIUS
	corner.Parent = parent
	return corner
end

--- Kenar çizgisi (varsayılan: 2 piksel, koyu lacivert kenar).
function Components.stroke(parent: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border -- yazıya değil çerçeveye
	stroke.Thickness = thickness or Theme.STROKE
	stroke.Color = color or Theme.Colors.stroke
	stroke.Parent = parent
	return stroke
end

--- Yazının çevresine koyu çizgi (başlık, düğme ve hap yazıları koyu zeminde ya da renkli düğmede okunsun).
function Components.textStroke(label: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Name = "YaziCizgisi"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual -- yazı nesnesinde yazının çevresi
	stroke.Thickness = thickness or Theme.TEXT_STROKE
	stroke.Color = color or Theme.Colors.textStroke
	stroke.Transparency = 0.15
	stroke.Parent = label
	return stroke
end

--- Renk geçişi: ColorSequence ya da iki renk (üst → alt; Rotation 90 dikey).
function Components.gradient(parent: GuiObject | UIStroke, color: ColorSequence, rotation: number?): UIGradient
	local gradient = Instance.new("UIGradient")
	gradient.Color = color
	gradient.Rotation = rotation or 90
	gradient.Parent = parent
	return gradient
end

--- Üstten aydınlık parlaklık (zemin rengini aşağı doğru koyulaştırır).
function Components.gloss(parent: GuiObject): UIGradient
	return Components.gradient(parent, GLOSS)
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

--- Rengi siyaha doğru koyulaştırır (0: aynı, 1: siyah). Basma durumu ve koyu kenarlar için.
function Components.shade(color: Color3, amount: number): Color3
	if amount <= 0 then
		return color
	end
	return color:Lerp(BLACK, amount)
end

--- Rengi beyaza doğru açar (0: aynı, 1: beyaz). Üstüne gelme ve parlayan kenarlar için.
function Components.tint(color: Color3, amount: number): Color3
	if amount <= 0 then
		return color
	end
	return color:Lerp(WHITE, amount)
end

--- Verilen zeminde okunan simge/yazı rengi: açık zeminde (sarı, altın, camgöbeği…) koyu mürekkep, koyu zeminde beyaz.
function Components.inkOn(background: Color3): Color3
	local brightness = background.R * 0.299 + background.G * 0.587 + background.B * 0.114
	return if brightness > 0.56 then Theme.Colors.inkDark else Theme.Colors.white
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

--- Koyu lacivert kart. Renk verilmezse üst düzey "cam" kart: hafif saydam, 2 px parlayan kenar, üstten aydınlık;
--- renk verilirse (satır kartı, iç kutu) opak ve ince kenarlı.
function Components.card(name: string, color: Color3?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color or Theme.Colors.cream
	frame.BorderSizePixel = 0
	Components.corner(frame)
	if color then
		Components.stroke(frame, 1.5, Theme.Colors.stroke)
	else
		frame.BackgroundTransparency = Theme.GLASS
		local edge = Components.stroke(frame, Theme.STROKE, Theme.Colors.strokeStrong)
		edge.Transparency = 0.25
		Components.gradient(frame, GLASS)
	end
	return frame
end

--- Kartın üst kenarında parlayan renkli "neon tüp" (panel türünü renkle söyler; kartın yerleşimini değiştirmez).
function Components.accentBar(card: GuiObject, color: Color3, thickness: number?): Frame
	local tube = Instance.new("Frame")
	tube.Name = "NeonSerit"
	tube.BackgroundColor3 = color
	tube.BorderSizePixel = 0
	tube.AnchorPoint = Vector2.new(0.5, 0.5)
	tube.Position = UDim2.fromScale(0.5, 0)
	tube.Size = UDim2.new(1, -44, 0, thickness or 5)
	local found = card:FindFirstChildOfClass("UIPadding")
	if found then
		-- kartın dolgusu çocukları içeri iter: şerit yine kartın üst kenarında dursun
		local pad = found :: UIPadding
		local left, right = pad.PaddingLeft.Offset, pad.PaddingRight.Offset
		tube.Position = UDim2.new(0.5, (right - left) / 2, 0, -pad.PaddingTop.Offset)
		tube.Size = UDim2.new(1, left + right - 44, 0, thickness or 5)
	end
	tube.ZIndex = card.ZIndex + 1
	Components.corner(tube, CIRCLE)
	local glow = Components.stroke(tube, 2, Components.tint(color, 0.35))
	glow.Transparency = 0.55
	tube.Parent = card
	return tube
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

--- Hap biçimli kutu: tam yuvarlak uçlu koyu cam, parlayan kenar, genişliği içeriğine göre. Çocuklar yatay dizilir
--- (LayoutOrder sırasıyla, dikeyde ortalı); boyları piksel olmalı.
function Components.pill(name: string, height: number, gap: number): (Frame, UIListLayout)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Theme.Colors.cream
	frame.BackgroundTransparency = Theme.GLASS
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromOffset(0, height)
	frame.AutomaticSize = Enum.AutomaticSize.X
	Components.corner(frame, CIRCLE)
	local edge = Components.stroke(frame, Theme.STROKE, Theme.Colors.strokeStrong)
	edge.Transparency = 0.2
	Components.gradient(frame, GLOSS)
	local layout = Components.listLayout(frame, Enum.FillDirection.Horizontal, gap)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	local padding = Instance.new("UIPadding")
	local side = UDim.new(0, math.floor(height * 0.4))
	padding.PaddingLeft = side
	padding.PaddingRight = side
	padding.Parent = frame
	return frame, layout
end

-- ---------------------------------------------------------------- canlandırma yardımcıları

--- Parıltı süpürmesi: öğenin üstünden belli aralıklarla geçen yarı saydam beyaz şerit (köşeler öğeninkiyle aynı).
--- set(true) başlatır, set(false) gizler. Parlayan düğmeler (parası yeten satın alma, hazır rebirth) ve ilerleme
--- çubukları kullanır.
function Components.shine(target: GuiObject, radius: UDim?, period: number?): Shine
	local frame = Instance.new("Frame")
	frame.Name = "Parlama"
	frame.BackgroundColor3 = WHITE
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	local found = target:FindFirstChildOfClass("UIPadding")
	if found then
		local pad = found :: UIPadding
		-- öğenin dolgusu çocukları içeri iter: şerit yine bütün öğeyi örtsün
		local left, top = pad.PaddingLeft.Offset, pad.PaddingTop.Offset
		frame.Position = UDim2.fromOffset(-left, -top)
		frame.Size = UDim2.new(1, left + pad.PaddingRight.Offset, 1, top + pad.PaddingBottom.Offset)
	end
	frame.ZIndex = 5
	frame.Visible = false
	Components.corner(frame, radius or Theme.RADIUS_SMALL)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 20
	gradient.Transparency = SHINE_BAND
	gradient.Offset = Vector2.new(-1, 0)
	gradient.Parent = frame
	frame.Parent = target

	local every = period or SHINE_PERIOD
	local phase = math.random() * 0.4 -- yan yana düğmeler tam aynı anda parlamasın
	local lastX = -1
	local function step(now: number)
		local t = (now + phase) % every
		local x = if t < SHINE_SWEEP then -1 + 2 * t / SHINE_SWEEP else 1
		if x ~= lastX then
			lastX = x
			gradient.Offset = Vector2.new(x, 0)
		end
	end
	local on = false
	return {
		frame = frame,
		set = function(value: boolean)
			if value == on then
				return
			end
			on = value
			frame.Visible = value
			animate(frame, if value then step else nil)
		end,
	}
end

--- Nefes alma: UIScale 1 ile 1+amount arasında yavaşça büyüyüp küçülür (hazır rebirth düğmesi). Yalnız bu iş için
--- ayrılmış bir UIScale verin (basma tween'iyle çakışmasın).
function Components.pulse(scale: UIScale, on: boolean, amount: number?, period: number?)
	if not on then
		if animations[scale] then
			animate(scale, nil)
			scale.Scale = 1
		end
		return
	end
	local size = amount or 0.06
	local every = period or 1.2
	animate(scale, function(now: number)
		scale.Scale = 1 + size * (0.5 - 0.5 * math.cos(now / every * math.pi * 2))
	end)
end

--- Gökkuşağı renk geçişi (kenar ya da zemin): yavaşça döner. Mağaza geçişleri.
function Components.rainbow(parent: GuiObject | UIStroke): UIGradient
	local gradient = Components.gradient(parent, Theme.RAINBOW, 0)
	animate(gradient, function(now: number)
		gradient.Rotation = (now * RAINBOW_SPEED) % 360
	end)
	return gradient
end

--- Kazanç hissi: kısa büyüyüp yaylanarak geri dönme.
function Components.pop(scale: UIScale, amount: number)
	local tween = Components.tween(scale, Theme.Tween.popOut, { Scale = amount })
	tween.Completed:Connect(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed then
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
end

--- "Vuruş": pop'un adı (para hapı, kart, rozet). amount 1.1–1.25 arası canlı durur.
Components.punch = Components.pop

local function scaleOf(gui: GuiObject): UIScale
	local existing = gui:FindFirstChildOfClass("UIScale")
	if existing then
		return existing :: UIScale
	end
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	return scale
end

--- Esneyerek belirme (rozet, yeni öğe): küçükten büyüyüp esneyerek yerine oturur.
function Components.bounce(gui: GuiObject)
	local scale = scaleOf(gui)
	scale.Scale = 0.3
	Components.tween(scale, Theme.Tween.bounce, { Scale = 1 })
end

--- Rozet: görünür olunca esneyerek belirir, açık kaldıkça arada bir zıplar; gizlenince durur.
function Components.badge(gui: GuiObject, on: boolean)
	local scale = scaleOf(gui)
	local was = gui.Visible and animations[scale] ~= nil
	gui.Visible = on
	if on == was then
		return
	end
	if not on then
		animate(scale, nil)
		scale.Scale = 1
		return
	end
	Components.bounce(gui)
	local start = os.clock()
	local parked = true
	animate(scale, function(now: number)
		local age = now - start
		if age < 0.8 then
			return -- önce esneyerek belirme bitsin
		end
		local t = (age - 0.8) % HOP_PERIOD
		if t < HOP_TIME then
			parked = false
			scale.Scale = 1 + HOP_HEIGHT * math.sin(t / HOP_TIME * math.pi)
		elseif not parked then
			parked = true
			scale.Scale = 1
		end
	end)
end

-- ---------------------------------------------------------------- para hapı (sonraki adımların hedefi)

local moneyAnchor: GuiObject? = nil

--- Para hapına "para geldi" vuruşu: uçan paralar hapa varınca tutarla ateşlenir; Hud hapı vurur ve parlatır.
local moneyLanded: Signal.Signal<number> = Signal.new()
Components.moneyLanded = moneyLanded

--- Hud para hapındaki madeni parayı kaydeder (uçan paraların hedefi).
function Components.setMoneyTarget(gui: GuiObject?)
	moneyAnchor = gui
end

--- Para hapındaki madeni paranın merkezi, görüntü alanı pikseliyle (Camera:WorldToViewportPoint ile aynı uzay:
--- üst çubuk payı eklenmiş). Hap yoksa nil. ScreenGui içinde (IgnoreGuiInset = false) kullanmak için
--- GuiService:GetGuiInset() çıkarılır.
function Components.moneyTarget(): Vector2?
	local gui = moneyAnchor
	if not gui or not gui.Parent then
		return nil
	end
	local inset = GuiService:GetGuiInset()
	return gui.AbsolutePosition + gui.AbsoluteSize / 2 + inset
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
--- garage, passes, goals, rebirth, city, home, zoomIn, zoomOut, sound, mute, close (bilinmeyen tür: nokta). Renkler: simge ve oyuk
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

local C = Theme.Colors

-- Biçemler: dolgu, koyu kenar, yazı; parlayanlar (satın al, altın, rebirth, mağaza) parası yettiğinde/hazırken
-- üstünden parıltı geçer
local STYLE_COLORS: { [string]: StyleColors } = {
	primary = { fill = C.primary, edge = C.primaryDark, text = C.white, shine = true, rainbow = false },
	secondary = {
		fill = Color3.fromHex("#2A3778"),
		edge = Color3.fromHex("#5A74E0"),
		text = C.text,
		shine = false,
		rainbow = false,
	},
	danger = { fill = C.danger, edge = Color3.fromHex("#9E1427"), text = C.white, shine = false, rainbow = false },
	success = { fill = C.success, edge = Color3.fromHex("#06746A"), text = C.white, shine = false, rainbow = false },
	ghost = { fill = Color3.fromHex("#1B2457"), edge = C.stroke, text = C.text, shine = false, rainbow = false },
	gold = { fill = C.gold, edge = C.goldDark, text = C.white, shine = true, rainbow = false },
	info = { fill = C.navigate, edge = Color3.fromHex("#1A4CA8"), text = C.white, shine = false, rainbow = false },
	rebirth = { fill = C.rebirth, edge = Color3.fromHex("#5521AE"), text = C.white, shine = true, rainbow = false },
	pass = { fill = C.pass, edge = C.white, text = C.white, shine = true, rainbow = true },
}
local DISABLED_EDGE = Color3.fromHex("#1D2554")

local function isPress(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

--- Kalın renkli düğme: üstten aydınlık dolgu, altta koyu dudak, 3 px koyu kenar, koyu yazı çizgisi. Basınca 0.92'ye
--- küçülüp yaylanarak döner, fareyle üstüne gelince 1.05; devre dışı kalabilir. Yazı kutuya sığacak kadar küçülür.
--- "primary" (satın al), "gold", "rebirth" ve "pass" biçemlerinde, etkinken üstünden parıltı geçer.
function Components.button(text: string, style: ButtonStyle, onClick: () -> ()): Button
	local instance = Instance.new("TextButton")
	instance.Name = "Button"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.Text = text
	instance.Font = Theme.Fonts.title
	instance.TextScaled = true
	instance.TextWrapped = true
	instance.Size = UDim2.fromOffset(120, 44)
	Components.corner(instance, Theme.RADIUS_SMALL)
	local edge = Components.stroke(instance, Theme.STROKE_BOLD)
	local textEdge = Components.textStroke(instance)
	Components.gradient(instance, BUTTON_FACE)
	Components.textLimit(instance, 10, 18)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 9) -- alttaki dudağın üstünde dursun
	padding.Parent = instance
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	local enabled = true
	local currentStyle: ButtonStyle = style
	local lastClick = 0
	local hovered = false
	local pressed = false
	local shine: Shine? = nil
	local rainbow: UIGradient? = nil

	local function paint()
		local colors = STYLE_COLORS[currentStyle] or STYLE_COLORS.primary
		if enabled then
			local fill = colors.fill
			if pressed then
				fill = Components.shade(fill, PRESS_SHADE)
			elseif hovered then
				fill = Components.tint(fill, HOVER_TINT)
			end
			instance.BackgroundColor3 = fill
			instance.TextColor3 = colors.text
			edge.Color = colors.edge
			textEdge.Transparency = 0.15
		else
			instance.BackgroundColor3 = C.disabled
			instance.TextColor3 = C.disabledText
			edge.Color = DISABLED_EDGE
			textEdge.Transparency = 0.7
		end
		local wantsRainbow = enabled and colors.rainbow
		if wantsRainbow and not rainbow then
			rainbow = Components.rainbow(edge)
		elseif not wantsRainbow and rainbow then
			local old = rainbow
			rainbow = nil
			if old then
				old:Destroy()
			end
		end
		local wantsShine = enabled and colors.shine
		local sweep = shine
		if wantsShine and not sweep then
			sweep = Components.shine(instance, Theme.RADIUS_SMALL)
			shine = sweep
		end
		if sweep then
			sweep.set(wantsShine)
		end
	end
	paint()

	local function settle()
		Components.tween(scale, Theme.Tween.popBack, { Scale = if hovered and enabled then HOVER_SCALE else 1 })
	end

	instance.MouseEnter:Connect(function()
		hovered = true
		paint()
		if enabled and not pressed then
			Components.tween(scale, Theme.Tween.hover, { Scale = HOVER_SCALE })
		end
	end)
	instance.MouseLeave:Connect(function()
		hovered = false
		pressed = false
		paint()
		settle()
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
			settle()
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
				if not value then
					scale.Scale = 1
				end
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

--- Yuvarlak simge düğmesi: koyu lacivert daire, camgöbeği parlayan kenar, açık simge; `color` verilirse o renkte dolu
--- daire, beyaz simge, koyu kenar (ör. kırmızı kapat). İçine Components.glyph konabilir (oyukları zeminle birlikte
--- boyanır). Basınca küçülüp yaylanarak döner, art arda dokunulabilir. Boyutu çağıran verir.
function Components.roundButton(icon: string, onClick: () -> (), color: Color3?): TextButton
	local base = color or C.cream
	local instance = Instance.new("TextButton")
	instance.Name = "RoundButton"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.BackgroundColor3 = base
	instance.Text = icon
	instance.Font = Theme.Fonts.title
	instance.TextColor3 = C.text
	instance.TextScaled = true
	instance.Size = UDim2.fromOffset(44, 44)
	Components.corner(instance, CIRCLE)
	local stroke = Components.stroke(instance, 2.5, if color then Components.shade(color, 0.45) else C.glow)
	stroke.Transparency = if color then 0 else 0.3
	Components.gradient(instance, GLOSS)
	Components.textLimit(instance, 12, 24)
	Components.padding(instance, 11)
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	local hovered = false
	local pressed = false
	local ink = if color then C.white else C.text

	local function paint()
		local background = base
		if pressed then
			background = Components.shade(base, PRESS_SHADE)
		elseif hovered then
			background = Components.tint(base, HOVER_TINT)
		end
		instance.BackgroundColor3 = background
		if not color then
			stroke.Transparency = if hovered or pressed then 0 else 0.3
		end
		local glyph = instance:FindFirstChild(GLYPH_NAME)
		if glyph then
			Components.paintGlyph(glyph :: Frame, ink, background)
		end
	end
	-- simge düğme kurulduktan sonra eklenir: eklenince bu düğmenin renkleriyle boyanır
	instance.ChildAdded:Connect(function(child: Instance)
		if child.Name == GLYPH_NAME then
			paint()
		end
	end)

	instance.MouseEnter:Connect(function()
		hovered = true
		paint()
		if not pressed then
			Components.tween(scale, Theme.Tween.hover, { Scale = HOVER_SCALE })
		end
	end)
	instance.MouseLeave:Connect(function()
		hovered = false
		pressed = false
		paint()
		Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
	end)
	instance.InputBegan:Connect(function(input: InputObject)
		if isPress(input) then
			pressed = true
			paint()
			Components.tween(scale, Theme.Tween.fast, { Scale = PRESS_SCALE })
		end
	end)
	instance.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			pressed = false
			if input.UserInputType == Enum.UserInputType.Touch then
				hovered = false
			end
			paint()
			Components.tween(scale, Theme.Tween.popBack, { Scale = if hovered then HOVER_SCALE else 1 })
		end
	end)
	instance.Activated:Connect(function()
		Sfx.play("tap")
		onClick()
	end)
	return instance
end

-- ---------------------------------------------------------------- liste, çubuk, boş durum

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
	frame.ScrollBarThickness = 5
	frame.ScrollBarImageColor3 = C.glow
	frame.ScrollBarImageTransparency = 0.4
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

--- İlerleme çubuğu (0..1): koyu oluk, üstten aydınlık renkli dolgu ve üstünden geçen parıltı. Değer değişmediyse
--- yeni geçiş başlatmaz (paneller her durumda set çağırır; Hedefler'de bu saniyede onlarca boşa geçiş demekti).
function Components.progress(color: Color3): Progress
	local frame = Instance.new("Frame")
	frame.Name = "Progress"
	frame.BackgroundColor3 = C.creamDark
	frame.BorderSizePixel = 0
	frame.Size = UDim2.new(1, 0, 0, 10)
	Components.corner(frame, CIRCLE)
	local groove = Components.stroke(frame, 1.5, C.stroke)
	groove.Transparency = 0.2
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	Components.corner(fill, CIRCLE)
	Components.gradient(fill, GLOSS)
	fill.Parent = frame
	local shine = Components.shine(fill, CIRCLE, 2.2)
	local shown = 0 -- dolgunun gittiği son değer
	return {
		instance = frame,
		set = function(fraction: number)
			local value = if fraction ~= fraction then 0 else math.clamp(fraction, 0, 1)
			if value == shown then
				return
			end
			shown = value
			shine.set(value > 0) -- boş çubukta parıltı döngüsü çalışmasın
			Components.tween(fill, Theme.Tween.slide, { Size = UDim2.fromScale(value, 1) })
		end,
	}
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
	local label = Components.label(message, Theme.Fonts.body, 18, C.textSoft)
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
