--!strict
-- Saf modüllerin testleri (Roblox'suz, düz Luau): luau tests/run.luau
-- Para hesapları, yol ağı, şehir planı ve biçimler. Hata olursa sıfırdan farklı çıkış koduyla biter.

local RoadGraph = require("../src/shared/Util/RoadGraph")
local Economy = require("../src/shared/Util/Economy")
local Format = require("../src/shared/Util/Format")
local CityLayout = require("../src/shared/CityLayout")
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
check("fare at 400 studs ≈ 10 TL", near(Economy.fare(rules, 400), 10))
check("trip income", Economy.tripIncome(rules, 400, 12, 1) == 120)
check("trip income doubled", Economy.tripIncome(rules, 400, 12, 2) == 240)
check("trip income never negative", Economy.tripIncome(rules, 400, -5, 1) == 0)
check("line fee", Economy.lineFee(rules, 400) == 700)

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

-- ---------------------------------------------------------------- CityLayout
do
	local net = CityLayout.buildNetwork(RoadGraph)
	local graph = net.graph
	check(
		"all stops in network",
		(function()
			for _, stop in CityLayout.STOPS do
				if not net.stops[stop.id] then
					return false
				end
			end
			return true
		end)()
	)
	-- Durak ve garaj kapıları farklı yol parçalarında
	local used: { [string]: boolean } = {}
	local function key(a: { number }, b: { number }): string
		local k1, k2 = `{a[1]},{a[2]}`, `{b[1]},{b[2]}`
		return if k1 < k2 then k1 .. "|" .. k2 else k2 .. "|" .. k1
	end
	for _, stop in CityLayout.STOPS do
		local k = key(stop.a, stop.b)
		check(`stop {stop.id} unique edge`, not used[k])
		used[k] = true
		check(`stop {stop.id} adjacent`, math.abs(stop.a[1] - stop.b[1]) + math.abs(stop.a[2] - stop.b[2]) == 1)
	end
	for _, garage in CityLayout.GARAGES do
		local k = key(garage.a, garage.b)
		check(`garage {garage.index} unique edge`, not used[k])
		used[k] = true
	end
	-- Her garajdan her durağa yol var
	for _, garage in CityLayout.GARAGES do
		for _, stop in CityLayout.STOPS do
			local path = RoadGraph.shortestPath(graph, net.garages[garage.index], net.stops[stop.id])
			check(`garage {garage.index} → {stop.id}`, path ~= nil)
		end
	end
	-- Garaj arsaları şehrin dışında ve birbirinden ayrı
	for _, garage in CityLayout.GARAGES do
		local x, z = CityLayout.garagePlot(garage)
		check(
			`garage {garage.index} outside city`,
			math.max(math.abs(x), math.abs(z)) > CityLayout.HALF + CityLayout.ROAD / 2
		)
		check(`garage {garage.index} not in sea`, z < CityLayout.SHORE_Z)
		for _, other in CityLayout.GARAGES do
			if other.index > garage.index then
				local ox, oz = CityLayout.garagePlot(other)
				local apart = math.max(math.abs(ox - x), math.abs(oz - z))
				check(`garages {garage.index}/{other.index} apart`, apart >= CityLayout.GARAGE_SIZE)
			end
		end
	end
	-- Yönlü seferler (sunucu Lib/Network ile aynı kural): her durak çiftinde, duraktan ileri (b ucu) çıkıp
	-- hedefe a ucundan, iki durağın içinden geçmeden ulaşılabilir; garajlardan da her durağın a ucuna yol var.
	for _, from in CityLayout.STOPS do
		local s1, e1 = net.stops[from.id], net.stopEnds[from.id]
		check(`stop {from.id} ends`, e1 ~= nil and e1.a ~= e1.b)
		for _, to in CityLayout.STOPS do
			if to.id ~= from.id then
				local s2, e2 = net.stops[to.id], net.stopEnds[to.id]
				local ok = e1.b == e2.a
					or RoadGraph.shortestPath(graph, e1.b, e2.a, { [s1] = true, [s2] = true }) ~= nil
				check(`directed {from.id} → {to.id}`, ok)
			end
		end
		for _, garage in CityLayout.GARAGES do
			local gate = net.gates[garage.index]
			local ok = gate == e1.a or RoadGraph.shortestPath(graph, gate, e1.a, { [s1] = true }) ~= nil
			check(`garage {garage.index} → {from.id} a-end`, ok)
		end
	end
	-- Tipik hat uzunluğu dengede varsayılan aralıkta
	local a = net.stops["kadikoy"]
	local b = net.stops["taksim"]
	local path = assert(RoadGraph.shortestPath(graph, a, b))
	local len = RoadGraph.length(RoadGraph.polyline(graph, path))
	check("typical line length 200–900", len > 200 and len < 900, tostring(len))
end

print(`{count - failures}/{count} test geçti`)
if failures > 0 then
	error(`{failures} test başarısız`)
end
