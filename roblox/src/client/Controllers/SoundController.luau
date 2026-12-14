--!strict
-- Sesler (istemci): kısa efektler ve sakin arka plan müziği. Varlıklar ve efekt bölgeleri Shared/Sounds'ta.
--   * Efektler tek bir dosyadadır ("sprite"); her çalış havuzdan bir Sound alır ve dosyanın yalnız o parçasını çalar
--     (PlaybackRegionsEnabled + PlaybackRegion). Aynı anda çalan her efekt için ayrı Sound (en çok 8; dolarsa en eski
--     susar). Her efektin bir sıklık kapısı vardır (Sounds.throttle): gelir "dinn"i en çok 0,6 sn'de bir çalar,
--     art arda geldikçe kısılır, seyrekleşince tam sese döner; perdesi her çalışta biraz oynar (Sounds.pitch).
--   * Müzik ilk durum gelince (ayarlar bilinince) kısık sesle, yavaşça açılır ve döngüde çalar.
--   * Ayarlar (müzik, efektler) kayıttadır (Profile.settings; SetSetting isteği). Oyuncu değiştirince ses hemen
--     uyar; sunucunun onayı (yeni State) en çok 3 sn beklenir, gelmezse kayıttaki değere dönülür.
--   * Ne zaman ne çalar: düğmeye dokunuş "tap" (Ui/Components, Ui/Sfx üstünden), panel açılış/kapanış "open"/"close"
--     (Hud), kendi aracının sefer geliri "cash", sunucunun hata bildirimi "error". Satın alma, hat açma, hedef ve
--     rehber gibi sonuçlar sunucunun onayladığı durumdan çıkarılır (önceki State ile fark): yeni otobüs, garaj
--     büyütme ve ödül alma "purchase", yeni hat "arrival" (durak çanı), araç satışı "cash", kapanan hat "close"; yeni
--     tamamlanan hedef, biten rehber ya da büyüyen garaj binası "fanfare" (eylem sesiyle aynı anda geldiyse ondan biraz
--     sonra). Aynı karede
--     bir efekt çalarsa dokunuş sesi onun içinde kaybolur.
-- Varlık numarası 0 olan ses kurulmaz; ikisi de 0 ise denetleyici sessizce hiçbir şey yapmaz (ayarlar yine çalışır).

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Goals = require(Shared:WaitForChild("Util"):WaitForChild("Goals"))
local Net = require(Shared:WaitForChild("Net"))
local Settings = require(Shared:WaitForChild("Util"):WaitForChild("Settings"))
local Sounds = require(Shared:WaitForChild("Sounds"))
local Types = require(Shared:WaitForChild("Types"))

local Ui = script.Parent.Parent.Ui
local Sfx = require(Ui.Sfx)
local Signal = require(Ui.Signal)

local Store = require(script.Parent.Store)

local SoundController = {}

type Voice = {
	sound: Sound,
	busy: boolean,
	token: number,
	startedAt: number,
}

type Pending = {
	value: boolean,
	at: number, -- os.clock()
}

local FOLDER_NAME = "OyunSesleri"
local POOL_LIMIT = 8
local RELEASE_PAD = 0.05 -- bölge bittikten sonra Sound bu kadar sn daha meşgul sayılır
local MUSIC_DELAY = 1.5 -- ilk durumdan sonra müzik bu kadar bekleyip açılır
local PENDING_TIME = 3 -- yerel seçim, sunucunun onayı gelene kadar bu kadar sn geçerli
local DEFAULT_GAP = 0.05
local random = Random.new()
local FANFARE_DELAY = 0.55 -- eylem sesinden sonra kutlama (ikisi üst üste binmesin)

--- Ayarlar (müzik/efektler) değişince ateşlenir: Ui/SoundMenu düğmeleri yeniler.
local changed: Signal.Signal<()> = Signal.new()
SoundController.changed = changed

local spriteUri = Sounds.uri(Sounds.SPRITE_ID)
local musicUri = Sounds.uri(Sounds.MUSIC_ID)

local folder: Folder? = nil
local effectsGroup: SoundGroup? = nil
local music: Sound? = nil
local musicTween: Tween? = nil
local musicStarted = false -- ilk Play yapıldı (sonrakiler Resume)
local musicWanted = false -- müzik şu an açık olmalı mı (son applySettings kararı)
local musicReady = false -- ilk durum geldi ve bekleme bitti
local pool: { Voice } = {}
local gates: { [string]: Sounds.Gate } = {}
local counter = 0
local effectEpoch = 0 -- dokunuş dışı her efektte artar (bekleyen dokunuş sesi düşer)
local serverSettings: Types.Settings? = nil -- son State'teki ayarlar (ilk durum gelene kadar nil)
local pending: { [string]: Pending } = {}
local lastState: Types.PlayerState? = nil
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local lastApplied: Types.Settings? = nil

-- ---------------------------------------------------------------- ayarlar

local function current(key: Settings.Key): boolean
	local choice = pending[key]
	if choice and os.clock() - choice.at < PENDING_TIME then
		return choice.value
	end
	-- ilk durum gelmeden: varsayılan (müzik zaten ilk durumu bekler)
	return Settings.get(serverSettings or Settings.default(), key)
end

--- Şu an geçerli ayarlar (oyuncunun son seçimi, sunucu onaylamadıysa da birkaç saniye). Ses dışındaki anahtarlar da
--- (yoğun saat bildirimleri, otomatik dağıtım) burada: aynı istek ve aynı bekleyen seçim düzeni.
function SoundController.settings(): Types.Settings
	local now = Settings.default()
	for _, key in Settings.KEYS do
		Settings.apply(now, key, current(key))
	end
	return now
end

--- Ses varlıkları yüklü mü (en az biri)?
function SoundController.available(): boolean
	return spriteUri ~= nil or musicUri ~= nil
end

local function stopVoices()
	for _, voice in pool do
		voice.token += 1
		voice.busy = false
		voice.sound:Stop()
	end
end

local function fadeMusic(target: number, time: number, after: (() -> ())?)
	local sound = music
	if not sound then
		return
	end
	local previous = musicTween
	if previous then
		previous:Cancel()
	end
	local tween = TweenService:Create(
		sound,
		TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ Volume = target }
	)
	musicTween = tween
	if after then
		local callback = after
		tween.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed and musicTween == tween then
				callback()
			end
		end)
	end
	tween:Play()
end

-- Müziği ayara göre aç (yavaşça) ya da kapat (sönünce duraklar; yeniden açılınca kaldığı yerden sürer)
local function applyMusic(wanted: boolean)
	local sound = music
	if not sound then
		return
	end
	if wanted == musicWanted then
		return
	end
	musicWanted = wanted
	if wanted then
		if not musicStarted then
			musicStarted = true
			sound.Volume = 0
			sound:Play()
		elseif not sound.IsPlaying then
			sound:Resume()
		end
		fadeMusic(Sounds.MUSIC_VOLUME, Sounds.MUSIC_FADE_IN, nil)
	else
		fadeMusic(0, Sounds.MUSIC_FADE_OUT, function()
			if not musicWanted then
				sound:Pause()
			end
		end)
	end
end

local function applySettings()
	local now = SoundController.settings()
	local group = effectsGroup
	if group then
		group.Volume = if now.sfx then 1 else 0
	end
	if not now.sfx then
		stopVoices()
	end
	applyMusic(now.music and musicReady)
	local previous = lastApplied
	local differs = previous == nil
	if previous then
		for _, key in Settings.KEYS do
			if Settings.get(previous, key) ~= Settings.get(now, key) then
				differs = true
			end
		end
	end
	if differs then
		lastApplied = now
		changed.fire()
	end
end

--- Ayarı değiştirir: ses hemen uyar, istek sunucuya gider (kayda yazılır). Efektler açılınca kısa bir dokunuş sesi.
function SoundController.set(key: Settings.Key, value: boolean)
	pending[key] = { value = value, at = os.clock() }
	Store.send("SetSetting", key, value)
	applySettings()
	-- onay gelmezse süre dolunca kayıttaki değere dönülür
	task.delay(PENDING_TIME + 0.1, applySettings)
	if key == "sfx" and value then
		SoundController.play("tap")
	end
end

-- ---------------------------------------------------------------- efektler

local function newVoice(parent: Folder, uri: string): Voice
	local sound = Instance.new("Sound")
	sound.Name = "Efekt"
	sound.SoundId = uri
	sound.Looped = false
	sound.PlaybackRegionsEnabled = true
	sound.Volume = 0.3
	local group = effectsGroup
	if group then
		sound.SoundGroup = group
	end
	sound.Parent = parent
	local voice: Voice = { sound = sound, busy = false, token = 0, startedAt = 0 }
	return voice
end

-- Boş bir Sound; havuz doluysa en eski çalan susturulup o kullanılır
local function acquire(): Voice?
	for _, voice in pool do
		if not voice.busy then
			return voice
		end
	end
	local parent, uri = folder, spriteUri
	if not parent or not uri then
		return nil
	end
	if #pool < POOL_LIMIT then
		local voice = newVoice(parent, uri)
		table.insert(pool, voice)
		return voice
	end
	local oldest: Voice? = nil
	for _, voice in pool do
		if not oldest or voice.startedAt < oldest.startedAt then
			oldest = voice
		end
	end
	return oldest
end

local function playNow(name: string, scale: number)
	local region = Sounds.region(name)
	if not region or not current("sfx") then
		return
	end
	local voice = acquire()
	if not voice then
		return
	end
	counter += 1
	local token = counter
	voice.busy = true
	voice.token = token
	voice.startedAt = os.clock()
	local sound = voice.sound
	sound:Stop()
	sound.PlaybackRegion = NumberRange.new(region.start, region.stop)
	sound.TimePosition = region.start -- Play, betiğin son verdiği konumdan başlar
	sound.Volume = (Sounds.VOLUMES[name] or 0.3) * scale
	local speed = Sounds.pitch(name, random:NextNumber())
	sound.PlaybackSpeed = speed -- gelir sesinde perde biraz oynar; havuzdaki öbür efektlerde 1
	sound:Play()
	task.delay((region.stop - region.start) / speed + RELEASE_PAD, function()
		if voice.token == token then
			voice.busy = false
		end
	end)
end

--- Efekt çalar (Shared/Sounds.REGIONS adları). Efektler kapalıysa, varlık yoksa ya da aynı efekt çok yeni çaldıysa
--- hiçbir şey yapmaz. Dokunuş sesi karenin sonuna ertelenir: aynı karede başka efekt çalarsa düşer.
function SoundController.play(name: string)
	if not spriteUri or not current("sfx") or not Sounds.region(name) then
		return
	end
	local gate = gates[name]
	if not gate then
		gate = Sounds.gate()
		gates[name] = gate
	end
	local ok, scale = Sounds.throttle(gate, os.clock(), Sounds.MIN_GAPS[name] or DEFAULT_GAP)
	if not ok then
		return
	end
	if name ~= "cash" then
		scale = 1 -- yalnız gelir sesi sıklıkla kısılır
	end
	if name == "tap" then
		local epoch = effectEpoch
		task.defer(function()
			if effectEpoch == epoch then
				playNow("tap", 1)
			end
		end)
		return
	end
	effectEpoch += 1
	playNow(name, scale)
end

-- ---------------------------------------------------------------- durumdan çıkan sesler

local function claimedGoal(previous: Types.PlayerState, state: Types.PlayerState): boolean
	local before: { [string]: Types.GoalStatus } = {}
	for _, goal in previous.goals do
		before[goal.id] = goal.status
	end
	for _, goal in state.goals do
		if goal.status == "claimed" and before[goal.id] == "done" then
			return true
		end
	end
	return false
end

-- Önceki ve yeni durumun farkından: (eylemin efekti, kutlama var mı). Eylem efekti önem sırasıyla tektir; kutlama
-- (yeni tamamlanan hedef, biten rehber ya da bir üst binaya büyüyen garaj) eylemle aynı anda geldiyse fanfar biraz
-- sonra çalar
local function celebrates(previous: Types.PlayerState, state: Types.PlayerState): boolean
	if previous.tutorial == "active" and state.tutorial == "done" then
		return true
	end
	local sameGarage = state.garageIndex > 0 and state.garageIndex == previous.garageIndex
	if sameGarage and state.garageLevel > previous.garageLevel then
		return true
	end
	return #Goals.newlyDone(previous.goals, state.goals) > 0
end

local function effectFor(previous: Types.PlayerState, state: Types.PlayerState): string?
	if #state.lines > #previous.lines then
		return "arrival"
	end
	if #state.buses > #previous.buses or state.garageLevel > previous.garageLevel then
		return "purchase"
	end
	local dailyClaimed = previous.daily.claimable
		and not state.daily.claimable
		and previous.daily.today == state.daily.today
	if dailyClaimed or claimedGoal(previous, state) then
		return "purchase"
	end
	if #state.buses < #previous.buses then
		return "cash"
	end
	if #state.lines < #previous.lines then
		return "close"
	end
	return nil
end

local function onState(state: Types.PlayerState)
	local previous = lastState
	lastState = state
	serverSettings = state.settings
	-- sunucu seçimi onayladıysa yerel seçim biter
	for _, key in Settings.KEYS do
		local choice = pending[key]
		local server = Settings.get(state.settings, key)
		if choice and choice.value == server then
			pending[key] = nil
		end
	end
	if not previous then
		-- ilk durum: ayarlar artık biliniyor, müzik kısa bir beklemeden sonra açılır (ilk durumda efekt yok)
		task.delay(MUSIC_DELAY, function()
			musicReady = true
			applySettings()
		end)
	end
	applySettings()
	if not previous then
		return
	end
	local effect = effectFor(previous, state)
	local fanfare = celebrates(previous, state)
	if effect then
		SoundController.play(effect)
		if fanfare then
			task.delay(FANFARE_DELAY, SoundController.play, "fanfare")
		end
	elseif fanfare then
		SoundController.play("fanfare")
	end
end

local function onEarned(raw: any)
	if typeof(raw) ~= "table" or typeof(raw.key) ~= "string" or not Store.isOwnKey(raw.key) then
		return
	end
	local amount = raw.amount
	if typeof(amount) == "number" and amount == amount and amount > 0 then
		SoundController.play("cash")
	end
end

local function onNotify(_message: any, kind: any)
	if kind == "error" then
		SoundController.play("error")
	end
end

-- ---------------------------------------------------------------- yaşam döngüsü

--- Müzik çalıyor mu (duyulur sesle)? Deneme ve ayar menüsü için.
function SoundController.musicPlaying(): boolean
	local sound = music
	return sound ~= nil and sound.IsPlaying and musicWanted
end

function SoundController.init()
	local existing = SoundService:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	if not SoundController.available() then
		return -- varlık yok: ses sistemi sessizce kapalı
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME

	local effects = Instance.new("SoundGroup")
	effects.Name = "EfektGrubu"
	effects.Volume = 1
	effects.Parent = created
	effectsGroup = effects

	local tunes = Instance.new("SoundGroup")
	tunes.Name = "MuzikGrubu"
	tunes.Volume = 1
	tunes.Parent = created

	local uri = musicUri
	if uri then
		local sound = Instance.new("Sound")
		sound.Name = "Muzik"
		sound.SoundId = uri
		sound.Looped = true
		sound.Volume = 0
		sound.SoundGroup = tunes
		sound.Parent = created
		music = sound
	end
	created.Parent = SoundService
	folder = created
	-- ilk efekt gecikmesin: havuzun ilk Sound'u hemen kurulur (önyüklemeye de o verilir)
	acquire()
end

function SoundController.start()
	Sfx.bind(SoundController.play)
	storeConnection = Store.changed.connect(onState)
	local state = Store.get()
	if state then
		onState(state)
	end
	table.insert(connections, Net.event("Earned").OnClientEvent:Connect(onEarned))
	table.insert(connections, Net.event("Notify").OnClientEvent:Connect(onNotify))

	-- dosyaları önceden indir (ilk dokunuşta gecikme olmasın); hata oyunu etkilemez
	local assets: { Instance } = {}
	local first = pool[1]
	if first then
		table.insert(assets, first.sound)
	end
	local sound = music
	if sound then
		table.insert(assets, sound)
	end
	if #assets > 0 then
		task.spawn(function()
			local ok, err = pcall(function()
				ContentProvider:PreloadAsync(assets)
			end)
			if not ok then
				warn(`[SoundController] ses önyüklemesi başarısız: {err}`)
			end
		end)
	end
end

function SoundController.destroy()
	Sfx.bind(nil)
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local subscription = storeConnection
	if subscription then
		subscription.disconnect()
	end
	storeConnection = nil
	local tween = musicTween
	if tween then
		tween:Cancel()
	end
	musicTween = nil
	local holder = folder
	if holder then
		holder:Destroy()
	end
	folder = nil
	effectsGroup = nil
	music = nil
	musicStarted = false
	musicWanted = false
	musicReady = false
	table.clear(pool)
	table.clear(gates)
	table.clear(pending)
	serverSettings = nil
	lastState = nil
	lastApplied = nil
end

return SoundController
