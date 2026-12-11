--!strict
-- İlk dakika rehberi kartı: yeni oyuncuya sıradaki adımı gösteren küçük beyaz kart. Alt çubuğun hemen üstünde,
-- ipucu balonunun yerinde durur (ikisi aynı anda görünmez; Hud karar verir): üstte "Adım n/4" ve dört kısa ilerleme
-- çizgisi, altında tek cümle, sağda "Atla". Cümleye dokunmak adımın yerini açar (Galeri, haritada yeni hat, Hatlar);
-- adımın düğmesini alt çubukta Hud vurgular. Adım sunucudan gelir (PlayerState.tutorialStep: gerçek durumdan, yani
-- satın alma, hat açma ve atamayla kendiliğinden ilerler). Bir panel ya da hat seçimi açıkken kart gizlenir, kapanınca
-- geri gelir. Rehber bitince (State'te "active" → "done") kısa bir kutlama bildirimi gösterilir; başlangıç ödülünü
-- sunucu verir. Kartı Hud kurar (mount) ve her durumda günceller (update).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local TutorialFlow = require(Shared:WaitForChild("Util"):WaitForChild("TutorialFlow"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Router = require(script.Parent.Router)
local Signal = require(script.Parent.Signal)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Controllers = script.Parent.Parent.Controllers
local Notifications = require(Controllers.Notifications)
local Store = require(Controllers.Store)

type Widgets = {
	card: Frame,
	scale: UIScale,
	stepLabel: TextLabel,
	segments: { Frame },
	message: TextButton,
	skip: Components.Button,
}

local MAX_WIDTH = 420
local MIN_WIDTH = 240
local SIDE_MARGIN = 24 -- ekranın iki yanındaki boşluğun toplamı
local PAD = 12 -- kartın iç boşluğu
local HEAD_HEIGHT = 18 -- "Adım n/4" satırı
local HEAD_GAP = 4
local SKIP_WIDTH = 72
local SKIP_HEIGHT = 40 -- dokunmaya rahat
local SKIP_GAP = 10 -- cümle ile "Atla" arası
local MESSAGE_SIZE = 15
local MESSAGE_MIN = 20
local SEGMENT_WIDTH = 16 -- ilerleme çizgileri
local SEGMENT_HEIGHT = 4
local SEGMENT_GAP = 4
local ENTER_SCALE = 0.96 -- kart bu ölçekten açılır
local STEP_POP = 1.03 -- yeni adımda kısa büyüme

local TutorialCard = {}

--- Oyuncu "Atla"ya dokununca ateşlenir (Hud ipucu balonunu ve alt çubuğu yeniden çizer).
local changed: Signal.Signal<()> = Signal.new()
TutorialCard.changed = changed

local widgets: Widgets? = nil
local screenGui: ScreenGui? = nil
local connections: { RBXScriptConnection } = {}
local currentStep = 0 -- kartın şu an gösterdiği adım (0: rehber yok)
local filledStep = 0 -- kartın yazıları en son bu adımla dolduruldu
local skipRequested = false -- "Atla"ya dokunuldu: sunucu rehberi kapatana kadar kart gizli kalır
local lastStatus: Types.TutorialStatus? = nil

-- ---------------------------------------------------------------- kart

-- Kartı ekrana ve yazıya göre boyutlar: cümle Components.fitText ile ölçülür (sarılan yazı kesilmesin)
local function layout()
	local w, screen = widgets, screenGui
	if not w or not screen then
		return
	end
	local width = math.clamp(screen.AbsoluteSize.X - SIDE_MARGIN, MIN_WIDTH, MAX_WIDTH)
	local textWidth = width - PAD * 2 - SKIP_WIDTH - SKIP_GAP
	Components.fitText(w.message, textWidth, 0, 0, MESSAGE_MIN)
	local textHeight = w.message.Size.Y.Offset
	w.message.Size = UDim2.fromOffset(textWidth, textHeight) -- cümlenin bütün alanı dokunulabilir
	local height = math.max(PAD * 2 + HEAD_HEIGHT + HEAD_GAP + textHeight, PAD * 2 + SKIP_HEIGHT)
	w.card.Size = UDim2.fromOffset(width, height)
end

-- Adımın yazıları ve ilerleme çizgileri: geçilen adımlar yeşil, sıradaki koyu, kalanlar soluk
local function fill(step: number)
	local w = widgets
	if not w then
		return
	end
	w.stepLabel.Text = Text.fill(Text.Tutorial.step, { n = step, total = TutorialFlow.STEPS })
	w.message.Text = Text.Tutorial.steps[step] or ""
	for index, segment in w.segments do
		local color = Theme.Colors.disabled
		if index < step then
			color = Theme.Colors.buy
		elseif index == step then
			color = Theme.Colors.money
		end
		segment.BackgroundColor3 = color
	end
	layout()
end

local function setShown(show: boolean)
	local w = widgets
	if not w or w.card.Visible == show then
		return
	end
	w.card.Visible = show
	if show then
		w.scale.Scale = ENTER_SCALE
		Components.tween(w.scale, Theme.Tween.open, { Scale = 1 })
	end
end

-- Rehber bu durumda bitti mi ("active" → "done")? Bittiyse kutlama bildirimi (atlamada bildirim yok)
local function celebrate(state: Types.PlayerState)
	if lastStatus == "active" and state.tutorial == "done" then
		local amount = Format.money(Config.TUTORIAL_REWARD)
		Notifications.show(Text.fill(Text.Tutorial.done, { amount = amount }), "success")
	end
	lastStatus = state.tutorial
end

-- Cümleye dokunuldu: adımın yerini aç (4. adımda bekleniyor, açılacak yer yok)
local function onMessage()
	local target, arg = TutorialFlow.target(currentStep)
	if target then
		Router.open(target, arg)
	end
end

local function onSkip()
	if skipRequested or currentStep == 0 then
		return
	end
	skipRequested = true
	currentStep = 0
	Store.send("SkipTutorial")
	setShown(false)
	changed.fire()
end

-- ---------------------------------------------------------------- dış kapı

--- Kartı duruma göre günceller. `allowed` false ise (panel ya da hat seçimi açık) kart gizlenir. Rehberin sıradaki
--- adımını döndürür (rehber sürmüyorsa ya da "Atla"ya dokunulduysa 0): Hud bu adımın düğmesini vurgular.
function TutorialCard.update(state: Types.PlayerState?, allowed: boolean): number
	local step = 0
	if state then
		celebrate(state)
		if state.tutorial ~= "active" then
			skipRequested = false -- sunucu rehberi kapattı (bitti ya da atlandı)
		elseif not skipRequested then
			step = math.clamp(state.tutorialStep, 0, TutorialFlow.STEPS)
		end
	end
	currentStep = step
	if step > 0 and step ~= filledStep then
		filledStep = step
		fill(step)
		local w = widgets
		if w and w.card.Visible and allowed then
			Components.pop(w.scale, STEP_POP)
		end
	end
	setShown(step > 0 and allowed)
	return step
end

--- Kartı kurar: `anchor`ın (alt çubuk) hemen üstünde, ortada durur; genişliği ekrana (`screen`) sığdırılır.
function TutorialCard.mount(anchor: GuiObject, screen: ScreenGui)
	if widgets then
		return
	end
	local card = Components.card("Rehber")
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.new(0.5, 0, 0, -10)
	card.Size = UDim2.fromOffset(MAX_WIDTH, PAD * 2 + SKIP_HEIGHT) -- yazı gelince layout boyutlar
	card.Active = true -- karta dokunmak arkadaki haritaya geçmesin
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card
	Components.accentBar(card, Theme.Colors.info) -- üst kenarda camgöbeği neon şerit

	-- üst satır: "Adım n/4" ve dört ilerleme çizgisi
	local head = Instance.new("Frame")
	head.Name = "Ust"
	head.BackgroundTransparency = 1
	head.Position = UDim2.fromOffset(PAD, PAD)
	head.Size = UDim2.new(1, -(PAD * 2 + SKIP_WIDTH + SKIP_GAP), 0, HEAD_HEIGHT)
	local headLayout = Components.listLayout(head, Enum.FillDirection.Horizontal, 8)
	headLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	head.Parent = card

	local stepLabel = Components.inlineLabel("", Theme.Fonts.title, 13, Theme.Colors.info)
	stepLabel.Name = "Adim"
	stepLabel.LayoutOrder = 1
	stepLabel.Parent = head

	local track = Instance.new("Frame")
	track.Name = "Ilerleme"
	track.BackgroundTransparency = 1
	track.Size =
		UDim2.fromOffset(SEGMENT_WIDTH * TutorialFlow.STEPS + SEGMENT_GAP * (TutorialFlow.STEPS - 1), SEGMENT_HEIGHT)
	track.LayoutOrder = 2
	Components.listLayout(track, Enum.FillDirection.Horizontal, SEGMENT_GAP)
	track.Parent = head
	local segments: { Frame } = {}
	for index = 1, TutorialFlow.STEPS do
		local segment = Instance.new("Frame")
		segment.Name = `Cizgi{index}`
		segment.BackgroundColor3 = Theme.Colors.disabled
		segment.BorderSizePixel = 0
		segment.Size = UDim2.fromOffset(SEGMENT_WIDTH, SEGMENT_HEIGHT)
		segment.LayoutOrder = index
		Components.corner(segment, UDim.new(1, 0))
		segment.Parent = track
		table.insert(segments, segment)
	end

	-- tek cümle: dokununca adımın yeri açılır; boyu yazıya göre (layout)
	local message = Instance.new("TextButton")
	message.Name = "Mesaj"
	message.AutoButtonColor = false
	message.BackgroundTransparency = 1
	message.BorderSizePixel = 0
	message.Font = Theme.Fonts.bold
	message.TextSize = MESSAGE_SIZE
	message.TextColor3 = Theme.Colors.text
	message.TextWrapped = true
	message.TextXAlignment = Enum.TextXAlignment.Left
	message.TextYAlignment = Enum.TextYAlignment.Top
	message.Text = ""
	message.Position = UDim2.fromOffset(PAD, PAD + HEAD_HEIGHT + HEAD_GAP)
	message.Size = UDim2.fromOffset(0, MESSAGE_MIN)
	message.Activated:Connect(onMessage)
	message.Parent = card

	local skip = Components.button(Text.Tutorial.skip, "ghost", onSkip)
	skip.instance.Name = "Atla"
	skip.instance.AnchorPoint = Vector2.new(1, 0.5)
	skip.instance.Position = UDim2.new(1, -PAD, 0.5, 0)
	skip.instance.Size = UDim2.fromOffset(SKIP_WIDTH, SKIP_HEIGHT)
	skip.instance.Parent = card

	card.Parent = anchor
	widgets = {
		card = card,
		scale = scale,
		stepLabel = stepLabel,
		segments = segments,
		message = message,
		skip = skip,
	}
	screenGui = screen
	-- dar ekranda kart ekrandan taşmasın, cümle yeniden sarılsın
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
end

--- Kartı kaldırır (test/yeniden kurulum için).
function TutorialCard.destroy()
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
	currentStep = 0
	filledStep = 0
	skipRequested = false
	lastStatus = nil
end

return TutorialCard
