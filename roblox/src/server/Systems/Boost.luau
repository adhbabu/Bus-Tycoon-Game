--!strict
-- "Süreli 2x Gelir Bileti": kalan süre kayıttadır (Profile.boostLeft, sn) ve yalnız oyuncu kendi şehrinde yerleşikken
-- (otobüsleri çalışırken) saniye saniye azalır; yolculukta, seçim kartında ve oyun dışında durur. Süre eklenerek birikir
-- (Util/Boost). Satın alma Systems/Products'tan (ProcessReceipt) gelir; ileride kodlar ve yönetici paneli de
-- Boost.add ile ekler. Durum yalnız süre başlayınca, eklenince ve bitince yollanır; istemci aradaki geri sayımı kendi
-- yapar (State.boostLeft + aldığı an).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local BoostRules = require(ReplicatedStorage.Shared.Util.Boost)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)
local PlayerData = require(script.Parent.PlayerData)

local RULES: BoostRules.Rules = Config :: any
local TICK = 1

local Boost = {}

--- Bilet başladı, eklendi ya da bitti (State yeni durum yollar).
Boost.changed = Signal.new() :: Signal.Signal<Player>

local started = false

--- Kalan süre (sn).
function Boost.left(player: Player): number
	local profile = PlayerData.get(player)
	return if profile then profile.boostLeft else 0
end

--- Sefer gelirinin bilet çarpanı (bilet varsa BOOST_MULTIPLIER, yoksa 1).
function Boost.multiplier(player: Player): number
	return BoostRules.multiplier(RULES, Boost.left(player))
end

--- Süre ekler (dakika). paid: satın alınan (eksiksiz eklenir); değilse (kod, yönetici) en çok BOOST_CAP_MINUTES'e dek.
--- Eklenen saniyeyi döndürür; oyuncuya bildirim gider. Yükleme bitmediyse 0.
function Boost.add(player: Player, minutes: number, paid: boolean): number
	local profile = PlayerData.get(player)
	if not profile then
		return 0
	end
	local left, added = BoostRules.add(RULES, profile.boostLeft, minutes, paid)
	if added <= 0 then
		return 0
	end
	profile.boostLeft = left
	Notify.send(
		player,
		Strings.fill(
			Strings.of(player).BoostAdded,
			{ minutes = math.floor(added / 60 + 0.5), left = BoostRules.clock(left) }
		),
		"success"
	)
	Boost.changed.fire(player)
	PlayerData.changed.fire(player)
	return added
end

--- QA: bileti bitirir.
function Boost.clear(player: Player)
	local profile = PlayerData.get(player)
	if profile and profile.boostLeft > 0 then
		profile.boostLeft = 0
		Boost.changed.fire(player)
		PlayerData.changed.fire(player)
	end
end

-- Yerleşik oyuncuların süresi azalır; biten oyuncuya bildirim
local function tick(dt: number)
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.home(player)
		if profile and profile.boostLeft > 0 then
			profile.boostLeft = math.max(profile.boostLeft - dt, 0)
			if profile.boostLeft <= 0 then
				profile.boostLeft = 0
				Notify.send(player, Strings.of(player).BoostEnded, "info")
				Boost.changed.fire(player)
				PlayerData.changed.fire(player)
			end
		end
	end
end

function Boost.start()
	if started then
		return
	end
	started = true
	local last = os.clock()
	while true do
		task.wait(TICK)
		local now = os.clock()
		tick(math.min(now - last, 10))
		last = now
	end
end

return Boost
