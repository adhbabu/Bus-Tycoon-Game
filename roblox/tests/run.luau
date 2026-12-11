--!strict
-- Saf modüllerin testleri (Roblox'suz, düz Luau): luau tests/run.luau
-- Para hesapları, yol ağı, hat demeti, ortak harita iletisi, şehir planı ve biçimler. Hata olursa sıfırdan farklı çıkış koduyla biter.

local RoadGraph = require("../src/shared/Util/RoadGraph")
local LineBundle = require("../src/shared/Util/LineBundle")
local Economy = require("../src/shared/Util/Economy")
local Format = require("../src/shared/Util/Format")
local CityCodec = require("../src/shared/Util/CityCodec")
local PathFinder = require("../src/shared/Util/PathFinder")
local TutorialFlow = require("../src/shared/Util/TutorialFlow")
local LineMapCodec = require("../src/shared/Util/LineMapCodec")
local City = require("../src/shared/Data/Istanbul")

-- Sunucudaki veri parçaları (base64 dizgeleri): Graph1…, Land1…, Build1…
local CHUNKS: { [string]: { string } } = {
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
}

local function requireChunk(kind: string, index: number): string
	return assert(CHUNKS[kind][index], `veri parçası yok: {kind}{index}`)
end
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
check("money", Format.money(12500) == "12.500 TL")
check("compact small", Format.compact(950) == "950 TL", Format.compact(950))
check("compact thousands", Format.compact(12500) == "12,5 B TL", Format.compact(12500))
check("compact million", Format.compact(3400000) == "3,4 Mn TL", Format.compact(3400000))
check("compact billion", Format.compact(2e9) == "2 Mr TL", Format.compact(2e9))
check(
	"duration",
	Format.duration(75) == "1 dk 15 sn" and Format.duration(40) == "40 sn" and Format.duration(120) == "2 dk"
)

-- İngilizce biçimler
check("thousands en", Format.thousands(1234567, "en") == "1,234,567")
check("money en", Format.money(12500, "en") == "12,500 TL")
check("compact en", Format.compact(12500, "en") == "12.5K TL" and Format.compact(3400000, "en") == "3.4M TL")
check("compact en billion", Format.compact(2e9, "en") == "2B TL")
check("duration en", Format.duration(75, "en") == "1 min 15 s" and Format.duration(40, "en") == "40 s")
check("default stays tr", Format.money(1000) == "1.000 TL")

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
end

-- ---------------------------------------------------------------- Economy
local rules = Config :: any
check("fare grows with distance", Economy.fare(rules, 400) > Economy.fare(rules, 100))
check("fare at 400 studs = 16 TL", near(Economy.fare(rules, 400), 16))
check("trip income", Economy.tripIncome(rules, 400, 12, 1) == 192)
check("trip income doubled", Economy.tripIncome(rules, 400, 12, 2) == 384)
check("trip income never negative", Economy.tripIncome(rules, 400, -5, 1) == 0)
check("line fee", Economy.lineFee(rules, 400) == 500)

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
	local clamped = LineMapCodec.decode(
		LineMapCodec.encode({ positions = { 3, 9000, 0.3, 4, -9000, -0.1 }, owners = {} })
	)
	check(
		"linemap position clamp",
		clamped ~= nil
			and sameNodes(clamped.positions, { 3, 8191.75, 0.25, 4, -8192, 0 }),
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

-- ---------------------------------------------------------------- Şehir verisi (gerçek İstanbul haritası)
do
	local meta = City
	local graphChunks: { string } = {}
	for i = 1, meta.graphChunks do
		graphChunks[i] = requireChunk("Graph", i)
	end
	local graph = CityCodec.graph(CityCodec.decode(graphChunks))
	check("graph node count", graph.nodeCount == meta.nodeCount, `{graph.nodeCount}`)
	check("graph edge count", graph.edgeCount == meta.edgeCount, `{graph.edgeCount}`)
	local inside = true
	for i = 1, graph.nodeCount do
		if graph.x[i] < meta.minX or graph.x[i] > meta.maxX or graph.z[i] < meta.minZ or graph.z[i] > meta.maxZ then
			inside = false
		end
	end
	check("graph nodes inside bounds", inside)
	local validEdges = true
	for i = 1, graph.edgeCount do
		local a, b = graph.a[i], graph.b[i]
		if a < 1 or a > graph.nodeCount or b < 1 or b > graph.nodeCount or a == b or graph.flags[i] % 4 > 2 then
			validEdges = false
		end
	end
	check("graph edges valid", validEdges)

	local landChunks: { string } = {}
	for i = 1, meta.landChunks do
		landChunks[i] = requireChunk("Land", i)
	end
	local land = CityCodec.cells(CityCodec.decode(landChunks), 3, meta.cols, meta.rows)
	check("land size", buffer.len(land) == meta.cols * meta.rows)
	local water = 0
	for i = 0, buffer.len(land) - 1 do
		if buffer.readu8(land, i) == 6 then
			water += 1
		end
	end
	local share = water / buffer.len(land)
	check("land has sea (5–40%)", share > 0.05 and share < 0.4, `{share}`)

	local buildChunks: { string } = {}
	for i = 1, meta.buildChunks do
		buildChunks[i] = requireChunk("Build", i)
	end
	local buildings = CityCodec.cells(CityCodec.decode(buildChunks), 4, meta.cols, meta.rows)
	check("buildings size", buffer.len(buildings) == meta.cols * meta.rows)

	-- Duraklar ve garajlar: düğümler geçerli, konum düğümle aynı, kimlikler tekil
	local seen: { [string]: boolean } = {}
	for _, stop in meta.stops do
		check(`stop {stop.id} unique`, not seen[stop.id])
		seen[stop.id] = true
		local node = stop.node
		local ok = node >= 1 and node <= graph.nodeCount
		check(`stop {stop.id} node`, ok and near(graph.x[node], stop.x, 0.3) and near(graph.z[node], stop.z, 0.3))
		check(`stop {stop.id} weight`, stop.weight > 0 and stop.weight <= 1)
	end
	check("110 stops", #meta.stops == 110, `{#meta.stops}`)
	check("16 depots", #meta.depots == 16, `{#meta.depots}`)

	-- Yol bulma: her durak ve her garaj ilk duraktan ulaşılır; uzunluk kuş uçuşundan kısa olamaz
	local finder = PathFinder.new(graph, { 1, 1.15, 1.4 })
	local first = meta.stops[1]
	for _, stop in meta.stops do
		if stop.id ~= first.id then
			local path, length = PathFinder.path(finder, first.node, stop.node)
			local straight = math.sqrt((stop.x - first.x) ^ 2 + (stop.z - first.z) ^ 2)
			check(
				`route {first.id} → {stop.id}`,
				path ~= nil and length >= straight - 1 and length < straight * 4 + 200,
				`{length}`
			)
		end
	end
	for _, depot in meta.depots do
		check(`depot {depot.index} index`, meta.depots[depot.index] == depot)
		local path = PathFinder.path(finder, depot.node, first.node)
		check(`depot {depot.index} reachable`, path ~= nil)
		local dir = math.sqrt(depot.dirX ^ 2 + depot.dirZ ^ 2)
		check(`depot {depot.index} direction`, near(dir, 1, 0.02))
	end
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

print(`{count - failures}/{count} test geçti`)
if failures > 0 then
	error(`{failures} test başarısız`)
end
