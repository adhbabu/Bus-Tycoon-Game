--!strict
-- Saf modüllerin testleri (Roblox'suz, düz Luau): luau tests/run.luau
-- Para hesapları, yol ağı, hat demeti, ortak harita iletisi, şehir kaydı ve bütün şehirlerin verisi, rebirth, sunucu eşleştirmesi
-- ve biçimler. Hata olursa sıfırdan farklı çıkış koduyla biter.

local RoadGraph = require("../src/shared/Util/RoadGraph")
local LineBundle = require("../src/shared/Util/LineBundle")
local Economy = require("../src/shared/Util/Economy")
local Format = require("../src/shared/Util/Format")
local CityCodec = require("../src/shared/Util/CityCodec")
local PathFinder = require("../src/shared/Util/PathFinder")
local TutorialFlow = require("../src/shared/Util/TutorialFlow")
local DailyReward = require("../src/shared/Util/DailyReward")
local Goals = require("../src/shared/Util/Goals")
local LineMapCodec = require("../src/shared/Util/LineMapCodec")
local Settings = require("../src/shared/Util/Settings")
local Admin = require("../src/shared/Util/Admin")
local FleetPlanner = require("../src/shared/Util/FleetPlanner")
local StopUpgrade = require("../src/shared/Util/StopUpgrade")
local Outskirts = require("../src/shared/Util/Outskirts")
local Sounds = require("../src/shared/Sounds")
local Cities = require("../src/shared/Cities")
local Rebirth = require("../src/shared/Util/Rebirth")
local Matchmaking = require("../src/shared/Util/Matchmaking")
local RegionLoader = require("../src/shared/Util/RegionLoader")
local Traffic = require("../src/shared/Util/Traffic")
local Confetti = require("../src/shared/Util/Confetti")
local Growth = require("../src/shared/Util/Growth")
local LineLevel = require("../src/shared/Util/LineLevel")
local OfflineRules = require("../src/shared/Util/Offline")
local BoostRules = require("../src/shared/Util/Boost")
local Receipts = require("../src/shared/Util/Receipts")
local QuestRules = require("../src/shared/Util/Quests")
local WeeklyRules = require("../src/shared/Util/Weekly")
local CodeRules = require("../src/shared/Util/Codes")
local Rush = require("../src/shared/Util/Rush")
local Reminder = require("../src/shared/Util/Reminder")
local WorldPaint = require("../src/shared/Util/WorldPaint")

-- Bölge haritalarının verisi (oyunda ServerScriptService.Server.RegionData.<klasör>): Meta ve base64 parçalar
-- Graph1…, Land1…, Lines1… (dünya sunucusu hepsini üst üste koyar: Util/RegionLoader)
type RegionFiles = { meta: any, Graph: { string }, Land: { string }, Lines: { string } }
local function regionFiles(folder: string, lines: number): RegionFiles
	local root = `../src/server/RegionData/{folder}/`
	local files: RegionFiles = {
		meta = (require :: any)(root .. "Meta"),
		Graph = { (require :: any)(root .. "Graph1") },
		Land = { (require :: any)(root .. "Land1") },
		Lines = {},
	}
	for i = 1, lines do
		table.insert(files.Lines, (require :: any)(root .. `Lines{i}`))
	end
	return files
end
local REGION_DATA: { [string]: RegionFiles } = {
	Europe = regionFiles("Europe", 1),
	EasternEurope = regionFiles("EasternEurope", 1),
	China = regionFiles("China", 1),
	Japan = regionFiles("Japan", 1),
	America = regionFiles("America", 2),
}

-- Şehirlerin verisi (oyunda ServerScriptService.Server.Data.<klasör>): Meta (yalnız etkin şehrinki istemciye gider) ve
-- base64 parçalar Graph1…, Land1…, Build1…
type CityData = { meta: any, Graph: { string }, Land: { string }, Build: { string } }
local CITY_DATA: { [string]: CityData } = {
	Istanbul = {
		meta = require("../src/server/Data/Istanbul/Meta"),
		Graph = { require("../src/server/Data/Istanbul/Graph1"), require("../src/server/Data/Istanbul/Graph2") },
		Land = {
			require("../src/server/Data/Istanbul/Land1"),
			require("../src/server/Data/Istanbul/Land2"),
			require("../src/server/Data/Istanbul/Land3"),
		},
		Build = {
			require("../src/server/Data/Istanbul/Build1"),
			require("../src/server/Data/Istanbul/Build2"),
			require("../src/server/Data/Istanbul/Build3"),
			require("../src/server/Data/Istanbul/Build4"),
		},
	},
	Ankara = {
		meta = require("../src/server/Data/Ankara/Meta"),
		Graph = { require("../src/server/Data/Ankara/Graph1") },
		Land = { require("../src/server/Data/Ankara/Land1"), require("../src/server/Data/Ankara/Land2") },
		Build = {
			require("../src/server/Data/Ankara/Build1"),
			require("../src/server/Data/Ankara/Build2"),
			require("../src/server/Data/Ankara/Build3"),
		},
	},
	Izmir = {
		meta = require("../src/server/Data/Izmir/Meta"),
		Graph = { require("../src/server/Data/Izmir/Graph1") },
		Land = { require("../src/server/Data/Izmir/Land1") },
		Build = { require("../src/server/Data/Izmir/Build1"), require("../src/server/Data/Izmir/Build2") },
	},
	Antalya = {
		meta = require("../src/server/Data/Antalya/Meta"),
		Graph = { require("../src/server/Data/Antalya/Graph1") },
		Land = { require("../src/server/Data/Antalya/Land1") },
		Build = { require("../src/server/Data/Antalya/Build1"), require("../src/server/Data/Antalya/Build2") },
	},
	Bursa = {
		meta = require("../src/server/Data/Bursa/Meta"),
		Graph = { require("../src/server/Data/Bursa/Graph1") },
		Land = { require("../src/server/Data/Bursa/Land1") },
		Build = { require("../src/server/Data/Bursa/Build1") },
	},
	Konya = {
		meta = require("../src/server/Data/Konya/Meta"),
		Graph = { require("../src/server/Data/Konya/Graph1") },
		Land = { require("../src/server/Data/Konya/Land1") },
		Build = { require("../src/server/Data/Konya/Build1"), require("../src/server/Data/Konya/Build2") },
	},
	Adana = {
		meta = require("../src/server/Data/Adana/Meta"),
		Graph = { require("../src/server/Data/Adana/Graph1") },
		Land = { require("../src/server/Data/Adana/Land1") },
		Build = { require("../src/server/Data/Adana/Build1") },
	},
	Gaziantep = {
		meta = require("../src/server/Data/Gaziantep/Meta"),
		Graph = { require("../src/server/Data/Gaziantep/Graph1") },
		Land = { require("../src/server/Data/Gaziantep/Land1") },
		Build = { require("../src/server/Data/Gaziantep/Build1"), require("../src/server/Data/Gaziantep/Build2") },
	},
	Kayseri = {
		meta = require("../src/server/Data/Kayseri/Meta"),
		Graph = { require("../src/server/Data/Kayseri/Graph1") },
		Land = { require("../src/server/Data/Kayseri/Land1") },
		Build = { require("../src/server/Data/Kayseri/Build1") },
	},
	Samsun = {
		meta = require("../src/server/Data/Samsun/Meta"),
		Graph = { require("../src/server/Data/Samsun/Graph1") },
		Land = { require("../src/server/Data/Samsun/Land1") },
		Build = { require("../src/server/Data/Samsun/Build1") },
	},
	NewYork = {
		meta = require("../src/server/Data/NewYork/Meta"),
		Graph = { require("../src/server/Data/NewYork/Graph1") },
		Land = { require("../src/server/Data/NewYork/Land1") },
		Build = {
			require("../src/server/Data/NewYork/Build1"),
			require("../src/server/Data/NewYork/Build2"),
			require("../src/server/Data/NewYork/Build3"),
		},
	},
	Tokyo = {
		meta = require("../src/server/Data/Tokyo/Meta"),
		Graph = { require("../src/server/Data/Tokyo/Graph1") },
		Land = { require("../src/server/Data/Tokyo/Land1") },
		Build = { require("../src/server/Data/Tokyo/Build1"), require("../src/server/Data/Tokyo/Build2") },
	},
	Dubai = {
		meta = require("../src/server/Data/Dubai/Meta"),
		Graph = { require("../src/server/Data/Dubai/Graph1") },
		Land = { require("../src/server/Data/Dubai/Land1") },
		Build = {
			require("../src/server/Data/Dubai/Build1"),
			require("../src/server/Data/Dubai/Build2"),
			require("../src/server/Data/Dubai/Build3"),
		},
	},
	RioDeJaneiro = {
		meta = require("../src/server/Data/RioDeJaneiro/Meta"),
		Graph = { require("../src/server/Data/RioDeJaneiro/Graph1") },
		Land = { require("../src/server/Data/RioDeJaneiro/Land1") },
		Build = {
			require("../src/server/Data/RioDeJaneiro/Build1"),
			require("../src/server/Data/RioDeJaneiro/Build2"),
		},
	},
	Berlin = {
		meta = require("../src/server/Data/Berlin/Meta"),
		Graph = { require("../src/server/Data/Berlin/Graph1") },
		Land = { require("../src/server/Data/Berlin/Land1"), require("../src/server/Data/Berlin/Land2") },
		Build = {
			require("../src/server/Data/Berlin/Build1"),
			require("../src/server/Data/Berlin/Build2"),
			require("../src/server/Data/Berlin/Build3"),
			require("../src/server/Data/Berlin/Build4"),
		},
	},
	Paris = {
		meta = require("../src/server/Data/Paris/Meta"),
		Graph = { require("../src/server/Data/Paris/Graph1") },
		Land = { require("../src/server/Data/Paris/Land1"), require("../src/server/Data/Paris/Land2") },
		Build = {
			require("../src/server/Data/Paris/Build1"),
			require("../src/server/Data/Paris/Build2"),
			require("../src/server/Data/Paris/Build3"),
		},
	},
	London = {
		meta = require("../src/server/Data/London/Meta"),
		Graph = { require("../src/server/Data/London/Graph1") },
		Land = { require("../src/server/Data/London/Land1"), require("../src/server/Data/London/Land2") },
		Build = {
			require("../src/server/Data/London/Build1"),
			require("../src/server/Data/London/Build2"),
			require("../src/server/Data/London/Build3"),
		},
	},
	Rome = {
		meta = require("../src/server/Data/Rome/Meta"),
		Graph = { require("../src/server/Data/Rome/Graph1") },
		Land = { require("../src/server/Data/Rome/Land1"), require("../src/server/Data/Rome/Land2") },
		Build = {
			require("../src/server/Data/Rome/Build1"),
			require("../src/server/Data/Rome/Build2"),
			require("../src/server/Data/Rome/Build3"),
			require("../src/server/Data/Rome/Build4"),
		},
	},
}

local Config = require("../src/shared/Config")
local Strings = require("../src/shared/Strings")

local failures = 0
local count = 0

local function check(name: string, condition: boolean, detail: string?)
	count += 1
	if not condition then
		failures += 1
		print(`✗ {name}{if detail then " — " .. detail else ""}`)
	end
end

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

-- ---------------------------------------------------------------- Format
check("thousands 0", Format.thousands(0) == "0")
check("thousands 999", Format.thousands(999) == "999")
check("thousands 1000", Format.thousands(1000) == "1.000")
check("thousands 1234567", Format.thousands(1234567) == "1.234.567")
check("thousands negative", Format.thousands(-12500) == "-12.500")
check("thousands money cap", Format.thousands(1e15) == "1.000.000.000.000.000", Format.thousands(1e15))
check("money", Format.money(12500) == "$12.500", Format.money(12500))
check("money negative", Format.money(-2500) == "-$2.500", Format.money(-2500))
check("currency symbol = Config", string.sub(Format.money(0), 1, #Config.CURRENCY) == Config.CURRENCY)
check("compact small", Format.compact(950) == "$950", Format.compact(950))
check("compact thousands", Format.compact(12500) == "$12,5 B", Format.compact(12500))
check("compact million", Format.compact(3400000) == "$3,4 Mn", Format.compact(3400000))
check("compact billion", Format.compact(2e9) == "$2 Mr", Format.compact(2e9))
check("compact negative", Format.compact(-12500) == "-$12,5 B", Format.compact(-12500))
check(
	"duration",
	Format.duration(75) == "1 dk 15 sn" and Format.duration(40) == "40 sn" and Format.duration(120) == "2 dk"
)

-- İngilizce biçimler
check("thousands en", Format.thousands(1234567, "en") == "1,234,567")
check("money en", Format.money(12500, "en") == "$12,500", Format.money(12500, "en"))
check("money en negative", Format.money(-2500, "en") == "-$2,500", Format.money(-2500, "en"))
check("compact en", Format.compact(12500, "en") == "$12.5K" and Format.compact(3400000, "en") == "$3.4M")
check("compact en small", Format.compact(1500, "en") == "$1,500", Format.compact(1500, "en"))
check("compact en billion", Format.compact(2e9, "en") == "$2B", Format.compact(2e9, "en"))
check("duration en", Format.duration(75, "en") == "1 min 15 s" and Format.duration(40, "en") == "40 s")
check("default stays tr", Format.money(1000) == "$1.000")
check("decimal tr", Format.decimal(1.5) == "1,5" and Format.decimal(2) == "2", Format.decimal(1.5))
check(
	"decimal en",
	Format.decimal(1.5, "en") == "1.5" and Format.decimal(3.04, "en") == "3",
	Format.decimal(3.04, "en")
)

-- Para birimsiz kısa sayı (adetler: hedef sayaçları); para için Format.compact ("$" + kısa sayı)
check("short small", Format.short(950) == "950" and Format.short(1500) == "1.500", Format.short(1500))
check("short thousands", Format.short(12500) == "12,5 B" and Format.short(10000) == "10 B", Format.short(10000))
check("short million", Format.short(3400000) == "3,4 Mn", Format.short(3400000))
check("short billion", Format.short(2e9) == "2 Mr", Format.short(2e9))
check("short en", Format.short(1500, "en") == "1,500" and Format.short(12500, "en") == "12.5K")
check("short en big", Format.short(3400000, "en") == "3.4M" and Format.short(2e9, "en") == "2B")
check("compact = $ + short", Format.compact(12500) == "$" .. Format.short(12500))

-- ---------------------------------------------------------------- Strings (iki dil)
do
	check("langOf tr", Strings.langOf("tr-tr") == "tr" and Strings.langOf("TR") == "tr")
	check(
		"langOf en",
		Strings.langOf("en-us") == "en" and Strings.langOf("de-de") == "en" and Strings.langOf(nil) == "en"
	)
	local tr, en = Strings.tr :: any, Strings.en :: any
	for key, value in tr do
		check(`strings en has {key}`, typeof(en[key]) == "string" and en[key] ~= "")
		-- yer tutucular iki dilde aynı
		local function holes(text: string): string
			local found = {}
			for name in string.gmatch(text, "{(%w+)}") do
				table.insert(found, name)
			end
			table.sort(found)
			return table.concat(found, ",")
		end
		check(`strings placeholders {key}`, holes(value) == holes(en[key] or ""))
	end
	check("fill", Strings.fill(tr.BusBought, { name = "Dolmuş" }) == "Dolmuş garajına geldi!")
	for _, key in
		{ "RebirthNotReady", "RebirthDone", "RebirthDoneNoRegion", "TravelFailed", "TravelStudio", "CityWelcome" }
	do
		check(`strings has {key}`, typeof(tr[key]) == "string" and tr[key] ~= "")
	end
	check(
		"fill rebirth",
		Strings.fill(en.RebirthDone, { multiplier = "1.5", region = "Europe" })
			== "Rebirth! Your permanent income multiplier is now ×1.5. Europe unlocked on the World Map: pick where to play next."
	)
end

-- ---------------------------------------------------------------- Economy
local rules = Config :: any
check("fare grows with distance", Economy.fare(rules, 400) > Economy.fare(rules, 100))
check("fare at 400 studs = $16", near(Economy.fare(rules, 400), 16))
check("trip income", Economy.tripIncome(rules, 400, 12, 1) == 192)
check("trip income doubled", Economy.tripIncome(rules, 400, 12, 2) == 384)
check("trip income never negative", Economy.tripIncome(rules, 400, -5, 1) == 0)
check("line fee", Economy.lineFee(rules, 400) == 500)
-- araçsız oyuncu: ruhsattan sonra geçişsiz en ucuz araç alınabilmeli (rebirth sonrası $5.000 ile kilitlenmesin)
check("starter price city = minibus", Config.starterPrice("city") == 2500)
check("starter price world = regional coach", Config.starterPrice("world") == 3500)
do
	local world = Config.forMap("world")
	local long = Economy.lineFee(world, 3400) -- Madrid–Berlin kadar
	local short = Economy.lineFee(world, 2000)
	check("long world line strands a fleetless run", Economy.strandsFleet(Config.START_MONEY, long, 0, 3500))
	check("short world line leaves a coach", not Economy.strandsFleet(Config.START_MONEY, short, 0, 3500))
	check("owning a bus never strands", not Economy.strandsFleet(Config.START_MONEY, long, 1, 3500))
end

do
	local boarded, taken = Economy.board(rules, 12, 0)
	check("walk-up passengers on empty stop", boarded == 3 and taken == 0, `{boarded}/{taken}`)
	boarded, taken = Economy.board(rules, 12, 100)
	check("full bus from crowded stop", boarded == 12 and taken == 12, `{boarded}/{taken}`)
	boarded, taken = Economy.board(rules, 50, 10)
	check("partial stop", boarded == 22 and taken == 10, `{boarded}/{taken}`)
	boarded, taken = Economy.board(rules, 12, 0 / 0)
	check("NaN waiting is safe", boarded >= 0 and boarded <= 12 and taken >= 0, `{boarded}/{taken}`)
end

check("slots level 1", Economy.slots(rules, 1, false) == 3)
check("slots with big garage", Economy.slots(rules, 1, true) == 8)
check("slots clamp high", Economy.slots(rules, 99, false) == Config.GARAGE_LEVELS[#Config.GARAGE_LEVELS].slots)
check("upgrade cost 1→2", Economy.upgradeCost(rules, 1) == 4000)
check("upgrade cost at max", Economy.upgradeCost(rules, #Config.GARAGE_LEVELS) == nil)
check("sell value", Economy.sellValue(rules, 2500) == 1250)

-- Garaj binasının adları (World/Depots her seviyede başka bina kurar; panel "Sonraki: <ad>" yazar)
do
	local seenTr, seenEn, badName = {}, {}, nil
	for level, entry in Config.GARAGE_LEVELS do
		local name, nameEn = (entry :: any).name, (entry :: any).nameEn
		if type(name) ~= "string" or name == "" or type(nameEn) ~= "string" or nameEn == "" then
			badName = badName or `seviye {level}`
		elseif seenTr[name] or seenEn[nameEn] then
			badName = badName or `seviye {level}: {name} / {nameEn} tekrar`
		end
		seenTr[name or ""], seenEn[nameEn or ""] = true, true
	end
	check("garage level names (TR + EN, distinct)", badName == nil, badName)
	local last = #Config.GARAGE_LEVELS
	check("garage level count = building count (6)", last == 6, tostring(last))
	check(
		"garage level name by language",
		Config.garageLevelName(1, "tr") == "Kulübe"
			and Config.garageLevelName(1, "en") == "Shed"
			and Config.garageLevelName(5, "tr") == "Otogar"
			and Config.garageLevelName(5, "en") == "Terminal",
		`{Config.garageLevelName(1, "tr")} / {Config.garageLevelName(5, "en")}`
	)
	check(
		"garage level name clamps",
		Config.garageLevelName(0, "en") == Config.GARAGE_LEVELS[1].nameEn
			and Config.garageLevelName(99, "tr") == Config.GARAGE_LEVELS[last].name
			and Config.garageLevelName(0 / 0, "tr") == Config.GARAGE_LEVELS[1].name
	)
	local upgraded = Strings.fill(Strings.en.GarageUpgraded, { name = "Terminal", level = 5, slots = 16 })
	check("upgrade notice names the building", string.find(upgraded, "Terminal", 1, true) ~= nil, upgraded)
end

-- Erken oyun dengesi: ilk dolmuş tek hatta ~5 dakikada kendini çıkarsın (2–10 dk arası kabul)
do
	local dolmus = assert(Config.busModel("dolmus"))
	local length = 400
	local cycle = 2 * (length / dolmus.speed + Config.DWELL_SECONDS)
	local perCycle = 2 * Economy.tripIncome(rules, length, dolmus.capacity, 1)
	local payback = dolmus.price / perCycle * cycle
	check("dolmuş payback 2–10 min", payback > 120 and payback < 600, `{math.floor(payback)} sn`)
end

-- ---------------------------------------------------------------- Config
do
	local seen = {}
	for _, bus in Config.BUSES do
		check(`bus {bus.id} unique`, not seen[bus.id])
		seen[bus.id] = true
		check(`bus {bus.id} sane`, bus.price > 0 and bus.capacity > 0 and bus.speed > 0 and bus.length > 0)
		check(`bus {bus.id} color`, string.match(bus.color, "^#%x%x%x%x%x%x$") ~= nil)
		check(`bus {bus.id} english`, bus.nameEn ~= "" and bus.descriptionEn ~= "")
		check(
			`bus {bus.id} name by lang`,
			Config.busName(bus, "en") == bus.nameEn and Config.busName(bus, "tr") == bus.name
		)
		if bus.pass then
			check(`bus {bus.id} pass exists`, Config.gamePass(bus.pass) ~= nil)
		end
	end
	check("start money buys first bus", Config.START_MONEY >= Config.BUSES[1].price)
	for _, pass in Config.GAME_PASSES do
		check(`pass {pass.key} english`, pass.nameEn ~= "" and pass.descriptionEn ~= "")
	end
end

-- ---------------------------------------------------------------- İlk dakika rehberi (TutorialFlow)
do
	-- adım gerçek durumdan: otobüs → hat → atama → ilk gelir
	check("tutorial step 1: no bus", TutorialFlow.step(0, 0, 0) == 1)
	check("tutorial step 1: line but no bus", TutorialFlow.step(0, 2, 0) == 1)
	check("tutorial step 2: bus, no line", TutorialFlow.step(1, 0, 0) == 2)
	check("tutorial step 3: bus and line, idle", TutorialFlow.step(1, 1, 0) == 3)
	check("tutorial step 4: bus on a line", TutorialFlow.step(2, 1, 1) == 4)
	check("tutorial step NaN safe", TutorialFlow.step(0 / 0, 0 / 0, 0 / 0) == 1)
	check("tutorial steps count", TutorialFlow.STEPS == 4)
	check(
		"tutorial visible step only while active",
		TutorialFlow.visibleStep("active", 1, 0, 0) == 2
			and TutorialFlow.visibleStep("done", 1, 0, 0) == 0
			and TutorialFlow.visibleStep("skipped", 0, 0, 0) == 0
	)

	-- kayıttan durum: geçerli değer korunur; eksik/bozuksa ilerlemesi olan eski oyuncu bitirmiş sayılır
	check("tutorial status keeps active", TutorialFlow.status("active", true) == "active")
	check("tutorial status keeps done", TutorialFlow.status("done", false) == "done")
	check("tutorial status keeps skipped", TutorialFlow.status("skipped", false) == "skipped")
	check("tutorial legacy with progress → done", TutorialFlow.status(nil, true) == "done")
	check("tutorial legacy without progress → active", TutorialFlow.status(nil, false) == "active")
	check("tutorial bad value → derived", TutorialFlow.status(42, false) == "active")
	check("tutorial bad string → derived", TutorialFlow.status("DONE", true) == "done")

	-- ödül yalnız active → done geçişinde: ikinci gelir, atlanmış ya da bitmiş rehber ödül vermez
	local status, reward = TutorialFlow.complete("active")
	check("tutorial complete rewards once", status == "done" and reward == true)
	local again, rewardAgain = TutorialFlow.complete(status)
	check("tutorial complete twice no reward", again == "done" and rewardAgain == false)
	local skippedDone, skippedReward = TutorialFlow.complete("skipped")
	check("tutorial complete after skip no reward", skippedDone == "skipped" and skippedReward == false)
	local skipped, changed = TutorialFlow.skip("active")
	check("tutorial skip", skipped == "skipped" and changed == true)
	local doneSkip, doneChanged = TutorialFlow.skip("done")
	check("tutorial skip after done ignored", doneSkip == "done" and doneChanged == false)

	-- adımın düğmesi: galeri → haritada yeni hat → hatlar → (bekleme) yok
	local t1, a1 = TutorialFlow.target(1)
	local t2, a2 = TutorialFlow.target(2)
	local t3, a3 = TutorialFlow.target(3)
	local t4, a4 = TutorialFlow.target(4)
	check("tutorial target 1", t1 == "gallery" and a1 == nil)
	check("tutorial target 2", t2 == "lines" and a2 == "new")
	check("tutorial target 3", t3 == "lines" and a3 == nil)
	check("tutorial target 4", t4 == nil and a4 == nil)
	check("tutorial target 0", TutorialFlow.target(0) == nil)

	-- başlangıç ödülü küçük (başlangıç parasının %10–50'si) ve ilk dolmuş + kısa hattan sonra ikinci dolmuşa yeter
	local starterReward = Config.TUTORIAL_REWARD
	local cheapest = math.huge
	for _, bus in Config.BUSES do
		if not bus.pass then
			cheapest = math.min(cheapest, bus.price)
		end
	end
	check(
		"tutorial reward small",
		starterReward >= Config.START_MONEY * 0.1 and starterReward <= Config.START_MONEY * 0.5,
		tostring(starterReward)
	)
	check(
		"tutorial reward buys a second bus",
		Config.START_MONEY - cheapest - Economy.lineFee(rules, 400) + starterReward >= cheapest,
		tostring(starterReward)
	)
end

-- ---------------------------------------------------------------- Günlük ödül (DailyReward)
do
	local function state(lastDay: number, streak: number, claims: number): DailyReward.State
		return { lastDay = lastDay, streak = streak, claims = claims }
	end
	local function status(s: DailyReward.State, today: number): string
		local claimable, day = DailyReward.status(s, today)
		return `{claimable}/{day}`
	end

	check("daily dayOf", DailyReward.dayOf(0) == 0 and DailyReward.dayOf(86399) == 0 and DailyReward.dayOf(86400) == 1)
	check("daily dayOf real time", DailyReward.dayOf(1700000000) == 19675)
	check("daily dayOf bad", DailyReward.dayOf(0 / 0) == 0 and DailyReward.dayOf(-5) == 0)
	check("daily dayOf inf", DailyReward.dayOf(math.huge) == 0)

	check("daily never claimed → day 1", status(state(0, 0, 0), 100) == "true/1")
	check("daily same day → not claimable", status(state(100, 1, 1), 100) == "false/1")
	check("daily next day → day 2", status(state(100, 1, 1), 101) == "true/2")
	check("daily day 6 → day 7", status(state(100, 6, 6), 101) == "true/7")
	check("daily after day 7 → day 1", status(state(100, 7, 7), 101) == "true/1")
	check("daily missed a day → day 1", status(state(100, 3, 3), 102) == "true/1")
	check("daily missed many days → day 1", status(state(100, 5, 5), 400) == "true/1")
	check("daily clock went back → not claimable", status(state(100, 3, 3), 99) == "false/3")
	check("daily broken streak 0 → day 1", status(state(100, 0, 0), 101) == "true/1")

	-- alım: yeni durum döner, verilen durum değişmez; aynı gün ikinci alım yok
	local fresh = state(0, 0, 0)
	local first, firstDay = DailyReward.claim(fresh, 500)
	check(
		"daily claim day 1",
		first ~= nil and firstDay == 1 and first.lastDay == 500 and first.streak == 1 and first.claims == 1
	)
	check("daily claim keeps input", fresh.lastDay == 0 and fresh.streak == 0 and fresh.claims == 0)
	local again, againDay = DailyReward.claim(first :: DailyReward.State, 500)
	check("daily claim twice same day", again == nil and againDay == 1)

	-- sekiz gün art arda: 1..7, sonra yeniden 1; bir gün atlanınca 1
	local current = fresh
	local days = {}
	for offset = 0, 7 do
		local claimed, day = DailyReward.claim(current, 1000 + offset)
		if claimed then
			current = claimed
		end
		table.insert(days, day)
	end
	check("daily 8-day cycle", table.concat(days, ",") == "1,2,3,4,5,6,7,1", table.concat(days, ","))
	check("daily claims counted", current.claims == 8, tostring(current.claims))
	local skipped, skippedDay = DailyReward.claim(current, 1009)
	check("daily skip resets", skipped ~= nil and skippedDay == 1 and skipped.streak == 1)

	-- tutar: taban × (1 + gelir/adım), en çok (1 + MAX_BONUS), 10 dolara aşağı yuvarlı
	local rewardRules = Config :: any
	local base = Config.DAILY_REWARDS
	check("daily rewards 7 days", #base == 7)
	local increasing = true
	for day = 2, #base do
		increasing = increasing and base[day] > base[day - 1]
	end
	check("daily rewards increase, day 7 biggest", increasing)
	check("daily amount no income", DailyReward.amount(rewardRules, 1, 0) == base[1])
	check("daily amount day 7", DailyReward.amount(rewardRules, 7, 0) == base[7])
	local half = Config.DAILY_INCOME_STEP / 2
	check(
		"daily amount with income",
		DailyReward.amount(rewardRules, 1, half) == math.floor(base[1] * 1.5 / 10) * 10,
		tostring(DailyReward.amount(rewardRules, 1, half))
	)
	local capped = DailyReward.amount(rewardRules, 7, 1e12)
	check("daily amount capped", capped == base[7] * (1 + Config.DAILY_MAX_BONUS), tostring(capped))
	check("daily amount rounded to 10", DailyReward.amount(rewardRules, 2, 13333) % 10 == 0)
	check(
		"daily amount day clamps",
		DailyReward.amount(rewardRules, 0, 0) == base[1]
			and DailyReward.amount(rewardRules, 99, 0) == base[7]
			and DailyReward.amount(rewardRules, 0 / 0, 0) == base[1]
	)
	check(
		"daily amount bad income",
		DailyReward.amount(rewardRules, 3, 0 / 0) == base[3] and DailyReward.amount(rewardRules, 3, -500) == base[3]
	)
	for _, income in { 0, 5000, 40000, 1e9 } do
		local list = DailyReward.amounts(rewardRules, income)
		local ok = #list == 7
		for day = 2, #list do
			ok = ok and list[day] > list[day - 1]
		end
		check(`daily amounts increase (income {income})`, ok)
	end
	check(
		"daily more income → more reward",
		DailyReward.amount(rewardRules, 4, 60000) > DailyReward.amount(rewardRules, 4, 20000)
	)

	-- ekonomi: 1. gün küçük ama işe yarar, en büyük ödül bile en pahalı aracın yarısını geçmez
	local cheapest, priciest = math.huge, 0
	for _, bus in Config.BUSES do
		priciest = math.max(priciest, bus.price)
		if not bus.pass then
			cheapest = math.min(cheapest, bus.price)
		end
	end
	check("daily day 1 below first bus", base[1] <= cheapest and base[1] >= cheapest * 0.1, tostring(base[1]))
	check("daily max reward bounded", capped <= priciest / 2, `{capped} / {priciest}`)

	-- gelir sayacı: bugünkü kazanç ertesi gün "önceki" olur; ölçü bugünden önceki son oynanan gün
	local income: DailyReward.Income = { day = 0, today = 0, previous = 0 }
	DailyReward.record(income, 10, 100)
	DailyReward.record(income, 10, 50)
	check("daily record same day", income.day == 10 and income.today == 150 and income.previous == 0)
	check("daily reference today → previous", DailyReward.reference(income, 10) == 0)
	check("daily reference next day → open counter", DailyReward.reference(income, 11) == 150)
	DailyReward.record(income, 11, 30)
	check("daily record rolls over", income.day == 11 and income.today == 30 and income.previous == 150)
	check("daily reference stable during day", DailyReward.reference(income, 11) == 150)
	DailyReward.record(income, 14, 5)
	check("daily record after gap", income.previous == 30 and income.today == 5 and income.day == 14)
	DailyReward.record(income, 14, 0 / 0)
	DailyReward.record(income, 14, -40)
	check("daily record ignores bad amounts", income.today == 5)
	DailyReward.record(income, 12, 7)
	check("daily record clock back → open counter", income.day == 14 and income.today == 12)
	local quiet: DailyReward.Income = { day = 5, today = 0, previous = 40 }
	DailyReward.record(quiet, 6, 10)
	check("daily record keeps last played day", quiet.previous == 40 and quiet.today == 10)

	-- eski ya da bozuk kayıt
	local empty = DailyReward.sanitizeState(nil)
	check("daily sanitize nil", empty.lastDay == 0 and empty.streak == 0 and empty.claims == 0)
	local bad = DailyReward.sanitizeState({ lastDay = -3, streak = 99, claims = "x" })
	check("daily sanitize bad", bad.lastDay == 0 and bad.streak == 7 and bad.claims == 0)
	local fractional = DailyReward.sanitizeState({ lastDay = 19675.7, streak = 3.2, claims = 4 })
	check("daily sanitize floors", fractional.lastDay == 19675 and fractional.streak == 3 and fractional.claims == 4)
	local log = DailyReward.sanitizeIncome({ day = 0 / 0, today = math.huge, previous = 12.9 })
	check("daily sanitize income", log.day == 0 and log.today == 0 and log.previous == 12)
	local noLog = DailyReward.sanitizeIncome("bozuk")
	check("daily sanitize income nil", noLog.day == 0 and noLog.today == 0 and noLog.previous == 0)
end

-- ---------------------------------------------------------------- Hedefler (Goals)
do
	local function stats(values: { [string]: number }): Goals.Stats
		return {
			buses = values.buses or 0,
			lines = values.lines or 0,
			garage = values.garage or 0,
			lineBuses = values.lineBuses or 0,
			passengers = values.passengers or 0,
			earned = values.earned or 0,
		}
	end
	local defs: { Goals.Def } = {
		{ id = "a", stat = "buses", target = 1, reward = 10 },
		{ id = "b", stat = "passengers", target = 100, reward = 20 },
		{ id = "c", stat = "nope", target = 1, reward = 30 },
		{ id = "d", stat = "lineBuses", target = 3, reward = 40 },
	}

	check("goals busiest empty", Goals.busiest({}) == 0)
	check("goals busiest", Goals.busiest({ "h1", "h2", "h1" }) == 2 and Goals.busiest({ "h1", "h1", "h1", "h2" }) == 3)
	check("goals value", Goals.value(defs[2], stats({ passengers = 42 })) == 42)
	check("goals value unknown stat", Goals.value(defs[3], stats({ buses = 5 })) == 0)
	check(
		"goals value bad numbers",
		Goals.value(defs[2], stats({ passengers = 0 / 0 })) == 0
			and Goals.value(defs[2], stats({ passengers = math.huge })) == 0
			and Goals.value(defs[2], stats({ passengers = -5 })) == 0
	)
	check("goals find", Goals.find(defs, "b") == defs[2] and Goals.find(defs, "zz") == nil)

	local reached = Goals.evaluate(defs, stats({ buses = 1, passengers = 50 }), {})
	check("goals evaluate", table.concat(reached, ",") == "a", table.concat(reached, ","))
	reached = Goals.evaluate(defs, stats({ buses = 2, passengers = 100, lineBuses = 3 }), { a = "claimed" })
	check("goals evaluate skips saved", table.concat(reached, ",") == "b,d", table.concat(reached, ","))
	reached = Goals.evaluate(defs, stats({ buses = 9, passengers = 9e9, lineBuses = 9 }), {})
	check("goals unknown stat never done", table.find(reached, "c") == nil)

	local view = Goals.view(defs, stats({ passengers = 250, lineBuses = 1.7 }), { b = "done", a = "claimed" })
	check("goals view count", #view == #defs)
	check("goals view claimed", view[1].status == "claimed" and view[1].progress == 1)
	check("goals view done", view[2].status == "done" and view[2].progress == 100)
	check("goals view active", view[3].status == "active" and view[3].progress == 0)
	check("goals view floors progress", view[4].status == "active" and view[4].progress == 1)
	local clamped = Goals.view(defs, stats({ passengers = 250 }), {})
	check("goals view clamps progress", clamped[2].progress == 100 and clamped[2].status == "active")

	check("goals claimable done", Goals.claimable(defs, { a = "done" }, "a") == defs[1])
	check("goals claimable claimed", Goals.claimable(defs, { a = "claimed" }, "a") == nil)
	check("goals claimable active", Goals.claimable(defs, {}, "a") == nil)
	check("goals claimable unknown", Goals.claimable(defs, { x = "done" } :: any, "x") == nil)

	local saved = Goals.sanitize(defs, { a = "done", b = "claimed", c = "weird", zz = "done", [1] = "done" })
	local keys = {}
	for id, value in saved do
		table.insert(keys, `{id}={value}`)
	end
	table.sort(keys)
	check("goals sanitize", table.concat(keys, ",") == "a=done,b=claimed,zz=done", table.concat(keys, ","))
	check("goals sanitize non-table", next(Goals.sanitize(defs, "x")) == nil and next(Goals.sanitize(defs, nil)) == nil)

	-- bilmediği hedefin durumu korunur (eski sürümle açık kalan sunucu yeni hedefin "claimed" durumunu silmesin);
	-- bozuk kimlik ve geçersiz durum düşer, bilinmeyen kayıt sayısı sınırlıdır, korunan hedef görünmez ve alınamaz
	local mixed = Goals.sanitize(defs, {
		a = "claimed",
		city2 = "claimed",
		city3 = "done",
		["bozuk kimlik!"] = "claimed",
		[string.rep("x", 40)] = "claimed",
		odd = "weird",
		num = 1,
	})
	check(
		"goals sanitize keeps unknown statuses",
		mixed.a == "claimed" and mixed.city2 == "claimed" and mixed.city3 == "done",
		`{tostring(mixed.city2)} {tostring(mixed.city3)}`
	)
	check(
		"goals sanitize drops bad unknown entries",
		mixed["bozuk kimlik!"] == nil and mixed[string.rep("x", 40)] == nil and mixed.odd == nil and mixed.num == nil
	)
	local many: { [string]: string } = {}
	for index = 1, 100 do
		many[`yeni{index}`] = "claimed"
	end
	local bounded = 0
	for _ in Goals.sanitize(defs, many) do
		bounded += 1
	end
	check("goals sanitize bounds unknown entries", bounded == Goals.MAX_UNKNOWN, tostring(bounded))
	-- eski sunucu (yalnız a, b) kaydı yeniden yazar; yeni sunucu (a, b, city2) ödülü ikinci kez vermez
	local newDefs: { Goals.Def } = { defs[1], defs[2], { id = "city2", stat = "buses", target = 1, reward = 99 } }
	local roundTrip = Goals.sanitize(newDefs, Goals.sanitize({ defs[1], defs[2] }, { city2 = "claimed" }))
	check(
		"goals sanitize round trip keeps claimed",
		roundTrip.city2 == "claimed" and Goals.claimable(newDefs, roundTrip, "city2") == nil
	)
	check(
		"goals unknown saved stays hidden",
		#Goals.view(defs, stats({}), mixed) == #defs and Goals.claimable(defs, mixed, "city3") == nil
	)
	check(
		"goals evaluate ignores unknown saved",
		#Goals.evaluate(defs, stats({ buses = 1 }), { city2 = "claimed" }) == 1
	)

	local function info(id: string, status: Goals.Status): Goals.Info
		return { id = id, progress = 0, status = status }
	end
	local list = { info("a", "active"), info("b", "claimed"), info("c", "done"), info("d", "done") }
	check("goals pending", Goals.pending(list) == 2)
	check("goals newlyDone first state", #Goals.newlyDone(nil, list) == 0)
	local newly =
		Goals.newlyDone({ info("a", "active"), info("b", "active"), info("c", "done"), info("d", "active") }, list)
	check("goals newlyDone", table.concat(newly, ",") == "d", table.concat(newly, ","))
	local order = {}
	for _, goal in Goals.sorted(list) do
		table.insert(order, goal.id)
	end
	check("goals sorted", table.concat(order, ",") == "c,d,a,b", table.concat(order, ","))
	check("goals sorted keeps input", list[1].id == "a" and list[3].id == "c")

	-- Config.GOALS: 10–12 hedef, kimlikler benzersiz ve uzak istekte geçerli (Guard.id), sayaçlar bilinen
	check("config goals count", #Config.GOALS >= 10 and #Config.GOALS <= 12, tostring(#Config.GOALS))
	local seen: { [string]: boolean } = {}
	local lastByStat: { [string]: { target: number, reward: number } } = {}
	for _, goal in Config.GOALS do
		check(`goal {goal.id} unique`, not seen[goal.id])
		seen[goal.id] = true
		check(`goal {goal.id} id valid`, #goal.id <= 24 and string.match(goal.id, "^[%w_]+$") ~= nil)
		check(`goal {goal.id} sane`, goal.target > 0 and goal.reward > 0 and goal.reward == math.floor(goal.reward))
		local probe = stats({ [goal.stat] = goal.target })
		check(`goal {goal.id} stat known`, Goals.value(goal, probe) == goal.target, goal.stat)
		local previous = lastByStat[goal.stat]
		if previous then
			check(`goal {goal.id} harder pays more`, goal.target > previous.target and goal.reward > previous.reward)
		end
		lastByStat[goal.stat] = { target = goal.target, reward = goal.reward }
	end
	-- ilk hedefler rehberle aynı anda tamamlanır: ilk otobüs ve ilk hat
	check("config first goals", Config.GOALS[1].id == "bus1" and Config.GOALS[2].id == "line1")
	local tooBig = 0
	for _, goal in Config.GOALS do
		if goal.reward > 100000 then
			tooBig += 1
		end
	end
	check("config goal rewards bounded", tooBig == 0)
end

-- ---------------------------------------------------------------- yol arabaları (Traffic) ve konfeti (Confetti)
do
	-- en çok 15 araba, yalnız yakın görünümde (600 stud'dan uzakta hiç), dünya haritasında hiç
	local most = 0
	for distance = 0, 7000, 10 do
		most = math.max(most, Traffic.count(distance, false))
		if distance > 600 and Traffic.count(distance, false) ~= 0 then
			most = math.huge
		end
	end
	check("traffic at most 15 cars, none beyond 600 studs", Traffic.MAX == 15 and most == 15, tostring(most))
	check("traffic far limit ~600", Traffic.FAR == 600 and Traffic.count(601, false) == 0)
	check("traffic near full", Traffic.count(120, false) == 15 and Traffic.count(Traffic.NEAR, false) == 15)
	check("traffic thins with distance", Traffic.count(600, false) >= 1 and Traffic.count(600, false) < 15)
	check("traffic none on world map", Traffic.count(120, true) == 0 and Traffic.count(400, true) == 0)
	check("traffic nan distance", Traffic.count(0 / 0, false) == 0)
	check("traffic radius bounded", Traffic.radius(100) >= 60 and Traffic.radius(600) <= 260)
	-- yassı: tepesi yol + 0,1, en alçak hat şeridinin üst yüzü (yol + 0,12) altında
	check("traffic cars flat, below line ribbons", Traffic.HEIGHT > 0 and Traffic.HEIGHT < 0.12)

	-- konfeti yalnız rebirth ve yeni bölgede; ilk durumda ve başka değişikliklerde yok
	local function progress(rebirths: number, regions: { string }): Confetti.Progress
		return { rebirths = rebirths, regions = #regions }
	end
	check("confetti not on first state", not Confetti.fires(nil, progress(1, { "europe" })))
	check("confetti on rebirth", Confetti.fires(progress(0, {}), progress(1, { "europe" })))
	check("confetti on rebirth, same regions", Confetti.fires(progress(2, { "europe" }), progress(3, { "europe" })))
	check("confetti on region unlock", Confetti.fires(progress(1, { "europe" }), progress(1, { "europe", "china" })))
	check("confetti not without big moment", not Confetti.fires(progress(1, { "europe" }), progress(1, { "europe" })))
	check("confetti short and light", Confetti.DURATION >= 1 and Confetti.DURATION <= 2 and Confetti.COUNT <= 40)
end

-- ---------------------------------------------------------------- Sesler (Sounds) ve ayarlar (Settings)
do
	local EFFECTS = { "tap", "open", "close", "purchase", "cash", "arrival", "fanfare", "error" }
	local ok, bad = Sounds.validRegions()
	check("sounds regions valid", ok, bad)
	local missing: { string } = {}
	for _, name in EFFECTS do
		local region = Sounds.region(name)
		if not region or not Sounds.VOLUMES[name] or not Sounds.MIN_GAPS[name] then
			table.insert(missing, name)
		end
	end
	check("sounds every effect has region, volume, gap", #missing == 0, table.concat(missing, ", "))
	local regionCount = 0
	for _ in Sounds.REGIONS do
		regionCount += 1
	end
	check("sounds no unknown regions", regionCount == #EFFECTS, tostring(regionCount))
	check("sounds unknown region nil", Sounds.region("horn") == nil)

	-- parçalar arasında sessizlik var (bölge taşsa da öteki efekt duyulmaz), efektler kısa
	local list: { Sounds.Region } = {}
	for _, name in EFFECTS do
		local region = Sounds.region(name)
		if region then
			table.insert(list, region)
		end
	end
	table.sort(list, function(a, b)
		return a.start < b.start
	end)
	local gapsOk, shortOk = true, true
	for index, region in list do
		local nextRegion = list[index + 1]
		if nextRegion and nextRegion.start - region.stop < 0.25 then
			gapsOk = false
		end
		if region.stop - region.start > 2.5 then
			shortOk = false
		end
	end
	check("sounds silence between effects", gapsOk)
	check("sounds effects short", shortOk)
	check("sounds sprite length covers regions", list[#list] ~= nil and list[#list].stop <= Sounds.SPRITE_LENGTH)
	check(
		"sounds music loop 60-120 s",
		Sounds.MUSIC_LENGTH >= 60 and Sounds.MUSIC_LENGTH <= 120,
		tostring(Sounds.MUSIC_LENGTH)
	)
	check("sounds music quiet", Sounds.MUSIC_VOLUME > 0 and Sounds.MUSIC_VOLUME <= 0.5)
	check("sounds cash gap ~0.6 s", near(Sounds.MIN_GAPS["cash"] or 0, 0.6, 0.05))
	-- gelir sesinin perdesi: 1 ± CASH_PITCH (küçük), öbür efektler hep 1
	check("sounds cash pitch small", Sounds.CASH_PITCH > 0 and Sounds.CASH_PITCH <= 0.08)
	check(
		"sounds cash pitch range",
		near(Sounds.pitch("cash", 0), 1 - Sounds.CASH_PITCH)
			and near(Sounds.pitch("cash", 1), 1 + Sounds.CASH_PITCH)
			and near(Sounds.pitch("cash", 0.5), 1)
			and near(Sounds.pitch("cash", 7), 1 + Sounds.CASH_PITCH)
	)
	check("sounds other effects fixed pitch", Sounds.pitch("tap", 0) == 1 and Sounds.pitch("fanfare", 1) == 1)

	-- varlık adresi: 0 ya da bozuk numara → nil (ses kurulmaz)
	check("sounds uri zero", Sounds.uri(0) == nil and Sounds.uri(-5) == nil and Sounds.uri(1.5) == nil)
	check("sounds uri", Sounds.uri(123) == "rbxassetid://123")
	check("sounds uri big id", Sounds.uri(99642543062515) == "rbxassetid://99642543062515", Sounds.uri(99642543062515))
	check("sounds ids are integers", Sounds.SPRITE_ID >= 0 and Sounds.SPRITE_ID % 1 == 0 and Sounds.MUSIC_ID % 1 == 0)

	-- sıklık kapısı: en az aralık, art arda gelince kısılma, seyrekleşince tam ses
	local gate = Sounds.gate()
	local first, firstScale = Sounds.throttle(gate, 10, 0.4)
	check("throttle first plays full", first and firstScale == 1, tostring(firstScale))
	local early = Sounds.throttle(gate, 10.1, 0.4)
	check("throttle too soon blocked", not early)
	check("throttle blocked call keeps gate", gate.last == 10)
	local scales: { number } = {}
	local allowed = 0
	for step = 1, 20 do
		-- 0,2 sn adımlar, 0,35 sn en az aralık: her ikinci istek çalar (kayan nokta sınırına düşmesin)
		local played, scale = Sounds.throttle(gate, 10 + step * 0.2, 0.35)
		if played then
			allowed += 1
			table.insert(scales, scale)
		end
	end
	check("throttle at most one per gap", allowed == 10, `{allowed} çalış`)
	local decreasing = true
	for index = 2, #scales do
		if scales[index] > scales[index - 1] + 1e-9 then
			decreasing = false
		end
	end
	check("throttle frequent gets quieter", decreasing and scales[1] < 1, tostring(scales[1]))
	check("throttle floor", near(scales[#scales], Sounds.MIN_SCALE), tostring(scales[#scales]))
	local _, rested = Sounds.throttle(gate, 200, 0.4)
	check("throttle rested back to full", rested > 0.99, tostring(rested))
	local fresh = Sounds.gate()
	local _, slowScale = Sounds.throttle(fresh, 0, 0.4)
	local _, slowScale2 = Sounds.throttle(fresh, 8, 0.4)
	check("throttle rare stays loud", slowScale == 1 and slowScale2 > 0.95, tostring(slowScale2))

	-- ayarlar: varsayılan açık, bozuk kayıt varsayılana döner, yalnız bilinen anahtar ve boolean değer
	local defaults = Settings.default()
	check("settings default on", defaults.music == true and defaults.sfx == true)
	local clean = Settings.sanitize({ music = false })
	check("settings sanitize keeps valid", clean.music == false and clean.sfx == true)
	local broken = Settings.sanitize({ music = "no", sfx = 0 })
	check("settings sanitize broken", broken.music == true and broken.sfx == true)
	check("settings sanitize non-table", Settings.sanitize(nil).music == true and Settings.sanitize(5).sfx == true)
	check("settings key", Settings.key("music") == "music" and Settings.key("sfx") == "sfx")
	check("settings unknown key", Settings.key("volume") == nil and Settings.key(1) == nil and Settings.key(nil) == nil)
	local live = Settings.default()
	check("settings apply change", Settings.apply(live, "music", false) and live.music == false and live.sfx)
	check("settings apply same value", not Settings.apply(live, "music", false))
	check("settings apply bad key", not Settings.apply(live, "volume", false) and live.sfx == true)
	check("settings apply non-boolean", not Settings.apply(live, "sfx", 0) and live.sfx == true)
	check("settings apply sfx", Settings.apply(live, "sfx", false) and live.sfx == false and live.music == false)
	check("settings keys", #Settings.KEYS == 4)
	-- üçüncü tur: yoğun saat bildirimi (varsayılan açık) ve otomatik dağıtım (varsayılan kapalı)
	check("settings rush/auto defaults", defaults.rush == true and defaults.auto == false)
	check("settings key rush/auto", Settings.key("rush") == "rush" and Settings.key("auto") == "auto")
	local old = Settings.sanitize({ music = false, sfx = true })
	check("settings old save gets new defaults", old.music == false and old.rush == true and old.auto == false)
	local mixed = Settings.sanitize({ rush = false, auto = true, extra = 1 })
	check("settings sanitize rush/auto", mixed.rush == false and mixed.auto == true and mixed.music == true)
	local bad = Settings.sanitize({ rush = "off", auto = 1 })
	check("settings sanitize bad rush/auto", bad.rush == true and bad.auto == false)
	local flags = Settings.default()
	check(
		"settings apply auto",
		Settings.apply(flags, "auto", true) and flags.auto == true and Settings.get(flags, "auto")
	)
	check("settings apply rush", Settings.apply(flags, "rush", false) and not Settings.get(flags, "rush"))
	check("settings apply auto non-boolean", not Settings.apply(flags, "auto", "yes") and flags.auto == true)
	check("settings get", Settings.get(flags, "music") and Settings.get(flags, "sfx") and flags.music and flags.sfx)
end

-- ---------------------------------------------------------------- Yönetici yetkisi (Admin)
do
	local OWNER = 12013472490
	local live: Admin.Place = { studio = false, creatorIsUser = true, creatorId = OWNER }
	local group: Admin.Place = { studio = false, creatorIsUser = false, creatorId = 777 }
	local studio: Admin.Place = { studio = true, creatorIsUser = false, creatorId = 0 }
	check("admin owner listed", Admin.OWNER_IDS[OWNER] == true)
	check("admin owner allowed live", Admin.allowed(OWNER, live))
	check("admin owner allowed even if group-owned", Admin.allowed(OWNER, group))
	check("admin other ids denied", not Admin.allowed(1001, live) and not Admin.allowed(OWNER + 1, live))
	check(
		"admin bad ids denied",
		not Admin.allowed(0, live) and not Admin.allowed(-1, live) and not Admin.allowed(0 / 0, live)
	)
	check("admin user creator allowed", Admin.allowed(42, { studio = false, creatorIsUser = true, creatorId = 42 }))
	check("admin group creator id denied", not Admin.allowed(777, group))
	check("admin unpublished denied", not Admin.allowed(0, { studio = false, creatorIsUser = true, creatorId = 0 }))
	check("admin studio allowed", Admin.allowed(1001, studio) and Admin.allowed(-1, studio))
end

-- ---------------------------------------------------------------- RoadGraph
do
	local g = RoadGraph.new()
	local a = RoadGraph.addNode(g, { x = 0, z = 0 })
	local b = RoadGraph.addNode(g, { x = 100, z = 0 })
	local c = RoadGraph.addNode(g, { x = 100, z = 100 })
	local d = RoadGraph.addNode(g, { x = 0, z = 100 })
	RoadGraph.connect(g, a, b)
	RoadGraph.connect(g, b, c)
	RoadGraph.connect(g, c, d)
	RoadGraph.connect(g, d, a)
	local path = RoadGraph.shortestPath(g, a, c)
	check("square path length 3", path ~= nil and #path == 3)
	local mid = RoadGraph.splitEdge(g, a, b, 0.5)
	check("split node position", near(g.nodes[mid].x, 50) and near(g.nodes[mid].z, 0))
	check("split keeps connectivity", RoadGraph.shortestPath(g, a, b) ~= nil)
	local via = assert(RoadGraph.shortestPath(g, a, b))
	check("split path goes through mid", #via == 3 and via[2] == mid)
	-- Engelli düğüm: a→b yolu mid'den geçemezse karenin öbür yanından dolanır
	local around = assert(RoadGraph.shortestPath(g, a, b, { [mid] = true }), "engelli yol bulunamadı")
	check("blocked node avoided", table.find(around, mid) == nil and #around == 4, `{#around}`)
	check("blocked target still reachable", RoadGraph.shortestPath(g, a, mid, { [mid] = true }) ~= nil)
	local lonely = RoadGraph.addNode(g, { x = 500, z = 500 })
	check("unreachable → nil", RoadGraph.shortestPath(g, a, lonely) == nil)

	-- Sağ şerit: -Z'ye (kuzeye) giden araç +X'e kayar
	local north = RoadGraph.offset({ { x = 0, z = 0 }, { x = 0, z = -100 } }, 5)
	check("offset right of northbound is +X", near(north[1].x, 5) and near(north[2].x, 5))
	local east = RoadGraph.offset({ { x = 0, z = 0 }, { x = 100, z = 0 } }, 5)
	check("offset right of eastbound is +Z", near(east[1].z, 5) and near(east[2].z, 5))
	-- Dik dönüşte köşe her iki parçaya da 5 uzaklıkta
	local turn = RoadGraph.offset({ { x = 0, z = 0 }, { x = 100, z = 0 }, { x = 100, z = 100 } }, 5)
	check("corner offset", near(turn[2].x, 95) and near(turn[2].z, 5), `{turn[2].x},{turn[2].z}`)

	local line = { { x = 0, z = 0 }, { x = 100, z = 0 }, { x = 100, z = 100 } }
	check("length", near(RoadGraph.length(line), 200))
	local smooth = RoadGraph.smooth(line, 10, 4)
	check("smooth adds points", #smooth > #line)
	check("smooth keeps ends", near(smooth[1].x, 0) and near(smooth[#smooth].z, 100))
	check("smooth shortens corner", RoadGraph.length(smooth) < 200 and RoadGraph.length(smooth) > 190)
	local p, dx, dz = RoadGraph.sample(line, 150)
	check("sample on second segment", near(p.x, 100) and near(p.z, 50) and near(dx, 0) and near(dz, 1))
	local endP = RoadGraph.sample(line, 9999)
	check("sample clamps to end", near(endP.x, 100) and near(endP.z, 100))
	local flat = RoadGraph.flatten(line)
	check("flatten", #flat == 6 and flat[3] == 100)
	local back = RoadGraph.unflatten(flat)
	check("unflatten", #back == 3 and near(back[3].z, 100))
end

-- ---------------------------------------------------------------- LineBundle (hat demeti)
-- Doğuya (+X) giden hattın solu kuzeydir (-Z). Aralık 4: iki hatlık demette ±2, üç hatlıkta −4, 0, +4.
do
	local SPACING = 4
	-- index. nokta (x, z) konumunda mı
	local function at(flat: { number }, index: number, x: number, z: number): boolean
		return near(flat[index * 2 - 1], x) and near(flat[index * 2], z)
	end
	local function sameArray(a: { number }, b: { number }): boolean
		if #a ~= #b then
			return false
		end
		for i = 1, #a do
			local bothNaN = a[i] ~= a[i] and b[i] ~= b[i]
			if a[i] ~= b[i] and not bothNaN then
				return false
			end
		end
		return true
	end

	-- Ortadaki bölümü paylaşan iki hat: a kuzeyden gelip kuzeye döner, b güneyden gelip güneye
	local a = { 0, -100, 0, 0, 100, 0, 200, 0, 200, -100 }
	local b = { 0, 100, 0, 0, 100, 0, 200, 0, 200, 100 }
	local pair = LineBundle.bundle({ { id = "a", flat = a }, { id = "b", flat = b } }, SPACING)
	local pa, pb = pair.a, pair.b
	check("bundle keeps length", #pa == #a and #pb == #b, `{#pa}/{#pb}`)
	check("bundle shared a north", at(pa, 2, 0, -2) and at(pa, 3, 100, -2) and at(pa, 4, 200, -2))
	check("bundle shared b south", at(pb, 2, 0, 2) and at(pb, 3, 100, 2) and at(pb, 4, 200, 2))
	check("bundle unshared ends a", at(pa, 1, 0, -100) and at(pa, 5, 200, -100))
	check("bundle unshared ends b", at(pb, 1, 0, 100) and at(pb, 5, 200, 100))
	check("bundle input untouched", a[4] == 0 and b[4] == 0 and pa ~= a)
	local lanes = LineBundle.lanes({ LineBundle.path(a), LineBundle.path(b) })
	check("lanes half spacing", sameArray(lanes[1], { 0, 0.5, 0.5, 0 }) and sameArray(lanes[2], { 0, -0.5, -0.5, 0 }))
	check("lanes shifted", LineBundle.shifted(lanes[1]) and not LineBundle.shifted({ 0, 0 }))

	-- b ters yönde geçse ve listede önce gelse de yanlar aynı
	local back = { 200, 100, 200, 0, 100, 0, 0, 0, 0, 100 }
	local reversed = LineBundle.bundle({ { id = "b", flat = back }, { id = "a", flat = a } }, SPACING)
	local ra, rb = reversed.a, reversed.b
	check("bundle reversed a north", at(ra, 2, 0, -2) and at(ra, 3, 100, -2) and at(ra, 4, 200, -2))
	check("bundle reversed b south", at(rb, 2, 200, 2) and at(rb, 3, 100, 2) and at(rb, 4, 0, 2))
	check("bundle reversed ends", at(rb, 1, 200, 100) and at(rb, 5, 0, 100))

	-- Aynı yoldan üç hat: −s, 0, +s (hiç ayrılmıyorlarsa önce gelen solda)
	local straight = { 0, 0, 100, 0, 200, 0 }
	local trio = { { id = "1", flat = straight }, { id = "2", flat = straight }, { id = "3", flat = straight } }
	local three = LineBundle.bundle(trio, SPACING)
	local trioOk = true
	for i, z in { -SPACING, 0, SPACING } do
		local flat = three[tostring(i)]
		for k = 1, 3 do
			trioOk = trioOk and at(flat, k, (k - 1) * 100, z)
		end
	end
	check("bundle three lanes", trioOk)

	-- Sıra ayrılma yerine göre (girdi sırasından bağımsız): n kuzeye döner, s güneye, d düz gider. n ayrılınca
	-- kalan ikisi kesişmeden ortaya kayar; s de dönünce d yola oturur.
	local south = { 0, 0, 100, 0, 200, 0, 300, 0, 300, 100 }
	local north = { 0, 0, 100, 0, 200, 0, 200, -100 }
	local ahead = { 0, 0, 100, 0, 200, 0, 300, 0, 400, 0 }
	local forkLines = { { id = "s", flat = south }, { id = "n", flat = north }, { id = "d", flat = ahead } }
	local fork = LineBundle.bundle(forkLines, SPACING)
	local fs, fn, fd = fork.s, fork.n, fork.d
	check("bundle fork order", at(fn, 2, 100, -4) and at(fd, 2, 100, 0) and at(fs, 2, 100, 4))
	check("bundle fork split", at(fn, 3, 200, -4) and at(fd, 3, 200, -1) and at(fs, 3, 200, 3))
	check("bundle fork pair", at(fd, 4, 300, -1) and at(fs, 4, 300, 2))
	check("bundle fork ends", at(fs, 5, 300, 100) and at(fn, 4, 200, -100) and at(fd, 5, 400, 0))

	-- Paylaşmayan hat aynen döner (yeni dizi olarak); aralık 0 ya da bozuksa hiçbir şey kaymaz
	local alone = { 500, 500, 600, 500, 600, 600 }
	local apart = LineBundle.bundle({ { id = "x", flat = alone }, { id = "y", flat = straight } }, SPACING)
	check("bundle unshared unchanged", sameArray(apart.x, alone) and sameArray(apart.y, straight))
	check("bundle unshared new array", apart.x ~= alone)
	local still = LineBundle.bundle(trio, 0)
	check("bundle zero spacing", sameArray(still["1"], straight) and sameArray(still["3"], straight))
	check("bundle empty list", next(LineBundle.bundle({}, SPACING)) == nil)

	-- Bozuk girdiler hata vermez, çıktı girdiyle aynı uzunlukta: boş, tek sayı, tek nokta, üst üste noktalar,
	-- NaN / sonsuz, tek sayılı dizi, aynı parçadan iki kez geçen hat
	local nan, inf = 0 / 0, math.huge
	local broken: { { number } } = {
		{},
		{ 1 },
		{ 1, 2 },
		{ 1, 2, 1, 2 },
		{ nan, 0, 0, 0, 100, 0, 200, 0 },
		{ 0, 0, inf, 5, 100, 0, 100, 0, 200, 0, 7 },
		{ 0, 0, 100, 0, 0, 0 },
		{ 0, 0, 0.001, 0.002, 100, 0 },
	}
	local survived = true
	for _, spacing in { SPACING, 0, -1, nan, inf } do
		for _, flat in broken do
			local list = { { id = "x", flat = flat }, { id = "y", flat = straight } }
			local ok, result = pcall(LineBundle.bundle, list, spacing)
			survived = survived and ok and #result.x == #flat and #result.y == #straight
		end
	end
	check("bundle degenerate inputs", survived)
	local withNaN = LineBundle.bundle({ { id = "x", flat = broken[5] }, { id = "y", flat = straight } }, SPACING).x
	check("bundle NaN point stays", withNaN[1] ~= withNaN[1] and withNaN[2] == 0 and at(withNaN, 2, 0, -2))
	local withInf = LineBundle.bundle({ { id = "x", flat = broken[6] }, { id = "y", flat = straight } }, SPACING).x
	check("bundle inf point stays", withInf[3] == inf and withInf[4] == 5 and withInf[11] == 7)
	check("bundle duplicate points", at(withInf, 3, 100, -2) and at(withInf, 4, 100, -2) and at(withInf, 5, 200, -2))
	-- gidip dönen hat iki geçişte de aynı bantta (hangi yanda olduğu geri dönüş açısının +π / −π çıkmasına bağlı)
	local uTurn = LineBundle.bundle({ { id = "x", flat = broken[7] }, { id = "y", flat = straight } }, SPACING).x
	local lane = uTurn[2]
	check("bundle u-turn same lane", near(math.abs(lane), 2) and at(uTurn, 2, 100, lane) and at(uTurn, 3, 0, lane))
end

-- ---------------------------------------------------------------- LineMapCodec (başka oyuncuların hatları)
do
	local function copyOf(data: buffer, size: number?): buffer
		local length = size or buffer.len(data)
		local out = buffer.create(length)
		buffer.copy(out, 0, data, 0, math.min(length, buffer.len(data)))
		return out
	end
	local function sameNodes(a: { number }, b: { number }): boolean
		if #a ~= #b then
			return false
		end
		for i = 1, #a do
			if a[i] ~= b[i] then
				return false
			end
		end
		return true
	end

	-- gidiş-dönüş: konumlar, tam liste bayrağı, kalkan hat (boş düğüm), eksi ve büyük UserId
	local message: LineMapCodec.Message = {
		positions = { 5, 10.25, -3.5, 7, 0, 100, 65535, -8191.75, 8191.75 },
		owners = {
			{
				owner = 1002,
				full = false,
				routes = { { id = "h3", color = 3, nodes = { 5, 7 } }, { id = "h12", color = 12, nodes = {} } },
			},
			{ owner = -1, full = true, routes = {} },
			{ owner = 7123456789, full = true, routes = { { id = "line_9", color = 255, nodes = { 65535, 1 } } } },
		},
	}
	local data = LineMapCodec.encode(message)
	local size = LineMapCodec.HEADER_SIZE + 3 * LineMapCodec.POSITION_SIZE
	for _, owner in message.owners do
		size += LineMapCodec.ownerSize(owner)
	end
	check("linemap encoded size", buffer.len(data) == size, `{buffer.len(data)} ≠ {size}`)
	local back = LineMapCodec.decode(data)
	check("linemap decodes", back ~= nil)
	if back then
		check("linemap positions exact", sameNodes(back.positions, message.positions))
		check("linemap owner count", #back.owners == 3)
		local first, second, third = back.owners[1], back.owners[2], back.owners[3]
		check("linemap owner fields", first.owner == 1002 and first.full == false and #first.routes == 2)
		check(
			"linemap route",
			first.routes[1].id == "h3" and first.routes[1].color == 3 and sameNodes(first.routes[1].nodes, { 5, 7 })
		)
		check("linemap removed route", first.routes[2].id == "h12" and #first.routes[2].nodes == 0)
		check("linemap studio user id", second.owner == -1 and second.full and #second.routes == 0)
		check("linemap big user id", third.owner == 7123456789 and third.routes[1].color == 255)
		check("linemap max node", sameNodes(third.routes[1].nodes, { 65535, 1 }))
	end
	local empty = LineMapCodec.decode(LineMapCodec.encode({ positions = {}, owners = {} }))
	check("linemap empty message", empty ~= nil and #empty.positions == 0 and #empty.owners == 0)
	-- 0,25 ızgarasına oturmayan ve aralık dışı konumlar yuvarlanır / kırpılır (yol ağı düğümleri ızgaradadır)
	local raw: LineMapCodec.Message = { positions = { 3, 9000, 0.3, 4, -19000, -0.1, 5, 6e8, 0 }, owners = {} }
	local clamped = LineMapCodec.decode(LineMapCodec.encode(raw))
	check(
		"linemap position clamp",
		clamped ~= nil and sameNodes(clamped.positions, { 3, 9000, 0.25, 4, -19000, 0, 5, 536870911.75, 0 }),
		clamped and table.concat(clamped.positions :: { any }, ",") or "nil"
	)

	-- tek sahip, tek hat: bayt düzeni (0 biçim, 1 konum, 3 sahip, 5 UserId, 13 bayrak, 14 hat sayısı, 16 kimlik boyu,
	-- 17 kimlik, 19 renk, 20 düğüm sayısı, 22 düğümler)
	local single = LineMapCodec.encode({
		positions = {},
		owners = { { owner = 1002, full = false, routes = { { id = "h3", color = 3, nodes = { 5, 7 } } } } },
	})
	check("linemap single size", buffer.len(single) == 26, `{buffer.len(single)}`)
	check("linemap single decodes", LineMapCodec.decode(copyOf(single)) ~= nil)
	local function corrupt(name: string, edit: (buffer) -> ())
		local bad = copyOf(single)
		edit(bad)
		check(`linemap rejects {name}`, LineMapCodec.decode(bad) == nil)
	end
	corrupt("format", function(b)
		buffer.writeu8(b, 0, 9)
	end)
	corrupt("position overflow", function(b)
		buffer.writeu16(b, 1, 1000)
	end)
	corrupt("owner overflow", function(b)
		buffer.writeu16(b, 3, 2)
	end)
	corrupt("nan user", function(b)
		buffer.writef64(b, 5, 0 / 0)
	end)
	corrupt("fractional user", function(b)
		buffer.writef64(b, 5, 1.5)
	end)
	corrupt("unknown flag", function(b)
		buffer.writeu8(b, 13, 2)
	end)
	corrupt("route overflow", function(b)
		buffer.writeu16(b, 14, 60000)
	end)
	corrupt("empty id", function(b)
		buffer.writeu8(b, 16, 0)
	end)
	corrupt("id with colon", function(b)
		buffer.writeu8(b, 18, string.byte(":"))
	end)
	corrupt("colour 0", function(b)
		buffer.writeu8(b, 19, 0)
	end)
	corrupt("node 0", function(b)
		buffer.writeu16(b, 22, 0)
	end)
	check("linemap rejects truncated", LineMapCodec.decode(copyOf(single, 25)) == nil)
	check("linemap rejects trailing byte", LineMapCodec.decode(copyOf(single, 27)) == nil)
	check("linemap rejects empty buffer", LineMapCodec.decode(buffer.create(0)) == nil)
	check(
		"linemap rejects non-buffer",
		LineMapCodec.decode(nil) == nil and LineMapCodec.decode("abc") == nil and LineMapCodec.decode({}) == nil
	)
	local longId = LineMapCodec.encode({
		positions = {},
		owners = { { owner = 1, full = false, routes = { { id = string.rep("a", 25), color = 1, nodes = { 1, 2 } } } } },
	})
	check("linemap rejects long id", LineMapCodec.decode(longId) == nil)

	-- anahtar: "<UserId>:<hat>" (araç anahtarıyla aynı biçim)
	check("linemap key", LineMapCodec.key(1002, "h3") == "1002:h3" and LineMapCodec.key(-1, "h1") == "-1:h1")

	-- düğümlerden düz dizi: bilinmeyen düğüm nil, art arda aynı konum tek nokta, ikiden az nokta nil
	local xs: { [number]: number } = { [5] = 10, [7] = 20, [9] = 20 }
	local zs: { [number]: number } = { [5] = 0, [7] = 5, [9] = 5 }
	local flat = LineMapCodec.flat({ 5, 7, 9 }, xs, zs)
	check("linemap flat", flat ~= nil and sameNodes(flat, { 10, 0, 20, 5 }))
	check("linemap flat unknown node", LineMapCodec.flat({ 5, 8 }, xs, zs) == nil)
	check("linemap flat too short", LineMapCodec.flat({ 7, 9 }, xs, zs) == nil and LineMapCodec.flat({}, xs, zs) == nil)

	-- çizim sınırı: en yakınlar, eşitlikte en yeni; sınır yetiyorsa hepsi (girdi sırasıyla)
	local function box(key: string, x: number, z: number, order: number): LineMapCodec.Candidate
		return { key = key, minX = x, minZ = z, maxX = x + 10, maxZ = z + 10, order = order }
	end
	local candidates = {
		box("far", 1000, 0, 5),
		box("near", 20, 0, 1),
		box("inside_old", -5, -5, 2),
		box("inside_new", -5, -5, 3),
		box("mid", 300, 0, 4),
	}
	local picked = LineMapCodec.pick(candidates, 0, 0, 3)
	check(
		"linemap pick nearest",
		#picked == 3 and picked[1] == "inside_new" and picked[2] == "inside_old" and picked[3] == "near",
		table.concat(picked, ",")
	)
	local all = LineMapCodec.pick(candidates, 0, 0, 60)
	check("linemap pick all under cap", #all == 5 and all[1] == "far" and all[5] == "mid")
	local recent = LineMapCodec.pick(candidates, 0 / 0, 0, 2)
	check("linemap pick recency without focus", #recent == 2 and recent[1] == "far" and recent[2] == "mid")
	check("linemap pick zero cap", #LineMapCodec.pick(candidates, 0, 0, 0) == 0)
end

-- ---------------------------------------------------------------- Yer kaydı (Cities)
do
	local seen: { [string]: boolean } = {}
	for _, destination in Cities.LIST do
		local id = destination.id
		check(`city {id} unique`, not seen[id])
		seen[id] = true
		check(`city {id} id format`, string.match(id, "^[%l_]+$") ~= nil and #id <= 32)
		check(`city {id} kind`, destination.kind == "city" or destination.kind == "world")
		check(
			`city {id} names`,
			destination.name ~= ""
				and destination.nameEn ~= ""
				and destination.country ~= ""
				and destination.countryEn ~= ""
		)
		check(`city {id} get`, Cities.get(id) == destination)
		check(`city {id} in start or world`, Cities.isStart(id) or destination.kind == "world")
	end
	check("default is start", Cities.isStart(Cities.DEFAULT) and Cities.START[1] == Cities.DEFAULT)
	check("start not empty", #Cities.START >= 1)
	check("get unknown", Cities.get("mars") == nil and Cities.get(5) == nil and Cities.get(nil) == nil)
	check("names tr/en", Cities.name("london", "tr") == "Londra" and Cities.name("london", "en") == "London")
	check("rome tr", Cities.name("rome", "tr") == "Roma" and Cities.name("rome", "en") == "Rome")
	check(
		"istanbul names",
		Cities.name("istanbul", "tr") == "İstanbul" and Cities.name("istanbul", "en") == "Istanbul"
	)
	check("unknown name", Cities.name("mars", "tr") == "mars" and Cities.country("mars", "en") == "")
	check("country", Cities.country("berlin", "tr") == "Almanya" and Cities.country("berlin", "en") == "Germany")

	-- Başlangıç şehirleri: kayıttaki bütün yerler, LIST sırasıyla (seçim kartında önce Türkiye'nin şehirleri)
	check("start has every city", #Cities.START == #Cities.LIST - 1, `{#Cities.START}`)
	check("world listed last", Cities.LIST[#Cities.LIST].id == Cities.WORLD and Cities.get("world").kind == "world")
	local turkeyDone = false
	for index, id in Cities.START do
		local destination = Cities.LIST[index]
		check(`start {id} in list order`, destination ~= nil and destination.id == id)
		local turkey = Cities.country(id, "en") == "Türkiye"
		check(`start {id} türkiye first`, not (turkey and turkeyDone))
		turkeyDone = turkeyDone or not turkey
	end
	check("start türkiye count", #Cities.START >= 10 and Cities.country(Cities.START[10], "en") == "Türkiye")

	-- Bölgeler: dünya haritasında sırayla (RegionData Meta.order), ilki Avrupa
	for index, region in Cities.REGIONS do
		check(`region {region.id} names`, region.name ~= "" and region.nameEn ~= "")
		check(`region {region.id} order`, region.order == index and region.folder ~= "")
	end
	check("first region is europe", Cities.REGIONS[1].id == "europe" and Cities.FIRST_REGION == "europe")
	check(
		"region ids",
		#Cities.REGIONS == 5
			and Cities.region("eastern_europe") ~= nil
			and Cities.region("china") ~= nil
			and Cities.region("japan") ~= nil
			and Cities.region("america") ~= nil
	)
	check(
		"region names",
		Cities.regionName("europe", "tr") == "Avrupa" and Cities.regionName("europe", "en") == "Europe"
	)
	check("region name via name()", Cities.name("japan", "en") == "Japan" and Cities.name("china", "tr") == "Çin")
	check("region unknown", Cities.region("mars") == nil and Cities.region(3) == nil)

	-- Açılma kuralları: 1. rebirth Avrupa'yı kendiliğinden açar; sonra oyuncu kilitli kalanlardan birini seçer
	check("sanitize regions", table.concat(Cities.sanitizeRegions({ "europe", "mars", 3, "europe" }), ",") == "europe")
	check("sanitize junk", #Cities.sanitizeRegions("europe") == 0 and #Cities.sanitizeRegions(nil) == 0)
	check("next region fresh", (Cities.nextRegion({}) or {} :: any).id == "europe")
	check("next region after europe", Cities.nextRegion({ "europe" }) == nil)
	check("no choices before europe", #Cities.regionChoices({}) == 0)
	check(
		"choices after europe",
		table.concat(Cities.regionChoices({ "europe" }), ",") == "eastern_europe,china,japan,america"
	)
	check(
		"choices skip unlocked",
		table.concat(Cities.regionChoices({ "europe", "japan", "eastern_europe" }), ",") == "china,america"
	)
	check("choices all done", #Cities.regionChoices({ "europe", "eastern_europe", "china", "japan", "america" }) == 0)

	-- Gidilebilen yerler: başlangıç şehirleri + (en az bir bölge açıksa) dünya haritası
	local allStart = table.concat(Cities.START, ",")
	check("available fresh", table.concat(Cities.available({}), ",") == allStart)
	check("available with world", table.concat(Cities.available({ "europe" }), ",") == allStart .. ",world")
	check("can visit any start", Cities.canVisit("tokyo", {}) and Cities.canVisit("berlin", {}))
	check("world locked fresh", not Cities.canVisit("world", {}))
	check("world after europe", Cities.canVisit("world", { "europe" }))
	check("cannot visit unknown", not Cities.canVisit("mars", { "europe" }) and not Cities.canVisit(7, { "europe" }))
	check("world is not a start city", not Cities.isStart("world"))

	-- Seçim kartının öbekleri: Türkiye, Dünya, Avrupa (+ şehirlerarası dünya haritası)
	check("groups order", table.concat(Cities.GROUPS, ",") == "turkey,world,europe")
	local grouped: { [string]: number } = {}
	for _, id in Cities.START do
		local group = Cities.group(id)
		grouped[group] = (grouped[group] or 0) + 1
		check(`group {id} known`, table.find(Cities.GROUPS, group) ~= nil)
	end
	check("group counts", grouped.turkey == 10 and grouped.europe == 4 and grouped.world == 4)
	check(
		"group samples",
		Cities.group("istanbul") == "turkey"
			and Cities.group("paris") == "europe"
			and Cities.group("tokyo") == "world"
			and Cities.group("world") == "intercity"
	)

	-- Bölge seçim kartının küçük haritası (RegionSketch): bölge verisiyle aynı sınırlar ve şehir sayısı
	local RegionSketch = require("../src/shared/RegionSketch")
	for _, region in Cities.REGIONS do
		local sketch = RegionSketch[region.id]
		local meta = REGION_DATA[region.folder].meta
		check(`sketch {region.id} exists`, sketch ~= nil)
		if sketch then
			check(
				`sketch {region.id} bounds`,
				sketch.minX == meta.minX
					and sketch.minZ == meta.minZ
					and sketch.maxX == meta.maxX
					and sketch.maxZ == meta.maxZ
			)
			check(`sketch {region.id} cities`, sketch.cities == #meta.cities, `{sketch.cities} / {#meta.cities}`)
			local inside = #sketch.dots >= 2 * 8 and #sketch.dots % 2 == 0
			for i = 1, #sketch.dots, 2 do
				local x, z = sketch.dots[i], sketch.dots[i + 1]
				inside = inside and x >= sketch.minX and x <= sketch.maxX and z >= sketch.minZ and z <= sketch.maxZ
			end
			check(`sketch {region.id} dots inside`, inside)
		end
	end
end

-- ---------------------------------------------------------------- Rebirth
do
	local REBIRTH = Config :: any
	check("rebirth config", Config.REBIRTH_BASE > 0 and Config.REBIRTH_GROWTH > 1 and Config.REBIRTH_BONUS > 0)
	check("requirement 0", Rebirth.requirement(REBIRTH, 0) == Config.REBIRTH_BASE)
	for n = 0, 5 do
		check(
			`requirement grows ×{Config.REBIRTH_GROWTH} after {n}`,
			Rebirth.requirement(REBIRTH, n + 1) == math.floor(Rebirth.requirement(REBIRTH, n) * Config.REBIRTH_GROWTH)
		)
	end
	check("requirement 1 = 1.2M", Rebirth.requirement(REBIRTH, 1) == 1200000, `{Rebirth.requirement(REBIRTH, 1)}`)
	check("requirement negative", Rebirth.requirement(REBIRTH, -3) == Config.REBIRTH_BASE)
	check("requirement fraction", Rebirth.requirement(REBIRTH, 1.7) == Rebirth.requirement(REBIRTH, 1))
	check("multiplier", Rebirth.multiplier(REBIRTH, 0) == 1 and Rebirth.multiplier(REBIRTH, 1) == 1.5)
	check("multiplier 2", Rebirth.multiplier(REBIRTH, 2) == 2 and Rebirth.multiplier(REBIRTH, -1) == 1)
	check(
		"income multiplier",
		Rebirth.incomeMultiplier(REBIRTH, false, 0) == 1
			and Rebirth.incomeMultiplier(REBIRTH, true, 0) == 2
			and Rebirth.incomeMultiplier(REBIRTH, true, 1) == 3
			and Rebirth.incomeMultiplier(REBIRTH, false, 2) == 2
	)
	check("progress empty", Rebirth.progress(REBIRTH, 0, 0) == 0 and Rebirth.progress(REBIRTH, 0, -50) == 0)
	check("progress half", near(Rebirth.progress(REBIRTH, 0, Config.REBIRTH_BASE / 2), 0.5))
	check("progress capped", Rebirth.progress(REBIRTH, 0, Config.REBIRTH_BASE * 9) == 1)
	check("ready below", not Rebirth.ready(REBIRTH, 0, Config.REBIRTH_BASE - 1))
	check("ready at", Rebirth.ready(REBIRTH, 0, Config.REBIRTH_BASE))
	check("ready next needs more", not Rebirth.ready(REBIRTH, 1, Config.REBIRTH_BASE))
	check("ready NaN", not Rebirth.ready(REBIRTH, 0, 0 / 0))
	check("pick values", Rebirth.pick("travel") == "travel" and Rebirth.pick("start") == "start")
	check("pick junk", Rebirth.pick("x") == "none" and Rebirth.pick(nil) == "none" and Rebirth.pick(3) == "none")

	-- Kayıt geçişi v5 → v6: eski oyuncu İstanbul'daki ilerlemesiyle sürer
	local old: any = {
		money = 123456,
		totalEarned = 345678,
		garageLevel = 4,
		buses = { { id = "b1", model = "dolmus" } },
		lines = { { id = "h1", a = "x", b = "y" } },
		settings = { music = false },
	}
	local migrated = Rebirth.migrate(old, Cities.DEFAULT)
	check("migrate city", migrated.cityId == "istanbul" and migrated.rebirths == 0 and #migrated.regions == 0)
	check("migrate run earned", migrated.runEarned == 345678 and migrated.pick == "none")
	check(
		"migrate keeps progress",
		migrated.money == 123456 and migrated.garageLevel == 4 and #migrated.buses == 1 and #migrated.lines == 1
	)
	check("migrate keeps settings", migrated.settings.music == false)
	local v5 = Rebirth.migrate({ version = 5, totalEarned = 10, stopLevels = { kadikoy = 2 } }, Cities.DEFAULT)
	check("migrate keeps stop upgrades", v5.stopLevels.kadikoy == 2 and v5.cityId == "istanbul")
	check("migrate bad total", Rebirth.migrate({ totalEarned = 0 / 0 }, "istanbul").runEarned == 0)
	check("migrate missing total", Rebirth.migrate({}, "istanbul").runEarned == 0)

	-- Uygulama: tur alanları sıfırlanır, ömür boyu alanlar korunur
	local profile: any = {
		money = 987654,
		garageLevel = 5,
		buses = { { id = "b1" }, { id = "b2" } },
		lines = { { id = "h1" } },
		income = { day = 12, today = 3000, previous = 5000 },
		runEarned = 450000,
		stopLevels = { kadikoy = 2, besiktas = 3 },
		rebirths = 0,
		regions = {},
		pick = "none",
		totalEarned = 900000,
		passengers = 4321,
		settings = { music = false },
		tutorialDone = true,
		goals = { bus1 = true },
		daily = { streak = 4 },
	}
	Rebirth.apply(profile, REBIRTH, "europe")
	check("apply money", profile.money == Config.START_MONEY)
	check("apply garage", profile.garageLevel == 1 and #profile.buses == 0 and #profile.lines == 0)
	check("apply income", profile.income.today == 0 and profile.income.previous == 0 and profile.runEarned == 0)
	check("apply count", profile.rebirths == 1 and table.concat(profile.regions, ",") == "europe")
	check("apply pick", profile.pick == "travel")
	check("apply stop upgrades", next(profile.stopLevels) == nil)
	check(
		"apply keeps lifetime",
		profile.totalEarned == 900000
			and profile.passengers == 4321
			and profile.settings.music == false
			and profile.tutorialDone == true
			and profile.goals.bus1 == true
			and profile.daily.streak == 4
	)
	Rebirth.apply(profile, REBIRTH, nil)
	check("apply without region", profile.rebirths == 2 and #profile.regions == 1)
	Rebirth.apply(profile, REBIRTH, "europe")
	check("apply region once", profile.rebirths == 3 and #profile.regions == 1)
	profile.rebirths = Rebirth.MAX
	Rebirth.apply(profile, REBIRTH, nil)
	check("apply capped", profile.rebirths == Rebirth.MAX)

	-- 2. rebirth'ten sonra bölge seçimi: yalnız kilitli bölgelerden biri, bir kez
	profile.rebirths = 1
	profile.regions = { "europe" }
	Rebirth.apply(profile, REBIRTH, nil, Cities.regionChoices(profile.regions))
	check("apply asks region", profile.pick == "region" and #profile.regions == 1)
	local function choose(id: string): boolean
		return Rebirth.chooseRegion(profile, id, Cities.regionChoices(profile.regions))
	end
	check("choose unlocked refused", not choose("europe") and profile.pick == "region")
	check("choose unknown refused", not choose("mars") and profile.pick == "region")
	check("choose region", choose("japan") and profile.pick == "travel")
	check("chosen region kept", table.concat(profile.regions, ",") == "europe,japan")
	check("choose twice refused", not choose("china") and #profile.regions == 2)
	Rebirth.apply(profile, REBIRTH, nil, {})
	check("apply all open travels", profile.pick == "travel")
	check("pick region sanitized", Rebirth.pick("region") == "region" and Rebirth.pick("world") == "none")
end

-- İlk rebirth süresi: olağan oyunu (ilk otobüs, hat, garaj büyütme, filo yenileme) saniye saniye canlandıran model.
-- İstanbul durak ağırlığı ortalamasıyla, üç hat uzunluğu ve üç karar aralığında ilk eşik 45–75 dakikada aşılmalı.
-- Aynı model dünya haritasının kurallarıyla (Config.forMap("world"): koçlar, şehirlerarası bilet) da koşar: aynı oyun
-- süresinde dünya turunun kazancı son şehir turununkinin 1,5–3 katı olmalı (rebirth çarpanından ayrı).
do
	local meta = CITY_DATA.Istanbul.meta
	local weightSum = 0
	for _, stop in meta.stops do
		weightSum += stop.weight
	end
	local weight = weightSum / #meta.stops
	type Bus = { model: number, line: number, leg: number, load: number, side: number }
	-- goals: hedef ödülleri ve rehber ödülü (yeni oyuncu); target: bu kazançta dur (dakika döner); marks: bu
	-- dakikalardaki toplam kazanç
	-- levels: hat seviyesi de alınır (Util/LineLevel; en çok otobüslü hattın sıradaki seviyesi, para yetince); alınan
	-- seviye sayısı buraya yazılır
	-- quests: günün üç görevi ve bonusu 10. dakikada alınır (Util/Quests, yeni oyuncunun ödülü); codes: iki tohum kod
	-- en başta kullanılır (Config.CODES: para ve ilk dakikalarda 2x bileti)
	type Options = {
		goals: boolean,
		target: number?,
		marks: { [number]: number }?,
		seconds: number,
		levels: { count: number }?,
		quests: boolean?,
		codes: boolean?,
	}
	local LEVELS: LineLevel.Rules = Config :: any

	local function simulate(R: any, stopWeight: number, length: number, think: number, options: Options): number
		local models: { Config.BusModel } = {}
		for _, model in R.BUSES do
			if not model.pass then
				table.insert(models, model)
			end
		end
		local marks = options.marks
		local target = options.target or math.huge
		local money = Config.START_MONEY + Config.DAILY_REWARDS[1]
		local earned, passengers, level = 0, 0, 1
		local lines: { { number } } = {}
		local lineLevels: { number } = {}
		local buses: { Bus } = {}
		local claimed: { [number]: boolean } = {}
		local tutorial = not options.goals
		local fee = math.floor(R.LINE_BASE_FEE + R.LINE_FEE_PER_STUD * length)
		local fare = R.FARE_BASE + R.FARE_PER_STUD * length
		local opening = R.PASSENGER_CAP * R.WALK_UP_SHARE * stopWeight
		local nextThink = 20
		local boostUntil = 0
		if options.codes then
			for _, def in Config.CODES do
				money += def.money or 0
				boostUntil += (def.boostMinutes or 0) * 60
			end
		end
		local questsPaid = not options.quests
		local function perLine(): { number }
			local per = table.create(#lines, 0)
			for _, bus in buses do
				per[bus.line] += 1
			end
			return per
		end
		for t = 1, options.seconds do
			for _, line in lines do
				line[1] = math.min(line[1] + R.PASSENGER_RATE * stopWeight, R.PASSENGER_CAP)
				line[2] = math.min(line[2] + R.PASSENGER_RATE * stopWeight, R.PASSENGER_CAP)
			end
			for _, bus in buses do
				bus.leg -= 1
				if bus.leg <= 0 then
					local model = models[bus.model]
					local line = lines[bus.line]
					if bus.load > 0 then
						local boost = if t <= boostUntil then 2 else 1
						local factor = LineLevel.factor(LEVELS, lineLevels[bus.line] or 0) * boost
						local income = math.floor(bus.load * fare * factor)
						money += income
						earned += income
						passengers += bus.load
						if not tutorial then
							tutorial = true
							money += Config.TUTORIAL_REWARD
						end
					end
					local side = bus.side + 1
					local waiting = line[side]
					local taken = math.min(math.floor(waiting), model.capacity)
					local walk = math.floor(model.capacity * R.WALK_UP_SHARE)
					bus.load = math.min(model.capacity, taken + walk)
					line[side] = math.max(waiting - taken, 0)
					bus.side = 1 - bus.side
					bus.leg = length / model.speed + R.DWELL_SECONDS
				end
			end
			if marks and t % 60 == 0 and marks[t // 60] then
				marks[t // 60] = earned
			end
			if earned >= target then
				return t / 60
			end
			if t >= nextThink then
				nextThink = t + think
				local per = perLine()
				local most = 0
				for _, n in per do
					most = math.max(most, n)
				end
				local stats: { [string]: number } = {
					buses = #buses,
					lines = #lines,
					garage = level,
					lineBuses = most,
					passengers = passengers,
					earned = earned,
				}
				if not questsPaid and t >= 600 then
					questsPaid = true
					local each, bonus = QuestRules.rewards(Config :: any, 0)
					money += each * QuestRules.COUNT + bonus
				end
				for i, goal in Config.GOALS do
					if options.goals and not claimed[i] and stats[goal.stat] >= goal.target then
						claimed[i] = true
						money += goal.reward
					end
				end
				local slots = Config.GARAGE_LEVELS[level].slots
				local acted = true
				while acted do
					acted = false
					per = perLine()
					local full = true
					for _, n in per do
						full = full and n >= 2
					end
					if #lines == 0 or (full and #lines < Config.MAX_LINES and #buses < slots) then
						if money >= fee and (#lines == 0 or money >= fee + models[1].price) then
							money -= fee
							table.insert(lines, { opening, opening })
							table.insert(lineLevels, 0)
							acted = true
							continue
						end
					end
					if #buses < slots and #lines > 0 then
						local best: number? = nil
						for i, model in models do
							if model.price <= money then
								best = i
							end
						end
						if best then
							money -= models[best].price
							local emptiest = 1
							for i, n in per do
								if n < per[emptiest] then
									emptiest = i
								end
							end
							table.insert(buses, { model = best, line = emptiest, leg = 10, load = 0, side = 0 })
							acted = true
							continue
						end
					end
					if #buses >= slots and level < #Config.GARAGE_LEVELS then
						local cost = Config.GARAGE_LEVELS[level + 1].cost
						if money >= cost then
							money -= cost
							level += 1
							slots = Config.GARAGE_LEVELS[level].slots
							acted = true
							continue
						end
					end
					local levels = options.levels
					if levels then
						-- en çok otobüslü (en az 2) hattan başlayarak parası yeten ilk sıradaki seviye
						local order: { number } = {}
						for i in lines do
							table.insert(order, i)
						end
						table.sort(order, function(a: number, b: number): boolean
							if per[a] ~= per[b] then
								return per[a] > per[b]
							end
							return a < b
						end)
						for _, i in order do
							local cost = LineLevel.nextCost(LEVELS, lineLevels[i], fare)
							if per[i] >= 2 and cost and money >= cost then
								money -= cost
								lineLevels[i] += 1
								levels.count += 1
								acted = true
								break
							end
						end
						if acted then
							continue
						end
					end
					if #buses >= slots and level == #Config.GARAGE_LEVELS then
						local smallest = 1
						for i, bus in buses do
							if bus.model < buses[smallest].model then
								smallest = i
							end
						end
						local old = buses[smallest].model
						local refund = math.floor(models[old].price / 2)
						local best: number? = nil
						for i, model in models do
							if i > old and model.price <= money + refund then
								best = i
							end
						end
						if best then
							money += refund - models[best].price
							buses[smallest].model = best
							acted = true
							continue
						end
					end
				end
			end
		end
		return math.huge
	end

	check("istanbul average stop weight", weight > 0.3 and weight <= 1, `{weight}`)
	local target = Rebirth.requirement(Config :: any, 0)
	for _, length in { 400, 700, 1000 } do
		for _, think in { 15, 30, 60 } do
			local options = { goals = true, target = target, seconds = 3 * 3600 }
			local minutes = simulate(Config, weight, length, think, options)
			check(
				`first rebirth in 45–75 min (line {length}, think {think} s)`,
				minutes >= 45 and minutes <= 75,
				`{math.floor(minutes)} dk`
			)
			-- hat seviyesi alan oyuncu da eşiği 45 dakikadan önce aşmamalı (seviye bedeli biletle ölçeklenir)
			local bought = { count = 0 }
			local leveled = simulate(Config, weight, length, think, {
				goals = true,
				target = target,
				seconds = 3 * 3600,
				levels = bought,
			})
			print(
				`  ekonomi: hat {length}, karar {think} sn → {math.floor(minutes * 10) / 10} dk; seviyeyle {math.floor(
					leveled * 10
				) / 10} dk ({bought.count} seviye)`
			)
			check(
				`first rebirth with line levels in 45–75 min (line {length}, think {think} s)`,
				leveled >= 45 and leveled <= 75 and bought.count > 0,
				`{math.floor(leveled)} dk, {bought.count} seviye`
			)
			-- günlük görevlerin ödülleri (seferden kazanılmış sayılmaz) eşiği 45 dakikanın altına çekmemeli. İki tohum
			-- kod (bir kerelik: $1.500 ve ilk 5 dk 2x) da ilk turu 45 dakikanın altına indirmemeli (sahibin kararı)
			local quested = simulate(Config, weight, length, think, {
				goals = true,
				target = target,
				seconds = 3 * 3600,
				levels = { count = 0 },
				quests = true,
			})
			local coded = simulate(Config, weight, length, think, {
				goals = true,
				target = target,
				seconds = 3 * 3600,
				levels = { count = 0 },
				quests = true,
				codes = true,
			})
			print(
				`  ekonomi: görevlerle {math.floor(quested * 10) / 10} dk; görev ve kodlarla {math.floor(coded * 10) / 10} dk`
			)
			check(
				`first rebirth with quests and line levels in 45–75 min (line {length}, think {think} s)`,
				quested >= 45 and quested <= 75,
				`{math.floor(quested)} dk`
			)
			check(
				`first rebirth with quests and both codes in 45–75 min (line {length}, think {think} s)`,
				coded >= 45 and coded <= 75,
				`{math.floor(coded)} dk`
			)
		end
	end

	-- Dünya haritası: Avrupa'nın büyük şehirleri (ilk 10 şehrin ağırlık ortalaması), şehirlerarası hat uzunlukları
	-- (Brüksel–Amsterdam ~460 … Paris–Berlin ~2 190 stud). Hedef ve rehber ödülü olmadan iki tur aynı koşulda.
	local worldRules = Config.forMap("world")
	check("world rules coaches", worldRules.BUSES == Config.COACHES and Config.forMap("city") == Config)
	check("world fare", worldRules.FARE_BASE == Config.WORLD.FARE_BASE and worldRules.DWELL_SECONDS == 4)
	local europe = REGION_DATA.Europe.meta
	local weights: { number } = {}
	for _, city in europe.cities do
		table.insert(weights, city.weight)
	end
	table.sort(weights, function(a: number, b: number): boolean
		return a > b
	end)
	local top = 0
	for i = 1, 10 do
		top += weights[i]
	end
	local worldWeight = top / 10
	check("europe top-10 weight", worldWeight > 0.4 and worldWeight <= 1, `{worldWeight}`)
	local lengths = { { 400, 600 }, { 700, 1000 }, { 1000, 2000 } }
	for _, pair in lengths do
		for _, think in { 15, 30, 60 } do
			local cityMarks: { [number]: number } = { [10] = 0, [20] = 0, [30] = 0, [45] = 0, [60] = 0 }
			local worldMarks: { [number]: number } = { [10] = 0, [20] = 0, [30] = 0, [45] = 0, [60] = 0 }
			simulate(Config, weight, pair[1], think, { goals = false, marks = cityMarks, seconds = 3600 })
			simulate(worldRules, worldWeight, pair[2], think, { goals = false, marks = worldMarks, seconds = 3600 })
			for minute, cityEarned in cityMarks do
				local ratio = worldMarks[minute] / math.max(cityEarned, 1)
				local low = if minute <= 10 then 1.1 else 1.5
				check(
					`world run at {minute} min (lines {pair[1]}/{pair[2]}, think {think})`,
					ratio >= low and ratio <= 3,
					`×{math.floor(ratio * 100) / 100}`
				)
			end
		end
	end
end

-- ---------------------------------------------------------------- Bölge haritaları ve dünya (RegionLoader)
do
	local regions: { RegionLoader.Region } = {}
	local metas: { RegionLoader.Meta } = {}
	local lands: { buffer } = {}
	local cityCount = 0
	for _, region in Cities.REGIONS do
		local files = REGION_DATA[region.folder]
		local meta = files.meta
		local id = region.id
		check(`region {id} meta`, meta.id == id and meta.order == region.order and #meta.cities > 0)
		check(
			`region {id} chunks`,
			#files.Graph == meta.graphChunks and #files.Land == meta.landChunks and #files.Lines == meta.lineChunks
		)
		local graph = RegionLoader.graph(CityCodec.decode(files.Graph), meta)
		check(`region {id} graph`, graph.nodeCount == meta.nodeCount and #graph.edges == meta.edgeCount)
		local inside = true
		for i = 1, graph.nodeCount do
			local x, z = graph.x[i], graph.z[i]
			local inMeta = x >= meta.minX - 1 and x <= meta.maxX + 1 and z >= meta.minZ - 1 and z <= meta.maxZ + 1
			if not inMeta or math.abs(x) > RegionLoader.LIMIT or math.abs(z) > RegionLoader.LIMIT then
				inside = false
			end
		end
		check(`region {id} nodes inside ±{RegionLoader.LIMIT}`, inside)
		local lines = RegionLoader.lines(CityCodec.decode(files.Lines), meta)
		check(`region {id} lines`, #lines == meta.lineCount and #lines > 0)
		local land = CityCodec.cells(CityCodec.decode(files.Land), 8, meta.cols, meta.rows)
		check(`region {id} land`, buffer.len(land) == meta.cols * meta.rows)
		for _, city in meta.cities do
			local node = city.node
			local ok = node >= 1 and node <= graph.nodeCount and city.weight > 0 and city.weight <= 1
			check(`region {id} city {city.id}`, ok and city.nameTr ~= "" and city.nameEn ~= "")
		end
		cityCount += #meta.cities
		table.insert(regions, { meta = meta, graph = graph })
		table.insert(metas, meta)
		table.insert(lands, land)
	end

	-- Üst üste koyma: geçitler (iki bölgede aynı kimlik) tek düğüm olur; düğüm numaraları u16'ya sığar
	local stacked = RegionLoader.stack(regions)
	local expected = #REGION_DATA.EasternEurope.meta.gateways + #REGION_DATA.Japan.meta.gateways
	check("stack merged gateways", stacked.merged == expected and expected > 0, `{stacked.merged} ≠ {expected}`)
	check("stack fits u16", stacked.nodeCount <= 65535 and stacked.edgeCount == #stacked.a, `{stacked.nodeCount}`)
	local edgesOk = true
	for i = 1, stacked.edgeCount do
		local a, b = stacked.a[i], stacked.b[i]
		if a < 1 or b < 1 or a > stacked.nodeCount or b > stacked.nodeCount or a == b then
			edgesOk = false
		end
	end
	check("stack edges valid", edgesOk)
	for _, gateway in REGION_DATA.Japan.meta.gateways do
		local china = REGION_DATA.China.meta
		for _, other in china.gateways do
			if other.id == gateway.id then
				local same = near(other.x, gateway.x, 0.5) and near(other.z, gateway.z, 0.5)
				check(`gateway {gateway.id} same place`, same)
			end
		end
	end

	-- Dünya özeti: bütün şehirler durak (düğüm = öteleme + bölgedeki düğüm), 16 garaj, sınırlar ±25 000 içinde
	local world = RegionLoader.world(metas, "en")
	local worldTr = RegionLoader.world(metas, "tr")
	check("world stops", #world.stops == cityCount, `{#world.stops}`)
	local ids: { [string]: RegionLoader.Stop } = {}
	local unique = true
	for _, stop in world.stops do
		unique = unique and ids[stop.id] == nil
		ids[stop.id] = stop
		local node = stop.node
		local ok = node >= 1 and node <= stacked.nodeCount
		check(
			`world stop {stop.id} node`,
			ok and near(stacked.x[node], stop.x, 0.5) and near(stacked.z[node], stop.z, 0.5)
		)
	end
	check("world stop ids unique", unique)
	check(
		"world bounds",
		world.minX >= -RegionLoader.LIMIT
			and world.maxX <= RegionLoader.LIMIT
			and world.minZ >= -RegionLoader.LIMIT
			and world.maxZ <= RegionLoader.LIMIT
			and world.cols * world.cell == world.maxX - world.minX
	)
	check("world depots", #world.depots == 16 and #worldTr.depots == 16)
	check("world names en", ids.london ~= nil and ids.london.name == "London" and ids.paris ~= nil)
	check("world names tr", worldTr.stops[1].name == REGION_DATA.Europe.meta.cities[1].nameTr)
	for _, depot in world.depots do
		local length = math.sqrt((depot.plotX - depot.x) ^ 2 + (depot.plotZ - depot.z) ^ 2)
		check(`world depot {depot.index}`, depot.name ~= "" and depot.region ~= "" and near(length, 64, 0.01))
	end

	-- Kaba arazi: her bölgenin şehri kendi bölgesinin karasında
	local grid = RegionLoader.coarseLand(world, metas, lands)
	check("coarse land size", buffer.len(grid) == world.cols * world.rows)
	for _, region in Cities.REGIONS do
		local landed = 0
		local meta = REGION_DATA[region.folder].meta
		for _, city in meta.cities do
			local column = math.floor((city.x - world.minX) / world.cell)
			local row = math.floor((city.z - world.minZ) / world.cell)
			if buffer.readu8(grid, row * world.cols + column) ~= RegionLoader.SEA then
				landed += 1
			end
		end
		check(`coarse land {region.id} cities on land`, landed >= #meta.cities * 0.8, `{landed}/{#meta.cities}`)
	end
	local rects = RegionLoader.rectangles(grid, world.cols, world.rows, RegionLoader.SEA, 120)
	check("land rectangles within budget", #rects > 100 and #rects < 9000, `{#rects}`)

	-- Şehirlerarası yol: Paris–Berlin karayoluyla (~2 190 stud), Avrupa'dan Japonya'ya yol yok
	local finder = PathFinder.new(stacked :: any, { 1, 1.25, 2.2 })
	local paris, berlin, tokyo = ids.paris, ids.berlin, ids.tokyo
	if paris and berlin and tokyo then
		local path, length = PathFinder.path(finder, paris.node, berlin.node)
		check("paris–berlin route", path ~= nil and length > 1500 and length < 3000, `{length}`)
		check("europe–japan no road", PathFinder.path(finder, paris.node, tokyo.node) == nil)
	else
		check("world has paris, berlin, tokyo", false)
	end

	-- Sadeleştirme: uçlar kalır, düz çizgi iki noktaya iner
	local sx, sz = RegionLoader.simplify({ 0, 1, 2, 3, 3 }, { 0, 0.01, 0, 0, 5 }, 0.5)
	check("simplify", #sx == 3 and sx[1] == 0 and sx[3] == 3 and sz[3] == 5, `{#sx}`)
	check("polyline length", near(RegionLoader.length({ 0, 3, 3 }, { 0, 4, 10 }), 11))

	-- Dünya haritasının boyası (WorldPaint): her kara hücresinin ülkesi, komşu ülkeler ayrı tonda
	local sources: { WorldPaint.Source } = {}
	for index, meta in metas do
		table.insert(sources, { meta = meta, land = lands[index] })
	end
	local paintGrid: WorldPaint.Grid =
		{ minX = world.minX, minZ = world.minZ, cols = world.cols, rows = world.rows, cell = world.cell }
	local TINTS = 6
	local paint = WorldPaint.paint(paintGrid, grid, sources, TINTS)
	local owned = 0
	for _, country in paint.countries do
		if country.owned then
			owned += 1
		end
	end
	check("paint countries", #paint.countries >= 30 and owned >= 40, `{#paint.countries} ülke, {owned} bölgelerin`)
	local unpainted, landCells = 0, 0
	for at = 0, world.cols * world.rows - 1 do
		if buffer.readu8(grid, at) ~= RegionLoader.SEA then
			landCells += 1
			if buffer.readu8(paint.country, at) == 0 then
				unpainted += 1
			end
		end
	end
	check("paint every land cell has a country", landCells > 0 and unpainted == 0, `{unpainted}/{landCells}`)
	local conflicts, tinted, badTint = 0, 0, 0
	for c, area in paint.areas do
		tinted += 1
		local t = paint.tints[c]
		if not t or t < 1 or t > TINTS or area <= 0 then
			badTint += 1
		end
		for other in paint.neighbours[c] or {} do
			if paint.tints[other] == t then
				conflicts += 1
			end
		end
	end
	check("paint tints in range", tinted >= 40 and badTint == 0, `{tinted} ülke, {badTint} bozuk`)
	check("paint neighbours differ", conflicts == 0, `{conflicts}`)
	local function isoAt(x: number, z: number): string
		local column = math.floor((x - world.minX) / world.cell)
		local row = math.floor((z - world.minZ) / world.cell)
		local c = buffer.readu8(paint.country, row * world.cols + column)
		return if c > 0 then paint.countries[c].iso else ""
	end
	for stopId, iso in { paris = "FRA", berlin = "DEU", madrid = "ESP", tokyo = "JPN", beijing = "CHN" } do
		local stop = ids[stopId]
		check(`paint {stopId} in {iso}`, stop ~= nil and isoAt(stop.x, stop.z) == iso, stop and isoAt(stop.x, stop.z))
	end
	-- Anahtarlar: bölge + ton; yabancı kara 1
	local keys = WorldPaint.landKeys(paintGrid, grid, paint)
	local keyOk = true
	for at = 0, world.cols * world.rows - 1 do
		local value, key = buffer.readu8(grid, at), buffer.readu8(keys, at)
		if value == RegionLoader.SEA then
			keyOk = keyOk and key == 0
		elseif value == RegionLoader.FOREIGN then
			keyOk = keyOk and key == 1
		else
			local foreign, order, tone = WorldPaint.keyInfo(key)
			keyOk = keyOk
				and not foreign
				and order == value - 1
				and tone == (paint.tints[buffer.readu8(paint.country, at)] or 1)
		end
	end
	check("land keys: region + tint", keyOk)
	-- Sığlık: kara ve bir hücre çevresi; açık deniz değil
	local shallow = WorldPaint.shallow(paintGrid, grid, paint.lake)
	local shallowCells, landInside = 0, true
	for at = 0, world.cols * world.rows - 1 do
		if buffer.readu8(shallow, at) == 1 then
			shallowCells += 1
		elseif buffer.readu8(grid, at) ~= RegionLoader.SEA then
			landInside = false
		end
	end
	check(
		"shallow band",
		landInside and shallowCells > landCells and shallowCells < world.cols * world.rows / 2,
		`{shallowCells} / {landCells}`
	)
	-- bandın içinde karanın dört komşusu hep var (kıyıda boşluk yok)
	local ringOk = true
	for row = 1, world.rows - 2 do
		for column = 1, world.cols - 2 do
			local at = row * world.cols + column
			if buffer.readu8(grid, at) ~= RegionLoader.SEA then
				ringOk = ringOk
					and buffer.readu8(shallow, at - 1) == 1
					and buffer.readu8(shallow, at + 1) == 1
					and buffer.readu8(shallow, at - world.cols) == 1
					and buffer.readu8(shallow, at + world.cols) == 1
			end
		end
	end
	check("shallow band surrounds the land", ringOk)
	-- Kıyı çentikleri: boş hücrede, iki dik komşusu aynı anahtarla dolu
	local notches = WorldPaint.notches(keys, world.cols, world.rows, 0, 40)
	local notchOk = #notches > 1000
	for _, item in notches do
		local at = item.row * world.cols + item.column
		local up = (item.row + item.dv) * world.cols + item.column
		local side = at + item.dh
		notchOk = notchOk
			and buffer.readu8(keys, at) == 0
			and buffer.readu8(keys, up) == item.value
			and buffer.readu8(keys, side) == item.value
			and item.length >= 1
			and item.length <= 40
	end
	check("coast notches", notchOk, `{#notches}`)
	local px, pz, ux, uz, vx, vz, length =
		WorldPaint.wedgeFrame(paintGrid, { dv = -1, dh = 1, row = 10, column = 20, length = 3, value = 5 })
	check(
		"notch wedge frame",
		near(px, world.minX + 23 * world.cell)
			and near(pz, world.minZ + 10 * world.cell)
			and ux == -1
			and uz == 0
			and vx == 0
			and vz == 1
			and length == 3 * world.cell
	)
	-- Kıyı düzleme (coastHull): üçgenler dik (dik kenarlar eksen boyunca); bir üçgenin ya da köşegen karenin alanca
	-- değdiği her hücre ya onun anahtarında ya boş (renk başka anahtara sızmaz); boş bir hücreye iki ayrı anahtar
	-- değmez (komşu renkler üst üste binmez); üçgenin değdiği boş hücre o anahtarın karasına en çok iki hücre uzak
	local function hullCheck(
		hullKeys: buffer,
		cols: number,
		rows: number,
		tris: { WorldPaint.Tri },
		pinches: { WorldPaint.Pinch }
	): (boolean, string)
		local owner: { [number]: number } = {}
		local function nearValue(c: number, r: number, value: number): boolean
			for dr = -2, 2 do
				for dc = -2, 2 do
					local cc, rr = c + dc, r + dr
					if cc >= 0 and rr >= 0 and cc < cols and rr < rows then
						if buffer.readu8(hullKeys, rr * cols + cc) == value then
							return true
						end
					end
				end
			end
			return false
		end
		local function touch(c: number, r: number, value: number): string?
			if c < 0 or r < 0 or c >= cols or r >= rows then
				return `({c}, {r}) ızgaranın dışı`
			end
			local at = r * cols + c
			local key = buffer.readu8(hullKeys, at)
			if key == 0 then
				local other = owner[at]
				if other and other ~= value then
					return `({c}, {r}) iki anahtar: {other}, {value}`
				end
				owner[at] = value
				if not nearValue(c, r, value) then
					return `({c}, {r}) kıyıdan uzak`
				end
			elseif key ~= value then
				return `({c}, {r}) başka anahtar {key} ≠ {value}`
			end
			return nil
		end
		for index, tri in tris do
			local legA = (tri.rx == tri.ax) ~= (tri.rz == tri.az)
			local legB = (tri.rx == tri.bx) ~= (tri.rz == tri.bz)
			local crossed = (tri.ax - tri.rx) * (tri.bx - tri.rx) + (tri.az - tri.rz) * (tri.bz - tri.rz) == 0
			if not (legA and legB and crossed) then
				return false, `üçgen {index} dik değil`
			end
			-- hücre üçgene alanca değer: köşelerinden biri hipotenüsün dik köşe yanında
			local function side(x: number, z: number): number
				return (tri.bx - tri.ax) * (z - tri.az) - (tri.bz - tri.az) * (x - tri.ax)
			end
			local inner = side(tri.rx, tri.rz)
			for r = math.min(tri.rz, tri.az, tri.bz), math.max(tri.rz, tri.az, tri.bz) - 1 do
				for c = math.min(tri.rx, tri.ax, tri.bx), math.max(tri.rx, tri.ax, tri.bx) - 1 do
					local touched = side(c, r) * inner > 1e-9
						or side(c + 1, r) * inner > 1e-9
						or side(c, r + 1) * inner > 1e-9
						or side(c + 1, r + 1) * inner > 1e-9
					if touched then
						local problem = touch(c, r, tri.value)
						if problem then
							return false, `üçgen {index}: {problem}`
						end
					end
				end
			end
		end
		for index, pinch in pinches do
			local nw = buffer.readu8(hullKeys, (pinch.z - 1) * cols + pinch.x - 1)
			local se = buffer.readu8(hullKeys, pinch.z * cols + pinch.x)
			local ne = buffer.readu8(hullKeys, (pinch.z - 1) * cols + pinch.x)
			local sw = buffer.readu8(hullKeys, pinch.z * cols + pinch.x - 1)
			local diagonal = (nw == pinch.value and se == pinch.value and ne == 0 and sw == 0)
				or (ne == pinch.value and sw == pinch.value and nw == 0 and se == 0)
			if not diagonal then
				return false, `kare {index} köşegen boğazda değil`
			end
			for _, cell in { { -1, -1 }, { 0, -1 }, { -1, 0 }, { 0, 0 } } do
				local problem = touch(pinch.x + cell[1], pinch.z + cell[2], pinch.value)
				if problem then
					return false, `kare {index}: {problem}`
				end
			end
		end
		return true, `{#tris} üçgen, {#pinches} kare`
	end
	local function bigTris(tris: { WorldPaint.Tri }): { WorldPaint.Tri }
		local list: { WorldPaint.Tri } = {}
		for _, tri in tris do
			local a = math.abs(tri.ax - tri.rx) + math.abs(tri.az - tri.rz)
			local b = math.abs(tri.bx - tri.rx) + math.abs(tri.bz - tri.rz)
			if a > 1 or b > 1 then
				table.insert(list, tri)
			end
		end
		return list
	end
	do
		-- yapay basamak: 1/3 eğimli kıyı (kara güneyde) tek büyük üçgenle düz çizgiye iner; hipotenüs ilk ve son
		-- dışbükey köşeden geçer
		local cols, rows = 16, 12
		local stair = buffer.create(cols * rows)
		for c = 0, cols - 1 do
			for r = 2 + c // 3, rows - 1 do
				buffer.writeu8(stair, r * cols + c, 3)
			end
		end
		local tris, pinches = WorldPaint.coastHull(stair, cols, rows, 40, 1.45)
		local big = bigTris(tris)
		local ok, detail = hullCheck(stair, cols, rows, tris, pinches)
		local only = big[1]
		local ends = only ~= nil
			and #big == 1
			and math.min(only.ax, only.bx) == 3
			and math.max(only.ax, only.bx) == 15
			and (if only.ax < only.bx then only.az else only.bz) == 2
			and (if only.ax < only.bx then only.bz else only.az) == 6
		check("coast hull straightens a staircase", ok and ends and #pinches == 0, `{detail}, {#big} büyük`)
		-- bir hücre kalın basamaklı kara (4) ve bir hücrelik boğazla ayrılan öteki kara (5): üçgen öbür yandaki denize
		-- taşmaz, iki anahtar boğazda üst üste binmez
		local strait = buffer.create(cols * rows)
		for c = 0, cols - 1 do
			local r = 1 + c // 3
			buffer.writeu8(strait, r * cols + c, 4)
			if c % 3 == 2 then
				buffer.writeu8(strait, (r + 1) * cols + c, 4)
			end
			for below = r + 3, rows - 1 do
				buffer.writeu8(strait, below * cols + c, 5)
			end
		end
		local straitTris, straitPinches = WorldPaint.coastHull(strait, cols, rows, 40, 1.45)
		local straitOk, straitDetail = hullCheck(strait, cols, rows, straitTris, straitPinches)
		local values: { [number]: boolean } = {}
		for _, tri in bigTris(straitTris) do
			values[tri.value] = true
		end
		check(
			"coast hull: thin land and a narrow strait",
			straitOk and values[4] == true and values[5] == true,
			straitDetail
		)
		-- yalnız köşeden değen hücreler (köşegen çizgi) köprülenir
		local diagonal = buffer.create(36)
		for i = 1, 4 do
			buffer.writeu8(diagonal, i * 6 + i, 6)
		end
		local diagonalTris, diagonalPinches = WorldPaint.coastHull(diagonal, 6, 6, 40, 1.45)
		local diagonalOk, diagonalDetail = hullCheck(diagonal, 6, 6, diagonalTris, diagonalPinches)
		check("coast hull bridges diagonal pinches", diagonalOk and #diagonalPinches == 3, diagonalDetail)
	end
	local landTris, landPinches = WorldPaint.coastHull(keys, world.cols, world.rows, 40, 1.45)
	local landOk, landDetail = hullCheck(keys, world.cols, world.rows, landTris, landPinches)
	check(
		"coast hull on land keys",
		landOk and #landTris > 1000 and #landPinches > 100 and #landTris + #landPinches < #notches * 1.2,
		landDetail
	)
	-- eski çentiklerin (bir hücrelik köşegen) neredeyse hepsi yeni üçgenlerle ya da köşegen karelerle de örtülür
	local byCell: { [number]: { number } } = {}
	for index, tri in landTris do
		for r = math.min(tri.rz, tri.az, tri.bz), math.max(tri.rz, tri.az, tri.bz) - 1 do
			for c = math.min(tri.rx, tri.ax, tri.bx), math.max(tri.rx, tri.ax, tri.bx) - 1 do
				local at = r * world.cols + c
				local list = byCell[at]
				if not list then
					list = {}
					byCell[at] = list
				end
				table.insert(list, index)
			end
		end
	end
	local pinchAt: { [number]: number } = {}
	for _, pinch in landPinches do
		pinchAt[pinch.z * (world.cols + 1) + pinch.x] = pinch.value
	end
	local notchCells, notchCovered = 0, 0
	for _, item in notches do
		local sr, sc = -item.dv, item.dh
		for i = 0, item.length - 1 do
			local r, c = item.row + sr * i, item.column + sc * i
			-- çentiğin dolu köşesine yakın nokta ve o köşe
			local x = c + (if item.dh > 0 then 0.75 else 0.25)
			local z = r + (if item.dv > 0 then 0.75 else 0.25)
			local cornerX, cornerZ = c + (if item.dh > 0 then 1 else 0), r + (if item.dv > 0 then 1 else 0)
			notchCells += 1
			local covered = pinchAt[cornerZ * (world.cols + 1) + cornerX] == item.value
			local candidates = byCell[r * world.cols + c]
			if not covered and candidates then
				for _, index in candidates do
					local tri = landTris[index]
					local function side(x1: number, z1: number, x2: number, z2: number): number
						return (x2 - x1) * (z - z1) - (z2 - z1) * (x - x1)
					end
					local d1 = side(tri.rx, tri.rz, tri.ax, tri.az)
					local d2 = side(tri.ax, tri.az, tri.bx, tri.bz)
					local d3 = side(tri.bx, tri.bz, tri.rx, tri.rz)
					local inside = (d1 > 0 and d2 > 0 and d3 > 0) or (d1 < 0 and d2 < 0 and d3 < 0)
					if tri.value == item.value and inside then
						covered = true
						break
					end
				end
			end
			if covered then
				notchCovered += 1
			end
		end
	end
	check(
		"coast hull covers the old notches",
		notchCells > 1000 and notchCovered >= notchCells * 0.99,
		`{notchCovered} / {notchCells}`
	)
	local bandTris, bandPinches = WorldPaint.coastHull(shallow, world.cols, world.rows, 40, 1.45)
	local bandOk, bandDetail = hullCheck(shallow, world.cols, world.rows, bandTris, bandPinches)
	check("coast hull on the shallow band", bandOk and #bandTris > 500, bandDetail)
	print(`  kıyı: {#landTris} kara üçgeni + {#landPinches} kare (eski çentik {#notches}), {#bandTris} sığlık üçgeni`)
	local tx, tz, tux, tuz, tvx, tvz, ta, tb = WorldPaint.triangleFrame(
		paintGrid,
		{ value = 1, rx = 2, rz = 3, ax = 2, az = 1, bx = 5, bz = 3 }
	)
	check(
		"coast triangle frame",
		near(tx, world.minX + 2 * world.cell)
			and near(tz, world.minZ + 3 * world.cell)
			and near(tux, 0)
			and near(tuz, -1)
			and near(tvx, 1)
			and near(tvz, 0)
			and near(ta, 2 * world.cell)
			and near(tb, 3 * world.cell)
	)
	local px2, pz2, side2 = WorldPaint.pinchFrame(paintGrid, { value = 1, x = 4, z = 7 })
	check(
		"coast pinch frame",
		near(px2, world.minX + 4 * world.cell)
			and near(pz2, world.minZ + 7 * world.cell)
			and near(side2, world.cell * math.sqrt(2))
	)
	-- Yol zincirleri: bütün kenarlar bir kez, toplam boy aynı, parça sayısı az
	local europe = regions[1].graph
	local chains = WorldPaint.chains(europe)
	local edgeLength, chainLength = 0, 0
	for _, edge in europe.edges do
		local xs = { europe.x[edge.a] }
		local zs = { europe.z[edge.a] }
		for i = 1, #edge.xs do
			table.insert(xs, edge.xs[i])
			table.insert(zs, edge.zs[i])
		end
		table.insert(xs, europe.x[edge.b])
		table.insert(zs, europe.z[edge.b])
		edgeLength += RegionLoader.length(xs, zs)
	end
	local chainsOk = #chains > 0 and #chains < #europe.edges
	for _, chain in chains do
		chainLength += RegionLoader.length(chain.xs, chain.zs)
		chainsOk = chainsOk and #chain.xs >= 2 and #chain.xs == #chain.zs and chain.class >= 0 and chain.class <= 2
	end
	check(
		"road chains cover every edge",
		chainsOk and near(edgeLength, chainLength, edgeLength * 1e-9 + 1e-6),
		`{#chains} zincir / {#europe.edges} kenar`
	)
	local dashes = WorldPaint.dashes({ 0, 30, 30 }, { 0, 0, 18 }, 14, 10)
	check(
		"ferry dashes",
		#dashes == 3
			and near(dashes[1][3], 14)
			and near(dashes[2][1], 24)
			and near(dashes[2][3], 30)
			and near(dashes[3][2], 0)
			and near(dashes[3][4], 8),
		`{#dashes}`
	)
	-- Yazı biçimi: Türkçe büyük harf (i → İ, ı → I), aralıklı harfler
	check("upper tr", WorldPaint.upper("istanbul ılık çekya", "tr") == "İSTANBUL ILIK ÇEKYA")
	check("upper en", WorldPaint.upper("istanbul", "en") == "ISTANBUL")
	check("upper latin", WorldPaint.upper("lüksemburg şğö åé", "tr") == "LÜKSEMBURG ŞĞÖ ÅÉ")
	check("spaced", WorldPaint.spaced("KUZEY MAKEDONYA") == "K U Z E Y   M A K E D O N Y A")
	-- Ülke adları: ülkenin içinde, hiçbir şehrin yakınında değil, boyu sınırlarda
	local stops: { WorldPaint.Stop } = {}
	for _, stop in world.stops do
		table.insert(stops, { x = stop.x, z = stop.z, weight = stop.weight })
	end
	local labels = WorldPaint.countryLabels(paintGrid, grid, paint, stops)
	local byName: { [string]: WorldPaint.Label } = {}
	local labelsOk = #labels >= 30
	for _, label in labels do
		byName[label.nameEn] = label
		local a = math.rad(label.angle)
		local lx, lz = math.cos(a), math.sin(a)
		local margin = 0.3 * label.height + 10
		for _, stop in stops do
			local dx, dz = stop.x - label.x, stop.z - label.z
			local along, across = dx * lx + dz * lz, -dx * lz + dz * lx
			if math.abs(along) <= label.width / 2 + margin and math.abs(across) <= label.height / 2 + margin then
				labelsOk = false
			end
		end
		labelsOk = labelsOk
			and label.kind == "country"
			and label.height >= 24 - 1e-6
			and label.height <= 120
			and math.abs(label.angle) <= 32
			and WorldPaint.text(label, "tr") ~= ""
	end
	check("country labels inside, away from cities", labelsOk, `{#labels}`)
	local france, germany = byName.France, byName.Germany
	check(
		"country labels: France, Germany in their land",
		france ~= nil
			and germany ~= nil
			and france.height > 60
			and isoAt(france.x, france.z) == "FRA"
			and isoAt(germany.x, germany.z) == "DEU"
			and WorldPaint.text(france, "tr") == "F R A N S A"
			and WorldPaint.text(france, "en") == "F R A N C E"
	)
	-- Deniz adları: suyun üstünde
	local seas = WorldPaint.seaLabels(paintGrid, grid, (metas[1] :: any).projection, stops)
	local seasOk = #seas >= 12
	for _, label in seas do
		local column = math.floor((label.x - world.minX) / world.cell)
		local row = math.floor((label.z - world.minZ) / world.cell)
		local inside = column >= 0 and column < world.cols and row >= 0 and row < world.rows
		seasOk = seasOk and label.kind == "sea" and (not inside or buffer.readu8(grid, row * world.cols + column) == 0)
	end
	check("sea labels on water", seasOk, `{#seas} / {#WorldPaint.SEAS}`)
	local all = table.clone(labels)
	for _, label in seas do
		table.insert(all, label)
	end
	local decoded = WorldPaint.decode(WorldPaint.encode(all))
	local roundTrip = #decoded == #all
	for i, label in decoded do
		local original = all[i]
		roundTrip = roundTrip
			and label.kind == original.kind
			and label.nameTr == original.nameTr
			and label.nameEn == original.nameEn
			and label.spaced == original.spaced
			and near(label.x, original.x, 0.051)
			and near(label.height, original.height, 0.051)
	end
	check("labels encode / decode", roundTrip, `{#decoded} / {#all}`)
	print(
		`  harita boyası: {#paint.countries} ülke, {#notches} kıyı üçgeni, {#labels} ülke adı, {#seas} deniz adı`
	)
end

-- ---------------------------------------------------------------- Şehir sunucusu eşleştirmesi (Matchmaking)
do
	local function isCity(id: string): boolean
		return Cities.get(id) ~= nil
	end
	check("record key", Matchmaking.recordKey("abc") == "ps_abc")
	check("map name", Matchmaking.mapName("berlin") == "OtobusImparatoru_open_berlin")
	check("timing", Matchmaking.HEARTBEAT * 2 < Matchmaking.STALE and Matchmaking.STALE < Matchmaking.EXPIRY)

	local record = Matchmaking.readRecord(Matchmaking.record("berlin", "CODE-1", 100), isCity)
	check(
		"record roundtrip",
		record ~= nil and record.city == "berlin" and record.code == "CODE-1" and record.time == 100
	)
	check("record unknown city", Matchmaking.readRecord({ city = "mars", code = "c", time = 1 }, isCity) == nil)
	check("record missing code", Matchmaking.readRecord({ city = "paris", time = 1 }, isCity) == nil)
	check("record long code", Matchmaking.readRecord({ city = "paris", code = string.rep("x", 201) }, isCity) == nil)
	check("record junk", Matchmaking.readRecord("paris", isCity) == nil and Matchmaking.readRecord(nil, isCity) == nil)
	local noTime = Matchmaking.readRecord({ city = "rome", code = "c", time = 0 / 0 }, isCity)
	check("record bad time", noTime ~= nil and noTime.time == 0)

	local now = 10000
	local server = Matchmaking.server("code", 3.7, 16.2, now)
	check("server value", server.players == 3 and server.max == 16 and server.time == now)
	check("server min max", Matchmaking.server("code", -4, 0, now).max == 1)
	check("read server", Matchmaking.readServer(server) ~= nil)
	check("read server negative", Matchmaking.readServer({ code = "c", players = -1, max = 16, time = now }) == nil)
	check("read server zero max", Matchmaking.readServer({ code = "c", players = 0, max = 0, time = now }) == nil)
	check("read server fraction", Matchmaking.readServer({ code = "c", players = 1.5, max = 16, time = now }) == nil)
	check("read server NaN time", Matchmaking.readServer({ code = "c", players = 1, max = 16, time = 0 / 0 }) == nil)
	check("read server junk", Matchmaking.readServer(42) == nil)

	local function entry(key: string, players: number, max: number, age: number): Matchmaking.Entry
		return { key = key, value = Matchmaking.server(`code_{key}`, players, max, now - age) }
	end
	local entries = {
		entry("a", 5, 16, 10),
		entry("b", 10, 16, 20),
		entry("c", 16, 16, 5),
		entry("d", 12, 16, Matchmaking.STALE + 1),
		{ key = "e", value = "bozuk" },
	}
	local key, picked = Matchmaking.pick(entries, now)
	check("pick fullest with room", key == "b" and picked ~= nil and picked.code == "code_b", tostring(key))
	key = Matchmaking.pick(entries, now, { b = true })
	check("pick excludes tried", key == "a", tostring(key))
	key = Matchmaking.pick({ entry("x", 5, 16, 0), entry("w", 5, 16, 0) }, now)
	check("pick tie by key", key == "w", tostring(key))
	check("pick none", Matchmaking.pick({}, now) == nil and Matchmaking.pick({ entries[3], entries[4] }, now) == nil)

	local claimed = Matchmaking.claim(Matchmaking.server("c", 4, 16, now), now)
	check("claim adds player", claimed ~= nil and claimed.players == 5 and claimed.claimed == now)
	check("claim full", Matchmaking.claim(Matchmaking.server("c", 16, 16, now), now) == nil)
	check("claim stale", Matchmaking.claim(Matchmaking.server("c", 1, 16, now - 500), now) == nil)
	check("claim junk", Matchmaking.claim(nil, now) == nil)
	local reread = Matchmaking.readServer(claimed)
	check("read server keeps claim time", reread ~= nil and reread.claimed == now)

	-- Nabız: yeni yer tutulduysa (yoldaki oyuncular) sayı canlı sayının altına inmez; tutma eskiyince canlı sayı
	local beat = Matchmaking.beat(claimed, "c", 3, 16, now + 30)
	check(
		"beat keeps fresh claims",
		beat.players == 5 and beat.claimed == now and beat.time == now + 30 and beat.code == "c",
		`{beat.players}`
	)
	beat = Matchmaking.beat(claimed, "c", 7, 16, now + 30)
	check("beat live count above claims", beat.players == 7, `{beat.players}`)
	beat = Matchmaking.beat(claimed, "c", 3, 16, now + Matchmaking.CLAIM_HOLD + 1)
	check("beat drops old claims", beat.players == 3 and beat.claimed == nil, `{beat.players}`)
	beat = Matchmaking.beat(Matchmaking.server("c", 9, 16, now), "c", 2, 16, now + 30)
	check("beat without claim uses live count", beat.players == 2 and beat.claimed == nil, `{beat.players}`)
	check("beat junk", Matchmaking.beat("bozuk", "c", 4, 16, now).players == 4)
	check("timing claim hold", Matchmaking.CLAIM_HOLD >= Matchmaking.HEARTBEAT)

	check(
		"backoff",
		Matchmaking.backoff(1) == 1
			and Matchmaking.backoff(2) == 2
			and Matchmaking.backoff(3) == 4
			and Matchmaking.backoff(4) == 8
			and Matchmaking.backoff(9) == 8
			and Matchmaking.backoff(0) == 1
	)
	check("teleport city", Matchmaking.teleportCity({ cityId = "paris" }, isCity) == "paris")
	check(
		"teleport city invalid",
		Matchmaking.teleportCity({ cityId = "mars" }, isCity) == nil
			and Matchmaking.teleportCity({ cityId = 4 }, isCity) == nil
			and Matchmaking.teleportCity(nil, isCity) == nil
			and Matchmaking.teleportCity("paris", isCity) == nil
	)
end

-- ---------------------------------------------------------------- Şehir verisi (bütün şehirlerin gerçek haritası)
local WATER = 6 -- arazi sınıfı: su (CityStore ile aynı)

-- Hücrenin arazi sınıfı (CityStore.classAt ile aynı kural: harita dışı su sayılır)
local function classAt(meta: any, land: buffer, x: number, z: number): number
	local column = math.floor((x - meta.minX) / meta.cell)
	local row = math.floor((z - meta.minZ) / meta.cell)
	if column < 0 or column >= meta.cols or row < 0 or row >= meta.rows then
		return WATER
	end
	return buffer.readu8(land, row * meta.cols + column)
end

type CityCheck = {
	graph: CityCodec.Graph,
	finder: PathFinder.Finder,
	waterShare: number,
}

local MAX_STOP_ID = 24 -- sunucunun Guard.MAX_ID_LENGTH'i: hat önizleme ve açma isteği durak kimliğini bununla doğrular

local function checkCity(id: string, data: CityData): CityCheck
	local meta = data.meta
	check(`{id} meta id`, meta.id == id, tostring(meta.id))
	check(`{id} meta cell`, meta.cell == 4 and meta.metersPerStud > 0)
	check(
		`{id} meta bounds`,
		meta.minX < 0
			and meta.maxX > 0
			and meta.minZ < 0
			and meta.maxZ > 0
			and meta.cols * meta.cell >= meta.maxX - meta.minX
	)
	check(
		`{id} chunk counts`,
		#data.Graph == meta.graphChunks and #data.Land == meta.landChunks and #data.Build == meta.buildChunks
	)

	local graph = CityCodec.graph(CityCodec.decode(data.Graph))
	check(`{id} graph node count`, graph.nodeCount == meta.nodeCount, `{graph.nodeCount}`)
	check(`{id} graph edge count`, graph.edgeCount == meta.edgeCount, `{graph.edgeCount}`)
	local inside = true
	for i = 1, graph.nodeCount do
		if graph.x[i] < meta.minX or graph.x[i] > meta.maxX or graph.z[i] < meta.minZ or graph.z[i] > meta.maxZ then
			inside = false
		end
	end
	check(`{id} graph nodes inside bounds`, inside)
	local validEdges = true
	for i = 1, graph.edgeCount do
		local a, b = graph.a[i], graph.b[i]
		if a < 1 or a > graph.nodeCount or b < 1 or b > graph.nodeCount or a == b or graph.flags[i] % 4 > 2 then
			validEdges = false
		end
	end
	check(`{id} graph edges valid`, validEdges)

	local land = CityCodec.cells(CityCodec.decode(data.Land), 3, meta.cols, meta.rows)
	check(`{id} land size`, buffer.len(land) == meta.cols * meta.rows)
	local water = 0
	for i = 0, buffer.len(land) - 1 do
		if buffer.readu8(land, i) == WATER then
			water += 1
		end
	end
	local buildings = CityCodec.cells(CityCodec.decode(data.Build), 4, meta.cols, meta.rows)
	check(`{id} buildings size`, buffer.len(buildings) == meta.cols * meta.rows)

	-- Duraklar: kimlik tekil ve istek kapısından geçer (Guard.id: harf, rakam, alt çizgi, en çok 24), düğüm geçerli ve
	-- konumla aynı, ağırlık 0..1, su üstünde değil
	local seen: { [string]: boolean } = {}
	for _, stop in meta.stops do
		check(`{id} stop {stop.id} unique`, not seen[stop.id])
		seen[stop.id] = true
		check(
			`{id} stop {stop.id} id format`,
			#stop.id <= MAX_STOP_ID and string.match(stop.id, "^[%w_]+$") ~= nil,
			`{#stop.id}`
		)
		check(`{id} stop {stop.id} name`, typeof(stop.name) == "string" and stop.name ~= "")
		local node = stop.node
		local ok = node >= 1 and node <= graph.nodeCount
		check(`{id} stop {stop.id} node`, ok and near(graph.x[node], stop.x, 0.3) and near(graph.z[node], stop.z, 0.3))
		check(`{id} stop {stop.id} weight`, stop.weight > 0 and stop.weight <= 1)
		check(`{id} stop {stop.id} on land`, classAt(meta, land, stop.x, stop.z) ~= WATER, `{stop.x},{stop.z}`)
	end
	check(`{id} stop count 60–110`, #meta.stops >= 60 and #meta.stops <= 110, `{#meta.stops}`)
	check(`{id} 16 depots`, #meta.depots == 16, `{#meta.depots}`)

	-- Yol bulma: her durak ve her garaj ilk duraktan ulaşılır; uzunluk kuş uçuşundan kısa olamaz, çok uzun da olmaz
	local finder = PathFinder.new(graph, { 1, 1.15, 1.4 })
	local first = meta.stops[1]
	for _, stop in meta.stops do
		if stop.id ~= first.id then
			local path, length = PathFinder.path(finder, first.node, stop.node)
			local straight = math.sqrt((stop.x - first.x) ^ 2 + (stop.z - first.z) ^ 2)
			check(
				`{id} route {first.id} → {stop.id}`,
				path ~= nil and length >= straight - 1 and length < straight * 4 + 200,
				`{length}`
			)
		end
	end
	for _, depot in meta.depots do
		check(`{id} depot {depot.index} index`, meta.depots[depot.index] == depot)
		check(`{id} depot {depot.index} node`, depot.node >= 1 and depot.node <= graph.nodeCount)
		local path = PathFinder.path(finder, depot.node, first.node)
		check(`{id} depot {depot.index} reachable`, path ~= nil)
		local dir = math.sqrt(depot.dirX ^ 2 + depot.dirZ ^ 2)
		check(`{id} depot {depot.index} direction`, near(dir, 1, 0.02))
		check(
			`{id} depot {depot.index} on land`,
			classAt(meta, land, depot.x, depot.z) ~= WATER and classAt(meta, land, depot.plotX, depot.plotZ) ~= WATER
		)
	end
	for _, landmark in meta.landmarks do
		check(
			`{id} landmark {landmark.name} inside`,
			landmark.x >= meta.minX and landmark.x <= meta.maxX and landmark.z >= meta.minZ and landmark.z <= meta.maxZ
		)
	end
	return { graph = graph, finder = finder, waterShare = water / buffer.len(land) }
end

do
	-- Kayıttaki her şehrin verisi var ve geçerli
	local checked: { [string]: CityCheck } = {}
	for _, destination in Cities.LIST do
		if destination.kind == "world" then
			continue -- dünya haritasının verisi bölgelerde (RegionLoader denemeleri)
		end
		local data = CITY_DATA[destination.folder]
		check(`{destination.id} data folder`, data ~= nil, destination.folder)
		if data then
			checked[destination.id] = checkCity(destination.id, data)
		end
	end
	for id, result in checked do
		if id ~= "istanbul" then
			check(`{id} water under 40%`, result.waterShare < 0.4, `{result.waterShare}`)
		end
	end

	-- İstanbul'a özel: 110 durak, deniz payı, ortak harita iletisi ve yol bulma ayrıntıları
	local meta = CITY_DATA.Istanbul.meta
	local istanbul = assert(checked.istanbul, "İstanbul verisi yok")
	local graph, finder = istanbul.graph, istanbul.finder
	check("110 stops", #meta.stops == 110, `{#meta.stops}`)
	check("land has sea (5–40%)", istanbul.waterShare > 0.05 and istanbul.waterShare < 0.4, `{istanbul.waterShare}`)
	do
		local a, b = meta.stops[1], meta.stops[2]
		local path, length = PathFinder.path(finder, a.node, b.node)
		local back, backLength = PathFinder.path(finder, b.node, a.node)
		check("route symmetric length", path ~= nil and back ~= nil and near(length, backLength, 0.01))
		local points = PathFinder.polyline(finder, assert(path, "yol yok"))
		check(
			"polyline matches path",
			#points == #assert(path, "yol yok") and near(RoadGraph.length(points), length, 0.01)
		)
		check("path to self", select(2, PathFinder.path(finder, a.node, a.node)) == 0)
		check(
			"invalid node → nil",
			PathFinder.path(finder, 0, a.node) == nil and PathFinder.path(finder, a.node, 0 / 0) == nil
		)
		-- gerçek güzergâh ortak harita iletisinden kayıpsız geçer (düğüm konumları 0,25 ızgarasında)
		local route = assert(path, "yol yok")
		local positions: { number } = {}
		for _, node in route do
			table.insert(positions, node)
			table.insert(positions, graph.x[node])
			table.insert(positions, graph.z[node])
		end
		local sent = LineMapCodec.decode(LineMapCodec.encode({
			positions = positions,
			owners = { { owner = 1, full = true, routes = { { id = "h1", color = 1, nodes = route } } } },
		}))
		local exact = sent ~= nil and #sent.positions == #positions and #sent.owners[1].routes[1].nodes == #route
		if sent and exact then
			for i, value in positions do
				exact = exact and sent.positions[i] == value
			end
		end
		check("linemap real route lossless", exact)
		check(
			"nearest finds stop node",
			PathFinder.nearest(finder, a.x, a.z) == a.node
				or near(finder.x[PathFinder.nearest(finder, a.x, a.z)], a.x, 0.3)
		)
	end
end

-- ---------------------------------------------------------------- FleetPlanner ("Otobüsleri ayarla")
do
	-- Elle hesaplanabilen kurallar: 50 birimlik hatta tur 10 sn (bekleme yok); bir duraktan dakikada küçük 60, büyük
	-- 180, altın (geçişle) 600 yolcu alır. Park yerinin değeri 4000 / 2 = 2000.
	local R: FleetPlanner.Rules = {
		PASSENGER_RATE = 1,
		DWELL_SECONDS = 0,
		AUTO_FLEET_MAX_PER_LINE = 4,
		AUTO_FLEET_SLACK = 0,
		GARAGE_LEVELS = { { slots = 3, cost = 0 }, { slots = 5, cost = 4000 } },
		BUSES = {
			{ id = "small", price = 1000, capacity = 10, speed = 10 },
			{ id = "big", price = 3000, capacity = 30, speed = 10 },
			{ id = "gold", price = 500, capacity = 100, speed = 10, pass = "vip" },
		},
	}
	local CONFIG: FleetPlanner.Rules = Config :: any
	local WEIGHTS: { [string]: number } = { A = 3, B = 1, C = 1, D = 1, P = 0.56, Q = 0.56, X = 0.88, Y = 0.88 }
	local function weightOf(stopId: string): number
		return WEIGHTS[stopId] or 0
	end
	local L1: FleetPlanner.LineEntry = { id = "h1", a = "A", b = "B", length = 50 }
	local L2: FleetPlanner.LineEntry = { id = "h2", a = "C", b = "D", length = 50 }
	local function snap(money: number, slots: number, buses: { FleetPlanner.BusEntry }, passes: { [string]: boolean }?)
		local result: FleetPlanner.Snapshot = {
			money = money,
			slots = slots,
			garageLevel = 1,
			passes = passes or {},
			buses = buses,
			lines = { L1, L2 },
		}
		return result
	end
	local function same(list: { string }, expected: { string }): boolean
		if #list ~= #expected then
			return false
		end
		local a, b = table.clone(list), table.clone(expected)
		table.sort(a)
		table.sort(b)
		for i, value in a do
			if b[i] ~= value then
				return false
			end
		end
		return true
	end
	local function describe(plan: FleetPlanner.Plan?): string
		if not plan then
			return "plan yok"
		end
		local assign = table.concat(plan.assign, ",")
		local buy = table.concat(plan.buy, ",")
		local release = table.concat(plan.release, ",")
		local limit = tostring(plan.limit)
		return `hedef {plan.target} ideal {plan.ideal} [{assign}] al [{buy}] bırak [{release}] ${plan.cost} {limit}`
	end
	-- Planı durumun bir kopyasına uygular (sunucunun yaptığı gibi): atama, garaja dönüş, satın alma, para
	local function applyPlan(snapshot: FleetPlanner.Snapshot, plan: FleetPlanner.Plan): FleetPlanner.Snapshot
		local buses: { FleetPlanner.BusEntry } = {}
		for _, bus in snapshot.buses do
			local line = bus.line
			if table.find(plan.assign, bus.id) then
				line = plan.line
			elseif table.find(plan.release, bus.id) then
				line = nil
			end
			table.insert(buses, { id = bus.id, model = bus.model, line = line })
		end
		for index, model in plan.buy do
			table.insert(buses, { id = `n{#snapshot.buses + index}`, model = model, line = plan.line })
		end
		local result = table.clone(snapshot)
		result.buses = buses
		result.money = snapshot.money - plan.cost
		return result
	end
	local function idempotent(rules: FleetPlanner.Rules, snapshot: FleetPlanner.Snapshot, lineId: string): boolean
		local first = FleetPlanner.plan(rules, snapshot, lineId, weightOf)
		if not first then
			return false
		end
		local again = FleetPlanner.plan(rules, applyPlan(snapshot, first), lineId, weightOf)
		return again ~= nil and not FleetPlanner.changes(again) and again.target == first.target
	end

	-- tahmin: talep, tur süresi, taşıma
	check("fleet stop demand", near(FleetPlanner.stopDemand(R, 3), 180))
	check(
		"fleet stop demand = Passengers rate",
		near(FleetPlanner.stopDemand(CONFIG, 0.5), 60 * Config.PASSENGER_RATE * 0.5)
	)
	local peak, totalDemand = FleetPlanner.lineDemand(R, 3, 1, 1, 1)
	check("fleet line demand: busiest end", near(peak, 180) and near(totalDemand, 240), `{peak} {totalDemand}`)
	peak, totalDemand = FleetPlanner.lineDemand(R, 3, 1, 2, 1)
	check("fleet line demand split by shared stop", near(peak, 90) and near(totalDemand, 150), `{peak} {totalDemand}`)
	check("fleet line demand bad input", FleetPlanner.lineDemand(R, 0 / 0, -1, 0, 0) == 0)
	check("fleet round trip", near(FleetPlanner.roundTrip(R, 50, 10), 10))
	check(
		"fleet round trip uses dwell",
		near(FleetPlanner.roundTrip(CONFIG, 300, 26), 600 / 26 + 2 * Config.DWELL_SECONDS)
	)
	check("fleet throughput", near(FleetPlanner.throughput(R, R.BUSES[1], 50), 60))
	local badSpeed: FleetPlanner.Model = { id = "x", price = 1, capacity = 10, speed = 0 / 0 }
	check("fleet throughput bad speed", FleetPlanner.throughput(R, badSpeed, 50) > 0)
	check("fleet busesFor", FleetPlanner.busesFor(R, 180, 60) == 3)
	check("fleet busesFor at least 1", FleetPlanner.busesFor(R, 0, 60) == 1 and FleetPlanner.busesFor(R, 180, 0) == 1)
	check("fleet busesFor capped", FleetPlanner.busesFor(R, 10000, 60) == 4)
	check("fleet slot value", near(FleetPlanner.slotValue(R, 1), 2000) and near(FleetPlanner.slotValue(R, 9), 2000))
	check(
		"fleet slot value config",
		near(FleetPlanner.slotValue(CONFIG, 1), 2000) and near(FleetPlanner.slotValue(CONFIG, 6), 100000)
	)

	-- plan: kenar durumları
	check("fleet unknown line", FleetPlanner.plan(R, snap(1e6, 3, {}), "h999", weightOf) == nil)

	local plan = FleetPlanner.plan(R, snap(10000, 3, {}), "h1", weightOf)
	check(
		"fleet empty line buys best value",
		plan ~= nil
			and same(plan.buy, { "big" })
			and plan.cost == 3000
			and plan.target == 1
			and plan.current == 0
			and plan.limit == nil
			and near(plan.demand, 240),
		describe(plan)
	)

	plan = FleetPlanner.plan(R, snap(0, 3, {}), "h1", weightOf)
	check(
		"fleet no money",
		plan ~= nil and not FleetPlanner.changes(plan) and plan.limit == "money" and plan.cost == 0 and plan.ideal == 1,
		describe(plan)
	)

	plan = FleetPlanner.plan(R, snap(2000, 3, {}), "h1", weightOf)
	check(
		"fleet little money buys what it can",
		plan ~= nil and same(plan.buy, { "small", "small" }) and plan.cost == 2000 and plan.limit == "money",
		describe(plan)
	)
	check("fleet little money idempotent", idempotent(R, snap(2000, 3, {}), "h1"))

	local onOther: { FleetPlanner.BusEntry } = { { id = "b1", model = "small", line = "h2" } }
	plan = FleetPlanner.plan(R, snap(1e6, 1, onOther), "h1", weightOf)
	check("fleet no slots", plan ~= nil and not FleetPlanner.changes(plan) and plan.limit == "slots", describe(plan))

	plan = FleetPlanner.plan(R, snap(1e6, 3, { { id = "b1", model = "big", line = "h1" } }), "h1", weightOf)
	check(
		"fleet already enough",
		plan ~= nil and not FleetPlanner.changes(plan) and plan.limit == nil and plan.target == 1 and plan.current == 1,
		describe(plan)
	)

	local crowded: { FleetPlanner.BusEntry } = {
		{ id = "b1", model = "big", line = "h1" },
		{ id = "b2", model = "small", line = "h1" },
		{ id = "b3", model = "small", line = "h1" },
		{ id = "b4", model = "small", line = "h1" },
		{ id = "b5", model = "small", line = "h2" },
	}
	plan = FleetPlanner.plan(R, snap(1e6, 5, crowded), "h1", weightOf)
	check(
		"fleet too many go back to garage",
		plan ~= nil and same(plan.release, { "b2", "b3", "b4" }) and plan.target == 1 and plan.cost == 0,
		describe(plan)
	)
	check("fleet too many idempotent", idempotent(R, snap(1e6, 5, crowded), "h1"))

	local overMax: { FleetPlanner.BusEntry } = {}
	for index = 1, 6 do
		table.insert(overMax, { id = `b{index}`, model = "small", line = "h1" })
	end
	plan = FleetPlanner.plan(R, snap(0, 6, overMax), "h1", weightOf)
	check(
		"fleet over per-line max",
		plan ~= nil and #plan.release == 3 and plan.target == 3 and #plan.buy == 0,
		describe(plan)
	)

	local mixedIdle: { FleetPlanner.BusEntry } = {
		{ id = "b1", model = "small", line = nil },
		{ id = "b2", model = "big", line = nil },
	}
	plan = FleetPlanner.plan(R, snap(0, 3, mixedIdle), "h1", weightOf)
	check(
		"fleet mixed garage: smallest that covers",
		plan ~= nil and same(plan.assign, { "b2" }) and #plan.buy == 0 and plan.cost == 0 and plan.target == 1,
		describe(plan)
	)
	local smallIdle: { FleetPlanner.BusEntry } = {
		{ id = "b1", model = "small", line = nil },
		{ id = "b2", model = "small", line = nil },
	}
	plan = FleetPlanner.plan(R, snap(10000, 5, smallIdle), "h1", weightOf)
	check(
		"fleet garage first, then buy the rest",
		plan ~= nil
			and same(plan.assign, { "b1", "b2" })
			and same(plan.buy, { "small" })
			and plan.cost == 1000
			and plan.target == 3,
		describe(plan)
	)
	check("fleet garage first idempotent", idempotent(R, snap(10000, 5, smallIdle), "h1"))

	plan = FleetPlanner.plan(R, snap(10000, 3, {}, { vip = true }), "h1", weightOf)
	check("fleet pass model with pass", plan ~= nil and same(plan.buy, { "gold" }) and plan.cost == 500, describe(plan))
	plan = FleetPlanner.plan(R, snap(1e6, 3, {}, { vip = false }), "h1", weightOf)
	check("fleet pass model without pass", plan ~= nil and table.find(plan.buy, "gold") == nil, describe(plan))

	local ghost: { FleetPlanner.BusEntry } = {
		{ id = "b1", model = "ghost", line = "h1" },
		{ id = "b2", model = "big", line = "h1" },
	}
	plan = FleetPlanner.plan(R, snap(0, 3, ghost), "h1", weightOf)
	check("fleet unknown model carries nothing", plan ~= nil and same(plan.release, { "b1" }), describe(plan))

	local quiet: FleetPlanner.Snapshot = snap(10000, 3, {})
	quiet.lines = { { id = "h3", a = "?", b = "??", length = 50 } }
	plan = FleetPlanner.plan(R, quiet, "h3", weightOf)
	check(
		"fleet zero demand still one bus",
		plan ~= nil and plan.target == 1 and same(plan.buy, { "small" }),
		describe(plan)
	)

	-- ortak harita: durağın ortak yolcusu başka oyuncuların hatlarıyla da bölünür (A'dan iki yabancı hat geçiyor:
	-- 180 / 3 + 60); durak yükseltmesinin yalnız oyuncuya gelen ek yolcusu bölünmez (A'nın ortak ağırlığı 1,5:
	-- 90 / 3 + 90 + 60)
	local contested: FleetPlanner.Snapshot = snap(10000, 3, {})
	contested.lines = { { id = "h1", a = "A", b = "B", length = 50, othersA = 2, othersB = 0 }, L2 }
	plan = FleetPlanner.plan(R, contested, "h1", weightOf)
	check("fleet shared stop split across players", plan ~= nil and near(plan.demand, 120), describe(plan))
	check("fleet shared stop idempotent", idempotent(R, contested, "h1"))
	local function sharedOf(stopId: string): number
		return if stopId == "A" then 1.5 else weightOf(stopId)
	end
	plan = FleetPlanner.plan(R, contested, "h1", weightOf, sharedOf)
	check("fleet upgrade bonus not split with other players", plan ~= nil and near(plan.demand, 180), describe(plan))
	plan = FleetPlanner.plan(R, snap(10000, 3, {}), "h1", weightOf, sharedOf)
	check("fleet upgrade bonus alone keeps demand", plan ~= nil and near(plan.demand, 240), describe(plan))
	local strange: FleetPlanner.Snapshot = snap(10000, 3, {})
	strange.lines = { { id = "h1", a = "A", b = "B", length = 50, othersA = -5, othersB = 0 / 0 }, L2 }
	plan = FleetPlanner.plan(R, strange, "h1", weightOf)
	check("fleet bad other-line counts ignored", plan ~= nil and near(plan.demand, 240), describe(plan))

	-- oyunun kendi ayarlarıyla: erken oyunda ucuz dolmuş, geç oyunda büyük araç
	local early: FleetPlanner.Snapshot = {
		money = 5000,
		slots = 3,
		garageLevel = 1,
		passes = {},
		buses = { { id = "b1", model = "dolmus", line = "h1" } },
		lines = { { id = "h1", a = "P", b = "Q", length = 300 } },
	}
	plan = FleetPlanner.plan(CONFIG, early, "h1", weightOf)
	check(
		"fleet config early game: one more dolmus",
		plan ~= nil
			and same(plan.buy, { "dolmus" })
			and plan.cost == 2500
			and plan.target == 2
			and near(plan.demand, 2 * 60 * Config.PASSENGER_RATE * 0.56, 0.05),
		describe(plan)
	)
	local late: FleetPlanner.Snapshot = {
		money = 1e7,
		slots = 20,
		garageLevel = 6,
		passes = {},
		buses = {},
		lines = { { id = "h1", a = "X", b = "Y", length = 1000 } },
	}
	plan = FleetPlanner.plan(CONFIG, late, "h1", weightOf)
	check(
		"fleet config late game: big buses",
		plan ~= nil and same(plan.buy, { "koruklu", "midibus" }) and plan.cost == 99000 and plan.limit == nil,
		describe(plan)
	)

	-- rastgele durumlar: para eksiye düşmez, park yeri aşılmaz, başka hattın otobüsüne dokunulmaz, ikinci basış boş
	math.randomseed(20261211)
	local models = { "dolmus", "midibus", "sehir", "koruklu", "elektrik", "vip_altin" }
	local stops = { "P", "Q", "X", "Y" }
	local broken: string? = nil
	for round = 1, 300 do
		local lines: { FleetPlanner.LineEntry } = {}
		for index = 1, math.random(1, 3) do
			local a = stops[math.random(1, #stops)]
			local b = stops[math.random(1, #stops)]
			table.insert(lines, { id = `h{index}`, a = a, b = b, length = math.random(40, 1600) })
		end
		local slots = math.random(3, 25)
		local buses: { FleetPlanner.BusEntry } = {}
		for index = 1, math.random(0, slots) do
			local roll = math.random(0, #lines)
			table.insert(buses, {
				id = `b{index}`,
				model = models[math.random(1, #models)],
				line = if roll == 0 then nil else lines[roll].id,
			})
		end
		local snapshot: FleetPlanner.Snapshot = {
			money = math.random(0, 400000),
			slots = slots,
			garageLevel = math.random(1, 6),
			passes = { vipBus = math.random() < 0.3 },
			buses = buses,
			lines = lines,
		}
		local result = FleetPlanner.plan(CONFIG, snapshot, "h1", weightOf)
		if not result then
			broken = `{round}: plan yok`
			break
		end
		local price = 0
		for _, modelId in result.buy do
			local model = Config.busModel(modelId)
			price += if model then model.price else math.huge
		end
		local touchedOther = false
		for _, bus in buses do
			local id = bus.id
			local assigned = table.find(result.assign, id) ~= nil
			local released = table.find(result.release, id) ~= nil
			if (assigned and bus.line ~= nil) or (released and bus.line ~= "h1") then
				touchedOther = true
			end
		end
		if result.cost > snapshot.money or result.cost < 0 or price ~= result.cost then
			broken = `{round}: bedel {result.cost} / para {snapshot.money} / fiyatlar {price}`
		elseif #buses + #result.buy > slots then
			broken = `{round}: park yeri aşıldı ({#buses} + {#result.buy} > {slots})`
		elseif result.target > Config.AUTO_FLEET_MAX_PER_LINE or result.ideal < result.target then
			broken = `{round}: hedef {result.target} ideal {result.ideal}`
		elseif touchedOther then
			broken = `{round}: başka hattın otobüsü`
		elseif not idempotent(CONFIG, snapshot, "h1") then
			broken = `{round}: ikinci basış boş değil ({describe(result)})`
		end
		if broken then
			break
		end
	end
	check("fleet random states safe and idempotent", broken == nil, broken)
end

-- ---------------------------------------------------------------- "Hepsini ayarla" ve "Otomatik" (FleetPlanner)
do
	-- Elle hesaplanır kurallar (yukarıdakiyle aynı): 50 birimlik hatta küçük otobüs dakikada 60, büyük 180 yolcu
	-- taşır. h1 (A=3, B=1) 180, h2 (C=1, D=1) 60 yolcu ister.
	local R: FleetPlanner.Rules = {
		PASSENGER_RATE = 1,
		DWELL_SECONDS = 0,
		AUTO_FLEET_MAX_PER_LINE = 4,
		AUTO_FLEET_SLACK = 0,
		GARAGE_LEVELS = { { slots = 3, cost = 0 }, { slots = 5, cost = 4000 } },
		BUSES = {
			{ id = "small", price = 1000, capacity = 10, speed = 10 },
			{ id = "big", price = 3000, capacity = 30, speed = 10 },
		},
	}
	local WEIGHTS: { [string]: number } = { A = 3, B = 1, C = 1, D = 1 }
	local function weightOf(stopId: string): number
		return WEIGHTS[stopId] or 0
	end
	local function snap(money: number, slots: number, buses: { FleetPlanner.BusEntry }): FleetPlanner.Snapshot
		return {
			money = money,
			slots = slots,
			garageLevel = 1,
			passes = {},
			buses = buses,
			lines = {
				{ id = "h1", a = "A", b = "B", length = 50 },
				{ id = "h2", a = "C", b = "D", length = 50 },
			},
		}
	end
	local function lineOf(snapshot: FleetPlanner.Snapshot, busId: string): string?
		for _, bus in snapshot.buses do
			if bus.id == busId then
				return bus.line
			end
		end
		return nil
	end

	-- hepsini ayarla: 1. tur parasız ve yalnız tam karşılanan hatlar (garajdaki g1 tek başına h2'ye yeter; h1'e
	-- yetmez), sonra parayla (h1'e yeni otobüs); özet ve bütçe
	local start = snap(10000, 6, { { id = "g1", model = "small" } })
	local steps, summary = FleetPlanner.planAll(R, start, weightOf)
	local spent = 0
	for _, plan in steps do
		spent += plan.cost
	end
	check(
		"all plan covers both lines",
		summary.lines == 2
			and summary.fromGarage == 1
			and summary.bought >= 1
			and summary.released == 0
			and summary.added == 1 + summary.bought,
		`hat {summary.lines} garaj {summary.fromGarage} yeni {summary.bought} dönen {summary.released}`
	)
	check(
		"all plan first step is free",
		#steps == 2 and steps[1].cost == 0 and steps[1].line == "h2" and steps[1].assign[1] == "g1",
		`{#steps}`
	)
	check("all plan cost within money", summary.cost == spent and summary.cost > 0 and summary.cost <= 10000)
	check("all plan leaves input untouched", start.money == 10000 and #start.buses == 1 and start.buses[1].line == nil)
	-- planı uygula: ikinci basış hiçbir şey değiştirmez
	local work = snap(start.money, start.slots, { { id = "g1", model = "small" } })
	local counter = 0
	for _, plan in steps do
		FleetPlanner.applyTo(work, plan, function(_model: string): string
			counter += 1
			return `n{counter}`
		end)
	end
	check("all plan applyTo spends", work.money == 10000 - summary.cost and lineOf(work, "g1") == "h2")
	local again = FleetPlanner.planAll(R, work, weightOf)
	check("all plan second press empty", #again == 0, tostring(#again))
	-- bütçe: runAll toplamı bütçeyi aşmaz; 0 bütçede yalnız parasız işler
	local function run(budget: number): ({ FleetPlanner.Plan }, number)
		local live = snap(10000, 6, { { id = "g1", model = "small" } })
		local done = FleetPlanner.runAll(
			R,
			{ "h1", "h2" },
			function(): FleetPlanner.Snapshot
				return table.clone(live)
			end,
			weightOf,
			nil,
			budget,
			function(plan: FleetPlanner.Plan): boolean
				FleetPlanner.applyTo(live, plan, function(model: string): string
					return `x{model}{#live.buses}`
				end)
				return true
			end
		)
		local total = 0
		for _, plan in done do
			total += plan.cost
		end
		return done, total
	end
	local free, freeCost = run(0)
	check(
		"all budget 0: only garage moves",
		#free == 1 and freeCost == 0 and free[1].assign[1] == "g1",
		tostring(#free)
	)
	local _, small = run(1500)
	check("all budget respected", small <= 1500, tostring(small))
	local _, bad = run(0 / 0)
	check("all budget NaN spends nothing", bad == 0)
	local empty = FleetPlanner.summarize({})
	check("all summarize empty", empty.steps == 0 and empty.lines == 0 and empty.cost == 0)

	-- otomatik dağıtım: garajdaki boş otobüs önce, sonra açıkça fazla taşıyan hattan; para harcamaz, satın almaz
	local function fleet(): FleetPlanner.Snapshot
		return snap(5000, 6, {
			{ id = "s1", model = "small", line = "h2" },
			{ id = "s2", model = "small", line = "h2" },
			{ id = "s3", model = "small", line = "h2" },
			{ id = "g1", model = "small" },
		})
	end
	local live = fleet()
	local moves = FleetPlanner.dispatch(R, live, weightOf, nil, {}, 1.25, 3)
	check(
		"dispatch idle first, then excess donor",
		#moves == 2
			and moves[1].bus == "g1"
			and moves[1].from == nil
			and moves[1].to == "h1"
			and moves[2].from == "h2"
			and moves[2].to == "h1",
		`{#moves}`
	)
	check(
		"dispatch keeps donor above margin",
		lineOf(live, "g1") == "h1" and (lineOf(live, "s2") == "h2" or lineOf(live, "s3") == "h2")
	)
	check("dispatch never spends or buys", live.money == 5000 and #live.buses == 4)
	live = fleet()
	moves = FleetPlanner.dispatch(R, live, weightOf, nil, { g1 = true }, 1.25, 3)
	check(
		"dispatch skips held bus",
		#moves == 1 and moves[1].bus ~= "g1" and lineOf(live, "g1") == nil,
		`{#moves} {moves[1] and moves[1].bus}`
	)
	live = fleet()
	moves = FleetPlanner.dispatch(R, live, weightOf, nil, {}, 1.25, 1)
	check("dispatch max moves", #moves == 1 and moves[1].bus == "g1")
	live = fleet()
	moves = FleetPlanner.dispatch(R, live, weightOf, nil, {}, 10, 3)
	check("dispatch large margin: no donors", #moves == 1 and moves[1].bus == "g1")
	local balanced = snap(5000, 6, {
		{ id = "b1", model = "big", line = "h1" },
		{ id = "s1", model = "small", line = "h2" },
		{ id = "g1", model = "small" },
	})
	moves = FleetPlanner.dispatch(R, balanced, weightOf, nil, {}, 1.25, 3)
	check("dispatch balanced: nothing moves", #moves == 0 and lineOf(balanced, "g1") == nil)
	check("dispatch zero moves", #FleetPlanner.dispatch(R, fleet(), weightOf, nil, {}, 1.25, 0) == 0)
	check("dispatch NaN moves", #FleetPlanner.dispatch(R, fleet(), weightOf, nil, {}, 0 / 0, 0 / 0) == 0)
	-- gerçek ayarlarla: otomatik dağıtım ayarları akla yatkın
	check(
		"dispatch config",
		Config.AUTO_DISPATCH.INTERVAL >= 60
			and Config.AUTO_DISPATCH.HOLD_SECONDS >= 30
			and Config.AUTO_DISPATCH.EXCESS > 1
			and Config.AUTO_DISPATCH.MAX_MOVES >= 1
	)
end

-- ---------------------------------------------------------------- Yoğun saat (Rush)
do
	local R: Rush.Rules = { INTERVAL = 720, JITTER = 120, DURATION = 180, FACTOR = 2, RETRY = 60 }
	check("rush delay range", Rush.delay(R, 0) == 600 and Rush.delay(R, 1) == 840 and Rush.delay(R, 0.5) == 720)
	local inRange = true
	for i = 0, 20 do
		local d = Rush.delay(R, i / 20)
		inRange = inRange and d >= 600 and d <= 840
	end
	check("rush delay jittered within ±2 min", inRange)
	check("rush delay NaN roll", Rush.delay(R, 0 / 0) == 720)
	check(
		"rush delay floor",
		Rush.delay({ INTERVAL = 5, JITTER = 100, DURATION = 1, FACTOR = 1, RETRY = 1 }, 0) == Rush.MIN_DELAY
	)
	check("rush duration/factor", Rush.duration(R) == 180 and Rush.factor(R) == 2)
	check(
		"rush factor floor",
		Rush.factor({ INTERVAL = 1, JITTER = 0, DURATION = 0 / 0, FACTOR = 0.2, RETRY = 1 }) == 1
			and Rush.duration({ INTERVAL = 1, JITTER = 0, DURATION = 0 / 0, FACTOR = 0.2, RETRY = 1 }) == 180
	)
	check("rush config", Config.RUSH.INTERVAL == 720 and Config.RUSH.DURATION == 180 and Config.RUSH.FACTOR == 2)
	check(
		"rush score",
		Rush.score({ id = "a", weight = 2, lines = 1 }) == 4
			and Rush.score({ id = "a", weight = 2, lines = 9 }) == 2 * (1 + Rush.MAX_LINES)
			and Rush.score({ id = "a", weight = 2, lines = 0 }) == 0
			and Rush.score({ id = "a", weight = -1, lines = 2 }) == 0
	)
	local list: { Rush.Candidate } = {
		{ id = "b", weight = 3, lines = 1 }, -- puan 6
		{ id = "a", weight = 1, lines = 1 }, -- puan 2
		{ id = "z", weight = 5, lines = 0 }, -- hattı yok: seçilmez
	}
	-- sıra kimliğe göre: a [0, 2), b [2, 8)
	check("rush pick weighted", Rush.pick(list, nil, 0) == "a" and Rush.pick(list, nil, 0.3) == "b")
	check("rush pick top end", Rush.pick(list, nil, 0.999) == "b" and Rush.pick(list, nil, 1) == "b")
	check("rush pick excludes last", Rush.pick(list, "a", 0) == "b" and Rush.pick(list, "b", 0.9) == "a")
	check("rush pick single keeps last", Rush.pick({ list[1] }, "b", 0.5) == "b")
	check("rush pick none", Rush.pick({ list[3] }, nil, 0.5) == nil and Rush.pick({}, nil, 0.5) == nil)
	local counts: { [string]: number } = { a = 0, b = 0 }
	for i = 0, 99 do
		local id = Rush.pick(list, nil, i / 100)
		if id then
			counts[id] += 1
		end
	end
	check("rush pick share 1:3", counts.a == 25 and counts.b == 75, `{counts.a}/{counts.b}`)
end

-- ---------------------------------------------------------------- Deneyim bildirimleri (Reminder)
do
	local opts: Reminder.Options = {
		templateId = "",
		secretName = "notify_api_key",
		mapName = "m",
		pollSeconds = 60,
		batch = 20,
		retries = 3,
		retrySeconds = 600,
		claimSeconds = 120,
		category = "offline_full",
	}
	check("notify off when template empty", not Reminder.enabled(opts) and not Reminder.enabled(Config.NOTIFY))
	local blank = table.clone(opts)
	blank.templateId = "   "
	check("notify off when template blank", not Reminder.enabled(blank))
	local on = table.clone(opts)
	on.templateId = "abc-123"
	check("notify on with template", Reminder.enabled(on))
	check("notify config gated off", Config.NOTIFY.templateId == "" and Config.NOTIFY.secretName ~= "")
	check("notify due at cap", Reminder.dueAt(1000, 8 * 3600) == 1000 + 8 * 3600 and Reminder.dueAt(5, -1) == 5)
	check(
		"notify keep seconds",
		Reminder.keepSeconds(0, 100) == 100 + Reminder.KEEP_AFTER
			and Reminder.keepSeconds(100, 0) == Reminder.KEEP_AFTER
			and Reminder.keepSeconds(0, 1e12) == Reminder.MAX_EXPIRY
	)
	check("notify day", Reminder.dayOf(86399) == 0 and Reminder.dayOf(86400) == 1)
	check("notify mark until day end", Reminder.markSeconds(86400 - 30) == 60 and Reminder.markSeconds(86400) == 86400)
	check("notify keys", Reminder.pendingKey(42) == "u42" and Reminder.sentKey(42) == "s42")
	check(
		"notify userOf",
		Reminder.userOf("u42") == 42
			and Reminder.userOf("s42") == nil
			and Reminder.userOf("u0") == nil
			and Reminder.userOf("u4x") == nil
			and Reminder.userOf(42) == nil
	)
	local entry = Reminder.entry({ due = 10, tries = 2 })
	check("notify entry", entry ~= nil and entry.due == 10 and entry.tries == 2)
	local loose = Reminder.entry({ due = 10, tries = -1 })
	check("notify entry bad tries", loose ~= nil and loose.tries == 0)
	check(
		"notify entry broken",
		Reminder.entry(nil) == nil and Reminder.entry({ due = "x" }) == nil and Reminder.entry({ due = 0 / 0 }) == nil
	)
	check(
		"notify should queue",
		Reminder.shouldQueue(true, 5, 1)
			and not Reminder.shouldQueue(false, 5, 1)
			and not Reminder.shouldQueue(true, 0, 1)
			and not Reminder.shouldQueue(true, 5, 0)
			and not Reminder.shouldQueue(true, 0 / 0, 1)
	)
	check(
		"notify outcome",
		Reminder.outcome(200) == "ok"
			and Reminder.outcome(204) == "ok"
			and Reminder.outcome(429) == "retry"
			and Reminder.outcome(503) == "retry"
			and Reminder.outcome(400) == "drop"
			and Reminder.outcome(403) == "drop"
			and Reminder.outcome(0) == "drop"
	)
	check("notify url", Reminder.url(42) == "https://apis.roblox.com/cloud/v2/users/42/notifications")
	local body = Reminder.body(on, 10783787394)
	check(
		"notify body",
		body.source.universe == "universes/10783787394"
			and body.payload.message_id == "abc-123"
			and body.payload.type == "MOMENT"
			and body.payload.analytics_data.category == "offline_full"
	)
end

-- ---------------------------------------------------------------- StopUpgrade (durak yükseltmeleri)
do
	local R: StopUpgrade.Rules = Config :: any
	local ECON: Economy.Rules = Config :: any
	local PLAN: FleetPlanner.Rules = Config :: any
	local MAX = StopUpgrade.maxLevel(R)
	local BUSY, QUIET = 0.88, 0.56 -- haritadaki iki ağırlık kümesi
	check("stop upgrade: three levels", MAX == 3)
	check(
		"stop upgrade names (TR/EN)",
		StopUpgrade.name(R, 1, "tr") == "Bank"
			and StopUpgrade.name(R, 2, "tr") == "Sundurma"
			and StopUpgrade.name(R, 3, "tr") == "Bekleme salonu"
			and StopUpgrade.name(R, 1, "en") == "Bench"
			and StopUpgrade.name(R, 2, "en") == "Shelter"
			and StopUpgrade.name(R, 3, "en") == "Waiting hall"
			and StopUpgrade.name(R, 0, "tr") == ""
	)
	check(
		"stop level parsing",
		StopUpgrade.level(R, 2) == 2
			and StopUpgrade.level(R, 2.7) == 2
			and StopUpgrade.level(R, -1) == 0
			and StopUpgrade.level(R, 99) == MAX
			and StopUpgrade.level(R, 0 / 0) == 0
			and StopUpgrade.level(R, "2") == 0
			and StopUpgrade.level(R, nil) == 0
	)

	-- bedel: ağırlıkla orantılı, seviyeyle artar, $50'ye yuvarlı, sınır dışında yok
	local step = Config.STOP_UPGRADE_ROUND
	for level = 1, MAX do
		local a, b = StopUpgrade.cost(R, BUSY, level), StopUpgrade.cost(R, QUIET, level)
		local expected = math.floor(Config.STOP_UPGRADES[level].cost * BUSY / step + 0.5) * step
		check(`stop cost L{level}: formula`, a == expected, `{a} / {expected}`)
		check(`stop cost L{level}: rounded`, a ~= nil and b ~= nil and a % step == 0 and b % step == 0)
		check(
			`stop cost L{level}: scales with weight`,
			a ~= nil and b ~= nil and a > b and near(a / b, BUSY / QUIET, 0.05)
		)
	end
	local c1, c2, c3 = StopUpgrade.cost(R, BUSY, 1), StopUpgrade.cost(R, BUSY, 2), StopUpgrade.cost(R, BUSY, 3)
	check("stop cost grows with level", c1 ~= nil and c2 ~= nil and c3 ~= nil and c1 < c2 and c2 < c3)
	check(
		"stop cost outside levels",
		StopUpgrade.cost(R, BUSY, 0) == nil
			and StopUpgrade.cost(R, BUSY, MAX + 1) == nil
			and StopUpgrade.cost(R, BUSY, 1.5) == nil
	)
	check(
		"stop cost floor for tiny or broken weights",
		StopUpgrade.cost(R, 0, 1) == StopUpgrade.cost(R, Config.STOP_UPGRADE_MIN_WEIGHT, 1)
			and StopUpgrade.cost(R, 0 / 0, 1) == StopUpgrade.cost(R, 0, 1)
	)
	check(
		"stop next cost",
		StopUpgrade.nextCost(R, BUSY, 0) == c1
			and StopUpgrade.nextCost(R, BUSY, 2) == c3
			and StopUpgrade.nextCost(R, BUSY, MAX) == nil
	)
	local bonusRising = StopUpgrade.bonus(R, 0) == 0
	for level = 1, MAX do
		bonusRising = bonusRising and StopUpgrade.bonus(R, level) > StopUpgrade.bonus(R, level - 1)
	end
	check("stop bonus cumulative and rising", bonusRising)
	check(
		"stop effective weight (Otobüsleri ayarla)",
		StopUpgrade.effectiveWeight(R, 0.5, 0) == 0.5
			and near(StopUpgrade.effectiveWeight(R, 0.5, MAX), 0.5 * (1 + StopUpgrade.bonus(R, MAX)))
			and near(
				FleetPlanner.stopDemand(PLAN, StopUpgrade.effectiveWeight(R, BUSY, 2)),
				FleetPlanner.stopDemand(PLAN, BUSY) * (1 + StopUpgrade.bonus(R, 2))
			)
	)

	-- ek akış: hız × süre, üst sınır, 0. seviyede yok, bozuk girdi
	local pool = 0
	for _ = 1, 10 do
		pool = StopUpgrade.fill(R, BUSY, 1, pool, 1)
	end
	check("stop fill: rate × time", near(pool, Config.PASSENGER_RATE * BUSY * StopUpgrade.bonus(R, 1) * 10, 1e-9))
	for _ = 1, 2000 do
		pool = StopUpgrade.fill(R, BUSY, 1, pool, 1)
	end
	check("stop fill: capped", near(pool, Config.PASSENGER_CAP * StopUpgrade.bonus(R, 1)), tostring(pool))
	check("stop fill: none at level 0", StopUpgrade.fill(R, BUSY, 0, 0, 100) == 0)
	check(
		"stop fill: broken input",
		near(StopUpgrade.fill(R, BUSY, 1, 0 / 0, 1), StopUpgrade.rate(R, BUSY, 1))
			and StopUpgrade.fill(R, BUSY, 1, 5, -3) == 5
			and StopUpgrade.fill(R, BUSY, 1, 5, 0 / 0) == 5
	)
	check(
		"stop top-up: free seats only, whole passengers",
		StopUpgrade.topUp(50, 30, 100) == 20
			and StopUpgrade.topUp(50, 50, 10) == 0
			and StopUpgrade.topUp(50, 10, 7.9) == 7
			and StopUpgrade.topUp(50, 60, 10) == 0
			and StopUpgrade.topUp(0 / 0, 0, 10) == 0
			and StopUpgrade.topUp(50, 0, -5) == 0
	)
	local shared, extra = StopUpgrade.perMinute(R, BUSY, 2)
	check(
		"stop per minute",
		near(shared, 60 * Config.PASSENGER_RATE * BUSY) and near(extra, shared * StopUpgrade.bonus(R, 2))
	)
	local monotonic = StopUpgrade.busy(R, 0) == 1 and StopUpgrade.busy(R, 1e9) == StopUpgrade.BUSY_MAX
	for n = 1, 200 do
		monotonic = monotonic and StopUpgrade.busy(R, n) >= StopUpgrade.busy(R, n - 1)
	end
	check("stop busy dots 1..5, rising", monotonic and StopUpgrade.busy(R, 0 / 0) == 1)
	local quietBase = StopUpgrade.busy(R, (StopUpgrade.perMinute(R, QUIET, 0)))
	local busyBase = StopUpgrade.busy(R, (StopUpgrade.perMinute(R, BUSY, 0)))
	local s3, e3 = StopUpgrade.perMinute(R, QUIET, MAX)
	check(
		"stop busy: busier stops and upgrades show more dots",
		quietBase < busyBase and StopUpgrade.busy(R, s3 + e3) > quietBase,
		`{quietBase} / {busyBase} / {StopUpgrade.busy(R, s3 + e3)}`
	)

	-- Bir durak, saniye saniye: ortak havuz ve her oyuncunun yükseltme havuzu (levels: oyuncu → seviye). Her
	-- `headway` saniyede bir araç yanaşır, sahibi sırayla `owners` listesinden; Systems/Passengers.board ile aynı
	-- kural. Dönüş: oyuncu → son `measure` saniyede binen, oyuncu → bunun yükseltmeden gelen kısmı.
	local function simulate(
		weight: number,
		levels: { number },
		capacity: number,
		headway: number,
		owners: { number },
		seconds: number,
		measure: number
	): ({ number }, { number })
		local waitingNow = 0
		local pools: { number } = {}
		local boarded: { number } = {}
		local fromUpgrade: { number } = {}
		for index in levels do
			pools[index], boarded[index], fromUpgrade[index] = 0, 0, 0
		end
		local visit = 0
		for second = 1, seconds do
			waitingNow = math.min(waitingNow + Config.PASSENGER_RATE * weight, Config.PASSENGER_CAP)
			for index, level in levels do
				pools[index] = StopUpgrade.fill(R, weight, level, pools[index], 1)
			end
			if second % headway == 0 then
				visit += 1
				local owner = owners[(visit - 1) % #owners + 1]
				local got, taken = Economy.board(ECON, capacity, waitingNow)
				waitingNow -= taken
				local more = StopUpgrade.topUp(capacity, got, pools[owner])
				pools[owner] -= more
				if second > seconds - measure then
					boarded[owner] += got + more
					fromUpgrade[owner] += more
				end
			end
		end
		return boarded, fromUpgrade
	end

	-- Başka oyuncunun yükseltmesi senin yolcunu ne alır ne verir: iki oyuncu aynı durağa sırayla yanaşır
	local control = simulate(BUSY, { 0, 0 }, 25, 9, { 1, 2 }, 1800, 1800)
	local mine, mineExtra = simulate(BUSY, { 3, 0 }, 25, 9, { 1, 2 }, 1800, 1800)
	check("stop upgrade: other player's boardings unchanged", mine[2] == control[2], `{control[2]} / {mine[2]}`)
	check(
		"stop upgrade: owner boards more, all extra from own pool",
		mine[1] > control[1] and mine[1] - control[1] == mineExtra[1] and mineExtra[2] == 0,
		`{control[1]} → {mine[1]} (+{mineExtra[1]})`
	)

	-- Geri ödeme: 500 stud'luk (4 km) hat, yeterli kapasite (dört şehir otobüsü, durağa ~12 sn'de bir), 30 dk
	local fare = Economy.fare(ECON, 500)
	local function paybackMinutes(weight: number, from: number, to: number): number
		local before = simulate(weight, { from }, 50, 12, { 1 }, 32 * 60, 30 * 60)
		local after = simulate(weight, { to }, 50, 12, { 1 }, 32 * 60, 30 * 60)
		local gainPerMinute = (after[1] - before[1]) / 30 * fare
		local cost = 0
		for level = from + 1, to do
			cost += StopUpgrade.cost(R, weight, level) or 0
		end
		return if gainPerMinute > 0 then cost / gainPerMinute else math.huge
	end
	local paybacks: { string } = {}
	for level = 1, MAX do
		local minutes = paybackMinutes(BUSY, level - 1, level)
		table.insert(paybacks, string.format("%.1f", minutes))
		check(`stop payback L{level}: 5–15 min on a decent line`, minutes >= 5 and minutes <= 15, tostring(minutes))
		local quietMinutes = paybackMinutes(QUIET, level - 1, level)
		check(
			`stop payback L{level}: same on quiet stops`,
			near(quietMinutes, minutes, minutes * 0.15),
			tostring(quietMinutes)
		)
	end
	local total = paybackMinutes(BUSY, 0, MAX)
	check("stop payback all levels: 5–15 min", total >= 5 and total <= 15, tostring(total))
	print(
		`durak yükseltmesi (ağırlık {BUSY}): bedel ${c1} / ${c2} / ${c3}, geri ödeme {table.concat(paybacks, " / ")} dk`
			.. string.format(" (hepsi %.1f dk, bilet $%.2f)", total, fare)
	)

	-- kayıt temizliği ve sıfırlama (rebirth)
	local clean = StopUpgrade.sanitize(
		R,
		{
			kadikoy = 2,
			besiktas = 3.9,
			big = 99,
			zero = 0,
			neg = -1,
			text = "2",
			["kötü"] = 1,
			[string.rep("a", 30)] = 1,
			[7] = 2,
		} :: any
	)
	check("stop sanitize keeps valid levels", clean.kadikoy == 2 and clean.besiktas == 3 and clean.big == MAX)
	check(
		"stop sanitize drops bad keys and levels",
		clean.zero == nil
			and clean.neg == nil
			and clean.text == nil
			and clean["kötü"] == nil
			and clean[string.rep("a", 30)] == nil
			and (clean :: any)[7] == nil
	)
	check(
		"stop sanitize non-table",
		next(StopUpgrade.sanitize(R, "x")) == nil and next(StopUpgrade.sanitize(R, nil)) == nil
	)
	local many: { [string]: number } = {}
	for index = 1, StopUpgrade.MAX_STOPS + 40 do
		many[`s{index}`] = 1
	end
	local kept = 0
	for _ in StopUpgrade.sanitize(R, many) do
		kept += 1
	end
	check("stop sanitize caps count", kept == StopUpgrade.MAX_STOPS, tostring(kept))
	local profile: { stopLevels: StopUpgrade.Levels } = { stopLevels = { kadikoy = 2 } }
	StopUpgrade.reset(profile)
	check("stop reset clears run progress", next(profile.stopLevels) == nil)
end

-- ---------------------------------------------------------------- Kenar halkası (harita dışı, gerçek kenar profili)
do
	local data = CITY_DATA.Istanbul
	local meta = data.meta
	local graph = CityCodec.graph(CityCodec.decode(data.Graph))
	local land = CityCodec.cells(CityCodec.decode(data.Land), 3, meta.cols, meta.rows)
	local buildings = CityCodec.cells(CityCodec.decode(data.Build), 4, meta.cols, meta.rows)
	local grid = { cols = meta.cols, rows = meta.rows, cell = meta.cell, minX = meta.minX, minZ = meta.minZ }
	local bounds = { minX = meta.minX, minZ = meta.minZ, maxX = meta.maxX, maxZ = meta.maxZ }
	local profile = Outskirts.profile(land, buildings, graph, grid)

	local classes: { [number]: boolean } = {}
	for side = 1, 4 do
		local data = profile.sides[side]
		local span = if side <= 2 then meta.maxX - meta.minX else meta.maxZ - meta.minZ
		local total = 0
		for _, run in data.runs do
			total += run.length
			classes[run.class] = true
		end
		check(`outskirts side {side} runs cover the edge`, near(total, span, 0.01), `{total} / {span}`)
		check(`outskirts side {side} density samples`, #data.density == math.ceil(span / profile.step))
	end
	check("outskirts edge has land, green and sea", classes[0] and classes[1] and classes[2] or false)
	check("outskirts roads found", #profile.roads >= 40 and #profile.roads <= 240, `{#profile.roads}`)

	local text = Outskirts.encode(profile)
	check("outskirts profile text is small", #text < 8000, `{#text}`)
	local decoded = Outskirts.decode(text, bounds)
	check("outskirts profile decodes", decoded ~= nil)
	local same = decoded ~= nil and #decoded.roads == #profile.roads
	if decoded and same then
		for side = 1, 4 do
			same = same and #decoded.sides[side].runs == #profile.sides[side].runs
			for i, run in profile.sides[side].runs do
				local other = decoded.sides[side].runs[i]
				same = same and other ~= nil and other.class == run.class and near(other.length, run.length, 0.05)
			end
		end
		for i, road in profile.roads do
			local other = decoded.roads[i]
			same = same and other.side == road.side and other.kind == road.kind and near(other.at, road.at, 0.06)
		end
	end
	check("outskirts profile round trip", same)
	check("outskirts decode rejects empty", Outskirts.decode("", bounds) == nil)
	check("outskirts decode rejects other version", Outskirts.decode("9" .. string.sub(text, 2), bounds) == nil)
	check("outskirts decode rejects truncated", Outskirts.decode(string.sub(text, 1, #text // 2), bounds) == nil)
	local wider = { minX = bounds.minX, minZ = bounds.minZ, maxX = bounds.maxX + 400, maxZ = bounds.maxZ }
	check("outskirts decode rejects other bounds", Outskirts.decode(text, wider) == nil)

	local layout = Outskirts.layout(assert(decoded), bounds)
	local again = Outskirts.layout(assert(Outskirts.decode(text, bounds)), bounds)
	check("outskirts layout counts", layout.ground >= 100 and layout.roads >= 40 and layout.blocks >= 100)
	check("outskirts layout part budget", #layout.pieces <= 2500, `{#layout.pieces}`)
	local deterministic = #again.pieces == #layout.pieces
	for i = 1, #layout.pieces, 37 do
		local a, b = layout.pieces[i], again.pieces[i]
		deterministic = deterministic and b ~= nil and a.x == b.x and a.z == b.z and a.sx == b.sx and a.kind == b.kind
	end
	check("outskirts layout is deterministic", deterministic)
	-- seyrek blokların renk çeşidi 0..BLOCK_TONES − 1 (istemcide kâğıt tonları + hafif renkli çatılar), hepsi kullanılır
	local tonesOk, toneKinds = true, 0
	local toneSeen: { [number]: boolean } = {}
	for _, piece in layout.pieces do
		if piece.kind == "Block" then
			local tone = piece.tone
			if tone ~= math.floor(tone) or tone < 0 or tone >= Outskirts.BLOCK_TONES then
				tonesOk = false
			elseif not toneSeen[tone] then
				toneSeen[tone] = true
				toneKinds += 1
			end
		end
	end
	local tonesSpan = tonesOk and toneKinds == Outskirts.BLOCK_TONES
	check("outskirts block tones span the client palette", tonesSpan, `{toneKinds} tones`)

	local valid, inside, overlaps, gaps = true, 0, 0, 0
	local ground: { Outskirts.Piece } = {}
	for _, piece in layout.pieces do
		for _, value in { piece.x, piece.y, piece.z, piece.sx, piece.sy, piece.sz, piece.yaw } do
			if value ~= value or math.abs(value) > 1e6 then
				valid = false
			end
		end
		if piece.sx <= 0 or piece.sy <= 0 or piece.sz <= 0 or piece.sx > 2048 or piece.sz > 2048 then
			valid = false
		end
		if piece.fade < 0 or piece.fade > 1 or piece.blend < 0 or piece.blend > 1 then
			valid = false
		end
		-- parçanın kutusu haritanın içine ne kadar girer (≤ 0: dışarıda; dönük parça ortasıyla). Yol şeridinin ilk
		-- parçası sınırdaki düğümden başlar (en çok 8 stud içeride); başka hiçbir parça içeri girmez.
		local halfX = if piece.yaw == 0 then piece.sx / 2 else 0
		local halfZ = if piece.yaw == 0 then piece.sz / 2 else 0
		local depth = math.min(
			piece.x + halfX - bounds.minX,
			bounds.maxX - (piece.x - halfX),
			piece.z + halfZ - bounds.minZ,
			bounds.maxZ - (piece.z - halfZ)
		)
		if depth > (if piece.kind == "Road" then 8.01 else 0.01) then
			inside += 1
		end
		if piece.kind == "Land" or piece.kind == "Green" or piece.kind == "Sea" then
			table.insert(ground, piece)
		end
	end
	check("outskirts pieces valid", valid)
	check("outskirts pieces stay outside the map", inside == 0, `{inside}`)
	-- zemin bantları harita dışını (REACH'e kadar) boşluksuz ve çakışmasız kaplar
	local reach = Outskirts.REACH
	for x = bounds.minX - reach + 13, bounds.maxX + reach, 731 do
		for z = bounds.minZ - reach + 7, bounds.maxZ + reach, 617 do
			local outX = math.max(bounds.minX - x, x - bounds.maxX, 0)
			local outZ = math.max(bounds.minZ - z, z - bounds.maxZ, 0)
			local distance = math.max(outX, outZ)
			if distance > 0 and distance < reach - 1 then
				local covered = 0
				for _, piece in ground do
					if math.abs(x - piece.x) < piece.sx / 2 and math.abs(z - piece.z) < piece.sz / 2 then
						covered += 1
					end
				end
				if covered == 0 then
					gaps += 1
				elseif covered > 1 then
					overlaps += 1
				end
			end
		end
	end
	check("outskirts ground has no gaps", gaps == 0, `{gaps}`)
	check("outskirts ground has no overlaps", overlaps == 0, `{overlaps}`)
	-- uzakta yalnız geniş biçimler kalır: kuzey şeridinde sınıf değişimleri dışa doğru azalır (çizgi çizgi uzanmaz)
	local function kindAt(x: number, z: number): string
		for _, piece in ground do
			if math.abs(x - piece.x) < piece.sx / 2 and math.abs(z - piece.z) < piece.sz / 2 then
				return piece.kind
			end
		end
		return ""
	end
	local function changes(out: number): number
		local count, last = 0, kindAt(bounds.minX, bounds.minZ - out)
		for x = bounds.minX + 16, bounds.maxX, 16 do
			local kind = kindAt(x, bounds.minZ - out)
			if kind ~= last then
				count += 1
				last = kind
			end
		end
		return count
	end
	local nearChanges, farChanges = changes(100), changes(2300)
	check("outskirts far bands are simpler", farChanges < nearChanges, `{nearChanges} → {farChanges}`)
	check("outskirts fade ends", Outskirts.fade(0) == 0 and Outskirts.fade(reach) == 1)
	check(
		"outskirts fade grows",
		Outskirts.fade(400) < Outskirts.fade(1200) and Outskirts.fade(1200) < Outskirts.fade(2000)
	)
	local summary = `{layout.ground} zemin + {layout.roads} yol + {layout.blocks} blok = {#layout.pieces} parça`
	print(`kenar halkası: {#text} bayt profil, {#profile.roads} yol; {summary}`)
end

-- ---------------------------------------------------------------- Oyuncu getiren oyuncu (Util/Growth)
do
	local rules: Growth.Rules = Config :: any
	-- davet eden: yalnız yeni kayıt, ışınlanma değil, kendisi değil, geçerli numara
	check("invite: referred new player", Growth.inviter({ ReferredByPlayerId = 77 }, 10, true) == 77)
	check("invite: old profile ignored", Growth.inviter({ ReferredByPlayerId = 77 }, 10, false) == nil)
	check("invite: self-referral ignored", Growth.inviter({ ReferredByPlayerId = 10 }, 10, true) == nil)
	check(
		"invite: teleport join ignored (SourcePlaceId)",
		Growth.inviter({ ReferredByPlayerId = 77, SourcePlaceId = 134999638558618 }, 10, true) == nil
	)
	check(
		"invite: teleport join ignored (TeleportData)",
		Growth.inviter({ ReferredByPlayerId = 77, TeleportData = { cityId = "paris" } }, 10, true) == nil
	)
	check("invite: no referrer", Growth.inviter({}, 10, true) == nil and Growth.inviter(nil, 10, true) == nil)
	check(
		"invite: bad referrer ids ignored",
		Growth.inviter({ ReferredByPlayerId = 0 }, 10, true) == nil
			and Growth.inviter({ ReferredByPlayerId = -5 }, 10, true) == nil
			and Growth.inviter({ ReferredByPlayerId = 1.5 }, 10, true) == nil
			and Growth.inviter({ ReferredByPlayerId = 0 / 0 }, 10, true) == nil
			and Growth.inviter({ ReferredByPlayerId = "77" }, 10, true) == nil
	)
	-- günlük sınır: aynı gün en çok INVITE_DAILY_CAP arkadaş; ertesi gün yeniden
	local queue: any = nil
	local accepted = 0
	for friend = 1, Config.INVITE_DAILY_CAP + 2 do
		local added
		queue, added = Growth.enqueue(rules, queue, 500 + friend, `friend{friend}`, 100)
		if added then
			accepted += 1
		end
	end
	check(
		"invite: daily cap",
		accepted == Config.INVITE_DAILY_CAP and #queue.items == Config.INVITE_DAILY_CAP,
		`{accepted} kabul`
	)
	local _, again = Growth.enqueue(rules, queue, 999, "late", 100)
	check("invite: cap holds same day", again == false)
	local nextDay, ok = Growth.enqueue(rules, queue, 999, "late", 101)
	check("invite: cap resets next day", ok and nextDay.today == 1 and #nextDay.items == Config.INVITE_DAILY_CAP + 1)
	local _, dup = Growth.enqueue(rules, nextDay, 999, "late", 101)
	check("invite: same friend not queued twice", dup == false)
	-- sıra boşaltılır, günün sayacı korunur (aynı gün sınır yeniden dolmaz); geri koyma
	local emptied, items = Growth.claim(rules, nextDay)
	check(
		"invite: claim takes all",
		#items == Config.INVITE_DAILY_CAP + 1 and #emptied.items == 0 and emptied.today == 1
	)
	local restored = Growth.restore(rules, emptied, items)
	check("invite: restore puts items back", #restored.items == #items and restored.today == 1)
	-- sıra sınırı ve bozuk kayıt
	local full: any = { day = 5, today = 0, items = {} }
	for friend = 1, Config.INVITE_QUEUE_MAX do
		table.insert(full.items, { u = friend, n = "a" })
	end
	local _, overflow = Growth.enqueue(rules, full, 99999, "x", 5)
	check("invite: queue bounded", overflow == false)
	local junk =
		Growth.sanitizeQueue(rules, { day = "x", today = 1e9, items = { { u = -1 }, { u = 3, n = "bad name!" }, 7 } })
	check(
		"invite: sanitize queue",
		junk.day == 0 and junk.today == Config.INVITE_DAILY_CAP and #junk.items == 1 and junk.items[1].n == "",
		`{junk.day} {junk.today} {#junk.items}`
	)
	-- ödüller: yeni oyuncuya taban, gelirle günlük ödül gibi büyür (en çok 10 kat)
	check("invite: reward base", Growth.inviterReward(rules, 0) == Config.INVITE_REWARD)
	check(
		"invite: reward grows with income",
		Growth.inviterReward(rules, Config.DAILY_INCOME_STEP) == Config.INVITE_REWARD * 2
	)
	check(
		"invite: reward capped",
		Growth.inviterReward(rules, 1e12) == Config.INVITE_REWARD * (1 + Config.DAILY_MAX_BONUS)
	)
	check(
		"invite: rewards modest",
		Config.INVITE_WELCOME <= Config.START_MONEY / 2
			and Growth.inviterReward(rules, 1e12) * Config.INVITE_DAILY_CAP < Config.REBIRTH_BASE / 2
	)
	-- grup bonusu: yalnız GROUP_ID ayarlı ve üyeyse; çarpanlarla çarpılır
	local off: any = table.clone(Config)
	off.GROUP_ID = 0
	local on: any = table.clone(Config)
	on.GROUP_ID = 1234
	check("group: off by default", Config.GROUP_ID == 0 and not Growth.groupEnabled(rules))
	check("group: off → ×1", Growth.groupMultiplier(off, true) == 1)
	check("group: non-member → ×1", Growth.groupMultiplier(on, false) == 1)
	check("group: member → ×1.05", near(Growth.groupMultiplier(on, true), 1.05))
	local total = Rebirth.incomeMultiplier(Config :: any, true, 1) * Growth.groupMultiplier(on, true)
	check("group: stacks with 2x and rebirth", near(total, 2 * 1.5 * 1.05), tostring(total))
	check(
		"group: trip income uses product",
		Economy.tripIncome(Config :: any, 500, 20, total) == math.floor(20 * Economy.fare(Config :: any, 500) * total)
	)
	-- rozetler: numarası 0 olan hiç verilmez; koşullar
	local facts: Growth.Facts = { lines = 1, lineGoal = false, totalEarned = 2e6, rebirths = 1, world = true }
	local noIds: any = table.clone(Config)
	noIds.BADGES = { welcome = 0, firstLine = 0, millionaire = 0, firstRebirth = 0, worldTraveler = 0 }
	check("badges: all ids 0 → none awarded", #Growth.badgesDue(noIds, facts) == 0)
	check(
		"badges: configured ids are positive integers",
		(function()
			for _, key in Growth.BADGE_KEYS do
				local id = Config.BADGES[key]
				if type(id) ~= "number" or id <= 0 or id ~= math.floor(id) then
					return false
				end
			end
			return true
		end)()
	)
	check("badges: all configured ids due", #Growth.badgesDue(rules, facts) == 5)
	local withIds: any = table.clone(Config)
	withIds.BADGES = { welcome = 11, firstLine = 12, millionaire = 13, firstRebirth = 14, worldTraveler = 15 }
	check("badges: all due", #Growth.badgesDue(withIds, facts) == 5)
	local fresh =
		Growth.badgesDue(withIds, { lines = 0, lineGoal = false, totalEarned = 0, rebirths = 0, world = false })
	check("badges: new player only welcome", #fresh == 1 and fresh[1] == "welcome")
	local afterRebirth =
		Growth.badgesDue(withIds, { lines = 0, lineGoal = true, totalEarned = 999999, rebirths = 1, world = false })
	check(
		"badges: line goal counts after rebirth, millionaire threshold",
		table.find(afterRebirth, "firstLine") ~= nil and table.find(afterRebirth, "millionaire") == nil
	)
	withIds.BADGES.millionaire = 0
	check("badges: id 0 never awarded", table.find(Growth.badgesDue(withIds, facts), "millionaire") == nil)
	check("badges: keys match config", #Growth.BADGE_KEYS == 5 and (function()
		for _, key in Growth.BADGE_KEYS do
			if Config.BADGES[key] == nil then
				return false
			end
		end
		return true
	end)())
	-- metinler iki dilde
	for _, key in { "InviteWelcome", "InviteFriendJoined", "InviteFriendsJoined", "GroupBonusOn", "GroupNotMember" } do
		check(`strings TR/EN: {key}`, (Strings.tr :: any)[key] ~= nil and (Strings.en :: any)[key] ~= nil)
	end
end

-- ---------------------------------------------------------------- Sen yokken kazanç, 2x bileti, arkadaş, hat seviyesi
do
	-- hat seviyesi (Util/LineLevel)
	local levels: LineLevel.Rules = Config :: any
	check("line level: three levels above Normal", LineLevel.max(levels) == 3)
	check("line level: clamp", LineLevel.clamp(levels, nil) == 0 and LineLevel.clamp(levels, 2.7) == 2)
	check("line level: clamp bounds", LineLevel.clamp(levels, -4) == 0 and LineLevel.clamp(levels, 99) == 3)
	check("line level: clamp junk", LineLevel.clamp(levels, "x") == 0 and LineLevel.clamp(levels, 0 / 0) == 0)
	check(
		"line level: bonuses +25/+60/+100%",
		near(LineLevel.factor(levels, 0), 1)
			and near(LineLevel.factor(levels, 1), 1.25)
			and near(LineLevel.factor(levels, 2), 1.6)
			and near(LineLevel.factor(levels, 3), 2)
	)
	local fare = Economy.fare(Config :: any, 500)
	local c1, c2, c3 = LineLevel.cost(levels, 1, fare), LineLevel.cost(levels, 2, fare), LineLevel.cost(levels, 3, fare)
	check("line level: costs rise", c1 ~= nil and c2 ~= nil and c3 ~= nil and c1 < c2 and c2 < c3, `{c1} {c2} {c3}`)
	check("line level: cost rounded to $50", c1 ~= nil and c1 % 50 == 0 and c1 >= 600 * fare)
	check(
		"line level: no cost past max",
		LineLevel.cost(levels, 4, fare) == nil and LineLevel.nextCost(levels, 3, fare) == nil
	)
	check("line level: next cost", LineLevel.nextCost(levels, 0, fare) == c1)
	local longFare = Economy.fare(Config :: any, 1500)
	local long = LineLevel.cost(levels, 1, longFare)
	check("line level: longer line costs more", long ~= nil and c1 ~= nil and long > c1)
	check(
		"line level: names TR/EN",
		LineLevel.name(levels, 0, "tr") == "Normal"
			and LineLevel.name(levels, 1, "tr") == "Hızlı"
			and LineLevel.name(levels, 2, "en") == "Express"
			and LineLevel.short(levels, 3, "tr") == "VIP"
	)

	-- sen yokken kazanç (Util/Offline)
	local offline: OfflineRules.Rules = Config :: any
	local O = Config.OFFLINE
	check("offline: share is a third", near(O.SHARE, 1 / 3) and O.MAX_SECONDS == 8 * 3600 and O.MIN_SECONDS == 300)
	check("offline: nothing under 5 min", OfflineRules.earnings(offline, 600, 299) == 0)
	check("offline: 2 h at $600/min", OfflineRules.earnings(offline, 600, 7200) == 24000)
	check(
		"offline: capped at 8 h",
		OfflineRules.earnings(offline, 600, 30 * 3600) == OfflineRules.earnings(offline, 600, 8 * 3600)
	)
	check("offline: no rate, nothing", OfflineRules.earnings(offline, 0, 7200) == 0)
	check(
		"offline: NaN safe",
		OfflineRules.earnings(offline, 0 / 0, 7200) == 0 and OfflineRules.earnings(offline, 10, 0 / 0) == 0
	)
	check("offline: away", OfflineRules.away(1000, 4600) == 3600 and OfflineRules.away(0, 4600) == 0)
	check("offline: clock back", OfflineRules.away(5000, 4600) == 0)
	check("offline: smoothing", near(OfflineRules.smooth(offline, 100, 200), 100 + 100 * O.SMOOTHING))
	check("offline: smoothing ignores negative", OfflineRules.smooth(offline, 100, -50) < 100)
	local rate = OfflineRules.busRate(20, 10, 500, 3, 19)
	check("offline: bus rate", near(rate, 20 * 19 * 60 / 53), `{rate}`)
	check("offline: bus rate zero speed safe", OfflineRules.busRate(20, 0, 500, 3, 19) >= 0)
	local clean = OfflineRules.sanitize({ rate = -5, seen = "x", pending = 1e30, claims = 2.5 })
	check("offline: sanitize", clean.rate == 0 and clean.seen == 0 and clean.pending == 1e15 and clean.claims == 2)
	local fresh = OfflineRules.sanitize(nil)
	check("offline: default", fresh.rate == 0 and fresh.seen == 0 and fresh.pending == 0 and fresh.claims == 0)
	check("offline: full at", OfflineRules.fullAt(offline, 100) == 100 + 8 * 3600)

	-- süreli 2x bileti (Util/Boost)
	local boost: BoostRules.Rules = Config :: any
	check(
		"boost: options 15/60/240 min",
		#Config.BOOSTS == 3 and Config.BOOSTS[1].minutes == 15 and Config.BOOSTS[3].minutes == 240
	)
	check(
		"boost: product ids set and distinct",
		Config.DEV_PRODUCTS.boost15 > 0
			and Config.DEV_PRODUCTS.boost60 > 0
			and Config.DEV_PRODUCTS.boost240 > 0
			and Config.DEV_PRODUCTS.boost15 ~= Config.DEV_PRODUCTS.boost60
			and Config.DEV_PRODUCTS.boost60 ~= Config.DEV_PRODUCTS.boost240
	)
	check("boost: id 0 never matches", BoostRules.option(boost, 0) == nil and BoostRules.option(boost, "x") == nil)
	local left, added = BoostRules.add(boost, 0, 15, true)
	check("boost: add 15 min", left == 900 and added == 900)
	left, added = BoostRules.add(boost, 600, 60, false)
	check("boost: stacks", left == 4200 and added == 3600)
	local cap = Config.BOOST_CAP_MINUTES * 60
	left, added = BoostRules.add(boost, cap - 60, 15, false)
	check("boost: free time capped", left == cap and added == 60)
	left, added = BoostRules.add(boost, cap - 60, 15, true)
	check("boost: paid time never cut", left == cap - 60 + 900 and added == 900)
	left, added = BoostRules.add(boost, BoostRules.hardCap(boost) - 60, 240, true)
	check("boost: paid over hard cap refused whole", added == 0 and left == BoostRules.hardCap(boost) - 60)
	check("boost: can buy", BoostRules.canBuy(boost, 0, 240) and not BoostRules.canBuy(boost, cap - 60, 15))
	check("boost: multiplier", BoostRules.multiplier(boost, 1) == 2 and BoostRules.multiplier(boost, 0) == 1)
	check(
		"boost: clock",
		BoostRules.clock(872) == "14:32" and BoostRules.clock(3725) == "1:02:05" and BoostRules.clock(0) == "0:00"
	)
	check(
		"boost: sanitize",
		BoostRules.sanitize(boost, -3) == 0
			and BoostRules.sanitize(boost, 1e12) == BoostRules.hardCap(boost)
			and BoostRules.sanitize(boost, "9") == 0
	)
	local withIds = table.clone(Config) :: any
	withIds.DEV_PRODUCTS = { boost15 = 111, boost60 = 222, boost240 = 0 }
	local option = BoostRules.option(withIds, 222)
	check(
		"boost: product id → option",
		option ~= nil and option.minutes == 60 and BoostRules.option(withIds, 333) == nil
	)

	-- işlenmiş satın almalar (Util/Receipts)
	local receipts: Receipts.Rules = { RECEIPTS_KEPT = 3 }
	local list = Receipts.sanitize(receipts, { "a", "a", "b", 5, "", "c", "d" })
	check("receipts: sanitize dedupes and bounds", #list == 3 and list[1] == "b" and list[3] == "d")
	check(
		"receipts: add new",
		Receipts.add(receipts, list, "e") and #list == 3 and list[3] == "e" and not Receipts.has(list, "b")
	)
	check("receipts: duplicate refused", not Receipts.add(receipts, list, "e") and Receipts.has(list, "e"))
	check("receipts: long id key", #Receipts.key(string.rep("x", 200)) == 64 and Receipts.key("abc") == "abc")
	check("receipts: kept bound in config", Config.RECEIPTS_KEPT >= 10 and Config.RECEIPTS_KEPT <= 200)

	-- arkadaş bonusu (Util/Growth)
	local growth: Growth.Rules = Config :: any
	check(
		"friends: +10% each, max 2",
		near(Growth.friendMultiplier(growth, 1), 1.1)
			and near(Growth.friendMultiplier(growth, 2), 1.2)
			and near(Growth.friendMultiplier(growth, 5), 1.2)
	)
	check("friends: none", Growth.friendMultiplier(growth, 0) == 1 and Growth.friendCount(growth, 0 / 0) == 0)

	-- metinler iki dilde
	for _, key in { "FriendHere", "OfflineClaimed", "BoostAdded", "BoostEnded", "LineUpgraded", "LineLevelMax" } do
		check(`strings TR/EN: {key}`, (Strings.tr :: any)[key] ~= nil and (Strings.en :: any)[key] ~= nil)
	end
end

-- ---------------------------------------------------------------- Günlük görevler, haftalık sıralama, kod kutusu
do
	-- günlük görevler (Util/Quests)
	local rules: QuestRules.Rules = Config :: any
	local options = Config.QUESTS
	local context: QuestRules.Context = { buses = 6, lines = 2, lineBuses = 2, canLevel = true, rate = 400, income = 0 }
	local first = QuestRules.pick(rules, 1001, 19700, context)
	local again = QuestRules.pick(rules, 1001, 19700, context)
	check(
		"quests: same user and day → same quests",
		#first == 3 and first[1] == again[1] and first[2] == again[2] and first[3] == again[3]
	)
	local shaped, differs, kinds = true, 0, 0
	local seen: { [string]: boolean } = {}
	for day = 19000, 19199 do
		for _, user in { 1, 1001, 987654321 } do
			local ids = QuestRules.pick(rules, user, day, context)
			if
				#ids ~= 3
				or ids[1] == ids[2]
				or not table.find(QuestRules.FLOW, ids[1])
				or not table.find(QuestRules.FLOW, ids[2])
				or not table.find(QuestRules.ACTIONS, ids[3])
			then
				shaped = false
			end
			for _, id in ids do
				seen[id] = true
			end
		end
		local today, tomorrow =
			QuestRules.pick(rules, 1001, day, context), QuestRules.pick(rules, 1001, day + 1, context)
		if today[1] ~= tomorrow[1] or today[2] ~= tomorrow[2] or today[3] ~= tomorrow[3] then
			differs += 1
		end
	end
	for _ in seen do
		kinds += 1
	end
	check("quests: two different flow quests and one action", shaped)
	check("quests: every kind shows up", kinds == #QuestRules.KINDS, tostring(kinds))
	check("quests: next day mostly different", differs >= 120, tostring(differs))
	check(
		"quests: other user differs somewhere",
		(function()
			for day = 19000, 19030 do
				local a, b = QuestRules.pick(rules, 1001, day, context), QuestRules.pick(rules, 1002, day, context)
				if a[1] ~= b[1] or a[2] ~= b[2] or a[3] ~= b[3] then
					return true
				end
			end
			return false
		end)()
	)
	-- yapılamayacak iş görevi çıkmaz
	local full: QuestRules.Context =
		{ buses = 1, lines = Config.MAX_LINES, lineBuses = 5, canLevel = false, rate = 0, income = 0 }
	local onlyStop = true
	for day = 19000, 19100 do
		if QuestRules.pick(rules, 7, day, full)[3] ~= "stopUp" then
			onlyStop = false
		end
	end
	check("quests: impossible actions never picked", onlyStop)
	check(
		"quests: targets scale with fleet",
		QuestRules.target(rules, "pax", context) == 600
			and QuestRules.target(rules, "trips", context) == 90
			and QuestRules.target(rules, "earn", context) == 6000
			and QuestRules.target(rules, "line3", context) == options.LINE_BUSES
			and QuestRules.target(rules, "stopUp", context) == 1
	)
	local tiny: QuestRules.Context = { buses = 0, lines = 0, lineBuses = 0, canLevel = false, rate = 0, income = 0 }
	local huge: QuestRules.Context = { buses = 999, lines = 12, lineBuses = 9, canLevel = true, rate = 1e7, income = 0 }
	check(
		"quests: target bounds",
		QuestRules.target(rules, "pax", tiny) == options.PAX_MIN
			and QuestRules.target(rules, "trips", tiny) == options.TRIPS_MIN
			and QuestRules.target(rules, "earn", tiny) == options.EARN_MIN
			and QuestRules.target(rules, "pax", huge) == options.PAX_MAX
			and QuestRules.target(rules, "trips", huge) == options.TRIPS_MAX
	)
	check(
		"quests: readable rounding",
		QuestRules.target(
			rules,
			"earn",
			{ buses = 1, lines = 1, lineBuses = 1, canLevel = true, rate = 6789, income = 0 }
		) == 100000
	)
	local each, bonus = QuestRules.rewards(rules, 0)
	check("quests: base rewards", each == options.REWARD and bonus == options.BONUS, `{each} {bonus}`)
	each, bonus = QuestRules.rewards(rules, Config.DAILY_INCOME_STEP)
	check("quests: rewards scale like daily", each == options.REWARD * 2 and bonus == options.BONUS * 2)
	each, bonus = QuestRules.rewards(rules, 1e15)
	check(
		"quests: rewards capped",
		each == options.REWARD * (1 + options.MAX_BONUS) and bonus == options.BONUS * (1 + options.MAX_BONUS)
	)
	each = QuestRules.rewards(rules, 0 / 0)
	check("quests: junk income", each == options.REWARD)

	-- ilerleme, alım, gün dönümü
	local fixed: QuestRules.Context = { buses = 2, lines = 1, lineBuses = 1, canLevel = true, rate = 0, income = 0 }
	local state = QuestRules.generate(rules, 1001, 19700, fixed)
	state.list = {
		{ id = "pax", target = 200, progress = 0, reward = 1000, status = "active" },
		{ id = "trips", target = 30, progress = 0, reward = 1000, status = "active" },
		{ id = "line3", target = 3, progress = 0, reward = 1000, status = "active" },
	}
	check("quests: generated day", state.day == 19700 and state.bonus == options.BONUS and state.owed == 0)
	check("quests: junk amount ignored", #QuestRules.record(state, "pax", -5) == 0 and state.list[1].progress == 0)
	check("quests: line3 not counted", #QuestRules.record(state, "line3", 99) == 0 and state.list[3].progress == 0)
	QuestRules.record(state, "pax", 150)
	check("quests: progress", state.list[1].progress == 150 and state.list[1].status == "active")
	local done = QuestRules.record(state, "pax", 999)
	check("quests: done once, capped", #done == 1 and state.list[1].progress == 200 and state.list[1].status == "done")
	check("quests: no second completion", #QuestRules.record(state, "pax", 5) == 0)
	check("quests: claim active refused", QuestRules.claim(state, "trips") == nil)
	check("quests: bonus not ready", QuestRules.claim(state, QuestRules.BONUS_ID) == nil)
	check("quests: claim done", QuestRules.claim(state, "pax") == 1000 and state.list[1].status == "claimed")
	check("quests: claim twice refused", QuestRules.claim(state, "pax") == nil)
	check("quests: unknown id refused", QuestRules.claim(state, "nope") == nil)
	check("quests: line3 observes busiest line", #QuestRules.observe(state, 2) == 0 and state.list[3].progress == 2)
	check("quests: line3 done", #QuestRules.observe(state, 3) == 1 and state.list[3].status == "done")
	QuestRules.record(state, "trips", 30)
	check("quests: bonus unlocks when all done", state.bonusStatus == "done")
	check(
		"quests: pending counts done and bonus",
		QuestRules.pending(QuestRules.view(state)) == 3,
		tostring(QuestRules.pending(QuestRules.view(state)))
	)
	check("quests: claim bonus", QuestRules.claim(state, QuestRules.BONUS_ID) == options.BONUS)
	-- trips ve line3 alınmadı: ertesi gün "owed"a geçer (kendiliğinden ödenmez)
	local nextDay = QuestRules.roll(rules, state, 1001, 19701, fixed)
	check("quests: roll keeps unclaimed as owed", nextDay.owed == 2000 and nextDay.day == 19701, tostring(nextDay.owed))
	check("quests: old state all claimed", state.list[2].status == "claimed" and state.list[3].status == "claimed")
	check("quests: new day fresh", #nextDay.list == 3 and nextDay.list[1].progress == 0)
	local later = QuestRules.roll(rules, nextDay, 1001, 19702, fixed)
	check("quests: owed carries over", later.owed == 2000)
	check("quests: pending counts owed", QuestRules.pending(QuestRules.view(later)) == 1)
	check("quests: claim owed", QuestRules.claim(later, QuestRules.OWED_ID) == 2000 and later.owed == 0)
	check("quests: owed claimed once", QuestRules.claim(later, QuestRules.OWED_ID) == nil)
	QuestRules.complete(later)
	check("quests: complete marks all", later.bonusStatus == "done" and later.list[1].status == "done")
	local old = QuestRules.view(nextDay)
	local new = QuestRules.view(nextDay)
	new.list[1].status = "done"
	check("quests: newly done", #QuestRules.newlyDone(old, new) == 1 and #QuestRules.newlyDone(nil, new) == 0)
	new.day += 1
	check("quests: no toast on new day", #QuestRules.newlyDone(old, new) == 0)

	-- kayıttan okuma: bilinmeyen, yinelenen, fazla görev düşer; değerler sınırlı
	local cleaned = QuestRules.sanitize({
		day = 19700.7,
		list = {
			{ id = "pax", target = 100, progress = 500, reward = 1000, status = "done" },
			{ id = "pax", target = 1, progress = 1, reward = 9, status = "done" },
			{ id = "hack", target = 1, progress = 1, reward = 1e9, status = "done" },
			{ id = "earn", target = -5, progress = "x", reward = 0 / 0, status = "weird" },
			{ id = "trips", target = 10, progress = 3, reward = 1000, status = "active" },
			{ id = "stopUp", target = 1, progress = 0, reward = 1000, status = "active" },
			"junk",
		},
		bonus = 1e30,
		bonusStatus = "claimed",
		owed = -40,
	})
	check("quests: sanitize bounds list", #cleaned.list == 3 and cleaned.day == 19700)
	check(
		"quests: sanitize values",
		cleaned.list[1].progress == 100
			and cleaned.list[2].id == "earn"
			and cleaned.list[2].target == 1
			and cleaned.list[2].progress == 0
			and cleaned.list[2].reward == 0
			and cleaned.list[2].status == "active"
			and cleaned.list[3].id == "trips"
	)
	check("quests: sanitize totals", cleaned.bonus == 1e15 and cleaned.owed == 0 and cleaned.bonusStatus == "claimed")
	local empty = QuestRules.sanitize({ day = 19700, list = {}, owed = 3000, bonusStatus = "done" })
	check("quests: empty list → rebuild", empty.day == 0 and empty.owed == 3000 and empty.bonusStatus == "active")
	check("quests: sanitize junk", QuestRules.sanitize("x").day == 0 and #QuestRules.sanitize(nil).list == 0)
	check("quests: normalize client view", #QuestRules.normalize({ list = { { id = "pax", target = 5 } } }).list == 1)

	-- haftalık sıralama (Util/Weekly)
	local weekly: WeeklyRules.Rules = Config :: any
	local monday = WeeklyRules.weekOf(1700000000) -- Salı 14 Kasım 2023 → Pazartesi 13 Kasım
	check("weekly: week of a tuesday", monday == 19674, tostring(monday))
	check("weekly: monday 00:00 starts the week", WeeklyRules.weekOf(19674 * 86400) == 19674)
	check("weekly: sunday 23:59 still same week", WeeklyRules.weekOf(19681 * 86400 - 1) == 19674)
	check("weekly: next monday", WeeklyRules.weekOf(19681 * 86400) == 19681 and WeeklyRules.previous(19681) == 19674)
	check("weekly: junk time", WeeklyRules.weekOf(0 / 0) <= 0 and WeeklyRules.weekOf(-5) <= 0)
	local y, m, d = WeeklyRules.date(19674)
	check("weekly: date", y == 2023 and m == 11 and d == 13, `{y}-{m}-{d}`)
	y, m, d = WeeklyRules.date(0)
	check("weekly: epoch date", y == 1970 and m == 1 and d == 1)
	y, m, d = WeeklyRules.date(11016) -- 29 Şubat 2000
	check("weekly: leap day", y == 2000 and m == 2 and d == 29, `{y}-{m}-{d}`)
	check(
		"weekly: store name",
		WeeklyRules.storeName(weekly, 19674) == Config.WEEKLY.STORE_PREFIX .. "20231113"
			and #WeeklyRules.storeName(weekly, 19674) <= 50
	)
	check("weekly: ends at next monday", WeeklyRules.endsAt(19674) == 19681 * 86400)
	local week = WeeklyRules.default()
	local oldWeek, oldEarned = WeeklyRules.roll(week, 19674)
	check("weekly: first roll", oldWeek == nil and oldEarned == 0 and week.week == 19674 and week.check == 0)
	WeeklyRules.add(week, 1234.9)
	WeeklyRules.add(week, -50)
	WeeklyRules.add(week, 0 / 0)
	check("weekly: add", week.earned == 1234, tostring(week.earned))
	check("weekly: same week no roll", WeeklyRules.roll(week, 19674) == nil)
	oldWeek, oldEarned = WeeklyRules.roll(week, 19681)
	check("weekly: roll returns last week", oldWeek == 19674 and oldEarned == 1234 and week.earned == 0)
	check("weekly: check set", week.check == 19674)
	check("weekly: not due before grace", not WeeklyRules.due(weekly, week, 19681 * 86400 + 5))
	check("weekly: due after grace", WeeklyRules.due(weekly, week, 19681 * 86400 + Config.WEEKLY.GRACE_SECONDS))
	WeeklyRules.resolve(week, 19674)
	check("weekly: resolved", week.check == 0 and week.rewarded == 19674)
	check("weekly: resolved not due", not WeeklyRules.due(weekly, week, 1e10))
	local idle = WeeklyRules.sanitize({ week = 19674, earned = 0, check = 0, rewarded = 0 })
	WeeklyRules.roll(idle, 19681)
	check("weekly: no income no check", idle.check == 0)
	local cleanWeek = WeeklyRules.sanitize({ week = "x", earned = 1e30, check = -1, rewarded = 19674.5 })
	check(
		"weekly: sanitize",
		cleanWeek.week == 0 and cleanWeek.earned == 1e15 and cleanWeek.check == 0 and cleanWeek.rewarded == 19674
	)
	check("weekly: sanitize adds prior", cleanWeek.prior == 0 and WeeklyRules.default().prior == 0)
	-- A haftasında ilk 10; hafta oyun sırasında döner (A bakılmadı), B'de biraz kazanıp çıkar, C'de girer: A düşmez
	local chain = WeeklyRules.default()
	WeeklyRules.roll(chain, 19674)
	WeeklyRules.add(chain, 900)
	WeeklyRules.roll(chain, 19681)
	WeeklyRules.add(chain, 50)
	WeeklyRules.roll(chain, 19688)
	check(
		"weekly: unresolved older week kept",
		chain.prior == 19674 and chain.check == 19681 and WeeklyRules.pending(chain) == 19674,
		`prior {chain.prior} check {chain.check}`
	)
	check("weekly: older week due first", WeeklyRules.due(weekly, chain, 19688 * 86400 + 60))
	WeeklyRules.resolve(chain, WeeklyRules.pending(chain))
	check(
		"weekly: older resolved, newer still pending",
		chain.prior == 0 and chain.rewarded == 19674 and WeeklyRules.pending(chain) == 19681
	)
	check("weekly: newer not due inside grace", not WeeklyRules.due(weekly, chain, 19688 * 86400 + 60))
	check("weekly: newer due after grace", WeeklyRules.due(weekly, chain, 19688 * 86400 + Config.WEEKLY.GRACE_SECONDS))
	WeeklyRules.resolve(chain, WeeklyRules.pending(chain))
	check(
		"weekly: each week resolved once",
		chain.check == 0 and chain.prior == 0 and chain.rewarded == 19681 and not WeeklyRules.due(weekly, chain, 1e10)
	)
	WeeklyRules.roll(chain, 19695)
	check("weekly: resolved week not checked again", chain.check == 0 and chain.prior == 0)
	-- üçüncü bakılmamış hafta: sınır iki, en eskisi düşer
	local three = WeeklyRules.default()
	for index, w in { 19674, 19681, 19688 } do
		WeeklyRules.roll(three, w)
		WeeklyRules.add(three, 10 * index)
	end
	WeeklyRules.roll(three, 19695)
	check("weekly: at most two pending", three.prior == 19681 and three.check == 19688)
	local merged = WeeklyRules.merge(
		{ { userId = 1, amount = 500 }, { userId = 2, amount = 900 }, { userId = 3, amount = 0 } },
		{ { userId = 1, amount = 700 }, { userId = 4, amount = 900 }, { userId = 2, amount = 100 } }
	)
	check(
		"weekly: merge keeps max, drops zero, sorts",
		#merged == 3
			and merged[1].userId == 2
			and merged[2].userId == 4
			and merged[3].userId == 1
			and merged[3].amount == 700
	)
	check("weekly: rank on board", WeeklyRules.rank(weekly, merged, 4, 900) == 2)
	check("weekly: rank off board", WeeklyRules.rank(weekly, merged, 9, 800) == 3)
	check("weekly: no income no rank", WeeklyRules.rank(weekly, merged, 9, 0) == 0)
	local full100: { WeeklyRules.Entry } = {}
	for index = 1, Config.WEEKLY.RANKED do
		table.insert(full100, { userId = index, amount = 100000 - index })
	end
	check("weekly: below a full board → 100+", WeeklyRules.rank(weekly, full100, 5000, 5) == 0)
	check("weekly: inside a full board", WeeklyRules.rank(weekly, full100, 5000, 99950) == 51)
	check(
		"weekly: rewards",
		WeeklyRules.reward(weekly, 1, 0) == Config.WEEKLY.REWARDS[1]
			and WeeklyRules.reward(weekly, 10, 0) == Config.WEEKLY.REWARDS[10]
			and WeeklyRules.reward(weekly, 11, 0) == 0
			and WeeklyRules.reward(weekly, 0, 0) == 0
			and WeeklyRules.reward(weekly, 1, Config.DAILY_INCOME_STEP) == Config.WEEKLY.REWARDS[1] * 2
	)
	check("weekly: top 10 rewarded", #Config.WEEKLY.REWARDS == Config.WEEKLY.TOP)
	local card = WeeklyRules.normalize({
		top = {
			{ name = "A", amount = 5, me = true },
			{ name = string.rep("x", 65), amount = 1 },
			{ name = "B", amount = -3 },
			7,
		},
		rank = 4,
		mine = 99.5,
	})
	check(
		"weekly: normalize",
		#card.top == 2 and card.top[1].me and card.top[2].amount == 0 and card.rank == 4 and card.mine == 99
	)
	local many = {}
	for index = 1, 30 do
		table.insert(many, { name = `P{index}`, amount = index })
	end
	check("weekly: normalize bounds rows", #WeeklyRules.normalize({ top = many }).top == 10)

	-- kod kutusu (Util/Codes)
	check(
		"codes: normalize",
		CodeRules.normalize(" otobus ") == "OTOBUS"
			and CodeRules.normalize("Imparator") == "IMPARATOR"
			and CodeRules.normalize("\u{130}MPARATOR") == "IMPARATOR"
			and CodeRules.normalize("\u{131}mparator") == "IMPARATOR"
			and CodeRules.normalize("o t o b u s") == "OTOBUS"
	)
	check(
		"codes: normalize refuses junk",
		CodeRules.normalize("") == nil
			and CodeRules.normalize("   ") == nil
			and CodeRules.normalize("OTO-BUS") == nil
			and CodeRules.normalize(string.rep("A", 21)) == nil
			and CodeRules.normalize(5) == nil
			and CodeRules.normalize("ÖTOBÜS") == nil
	)
	local defs: { [string]: CodeRules.Def } = {
		OTOBUS = { money = 5000 },
		IMPARATOR = { boostMinutes = 15 },
		OLD = { money = 1, expires = 1000 },
		mixed = { money = 2 },
	}
	local used: { string } = {}
	local status, def = CodeRules.check(defs, used, "OTOBUS", 500)
	check("codes: ok", status == "ok" and def ~= nil and def.money == 5000)
	check("codes: unknown", (CodeRules.check(defs, used, "NOPE", 500)) == "unknown")
	check("codes: expired", (CodeRules.check(defs, used, "OLD", 1001)) == "expired")
	check("codes: not yet expired", (CodeRules.check(defs, used, "OLD", 1000)) == "ok")
	check("codes: config key case-insensitive", (CodeRules.check(defs, used, "MIXED", 0)) == "ok")
	CodeRules.remember(used, "OTOBUS", 3)
	CodeRules.remember(used, "OTOBUS", 3)
	check("codes: used", (CodeRules.check(defs, used, "OTOBUS", 500)) == "used" and #used == 1)
	for _, code in { "A1", "A2", "A3" } do
		CodeRules.remember(used, code, 3)
	end
	check("codes: remember bounded, oldest dropped", #used == 3 and used[1] == "A1" and not table.find(used, "OTOBUS"))
	local saved = CodeRules.sanitize({ "otobus", "OTOBUS", 5, "bad-code", "x2", "X3", "X4" }, 3)
	check("codes: sanitize", #saved == 3 and saved[1] == "X2" and saved[3] == "X4", table.concat(saved, ","))
	check("codes: sanitize junk", #CodeRules.sanitize("x", 3) == 0)
	check("codes: status", CodeRules.status("used") == "used" and CodeRules.status("hack") == nil)
	check(
		"codes: seeded codes",
		Config.CODES.OTOBUS ~= nil
			and Config.CODES.OTOBUS.money == 1500
			and Config.CODES.IMPARATOR ~= nil
			and Config.CODES.IMPARATOR.boostMinutes == 5
			and Config.CODES.OTOBUS.expires == nil
			and Config.CODES.IMPARATOR.expires == nil
	)
	check(
		"codes: config keys valid",
		(function()
			for key in Config.CODES do
				if CodeRules.normalize(key) ~= key then
					return false
				end
			end
			return true
		end)()
	)
	check("codes: kept bound", Config.CODES_KEPT >= 10 and Config.CODES_KEPT <= 200)

	-- metinler iki dilde
	for _, key in { "QuestClaimed", "QuestBonusClaimed", "QuestOwedClaimed", "WeeklyReward" } do
		check(`strings TR/EN: {key}`, (Strings.tr :: any)[key] ~= nil and (Strings.en :: any)[key] ~= nil)
	end
end

print(`{count - failures}/{count} test geçti`)
if failures > 0 then
	error(`{failures} test başarısız`)
end
