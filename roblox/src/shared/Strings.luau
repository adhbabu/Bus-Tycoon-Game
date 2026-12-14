--!strict
-- Sunucunun oyuncuya gönderdiği bildirim metinleri, iki dilde. Oyuncunun Roblox dili Türkçeyse Türkçe, değilse
-- İngilizce (Strings.of(player)). {ad} yer tutucuları Strings.fill ile doldurulur. Arayüzün kendi metinleri
-- istemcide (client/Ui/Text.luau).

export type Lang = "tr" | "en"

local TR = table.freeze({
	Welcome = "Otobüs İmparatoru'na hoş geldin! Garajın: {garage}. Galeriden ilk dolmuşunu al.",
	WelcomeBack = "Tekrar hoş geldin! Filon garajında seni bekliyor.",
	NoGarage = "Bu sunucuda boş garaj kalmadı. Başka bir sunucuya katılmayı dene.",
	DataLoadFailed = "Kaydın yüklenemedi. Lütfen birazdan yeniden katıl.",
	DataLocked = "Kaydın başka bir sunucuda hâlâ kaydediliyor. Birazdan yeniden katıl.",

	NotEnoughMoney = "Yeterli paran yok: {cost} gerekiyor.",
	GarageFull = "Garajın dolu. Garajı büyüt ya da bir aracı sat.",
	BusBought = "{name} garajına geldi!",
	BusSold = "{name} satıldı: +{amount}",
	NeedPass = "Bu araç için “{pass}” geçişi gerekiyor.",

	LineCreated = "Yeni hat açıldı: {a} – {b} (ruhsat {fee})",
	LineDeleted = "Hat kapatıldı; araçları garaja döndü.",
	LineExists = "Bu iki durak arasında zaten hattın var.",
	LineSameStop = "İki farklı durak seç.",
	LineBusFirst = "Önce bir otobüs al: bu hattın ruhsatından sonra ilk otobüsüne paran kalmaz.",
	TooManyLines = "En çok {max} hat açabilirsin.",
	BusAssigned = "{name}, {line} hattına çıktı.",
	BusUnassigned = "{name} garaja dönüyor.",

	GarageUpgraded = "Garajın büyüdü: {name}! {level}. seviye, {slots} park yeri",
	GarageMaxed = "Garajın en üst seviyede.",

	-- "Otobüsleri ayarla" (Systems/AutoFleet)
	BusCountOne = "{n} otobüs",
	BusCountMany = "{n} otobüs",
	AutoFleetDone = "{line} hattında artık {buses} çalışıyor ({details}).",
	AutoFleetFromGarage = "{n} garajdan",
	AutoFleetBought = "{n} yeni: {cost}",
	AutoFleetToGarage = "{n} garaja döndü",
	AutoFleetEnough = "{line} hattının otobüsleri zaten yeterli ({buses}).",
	AutoFleetShort = "{line} hattına {buses} gerekiyor: {reason}.",
	AutoFleetMore = "Talebin tamamı için {buses} gerekiyor: {reason}.",
	LimitMoney = "para yetmiyor",
	LimitSlots = "garajda boş park yeri yok",
	LimitMax = "bir hatta en çok {max} otobüs",
	AutoFleetChanged = "Plan değişti: güncel öneriye bak, yeniden onayla.",
	-- "Hepsini ayarla" ve "Otomatik" dağıtım (Systems/AutoFleet, Systems/Dispatch)
	LineCountOne = "{n} hat",
	LineCountMany = "{n} hat",
	AutoAllDone = "Bütün hatlar ayarlandı ({lines}): {details}.",
	AutoAllNothing = "Bütün hatların otobüsleri zaten ayarlı.",
	DispatchMoved = "Otomatik: {buses} kalabalık hatlara geçti.",

	-- Durak yükseltmeleri (Systems/StopUpgrades)
	StopUpgraded = "{stop}: {name} kuruldu! Otobüslerine dakikada +{n} yolcu.",
	StopNeedsLine = "Önce bu duraktan geçen bir hat aç.",
	StopMaxed = "Bu durak en üst seviyede.",
	PassThanks = "Teşekkürler! “{pass}” etkin.",

	DailyClaimed = "Günlük ödül alındı: +{amount} ({day}. gün)",
	GoalClaimed = "Hedef ödülü alındı: +{amount}",
	QuestClaimed = "Görev ödülü alındı: +{amount}",
	QuestBonusClaimed = "Bugünün üç görevi de tamam! Bonus: +{amount}",
	QuestOwedClaimed = "Dünden kalan görev ödülü alındı: +{amount}",
	WeeklyReward = "Geçen hafta sıralamada {rank}. oldun! Ödülün: +{amount}",

	RebirthNotReady = "Rebirth için bu turda {need} kazanmalısın.",
	RebirthDone = "Rebirth! Kalıcı gelir çarpanın artık ×{multiplier}. Dünya Haritası'nda {region} açıldı: nerede oynayacağını seç.",
	RebirthPickRegion = "Rebirth! Kalıcı gelir çarpanın artık ×{multiplier}. Açılacak yeni bölgeni seç.",
	RegionUnlocked = "Dünya Haritası'nda {region} açıldı: nerede oynayacağını seç.",
	WorldWelcome = "Dünya Haritası'na hoş geldin! Galeriden bir otobüs al, sonra açtığın bölgelerin şehirleri arasında hat aç.",
	LineLocked = "{city} kilitli bir bölgede. Bölgeleri rebirth ile açarsın.",
	CoachOnly = "Dünya Haritası'nda yalnız şehirlerarası otobüsler çalışır.",
	CityBusOnly = "Şehirlerarası otobüsler yalnız Dünya Haritası'nda çalışır.",
	RebirthDoneNoRegion = "Rebirth! Kalıcı gelir çarpanın artık ×{multiplier}. Yeni bölgeler yakında; sıradaki şehrini seç.",
	TravelFailed = "{city} şehrine gidilemedi. Yeniden dene.",
	TravelFailedWorld = "Dünya Haritası'na gidilemedi. Yeniden dene.",
	TravelStudio = "Studio'da ışınlanma yok: {city} sunucusu canlı oyunda açılır.",
	CityWelcome = "{city} şehrine hoş geldin!",

	InviteWelcome = "Bir arkadaşının davetiyle geldin: +{amount} hoş geldin hediyesi!",
	InviteFriendJoined = "Davet ettiğin {name} oyuna katıldı: +{amount}!",
	InviteFriendsJoined = "Davet ettiğin {n} arkadaşın oyuna katıldı: +{amount}!",
	GroupBonusOn = "Grup bonusu açık: sefer gelirin +%{p}!",
	GroupNotMember = "Henüz grupta görünmüyorsun. Katıldıysan birazdan yeniden dene.",
	GroupCheckFailed = "Grup üyeliğine şu an bakılamadı. Birazdan yeniden dene.",
	FriendHere = "Arkadaşın {name} burada: sefer gelirin +%{p}!",

	-- sen yokken kazanç, 2x bileti, hat seviyesi
	OfflineClaimed = "Sen yokken kazancın kasana eklendi: +{amount}",
	BoostAdded = "2x gelir bileti etkin: +{minutes} dk (kalan {left})",
	BoostEnded = "2x gelir biletinin süresi doldu.",
	LineUpgraded = "{line} hattı artık {level}: bilet +%{p}",
	LineLevelMax = "Bu hat en üst seviyede.",

	-- Terminalim (Systems/Terminal)
	TerminalColorSet = "Terminalinin rengi değişti.",
	TerminalColorAuto = "Terminalin otomatik renge döndü.",
	TerminalStyleSet = "Terminalin artık {name} stilinde.",
	TerminalDecorBought = "{name} terminaline eklendi: -{cost}",
	TerminalDecorOwned = "{name} zaten terminalinde.",
	TerminalReset = "Terminalim sıfırlandı: otomatik renk, Klasik stil, süs yok.",

	Company = "{name} Turizm",
	GarageLabel = "No. {index} ({side})",
	North = "kuzey",
	South = "güney",
	East = "doğu",
	West = "batı",
})

export type Table = typeof(TR)

local EN: Table = table.freeze({
	Welcome = "Welcome to Bus Empire Tycoon! Your garage: {garage}. Buy your first minibus in the gallery.",
	WelcomeBack = "Welcome back! Your fleet is waiting in your garage.",
	NoGarage = "No free garage left on this server. Try joining another server.",
	DataLoadFailed = "Your save couldn't be loaded. Please rejoin in a moment.",
	DataLocked = "Your save is still being written on another server. Please rejoin in a moment.",

	NotEnoughMoney = "Not enough money: you need {cost}.",
	GarageFull = "Your garage is full. Upgrade it or sell a bus.",
	BusBought = "{name} arrived at your garage!",
	BusSold = "{name} sold: +{amount}",
	NeedPass = "This bus needs the “{pass}” pass.",

	LineCreated = "New line opened: {a} – {b} (licence {fee})",
	LineDeleted = "Line closed; its buses are heading back to the garage.",
	LineExists = "You already have a line between these two stops.",
	LineSameStop = "Pick two different stops.",
	LineBusFirst = "Buy a bus first: after this line's licence you couldn't afford your first bus.",
	TooManyLines = "You can open at most {max} lines.",
	BusAssigned = "{name} is now running on {line}.",
	BusUnassigned = "{name} is heading back to the garage.",

	GarageUpgraded = "Your garage grew into a {name}! Level {level}, {slots} parking spots",
	GarageMaxed = "Your garage is at the top level.",

	BusCountOne = "{n} bus",
	BusCountMany = "{n} buses",
	AutoFleetDone = "{line} now runs {buses} ({details}).",
	AutoFleetFromGarage = "{n} from the garage",
	AutoFleetBought = "{n} new: {cost}",
	AutoFleetToGarage = "{n} back to the garage",
	AutoFleetEnough = "{line} already has enough buses ({buses}).",
	AutoFleetShort = "{line} needs {buses}: {reason}.",
	AutoFleetMore = "Full demand needs {buses}: {reason}.",
	LimitMoney = "not enough money",
	LimitSlots = "no free parking spot in your garage",
	LimitMax = "at most {max} buses per line",
	AutoFleetChanged = "The plan changed: check the new suggestion and confirm again.",
	LineCountOne = "{n} line",
	LineCountMany = "{n} lines",
	AutoAllDone = "All lines adjusted ({lines}): {details}.",
	AutoAllNothing = "All lines already have the right buses.",
	DispatchMoved = "Auto: {buses} moved to busy lines.",

	StopUpgraded = "{stop}: {name} built! +{n} passengers/min for your buses.",
	StopNeedsLine = "Open a line through this stop first.",
	StopMaxed = "This stop is already at the top level.",
	PassThanks = "Thank you! “{pass}” is active.",

	DailyClaimed = "Daily reward claimed: +{amount} (day {day})",
	GoalClaimed = "Goal reward claimed: +{amount}",
	QuestClaimed = "Quest reward claimed: +{amount}",
	QuestBonusClaimed = "All three of today's quests done! Bonus: +{amount}",
	QuestOwedClaimed = "Quest rewards left from yesterday claimed: +{amount}",
	WeeklyReward = "You finished #{rank} on last week's leaderboard! Your reward: +{amount}",

	RebirthNotReady = "To rebirth, earn {need} in this run.",
	RebirthDone = "Rebirth! Your permanent income multiplier is now ×{multiplier}. {region} unlocked on the World Map: pick where to play next.",
	RebirthPickRegion = "Rebirth! Your permanent income multiplier is now ×{multiplier}. Pick a new region to unlock.",
	RegionUnlocked = "{region} unlocked on the World Map: pick where to play next.",
	WorldWelcome = "Welcome to the World Map! Buy a coach in the Gallery, then open lines between cities in your unlocked regions.",
	LineLocked = "{city} is in a locked region. Unlock regions with rebirths.",
	CoachOnly = "Only intercity coaches run on the World Map.",
	CityBusOnly = "Intercity coaches run only on the World Map.",
	RebirthDoneNoRegion = "Rebirth! Your permanent income multiplier is now ×{multiplier}. New regions are coming soon; pick your next city.",
	TravelFailed = "Couldn't travel to {city}. Try again.",
	TravelFailedWorld = "Couldn't travel to the World Map. Try again.",
	TravelStudio = "No teleports in Studio: the {city} server opens in the live game.",
	CityWelcome = "Welcome to {city}!",

	InviteWelcome = "You joined from a friend's invite: +{amount} welcome gift!",
	InviteFriendJoined = "{name} joined from your invite: +{amount}!",
	InviteFriendsJoined = "{n} friends joined from your invites: +{amount}!",
	GroupBonusOn = "Group bonus on: +{p}% trip income!",
	GroupNotMember = "You're not in the group yet. If you just joined, try again in a moment.",
	GroupCheckFailed = "Couldn't check your group membership right now. Try again soon.",
	FriendHere = "Your friend {name} is here: +{p}% trip income!",

	OfflineClaimed = "Your offline earnings were added: +{amount}",
	BoostAdded = "2x income ticket active: +{minutes} min ({left} left)",
	BoostEnded = "Your 2x income ticket has run out.",
	LineUpgraded = "{line} is now {level}: fares +{p}%",
	LineLevelMax = "This line is already at the top level.",

	TerminalColorSet = "Your terminal has a new colour.",
	TerminalColorAuto = "Your terminal is back to its automatic colour.",
	TerminalStyleSet = "Your terminal is now in {name} style.",
	TerminalDecorBought = "{name} added to your terminal: -{cost}",
	TerminalDecorOwned = "{name} is already at your terminal.",
	TerminalReset = "My terminal was reset: automatic colour, Classic style, no decorations.",

	Company = "{name} Tours",
	GarageLabel = "No. {index} ({side})",
	North = "north",
	South = "south",
	East = "east",
	West = "west",
})

local Strings = {}

Strings.tr = TR
Strings.en = EN

--- Roblox dil kodundan oyun dili: "tr…" → Türkçe, diğer her şey İngilizce.
function Strings.langOf(localeId: string?): Lang
	local id = string.lower(localeId or "")
	local lang: Lang = if string.sub(id, 1, 2) == "tr" then "tr" else "en"
	return lang
end

--- Oyuncunun dili (Player.LocaleId, sunucuda da okunur).
function Strings.lang(player: Player): Lang
	return Strings.langOf(player.LocaleId)
end

--- Oyuncunun dilindeki metin tablosu.
function Strings.of(player: Player): Table
	return if Strings.lang(player) == "tr" then TR else EN
end

--- "{ad}" yer tutucularını doldurur: Strings.fill(Strings.of(player).BusBought, { name = "Dolmuş" }).
function Strings.fill(template: string, values: { [string]: string | number }): string
	return (
		string.gsub(template, "{(%w+)}", function(key: string): string
			local value = values[key]
			return if value ~= nil then tostring(value) else "{" .. key .. "}"
		end)
	)
end

return Strings
