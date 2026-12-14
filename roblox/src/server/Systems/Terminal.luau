--!strict
-- Terminalim: oyuncunun kendi terminalinin (garaj binası; şehirde ve dünya haritasında garajın numarası) rengi, cephe
-- stili ve süsleri. Kurallar Util/Terminal'de, katalog Shared/TerminalCatalog'da; seçim kayıttadır (Profile.terminal,
-- ömür boyu: rebirth'te gitmez).
--
-- İstekler (Guard: tür ve aralık doğrulanır, oyuncu başına saniyede RATE istek, en çok BURST birikir; yalnız kendi
-- şehrinde yerleşik oyuncu):
--   TerminalSetColor(renk)  : 0 = otomatik, 1..#COLORS; ücretsiz
--   TerminalSetStyle(stil)  : 1..#STYLES; ücretsiz
--   TerminalBuyDecor(süs)   : DECOR anahtarı; para ÖNCE harcanır (PlayerData.spend), sonra kayda yazılır; alınmış süse
--                             para alınmaz, para yetmezse hiçbir şey değişmez
-- Sonuç bildirimle döner (iki dilde). Renk ve stil bildirimi art arda seçimde en çok NOTE_GAP saniyede bir gider
-- (panel seçimi zaten gösterir); süs ve hata bildirimleri her zaman gider.
-- Görünüm binaya WorldApi.setGarageLook ile uygulanır: her değişimde ve garaj verilince (giriş, rebirth sonrası yeniden
-- yerleşme). Boş garaja çağrılmaz (WorldApi sözleşmesi: boşalan garajı World, tabelası boşalınca kendisi sıfırlar).
-- Tabelanın vurgu rengi de seçilen renktir (Garages.refreshOwner).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Strings = require(ReplicatedStorage.Shared.Strings)
local TerminalCatalog = require(ReplicatedStorage.Shared.TerminalCatalog)
local Types = require(ReplicatedStorage.Shared.Types)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local TerminalRules = require(ReplicatedStorage.Shared.Util.Terminal)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local Garages = require(script.Parent.Garages)
local PlayerData = require(script.Parent.PlayerData)

local CATALOG = TerminalRules.catalog(#TerminalCatalog.COLORS, #TerminalCatalog.STYLES, TerminalCatalog.DECOR)
local RATE = 2 -- istek/sn (renk paletinde art arda dokunuşlar)
local BURST = 4
local NOTE_GAP = 3 -- renk/stil bildirimleri arasında en az (sn)

local Terminal = {}

local lastNote: { [Player]: number } = {}

-- Renk (Color3) → 0xRRGGBB
local function pack(color: Color3): number
	local r = math.clamp(math.floor(color.R * 255 + 0.5), 0, 255)
	local g = math.clamp(math.floor(color.G * 255 + 0.5), 0, 255)
	local b = math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
	return r * 65536 + g * 256 + b
end

--- Garajın görünümü (WorldApi.GarageLook): seçilmiş renk (otomatikse nil), stil, alınmış süsler.
function Terminal.look(profile: Types.Profile): WorldApi.GarageLook
	return TerminalRules.look(profile.terminal, TerminalCatalog.COLORS)
end

--- Oyuncunun görünümünü garaj binasına uygular (garajı yoksa bir şey yapmaz).
function Terminal.apply(player: Player)
	local profile = PlayerData.get(player)
	local index = Garages.indexOf(player)
	if not profile or not index or Garages.ownerOf(index) ~= player then
		return
	end
	WorldApi.setGarageLook(index, Terminal.look(profile))
end

--- Panelin durumu (State.terminal): kayıttaki seçim ve garajın otomatik rengi (garaj yoksa 0).
function Terminal.info(player: Player, profile: Types.Profile): Types.TerminalInfo
	local index = Garages.indexOf(player)
	return {
		color = profile.terminal.color,
		style = profile.terminal.style,
		decor = table.clone(profile.terminal.decor),
		auto = if index then pack(Garages.autoColor(index)) else 0,
	}
end

-- Kayıt değişti: durum yollanır, tabela rengi ve bina görünümü yenilenir
local function changed(player: Player)
	PlayerData.changed.fire(player)
	Garages.refreshOwner(player)
	Terminal.apply(player)
end

-- Renk/stil bildirimi: art arda seçimde ekran dolmasın
local function note(player: Player, text: string)
	local now = os.clock()
	local last = lastNote[player]
	if last and now - last < NOTE_GAP then
		return
	end
	lastNote[player] = now
	Notify.send(player, text, "success")
end

local function onSetColor(player: Player, raw: unknown)
	local profile = PlayerData.home(player)
	local color = Guard.integer(raw, 0, #TerminalCatalog.COLORS)
	if not profile or color == nil then
		return
	end
	if TerminalRules.applyColor(CATALOG, profile.terminal, color) ~= "ok" then
		return
	end
	changed(player)
	local texts = Strings.of(player)
	note(player, if color == 0 then texts.TerminalColorAuto else texts.TerminalColorSet)
end

local function onSetStyle(player: Player, raw: unknown)
	local profile = PlayerData.home(player)
	local style = Guard.integer(raw, 1, #TerminalCatalog.STYLES)
	if not profile or style == nil then
		return
	end
	if TerminalRules.applyStyle(CATALOG, profile.terminal, style) ~= "ok" then
		return
	end
	changed(player)
	local item = TerminalCatalog.STYLES[style]
	local name = if Strings.lang(player) == "tr" then item.nameTr else item.nameEn
	note(player, Strings.fill(Strings.of(player).TerminalStyleSet, { name = name }))
end

local function onBuyDecor(player: Player, raw: unknown)
	local profile = PlayerData.home(player)
	local key = Guard.id(raw)
	local item = if key then TerminalCatalog.decor(key) else nil
	if not profile or not key or not item then
		return
	end
	local lang: Strings.Lang = Strings.lang(player)
	local texts = Strings.of(player)
	local name = if lang == "tr" then item.nameTr else item.nameEn
	local status, cost = TerminalRules.buyDecor(CATALOG, profile.terminal, key, function(amount: number): boolean
		return PlayerData.spend(player, amount)
	end)
	if status == "ok" then
		changed(player)
		local text = Strings.fill(texts.TerminalDecorBought, { name = name, cost = Format.money(cost, lang) })
		Notify.send(player, text, "success")
	elseif status == "owned" then
		Notify.send(player, Strings.fill(texts.TerminalDecorOwned, { name = name }), "info")
	elseif status == "money" then
		Notify.send(player, Strings.fill(texts.NotEnoughMoney, { cost = Format.money(cost, lang) }), "error")
	end
end

--- Yönetici komutu ("terminal"): Terminalim varsayılana döner (otomatik renk, Klasik, süs yok). Profil yoksa false.
function Terminal.reset(player: Player): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	profile.terminal = TerminalRules.default()
	changed(player)
	Notify.send(player, Strings.of(player).TerminalReset, "info")
	return true
end

function Terminal.init()
	Guard.listen("TerminalSetColor", RATE, BURST, onSetColor)
	Guard.listen("TerminalSetStyle", RATE, BURST, onSetStyle)
	Guard.listen("TerminalBuyDecor", RATE, BURST, onBuyDecor)
	-- garaj verilince (giriş, rebirth sonrası yeniden yerleşme, başka sunucuya geçiş) görünüm binaya uygulanır
	Garages.assigned.connect(function(player: Player, _index: number)
		Terminal.apply(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastNote[player] = nil
	end)
end

return Terminal
