--!nocheck
-- Canlandırma denemesi: oyunun sunucu ve istemci kodunu sahte Roblox (tests/sim/Roblox.luau) üstünde çalıştırır.
--   python3 tools/sim_bundle.py && luau tests/sim/main.luau
-- Adımlar: sunucu açılışı (dünya kurulur) → dünya ve yol ağı denetimleri → oyuncu katılır, istemci açılır →
-- hat açma, araç alma, sefer ve gelir → kayıt ve yeniden giriş → sunucu dolunca davranış → düğme taraması.
-- Çıktı: denetim satırları (✓/✗), sonunda parça ve arazi dökümü ("P|", "T…|" satırları; tools/render_sim.py okur).

local Sim = require("./Roblox")
local Dump = require("./Dump")
local tree = require("./gen/tree")

local Types = Sim.Types
local vec3 = Types.vec3

Sim.setMainThread(coroutine.running())

local passed, failed = 0, 0
local failures = {}

local function check(name, condition, detail)
	if condition then
		passed += 1
		print("  ✓ " .. name)
	else
		failed += 1
		local text = name .. (if detail then " — " .. tostring(detail) else "")
		table.insert(failures, text)
		print("  ✗ " .. text)
	end
	return condition
end

local function section(title)
	print("")
	print("== " .. title)
end

-- fn'i belirtilen tarafta çalıştırır; bitene kadar zamanı ilerletir. Hata olursa denetim düşer.
local function runIn(realm, title, fn, maxFrames)
	local before = #Sim.errors
	local co = Sim.run(realm, fn)
	local done = Sim.settle({ { co = co } }, maxFrames or 3000)
	Sim.flush()
	local ok = done and #Sim.errors == before
	if not ok then
		check(
			title,
			false,
			if not done then "bitmedi (bekliyor)" else Sim.errors[#Sim.errors]:match("^[^\n]*") or "hata"
		)
	end
	return ok
end

local startedAt = os.clock()

section("Kurulum")
Sim.build(tree)
local game = Sim.game
local workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:FindFirstChild("Shared")
check("ReplicatedStorage.Shared var", Shared ~= nil)

-- Ortak City modülü sunucunun şehrini (ReplicatedStorage "CityId") bekler: açılıştan sonra yüklenir. Arazi ızgarası
-- açılıştan önce kurulur; sınırları herkese açık sunucunun şehrinin (İstanbul) özet verisinden okunur.
local City, Config, Sounds, Cities, bootMeta
runIn("server", "ortak modüller yüklendi", function()
	Config = Sim.require("server", Shared.Config)
	Sounds = Sim.require("server", Shared.Sounds)
	Cities = Sim.require("server", Shared.Cities)
	local data = game:GetService("ServerScriptService").Server.Data
	bootMeta = Sim.require("server", data[Cities.get(Cities.DEFAULT).folder].Meta)
end)
if not bootMeta then
	error("Şehir verisi yüklenemedi; deneme sürdürülemez")
end
-- Deneme tek başlangıç şehriyle yürür: yeni oyuncular seçim kartı görmeden varsayılan şehirde başlar. Gerçek başlangıç
-- listesi (bütün şehirler) şehir açılış denemelerinde (boot.luau) sınanır; çok şehirli seçim aşağıda ("Başlangıç şehri
-- seçimi") geçici bir ikinci şehirle denenir.
table.clear(Cities.START)
table.insert(Cities.START, Cities.DEFAULT)
-- Gerçek rozet numaraları denemenin başında saklanır ve kapatılır: rozetler aşağıda ("Davet, grup ve rozetler")
-- deneme numaralarıyla sınanır; öncesindeki bölümler rozetsiz yürür.
local REAL_BADGES = Config.BADGES
Config.BADGES = table.freeze({ welcome = 0, firstLine = 0, millionaire = 0, firstRebirth = 0, worldTraveler = 0 })
-- "Yoğun saat" kendiliğinden başlamasın: rastgele 2x yolcu öteki bölümlerin sayılarını bozmasın. Olay kendi bölümünde
-- ("Yoğun saat, hepsini ayarla ve bildirimler") kısa ayarlarla sınanır.
Config.RUSH = table.freeze({ INTERVAL = 1e7, JITTER = 0, DURATION = 180, FACTOR = 2, RETRY = 1e7 })
-- ses dosyalarının uzunlukları (gerçekte Sound.TimeLength; yüklenen dosyalarla aynı, tools/make_sounds.py yazar)
if Sounds then
	local spriteUri, musicUri = Sounds.uri(Sounds.SPRITE_ID), Sounds.uri(Sounds.MUSIC_ID)
	if spriteUri then
		Sim.audioLengths[spriteUri] = Sounds.SPRITE_LENGTH
	end
	if musicUri then
		Sim.audioLengths[musicUri] = Sounds.MUSIC_LENGTH
	end
end
Sim.terrainGrid(bootMeta.minX, bootMeta.minZ, bootMeta.cols, bootMeta.rows, bootMeta.cell)
check(
	"istemcide şehir verisi yok (açılıştan önce)",
	Shared:FindFirstChild("Data") == nil and ReplicatedStorage:FindFirstChild(Cities.META_NAME) == nil
)

-- ---------------------------------------------------------------- sunucu açılışı
section("Sunucu açılışı")
local bootStart = os.clock()
local serverThreads = Sim.startServer()
check("sunucu betiği bulundu", #serverThreads > 0, "ServerScriptService altında Script yok")
local bootDone, bootFrames = Sim.settle(serverThreads, 20000)
Sim.advance(2)
print(
	string.format(
		"  açılış: %d kare (%.1f sanal sn), %.1f gerçek sn",
		bootFrames,
		bootFrames / 30,
		os.clock() - bootStart
	)
)
check("sunucu açılışı tamamlandı", bootDone, "betik hâlâ bekliyor")
check("sunucu açılışında hata yok", #Sim.errors == 0, Sim.errors[1])
check("açılış 20 sanal saniyeden kısa", bootFrames <= 600, `{bootFrames} kare`)

-- Sunucunun şehri: herkese açık sunucu varsayılan şehri çalıştırır; istemciye yalnız onun özeti gider
runIn("server", "şehir modülü yüklendi", function()
	City = Sim.require("server", Shared.City)
end)
if not City then
	error("Şehir modülü yüklenemedi; deneme sürdürülemez")
end
print(`  şehir: {City.NAME}, {#City.STOPS} durak, {#City.DEPOTS} garaj, {#City.LANDMARKS} simge yapı`)
check(
	"sunucunun şehri niteliği: varsayılan şehir",
	ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE) == Cities.DEFAULT and City.ID == Cities.DEFAULT,
	tostring(ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE))
)
do
	local metas, otherData = 0, 0
	for _, item in ReplicatedStorage:GetDescendants() do
		if item.ClassName == "ModuleScript" and item.Name == Cities.META_NAME then
			metas += 1
		end
		if item.Name == "Data" or item.Name == "Meta" or string.match(item.Name, "^Graph%d") then
			otherData += 1
		end
	end
	check(
		"istemciye tek şehir özeti gidiyor",
		metas == 1 and otherData == 0,
		`{metas} özet, {otherData} başka veri`
	)
end

local serverRoot = game:GetService("ServerScriptService"):FindFirstChild("Server")
local Systems = serverRoot and serverRoot:FindFirstChild("Systems")
local Lib = serverRoot and serverRoot:FindFirstChild("Lib")

-- ---------------------------------------------------------------- dünya
section("Dünya")
local city = workspace:FindFirstChild("City")
check("workspace.City var", city ~= nil)

local World, Network
if Systems and Systems:FindFirstChild("World") then
	runIn("server", "World modülü", function()
		World = Sim.require("server", Systems.World)
	end)
end
if Lib and Lib:FindFirstChild("Network") then
	runIn("server", "Network modülü", function()
		Network = Sim.require("server", Lib.Network)
	end)
end

if city then
	local stopsFolder = city:FindFirstChild("Stops")
	check("City.Stops var", stopsFolder ~= nil)
	if stopsFolder then
		local missing, badPrimary, badAttributes, untagged, far = {}, 0, 0, 0, 0
		for _, stop in City.STOPS do
			local model = stopsFolder:FindFirstChild(stop.id)
			if not model then
				table.insert(missing, stop.id)
				continue
			end
			local primary = model.PrimaryPart
			if not primary or primary.Name ~= "Platform" then
				badPrimary += 1
			elseif (vec3(primary.Position.X, 0, primary.Position.Z) - vec3(stop.x, 0, stop.z)).Magnitude > 16 then
				far += 1
			end
			if
				model:GetAttribute("StopId") ~= stop.id
				or model:GetAttribute("StopName") ~= stop.name
				or model:GetAttribute("Waiting") == nil
			then
				badAttributes += 1
			end
			if not model:HasTag("BusStop") then
				untagged += 1
			end
		end
		check(
			`{#City.STOPS} durağın modeli var`,
			#missing == 0,
			`eksik: {table.concat(missing, ", ", 1, math.min(#missing, 6))}`
		)
		check('durak modellerinde PrimaryPart "Platform"', badPrimary == 0, `{badPrimary} durakta yok`)
		check("durak platformu durağın yanında (≤ 16 birim)", far == 0, `{far} durak uzakta`)
		check("durak nitelikleri (StopId, StopName, Waiting)", badAttributes == 0, `{badAttributes} durakta eksik`)
		check('durak modelleri "BusStop" etiketli', untagged == 0, `{untagged} durak etiketsiz`)
	end

	local depotsFolder = city:FindFirstChild("Depots")
	check("City.Depots var", depotsFolder ~= nil)
	if depotsFolder then
		local missing, noLabel, badIndex = 0, 0, 0
		for index = 1, #City.DEPOTS do
			local model = depotsFolder:FindFirstChild("Depot" .. index)
			if not model then
				missing += 1
				continue
			end
			if model:GetAttribute("DepotIndex") ~= index then
				badIndex += 1
			end
			local label = model:FindFirstChild("OwnerLabel", true)
			if not label or label.ClassName ~= "TextLabel" then
				noLabel += 1
			end
		end
		check(`{#City.DEPOTS} garaj modeli var`, missing == 0, `{missing} eksik`)
		check("garajlarda DepotIndex niteliği", badIndex == 0, `{badIndex} garajda yanlış`)
		check('garaj tabelası (TextLabel "OwnerLabel")', noLabel == 0, `{noLabel} garajda yok`)
	end
end

if World then
	runIn("server", "World API denetimi", function()
		local wrongCount, outside, wrongHeight, wrongFacing = 0, 0, 0, 0
		for _, depot in City.DEPOTS do
			local slots = World.parkingSlots(depot.index)
			if type(slots) ~= "table" or #slots ~= 25 then
				wrongCount += 1
				continue
			end
			-- arsa: yol boyunca 32, derinlik 46; (dirX, dirZ) yola bakar
			local sideX, sideZ = -depot.dirZ, depot.dirX
			for _, slot in slots do
				local dx, dz = slot.X - depot.plotX, slot.Z - depot.plotZ
				local deep = dx * depot.dirX + dz * depot.dirZ
				local side = dx * sideX + dz * sideZ
				if math.abs(deep) > 23.5 or math.abs(side) > 16.5 then
					outside += 1
				end
				if math.abs(slot.Y - City.ROAD_Y) > 0.05 then
					wrongHeight += 1
				end
				local look = slot.LookVector
				if look.X * depot.dirX + look.Z * depot.dirZ < 0.7 then
					wrongFacing += 1
				end
			end
		end
		check("her garajda 25 park yeri", wrongCount == 0, `{wrongCount} garajda farklı`)
		check("park yerleri arsanın içinde", outside == 0, `{outside} yer dışarıda`)
		check("park yerleri yol yüksekliğinde", wrongHeight == 0, `{wrongHeight} yer farklı yükseklikte`)
		check("park yerleri yola bakıyor", wrongFacing == 0, `{wrongFacing} yer başka yöne bakıyor`)

		local noModel = 0
		for _, stop in City.STOPS do
			if not World.stopModel(stop.id) then
				noModel += 1
			end
		end
		check("World.stopModel her durağı buluyor", noModel == 0, `{noModel} durak bulunamadı`)

		World.setGarageOwner(1, "Deneme", Types.Color3.fromRGB(240, 120, 60))
		World.setGarageOwner(1, nil, nil)
		check("World.setGarageOwner çalışıyor", true)
	end)
end

-- sıradan yapılar: kâğıt grisi değil, hafif pastel (duvar) ve yumuşak kiremit (çatı) renginde; ama soluk kalır
-- (HSV doygunluğu en çok 0,45, parlaklık en az 0,6; neon ya da cam yok)
do
	local buildingsFolder = city and city:FindFirstChild("Buildings")
	local total, tinted, loud, tile, shiny = 0, 0, 0, 0, 0
	for _, part in (if buildingsFolder then buildingsFolder:GetDescendants() else {}) do
		if Sim.isA(part.ClassName, "BasePart") then
			total += 1
			local color = part.Color
			local high, low = math.max(color.R, color.G, color.B), math.min(color.R, color.G, color.B)
			local saturation = if high > 0 then (high - low) / high else 0
			if saturation > 0.12 then
				tinted += 1
			end
			if saturation > 0.45 or high < 0.6 then
				loud += 1
			end
			if part.Name == "Roof" and color.R > color.G + 0.1 and color.R > color.B + 0.15 then
				tile += 1
			end
			if part.Material == Types.Enum.Material.Neon or part.Material == Types.Enum.Material.Glass then
				shiny += 1
			end
		end
	end
	check(
		"yapılar hafif renkli (kâğıt grisi değil): en az %20'si pastel, kiremit çatılar var",
		total > 0 and tinted >= total * 0.2 and tile > 0,
		`{tinted}/{total} renkli, {tile} kiremit çatı`
	)
	check(
		"yapı renkleri soluk kalır (parlak / koyu yok, neon ve cam yok)",
		loud == 0 and shiny == 0,
		`{loud} canlı, {shiny} parlak`
	)
end

-- ---------------------------------------------------------------- garaj binası (seviyeye göre büyür)
-- World/Depots her garajın avlusuna "Building" modeli kurar (Level niteliği). Bina arsadan (yol boyunca ±16, içeri
-- ±23) taşmamalı, otobüs boyundan (BUS_CLEAR) alçak parçası park bölmelerine (her park yerinin ±5 × ±2,15'i)
-- girmemeli. Parçanın köşeleri garajın yerel (u: yola doğru, v: yan) çerçevesine çevrilip denetlenir.
local BAY_HALF_U, BAY_HALF_V, BUS_CLEAR, PLOT_U, PLOT_V = 5, 2.15, 6.5, 23.05, 16.05
local depotSlots = {}
local topBuildingParts = 0 -- en üst seviyedeki garaj binasının parçası (şehrin en kötü durum bütçesi için)
local function depotBuilding(index)
	local folder = city and city:FindFirstChild("Depots")
	local model = folder and folder:FindFirstChild("Depot" .. index)
	return model and model:FindFirstChild("Building")
end
local function buildingStats(index)
	local building = depotBuilding(index)
	local depot = City.DEPOTS[index]
	if not building or not depot then
		return nil
	end
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local ux, uz = depot.dirX / length, depot.dirZ / length
	local function plotUV(point)
		local dx, dz = point.X - depot.plotX, point.Z - depot.plotZ
		return dx * ux + dz * uz, -dx * uz + dz * ux
	end
	local bays = {}
	for _, slot in depotSlots[index] or {} do
		local u, v = plotUV(slot.Position)
		table.insert(bays, { u = u, v = v })
	end
	local stats = { level = building:GetAttribute("Level"), parts = 0, top = 0, outside = 0, onBays = 0, labels = 0 }
	stats.strays = {} -- taşan parçaların adları
	local label = nil
	for _, item in building:GetDescendants() do
		if item.ClassName == "TextLabel" and item.Name == "OwnerLabel" then
			stats.labels += 1
			label = item
		elseif Sim.isA(item.ClassName, "BasePart") then
			stats.parts += 1
			local cf, size = item.CFrame, item.Size
			local minU, maxU, minV, maxV = math.huge, -math.huge, math.huge, -math.huge
			local minY, maxY = math.huge, -math.huge
			for _, sx in { -0.5, 0.5 } do
				for _, sy in { -0.5, 0.5 } do
					for _, sz in { -0.5, 0.5 } do
						local point = cf:PointToWorldSpace(vec3(sx * size.X, sy * size.Y, sz * size.Z))
						local u, v = plotUV(point)
						minU, maxU = math.min(minU, u), math.max(maxU, u)
						minV, maxV = math.min(minV, v), math.max(maxV, v)
						minY, maxY = math.min(minY, point.Y), math.max(maxY, point.Y)
					end
				end
			end
			stats.top = math.max(stats.top, maxY - City.ROAD_Y)
			if minU < -PLOT_U or maxU > PLOT_U or minV < -PLOT_V or maxV > PLOT_V then
				stats.outside += 1
				table.insert(stats.strays, `{item.Name} (arsa dışı)`)
			end
			if minY - City.ROAD_Y < BUS_CLEAR then
				for _, bay in bays do
					local inU = minU < bay.u + BAY_HALF_U - 0.05 and maxU > bay.u - BAY_HALF_U + 0.05
					if inU and minV < bay.v + BAY_HALF_V - 0.05 and maxV > bay.v - BAY_HALF_V + 0.05 then
						stats.onBays += 1
						table.insert(stats.strays, `{item.Name} (park bölmesinde)`)
						break
					end
				end
			end
		end
	end
	stats.label = label
	return stats
end

if World and city then
	runIn("server", "garaj binası seviyeleri", function()
		for _, depot in City.DEPOTS do
			depotSlots[depot.index] = World.parkingSlots(depot.index)
		end
		local worldFolder = serverRoot and serverRoot:FindFirstChild("World")
		local depotsModule = worldFolder and worldFolder:FindFirstChild("Depots")
		local Depots = depotsModule and Sim.require("server", depotsModule)
		local levels = #Config.GARAGE_LEVELS
		check(
			"garaj binası seviye sayısı = Config.GARAGE_LEVELS",
			Depots ~= nil and Depots.LEVELS == levels,
			`{Depots and Depots.LEVELS} bina, {levels} seviye`
		)
		local first = buildingStats(1)
		check("boş garaj 1. seviye binada", first ~= nil and first.level == 1, first and tostring(first.level))
		local previous = nil
		local wrongLevel, notGrowing, outside, onBays, badLabel, heavy = {}, {}, 0, 0, 0, 0
		local strays = {}
		for level = 1, levels do
			World.setGarageLevel(1, level)
			local stats = buildingStats(1)
			if not stats or stats.level ~= level then
				table.insert(wrongLevel, level)
				continue
			end
			print(
				string.format(
					"  %d. seviye %s / %s: %d parça, %.1f yükseklik",
					level,
					Config.GARAGE_LEVELS[level].name,
					Config.GARAGE_LEVELS[level].nameEn,
					stats.parts,
					stats.top
				)
			)
			if previous and (stats.parts <= previous.parts or stats.top <= previous.top) then
				table.insert(notGrowing, level)
			end
			outside += stats.outside
			onBays += stats.onBays
			for _, name in stats.strays do
				table.insert(strays, `{level}. seviye {name}`)
			end
			if stats.labels ~= 1 then
				badLabel += 1
			end
			if stats.parts > 80 then
				heavy += 1
			end
			if level == levels then
				topBuildingParts = stats.parts
			end
			previous = stats
		end
		check("her seviyenin binası kuruldu (Level niteliği)", #wrongLevel == 0, table.concat(wrongLevel, ","))
		check("bina her seviyede büyüyor (parça ve yükseklik)", #notGrowing == 0, table.concat(notGrowing, ","))
		local strayText = table.concat(strays, ", ", 1, math.min(#strays, 6))
		check("bina arsanın içinde", outside == 0, `{outside} parça taşıyor: {strayText}`)
		check("bina park bölmelerine girmiyor", onBays == 0, `{onBays} parça bölmede: {strayText}`)
		check("her binada tek sahip tabelası", badLabel == 0, `{badLabel} seviyede yanlış`)
		check("bina parça bütçesi (seviye başına ≤ 80)", heavy == 0, `{heavy} seviye ağır`)

		-- sahibin adı ve rengi yeniden kurulan binaya geçer; boşalan garaj kulübeye döner
		local color = Types.Color3.fromRGB(240, 120, 60)
		World.setGarageOwner(1, "Deneme", color)
		World.setGarageLevel(1, 4)
		local owned = buildingStats(1)
		local tinted = false
		for _, item in (depotBuilding(1) or city):GetDescendants() do
			local tone = Sim.isA(item.ClassName, "BasePart") and item.Color
			if tone and math.abs(tone.R - color.R) + math.abs(tone.G - color.G) + math.abs(tone.B - color.B) < 0.01 then
				tinted = true
			end
		end
		check(
			"yeni binada sahibin adı ve rengi",
			owned ~= nil and owned.label ~= nil and owned.label.Text == "Deneme" and tinted,
			owned and owned.label and owned.label.Text
		)
		World.setGarageOwner(1, nil, nil)
		World.setGarageLevel(1, 1)
		local reset = buildingStats(1)
		check(
			"boşalan garaj kulübeye döndü",
			reset ~= nil and reset.level == 1 and reset.label ~= nil and string.find(reset.label.Text, "FREE", 1, true),
			reset and reset.label and reset.label.Text
		)
	end)
end

if Network then
	runIn("server", "Network API denetimi", function()
		local noNode = 0
		for _, stop in City.STOPS do
			if not Network.stopNode(stop.id) then
				noNode += 1
			end
		end
		check("her durağın yol düğümü var", noNode == 0, `{noNode} durakta yok`)
		local noDepot = 0
		for _, depot in City.DEPOTS do
			if not Network.depotNode(depot.index) then
				noDepot += 1
			end
		end
		check("her garajın yol düğümü var", noDepot == 0, `{noDepot} garajda yok`)

		local first, second = City.STOPS[1], City.STOPS[2]
		local length = Network.lineLength(first.id, second.id)
		check("lineLength iki durak arasında > 0", length > 0, tostring(length))
		check("lineLength aynı durakta 0", Network.lineLength(first.id, first.id) == 0)
		check("lineLength geçersiz durakta 0", Network.lineLength(first.id, "yok_boyle_durak") == 0)

		local unreachable, shifted = 0, 0
		for index, depot in City.DEPOTS do
			local stop = City.STOPS[(index * 7) % #City.STOPS + 1]
			local from, to = Network.depotNode(depot.index), Network.stopNode(stop.id)
			if from and to then
				local centre, centreLength = Network.centreline(from, to)
				local route, routeLength = Network.route(from, to)
				if not centre or not route or centreLength <= 0 or routeLength <= 0 then
					unreachable += 1
				elseif #route >= 2 and #centre >= 2 then
					local a, b = route[1], centre[1]
					local gap = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
					if gap > 0.2 and gap < 3 then
						shifted += 1
					end
				end
			end
		end
		check("garajlardan duraklara yol var", unreachable == 0, `{unreachable} güzergâh yok`)
		check("şerit yolu orta çizgiden kaydırılmış", shifted >= #City.DEPOTS / 2, `{shifted}/{#City.DEPOTS}`)
	end, 6000)
end

-- ---------------------------------------------------------------- oyuncu ve istemci
section("Oyuncu katılıyor")
local remotes = ReplicatedStorage:FindFirstChild("Remotes")
check("uzak olaylar kuruldu", remotes ~= nil)

local inbox = {}
local INBOUND = {
	"State",
	"BusLeg",
	"BusRemoved",
	"Earned",
	"Notify",
	"LinePreview",
	"AutoFleetPlan",
	"StopInfo",
	"LineRoute",
	"LineMap",
	"CodeResult",
	"NotifyOptIn",
}
for _, name in INBOUND do
	inbox[name] = {}
end

local errorsBeforeJoin = #Sim.errors
local player = Sim.addPlayer("Deneme", 1001, "tr-tr")
Sim.advance(2)
check("katılımda sunucu hatası yok", #Sim.errors == errorsBeforeJoin, Sim.errors[errorsBeforeJoin + 1])
check("oyuncu atılmadı", Sim.kicked[player] == nil, Sim.kicked[player])

section("İstemci açılışı")
local errorsBeforeClient = #Sim.errors
local clientThreads = Sim.startClient(player)
if remotes then
	Sim.run("client", function()
		for _, name in INBOUND do
			local remote = remotes:FindFirstChild(name)
			if remote then
				remote.OnClientEvent:Connect(function(...)
					table.insert(inbox[name], table.pack(...))
				end)
			end
		end
	end)
end
check("istemci betiği bulundu", #clientThreads > 0, "StarterPlayerScripts altında LocalScript yok")
local clientDone, clientFrames = Sim.settle(clientThreads, 3000)
Sim.advance(5)
check("istemci açılışı tamamlandı", clientDone, `betik hâlâ bekliyor ({clientFrames} kare)`)
check("istemci açılışında hata yok", #Sim.errors == errorsBeforeClient, Sim.errors[errorsBeforeClient + 1])
check("karakter yüklenmedi", #Sim.violations == 0, Sim.violations[1])
check("oyuncunun karakteri yok", player.Character == nil)

local playerGui = player:FindFirstChild("PlayerGui")
local guiCount = 0
if playerGui then
	for _, instance in playerGui:GetDescendants() do
		if Sim.isA(instance.ClassName, "GuiObject") then
			guiCount += 1
		end
	end
end
check("arayüz kuruldu (PlayerGui dolu)", guiCount > 10, `{guiCount} arayüz öğesi`)
check(
	"sahip olmayana yönetici düğmesi ve paneli kurulmadı",
	playerGui ~= nil
		and playerGui:FindFirstChild("Yonetici", true) == nil
		and playerGui:FindFirstChild("qa", true) == nil
)
local camera = workspace.CurrentCamera
check("kamera betikle yönetiliyor", camera.CameraType == Types.Enum.CameraType.Scriptable, tostring(camera.CameraType))
check(
	"kamera yukarıdan bakıyor",
	camera.CFrame.Y > 30 and camera.CFrame.LookVector.Y < -0.3,
	tostring(camera.CFrame.Position)
)

-- ---------------------------------------------------------------- oyun akışı
local function send(name, ...)
	local remote = remotes and remotes:FindFirstChild(name)
	if not remote then
		check("uzak olay var: " .. name, false)
		return
	end
	local args = table.pack(...)
	Sim.run("client", function()
		remote:FireServer(table.unpack(args, 1, args.n))
	end)
	Sim.advance(0.5)
end

local function lastState()
	local list = inbox.State
	local entry = list[#list]
	return entry and entry[1]
end

-- Sunucudaki canlı oyuncu kaydı (istemciye gitmeyen alanlar ve kesin para hesabı için)
local function serverProfile(who)
	local module = Systems and Systems:FindFirstChild("PlayerData")
	local profile = nil
	if module then
		runIn("server", "PlayerData okundu", function()
			profile = Sim.require("server", module).get(who)
		end)
	end
	return profile
end

-- İstemci arayüzünde (PlayerGui) adı verilen ilk öğe
local function guiNamed(name)
	return playerGui and playerGui:FindFirstChild(name, true)
end

-- Alt çubuğun düğmesi ve rehber halkası görünüyor mu
local function barButton(id)
	local barFrame = guiNamed("AltCubuk")
	local tray = barFrame and barFrame:FindFirstChild("Dugmeler")
	return tray and tray:FindFirstChild(id)
end
local function pulsing(id)
	local button = barButton(id)
	local ring = button and button:FindFirstChild("Halka")
	return ring ~= nil and ring.Visible == true
end

local clickInput = {
	UserInputType = Types.Enum.UserInputType.MouseButton1,
	UserInputState = Types.Enum.UserInputState.End,
	Position = vec3(960, 540, 0),
	KeyCode = Types.Enum.KeyCode.Unknown,
	Delta = vec3(0, 0, 0),
}
local function click(instance)
	if instance then
		Sim.fire(instance, "Activated", clickInput, 1)
		Sim.advance(0.5)
	end
end

-- İstemcinin metinleri (Ui/Text) ve para biçimi: beklenen yazılar oyunun kendi tablosundan
local clientText, clientFormat = nil, nil
do
	local scripts = player:FindFirstChild("PlayerScripts")
	local module = scripts and scripts:FindFirstChild("Text", true)
	if module and module.ClassName == "ModuleScript" and Shared then
		runIn("client", "istemci metinleri", function()
			clientText = Sim.require("client", module)
			clientFormat = Sim.require("client", Shared.Util.Format)
		end)
	end
end

-- Rehber kartı ve adım yazısı doğru mu ("Adım n/4")
local function cardShows(step)
	local card = guiNamed("Rehber")
	local label = card and card:FindFirstChild("Adim", true)
	if not card or not label or not clientText then
		return false, "kart yok"
	end
	local expected = clientText.fill(clientText.Tutorial.step, { n = step, total = 4 })
	return card.Visible == true and label.Text == expected, `görünür={card.Visible} "{label.Text}"`
end

-- Hedef satırı (State.goals), Hedefler rozeti ve bildirimler
local function goalOf(state, id)
	for _, goal in (if state then state.goals else {}) do
		if goal.id == id then
			return goal
		end
	end
	return nil
end
local function pendingOf(state)
	local n = if state and state.daily.claimable then 1 else 0
	for _, goal in (if state then state.goals else {}) do
		if goal.status == "done" then
			n += 1
		end
	end
	-- günlük görevler: tamamlanmış görevler, açılmış bonus ve dünden kalan ödül
	local quests = state and state.quests
	if quests then
		for _, quest in quests.list do
			if quest.status == "done" then
				n += 1
			end
		end
		n += (if quests.bonusStatus == "done" then 1 else 0) + (if quests.owed > 0 then 1 else 0)
	end
	return n
end
local function badgeShown()
	local button = barButton("goals")
	local badge = button and button:FindFirstChild("Rozet")
	return badge ~= nil and badge.Visible == true
end
local function toastShown(text)
	local toasts = guiNamed("Bildirimler")
	for _, item in (if toasts then toasts:GetDescendants() else {}) do
		if item.Name == "Toast" and item.Text == text then
			return true
		end
	end
	return false
end

-- Kesin ödül hesabı (sunucu kaydı): para farkından sefer gelirleri (toplam kazanç farkı) düşülür; kalan, verilen
-- ödüldür (ödüller toplam kazanca yazılmaz)
local function wallet(who)
	local profile = serverProfile(who)
	return if profile then { money = profile.money, earned = profile.totalEarned } else nil
end
local function rewardSince(before, who)
	local after = wallet(who)
	if not before or not after then
		return nil
	end
	return (after.money - before.money) - (after.earned - before.earned)
end

local upgradedStop = nil -- durak yükseltmeleri bölümünün 3. seviyeye çıkardığı durak (kayıt denemesi okur)
-- Terminalim bölümünün kurduğu görünüm izleyicisinin kaydı: World.setGarageLook çağrıları (garaj, renk, stil, süsler);
-- rebirth denemesi yeni garaja uygulanan görünümü buradan okur
local terminalLooks = {}

if remotes then
	section("Oyun akışı")
	local errorsBefore = #Sim.errors
	send("RequestSync")
	local state = lastState()
	check("State geldi", state ~= nil)
	if state then
		print(
			`  para {state.money}, garaj {state.garageIndex} (seviye {state.garageLevel}, {state.slots} yer), `
				.. `{#state.buses} araç, {#state.lines} hat`
		)
		check("başlangıç parası", state.money == Config.START_MONEY, tostring(state.money))
		check(
			"garaj atandı",
			state.garageIndex >= 1 and state.garageIndex <= #City.DEPOTS,
			tostring(state.garageIndex)
		)

		-- garaja yakın iki durak (200–700 birim arası)
		local depot = City.DEPOTS[math.max(state.garageIndex, 1)]
		local byDistance = table.clone(City.STOPS)
		table.sort(byDistance, function(a, b)
			return (a.x - depot.x) ^ 2 + (a.z - depot.z) ^ 2 < (b.x - depot.x) ^ 2 + (b.z - depot.z) ^ 2
		end)
		local stopA = byDistance[1]
		local stopB = nil
		for index = 2, #byDistance do
			local candidate = byDistance[index]
			local gap = math.sqrt((candidate.x - stopA.x) ^ 2 + (candidate.z - stopA.z) ^ 2)
			if gap > 120 and gap < 500 then
				stopB = candidate
				break
			end
		end
		stopB = stopB or byDistance[2]
		print(`  hat: {stopA.name} ↔ {stopB.name}`)

		-- ilk dakika rehberi: yeni oyuncu 1. adımda; kart görünür, ipucu balonu gizli, galeri düğmesi halka atar
		check(
			"rehber: yeni oyuncu 1. adımda",
			state.tutorial == "active" and state.tutorialStep == 1,
			`{state.tutorial} adım {state.tutorialStep}`
		)
		check("rehber kartı 1. adımı gösteriyor", cardShows(1))
		local hint = guiNamed("Ipucu")
		check("ipucu balonu rehber kartıyla aynı anda görünmüyor", hint ~= nil and hint.Visible == false)
		check("rehber: galeri düğmesi halka atıyor", pulsing("gallery") and not pulsing("lines"))
		local card = guiNamed("Rehber")
		click(barButton("gallery"))
		check("panel açıkken rehber kartı gizli", card ~= nil and card.Visible == false)
		click(guiNamed("Kapat"))
		check("panel kapanınca rehber kartı geri geldi", cardShows(1))

		local cheapest = nil
		for _, bus in Config.BUSES do
			if not bus.pass and (not cheapest or bus.price < cheapest.price) then
				cheapest = bus
			end
		end
		local moneyBefore = state.money
		send("BuyBus", cheapest.id)
		state = lastState()
		check(`araç alındı ({cheapest.id})`, #state.buses == 1, `{#state.buses} araç`)
		check("araç parası düştü", state.money == moneyBefore - cheapest.price, `{moneyBefore} → {state.money}`)
		check("rehber: otobüs alınınca 2. adım", state.tutorialStep == 2, `adım {state.tutorialStep}`)
		check("rehber kartı 2. adımı gösteriyor", cardShows(2))
		check("rehber: hatlar düğmesi halka atıyor", pulsing("lines") and not pulsing("gallery"))

		-- hedefler: ilk otobüs hedefi kendiliğinden tamamlandı; kısa bildirim, Hedefler düğmesinde rozet
		local firstGoal = goalOf(state, "bus1")
		check(
			"hedef: ilk otobüs tamamlandı",
			firstGoal ~= nil and firstGoal.status == "done",
			firstGoal and firstGoal.status
		)
		if clientText then
			local expected = clientText.fill(clientText.Goals.completed, { name = clientText.Goals.names.bus1 })
			check("hedef tamamlanınca bildirim", toastShown(expected), expected)
		end
		check("Hedefler rozeti yandı (günlük ödül ve hedef)", badgeShown() and pendingOf(state) >= 2)
		local dailyCard = guiNamed("GunlukOdul")
		check("rehber sürerken günlük ödül kartı açılmadı", dailyCard ~= nil and dailyCard.Visible == false)

		-- karttaki cümle haritada yeni hat seçimini açar; seçim sürerken kart gizli, bitince geri gelir
		local picker = guiNamed("HatSecici")
		click(card and card:FindFirstChild("Mesaj"))
		check(
			"rehber cümlesi hat seçimini açtı, kart gizli",
			picker ~= nil and picker.Visible == true and card.Visible == false
		)
		click(guiNamed("Iptal"))
		check(
			"hat seçimi bitince rehber kartı geri geldi",
			picker ~= nil and picker.Visible == false and cardShows(2)
		)

		send("PreviewLine", stopA.id, stopB.id)
		local preview = inbox.LinePreview[#inbox.LinePreview]
		preview = preview and preview[1]
		check("hat önizlemesi geldi", preview ~= nil)
		if preview then
			check(
				"önizleme geçerli",
				preview.ok == true and preview.length > 0,
				`ok={preview.ok} uzunluk={preview.length}`
			)
			check("önizlemede güzergâh noktaları", type(preview.points) == "table" and #preview.points >= 4)
			print(`  önizleme: {math.floor(preview.length)} birim, ruhsat ${preview.fee}, bilet ${preview.fare}`)
		end

		moneyBefore = state.money
		send("CreateLine", stopA.id, stopB.id)
		state = lastState()
		check("hat açıldı", #state.lines == 1, `{#state.lines} hat`)
		check("ruhsat parası düştü", state.money < moneyBefore, `{moneyBefore} → {state.money}`)
		local lineFee = moneyBefore - state.money
		check("hat güzergâhı istemciye geldi", #inbox.LineRoute >= 1)
		local firstLine = state.lines[1]
		check(
			"yeni hat garajdaki aracı kendiliğinden aldı",
			#state.buses == 1 and firstLine ~= nil and state.buses[1].line == firstLine.id
		)
		check("rehber: araç hatta, 4. adım", state.tutorialStep == 4, `adım {state.tutorialStep}`)

		if #state.buses >= 1 and #state.lines >= 1 then
			local busId, lineId = state.buses[1].id, state.lines[1].id
			send("AssignBus", busId, "")
			state = lastState()
			check("rehber: araç garaja çekilince 3. adım", state.tutorialStep == 3, `adım {state.tutorialStep}`)
			check("rehber kartı 3. adımı gösteriyor", cardShows(3))
			moneyBefore = state.money
			local legsBefore = #inbox.BusLeg
			local earnedBefore = #inbox.Earned
			send("AssignBus", busId, lineId)
			state = lastState()
			check("rehber: Araç ekle ile 4. adım", state.tutorialStep == 4, `adım {state.tutorialStep}`)
			check("rehber: 4. adımda vurgulanacak düğme yok", not pulsing("gallery") and not pulsing("lines"))

			-- ilk sefer gelirine kadar saniye saniye: rehber biter, kutlama bildirimi görünür
			local waited = 0
			while waited < 300 and lastState().tutorial == "active" do
				Sim.advance(1)
				waited += 1
			end
			state = lastState()
			check(
				"rehber: ilk sefer geliriyle bitti",
				state.tutorial == "done" and state.tutorialStep == 0 and #inbox.Earned > earnedBefore,
				`{state.tutorial} adım {state.tutorialStep}, {waited} sn, {#inbox.Earned - earnedBefore} gelir`
			)
			if clientText and clientFormat then
				local expected =
					clientText.fill(clientText.Tutorial.done, { amount = clientFormat.money(Config.TUTORIAL_REWARD) })
				local toasts = guiNamed("Bildirimler")
				local found = false
				for _, item in (if toasts then toasts:GetDescendants() else {}) do
					if item.Name == "Toast" and item.Text == expected then
						found = true
					end
				end
				check("rehber bitince kutlama bildirimi", found, expected)
			end
			check("rehber bitince kart gizli", card ~= nil and card.Visible == false)
			print(`  rehber: ilk gelir {waited} sn sonra, ödül ${Config.TUTORIAL_REWARD}`)
			Sim.advance(math.max(360 - waited, 1))
			state = lastState()
			local legs = #inbox.BusLeg - legsBefore
			print(
				`  6 dakikada {legs} araç ayağı, {#inbox.Earned} gelir olayı, para {moneyBefore} → {state.money}`
			)
			check("araç hatta çalışıyor (BusLeg geldi)", legs >= 2, `{legs} ayak`)
			check("sefer geliri geldi (Earned)", #inbox.Earned >= 1, `{#inbox.Earned} olay`)
			check("para arttı", state.money > moneyBefore, `{moneyBefore} → {state.money}`)

			-- kesin hesap (sunucu kaydı): para = başlangıç − araç − ruhsat + sefer gelirleri + ödül (tam bir kez)
			send("SkipTutorial", "fazla", 1) -- bitmiş rehberde atlama hiçbir şeyi değiştirmez
			local profile = serverProfile(player)
			check("rehber kayıtta bitti olarak kaldı", profile ~= nil and profile.tutorial == "done")
			if profile then
				local extra = profile.money - (Config.START_MONEY - cheapest.price - lineFee + profile.totalEarned)
				check(
					"başlangıç ödülü tam bir kez verildi",
					extra == Config.TUTORIAL_REWARD,
					`{extra} (beklenen {Config.TUTORIAL_REWARD})`
				)
			end
			local leg = inbox.BusLeg[#inbox.BusLeg]
			leg = leg and leg[1]
			if leg then
				local inside = true
				for index = 1, #leg.points, 2 do
					if not City.inside(leg.points[index], leg.points[index + 1], -8) then
						inside = false
					end
				end
				check("araç yolu harita içinde", inside)
				check("araç ayağı alanları", type(leg.key) == "string" and leg.duration >= 0 and leg.capacity > 0)
			end

			send("AssignBus", busId, "")
			Sim.advance(60)
			state = lastState()
			check(
				"araç garaja çekildi",
				state.buses[1].line == nil,
				`hat={tostring(state.buses[1].line)} durum={state.buses[1].status}`
			)
		end

		send("UpgradeGarage")
		Sim.advance(1)
	end
	check("oyun akışında hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])

	-- ---------------------------------------------------------------- günlük ödül ve hedefler
	-- Ödüller kesin hesapla denetlenir (wallet/rewardSince). Takvim günü sahte duvar saatiyle ilerletilir
	-- (Sim.shiftClock: os.time); oyunun sanal zamanı ve zamanlayıcılar değişmez.
	section("Günlük ödül ve hedefler")
	errorsBefore = #Sim.errors
	local ServerStrings = nil
	runIn("server", "sunucu metinleri", function()
		ServerStrings = Sim.require("server", Shared.Strings)
	end)
	local function sync()
		Sim.advance(2) -- RequestSync hız sınırı (0,5/sn)
		send("RequestSync")
		return lastState()
	end
	local function nextDay(days)
		Sim.shiftClock(days * 86400)
		return sync()
	end
	local function goalDef(id)
		for _, goal in Config.GOALS do
			if goal.id == id then
				return goal
			end
		end
		return nil
	end
	state = sync()

	-- ömür boyu yolcu sayacı: her gelirli seferde (Earned) en az 1, en çok araç kapasitesi kadar yolcu
	local profile = serverProfile(player)
	-- Bu bölümün saat atlaması haftayı döndürür; haftalık ödül oyun sırasında ödendiğinden kesin tutar denemelerine
	-- karışmasın diye geçmiş haftalar "bakılmış" sayılır ("Görevler, sıralama ve kod" bölümü geri alır).
	runIn("server", "haftalık ödül bu bölümde bekletildi", function()
		if profile then
			profile.weekly.rewarded = 1e8
		end
	end)
	local ownTrips = 0
	for _, packed in inbox.Earned do
		local raw = packed[1]
		if type(raw) == "table" and type(raw.key) == "string" and string.sub(raw.key, 1, 5) == "1001:" then
			ownTrips += 1
		end
	end
	local capacity = 0
	for _, bus in Config.BUSES do
		capacity = math.max(capacity, bus.capacity)
	end
	local carried = if profile then profile.stats.passengers else 0
	check(
		"yolcu sayacı seferlerle arttı",
		ownTrips > 0 and carried >= ownTrips and carried <= ownTrips * capacity,
		`{carried} yolcu, {ownTrips} sefer`
	)
	local paxGoal, earnGoal = goalOf(state, "pax100"), goalOf(state, "earn10k")
	check(
		"hedef ilerlemesi: taşınan yolcu",
		paxGoal ~= nil and paxGoal.progress == math.min(carried, 100),
		paxGoal and `{paxGoal.progress} / {carried}`
	)
	local earnedTotal = if profile then math.floor(profile.totalEarned) else -1
	check(
		"hedef ilerlemesi: toplam kazanç",
		earnGoal ~= nil and earnGoal.progress == math.min(earnedTotal, 10000),
		earnGoal and `{earnGoal.progress} / {earnedTotal}`
	)
	for _, id in { "bus1", "line1" } do
		local goal = goalOf(state, id)
		check(`hedef tamamlandı, ödül bekliyor: {id}`, goal ~= nil and goal.status == "done", goal and goal.status)
	end
	check("State'te bütün hedefler", #state.goals == #Config.GOALS, `{#state.goals}`)
	if clientText then
		local missing = {}
		for _, goal in Config.GOALS do
			if type(clientText.Goals.names[goal.id]) ~= "string" then
				table.insert(missing, goal.id)
			end
		end
		check("her hedefin adı var (Ui/Text)", #missing == 0, table.concat(missing, ", "))
	end

	-- ilk gün: kart rehber bitince kendiliğinden açıldı; yedi gün, artan tutarlar
	local daily = state.daily
	check(
		"günlük ödül: ilk gün alınabilir",
		daily.claimable == true and daily.day == 1,
		`{daily.claimable} gün {daily.day}`
	)
	local rising = #daily.amounts == 7
	for day = 2, #daily.amounts do
		rising = rising and daily.amounts[day] > daily.amounts[day - 1]
	end
	check("günlük ödül: yedi gün, artan tutarlar", rising, table.concat(daily.amounts, ","))
	print(`  {ownTrips} sefer, {carried} yolcu; günlük ödüller ($): {table.concat(daily.amounts, " / ")}`)
	local popup = guiNamed("GunlukOdul")
	check("rehber bitince günlük ödül kartı açıldı", popup ~= nil and popup.Visible == true)
	local hint = guiNamed("Ipucu")
	check("ödül kartı açıkken ipucu balonu gizli", hint ~= nil and hint.Visible == false)
	local strip = popup and popup:FindFirstChild("Seri")
	check(
		"kartta yedi günlük seri şeridi",
		strip ~= nil and strip:FindFirstChild("Gun7") ~= nil and strip:FindFirstChild("Gun8") == nil
	)
	local claimButton = popup and popup:FindFirstChild("Al")
	if clientText and clientFormat then
		local expected = clientText.fill(clientText.Daily.claim, { amount = clientFormat.money(daily.amounts[1]) })
		check(
			"kart düğmesi bugünün ödülünü gösteriyor",
			claimButton ~= nil and claimButton.Text == expected,
			claimButton and claimButton.Text
		)
	end

	-- karttan al: tutar kesin, kart kapanır, sunucu bildirimi gelir
	local before = wallet(player)
	local notifyCount = #inbox.Notify
	click(claimButton)
	local gained = rewardSince(before, player)
	check("günlük ödül verildi (kesin tutar)", gained == daily.amounts[1], `{gained} (beklenen {daily.amounts[1]})`)
	state = lastState()
	check("alınınca kart kapandı", popup ~= nil and popup.Visible == false)
	check(
		"bugün yeniden alınamaz",
		state.daily.claimable == false and state.daily.day == 1,
		`{state.daily.claimable} gün {state.daily.day}`
	)
	if ServerStrings and clientFormat then
		local expected = ServerStrings.fill(
			ServerStrings.tr.DailyClaimed,
			{ amount = clientFormat.money(daily.amounts[1]), day = 1 }
		)
		local found = false
		for index = notifyCount + 1, #inbox.Notify do
			found = found or inbox.Notify[index][1] == expected
		end
		check("alım bildirimi geldi", found, expected)
	end
	before = wallet(player)
	send("ClaimDaily")
	click(claimButton) -- kapalı kartın düğmesi de bir şey vermez
	local repeatGain = rewardSince(before, player)
	check("aynı gün ikinci alım para vermedi", repeatGain == 0, tostring(repeatGain))

	-- ertesi gün: kart yeniden açılır, seri 2. gün
	state = nextDay(1)
	check("ertesi gün kart yeniden açıldı", popup ~= nil and popup.Visible == true)
	check(
		"ertesi gün: seri 2. gün",
		state.daily.claimable == true and state.daily.day == 2,
		`{state.daily.claimable} gün {state.daily.day}`
	)
	before = wallet(player)
	local expectedAmount = state.daily.amounts[2]
	click(claimButton)
	gained = rewardSince(before, player)
	check("2. gün ödülü (kesin tutar)", gained == expectedAmount, `{gained} (beklenen {expectedAmount})`)

	-- bir gün kaçtı: seri 1. güne döner; sonra yedi gün art arda (7. gün en büyük), ardından yeniden 1. gün
	state = nextDay(2)
	check(
		"bir gün kaçınca seri 1. güne döndü",
		state.daily.claimable == true and state.daily.day == 1,
		`{state.daily.claimable} gün {state.daily.day}`
	)
	-- kart X ile kapatılınca ipucu balonu yeni bir durum beklemeden geri gelir (araç garajda: "aracı hatta ata")
	check(
		"yeni gün: kart açık, ipucu gizli",
		popup ~= nil and popup.Visible == true and hint ~= nil and hint.Visible == false
	)
	local statesBefore = #inbox.State
	click(popup and popup:FindFirstChild("OdulKapat"))
	check(
		"X ile kapanınca ipucu balonu hemen geri geldi",
		popup ~= nil and popup.Visible == false and hint ~= nil and hint.Visible == true,
		`kart={popup and popup.Visible} ipucu={hint and hint.Visible} yeni durum={#inbox.State - statesBefore}`
	)
	local streakDays, mismatch = {}, nil
	for step = 1, 7 do
		if step > 1 then
			state = nextDay(1)
		end
		local info = state.daily
		table.insert(streakDays, if info.claimable then tostring(info.day) else "x")
		before = wallet(player)
		send("ClaimDaily")
		gained = rewardSince(before, player)
		if gained ~= info.amounts[info.day] and not mismatch then
			mismatch = `{info.day}. gün: {gained} (beklenen {info.amounts[info.day]})`
		end
		if step == 7 then
			check("7. gün ödülü en büyük", info.amounts[7] == math.max(table.unpack(info.amounts)))
		end
	end
	check("seri 1..7 art arda", table.concat(streakDays, ",") == "1,2,3,4,5,6,7", table.concat(streakDays, ","))
	check("her gün kesin tutar verildi", mismatch == nil, mismatch)
	state = nextDay(1)
	check(
		"7. günden sonra seri 1. günden başladı",
		state.daily.claimable == true and state.daily.day == 1,
		`{state.daily.claimable} gün {state.daily.day}`
	)
	-- Esc (oyun kolunda geri) da kartı kapatır; ses kartı açılırsa ödül kartının üstünde kalır
	check("yeni seri günü kart açıldı", popup ~= nil and popup.Visible == true)
	local escape = {
		UserInputType = Types.Enum.UserInputType.Keyboard,
		UserInputState = Types.Enum.UserInputState.Begin,
		Position = vec3(0, 0, 0),
		Delta = vec3(0, 0, 0),
		KeyCode = Types.Enum.KeyCode.Escape,
	}
	Sim.fire(game:GetService("UserInputService"), "InputBegan", escape, false)
	Sim.advance(0.3)
	check(
		"Esc ödül kartını kapattı, ipucu geri geldi",
		popup ~= nil and popup.Visible == false and hint ~= nil and hint.Visible == true,
		`kart={popup and popup.Visible} ipucu={hint and hint.Visible}`
	)
	local soundCard, soundCover = guiNamed("SesMenusu"), guiNamed("SesMenusuOrtu")
	check(
		"ses kartı ve örtüsü ödül kartının üstünde",
		popup ~= nil
			and soundCard ~= nil
			and soundCover ~= nil
			and soundCard.ZIndex > popup.ZIndex
			and soundCover.ZIndex > popup.ZIndex,
		`ödül={popup and popup.ZIndex} ses={soundCard and soundCard.ZIndex} örtü={soundCover and soundCover.ZIndex}`
	)
	before = wallet(player)
	expectedAmount = state.daily.amounts[1]
	send("ClaimDaily")
	gained = rewardSince(before, player)
	check("yeni serinin 1. günü (kesin tutar)", gained == expectedAmount, `{gained} (beklenen {expectedAmount})`)
	profile = serverProfile(player)
	check(
		"alınan günlük ödül sayısı kayıtta (10)",
		profile ~= nil and profile.daily.claims == 10,
		profile and tostring(profile.daily.claims)
	)

	-- Hedefler paneli: alt çubuktaki düğmeyle açılır; ödülü bekleyen hedef üstte, "Al" ile alınır (bir kez)
	click(barButton("goals"))
	local body = guiNamed("Govde")
	local goalsContent = body and body:FindFirstChild("goals")
	check("Hedefler paneli açıldı", goalsContent ~= nil and goalsContent.Visible == true)
	check("panel açıkken ödül kartı gizli", popup ~= nil and popup.Visible == false)
	local row = goalsContent and goalsContent:FindFirstChild("Hedef_bus1", true)
	local laterRow = goalsContent and goalsContent:FindFirstChild("Hedef_pax10k", true)
	local rowButton = row and row:FindFirstChild("Al")
	check(
		"ödülü bekleyen hedef sürenin üstünde",
		row ~= nil and laterRow ~= nil and row.LayoutOrder < laterRow.LayoutOrder
	)
	local bus1Def = goalDef("bus1")
	local bus1Reward = if bus1Def then bus1Def.reward else -1
	local dailyCard = goalsContent and goalsContent:FindFirstChild("GunlukKart", true)
	local dailyButton = dailyCard and dailyCard:FindFirstChild("Al")
	local dailyStrip = dailyCard and dailyCard:FindFirstChild("Seri")
	check("paneldeki günlük kartta seri şeridi", dailyStrip ~= nil and dailyStrip:FindFirstChild("Gun1") ~= nil)
	if clientText and clientFormat then
		local expected = clientText.fill(clientText.Goals.claim, { amount = clientFormat.compact(bus1Reward) })
		check(
			"hedef satırı ödülü gösteriyor",
			rowButton ~= nil and rowButton.Text == expected,
			rowButton and rowButton.Text
		)
		expected = clientText.fill(clientText.Daily.claimed, { n = 2 })
		check(
			"paneldeki günlük kart: bugün alındı",
			dailyButton ~= nil and dailyButton.Text == expected,
			dailyButton and dailyButton.Text
		)
	end
	before = wallet(player)
	click(rowButton)
	gained = rewardSince(before, player)
	check("hedef ödülü verildi (kesin tutar)", gained == bus1Reward, `{gained} (beklenen {bus1Reward})`)
	state = lastState()
	local claimedGoal = goalOf(state, "bus1")
	check(
		"hedef: ödül alındı",
		claimedGoal ~= nil and claimedGoal.status == "claimed",
		claimedGoal and claimedGoal.status
	)
	if clientText then
		check(
			"satır düğmesi: alındı",
			rowButton ~= nil and rowButton.Text == clientText.Goals.claimed,
			rowButton and rowButton.Text
		)
	end
	before = wallet(player)
	click(rowButton)
	send("ClaimGoal", "bus1")
	local secondGain = rewardSince(before, player)
	check("hedef ödülü ikinci kez verilmedi", secondGain == 0, tostring(secondGain))
	check(
		"Hedefler rozeti alınacak ödülü gösteriyor",
		badgeShown() == (pendingOf(state) > 0),
		`rozet {badgeShown()}, bekleyen {pendingOf(state)}`
	)
	click(guiNamed("Kapat"))
	check("panel kapanınca ödül kartı kapalı (bugün alındı)", popup ~= nil and popup.Visible == false)

	-- geçersiz ödül istekleri: hiçbiri para vermez, hata üretmez
	local unfinished = goalOf(lastState(), "pax10k")
	check("pax10k sürüyor (deneme için)", unfinished ~= nil and unfinished.status == "active")
	before = wallet(player)
	send("ClaimGoal", "yok_boyle_hedef")
	send("ClaimGoal", { "tablo" })
	send("ClaimGoal", 0 / 0)
	send("ClaimGoal", string.rep("a", 500))
	send("ClaimGoal", "pax10k")
	send("ClaimGoal")
	send("ClaimDaily", "fazla", { 1 }, 0 / 0)
	local invalidGain = rewardSince(before, player)
	check("geçersiz ödül istekleri para vermedi", invalidGain == 0, tostring(invalidGain))
	check("günlük ödül ve hedeflerde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])

	-- ---------------------------------------------------------------- otobüsleri ayarla (hat yoğunluğu)
	-- Hatlar panelindeki "Otobüsleri ayarla": öneri yazısı, ilk dokunuşta sunucu planı (hiçbir şey değişmez), ikinci
	-- dokunuşta tek seferde uygulama (para tam plan bedeli kadar düşer, otobüs sayıları plana uyar). İkinci istek bir
	-- şey değiştirmez; fazla otobüsler garaja döner (satılmaz). Yeni hat açılınca düğmeli öneri bildirimi çıkar;
	-- onayda oyuncunun gördüğü bedel aşılmaz (plan o parayla kurulur). Hattaki gerçek tur süresi planlayıcının
	-- tahminiyle karşılaştırılır.
	-- Sonda durum bölüm öncesine döner (tek hat, garajda ilk araç): vitrin aynı kalsın.
	section("Otobüsleri ayarla")
	errorsBefore = #Sim.errors
	local scripts = player:FindFirstChild("PlayerScripts")
	local autoModule = scripts and scripts:FindFirstChild("AutoFleet", true)
	local dataModule = Systems and Systems:FindFirstChild("PlayerData")
	local autoFleet = nil
	if autoModule and autoModule.ClassName == "ModuleScript" then
		runIn("client", "AutoFleet denetleyicisi", function()
			autoFleet = Sim.require("client", autoModule)
		end)
	end
	local function setMoney(target)
		if dataModule then
			runIn("server", "para ayarlandı", function()
				local data = Sim.require("server", dataModule)
				local profile = data.get(player)
				if profile and profile.money < target then
					data.addMoney(player, target - profile.money)
				elseif profile and profile.money > target then
					data.spend(player, profile.money - target)
				end
			end)
		end
		Sim.advance(0.5)
	end
	local function onLine(state, lineId)
		local n = 0
		for _, bus in (if state then state.buses else {}) do
			if bus.line == lineId then
				n += 1
			end
		end
		return n
	end
	local function hasBus(state, busId)
		for _, bus in (if state then state.buses else {}) do
			if bus.id == busId then
				return true
			end
		end
		return false
	end
	local function lastNotify()
		local entry = inbox.Notify[#inbox.Notify]
		return entry and entry[1] or "", entry and entry[2]
	end
	local autoState = lastState()
	check("ayarla: araç ve hat hazır", autoFleet ~= nil and autoState ~= nil and #autoState.lines >= 1)
	if autoFleet and autoState and #autoState.lines >= 1 and clientText and clientFormat and ServerStrings then
		local firstBus = autoState.buses[1] and autoState.buses[1].id
		local lineOne = autoState.lines[1]
		setMoney(60000)
		autoState = lastState()
		local plan = autoFleet.planFor(autoState, lineOne.id)
		check(
			"ayarla: hat talebe göre otobüs istiyor",
			plan ~= nil and plan.target >= 1 and autoFleet.hasChanges(plan) and plan.cost <= autoState.money,
			plan and `hedef {plan.target}, ${plan.cost}`
		)
		if plan then
			print(
				`  talep {plan.demand} yolcu/dk → {plan.target} otobüs: {#plan.assign} garajdan, `
					.. `{#plan.buy} yeni [{table.concat(plan.buy, ", ")}] ${plan.cost}, {autoState.slots} park yeri`
			)
		end

		click(barButton("lines"))
		local row = nil
		for _, item in (if playerGui then playerGui:GetDescendants() else {}) do
			if item.Name == "Hat" and item:GetAttribute("LineId") == lineOne.id then
				row = item
			end
		end
		local autoButton = row and row:FindFirstChild("OtobusAyarla", true)
		local autoLabel = row and row:FindFirstChild("Oneri", true)
		check("hat satırında 'Otobüsleri ayarla' düğmesi ve öneri", autoButton ~= nil and autoLabel ~= nil)
		if plan and autoButton and autoLabel then
			local expected = autoFleet.summary(plan)
			check("öneri yazısı planı gösteriyor", autoLabel.Text == expected, `"{autoLabel.Text}" / "{expected}"`)
			check(
				"öneri biçimi: Önerilen: N otobüs (+k, $X)",
				string.find(autoLabel.Text, "Önerilen", 1, true) ~= nil
					and (plan.cost == 0 or string.find(autoLabel.Text, clientFormat.money(plan.cost), 1, true) ~= nil),
				autoLabel.Text
			)
			check(
				"düğme parmakla basılacak boyda (≥ 44 piksel)",
				autoButton.Parent.Size.Y.Offset >= 44 and autoButton.Size.Y.Scale >= 1
			)

			-- ilk dokunuş: yalnız plan
			local before = wallet(player)
			local busCount = #autoState.buses
			local plansBefore = #inbox.AutoFleetPlan
			click(autoButton)
			local preview = inbox.AutoFleetPlan[#inbox.AutoFleetPlan]
			preview = preview and preview[1]
			check("ilk dokunuş: sunucu planı geldi", #inbox.AutoFleetPlan == plansBefore + 1 and preview ~= nil)
			check(
				"sunucu planı istemcinin planıyla aynı",
				preview ~= nil
					and preview.target == plan.target
					and preview.cost == plan.cost
					and #preview.buy == #plan.buy
					and #preview.assign == #plan.assign
					and #preview.release == #plan.release,
				preview and `hedef {preview.target}, ${preview.cost}`
			)
			check(
				"ilk dokunuş hiçbir şeyi değiştirmedi",
				rewardSince(before, player) == 0 and #lastState().buses == busCount
			)
			check(
				"düğme onay bekliyor, plan ayrıntısı yazıyor",
				autoButton.Text == clientText.Lines.autoConfirm and autoLabel.Text == autoFleet.details(preview or plan),
				`{autoButton.Text} / {autoLabel.Text}`
			)

			-- ikinci dokunuş: uygula
			local legsMark = #inbox.BusLeg
			click(autoButton)
			Sim.advance(0.5)
			autoState = lastState()
			local spent = -(rewardSince(before, player) or 0)
			check("onay: para tam plan bedeli kadar düştü", spent == plan.cost, `{spent} / {plan.cost}`)
			check("onay: para eksiye düşmedi", autoState.money >= 0, tostring(autoState.money))
			check(
				"onay: otobüs sayıları plana uydu",
				#autoState.buses == busCount + #plan.buy and onLine(autoState, lineOne.id) == plan.target,
				`{#autoState.buses} araç, hatta {onLine(autoState, lineOne.id)} / {plan.target}`
			)
			local text, kind = lastNotify()
			local texts = ServerStrings.of(player)
			check(
				"onay: özet bildirimi",
				kind == "success"
					and string.find(text, ServerStrings.fill(texts.BusCountMany, { n = plan.target }), 1, true) ~= nil
					and (plan.cost == 0 or string.find(text, clientFormat.money(plan.cost), 1, true) ~= nil),
				text
			)
			check("onaydan sonra öneri: yeterli", not autoFleet.hasChanges(autoFleet.planFor(autoState, lineOne.id)))

			-- ikinci istek: bir şey değişmez
			before = wallet(player)
			busCount = #autoState.buses
			send("AutoFleet", lineOne.id, true)
			autoState = lastState()
			check(
				"ikinci basış hiçbir şeyi değiştirmedi",
				rewardSince(before, player) == 0
					and #autoState.buses == busCount
					and onLine(autoState, lineOne.id) == plan.target
			)

			-- hattaki gerçek tur süresi ≈ tahmin (A → B → A, iki bekleme)
			Sim.advance(100)
			local times = {}
			local speedOf = {}
			for index = legsMark + 1, #inbox.BusLeg do
				local leg = inbox.BusLeg[index][1]
				if leg.line == lineOne.id and leg.kind == "dwell" and leg.duration >= Config.DWELL_SECONDS - 0.01 then
					times[leg.key] = times[leg.key] or {}
					table.insert(times[leg.key], leg.startTime)
					local model = Config.busModel(leg.model)
					speedOf[leg.key] = model and model.speed
				end
			end
			local ratios = {}
			local planner = nil
			runIn("client", "FleetPlanner okundu", function()
				planner = Sim.require("client", Shared.Util.FleetPlanner)
			end)
			for key, list in times do
				local speed = speedOf[key]
				for index = 3, #list do
					if speed and planner then
						local estimate = planner.roundTrip(Config, lineOne.length, speed)
						table.insert(ratios, (list[index] - list[index - 2]) / estimate)
					end
				end
			end
			table.sort(ratios)
			local median = ratios[math.max(math.ceil(#ratios / 2), 1)]
			print(
				`  tur süresi / tahmin: {#ratios} ölçüm, ortanca {median and string.format("%.2f", median) or "-"}`
			)
			check(
				"gerçek tur süresi tahmine yakın",
				median ~= nil and median > 0.7 and median < 1.4,
				tostring(median)
			)

			-- fazlalık: garajdaki her şey hatta (gerekirse bir dolmuş alınır) → ayarla → fazlası garaja, satış yok
			autoState = lastState()
			local hasIdle = false
			for _, bus in autoState.buses do
				hasIdle = hasIdle or bus.line == nil
			end
			if not hasIdle and #autoState.buses < autoState.slots then
				send("BuyBus", "dolmus")
				autoState = lastState()
			end
			for _, bus in autoState.buses do
				if bus.line == nil then
					send("AssignBus", bus.id, lineOne.id)
				end
			end
			autoState = lastState()
			local crowded = onLine(autoState, lineOne.id)
			local idsBefore = {}
			for _, bus in autoState.buses do
				table.insert(idsBefore, bus.id)
			end
			local crowdPlan = autoFleet.planFor(autoState, lineOne.id)
			before = wallet(player)
			send("AutoFleet", lineOne.id, true)
			autoState = lastState()
			local kept = true
			for _, id in idsBefore do
				kept = kept and hasBus(autoState, id)
			end
			check(
				"fazla otobüsler garaja döndü, satılmadı",
				crowdPlan ~= nil
					and crowded > plan.target
					and #crowdPlan.release > 0
					and onLine(autoState, lineOne.id) == crowdPlan.target
					and kept
					and #autoState.buses == #idsBefore
					and rewardSince(before, player) == 0,
				`{crowded} → {onLine(autoState, lineOne.id)} (plan {crowdPlan and crowdPlan.target}), `
					.. `{#idsBefore} → {#autoState.buses} araç`
			)
		end
		click(guiNamed("Kapat"))

		-- yeni hat: düğmeli öneri bildirimi; daha az bütçeyle onay bütçeyi aşmaz, "Ayarla" kalanı uygular
		for _, bus in lastState().buses do
			if bus.id ~= firstBus then
				send("SellBus", bus.id)
			end
		end
		if firstBus then
			send("AssignBus", firstBus, "")
		end
		setMoney(60000)
		Sim.advance(5) -- eski bildirimler solsun
		local depot = City.DEPOTS[math.max(lastState().garageIndex, 1)]
		local near = table.clone(City.STOPS)
		table.sort(near, function(a, b)
			return (a.x - depot.x) ^ 2 + (a.z - depot.z) ^ 2 < (b.x - depot.x) ^ 2 + (b.z - depot.z) ^ 2
		end)
		local used = { [lineOne.a] = true, [lineOne.b] = true }
		local fromStop, toStop = nil, nil
		for _, stop in near do
			if not used[stop.id] then
				if not fromStop then
					fromStop = stop
				else
					local gap = math.sqrt((stop.x - fromStop.x) ^ 2 + (stop.z - fromStop.z) ^ 2)
					if gap > 120 and gap < 500 then
						toStop = stop
						break
					end
				end
			end
		end
		if fromStop and toStop then
			send("CreateLine", fromStop.id, toStop.id)
			autoState = lastState()
			local lineTwo = autoState.lines[#autoState.lines]
			local twoPlan = lineTwo and lineTwo.id ~= lineOne.id and autoFleet.planFor(autoState, lineTwo.id)
			local action = guiNamed("Eylem")
			local shown = action ~= nil and action.Visible == true
			check(
				"yeni hat: öneri planı değişiklik getiriyor",
				twoPlan and autoFleet.hasChanges(twoPlan) and twoPlan.cost > 0
			)
			check(
				"yeni hat: düğmeli öneri bildirimi çıktı (≥ 44 piksel)",
				shown and action.Size.Y.Offset >= 44,
				action and `görünür={action.Visible}`
			)
			if twoPlan and shown then
				-- arada plan pahalılaştı (ya da gelir geldi): onay en çok gösterilen bedel kadar parayla kurulur
				local before = wallet(player)
				local budget = twoPlan.cost - 1
				send("AutoFleet", lineTwo.id, true, budget)
				local capped = -(rewardSince(before, player) or 0)
				check(
					"onay gösterilen bedeli aşmadı (plan o bütçeyle kuruldu)",
					capped >= 0 and capped <= budget,
					`${capped} / ${budget}`
				)
				local rest = autoFleet.planFor(lastState(), lineTwo.id)
				local middle = wallet(player)
				click(action)
				Sim.advance(0.5)
				autoState = lastState()
				local spent = -(rewardSince(middle, player) or 0)
				check(
					"öneri bildiriminden 'Ayarla' kalan planı uyguladı",
					rest ~= nil and spent == rest.cost and onLine(autoState, lineTwo.id) == rest.target,
					rest and `${spent} / ${rest.cost}, hatta {onLine(autoState, lineTwo.id)} / {rest.target}`
				)
			end
			if lineTwo and lineTwo.id ~= lineOne.id then
				send("DeleteLine", lineTwo.id)
			end
		end

		-- geçersiz istekler: hiçbiri bir şey değiştirmez, hata üretmez
		local before = wallet(player)
		local busCount = #lastState().buses
		send("AutoFleet", "h999", true)
		send("AutoFleet", { "tablo" }, true)
		send("AutoFleet", lineOne.id, "evet")
		send("AutoFleet", lineOne.id, true, -5)
		send("AutoFleet", lineOne.id, true, 0 / 0)
		send("AutoFleet", string.rep("a", 500), false)
		check(
			"geçersiz ayarla istekleri bir şey değiştirmedi",
			rewardSince(before, player) == 0 and #lastState().buses == busCount
		)

		-- bölüm öncesine dön: tek hat, garajda ilk araç
		for _, bus in lastState().buses do
			if bus.id ~= firstBus then
				send("SellBus", bus.id)
			end
		end
		if firstBus then
			send("AssignBus", firstBus, "")
		end
		Sim.advance(30)
		autoState = lastState()
		check(
			"ayarla bölümü sonrası durum geri döndü",
			#autoState.lines == 1 and #autoState.buses == (if firstBus then 1 else 0),
			`{#autoState.lines} hat, {#autoState.buses} araç`
		)
	end
	check("otobüsleri ayarla bölümünde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])

	-- ---------------------------------------------------------------- durak kartı ve durak yükseltmeleri
	section("Durak kartı ve yükseltmeleri")
	errorsBefore = #Sim.errors
	do
		local scripts = player:FindFirstChild("PlayerScripts")
		local cameraModule = scripts and scripts:FindFirstChild("Camera", true)
		local pickerModule = scripts and scripts:FindFirstChild("LinePicker", true)
		local routerModule = scripts and scripts:FindFirstChild("Router", true)
		local upgradesModule = Systems and Systems:FindFirstChild("StopUpgrades")
		local passengersModule = Systems and Systems:FindFirstChild("Passengers")
		local profileModule = Systems and Systems:FindFirstChild("PlayerData")
		local Upgrade = nil
		runIn("server", "StopUpgrade modülü", function()
			Upgrade = Sim.require("server", Shared.Util.StopUpgrade)
		end)
		local cardState = lastState()
		local line = cardState and cardState.lines[1]
		local ready = cameraModule
			and pickerModule
			and routerModule
			and upgradesModule
			and passengersModule
			and profileModule
			and Upgrade
			and line
			and clientText
			and clientFormat
			and ServerStrings
		check("durak kartı: modüller ve hat hazır", ready ~= nil and ready ~= false)
		if ready then
			local stop = City.stopById(line.a)
			local userInput = game:GetService("UserInputService")
			local function onServer(label, fn)
				local result = nil
				runIn("server", label, function()
					result = fn(
						Sim.require("server", passengersModule),
						Sim.require("server", upgradesModule),
						Sim.require("server", profileModule)
					)
				end)
				return result
			end
			local function pointer(state, position)
				return {
					UserInputType = Types.Enum.UserInputType.MouseButton1,
					UserInputState = Types.Enum.UserInputState[state],
					Position = position,
					Delta = vec3(0, 0, 0),
					KeyCode = Types.Enum.KeyCode.Unknown,
				}
			end
			-- haritada bir yere dokun (ekran noktası: kamera izdüşümü − arayüz payı)
			local function screenOf(x, z)
				local point = camera:WorldToViewportPoint(vec3(x, 0.3, z))
				return point.X, point.Y - 36
			end
			local function tapWorld(x, z)
				local sx, sy = screenOf(x, z)
				local position = vec3(sx, sy, 0)
				Sim.fire(userInput, "InputBegan", pointer("Begin", position), false)
				Sim.fire(userInput, "InputEnded", pointer("End", position), false)
				Sim.advance(1)
			end
			local function card()
				return guiNamed("DurakKarti")
			end
			local function cardPart(name)
				local frame = card()
				return frame and frame:FindFirstChild(name, true)
			end
			local function cardOpen()
				local frame = card()
				return frame ~= nil and frame.Visible == true
			end
			local function focusRing()
				local folder = workspace:FindFirstChild("ClientMap")
				return folder and folder:FindFirstChild("Odak")
			end
			local function lastInfo()
				local entry = inbox.StopInfo[#inbox.StopInfo]
				return entry and entry[1]
			end
			local function levelOf(stopId)
				local profile = serverProfile(player)
				return profile and profile.stopLevels[stopId] or 0
			end
			-- Kartın arayüz ağacı "UI|" satırlarıyla sim.log'a yazılır (kartın resmini çizmek için; dünya dökümüne
			-- girmez): yol, sınıf, görünür, sıra, boyut, konum, çapa, renkler, yazı.
			local function hexOf(color)
				if typeof(color) ~= "Color3" and type(color) ~= "table" then
					return "-"
				end
				local function byte(value)
					return math.clamp(math.floor((value or 0) * 255 + 0.5), 0, 255)
				end
				return string.format("%02x%02x%02x", byte(color.R), byte(color.G), byte(color.B))
			end
			local function dumpCard(tag)
				local frame = card()
				if not frame then
					return
				end
				local sx, sy = screenOf(stop.x, stop.z)
				local cardX, cardY = frame.Position.X.Offset, frame.Position.Y.Offset
				print(`UI|{tag}|#|{cardX},{cardY}|{math.floor(sx)},{math.floor(sy + 36)}`)
				local nodes = { frame }
				for _, node in frame:GetDescendants() do
					table.insert(nodes, node)
				end
				for _, node in nodes do
					local class = node.ClassName
					if class == "Frame" or class == "TextLabel" or class == "TextButton" then
						local path = {}
						local walk = node
						while walk and walk ~= frame do
							table.insert(path, 1, walk.Name)
							walk = walk.Parent
						end
						local size, position, anchor = node.Size, node.Position, node.AnchorPoint
						local isText = class ~= "Frame"
						local text = if isText then string.gsub(node.Text, "[|\n]", " ") else ""
						local fields = {
							"UI",
							tag,
							if #path > 0 then table.concat(path, "/") else ".",
							class,
							tostring(node.Visible ~= false),
							tostring(node.LayoutOrder or 0),
							`{size.X.Scale},{size.X.Offset},{size.Y.Scale},{size.Y.Offset}`,
							`{position.X.Scale},{position.X.Offset},{position.Y.Scale},{position.Y.Offset}`,
							`{anchor.X},{anchor.Y}`,
							hexOf(node.BackgroundColor3),
							tostring(node.BackgroundTransparency or 0),
							if isText then hexOf(node.TextColor3) else "-",
							if isText then tostring(node.TextSize) else "0",
							if isText then tostring(node.Font) else "-",
							text,
						}
						print(table.concat(fields, "|"))
					end
				end
			end

			-- 1) haritada durağa dokun: kart açılır, sayıları sunucudan
			runIn("client", "kamera durağa", function()
				Sim.require("client", cameraModule).focusOn(stop.x, stop.z, 260)
			end)
			Sim.advance(2)
			local infoCount = #inbox.StopInfo
			tapWorld(stop.x, stop.z)
			local info = lastInfo()
			check("durağa dokununca bilgi kartı açıldı", cardOpen())
			check(
				"kart sunucudan durağın bilgisini aldı (StopInfo)",
				#inbox.StopInfo > infoCount and info ~= nil and info.stop == stop.id
			)
			local truth = onServer("durağın gerçek bilgisi", function(P, U)
				return { waiting = P.waiting(stop.id), info = U.info(player, stop.id) }
			end)
			if info and truth then
				local shared, bonus = Upgrade.perMinute(Config, stop.weight, 0)
				check("kart: durağın adı", cardPart("Ad") and cardPart("Ad").Text == stop.name)
				check(
					"kart: bekleyen yolcu sunucudaki kadar",
					math.abs(info.waiting - truth.waiting) <= 3
						and cardPart("Bekleyen").Text
							== clientText.fill(clientText.Stops.waiting, { n = info.waiting }),
					`{info.waiting} / {truth.waiting} "{cardPart("Bekleyen") and cardPart("Bekleyen").Text}"`
				)
				local dots = Upgrade.busy(Config, shared + bonus)
				local busyText = cardPart("Yogunluk") and cardPart("Yogunluk"):FindFirstChild("Yazi")
				check(
					"kart: yoğunluk noktaları ve sözcüğü",
					info.busy == dots
						and busyText ~= nil
						and busyText:GetAttribute("Noktalar") == dots
						and string.find(busyText.Text, clientText.Stops.busy[dots], 1, true) ~= nil,
					`{info.busy} / {dots} "{busyText and busyText.Text}"`
				)
				check("kart: kendi hattın renk hapı", cardPart(`Hat_{line.id}`) ~= nil)
				local cost1 = Upgrade.cost(Config, stop.weight, 1)
				check(
					"kart: yükseltme yok, sıradaki Bank ve bedeli",
					info.level == 0
						and info.served == true
						and info.nextCost == cost1
						and cardPart("Seviye").Text == clientText.Stops.levelNone
						and cardPart("Yukselt").Text
							== clientText.fill(
								clientText.Stops.upgrade,
								{ name = "Bank", cost = clientFormat.money(cost1) }
							),
					cardPart("Yukselt") and cardPart("Yukselt").Text
				)
				check(
					"kart düğmeleri parmakla basılacak boyda (≥ 44 piksel)",
					cardPart("Yukselt").Size.Y.Offset >= 44
						and cardPart("KartKapat").Size.Y.Offset >= 44
						and cardPart("KartKapat").Size.X.Offset >= 44
				)
				local sx, sy = screenOf(stop.x, stop.z)
				local frame = card()
				local left, top = frame.Position.X.Offset, frame.Position.Y.Offset
				local inside = sx >= left
					and sx <= left + frame.Size.X.Offset
					and sy + 36 >= top
					and sy + 36 <= top + frame.Size.Y.Offset
				check(
					"kart durağın yanında, durağı örtmüyor",
					not inside and math.abs(sy + 36 - (top + frame.Size.Y.Offset / 2)) < frame.Size.Y.Offset,
					`durak {math.floor(sx)},{math.floor(sy + 36)} kart {left},{top}`
				)
				check("kartı açık durağın çevresinde halka", focusRing() ~= nil and focusRing().Parent ~= nil)
				dumpCard("acik")

				-- yatay telefon (kısa ekran): iki küçük satır gizlenir, kart üst bilgi ile alt çubuk arasına sığar
				local wide = camera.ViewportSize
				camera.ViewportSize = Types.vec2(844, 390)
				Sim.advance(0.2)
				local phone = card()
				local bottom = phone.Position.Y.Offset + phone.Size.Y.Offset
				check(
					"telefonda (844×390) kart kısa düzende, alt çubuğa değmiyor, düğmeler 44 px",
					phone.Size.Y.Offset < 272
						and phone.Position.Y.Offset >= 52
						and bottom <= 390 - 82
						and cardPart("Kazanc").Visible == false
						and cardPart("HatlarBaslik").Visible == false
						and cardPart("Yukselt").Size.Y.Offset >= 44,
					`kart {phone.Position.Y.Offset} + {phone.Size.Y.Offset}`
				)
				dumpCard("telefon")
				-- Hud'un para hapı kartın yerine düşerse kart onun yanına kayar, harita düğmelerinin de altına girmez
				-- (sahte dünyada yerleşim hesaplanmaz: hapın ekrandaki yeri elle, kartın şimdiki yerini örtecek biçimde
				-- verilir; harita düğmeleri telefondaki gerçek yerinde, sağ kenarda ortada. Hud ekranı 36 px aşağıda)
				local pill, stack = guiNamed("ParaKarti"), guiNamed("HaritaDugmeleri")
				if pill and stack then
					local oldPosition, oldSize = pill.AbsolutePosition, pill.AbsoluteSize
					local oldStackPosition, oldStackSize = stack.AbsolutePosition, stack.AbsoluteSize
					local px, py = phone.Position.X.Offset, phone.Position.Y.Offset
					pill.AbsolutePosition = Types.vec2(math.max(px - 20, 0), py - 36)
					pill.AbsoluteSize = Types.vec2(160, 90)
					local stackHeight = stack.Size.Y.Offset
					stack.AbsolutePosition = Types.vec2(844 - 12 - stack.Size.X.Offset, (390 - 36 - stackHeight) / 2)
					stack.AbsoluteSize = Types.vec2(stack.Size.X.Offset, stackHeight)
					Sim.advance(0.2)
					local moved = card()
					local cx, cy = moved.Position.X.Offset, moved.Position.Y.Offset
					local cw, ch = moved.Size.X.Offset, moved.Size.Y.Offset
					local function clearOf(item)
						local ax, ay = item.AbsolutePosition.X, item.AbsolutePosition.Y + 36
						local aw, ah = item.AbsoluteSize.X, item.AbsoluteSize.Y
						return cx >= ax + aw or cx + cw <= ax or cy >= ay + ah or cy + ch <= ay
					end
					check(
						"telefonda kart para hapının ve harita düğmelerinin altına girmiyor (yanına kayar, ekranda kalır)",
						clearOf(pill)
							and clearOf(stack)
							and cx >= 10
							and cx + cw <= 844 - 10
							and cy >= 52
							and cy + ch <= 390 - 82,
						`kart {cx},{cy} hap {pill.AbsolutePosition} düğmeler {stack.AbsolutePosition} (Hud)`
					)
					pill.AbsolutePosition, pill.AbsoluteSize = oldPosition, oldSize
					stack.AbsolutePosition, stack.AbsoluteSize = oldStackPosition, oldStackSize
				end
				camera.ViewportSize = wide
				Sim.advance(0.2)
				check(
					"geniş ekranda kart tam düzene döndü",
					card().Size.Y.Offset == 272 and cardPart("Kazanc").Visible == true
				)
			end

			-- 2) boş haritaya dokunmak ve Esc kartı kapatır
			local emptyX, emptyZ = nil, nil
			for _, radius in { 40, 55, 70 } do
				for step = 0, 7 do
					local angle = step * math.pi / 4
					local x, z = stop.x + math.cos(angle) * radius, stop.z + math.sin(angle) * radius
					local nearest = math.huge
					for _, other in City.STOPS do
						nearest = math.min(nearest, math.sqrt((other.x - x) ^ 2 + (other.z - z) ^ 2))
					end
					if not emptyX and nearest > 30 then
						emptyX, emptyZ = x, z
					end
				end
			end
			if emptyX then
				tapWorld(emptyX, emptyZ)
				check("boş haritaya dokununca kart kapandı", not cardOpen() and focusRing() == nil)
			end
			tapWorld(stop.x, stop.z)
			check("durağa yeniden dokununca kart açıldı", cardOpen())
			Sim.fire(userInput, "InputBegan", {
				UserInputType = Types.Enum.UserInputType.Keyboard,
				UserInputState = Types.Enum.UserInputState.Begin,
				Position = vec3(0, 0, 0),
				Delta = vec3(0, 0, 0),
				KeyCode = Types.Enum.KeyCode.Escape,
			}, false)
			Sim.advance(0.5)
			check("Esc kartı kapattı", not cardOpen())

			-- 3) hat seçimi sürerken durak dokunuşu seçiciye gider, kart açılmaz
			runIn("client", "yeni hat seçimi", function()
				Sim.require("client", routerModule).open("lines", "new")
			end)
			Sim.advance(1)
			tapWorld(stop.x, stop.z)
			local mapFolder = workspace:FindFirstChild("ClientMap")
			check(
				"hat seçimi sürerken dokunuş seçiciye gitti, kart açılmadı",
				not cardOpen() and mapFolder ~= nil and mapFolder:FindFirstChild("SecimA") ~= nil
			)
			runIn("client", "hat seçimi iptal", function()
				Sim.require("client", pickerModule).cancel()
			end)
			Sim.advance(1)
			check("hat seçimi kapandı", mapFolder == nil or mapFolder:FindFirstChild("SecimA") == nil)

			-- 4) karşılaştırma: aynı otobüslerle önce yükseltmesiz, sonra 3. seviyede iki dakika
			local startMoney = lastState().money
			setMoney(400000)
			local own = lastState()
			for _ = 1, math.min(3, own.slots - #own.buses) do
				send("BuyBus", "sehir")
			end
			print(`  karşılaştırma hattı: {#lastState().buses} otobüs, {own.slots} park yeri`)
			for _, bus in lastState().buses do
				if bus.line ~= line.id then
					send("AssignBus", bus.id, line.id)
				end
			end
			Sim.advance(45)
			local function boardedAt()
				return onServer("binen sayacı", function(P)
					local total, extra = P.boarded(player, stop.id)
					return { total = total, extra = extra }
				end)
			end
			local c0 = boardedAt()
			Sim.advance(120)
			local c1 = boardedAt()
			local control = c1.total - c0.total

			tapWorld(stop.x, stop.z)
			local notifies = #inbox.Notify
			for level = 1, 3 do
				local before = wallet(player)
				local cost = Upgrade.cost(Config, stop.weight, level)
				click(cardPart("Yukselt"))
				Sim.advance(1)
				local spent = -(rewardSince(before, player) or 0)
				check(
					`yükseltme {level}: para tam bedel kadar düştü ({clientFormat.money(cost)})`,
					spent == cost,
					`${spent} / ${cost}`
				)
				local name = Upgrade.name(Config, level, "tr")
				check(
					`yükseltme {level}: seviye kayıtta, durumda ve kartta ({name})`,
					levelOf(stop.id) == level
						and lastState().stopLevels[stop.id] == level
						and cardPart("Seviye"):GetAttribute("Seviye") == level
						and cardPart("Seviye").Text
							== clientText.fill(clientText.Stops.level, { name = name, level = level, max = 3 }),
					cardPart("Seviye") and cardPart("Seviye").Text
				)
			end
			local _, gain = Upgrade.perMinute(Config, stop.weight, 3)
			local expectedToast = ServerStrings.fill(
				ServerStrings.tr.StopUpgraded,
				{ stop = stop.name, name = "Bekleme salonu", n = math.floor(gain + 0.5) }
			)
			local toasted = false
			for index = notifies + 1, #inbox.Notify do
				toasted = toasted or inbox.Notify[index][1] == expectedToast
			end
			check("yükseltme bildirimi (TR)", toasted, expectedToast)
			check("en üst seviyede düğme kapalı", cardPart("Yukselt").Text == clientText.Stops.max)
			dumpCard("seviye3")
			upgradedStop = stop.id

			-- 5) geçersiz istekler: para ve seviyeler değişmez
			local lonely = nil
			for _, candidate in City.STOPS do
				local served = false
				for _, mine in lastState().lines do
					if mine.a == candidate.id or mine.b == candidate.id then
						served = true
					end
				end
				if not served and not lonely then
					lonely = candidate
				end
			end
			local before = wallet(player)
			send("UpgradeStop", stop.id, 3)
			send("UpgradeStop", stop.id, 4)
			send("UpgradeStop", stop.id, 0 / 0)
			send("UpgradeStop", stop.id, "2")
			send("UpgradeStop", { "tablo" }, 1)
			send("UpgradeStop", "yok_boyle_durak", 1)
			send("UpgradeStop", string.rep("a", 500), 1)
			send("UpgradeStop", line.b, 2)
			send("InspectStop", string.rep("a", 500))
			send("InspectStop", 12345)
			if lonely then
				send("UpgradeStop", lonely.id, 1)
			end
			check(
				"geçersiz yükseltme istekleri bir şey değiştirmedi",
				rewardSince(before, player) == 0
					and levelOf(stop.id) == 3
					and levelOf(line.b) == 0
					and (lonely == nil or levelOf(lonely.id) == 0)
			)
			setMoney(10)
			before = wallet(player)
			send("UpgradeStop", line.b, 1)
			check("para yetmeyince yükseltme olmadı", rewardSince(before, player) == 0 and levelOf(line.b) == 0)
			setMoney(400000)

			-- 6) aynı otobüslerle 3. seviyede iki dakika: oyuncunun otobüslerine o duraktan daha çok yolcu biner
			Sim.advance(20)
			local u0 = boardedAt()
			Sim.advance(120)
			local u1 = boardedAt()
			local upgraded = u1.total - u0.total
			local fromUpgrade = u1.extra - u0.extra
			print(
				`  {stop.name} (ağırlık {stop.weight}): 2 dk'da {control} → {upgraded} binen, {fromUpgrade} yükseltmeden`
			)
			check(
				"yükseltilmiş durakta oyuncunun otobüslerine kontrol koşusundan çok yolcu bindi",
				upgraded > control * 1.15 and fromUpgrade > 0 and c1.extra == c0.extra,
				`{control} → {upgraded} (+{fromUpgrade})`
			)

			-- 7) başka oyuncunun aracı ek havuza dokunmaz; sahibinin aracı alır
			for _, bus in lastState().buses do
				send("AssignBus", bus.id, "")
			end
			Sim.advance(40)
			local neutral = onServer("başka oyuncunun aracı", function(P)
				local pool = P.extra(player, stop.id)
				P.board(stop.id, 50, nil)
				local afterOther = P.extra(player, stop.id)
				local got = P.board(stop.id, 50, player)
				return { pool = pool, afterOther = afterOther, afterOwner = P.extra(player, stop.id), got = got }
			end)
			check(
				"başka oyuncunun aracı yükseltmenin yolcusunu almadı",
				neutral ~= nil and neutral.pool > 0 and neutral.afterOther == neutral.pool,
				neutral and `{neutral.pool} → {neutral.afterOther}`
			)
			check(
				"sahibinin aracı ek yolcuyu aldı",
				neutral ~= nil and neutral.afterOwner < neutral.pool and neutral.got > 0,
				neutral and `{neutral.pool} → {neutral.afterOwner}, binen {neutral.got}`
			)

			-- 8) haritada yalnız kendi yükselttiğin durak büyür ve altın kenar alır
			local symbols = workspace:FindFirstChild("ClientStops")
			local halos = 0
			local onStop = false
			for _, part in (if symbols then symbols:GetChildren() else {}) do
				if part.Name == "Seviye" then
					halos += 1
					local position = part.CFrame.Position
					onStop = onStop or (math.abs(position.X - stop.x) < 0.5 and math.abs(position.Z - stop.z) < 0.5)
				end
			end
			check("yükseltilmiş durağın simgesinde altın kenar", halos == 1 and onStop, `{halos} kenar`)

			-- 9) rebirth yardımcısı: tur başına yükseltmeler sıfırlanır (sonra kayıt denemesi için geri konur)
			local cleared = onServer("yükseltme sıfırlama", function(P, U, D)
				U.reset(player)
				local profile = D.get(player)
				local ok = profile ~= nil and next(profile.stopLevels) == nil and P.extra(player, stop.id) == 0
				if profile then
					profile.stopLevels[stop.id] = 3
					D.changed.fire(player)
				end
				return ok
			end)
			check("StopUpgrades.reset yükseltmeleri ve ek havuzu sildi", cleared == true)

			-- bölüm öncesine dön: tek hat, garajda ilk araç, kart kapalı
			for index, bus in lastState().buses do
				if index > 1 then
					send("SellBus", bus.id)
				end
			end
			if cardOpen() then
				click(cardPart("KartKapat"))
			end
			Sim.advance(30)
			setMoney(startMoney)
			check("kart ✕ ile kapandı", not cardOpen())
		end
	end
	check("durak kartı bölümünde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])

	-- ---------------------------------------------------------------- kötü istekler
	section("Geçersiz istekler")
	errorsBefore = #Sim.errors
	local stateCount = #inbox.State
	send("BuyBus", "yok_boyle_arac")
	send("BuyBus", 12345)
	send("BuyBus", { "tablo" })
	send("CreateLine", "x", "x")
	send("CreateLine", nil, nil)
	send("AssignBus", "b999", "h999")
	send("DeleteLine", "h999")
	send("SellBus", string.rep("a", 500))
	send("PreviewLine", 0 / 0, math.huge)
	send("SkipTutorial", { "tablo" }, 0 / 0)
	send("Cheat", "money", 1e12)
	check("geçersiz istekler hata üretmedi", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	local after = lastState()
	check(
		"hile komutu parayı değiştirmedi",
		after ~= nil and after.money < 1e9,
		after and tostring(after.money) or "durum yok"
	)
	print(`  {#inbox.State - stateCount} yeni State, {#inbox.Notify} bildirim`)

	-- ---------------------------------------------------------------- düğme taraması
	section("Düğme taraması (arayüz)")
	errorsBefore = #Sim.errors
	local clicked = 0
	local fakeInput = {
		UserInputType = Types.Enum.UserInputType.MouseButton1,
		UserInputState = Types.Enum.UserInputState.End,
		Position = vec3(960, 540, 0),
		KeyCode = Types.Enum.KeyCode.Unknown,
		Delta = vec3(0, 0, 0),
	}
	if playerGui then
		for _ = 1, 3 do
			local seen = {}
			for _, instance in playerGui:GetDescendants() do
				if Sim.isA(instance.ClassName, "GuiButton") and not seen[instance] and instance.Parent then
					seen[instance] = true
					Sim.fire(instance, "MouseButton1Down", 960, 540)
					Sim.fire(instance, "MouseButton1Up", 960, 540)
					Sim.fire(instance, "MouseButton1Click")
					Sim.fire(instance, "Activated", fakeInput, 1)
					Sim.advance(0.2)
					clicked += 1
					if #Sim.errors - errorsBefore > 20 then
						break
					end
				end
			end
		end
	end
	Sim.advance(3)
	print(`  {clicked} düğme tıklandı, {#Sim.prompts} satın alma penceresi istendi`)
	check("düğmeler bulundu", clicked > 5, `{clicked} düğme`)
	check("düğme taramasında hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	-- tarama ayar anahtarlarına da dokundu: "Otomatik" kapalı (otobüsler kendiliğinden yer değiştirmesin), yoğun saat
	-- bildirimi açık kalsın; sonraki bölümler otobüslerin yerini kendileri kurar. Terminal işaretlerine ve Terminalim
	-- paneline de dokundu: yakın bakış kapanır, taramanın seçtiği renk / stil / süs varsayılana döner (Terminalim
	-- bölümü kendi durumunu kurar)
	runIn("server", "ayarlar taramadan sonra", function()
		local module = Systems and Systems:FindFirstChild("PlayerData")
		local data = module and Sim.require("server", module)
		local live = data and data.get(player)
		if live then
			live.settings.auto = false
			live.settings.rush = true
			live.terminal = { color = 0, style = 1, decor = {} }
			data.changed.fire(player)
			local terminalModule = Systems:FindFirstChild("Terminal")
			if terminalModule then
				Sim.require("server", Systems.Garages).refreshOwner(player)
				Sim.require("server", terminalModule).apply(player)
			end
		end
	end)
	do
		local scripts = player:FindFirstChild("PlayerScripts")
		local viewModule = scripts and scripts:FindFirstChild("TerminalView", true)
		if viewModule then
			runIn("client", "Terminalim yakın bakışı taramadan sonra kapandı", function()
				Sim.require("client", viewModule).leave()
			end)
		end
	end
	Sim.advance(4)

	-- ---------------------------------------------------------------- girdi (kamera, harita seçimi)
	section("Girdi (kamera ve harita)")
	errorsBefore = #Sim.errors
	local userInput = game:GetService("UserInputService")
	local function input(kind, state, extra)
		local object = {
			UserInputType = Types.Enum.UserInputType[kind],
			UserInputState = Types.Enum.UserInputState[state],
			Position = vec3(960, 540, 0),
			Delta = vec3(0, 0, 0),
			KeyCode = Types.Enum.KeyCode.Unknown,
		}
		for key, value in extra or {} do
			object[key] = value
		end
		return object
	end
	local focusBefore = camera.CFrame.Position
	Sim.fire(userInput, "InputChanged", input("MouseWheel", "Change", { Position = vec3(960, 540, 1) }), false)
	Sim.advance(0.5)
	Sim.fire(userInput, "InputChanged", input("MouseWheel", "Change", { Position = vec3(960, 540, -1) }), false)
	Sim.advance(0.5)
	for _, key in { "W", "A", "S", "D", "Q", "E", "Up", "Left", "Space", "Escape", "M", "Tab" } do
		Sim.fire(userInput, "InputBegan", input("Keyboard", "Begin", { KeyCode = Types.Enum.KeyCode[key] }), false)
		Sim.advance(0.3)
		Sim.fire(userInput, "InputEnded", input("Keyboard", "End", { KeyCode = Types.Enum.KeyCode[key] }), false)
	end
	Sim.fire(userInput, "InputBegan", input("MouseButton1", "Begin"), false)
	Sim.fire(userInput, "InputChanged", input("MouseMovement", "Change", { Delta = vec3(40, 25, 0) }), false)
	Sim.advance(0.2)
	Sim.fire(userInput, "InputEnded", input("MouseButton1", "End"), false)
	Sim.fire(userInput, "InputBegan", input("MouseButton2", "Begin"), false)
	Sim.fire(userInput, "InputChanged", input("MouseMovement", "Change", { Delta = vec3(-30, 10, 0) }), false)
	Sim.fire(userInput, "InputEnded", input("MouseButton2", "End"), false)
	Sim.fire(userInput, "InputBegan", input("Touch", "Begin"), false)
	Sim.fire(userInput, "InputChanged", input("Touch", "Change", { Delta = vec3(12, 8, 0) }), false)
	Sim.fire(userInput, "InputEnded", input("Touch", "End"), false)
	Sim.fire(
		userInput,
		"TouchPinch",
		{ Types.vec2(900, 500), Types.vec2(1000, 600) },
		1.2,
		0,
		Types.Enum.UserInputState.Change,
		false
	)
	Sim.advance(2)
	check("girdi olaylarında hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	check("kamera hâlâ yukarıda", camera.CFrame.Y > 20, tostring(camera.CFrame.Position))
	print(`  kamera: {tostring(focusBefore)} → {tostring(camera.CFrame.Position)}`)

	-- Kenar: odak harita köşesine gidemez (ekranın büyüğü harita içinde kalır); en uzakta merkeze çekilir
	local edgeScripts = player:FindFirstChild("PlayerScripts")
	local edgeCamera = edgeScripts and edgeScripts:FindFirstChild("Camera", true)
	if edgeCamera and edgeCamera.ClassName == "ModuleScript" then
		local function focusAt(distance)
			runIn("client", `kamera köşeye ({distance})`, function()
				Sim.require("client", edgeCamera).focusOn(City.MAX_X, City.MIN_Z, distance)
			end)
			Sim.advance(2)
			local x, z = 0, 0
			runIn("client", "kamera odağı", function()
				x, z = Sim.require("client", edgeCamera).focus()
			end)
			return x, z
		end
		local nearX, nearZ = focusAt(650)
		check(
			"kamera köşede: odak kenardan içeride (ham kenar ekranın dışında)",
			nearX <= City.MAX_X - 150 and nearZ >= City.MIN_Z + 90,
			string.format("odak %.0f, %.0f", nearX, nearZ)
		)
		local farX, farZ = focusAt(6800)
		check(
			"kamera en uzakta: odak merkeze çekilir",
			math.abs(farX) < 800 and math.abs(farZ - (City.MIN_Z + City.MAX_Z) / 2) < 200,
			string.format("odak %.0f, %.0f", farX, farZ)
		)
		runIn("client", "kamera eve", function()
			Sim.require("client", edgeCamera).home()
		end)
		Sim.advance(1)
	else
		check("kamera modülü bulundu", false)
	end

	-- ---------------------------------------------------------------- vitrin (kapak resmi için dünya dökümü)
	-- En işlek durağın çevresinde birbirini kesen birkaç hat açılır, araçlar hatlara verilir, kamera oraya alınır.
	-- O anki dünya "V" önekiyle dökülür; CI bunu sim-showcase.txt.gz olarak ayırır (tools/make_thumbnail.py).
	section("Vitrin")
	errorsBefore = #Sim.errors
	local playerData = Systems and Systems:FindFirstChild("PlayerData")
	if playerData then
		runIn("server", "vitrin parası", function()
			Sim.require("server", playerData).addMoney(player, 1e7)
		end)
	end
	-- garaj en üst seviyeye büyür: ilk adım panelin düğmesiyle (panel kapanır, kamera yeni binaya süzülür, sahibin
	-- ekranında "<bina> açıldı!" ve fanfar), kalanı doğrudan istekle; sunucudaki bina her adımda seviyeyi izler
	do
		local clientScripts = player:FindFirstChild("PlayerScripts")
		local routerModule = clientScripts and clientScripts:FindFirstChild("Router", true)
		local cameraScript = clientScripts and clientScripts:FindFirstChild("Camera", true)
		local Router, CameraApi = nil, nil
		if routerModule and cameraScript then
			runIn("client", "panel ve kamera", function()
				Router = Sim.require("client", routerModule)
				CameraApi = Sim.require("client", cameraScript)
			end)
		end
		local before = lastState()
		local depot = before and City.DEPOTS[before.garageIndex]
		if Router and CameraApi and before and depot and before.garageLevel < #Config.GARAGE_LEVELS then
			runIn("client", "garaj paneli açıldı", function()
				if Router.current() ~= "garage" then
					Router.open("garage")
				end
			end)
			-- efektler açık olsun (düğme taraması ses kartının satırlarına da dokundu)
			send("SetSetting", "sfx", true)
			Sim.advance(0.5)
			local soundMark = #Sim.soundLog
			click(guiNamed("GarajiBuyut"))
			Sim.advance(0.3)
			local after = lastState()
			local level = after and after.garageLevel or 0
			check("panelden garaj büyütüldü", level == before.garageLevel + 1, `{before.garageLevel} → {level}`)
			local stats = buildingStats(before.garageIndex)
			check(
				"garaj binası yeni seviyede (sunucuda, herkes görür)",
				stats ~= nil and stats.level == level,
				stats and tostring(stats.level)
			)
			local effects = workspace:FindFirstChild("ClientEffects")
			local party = effects and effects:FindFirstChild("GarajKutlama")
			local board = party and party:FindFirstChild("Yazi")
			local text = board and board:FindFirstChild("Bina")
			local expected = if clientText
				then clientText.fill(clientText.Garage.grew, { name = Config.garageLevelName(level, clientText.lang) })
				else "?"
			check(
				"sahibin ekranında kutlama yazısı",
				board ~= nil and board.Enabled == true and text ~= nil and text.Text == expected,
				text and `"{text.Text}" (beklenen "{expected}")`
			)
			local route = "?"
			runIn("client", "panel durumu", function()
				route = Router.current()
			end)
			check("büyütmeden sonra panel kapandı", route == nil, tostring(route))
			Sim.advance(2.5)
			local fx, fz = CameraApi.focus()
			local gap = math.sqrt((fx - depot.plotX) ^ 2 + (fz - depot.plotZ) ^ 2)
			check(
				"kamera yeni binaya süzüldü",
				gap < 40 and CameraApi.distance() < 400,
				string.format("odak %.0f birim uzakta, uzaklık %.0f", gap, CameraApi.distance())
			)
			check("kutlama yazısı söndü", board ~= nil and board.Enabled == false)
			local fanfare = Sounds and Sounds.REGIONS.fanfare
			if fanfare and Sounds.uri(Sounds.SPRITE_ID) then
				local played = false
				for index = soundMark + 1, #Sim.soundLog do
					if math.abs(Sim.soundLog[index].start - fanfare.start) < 1e-6 then
						played = true
					end
				end
				check('garaj büyüyünce "fanfare" çaldı', played)
			end
		end
		for _ = 1, #Config.GARAGE_LEVELS do
			local state = lastState()
			if not state or state.garageLevel >= #Config.GARAGE_LEVELS then
				break
			end
			send("UpgradeGarage")
		end
		local top = lastState()
		local stats = top and buildingStats(top.garageIndex)
		check(
			"garaj en üst seviyede, bina da",
			top ~= nil and top.garageLevel == #Config.GARAGE_LEVELS and stats ~= nil and stats.level == top.garageLevel,
			top and `seviye {top.garageLevel}, bina {stats and stats.level}`
		)
	end
	local hub = City.STOPS[1]
	for _, stop in City.STOPS do
		if stop.weight > hub.weight then
			hub = stop
		end
	end
	-- sekiz yön diliminde merkeze 300–900 birim uzaklıktaki en uzak durak; karşılıklı dilimler hat olur
	local sectors = {}
	for _, stop in City.STOPS do
		local dx, dz = stop.x - hub.x, stop.z - hub.z
		local gap = math.sqrt(dx * dx + dz * dz)
		if gap > 300 and gap < 900 then
			local sector = math.floor(((math.atan2(dz, dx) + math.pi) / (2 * math.pi)) * 8) % 8 + 1
			local best = sectors[sector]
			if not best or gap > best.gap then
				sectors[sector] = { stop = stop, gap = gap }
			end
		end
	end
	local before = lastState()
	local linesBefore = before and #before.lines or 0
	for sector = 1, 4 do
		local a, b = sectors[sector], sectors[sector + 4]
		if a and b then
			send("CreateLine", a.stop.id, b.stop.id)
		end
	end
	local showState = lastState()
	local cheapest = nil
	for _, bus in Config.BUSES do
		if not bus.pass and (not cheapest or bus.price < cheapest.price) then
			cheapest = bus
		end
	end
	if showState and cheapest then
		for _ = 1, math.max(showState.slots - #showState.buses, 0) do
			send("BuyBus", cheapest.id)
		end
		showState = lastState()
		for index, bus in showState.buses do
			local line = showState.lines[(index - 1) % #showState.lines + 1]
			if line then
				send("AssignBus", bus.id, line.id)
			end
		end
	end
	local scripts = player:FindFirstChild("PlayerScripts")
	local cameraModule = scripts and scripts:FindFirstChild("Camera", true)
	if cameraModule and cameraModule.ClassName == "ModuleScript" then
		runIn("client", "vitrin kamerası", function()
			Sim.require("client", cameraModule).focusOn(hub.x, hub.z, 1500)
		end)
	end
	Sim.advance(120)
	showState = lastState()
	local opened = showState and #showState.lines - linesBefore or 0
	print(`  vitrin: {hub.name} çevresinde {opened} yeni hat, {showState and #showState.buses or 0} araç`)
	check("vitrin hatları açıldı", opened >= 2, `{opened} hat`)
	-- vitrin oynanışı hedefleri tamamladı (düğme taraması bazılarının ödülünü almış olabilir: "done" ya da "claimed")
	for _, id in { "garage2", "lines3", "buses5", "line3buses" } do
		local goal = goalOf(showState, id)
		check(
			`vitrinde hedef tamamlandı: {id}`,
			goal ~= nil and goal.status ~= "active",
			goal and `{goal.status} {goal.progress}`
		)
	end

	-- Sayı olmayan konum (NaN / sonsuz) aracı görünmez yapar: önce sunucunun ayaklarına, sonra çizilen araçlara bak
	local function broken(value)
		return type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge
	end
	local badLeg = nil
	local legCount = 0
	for _, packed in inbox.BusLeg do
		local leg = packed[1]
		legCount += 1
		local bad = broken(leg.startTime) or broken(leg.speed) or broken(leg.duration)
		for _, value in leg.points do
			bad = bad or broken(value)
		end
		if bad and not badLeg then
			badLeg = leg
		end
	end
	local legDetail = nil
	if badLeg then
		local shown = {}
		for index = 1, math.min(#badLeg.points, 16) do
			table.insert(shown, tostring(badLeg.points[index]))
		end
		legDetail = `{badLeg.key} {badLeg.kind} {#badLeg.points // 2} nokta, hız {badLeg.speed}, `
			.. `süre {badLeg.duration}: {table.concat(shown, " ")}`
	end
	check("araç ayaklarında bozuk sayı yok", badLeg == nil, legDetail or `{legCount} ayak`)
	local busFolder = workspace:FindFirstChild("ClientBuses")
	local busRenderer = scripts and scripts:FindFirstChild("BusRenderer", true)
	local drawn, badBus = 0, nil
	if busFolder then
		for _, model in busFolder:GetChildren() do
			drawn += 1
			local position = model:GetPivot().Position
			if not badBus and (broken(position.X) or broken(position.Z)) then
				badBus = model.Name
			end
		end
	end
	local busDetail = `{drawn} araç çizildi`
	if badBus then
		busDetail = `{badBus} bozuk konumda`
		if busRenderer and busRenderer.ClassName == "ModuleScript" then
			runIn("client", "araç konumu okundu", function()
				local position = Sim.require("client", busRenderer).position(badBus)
				busDetail ..= ` (çizicinin tuttuğu konum: {tostring(position)})`
			end)
		end
	end
	check("çizilen araçlar sayı konumda", drawn > 0 and badBus == nil, busDetail)
	check("vitrinde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	-- garaj binası vitrini: dökümde her seviyenin binası boş bir garajda, örnek sahipli durur (dökümden sonra
	-- kalkar). Her seviye tools/render_sim.py --at ile çizilebilir; garajların yeri aşağıda yazılır.
	local sampleDepots = {}
	local garagesModule = Systems and Systems:FindFirstChild("Garages")
	if World and garagesModule then
		runIn("server", "garaj vitrini kuruldu", function()
			local Garages = Sim.require("server", garagesModule)
			local tones = { { 224, 96, 72 }, { 64, 140, 204 }, { 92, 170, 96 }, { 236, 168, 48 }, { 150, 104, 200 } }
			for _, depot in City.DEPOTS do
				if #sampleDepots < #Config.GARAGE_LEVELS and not Garages.ownerOf(depot.index) then
					local level = #sampleDepots + 1
					local tone = tones[(level - 1) % #tones + 1]
					World.setGarageOwner(depot.index, `Vitrin {level}`, Types.Color3.fromRGB(tone[1], tone[2], tone[3]))
					World.setGarageLevel(depot.index, level)
					table.insert(sampleDepots, depot.index)
					print(
						string.format(
							"  garaj vitrini: %d. seviye → garaj %d (arsa %.1f, %.1f; yola doğru %.3f, %.3f)",
							level,
							depot.index,
							depot.plotX,
							depot.plotZ,
							depot.dirX,
							depot.dirZ
						)
					)
				end
			end
		end)
	end
	local function showcase(line)
		print("V" .. line)
	end
	Dump.parts(Sim, workspace, showcase)
	Dump.terrain(Sim, showcase)
	Dump.city(City, showcase)

	-- yollarda az sayıda süs araba (istemci): uzak görünümde yok; yakında en çok 15, bakılan yerin çevresinde, yassı
	-- (bütün hat şeritlerinin altında), soluk düz renk, sabit / çarpışmasız / sorgusuz / gölgesiz; havuz büyümez; kare
	-- başına en çok bir BulkMoveTo. Yakın görünümdeki arabalar vitrin dökümüne eklenir (resimde görünsünler).
	local trafficModule = scripts and scripts:FindFirstChild("Traffic", true)
	if check("araba denetleyicisi yüklendi", trafficModule ~= nil and cameraModule ~= nil) then
		local TrafficApi, CameraApi, Rules = nil, nil, nil
		runIn("client", "araba modülleri", function()
			TrafficApi = Sim.require("client", trafficModule)
			CameraApi = Sim.require("client", cameraModule)
			Rules = Sim.require("client", Shared.Util.Traffic)
		end)
		local function traffic()
			local active, pooled, pieces = 0, 0, 0
			runIn("client", "arabalar sayıldı", function()
				active, pooled, pieces = TrafficApi.stats()
			end)
			return active, pooled, pieces
		end
		local fx0, fz0, distance0 = hub.x, hub.z, 1500
		runIn("client", "kamera okundu", function()
			fx0, fz0 = CameraApi.focus()
			distance0 = CameraApi.distance()
		end)
		local farCars = traffic()
		check(
			"uzak görünümde araba yok",
			distance0 <= Rules.FAR or farCars == 0,
			`{farCars} araba, uzaklık {distance0}`
		)
		runIn("client", "kamera arabalara yaklaştı", function()
			CameraApi.focusOn(hub.x, hub.z, 420)
		end)
		Sim.advance(3)
		local nearCars, pooled, pieces = traffic()
		print(`  arabalar: {nearCars} araba, havuzda {pooled}, dizinde {pieces} yol parçası`)
		check("yol dizini kuruldu", pieces > 1000, `{pieces} parça`)
		check("yakında arabalar yolda (en çok 15)", nearCars > 0 and nearCars <= 15, `{nearCars} araba`)
		local trafficFolder = workspace:FindFirstChild("ClientTraffic")
		local loose, glowing, high, far, sunk, carTop = 0, 0, 0, 0, 0, -math.huge
		local fx, fz, distance = hub.x, hub.z, 420
		runIn("client", "kamera okundu", function()
			fx, fz = CameraApi.focus()
			distance = CameraApi.distance()
		end)
		local reach = Rules.radius(distance) * Rules.DESPAWN_SLACK + 12
		-- başka oyuncuların en alçak şeridinin üst yüzü (kendi şeritleri daha yüksek)
		local ribbonTop = City.ROAD_Y + 0.12
		local linesFolder = workspace:FindFirstChild("ClientLines")
		for _, folder in (if linesFolder then linesFolder:GetChildren() else {}) do
			if folder.Name ~= "Onizleme" then
				for _, part in folder:GetChildren() do
					if part.Name == "Serit" then
						ribbonTop = math.min(ribbonTop, part.Position.Y + part.Size.Y / 2)
					end
				end
			end
		end
		local carParts = if trafficFolder then trafficFolder:GetChildren() else {}
		for _, part in carParts do
			if not part.Anchored or part.CanCollide or part.CanQuery or part.CanTouch or part.CastShadow then
				loose += 1
			end
			if part.Material ~= Types.Enum.Material.SmoothPlastic or part:FindFirstChildWhichIsA("Light") then
				glowing += 1
			end
			local top = part.Position.Y + part.Size.Y / 2
			carTop = math.max(carTop, top)
			if top >= ribbonTop then
				high += 1
			end
			-- tepe ana yol yüzünün altındaysa araba ana yolu keserken onun altında kalıp kaybolur
			if top <= City.ROAD_Y then
				sunk += 1
			end
			local dx, dz = part.Position.X - fx, part.Position.Z - fz
			if math.sqrt(dx * dx + dz * dz) > reach then
				far += 1
			end
		end
		check(
			"arabalar süs: sabit, çarpışmasız, sorgusuz, dokunmasız, gölgesiz",
			#carParts == nearCars and loose == 0,
			`{loose}/{#carParts}`
		)
		check("arabalar düz SmoothPlastic, ışıksız", glowing == 0, `{glowing} parlak`)
		check(
			"arabalar bütün hat şeritlerinin altında",
			high == 0,
			string.format("tepe yol + %.3f, şerit tepesi yol + %.3f", carTop - City.ROAD_Y, ribbonTop - City.ROAD_Y)
		)
		check("arabalar bakılan yerin çevresinde", far == 0, `{far} araba {math.floor(reach)} stud'dan uzakta`)
		check("arabalar hiçbir yolun altında kalmaz", sunk == 0, `{sunk} araba ana yol yüzünün altında`)
		local carPart = carParts[1]
		local before = carPart and carPart.Position
		local moves = Sim.bulkMoves
		Sim.advance(1)
		local after = carPart and carPart.Position
		check(
			"arabalar ilerliyor, kare başına en çok bir BulkMoveTo",
			before ~= nil and after ~= nil and (after - before).Magnitude > 2 and Sim.bulkMoves - moves <= 30,
			`{Sim.bulkMoves - moves} çağrı / 30 kare`
		)
		Dump.parts(Sim, workspace, function(line)
			if string.find(line, "^P|ClientTraffic") then
				showcase(line)
			end
		end)
		Sim.advance(10)
		local laterCars, laterPooled = traffic()
		check(
			"araba havuzu büyümüyor (en çok 15 örnek)",
			laterPooled <= Rules.MAX and laterPooled >= pooled and laterCars > 0,
			`{pooled} → {laterPooled} örnek, {laterCars} araba`
		)
		runIn("client", "kamera uzaklaştı", function()
			CameraApi.focusOn(hub.x, hub.z, Rules.FAR + 150)
		end)
		Sim.advance(1.5)
		local goneCars = traffic()
		check("kamera 600 stud'dan uzakken araba yok", goneCars == 0, `{goneCars} araba`)
		runIn("client", "vitrin kamerasına dönüldü", function()
			CameraApi.focusOn(fx0, fz0, distance0)
		end)
		Sim.advance(1)
	end
	if World and #sampleDepots > 0 then
		runIn("server", "garaj vitrini kalktı", function()
			for _, index in sampleDepots do
				World.setGarageOwner(index, nil, nil)
				World.setGarageLevel(index, 1)
			end
		end)
	end

	-- ---------------------------------------------------------------- başka oyuncunun hatları (ortak harita)
	-- İkinci oyuncu katılır, araç alıp hat açar (istekleri kendi istemcisinden gelir gibi: Sim.fireServerAs). İlk
	-- oyuncunun istemcisi o hattı ince ve soluk, kendi hatlarının altında çizer; o oyuncunun aracı soluk şeride oturur.
	-- Yeniden eşitlemede tam liste gelir (düğüm konumları yeniden gelmez); oyuncu çıkınca hat da araç da kalkar.
	section("Başka oyuncunun hatları")
	errorsBefore = #Sim.errors
	local clientLines = workspace:FindFirstChild("ClientLines")
	local otherFolder = clientLines and clientLines:FindFirstChild("Diger")
	check("başka oyuncuların şerit klasörü var (ClientLines.Diger)", otherFolder ~= nil)
	local lineRendererModule = scripts and scripts:FindFirstChild("LineRenderer", true)
	local otherLinesModule = scripts and scripts:FindFirstChild("OtherLines", true)
	local codec, style = nil, nil
	runIn("client", "ortak harita modülleri", function()
		codec = Sim.require("client", Shared.Util.LineMapCodec)
		style = Sim.require("client", Shared.Style)
	end)
	-- hat renkleri canlı ve ayrı: gri / kahve yok (HSV doygunluğu ve parlaklığı ≥ 0,6), iki renk birbirine yakın değil;
	-- kendi hatları 1,2–1,3 kat kalın; başka oyuncunun soluk tonu renkli kalır (Style.mute'tan doygun)
	if style then
		local function hsv(color)
			local high, low = math.max(color.R, color.G, color.B), math.min(color.R, color.G, color.B)
			return (if high > 0 then (high - low) / high else 0), high
		end
		local dull, closest, faint = {}, math.huge, {}
		for index, color in style.lines do
			local saturation, value = hsv(color)
			if saturation < 0.6 or value < 0.6 then
				table.insert(dull, `{index}`)
			end
			local soft = hsv(style.muteLine(color))
			if soft < 0.3 or soft <= hsv(style.mute(color)) then
				table.insert(faint, `{index}`)
			end
			for other = index + 1, #style.lines do
				local second = style.lines[other]
				local dr, dg, db = color.R - second.R, color.G - second.G, color.B - second.B
				closest = math.min(closest, math.sqrt(dr * dr + dg * dg + db * db))
			end
		end
		check(
			"hat renkleri canlı (gri / kahve yok) ve birbirinden ayrı",
			#style.lines == 12 and #dull == 0 and closest > 0.15,
			`soluk: {table.concat(dull, ",")}; en yakın iki renk {string.format("%.2f", closest)}`
		)
		check(
			"başka oyuncunun hat tonu renkli (Style.muteLine, Style.mute'tan doygun)",
			#faint == 0,
			table.concat(faint, ",")
		)
		check(
			"kendi hatları 1,2–1,3 kat kalın, başkalarınınki kendi hatlarından ince",
			style.LINE_OWN_SCALE >= 1.2
				and style.LINE_OWN_SCALE <= 1.3
				and style.LINE_OTHER_SCALE / style.LINE_OWN_SCALE < 0.6,
			`{style.LINE_OWN_SCALE} / {style.LINE_OTHER_SCALE}`
		)
	end
	local function sendAs(who, name, ...)
		local remote = remotes:FindFirstChild(name)
		if not remote then
			check("uzak olay var: " .. name, false)
			return
		end
		Sim.fireServerAs(who, remote, ...)
		Sim.advance(0.5)
	end
	-- kendi şeritleri: ClientLines altındaki hat klasörleri (başka oyuncuların klasörü ve önizleme hariç)
	local function ownRibbons()
		local list = {}
		for _, folder in (if clientLines then clientLines:GetChildren() else {}) do
			if folder.Name ~= "Diger" and folder.Name ~= "Onizleme" then
				table.insert(list, folder)
			end
		end
		return list
	end

	local mapBefore = #inbox.LineMap
	local neighbour = Sim.addPlayer("Komsu", 1002, "en-us")
	Sim.advance(3)
	check("komşu oyuncu katıldı", Sim.kicked[neighbour] == nil, Sim.kicked[neighbour])
	sendAs(neighbour, "RequestSync")
	local neighbourDepot = nil
	if Systems and Systems:FindFirstChild("Garages") then
		runIn("server", "komşunun garajı", function()
			local index = Sim.require("server", Systems.Garages).indexOf(neighbour)
			neighbourDepot = index and City.DEPOTS[index]
		end)
	end
	check("komşuya garaj verildi", neighbourDepot ~= nil)
	local cheapestBus = nil
	for _, bus in Config.BUSES do
		if not bus.pass and (not cheapestBus or bus.price < cheapestBus.price) then
			cheapestBus = bus
		end
	end
	if neighbourDepot and cheapestBus and codec and style then
		-- komşunun garajına yakın iki durak (120–500 birim arası)
		local byDistance = table.clone(City.STOPS)
		table.sort(byDistance, function(a, b)
			return (a.x - neighbourDepot.x) ^ 2 + (a.z - neighbourDepot.z) ^ 2
				< (b.x - neighbourDepot.x) ^ 2 + (b.z - neighbourDepot.z) ^ 2
		end)
		local stopA, stopB = byDistance[1], nil
		for index = 2, #byDistance do
			local gap = math.sqrt((byDistance[index].x - stopA.x) ^ 2 + (byDistance[index].z - stopA.z) ^ 2)
			if gap > 120 and gap < 500 then
				stopB = byDistance[index]
				break
			end
		end
		stopB = stopB or byDistance[2]
		sendAs(neighbour, "BuyBus", cheapestBus.id)
		sendAs(neighbour, "CreateLine", stopA.id, stopB.id)
		Sim.advance(2)
		local profile = serverProfile(neighbour)
		local foreignLine = profile and profile.lines[1]
		local foreignBus = profile and profile.buses[1]
		check(
			"komşu hat açtı, aracı hatta",
			foreignLine ~= nil and foreignBus ~= nil and foreignBus.line == foreignLine.id,
			`{stopA.id} ↔ {stopB.id}`
		)

		-- sunucunun yolladığı: komşunun hattı düğüm numaralarıyla; kendi hatları bu olayla gelmez
		local record, bytes, nodes, ownSeen = nil, 0, 0, false
		for index = mapBefore + 1, #inbox.LineMap do
			local raw = inbox.LineMap[index][1]
			local message = codec.decode(raw)
			if message then
				bytes += buffer.len(raw)
				for _, owner in message.owners do
					ownSeen = ownSeen or owner.owner == player.UserId
					for _, route in owner.routes do
						nodes += #route.nodes
						if
							owner.owner == neighbour.UserId
							and foreignLine
							and route.id == foreignLine.id
							and #route.nodes > 0
						then
							record = route
						end
					end
				end
			end
		end
		check("komşunun hattı LineMap ile geldi (düğüm numaralarıyla)", record ~= nil and #record.nodes >= 2)
		check("kendi hatları LineMap ile gelmedi", not ownSeen)
		check(
			"LineMap yükü küçük (düğüm başına en çok 14 bayt)",
			nodes > 0 and bytes <= 64 + 14 * nodes,
			`{bytes} bayt, {nodes} düğüm`
		)
		print(`  komşu: {stopA.name} ↔ {stopB.name}, {record and #record.nodes or 0} düğüm, {bytes} bayt`)

		-- istemcinin çizdiği: ince, soluk, kendi şeritlerinin altında; anahtar "<UserId>:<hat>"
		local key = foreignLine and `{neighbour.UserId}:{foreignLine.id}` or "?"
		local ribbon = otherFolder and otherFolder:FindFirstChild(key)
		check("komşunun hattı çizildi", ribbon ~= nil and #ribbon:GetChildren() > 0, key)
		local ownWidth, ownTop = nil, math.huge
		for _, folder in ownRibbons() do
			for _, part in folder:GetChildren() do
				if part.Name == "Serit" then
					ownWidth = ownWidth or part.Size.X
					ownTop = math.min(ownTop, part.Position.Y + part.Size.Y / 2)
				end
			end
		end
		local otherWidth, otherTop, colorOk = nil, -math.huge, ribbon ~= nil and record ~= nil
		if ribbon and record then
			local expected = style.muteLine(style.lineColor(record.color))
			for _, part in ribbon:GetChildren() do
				if part.Name == "Serit" then
					otherWidth = otherWidth or part.Size.X
					otherTop = math.max(otherTop, part.Position.Y + part.Size.Y / 2)
				end
				local color = part.Color
				colorOk = colorOk
					and math.abs(color.R - expected.R) < 1e-6
					and math.abs(color.G - expected.G) < 1e-6
					and math.abs(color.B - expected.B) < 1e-6
			end
		end
		local ratio = if ownWidth and otherWidth then otherWidth / ownWidth else 0
		local wantedRatio = style.LINE_OTHER_SCALE / style.LINE_OWN_SCALE
		check(
			"komşunun şeridi ince (kendi şeridin ~%44'ü; kendi hatların 1,25 kat kalın)",
			math.abs(ratio - wantedRatio) < 0.04 and ratio < 0.6,
			`oran {ratio}`
		)
		check("komşunun şeridi soluk renkte (Style.muteLine)", colorOk)
		-- soluk ama renkli: gri değil (HSV doygunluğu ≥ 0,3), kendi rengininkinden açık
		local tinted, tintDetail = false, "şerit yok"
		if record then
			local base = style.lineColor(record.color)
			local soft = style.muteLine(base)
			local high, low = math.max(soft.R, soft.G, soft.B), math.min(soft.R, soft.G, soft.B)
			local saturation = if high > 0 then (high - low) / high else 0
			local brighter = soft.R + soft.G + soft.B > base.R + base.G + base.B
			tinted = saturation >= 0.3 and brighter
			tintDetail = string.format("doygunluk %.2f", saturation)
		end
		check("komşunun şeridi renkli (gri değil), kendi renginden açık", tinted, tintDetail)
		check("komşunun şeridi kendi hatlarının altında", otherTop < ownTop, `üst yüz {otherTop} / {ownTop}`)
		local state = lastState()
		for _, line in (if state then state.lines else {}) do
			if foreignLine and line.id == foreignLine.id then
				local own = clientLines:FindFirstChild(line.id)
				local part = own and own:FindFirstChild("Serit")
				check(
					`aynı kimlikli kendi hattı ({line.id}) ayrı ve canlı renkte`,
					part ~= nil and part.Color == style.lineColorFor(line.id)
				)
			end
		end

		-- komşunun aracı iki durak arasında giderken soluk şeridin üstünde (LineRenderer.snap uzaklığı ≈ 0)
		local busKey = foreignBus and `{neighbour.UserId}:{foreignBus.id}` or "?"
		local onRibbon, samples = 0, 0
		if foreignBus and busRenderer and lineRendererModule and Systems:FindFirstChild("BusSim") then
			for _ = 1, 400 do
				if samples >= 20 then
					break
				end
				Sim.advance(0.5)
				local status = nil
				runIn("server", "komşu aracın durumu", function()
					status = Sim.require("server", Systems.BusSim).status(neighbour, foreignBus.id)
				end)
				if status == "driving" then
					runIn("client", "komşu aracın konumu", function()
						local position = Sim.require("client", busRenderer).position(busKey)
						if position then
							local found, _, _, _, _, _, distance = Sim.require("client", lineRendererModule)
								.snap(key, position.X, position.Z, 0)
							samples += 1
							if found and distance < 0.05 then
								onRibbon += 1
							end
						end
					end)
				end
			end
		end
		check(
			"komşunun aracı soluk şeridin üstünde gidiyor",
			samples >= 5 and onRibbon >= samples * 0.6,
			`{onRibbon}/{samples} örnek`
		)

		-- yeniden eşitleme: komşunun tam listesi gelir, düğüm konumları yeniden gelmez, şerit yerinde kalır
		local mapCount = #inbox.LineMap
		send("RequestSync")
		Sim.advance(1)
		local snapshot = nil
		for index = mapCount + 1, #inbox.LineMap do
			local message = codec.decode(inbox.LineMap[index][1])
			for _, owner in (if message then message.owners else {}) do
				if owner.owner == neighbour.UserId and owner.full and #owner.routes >= 1 then
					snapshot = message
				end
			end
		end
		check("yeniden eşitlemede komşunun tam listesi geldi", snapshot ~= nil)
		check("bilinen düğümlerin konumu yeniden gelmedi", snapshot ~= nil and #snapshot.positions == 0)
		check("yeniden eşitlemeden sonra şerit yerinde", otherFolder:FindFirstChild(key) ~= nil)

		-- komşu çıkar: hattı ve aracı kalkar, kendi hatları yerinde kalır
		local ownCount = #ownRibbons()
		Sim.removePlayer(neighbour)
		Sim.advance(2)
		check("komşu çıkınca hattı kalktı", otherFolder:FindFirstChild(key) == nil)
		local known = nil
		if otherLinesModule then
			runIn("client", "başka oyuncu hatları sayıldı", function()
				known = Sim.require("client", otherLinesModule).count()
			end)
		end
		check("istemcide başka oyuncu hattı kalmadı", known == 0, tostring(known))
		check("komşunun aracı kalktı", busFolder ~= nil and busFolder:FindFirstChild(busKey) == nil)
		check("kendi hatları yerinde", #ownRibbons() == ownCount and ownCount >= 1, `{ownCount} → {#ownRibbons()}`)
	else
		Sim.removePlayer(neighbour)
		Sim.advance(1)
	end
	check("ortak harita denemesinde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])

	-- ---------------------------------------------------------------- sesler
	section("Sesler (müzik, efektler ve ayarlar)")
	errorsBefore = #Sim.errors
	local SoundService = game:GetService("SoundService")
	local soundFolder = SoundService:FindFirstChild("OyunSesleri")
	local spriteUri = Sounds and Sounds.uri(Sounds.SPRITE_ID)
	local musicUri = Sounds and Sounds.uri(Sounds.MUSIC_ID)
	local soundController = nil
	do
		local scripts = player:FindFirstChild("PlayerScripts")
		local module = scripts and scripts:FindFirstChild("SoundController", true)
		if module then
			runIn("client", "SoundController okundu", function()
				soundController = Sim.require("client", module)
			end)
		end
	end
	check("SoundController yüklendi", soundController ~= nil)
	check("ses klasörü kuruldu (SoundService.OyunSesleri)", soundFolder ~= nil)
	local validRegions, badRegion = false, nil
	if Sounds then
		validRegions, badRegion = Sounds.validRegions()
	end
	check("efekt bölgeleri dosyanın içinde ve sıralı", validRegions, badRegion)

	-- sprite'tan çalınan parçanın adı (başlangıç saniyesinden)
	local function effectOf(entry)
		for name, region in (if Sounds then Sounds.REGIONS else {}) do
			if math.abs(entry.start - region.start) < 1e-6 then
				return name
			end
		end
		return nil
	end
	local function effectsSince(mark)
		local list = {}
		for index = mark + 1, #Sim.soundLog do
			local entry = Sim.soundLog[index]
			if entry.id == spriteUri then
				table.insert(list, { name = effectOf(entry) or "?", volume = entry.volume, entry = entry })
			end
		end
		return list
	end
	local function namesSince(mark)
		local names = {}
		for _, item in effectsSince(mark) do
			table.insert(names, item.name)
		end
		return names
	end
	local function playedSince(mark, name)
		return table.find(namesSince(mark), name) ~= nil
	end
	local function serverSettings()
		local profile = serverProfile(player)
		return if profile and profile.settings then profile.settings else {}
	end

	local music = soundFolder and soundFolder:FindFirstChild("Muzik")
	local effectsGroup = soundFolder and soundFolder:FindFirstChild("EfektGrubu")
	local musicGroup = soundFolder and soundFolder:FindFirstChild("MuzikGrubu")
	if musicUri then
		check(
			"müzik sesi kuruldu (döngüde, müzik grubunda)",
			music ~= nil and music.SoundId == musicUri and music.Looped == true and music.SoundGroup == musicGroup,
			music and `{music.SoundId} döngü={music.Looped}`
		)
	end
	if spriteUri then
		local voices, wrong = 0, 0
		for _, child in (if soundFolder then soundFolder:GetChildren() else {}) do
			if child.Name == "Efekt" then
				voices += 1
				if
					child.SoundId ~= spriteUri
					or child.PlaybackRegionsEnabled ~= true
					or child.SoundGroup ~= effectsGroup
				then
					wrong += 1
				end
			end
		end
		check(
			"efekt sesleri havuzda (bölgeli çalma açık, en çok 8)",
			voices >= 1 and voices <= 8 and wrong == 0,
			`{voices} ses, {wrong} yanlış`
		)
	end

	-- kart ve satırlar; kart kapalıysa hoparlörle açılır (düğme taraması onu açık bırakmış olabilir)
	local speaker = guiNamed("Ses")
	local menu = guiNamed("SesMenusu")
	local cover = guiNamed("SesMenusuOrtu")
	local musicRow = guiNamed("MuzikSatiri")
	local effectsRow = guiNamed("EfektSatiri")
	check(
		"hoparlör düğmesi ve ses kartı kuruldu",
		speaker ~= nil and menu ~= nil and cover ~= nil and musicRow ~= nil and effectsRow ~= nil
	)
	local function speakerGlyph()
		local glyph = speaker and speaker:FindFirstChild("Simge")
		return glyph and glyph:GetAttribute("Tur")
	end
	local function rowShows(row, on)
		local label = row and row:FindFirstChild("Durum")
		return clientText ~= nil
			and label ~= nil
			and label.Text == (if on then clientText.Sound.on else clientText.Sound.off)
	end
	if menu and menu.Visible then
		click(cover)
	end
	check("ses kartı başta kapalı", menu ~= nil and menu.Visible == false)
	click(speaker)
	check("hoparlöre dokununca ses kartı açıldı", menu ~= nil and menu.Visible == true and cover.Visible == true)

	-- iki ses de açık olsun (düğme taraması satırlara da dokundu)
	local settingsNow = serverSettings()
	if settingsNow.music ~= true then
		click(musicRow)
	end
	if settingsNow.sfx ~= true then
		click(effectsRow)
	end
	Sim.advance(1)
	settingsNow = serverSettings()
	check(
		"satırlarla iki ses de açıldı (kayıtta)",
		settingsNow.music == true and settingsNow.sfx == true,
		`müzik={tostring(settingsNow.music)} efekt={tostring(settingsNow.sfx)}`
	)
	local synced = lastState()
	check(
		"State ayarları taşıyor",
		synced ~= nil and synced.settings ~= nil and synced.settings.music == true and synced.settings.sfx == true
	)
	check('satırlar "Açık" gösteriyor', rowShows(musicRow, true) and rowShows(effectsRow, true))
	check("hoparlör simgesi: ses", speakerGlyph() == "sound", tostring(speakerGlyph()))
	if musicUri and music then
		Sim.advance(Sounds.MUSIC_FADE_IN + 1)
		check(
			"müzik çalıyor, kısık sesle (açılış bitti)",
			music.IsPlaying == true and math.abs(music.Volume - Sounds.MUSIC_VOLUME) < 1e-6,
			`çalıyor={tostring(music.IsPlaying)} ses={music.Volume}`
		)
		check("SoundController müziği çalıyor sayıyor", soundController ~= nil and soundController.musicPlaying())
	end

	if spriteUri then
		-- kart kapanışı ve açılışı; açılışta dokunuş sesi açılış sesinin içinde kaybolur (tek ses)
		local mark = #Sim.soundLog
		click(cover)
		check("örtüye dokununca kart kapandı", menu.Visible == false and cover.Visible == false)
		check('kart kapanırken "close" çaldı', playedSince(mark, "close"), table.concat(namesSince(mark), ","))
		mark = #Sim.soundLog
		click(speaker)
		check(
			'kart açılırken "open" çaldı (dokunuş sesi ayrıca çalmadı)',
			playedSince(mark, "open") and not playedSince(mark, "tap"),
			table.concat(namesSince(mark), ",")
		)

		-- panel açılınca ses kartı sessizce kapanır; panelin açılış ve kapanış sesleri (önceki bölümlerden açık
		-- kalan panel varsa önce kapanır: açık paneli yeniden açmak onu kapatır)
		local clientScripts = player:FindFirstChild("PlayerScripts")
		local routerModule = clientScripts and clientScripts:FindFirstChild("Router", true)
		local openRoute = nil
		if routerModule then
			runIn("client", "Router okundu", function()
				openRoute = Sim.require("client", routerModule).current()
			end)
		end
		if openRoute ~= nil then
			click(guiNamed("Kapat"))
			Sim.advance(0.5)
			if not menu.Visible then
				click(speaker)
			end
		end
		mark = #Sim.soundLog
		click(barButton("goals"))
		check("panel açılınca ses kartı kapandı", menu.Visible == false)
		check('panel açılırken "open" çaldı', playedSince(mark, "open"), table.concat(namesSince(mark), ","))
		mark = #Sim.soundLog
		click(guiNamed("Kapat"))
		check('panel kapanırken "close" çaldı', playedSince(mark, "close"), table.concat(namesSince(mark), ","))

		-- sunucunun hata bildirimi
		local notifyModule = Lib and Lib:FindFirstChild("Notify")
		if notifyModule then
			mark = #Sim.soundLog
			runIn("server", "hata bildirimi yollandı", function()
				Sim.require("server", notifyModule).send(player, "deneme", "error")
			end)
			Sim.advance(0.5)
			check('hata bildiriminde "error" çaldı', playedSince(mark, "error"), table.concat(namesSince(mark), ","))
		end

		-- gelir "dinn"i: 0,1 sn arayla 18 gelir olayı → en çok 0,6 sn'de bir çalar, art arda geldikçe kısılır, perdesi
		-- biraz oynar; "+$" yazısı biraz büyük ve para yeşili
		local earnedRemote = remotes:FindFirstChild("Earned")
		if earnedRemote then
			mark = #Sim.soundLog
			for _ = 1, 18 do
				Sim.run("server", function()
					earnedRemote:FireClient(player, { key = "1001:deneme", amount = 50, x = 0, z = 0 })
				end)
				Sim.advance(0.1)
			end
			local volumes, speeds, pitched, otherSpeed = {}, {}, true, true
			for _, item in effectsSince(mark) do
				if item.name == "cash" then
					table.insert(volumes, item.volume)
					local speed = item.entry.speed or 1
					table.insert(speeds, string.format("%.6f", speed))
					pitched = pitched and math.abs(speed - 1) <= Sounds.CASH_PITCH + 1e-9
				elseif (item.entry.speed or 1) ~= 1 then
					otherSpeed = false
				end
			end
			check("gelir sesi seyreltildi (1,8 sn'de 2–4 kez)", #volumes >= 2 and #volumes <= 4, `{#volumes} kez`)
			check(
				"gelir sesinin perdesi hafifçe oynar (hız 1 ± 0,05), öbür efektler 1",
				pitched and otherSpeed and #speeds >= 2 and speeds[1] ~= speeds[2],
				table.concat(speeds, ", ")
			)
			local effectsFolder = workspace:FindFirstChild("ClientEffects")
			local floaterSize, floaterColor, floaterText = nil, nil, nil
			for _, part in (if effectsFolder then effectsFolder:GetChildren() else {}) do
				local board = part.Name == "KazancYazisi" and part:FindFirstChild("Yazi")
				local label = board and board:FindFirstChild("Tutar")
				if board and label and board.Enabled then
					floaterSize, floaterColor, floaterText = board.Size, label.TextColor3, label.Text
				end
			end
			local green = Types.Color3.fromRGB(0x22, 0xA0, 0x6B) -- Theme.Colors.money
			check(
				'kendi "+$" yazısı 1,3 kat (156×34 px) ve para yeşili',
				floaterSize ~= nil
					and floaterSize.X.Offset == 156
					and floaterSize.Y.Offset == 34
					and floaterColor ~= nil
					and math.abs(floaterColor.R - green.R) < 1e-6
					and math.abs(floaterColor.G - green.G) < 1e-6
					and math.abs(floaterColor.B - green.B) < 1e-6,
				`{tostring(floaterText)} {tostring(floaterSize)} {tostring(floaterColor)}`
			)
			local inRange = true
			for _, volume in volumes do
				if volume > Sounds.VOLUMES.cash + 1e-9 or volume < Sounds.VOLUMES.cash * Sounds.MIN_SCALE - 1e-9 then
					inRange = false
				end
			end
			check(
				"art arda gelir sesi kısıldı",
				inRange and #volumes >= 2 and volumes[#volumes] < volumes[1],
				table.concat(volumes, ", ")
			)
			Sim.advance(0.5)
		end

		-- efektleri kapat (kart açık değilse önce aç)
		if not menu.Visible then
			click(speaker)
		end
		mark = #Sim.soundLog
		click(effectsRow)
		Sim.advance(0.5)
		settingsNow = serverSettings()
		check("efektler kapandı (kayıtta)", settingsNow.sfx == false and settingsNow.music == true)
		local stateNow = lastState()
		check("State'te efektler kapalı", stateNow ~= nil and stateNow.settings.sfx == false)
		check('efekt satırı "Kapalı" gösteriyor', rowShows(effectsRow, false))
		check("efekt grubu kısıldı", effectsGroup ~= nil and effectsGroup.Volume == 0)
		if notifyModule then
			runIn("server", "hata bildirimi yollandı", function()
				Sim.require("server", notifyModule).send(player, "deneme", "error")
			end)
		end
		if earnedRemote then
			Sim.run("server", function()
				earnedRemote:FireClient(player, { key = "1001:deneme", amount = 50, x = 0, z = 0 })
			end)
		end
		click(cover)
		click(speaker)
		Sim.advance(1)
		check(
			"efektler kapalıyken hiçbir efekt çalmadı",
			#effectsSince(mark) == 0,
			table.concat(namesSince(mark), ",")
		)
		check("müzik efektlerle birlikte susmadı", music == nil or music.IsPlaying == true)

		-- müziği kapat: söner ve duraklar; iki ses de kapalıyken hoparlör çarpılı
		click(musicRow)
		Sim.advance(Sounds.MUSIC_FADE_OUT + 1)
		settingsNow = serverSettings()
		check("müzik kapandı (kayıtta)", settingsNow.music == false and settingsNow.sfx == false)
		if music then
			check(
				"müzik söndü ve duraklatıldı",
				music.IsPlaying == false and music.IsPaused == true and music.Volume == 0,
				`çalıyor={tostring(music.IsPlaying)} ses={music.Volume}`
			)
		end
		check(
			"SoundController müziği susmuş sayıyor",
			soundController ~= nil and not soundController.musicPlaying()
		)
		check('müzik satırı "Kapalı" gösteriyor', rowShows(musicRow, false))
		check("iki ses kapalıyken hoparlör simgesi çarpılı", speakerGlyph() == "mute", tostring(speakerGlyph()))

		-- efektleri yeniden aç: kısa bir dokunuş sesi onaylar; müzik kapalı kalır (yeniden giriş denetimi için)
		mark = #Sim.soundLog
		click(effectsRow)
		Sim.advance(0.5)
		settingsNow = serverSettings()
		check("efektler yeniden açıldı (kayıtta)", settingsNow.sfx == true and settingsNow.music == false)
		check(
			"efektler açılınca dokunuş sesi çaldı",
			playedSince(mark, "tap"),
			table.concat(namesSince(mark), ",")
		)
		check("efekt grubu açıldı", effectsGroup ~= nil and effectsGroup.Volume == 1)
		check("hoparlör simgesi yeniden: ses", speakerGlyph() == "sound", tostring(speakerGlyph()))
		check("müzik kapalı kaldı", music == nil or music.IsPlaying == false)
	end

	-- geçersiz ayar istekleri: kayıt değişmez
	local beforeInvalid = serverSettings()
	send("SetSetting", "volume", true)
	send("SetSetting", "music", "yes")
	send("SetSetting", "music", true, "fazla")
	send("SetSetting", nil, nil)
	send("SetSetting", { "music" }, true)
	send("SetSetting", "sfx", 0 / 0)
	local afterInvalid = serverSettings()
	check(
		"geçersiz SetSetting istekleri ayarı değiştirmedi",
		afterInvalid.music == beforeInvalid.music and afterInvalid.sfx == beforeInvalid.sfx,
		`müzik={tostring(afterInvalid.music)} efekt={tostring(afterInvalid.sfx)}`
	)
	if menu and menu.Visible then
		click(cover)
	end

	-- şimdiye kadar çalan bütün efektler: bilinen bir bölge, dosyanın içinde, ses düzeyi 0..1
	if spriteUri then
		local counts, unknown, outside = {}, 0, 0
		for _, item in effectsSince(0) do
			counts[item.name] = (counts[item.name] or 0) + 1
			local region = Sounds.REGIONS[item.name]
			local entry = item.entry
			if not region then
				unknown += 1
			elseif
				entry.start < 0
				or entry.stop > Sounds.SPRITE_LENGTH + 1e-6
				or math.abs(entry.stop - region.stop) > 1e-6
				or entry.volume <= 0
				or entry.volume > 1
			then
				outside += 1
			end
		end
		local summary = {}
		for _, name in { "tap", "open", "close", "purchase", "cash", "arrival", "fanfare", "error" } do
			table.insert(summary, `{name} {counts[name] or 0}`)
		end
		print(`  çalan efektler: {table.concat(summary, ", ")}`)
		check("çalan her efekt bilinen bir bölge", unknown == 0, `{unknown} bilinmeyen`)
		check("çalan bölgeler dosyanın içinde", outside == 0, `{outside} taşan`)
		local missing = {}
		for name in Sounds.REGIONS do
			if not counts[name] then
				table.insert(missing, name)
			end
		end
		table.sort(missing)
		check("bütün efektler oyun akışında en az bir kez çaldı", #missing == 0, table.concat(missing, ","))
	end
	if musicUri then
		local starts = 0
		for _, entry in Sim.soundLog do
			if entry.id == musicUri then
				starts += 1
			end
		end
		check("müzik bir kez başlatıldı (sonra kaldığı yerden sürdü)", starts == 1, `{starts} başlatma`)
	end
	check("seslerde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- sen yokken, 2x bileti, arkadaş, hat seviyesi
-- Hat seviyesi (UpgradeLine ve satırdaki düğme), arkadaş bonusu (IsFriendsWithAsync, şirket hapı), süreli 2x bileti
-- (ProcessReceipt: oyuncu yokken bekler, bir alım bir kez, kayıt yazılamazsa onaylanmaz; Mağaza kartı, para hapı) ve
-- "sen yokken" kazancı (kart, "Al", kendiliğinden alım, yeniden girişte süre/sınır). Bölüm sonunda her şey eski hâline.
section("Sen yokken, 2x bileti, arkadaş ve hat seviyesi")
if remotes and Systems and Shared then
	local errorsBefore = #Sim.errors
	local Offline, Boost, Products, Friends, Income, LineLevel, ServerStrings, PlayerData, clientConfig
	runIn("server", "yeni gelir modülleri", function()
		Offline = Sim.require("server", Systems.Offline)
		Boost = Sim.require("server", Systems.Boost)
		Products = Sim.require("server", Systems.Products)
		Friends = Sim.require("server", Systems.Friends)
		Income = Sim.require("server", Systems.Income)
		PlayerData = Sim.require("server", Systems.PlayerData)
		LineLevel = Sim.require("server", Shared.Util.LineLevel)
		ServerStrings = Sim.require("server", Shared.Strings)
	end)
	runIn("client", "istemci ayarları", function()
		clientConfig = Sim.require("client", Shared.Config)
	end)
	-- arayüz ağacını "B1|" satırlarıyla yazar (mock resimler için: ad yolu, görünürlük, boyut, yazı)
	local function dumpNode(tag, root)
		if not root then
			return
		end
		local nodes = { root }
		for _, node in root:GetDescendants() do
			table.insert(nodes, node)
		end
		for _, node in nodes do
			local class = node.ClassName
			if class == "Frame" or class == "TextLabel" or class == "TextButton" then
				local path = {}
				local walk = node
				while walk and walk ~= root do
					table.insert(path, 1, walk.Name)
					walk = walk.Parent
				end
				local size, position = node.Size, node.Position
				local text = if class ~= "Frame" then string.gsub(node.Text, "[|\n]", " ") else ""
				print(table.concat({
					"B1",
					tag,
					if #path > 0 then table.concat(path, "/") else ".",
					class,
					tostring(node.Visible ~= false),
					`{size.X.Scale},{size.X.Offset},{size.Y.Scale},{size.Y.Offset}`,
					`{position.X.Scale},{position.X.Offset},{position.Y.Scale},{position.Y.Offset}`,
					text,
				}, "|"))
			end
		end
	end
	local function serverDo(title, fn)
		runIn("server", title, fn)
		Sim.advance(0.5)
	end
	local function refresh()
		serverDo("durum yenilendi", function()
			PlayerData.changed.fire(player)
		end)
		return lastState()
	end
	if not (Offline and Boost and Products and Friends and Income and PlayerData and LineLevel and clientText) then
		check("yeni gelir modülleri yüklendi", false)
	else
		local profile = serverProfile(player)
		local state = refresh()
		local baseMultiplier = if state then state.multiplier else 0
		check(
			"durumda yeni alanlar: 2x bileti yok, arkadaş yok, bekleyen kazanç yok",
			state ~= nil and state.boostLeft == 0 and state.friends == 0 and state.offline.pending == 0,
			state and `bilet {state.boostLeft}, arkadaş {state.friends}, bekleyen {state.offline.pending}`
		)

		-- 1) hat seviyesi
		local line = state and state.lines[1]
		check(
			"hat seviyesi: ilk hat Normal, bedeli durumda",
			line ~= nil and line.level == 0 and (line.upgradeCost or 0) > 0
		)
		if line and profile then
			serverDo("para eklendi", function()
				PlayerData.addMoney(player, 5e6)
			end)
			local cost1 = line.upgradeCost
			-- seferler gönderim sırasında para ekleyebilir: harcama = düşen para + o arada kazanılan
			local function spentSince(money: number, earned: number): number
				return (money - profile.money) + (profile.totalEarned - earned)
			end
			local moneyBefore, earnedBefore = profile.money, profile.totalEarned
			send("UpgradeLine", line.id, 2) -- seviye atlanamaz
			send("UpgradeLine", line.id, "1") -- bozuk sayı
			send("UpgradeLine", "h999", 1)
			check(
				"hat seviyesi: geçersiz istekler bir şey değiştirmedi",
				spentSince(moneyBefore, earnedBefore) == 0 and (profile.lines[1].level or 0) == 0
			)
			moneyBefore, earnedBefore = profile.money, profile.totalEarned
			send("UpgradeLine", line.id, 1)
			state = lastState()
			local upgraded = nil
			for _, info in (if state then state.lines else {}) do
				if info.id == line.id then
					upgraded = info
				end
			end
			check(
				"hat seviyesi: Hızlı oldu, bedel düştü, sıradaki bedel daha yüksek",
				upgraded ~= nil
					and upgraded.level == 1
					and math.abs(spentSince(moneyBefore, earnedBefore) - cost1) < 1
					and (upgraded.upgradeCost or 0) > cost1,
				upgraded and `seviye {upgraded.level}, harcanan {spentSince(moneyBefore, earnedBefore)}, bedel {cost1}`
			)
			local tr = ServerStrings.tr
			local upgradedText = false
			for index = math.max(#inbox.Notify - 3, 1), #inbox.Notify do
				local text = inbox.Notify[index][1]
				upgradedText = upgradedText
					or (typeof(text) == "string" and string.find(text, "Hızlı", 1, true) ~= nil)
			end
			check("hat seviyesi: bildirim geldi", upgradedText and tr.LineUpgraded ~= nil)
			local afterOne, earnedOne = profile.money, profile.totalEarned
			send("UpgradeLine", line.id, 1) -- eski durumdan gelen ikinci dokunuş
			check(
				"hat seviyesi: aynı istek iki kez yükseltmedi",
				spentSince(afterOne, earnedOne) == 0 and profile.lines[1].level == 1
			)
			-- seviyenin çarpanı gelire girer (BusSim, Income × LineLevel)
			check(
				"hat seviyesi: çarpan +%25",
				math.abs(LineLevel.factor(Config, profile.lines[1].level) - 1.25) < 1e-9
			)

			-- arayüz: satırdaki düğme (ilk dokunuş bedel, ikincisi yükseltir)
			click(barButton("lines"))
			local row = nil
			for _, item in (if playerGui then playerGui:GetDescendants() else {}) do
				if item.Name == "Hat" and item:GetAttribute("LineId") == line.id then
					row = item
				end
			end
			local chip = row and row:FindFirstChild("HatSeviyesi")
			local fill, lines = clientText.fill, clientText.Lines
			check(
				"hatlar paneli: seviye düğmesi “Hızlı ↑”, 44 px yüksek",
				chip ~= nil and chip.Text == fill(lines.levelChip, { level = "Hızlı" }) and chip.Size.Y.Offset >= 44,
				chip and chip.Text
			)
			click(chip)
			state = lastState()
			local nextCost = upgraded and upgraded.upgradeCost or 0
			check(
				"hatlar paneli: ilk dokunuş bedeli gösterir, yükseltmez",
				chip ~= nil
					and chip.Text == fill(lines.levelConfirm, { cost = clientFormat.compact(nextCost) })
					and profile.lines[1].level == 1,
				chip and chip.Text
			)
			dumpNode("lines-confirm", row)
			click(chip)
			Sim.advance(0.5)
			check(
				"hatlar paneli: ikinci dokunuş Ekspres yaptı",
				profile.lines[1].level == 2
					and chip ~= nil
					and chip.Text == fill(lines.levelChip, { level = "Ekspres" }),
				chip and `{profile.lines[1].level} {chip.Text}`
			)
			-- en üst seviye
			serverDo("en üst seviye", function()
				profile.lines[1].level = 3
				PlayerData.changed.fire(player)
			end)
			state = lastState()
			check(
				"hat seviyesi: en üstte bedel yok, düğme “VIP Hat ✓”",
				state ~= nil
					and state.lines[1].upgradeCost == nil
					and chip ~= nil
					and chip.Text == fill(lines.levelMax, { level = "VIP Hat" }),
				chip and chip.Text
			)
			dumpNode("lines-max", row)
			local atMax, earnedMax = profile.money, profile.totalEarned
			send("UpgradeLine", line.id, 4)
			send("UpgradeLine", line.id, 3)
			check(
				"hat seviyesi: en üstte yükseltme yok",
				spentSince(atMax, earnedMax) == 0 and profile.lines[1].level == 3
			)
			serverDo("seviye geri", function()
				profile.lines[1].level = 1
				PlayerData.changed.fire(player)
			end)
			dumpNode("lines-normal", row)
			click(guiNamed("Kapat"))
		end

		-- 2) arkadaş bonusu
		local queries = Sim.friendQueries
		Sim.friends["1001:3001"] = true
		Sim.friends["1001:3002"] = true
		Sim.friends["1001:3003"] = true
		local friendA = Sim.addPlayer("ArkadasA", 3001, "tr-tr")
		Sim.advance(3)
		state = refresh()
		local company = guiNamed("Sirket")
		local companyLabel = company and company:FindFirstChild("Sirket")
		local friendText = clientText.fill(clientText.FriendBonus, { p = 10 })
		check(
			"arkadaş bonusu: bir arkadaş +%10 (çarpan, şirket hapı, bildirim)",
			state ~= nil
				and state.friends == 1
				and math.abs(state.multiplier - baseMultiplier * 1.1) < 1e-6
				and companyLabel ~= nil
				and string.find(companyLabel.Text, friendText, 1, true) ~= nil
				and toastShown(ServerStrings.fill(ServerStrings.tr.FriendHere, { name = "ArkadasA", p = 10 })),
			state
				and `{state.friends} arkadaş, çarpan {state.multiplier} (taban {baseMultiplier}), hap "{companyLabel and companyLabel.Text}"`
		)
		local friendB = Sim.addPlayer("ArkadasB", 3002, "en-us")
		local friendC = Sim.addPlayer("ArkadasC", 3003, "tr-tr")
		Sim.advance(3)
		state = refresh()
		check(
			"arkadaş bonusu: en çok iki arkadaş (+%20)",
			state ~= nil and state.friends == 2 and math.abs(state.multiplier - baseMultiplier * 1.2) < 1e-6,
			state and `{state.friends} arkadaş, çarpan {state.multiplier}`
		)
		check(
			"arkadaş bonusu: sunucu çarpanı da +%20",
			math.abs(Income.timed(player) - 1.2) < 1e-6,
			tostring(Income.timed(player))
		)
		print(`  B1|company|{companyLabel and companyLabel.Text}`)
		local asked = Sim.friendQueries
		Sim.advance(5)
		refresh()
		check(
			"arkadaşlık bir kez sorulur (önbellek)",
			Sim.friendQueries == asked and asked > queries,
			`{asked - queries} sorgu`
		)
		Sim.removePlayer(friendC)
		Sim.removePlayer(friendB)
		Sim.advance(1)
		state = refresh()
		check(
			"arkadaş çıkınca bonus düşer",
			state ~= nil and state.friends == 1,
			state and tostring(state.friends)
		)
		Sim.removePlayer(friendA)
		Sim.advance(1)
		state = refresh()
		check(
			"arkadaşlar gidince bonus yok, hap eski hâlinde",
			state ~= nil
				and state.friends == 0
				and math.abs(state.multiplier - baseMultiplier) < 1e-6
				and companyLabel ~= nil
				and string.find(companyLabel.Text, friendText, 1, true) == nil,
			state and `{state.friends} arkadaş, çarpan {state.multiplier}`
		)
		-- geçici sorgu hatası "arkadaş değil" diye saklanmaz: çift biraz sonra yeniden sorulur
		Sim.friends["1001:3004"] = true
		Sim.friendFailures["1001:3004"] = 1
		local friendD = Sim.addPlayer("ArkadasD", 3004, "tr-tr")
		Sim.advance(3)
		state = refresh()
		check(
			"arkadaş bonusu: sorgu hata verince henüz bonus yok",
			state ~= nil and state.friends == 0 and Sim.friendFailures["1001:3004"] == 0,
			state and tostring(state.friends)
		)
		Sim.advance(50, 0.5)
		state = refresh()
		check(
			"arkadaş bonusu: hatadan sonra yeniden soruldu, bonus geldi",
			state ~= nil and state.friends == 1 and math.abs(state.multiplier - baseMultiplier * 1.1) < 1e-6,
			state and `{state.friends} arkadaş, çarpan {state.multiplier}`
		)
		Sim.removePlayer(friendD)
		Sim.advance(1)
		state = refresh()
		check(
			"arkadaş D çıkınca bonus düşer",
			state ~= nil and state.friends == 0,
			state and tostring(state.friends)
		)
		table.clear(Sim.friends)
		table.clear(Sim.friendFailures)

		-- 3) süreli 2x bileti (ProcessReceipt)
		local IDS = { boost15 = 9015, boost60 = 9060, boost240 = 9240 }
		local realProducts = Config.DEV_PRODUCTS
		Config.DEV_PRODUCTS = table.freeze(table.clone(IDS))
		if clientConfig then
			clientConfig.DEV_PRODUCTS = table.freeze(table.clone(IDS))
		end
		local Granted = Types.Enum.ProductPurchaseDecision.PurchaseGranted
		local NotYet = Types.Enum.ProductPurchaseDecision.NotProcessedYet
		local MarketplaceService = game:GetService("MarketplaceService")
		check("ProcessReceipt'in sahibi Products", MarketplaceService.ProcessReceipt == Products.process)
		local function receipt(id, userId, product)
			local decision = nil
			runIn("server", "ProcessReceipt", function()
				decision = Products.process({
					PurchaseId = id,
					PlayerId = userId,
					ProductId = product,
					CurrencySpent = 49,
					PlaceIdWherePurchased = 0,
				})
			end, 6000)
			return decision
		end
		check("oyuncu sunucuda değilse alım bekler", receipt("alim-0", 31337, IDS.boost15) == NotYet)
		check(
			"bilinmeyen ürün onaylanmaz",
			receipt("alim-x", 1001, 123456) == NotYet and profile and profile.boostLeft == 0
		)
		check(
			"bozuk alım onaylanmaz",
			receipt(nil, 1001, IDS.boost15) == NotYet and receipt("", 1001, IDS.boost15) == NotYet
		)
		local saves = Sim.stores["DataStore:OtobusImparatoru_v1:global"]
		local decision = receipt("alim-1", 1001, IDS.boost15)
		local savedRecord = saves and saves["u_1001"]
		local savedData = savedRecord and savedRecord.data
		check(
			"alım: 15 dk eklendi, kayda yazıldı, sonra onaylandı",
			decision == Granted
				and profile ~= nil
				and profile.boostLeft > 880
				and profile.boostLeft <= 900
				and savedData ~= nil
				and savedData.receipts ~= nil
				and table.find(savedData.receipts, "alim-1") ~= nil
				and (savedData.boostLeft or 0) > 880,
			`{decision}, kalan {profile and profile.boostLeft}`
		)
		local leftAfter = profile and profile.boostLeft or 0
		check(
			"aynı alım ikinci kez verilmez (onaylanır)",
			receipt("alim-1", 1001, IDS.boost15) == Granted and profile ~= nil and profile.boostLeft <= leftAfter
		)
		-- kayıt yazılamazsa onay yok; yeniden sorulunca ürün ikinci kez verilmez, yalnız kayıt yeniden denenir
		Sim.updateFaults["u_1001"] = { "before", "before", "before", "before", "before", "before", "before", "before" }
		local beforeFault = profile and profile.boostLeft or 0
		local failed = receipt("alim-2", 1001, IDS.boost60)
		Sim.updateFaults["u_1001"] = nil
		local afterFault = profile and profile.boostLeft or 0
		check(
			"kayıt yazılamadı: alım onaylanmadı",
			failed == NotYet and afterFault > beforeFault + 3000,
			`{failed}, {beforeFault} → {afterFault}`
		)
		local retried = receipt("alim-2", 1001, IDS.boost60)
		check(
			"yeniden sorulunca onaylandı, süre ikinci kez eklenmedi",
			retried == Granted and profile ~= nil and profile.boostLeft <= afterFault,
			`{retried}, {afterFault} → {profile and profile.boostLeft}`
		)
		state = refresh()
		check(
			"2x bileti: durumda süre, çarpan iki katı",
			state ~= nil and state.boostLeft > 4000 and math.abs(state.multiplier - baseMultiplier * 2) < 1e-6,
			state and `{state.boostLeft} sn, çarpan {state.multiplier}`
		)
		check(
			"2x bileti: sunucu çarpanı",
			Boost.multiplier(player) == 2 and math.abs(Income.timed(player) - 2) < 1e-9
		)
		local pill = guiNamed("Bilet")
		check(
			"para hapında “2x …” görünüyor",
			pill ~= nil and pill.Visible == true and string.sub(pill.Text, 1, 3) == "2x ",
			pill and `{pill.Visible} "{pill.Text}"`
		)
		local countdownFrom = profile and profile.boostLeft or 0
		Sim.advance(6)
		check(
			"2x bileti oyunda geçen sürede azalır",
			profile ~= nil and profile.boostLeft < countdownFrom - 4 and profile.boostLeft > countdownFrom - 8,
			`{countdownFrom} → {profile and profile.boostLeft}`
		)
		print(`  B1|pill|{pill and pill.Text}`)
		-- Mağaza kartı: üç bilet, fiyat GetProductInfo'dan; düğme satın alma penceresi açar
		click(barButton("passes"))
		Sim.advance(1)
		local card = guiNamed("Bilet2x")
		local b15 = card and card:FindFirstChild("Bilet15", true)
		local b240 = card and card:FindFirstChild("Bilet240", true)
		local status = card and card:FindFirstChild("Kalan", true)
		local prompts = #Sim.prompts
		check(
			"Mağaza: 2x bileti kartı, fiyatlı düğmeler, kalan süre",
			card ~= nil
				and card.Visible == true
				and b15 ~= nil
				and b15.Text == clientText.fill(clientText.Passes.boostOption, {
					duration = clientText.fill(clientText.Passes.boostMinutes, { minutes = 15 }),
					price = clientText.fill(clientText.Passes.price, { price = "99" }),
				})
				and b15.Size.Y.Scale == 1
				and status ~= nil
				and string.find(status.Text, "1:", 1, true) ~= nil,
			b15 and `"{b15.Text}" / "{status and status.Text}"`
		)
		dumpNode("store-active", card)
		click(b15)
		local prompt = Sim.prompts[#Sim.prompts]
		check(
			"Mağaza: bilet düğmesi ürün satın alma penceresini açar",
			#Sim.prompts == prompts + 1 and prompt.kind == "Product" and prompt.id == IDS.boost15,
			prompt and `{prompt.kind} {prompt.id}`
		)
		-- sınıra yakınken alınamaz ("Dolu")
		serverDo("sınıra yakın", function()
			profile.boostLeft = Config.BOOST_CAP_MINUTES * 60 - 600
			PlayerData.changed.fire(player)
		end)
		Sim.advance(1)
		check(
			"Mağaza: sınırı aşacak bilet “Dolu”",
			b15 ~= nil and string.find(b15.Text, clientText.Passes.boostFull, 1, true) ~= nil,
			b15 and b15.Text
		)
		prompts = #Sim.prompts
		click(b240)
		check("Mağaza: dolu bilet pencere açmaz", #Sim.prompts == prompts)
		serverDo("bilet bitti", function()
			Boost.clear(player)
		end)
		state = refresh()
		Sim.advance(1)
		check(
			"bilet bitince çarpan ve hap eski hâlinde",
			state ~= nil
				and state.boostLeft == 0
				and math.abs(state.multiplier - baseMultiplier) < 1e-6
				and pill ~= nil
				and pill.Visible == false,
			state and `{state.boostLeft}, çarpan {state.multiplier}`
		)
		-- ürün numaraları 0: kart "Yakında", düğmeler kapalı (Config'teki gerçek numaralar sonra geri konur)
		local NO_PRODUCTS = table.freeze({ boost15 = 0, boost60 = 0, boost240 = 0 })
		Config.DEV_PRODUCTS = NO_PRODUCTS
		if clientConfig then
			clientConfig.DEV_PRODUCTS = NO_PRODUCTS
		end
		click(guiNamed("Kapat"))
		click(barButton("passes"))
		Sim.advance(1)
		prompts = #Sim.prompts
		click(b15)
		check(
			"ürün numarası 0: “Yakında”, pencere açılmaz",
			status ~= nil and status.Text == clientText.Passes.soon and #Sim.prompts == prompts,
			status and status.Text
		)
		dumpNode("store-soon", card)
		click(guiNamed("Kapat"))
		Config.DEV_PRODUCTS = realProducts
		if clientConfig then
			clientConfig.DEV_PRODUCTS = realProducts
		end

		-- 4) sen yokken kazanç
		if profile then
			-- ölçülen hız: anlık çarpanlar hariç, kuramsal en çoğu aşmaz
			Sim.advance(65, 0.1)
			local measured = profile.offline.rate
			local cap = Offline.maxRate(player)
			check(
				"sen yokken: dakikalık hız ölçüldü, kuramsal en çoğu aşmıyor",
				measured > 0 and measured <= cap + 1e-6 and profile.offline.seen > 0,
				`{measured} ≤ {cap}`
			)
			print(`  sen yokken: ölçülen {math.floor(measured)} $/dk, en çok {math.floor(cap)} $/dk`)
			local claimedLog = {}
			local connection = Offline.claimed.connect(function(who, amount, auto)
				table.insert(claimedLog, { who = who, amount = amount, auto = auto })
			end)
			serverDo("hız ayarlandı", function()
				profile.offline.rate = 600
			end)
			local amount = 0
			serverDo("2 saat yokmuş gibi", function()
				amount = Offline.simulateAway(player, 7200)
			end)
			state = refresh()
			local offlineCard = guiNamed("SenYokken")
			local title = offlineCard and offlineCard:FindFirstChild("Baslik")
			local claimButton = offlineCard and offlineCard:FindFirstChild("KazancAl")
			check(
				"sen yokken: 2 saat × 600 $/dk × 1/3 = $24.000; kart açıldı",
				amount == 24000
					and state ~= nil
					and state.offline.pending == 24000
					and state.offline.away == 7200
					and offlineCard ~= nil
					and offlineCard.Visible == true
					and title ~= nil
					and title.Text == clientText.fill(clientText.Offline.title, { amount = clientFormat.money(24000) })
					and claimButton ~= nil
					and claimButton.Size.Y.Offset >= 44,
				`{amount}, kart {offlineCard and offlineCard.Visible}, "{title and title.Text}"`
			)
			dumpNode("offline-card", offlineCard)
			local hint = guiNamed("Ipucu")
			check("sen yokken kartı açıkken ipucu balonu gizli", hint == nil or hint.Visible == false)
			local money, total, run = profile.money, profile.totalEarned, profile.runEarned
			local claimsBefore = profile.offline.claims
			click(claimButton)
			Sim.advance(0.5)
			local gained = (profile.money - money) - (profile.totalEarned - total)
			check(
				"“Al”: kasaya geçti; toplam kazanç ve tur kazancına yazılmadı",
				gained == 24000
					and profile.runEarned - run == profile.totalEarned - total
					and profile.offline.pending == 0
					and profile.offline.claims == claimsBefore + 1
					and offlineCard ~= nil
					and offlineCard.Visible == false,
				`+{gained}, kart {offlineCard and offlineCard.Visible}`
			)
			check(
				"Offline.claimed ateşlendi (oyuncu, tutar, elle)",
				#claimedLog == 1
					and claimedLog[1].who == player
					and claimedLog[1].amount == 24000
					and claimedLog[1].auto == false
			)
			send("ClaimOffline") -- bekleyen yokken bir şey olmaz
			check("bekleyen yokken “Al” bir şey yapmaz", #claimedLog == 1)
			-- kısa ayrılık kazandırmaz; alınmayan kazanç kendiliğinden kasaya geçer
			local short = 0
			serverDo("kısa ayrılık", function()
				short = Offline.simulateAway(player, 299)
			end)
			check("5 dakikadan kısa ayrılık kazandırmaz", short == 0 and profile.offline.pending == 0)
			serverDo("yarım saat yokmuş gibi", function()
				Offline.simulateAway(player, 1800)
			end)
			check("yarım saat: $6.000 bekliyor", profile.offline.pending == 6000, tostring(profile.offline.pending))
			Sim.advance(Config.OFFLINE.AUTO_CLAIM_SECONDS + 2, 0.1)
			check(
				"alınmayan kazanç kendiliğinden kasaya geçti, kart kapandı",
				profile.offline.pending == 0
					and #claimedLog == 2
					and claimedLog[2].amount == 6000
					and claimedLog[2].auto == true
					and offlineCard ~= nil
					and offlineCard.Visible == false,
				`bekleyen {profile.offline.pending}, {#claimedLog} alım`
			)
			connection.disconnect()

			-- yeniden giriş: kayıttaki son görülme anından süre; 8 saat sınırı; çıkışta bekleyen kasaya
			local AWAY = 3101
			local away = Sim.addPlayer("Yokcu", AWAY, "tr-tr")
			Sim.advance(3)
			Sim.removePlayer(away)
			Sim.advance(2)
			local function setAway(seconds, rate)
				local record = saves and saves["u_" .. AWAY]
				local data = record and record.data
				if data and data.offline then
					data.offline.seen -= seconds
					data.offline.rate = rate
				end
				return data ~= nil and data.offline ~= nil
			end
			local function pendingOf(who)
				local live = serverProfile(who)
				return if live then live.offline.pending else -1
			end
			check("çıkan oyuncunun görülme anı kayıtta", setAway(7200, 300))
			away = Sim.addPlayer("Yokcu", AWAY, "tr-tr")
			Sim.advance(3)
			local twoHours = pendingOf(away)
			check(
				"2 saat sonra dönüş: 300 $/dk × 2 sa × 1/3 ≈ $12.000 bekliyor",
				twoHours >= 12000 and twoHours < 12100,
				tostring(twoHours)
			)
			local awayProfile = serverProfile(away)
			local moneyAtLeave = awayProfile and awayProfile.money or 0
			Sim.removePlayer(away)
			Sim.advance(2)
			local record = saves and saves["u_" .. AWAY]
			check(
				"alınmadan çıkınca bekleyen kasaya yazıldı (kaybolmaz)",
				record ~= nil
					and record.data.money == moneyAtLeave + twoHours
					and record.data.offline.pending == 0
					and record.data.runEarned == 0,
				record and `{record.data.money} / {moneyAtLeave} + {twoHours}`
			)
			setAway(30 * 3600, 300)
			away = Sim.addPlayer("Yokcu", AWAY, "tr-tr")
			Sim.advance(3)
			check(
				"30 saat sonra dönüş: en çok 8 saat sayılır ($48.000)",
				pendingOf(away) == 48000,
				tostring(pendingOf(away))
			)
			Sim.removePlayer(away)
			Sim.advance(2)
			setAway(0, 300) -- hız var ama ayrılık birkaç saniye
			away = Sim.addPlayer("Yokcu", AWAY, "tr-tr")
			Sim.advance(3)
			check("hemen dönüş (5 dk'dan kısa): kazanç yok", pendingOf(away) == 0, tostring(pendingOf(away)))
			Sim.removePlayer(away)
			Sim.advance(2)
		end
	end
	check("yeni gelir kaynaklarında hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- günlük görevler, haftalık sıralama, kod kutusu
section("Günlük görevler, haftalık sıralama ve kodlar")
if remotes and Systems and Shared and Lib then
	local errorsBefore = #Sim.errors
	local Quests, Weekly, Codes, Boost, PlayerData, Activity, QuestRules, WeeklyRules, DailyReward
	runIn("server", "görev, sıralama ve kod modülleri", function()
		Quests = Sim.require("server", Systems.Quests)
		Weekly = Sim.require("server", Systems.Weekly)
		Codes = Sim.require("server", Systems.Codes)
		Boost = Sim.require("server", Systems.Boost)
		PlayerData = Sim.require("server", Systems.PlayerData)
		Activity = Sim.require("server", Lib.Activity)
		QuestRules = Sim.require("server", Shared.Util.Quests)
		WeeklyRules = Sim.require("server", Shared.Util.Weekly)
		DailyReward = Sim.require("server", Shared.Util.DailyReward)
	end)
	-- arayüz ağacını "B2|" satırlarıyla yazar (mock resimler için: ad yolu, sınıf, görünürlük, boyut, konum, yazı)
	local function dumpNode(tag, root)
		if not root then
			return
		end
		local nodes = { root }
		for _, node in root:GetDescendants() do
			table.insert(nodes, node)
		end
		for _, node in nodes do
			local class = node.ClassName
			if class == "Frame" or class == "TextLabel" or class == "TextButton" or class == "TextBox" then
				local path = {}
				local walk = node
				while walk and walk ~= root do
					table.insert(path, 1, walk.Name)
					walk = walk.Parent
				end
				local size, position = node.Size, node.Position
				local text = if class ~= "Frame" then string.gsub(node.Text, "[|\n]", " ") else ""
				if class == "TextBox" and text == "" then
					text = node.PlaceholderText or ""
				end
				print(table.concat({
					"B2",
					tag,
					if #path > 0 then table.concat(path, "/") else ".",
					class,
					tostring(node.Visible ~= false),
					`{size.X.Scale},{size.X.Offset},{size.Y.Scale},{size.Y.Offset}`,
					`{position.X.Scale},{position.X.Offset},{position.Y.Scale},{position.Y.Offset}`,
					text,
				}, "|"))
			end
		end
	end
	local function serverDo(title, fn)
		runIn("server", title, fn)
		Sim.advance(0.5)
	end
	local function refresh()
		serverDo("durum yenilendi", function()
			PlayerData.changed.fire(player)
		end)
		return lastState()
	end
	local serverNow = Sim.osTime -- oyunun duvar saati (bu betiğin kendi saati gerçek saattir)
	local profile = serverProfile(player)
	if
		not (Quests and Weekly and Codes and Boost and PlayerData and Activity and QuestRules and WeeklyRules)
		or not (profile and clientText and clientFormat and DailyReward)
	then
		check("görev, sıralama ve kod modülleri yüklendi", false)
	else
		local today = DailyReward.dayOf(serverNow())

		-- 1) günlük görevler. Günlük ödül bölümünün saat atlaması görevleri yeniledi: tamamlanıp alınmamış olanlar
		-- kendiliğinden ödenmedi, "dünden kalan"da bekliyor (varsa önce o alınır, kesin tutar)
		local carried = profile.quests.owed
		print(`  görevler: saat atlamasından kalan {carried}`)
		if carried > 0 then
			local before = wallet(player)
			send("ClaimQuest", QuestRules.OWED_ID)
			check("görevler: saat atlamasından kalan ödül alındı", rewardSince(before, player) == carried)
		end
		serverDo("görevler baştan (QA)", function()
			Quests.reset(player)
			profile.quests.owed = 0
		end)
		local state = refresh()
		local list = state and state.quests and state.quests.list or {}
		local shaped = #list == 3
		for index, quest in list do
			shaped = shaped
				and QuestRules.known(quest.id)
				and quest.status == "active"
				and quest.target >= 1
				and quest.reward == list[1].reward
				and (index == 3 or table.find(QuestRules.FLOW, quest.id) ~= nil)
		end
		check(
			"görevler: bugünün üç görevi (iki akış, bir iş), ödüller eşit, bonus büyük",
			shaped and state.quests.day == today and state.quests.bonus > list[1].reward,
			state and `{#list} görev, gün {state.quests.day}/{today}`
		)
		local expectedEach, expectedBonus = 0, 0
		runIn("server", "beklenen görev ödülü", function()
			expectedEach, expectedBonus =
				QuestRules.rewards(Config, DailyReward.reference(profile.income, DailyReward.dayOf(serverNow())))
		end)
		check(
			"görevler: ödül günlük ödül gibi gelirle ölçekli",
			#list == 3 and list[1].reward == expectedEach and state.quests.bonus == expectedBonus,
			#list > 0 and `{list[1].reward}/{expectedEach}, bonus {state.quests.bonus}/{expectedBonus}` or nil
		)
		print(`  görevler: {table.concat(
			(function()
				local out = {}
				for _, quest in list do
					table.insert(out, `{quest.id} {quest.target}`)
				end
				return out
			end)(),
			", "
		)}; ödül {expectedEach}, bonus {expectedBonus}`)
		-- akış görevleri seferlerle kendiliğinden ilerler
		local flowIndex = nil
		for index, quest in list do
			if quest.id == "trips" or quest.id == "pax" or quest.id == "earn" then
				flowIndex = flowIndex or index
			end
		end
		Sim.advance(20, 0.1)
		state = refresh()
		local moved = flowIndex ~= nil
			and state.quests.list[flowIndex] ~= nil
			and state.quests.list[flowIndex].progress > 0
		check(
			"görevler: seferler akış görevini ilerletti",
			moved,
			flowIndex and tostring(state.quests.list[flowIndex].progress)
		)
		-- iş görevi kendi olayından dolar (Activity); hedefe ulaşan görev "done"
		local action = list[3]
		if action and QuestRules.counted(action.id) then
			serverDo("iş görevinin olayı", function()
				Activity.record(player, action.id, action.target)
			end)
			state = refresh()
			check(
				`görevler: "{action.id}" olayı görevi tamamladı`,
				state.quests.list[3].status == "done",
				state.quests.list[3].status
			)
		end
		-- geçersiz alım istekleri: para vermez, hata üretmez
		local before = wallet(player)
		send("ClaimQuest", "yok_boyle")
		send("ClaimQuest", { "tablo" })
		send("ClaimQuest", 0 / 0)
		send("ClaimQuest", string.rep("a", 500))
		send("ClaimQuest", QuestRules.BONUS_ID) -- bonus henüz yok
		send("ClaimQuest", QuestRules.OWED_ID) -- dünden kalan yok
		send("ClaimQuest")
		local activeId = nil
		for _, quest in lastState().quests.list do
			if quest.status == "active" then
				activeId = activeId or quest.id
			end
		end
		if activeId then
			send("ClaimQuest", activeId)
		end
		check("görevler: geçersiz ve erken alımlar para vermedi", rewardSince(before, player) == 0)

		-- hepsi tamam (QA): rozet, panel satırları, "Al" ile kesin ödül, bonus
		serverDo("görevler tamam (QA)", function()
			Quests.completeAll(player)
		end)
		state = refresh()
		check(
			"görevler: QA hepsini tamamladı, bonus açıldı",
			state.quests.bonusStatus == "done" and state.quests.list[1].status == "done"
		)
		check(
			"Hedefler rozeti görev ödülünü de sayıyor",
			badgeShown() and pendingOf(state) >= 4,
			`rozet {badgeShown()}, bekleyen {pendingOf(state)}`
		)
		click(barButton("goals"))
		local body = guiNamed("Govde")
		local goalsContent = body and body:FindFirstChild("goals")
		local questHeader = goalsContent and goalsContent:FindFirstChild("Gorevler", true)
		local row1 = goalsContent and goalsContent:FindFirstChild("Gorev_1", true)
		local row1Button = row1 and row1:FindFirstChild("Al")
		local row1Name = row1 and row1:FindFirstChild("Ad")
		local bonusRow = goalsContent and goalsContent:FindFirstChild("GorevBonus", true)
		local bonusButton = bonusRow and bonusRow:FindFirstChild("Al")
		local owedRow = goalsContent and goalsContent:FindFirstChild("GorevBorc", true)
		local daily = goalsContent and goalsContent:FindFirstChild("GunlukKart", true)
		local weeklyCard = goalsContent and goalsContent:FindFirstChild("Haftalik", true)
		local goalsHeader = goalsContent and goalsContent:FindFirstChild("HedefBaslik", true)
		local firstGoal = goalsContent and goalsContent:FindFirstChild("Hedef_bus1", true)
		check(
			"Hedefler paneli: günlük kart, görevler, bonus, Bu hafta, sonra hedefler (sıra)",
			daily ~= nil
				and questHeader ~= nil
				and row1 ~= nil
				and bonusRow ~= nil
				and weeklyCard ~= nil
				and goalsHeader ~= nil
				and firstGoal ~= nil
				and daily.LayoutOrder < questHeader.LayoutOrder
				and questHeader.LayoutOrder < row1.LayoutOrder
				and row1.LayoutOrder < bonusRow.LayoutOrder
				and bonusRow.LayoutOrder < weeklyCard.LayoutOrder
				and weeklyCard.LayoutOrder < goalsHeader.LayoutOrder
				and goalsHeader.LayoutOrder < firstGoal.LayoutOrder
		)
		check("dünden kalan yokken satırı gizli", owedRow ~= nil and owedRow.Visible == false)
		local first = lastState().quests.list[1]
		local expectedName = clientText.fill(
			clientText.Quests.names[first.id],
			{ n = clientFormat.short(first.target), amount = clientFormat.compact(first.target) }
		)
		check(
			"görev satırı: adı hedefiyle",
			row1Name ~= nil and row1Name.Text == expectedName,
			row1Name and `"{row1Name.Text}" / "{expectedName}"`
		)
		check(
			"görev düğmesi: Al · +ödül, 44 px",
			row1Button ~= nil
				and row1Button.Text == clientText.fill(
					clientText.Quests.claim,
					{ amount = clientFormat.compact(first.reward) }
				)
				and row1Button.Size.Y.Offset >= 44,
			row1Button and row1Button.Text
		)
		check(
			"görev bölümü: başlık ve yenilenme süresi",
			questHeader ~= nil and string.find(questHeader.Text, clientText.Quests.title, 1, true) == 1,
			questHeader and questHeader.Text
		)
		dumpNode("quests-done", goalsContent and goalsContent:FindFirstChild("List"))
		before = wallet(player)
		click(row1Button)
		local gained = rewardSince(before, player)
		check(
			"görev ödülü verildi (kesin tutar, seferden sayılmaz)",
			gained == first.reward,
			`{gained} (beklenen {first.reward})`
		)
		check(
			"görev satırı: alındı",
			row1Button ~= nil
				and row1Button.Text == clientText.Quests.claimed
				and lastState().quests.list[1].status == "claimed",
			row1Button and row1Button.Text
		)
		before = wallet(player)
		click(row1Button)
		send("ClaimQuest", first.id)
		check("görev ödülü ikinci kez verilmedi", rewardSince(before, player) == 0)
		before = wallet(player)
		local second, third = lastState().quests.list[2], lastState().quests.list[3]
		send("ClaimQuest", second.id)
		send("ClaimQuest", third.id)
		click(bonusButton)
		gained = rewardSince(before, player)
		local bonusAmount = lastState().quests.bonus
		check(
			"kalan iki görev ve bonus: kesin tutar",
			gained == second.reward + third.reward + bonusAmount and lastState().quests.bonusStatus == "claimed",
			`{gained} (beklenen {second.reward + third.reward + bonusAmount})`
		)
		before = wallet(player)
		send("ClaimQuest", QuestRules.BONUS_ID)
		check("bonus ikinci kez verilmedi", rewardSince(before, player) == 0)
		check(
			"görevler alınınca rozet durumla tutarlı",
			badgeShown() == (pendingOf(lastState()) > 0),
			`rozet {badgeShown()}, bekleyen {pendingOf(lastState())}`
		)
		dumpNode("quests-claimed", goalsContent and goalsContent:FindFirstChild("List"))

		-- gün dönümü: alınmamış ödüller kaybolmaz, kendiliğinden de ödenmez; "dünden kalan" satırından alınır
		-- beklenen tutar aynı anda hesaplanır: serverDo'nun yarım saniyesinde biten bir sefer görevleri hemen
		-- yenileyebilir (profile.quests o an bugünün görevleri olur)
		local owedExpected = 0
		serverDo("dünün görevleri (tamamlanmış, alınmamış)", function()
			local context = { buses = 4, lines = 1, lineBuses = 1, canLevel = true, rate = 0, income = 0 }
			local old = QuestRules.generate(Config, player.UserId, today - 1, context)
			QuestRules.complete(old)
			profile.quests = old
			owedExpected = old.bonus + old.owed
			for _, quest in old.list do
				owedExpected += quest.reward
			end
		end)
		before = wallet(player)
		Sim.advance(32, 0.1) -- günlük kontrol (30 sn) görevleri yeniler
		state = refresh()
		check(
			"gün dönümü: yeni görevler, dünkü ödüller bekliyor (kendiliğinden ödenmedi)",
			state.quests.day == today and state.quests.owed == owedExpected and rewardSince(before, player) == 0,
			`gün {state.quests.day}, bekleyen {state.quests.owed}/{owedExpected}`
		)
		local owedButton = owedRow and owedRow:FindFirstChild("Al")
		check(
			"dünden kalan satırı: görünür, Al · +tutar",
			owedRow ~= nil
				and owedRow.Visible == true
				and owedButton ~= nil
				and owedButton.Text
					== clientText.fill(clientText.Quests.claim, { amount = clientFormat.compact(owedExpected) }),
			owedButton and owedButton.Text
		)
		dumpNode("quests-owed", goalsContent and goalsContent:FindFirstChild("List"))
		before = wallet(player)
		click(owedButton)
		gained = rewardSince(before, player)
		check("dünden kalan alındı (kesin tutar)", gained == owedExpected, `{gained}/{owedExpected}`)
		check(
			"dünden kalan satırı gizlendi",
			owedRow ~= nil and owedRow.Visible == false and lastState().quests.owed == 0
		)
		before = wallet(player)
		send("ClaimQuest", QuestRules.OWED_ID)
		check("dünden kalan ikinci kez verilmedi", rewardSince(before, player) == 0)

		-- hedefler bölümü gizlenip açılır (telefon boyu)
		local toggle = goalsHeader and goalsHeader:FindFirstChild("Ac")
		if toggle and firstGoal then
			if firstGoal.Visible == false then
				click(toggle) -- düğme taraması gizli bırakmış olabilir
			end
			check(
				"hedef satırları açık, düğme 'Gizle'",
				firstGoal.Visible == true and toggle.Text == clientText.Goals.hide
			)
			click(toggle)
			check(
				"Gizle: hedef satırları gizlendi, düğme 'Göster', 44 px",
				firstGoal.Visible == false and toggle.Text == clientText.Goals.show and toggle.Size.Y.Offset >= 44
			)
			dumpNode("goals-collapsed", goalsContent and goalsContent:FindFirstChild("List"))
			click(toggle)
			check("Göster: hedef satırları geri geldi", firstGoal.Visible == true)
		else
			check("hedefler bölümünde gizle/göster düğmesi", false)
		end

		-- 2) haftalık sıralama
		local week = WeeklyRules.weekOf(serverNow())
		local function storeOf(w)
			local key = "OrderedDataStore:" .. WeeklyRules.storeName(Config, w) .. ":global"
			Sim.stores[key] = Sim.stores[key] or {}
			return Sim.stores[key]
		end
		-- oyun sırasında biten haftanın ödülü bekleme süresi dolunca aynı oturumda ödenir (girişi beklemez), bir kez.
		-- Günlük ödül bölümü geçmiş haftaları "bakılmış" saymıştı; burada geri alınır. Boş bir geçmiş haftanın deposunda
		-- 1001 ikinci sırada.
		local lastWeek = week - 21
		storeOf(lastWeek)[tostring(player.UserId)] = 6000
		storeOf(lastWeek)["900070"] = 9000
		local expectedLast = 0
		runIn("server", "beklenen haftalık ödül", function()
			expectedLast =
				WeeklyRules.reward(Config, 2, DailyReward.reference(profile.income, DailyReward.dayOf(serverNow())))
		end)
		before = wallet(player)
		runIn("server", "geçmiş haftanın kontrolü bekliyor", function()
			profile.weekly.rewarded = 0
			profile.weekly.prior = 0
			profile.weekly.check = lastWeek
		end)
		Sim.advance(16, 0.1)
		gained = rewardSince(before, player)
		check(
			"haftalık: oyun sırasında, bekleme bitince ödendi (2. sıra, kesin tutar), kontrol kapandı",
			gained == expectedLast
				and expectedLast >= Config.WEEKLY.REWARDS[2]
				and profile.weekly.check == 0
				and profile.weekly.rewarded == lastWeek,
			`{gained}/{expectedLast}, kontrol {profile.weekly.check}, bakılan {profile.weekly.rewarded}`
		)
		print(`  haftalık: oturumda geçmiş hafta 2. sıra, ödül {expectedLast}`)
		before = wallet(player)
		serverDo("giriş kontrolü (1001)", function()
			Weekly.checkLogin(player)
		end)
		Sim.advance(6, 0.1)
		check("haftalık: ödül bir kez", rewardSince(before, player) == 0)
		storeOf(lastWeek)[tostring(player.UserId)] = nil
		storeOf(lastWeek)["900070"] = nil

		-- bu haftanın değeri depoya yazılır; liste ve sıra
		serverDo("sıralamaya yaz (QA)", function()
			Weekly.flushNow(player)
		end)
		Sim.advance(2)
		local function expectedRank()
			local mine, ahead = profile.weekly.earned, 0
			for key, value in storeOf(week) do
				if key ~= tostring(player.UserId) and value > mine then
					ahead += 1
				end
			end
			return ahead + 1
		end
		local stored = storeOf(week)[tostring(player.UserId)]
		check(
			"haftalık: kazanç haftanın sıralı deposuna tam sayı olarak yazıldı",
			typeof(stored) == "number"
				and stored > 0
				and stored == math.floor(stored)
				and stored <= profile.weekly.earned,
			`{stored} ≤ {profile.weekly.earned}`
		)
		state = refresh()
		local mineRow = nil
		for _, row in state.weekly.top do
			if row.me then
				mineRow = row
			end
		end
		local rankNow = expectedRank()
		check(
			"haftalık: listede kendi satırım (görünen ad), sıram depoya göre",
			state.weekly.rank == rankNow and mineRow ~= nil and mineRow.name == player.DisplayName,
			`sıra {state.weekly.rank}/{rankNow}, {mineRow and mineRow.name}`
		)
		-- başka sunuculardaki 12 şirket: ilk 10 gösterilir, adlar Roblox görünen adı
		local seeded = {}
		local top = profile.weekly.earned * 4 + 1e6
		for index = 1, 12 do
			local id = 900000 + index
			storeOf(week)[tostring(id)] = math.floor(top - index * 1000)
			table.insert(seeded, id)
		end
		serverDo("liste yeniden okundu", function()
			Weekly.flushNow(player)
		end)
		Sim.advance(6, 0.1)
		state = refresh()
		local sortedOk = #state.weekly.top == 10
		for index = 2, #state.weekly.top do
			sortedOk = sortedOk and state.weekly.top[index - 1].amount >= state.weekly.top[index].amount
		end
		rankNow = expectedRank()
		check(
			"haftalık: ilk 10 sıralı, görünen adlar çözüldü, sıram 12 şirketin ardında",
			sortedOk and state.weekly.top[1].name == "Gorunen900001" and state.weekly.rank == rankNow and rankNow >= 13,
			`{#state.weekly.top} satır, ilk {state.weekly.top[1] and state.weekly.top[1].name}, sıra {state.weekly.rank}/{rankNow}`
		)
		local mineLabel = weeklyCard and weeklyCard:FindFirstChild("Benim")
		local line1 = weeklyCard and weeklyCard:FindFirstChild("Sira1")
		local line1Name = line1 and line1:FindFirstChild("Ad")
		check(
			"Bu hafta kartı: şirket adı, kendi sıram ve kazancım",
			line1Name ~= nil
				and line1Name.Text == clientText.fill(clientText.Company, { name = "Gorunen900001" })
				and mineLabel ~= nil
				and mineLabel.Text
					== clientText.fill(
						clientText.Weekly.mine,
						{ rank = tostring(state.weekly.rank), amount = clientFormat.compact(state.weekly.mine) }
					),
			mineLabel and mineLabel.Text
		)
		dumpNode("weekly", weeklyCard)
		-- ilk 100'ün dışında: "100+"
		for index = 13, 100 do
			local id = 900000 + index
			storeOf(week)[tostring(id)] = math.floor(top - index * 1000)
			table.insert(seeded, id)
		end
		serverDo("liste yeniden okundu (100 şirket)", function()
			Weekly.flushNow(player)
		end)
		Sim.advance(6, 0.1)
		state = refresh()
		check(
			"haftalık: ilk 100'ün dışında sıra yok, kartta 100+",
			state.weekly.rank == 0
				and state.weekly.mine > 0
				and mineLabel ~= nil
				and mineLabel.Text
					== clientText.fill(
						clientText.Weekly.mine,
						{ rank = clientText.Weekly.over, amount = clientFormat.compact(state.weekly.mine) }
					),
			mineLabel and mineLabel.Text
		)
		dumpNode("weekly-100", weeklyCard)
		for _, id in seeded do
			storeOf(week)[tostring(id)] = nil
		end
		serverDo("sahte şirketler silindi", function()
			Weekly.flushNow(player)
		end)
		Sim.advance(6, 0.1)
		check("haftalık: sahte şirketler gidince sıra geri geldi", refresh().weekly.rank == expectedRank())
		click(guiNamed("Kapat"))

		-- geçen haftanın ilk 10'u: ödül bir sonraki girişte, bir kez (iki yeni oyuncu; geçmiş bir haftanın deposu)
		local past = week - 14
		storeOf(past)["1032"] = 9000
		storeOf(past)["1031"] = 8000
		storeOf(past)["900050"] = 7000
		local function arrive(name, id)
			local who = Sim.addPlayer(name, id, "tr-tr")
			Sim.advance(3)
			return who, serverProfile(who)
		end
		local function expectedFor(who, rank)
			local value = 0
			runIn("server", "beklenen ödül", function()
				local live = PlayerData.get(who)
				value = WeeklyRules.reward(
					Config,
					rank,
					DailyReward.reference(live and live.income or {}, DailyReward.dayOf(serverNow()))
				)
			end)
			return value
		end
		local second2, secondProfile = arrive("Ikinci", 1031)
		if secondProfile then
			serverDo("geçmiş haftada oynamış gibi", function()
				secondProfile.weekly = { week = past, earned = 8000, check = 0, prior = 0, rewarded = 0 }
			end)
			local expected = expectedFor(second2, 2)
			before = wallet(second2)
			Sim.advance(16, 0.1)
			check(
				"haftalık: oyun sırasında dönen hafta oturumda ödendi (2. sıra, kesin tutar)",
				rewardSince(before, second2) == expected and secondProfile.weekly.rewarded == past,
				`{rewardSince(before, second2)}/{expected}`
			)
			serverDo("giriş kontrolü (1031)", function()
				Weekly.checkLogin(second2)
			end)
			Sim.advance(6, 0.1)
			gained = rewardSince(before, second2)
			check(
				"haftalık: 2. sıra ödülü (kesin tutar), bir kez",
				gained == expected and expected == Config.WEEKLY.REWARDS[2] and secondProfile.weekly.rewarded == past,
				`{gained}/{expected}`
			)
		else
			check("ikinci oyuncu yüklendi", false)
		end
		Sim.removePlayer(second2)
		Sim.advance(2)
		-- kayıtla: hafta dönüp bekleme dolmadan çıkan oyuncuya yeniden girince ödenir (döngü işlemeden hemen çıkar)
		local first2, firstProfile = arrive("Birinci", 1032)
		if firstProfile then
			runIn("server", "geçmiş haftada oynamış gibi", function()
				firstProfile.weekly = { week = past, earned = 9000, check = 0, prior = 0, rewarded = 0 }
			end)
		end
		local savedMoney = firstProfile and firstProfile.money or 0
		Sim.removePlayer(first2)
		Sim.advance(2)
		first2, firstProfile = arrive("Birinci", 1032)
		Sim.advance(6, 0.1)
		local expectedFirst = expectedFor(first2, 1)
		check(
			"haftalık: yeniden girişte 1. sıra ödülü (kayıttan, kesin tutar)",
			firstProfile ~= nil
				and firstProfile.money - savedMoney == expectedFirst
				and expectedFirst == Config.WEEKLY.REWARDS[1]
				and firstProfile.weekly.rewarded == past
				and firstProfile.weekly.check == 0,
			firstProfile and `{firstProfile.money - savedMoney}/{expectedFirst}`
		)
		Sim.removePlayer(first2)
		Sim.advance(2)
		first2, firstProfile = arrive("Birinci", 1032)
		local again = firstProfile and firstProfile.money or -1
		Sim.advance(6, 0.1)
		check("haftalık: üçüncü girişte ödül yok", firstProfile ~= nil and firstProfile.money == again)
		Sim.removePlayer(first2)
		Sim.advance(2)
		storeOf(past)["1032"] = nil
		storeOf(past)["1031"] = nil
		storeOf(past)["900050"] = nil

		-- 3) kod kutusu: ses menüsünde "Kod gir"
		local speaker = guiNamed("Ses")
		local menu = guiNamed("SesMenusu")
		local codeRow = menu and menu:FindFirstChild("KodSatiri", true)
		local codeBox = menu and menu:FindFirstChild("KodKutusu", true)
		local input = codeBox and codeBox:FindFirstChild("Kod")
		local submit = codeBox and codeBox:FindFirstChild("Kullan")
		local result = menu and menu:FindFirstChild("Sonuc", true)
		check(
			"kod kutusu kuruldu (ses menüsünde)",
			speaker ~= nil and menu ~= nil and codeRow ~= nil and input ~= nil and submit ~= nil and result ~= nil
		)
		if speaker and menu and codeRow and codeBox and input and submit and result then
			if menu and menu.Visible then
				click(guiNamed("SesMenusuOrtu"))
			end
			click(speaker)
			check("ses menüsü açıldı, kod kutusu kapalı", menu.Visible == true and codeBox.Visible == false)
			local closedHeight = menu.Size.Y.Offset
			click(codeRow)
			local musicRow = menu:FindFirstChild("MuzikSatiri", true)
			-- 844×390 telefon: Roblox üst çubuğu 58 px, kart üstte ve altta en az 4 px boşlukla sığmalı
			check(
				"Kod gir: kutu açıldı, düğme 44 px, kart 844×390'da üst çubuğun altına sığıyor",
				codeBox.Visible == true
					and result.Visible == true
					and submit.Size.Y.Offset >= 44
					and codeRow.Size.Y.Offset >= 44
					and menu.Size.Y.Offset <= 390 - 58 - 8
					and menu.Size.Y.Offset <= closedHeight,
				`kart {menu.Size.Y.Offset} px (kapalıyken {closedHeight})`
			)
			check(
				"kod kutusu açıkken ses satırları gizli",
				musicRow ~= nil and musicRow.Visible == false and codeRow.Visible == true
			)
			serverDo("kodlar unutuldu (QA)", function()
				Codes.forget(player)
			end)
			local boostBefore = profile.boostLeft
			serverDo("bilet sıfır", function()
				profile.boostLeft = 0
			end)
			Sim.advance(4)
			local function redeem(text)
				input.Text = text
				local count = #inbox.CodeResult
				click(submit)
				Sim.advance(1)
				local reply = inbox.CodeResult[#inbox.CodeResult]
				return if #inbox.CodeResult > count and reply then reply[1] else nil
			end
			before = wallet(player)
			local status = redeem(" otobus ")
			gained = rewardSince(before, player)
			check(
				"kod OTOBUS (küçük harf, boşluklu): +$1.500 kesin, seferden sayılmaz",
				status == "ok"
					and gained == 1500
					and table.find(profile.codes, "OTOBUS") ~= nil
					and result.Text == clientText.fill(clientText.Code.money, { amount = clientFormat.money(1500) }),
				`{status}, {gained}, "{result.Text}"`
			)
			dumpNode("code-ok", menu)
			check(
				"kod düğmesi gönderimden sonra kısa süre kapalı",
				(function()
					local count = #inbox.CodeResult
					input.Text = "OTOBUS"
					click(submit)
					Sim.advance(0.5)
					return #inbox.CodeResult == count
				end)()
			)
			Sim.advance(3.5)
			before = wallet(player)
			status = redeem("OTOBUS")
			check(
				"aynı kod ikinci kez: zaten kullanıldı, para yok",
				status == "used" and rewardSince(before, player) == 0 and result.Text == clientText.Code.used,
				`{status}, "{result.Text}"`
			)
			dumpNode("code-used", menu)
			Sim.advance(3.5)
			status = redeem("YOKBOYLE")
			check("bilinmeyen kod", status == "unknown" and result.Text == clientText.Code.unknown, `{status}`)
			Sim.advance(3.5)
			status = redeem("\u{131}mparator") -- Türkçe ı
			check(
				"kod IMPARATOR (Türkçe ı): +5 dk 2x bileti",
				status == "ok"
					and profile.boostLeft > 5 * 60 - 10
					and profile.boostLeft <= 5 * 60
					and result.Text == clientText.fill(clientText.Code.boost, { minutes = 5 }),
				`{status}, bilet {profile.boostLeft}, "{result.Text}"`
			)
			-- bilet doluyken kod harcanmaz
			local fullStatus = nil
			serverDo("bilet dolu, kodlar unutuldu", function()
				Codes.forget(player)
				profile.boostLeft = Config.BOOST_CAP_MINUTES * 60
				fullStatus = Codes.redeem(player, "IMPARATOR")
			end)
			check(
				"bilet doluyken kod: full, kod harcanmadı",
				fullStatus == "full" and table.find(profile.codes, "IMPARATOR") == nil,
				tostring(fullStatus)
			)
			-- hız sınırı: 3 sn'de bir, en çok 3 art arda
			Sim.advance(10)
			local remote = remotes:FindFirstChild("RedeemCode")
			local replies = #inbox.CodeResult
			Sim.run("client", function()
				for index = 1, 6 do
					remote:FireServer(`YOK{index}`)
				end
			end)
			Sim.advance(1)
			check(
				"kod hız sınırı: 6 istekten 3'ü yanıtlandı",
				#inbox.CodeResult - replies == 3,
				tostring(#inbox.CodeResult - replies)
			)
			before = wallet(player)
			send("RedeemCode", { "tablo" })
			send("RedeemCode", 0 / 0)
			send("RedeemCode", string.rep("A", 5000))
			send("RedeemCode")
			check("bozuk kod istekleri para vermedi", rewardSince(before, player) == 0)
			click(codeRow)
			check(
				"Kod gir yeniden: kutu kapandı, ses satırları ve kart boyu geri geldi",
				codeBox.Visible == false
					and musicRow ~= nil
					and musicRow.Visible == true
					and menu.Size.Y.Offset == closedHeight,
				`kart {menu.Size.Y.Offset}/{closedHeight}`
			)
			click(guiNamed("SesMenusuOrtu"))
			serverDo("bilet ve kodlar geri", function()
				profile.boostLeft = boostBefore
				Codes.forget(player)
			end)
		end
	end
	check("görev, sıralama ve kodlarda hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- yoğun saat, hepsini ayarla, otomatik, bildirimler
section("Yoğun saat, hepsini ayarla ve bildirimler")
-- Bu bölüm sonunda sanal zaman 120 sn'nin katına tamamlanır ve duvar saati kayması geri alınır: sonraki bölümler
-- (davet sırası bakışı INVITE_POLL_SECONDS, gün yoklamaları…) bu bölüm yokmuş gibi aynı evrede ve aynı takvim gününde
-- çalışır.
local b3VirtualStart = Sim.now()
local b3ClockOffset = Sim.osTime() - math.floor(Sim.now())
if remotes and Systems and Shared and Lib then
	local errorsBefore = #Sim.errors
	local RushHour, Passengers, Dispatch, Reminders, AutoFleetSys, Fleet, BusSim, Offline, PlayerData, BusTouch
	local Reminder, Planner, Rules, ServerPlayers
	runIn("server", "üçüncü tur modülleri", function()
		RushHour = Sim.require("server", Systems.RushHour)
		Passengers = Sim.require("server", Systems.Passengers)
		Dispatch = Sim.require("server", Systems.Dispatch)
		Reminders = Sim.require("server", Systems.Reminders)
		AutoFleetSys = Sim.require("server", Systems.AutoFleet)
		Fleet = Sim.require("server", Systems.Fleet)
		BusSim = Sim.require("server", Systems.BusSim)
		Offline = Sim.require("server", Systems.Offline)
		PlayerData = Sim.require("server", Systems.PlayerData)
		BusTouch = Sim.require("server", Lib.BusTouch)
		Reminder = Sim.require("server", Shared.Util.Reminder)
		Planner = Sim.require("server", Shared.Util.FleetPlanner)
		Rules = Sim.require("server", Shared.Rules)
		ServerPlayers = game:GetService("Players")
	end)
	-- arayüz ağacını "B3|" satırlarıyla yazar (mock resimler için: ad yolu, sınıf, görünürlük, boyut, konum, yazı)
	local function dumpNode(tag, root)
		if not root then
			return
		end
		local nodes = { root }
		for _, node in root:GetDescendants() do
			table.insert(nodes, node)
		end
		for _, node in nodes do
			local class = node.ClassName
			if class == "Frame" or class == "TextLabel" or class == "TextButton" then
				local path = {}
				local walk = node
				while walk and walk ~= root do
					table.insert(path, 1, walk.Name)
					walk = walk.Parent
				end
				local size, position = node.Size, node.Position
				local text = if class ~= "Frame" then string.gsub(node.Text, "[|\n]", " ") else ""
				print(table.concat({
					"B3",
					tag,
					if #path > 0 then table.concat(path, "/") else ".",
					class,
					tostring(node.Visible ~= false),
					`{size.X.Scale},{size.X.Offset},{size.Y.Scale},{size.Y.Offset}`,
					`{position.X.Scale},{position.X.Offset},{position.Y.Scale},{position.Y.Offset}`,
					text,
				}, "|"))
			end
		end
	end
	local function serverDo(title, fn)
		runIn("server", title, fn)
		Sim.advance(0.5)
	end
	local function refresh()
		serverDo("durum yenilendi", function()
			PlayerData.changed.fire(player)
		end)
		return lastState()
	end
	local function notified(prefix, since)
		for index = since + 1, #inbox.Notify do
			local text = inbox.Notify[index][1]
			if type(text) == "string" and string.sub(text, 1, #prefix) == prefix then
				return true
			end
		end
		return false
	end
	local function toastNamed(text)
		local toasts = guiNamed("Bildirimler")
		for _, item in (if toasts then toasts:GetDescendants() else {}) do
			if item.Name == "Toast" and item.Text == text then
				return item
			end
		end
		return nil
	end
	local function busesOn(profile, lineId)
		local n = 0
		for _, bus in profile.buses do
			if bus.line == lineId then
				n += 1
			end
		end
		return n
	end
	local function spentSince(before)
		local after = wallet(player)
		if not before or not after then
			return nil
		end
		return -((after.money - before.money) - (after.earned - before.earned))
	end
	local scripts = player:FindFirstChild("PlayerScripts")
	local routerModule = scripts and scripts:FindFirstChild("Router", true)
	local cameraModule = scripts and scripts:FindFirstChild("Camera", true)
	local autoModule = scripts and scripts:FindFirstChild("AutoFleet", true)
	local Router, CameraApi, ClientAutoFleet = nil, nil, nil
	if routerModule and cameraModule and autoModule then
		runIn("client", "panel, kamera ve otobüs planı", function()
			Router = Sim.require("client", routerModule)
			CameraApi = Sim.require("client", cameraModule)
			ClientAutoFleet = Sim.require("client", autoModule)
		end)
	end
	local profile = serverProfile(player)
	if
		not (RushHour and Passengers and Dispatch and Reminders and AutoFleetSys and Fleet and BusSim and Offline)
		or not (PlayerData and BusTouch and Reminder and Planner and Rules and Router and CameraApi)
		or not (ClientAutoFleet and profile and clientText and clientFormat)
	then
		check("üçüncü tur modülleri yüklendi", false)
	else
		-- ayarlar: yoğun saat bildirimi açık, otomatik kapalı (varsayılanlar; State taşır)
		serverDo("ayarlar varsayılana", function()
			profile.settings.rush = true
			profile.settings.auto = false
		end)
		local state = refresh()
		check(
			"State ayarları: yoğun saat açık, otomatik kapalı",
			state ~= nil and state.settings.rush == true and state.settings.auto == false
		)
		check("oyuncunun hattı var", #profile.lines >= 1, tostring(#profile.lines))

		-- 1) yoğun saat ---------------------------------------------------------------
		local QUIET_RUSH = Config.RUSH
		Config.RUSH = table.freeze({ INTERVAL = 40, JITTER = 0, DURATION = 5, FACTOR = 2, RETRY = 10 })
		local firstStop, owned = nil, false
		serverDo("yoğun saat başladı", function()
			firstStop = RushHour.begin(nil)
			for _, other in ServerPlayers:GetPlayers() do
				local live = PlayerData.get(other)
				for _, line in (if live then live.lines else {}) do
					owned = owned or line.a == firstStop or line.b == firstStop
				end
			end
		end)
		check("yoğun saat: hattı olan bir durak seçildi", firstStop ~= nil and owned, tostring(firstStop))
		check(
			"yoğun saat: nitelik herkese gitti",
			ReplicatedStorage:GetAttribute("RushStop") == firstStop,
			tostring(ReplicatedStorage:GetAttribute("RushStop"))
		)
		local line = profile.lines[1]
		local stopA, stopB = City.stopById(line.a), City.stopById(line.b)
		local rushText = function(stop)
			return clientText.fill(clientText.Rush.toast, { stop = stop.name })
		end
		-- belirli durak: hattın A ucu
		local rateA, baseA, waitingCap = 0, 0, 0
		serverDo("yoğun saat A durağında", function()
			RushHour.begin(line.a)
			rateA = Passengers.arrivalRate(line.a)
			baseA = Rules.PASSENGER_RATE * math.max(stopA.weight, 0)
			waitingCap = Rules.PASSENGER_CAP
		end)
		check(
			"yoğun saat: yolcu gelişi 2 katı",
			math.abs(rateA - baseA * 2) < 1e-6 and baseA > 0,
			`{rateA} / {baseA}`
		)
		local toast = toastNamed(rushText(stopA))
		check(
			"yoğun saat bildirimi: 'Yoğun saat: <durak>!' ve Göster",
			toast ~= nil and toast:FindFirstChild("Eylem") ~= nil
		)
		local folder = workspace:FindFirstChild("ClientRush")
		local anchor = folder and folder:FindFirstChild("YogunSaat")
		local pulse = anchor and anchor:FindFirstChild("Nabiz", true)
		check(
			"durakta nabız gibi atan halka",
			anchor ~= nil and anchor:GetAttribute("StopId") == line.a and pulse ~= nil,
			anchor and tostring(anchor:GetAttribute("StopId"))
		)
		if pulse then
			local sizeBefore = pulse.Size.X.Offset
			Sim.advance(0.5)
			check(
				"halka büyüyüp küçülüyor",
				pulse.Size.X.Offset ~= sizeBefore,
				`{sizeBefore} → {pulse.Size.X.Offset}`
			)
		end
		if toast then
			dumpNode("rush-toast", toast)
			local action = toast:FindFirstChild("Eylem")
			check("Göster düğmesi 44 px", action ~= nil and action.Size.Y.Offset >= 44)
			runIn("client", "panel açık", function()
				Router.open("lines")
			end)
			Sim.advance(0.5)
			click(action)
			Sim.advance(2.5)
			local fx, fz = CameraApi.focus()
			local gap = math.sqrt((fx - stopA.x) ^ 2 + (fz - stopA.z) ^ 2)
			local route = "?"
			runIn("client", "panel durumu", function()
				route = Router.current()
			end)
			check(
				"Göster: panel kapandı, kamera durağa gitti",
				route == nil and gap < 40,
				string.format("panel %s, odak %.0f birim uzakta", tostring(route), gap)
			)
		end
		Sim.advance(6)
		local rateAfter = -1
		serverDo("yoğun saat bitti mi", function()
			rateAfter = Passengers.arrivalRate(line.a)
		end)
		check(
			"yoğun saat süresi dolunca bitti (nitelik boş, geliş normal, halka yok)",
			ReplicatedStorage:GetAttribute("RushStop") == ""
				and math.abs(rateAfter - baseA) < 1e-6
				and folder ~= nil
				and folder:FindFirstChild("YogunSaat") == nil,
			`{tostring(ReplicatedStorage:GetAttribute("RushStop"))} {rateAfter}`
		)
		local waitingA = -1
		serverDo("bekleyen sınırı", function()
			waitingA = Passengers.waiting(line.a)
		end)
		check("bekleyen sınırı yine geçerli", waitingA >= 0 and waitingA <= waitingCap, `{waitingA}/{waitingCap}`)

		-- susturma: ses menüsündeki "Yoğun saat" satırı
		local speaker = guiNamed("Ses")
		local menu = guiNamed("SesMenusu")
		local rushRow = guiNamed("YogunSaatSatiri")
		check("ses menüsünde 'Yoğun saat' satırı (44 px)", rushRow ~= nil and rushRow.Size.Y.Offset >= 44)
		if speaker and menu and rushRow then
			if menu.Visible then
				click(guiNamed("SesMenusuOrtu"))
			end
			click(speaker)
			click(rushRow)
			Sim.advance(1)
			check("yoğun saat bildirimi kapandı (kayıtta)", profile.settings.rush == false)
			check(
				"satır 'Kapalı', kart ekrana sığıyor",
				rushRow:FindFirstChild("Durum").Text == clientText.Sound.off and menu.Size.Y.Offset <= 390 - 58 - 8,
				`kart {menu.Size.Y.Offset} px`
			)
			dumpNode("sound-menu", menu)
			click(guiNamed("SesMenusuOrtu"))
			serverDo("yoğun saat B durağında (sessiz)", function()
				RushHour.begin(line.b)
			end)
			Sim.advance(0.5)
			local ringB = folder and folder:FindFirstChild("YogunSaat")
			check(
				"susturulmuşken bildirim yok, halka var",
				toastNamed(rushText(stopB)) == nil and ringB ~= nil and ringB:GetAttribute("StopId") == line.b
			)
			Sim.advance(6)
			click(speaker)
			click(rushRow)
			Sim.advance(1)
			check("yoğun saat bildirimi yeniden açık", profile.settings.rush == true)
			click(guiNamed("SesMenusuOrtu"))
		end
		-- zamanlayıcı: bittikten sonra INTERVAL (40 sn) içinde yenisi kendiliğinden başlar
		local seen = nil
		for _ = 1, 50 do
			Sim.advance(1, 0.25)
			local current = ReplicatedStorage:GetAttribute("RushStop")
			if current ~= "" then
				seen = current
				break
			end
		end
		check("zamanlayıcı yeni yoğun saati kendiliğinden başlattı", seen ~= nil, tostring(seen))
		Sim.advance(6)
		Config.RUSH = QUIET_RUSH
		serverDo("yoğun saat sessiz ayarlara döndü", function()
			RushHour.reschedule()
		end)
		check("yoğun saat sonunda kapalı", ReplicatedStorage:GetAttribute("RushStop") == "")
		-- yetkisiz oyuncu "rush" komutunu kullanamaz
		send("Cheat", "rush")
		check("yetkisiz 'rush' komutu bir şey başlatmadı", ReplicatedStorage:GetAttribute("RushStop") == "")

		-- 2) hepsini ayarla -----------------------------------------------------------
		local function release()
			serverDo("otobüsler garaja (deneme)", function()
				for _, bus in profile.buses do
					if bus.line then
						bus.line = nil
						BusSim.setLine(player, bus.id, nil)
					end
				end
				BusTouch.clear(player)
				PlayerData.addMoney(player, 200000)
				PlayerData.changed.fire(player)
			end)
			Sim.advance(1)
		end
		local function serverPlanAll()
			local steps, summary = {}, nil
			runIn("server", "sunucu planı", function()
				steps, summary = Planner.planAll(
					Rules,
					AutoFleetSys.snapshot(player, profile),
					AutoFleetSys.weights(profile),
					AutoFleetSys.sharedWeight
				)
			end)
			return steps, summary
		end
		release()
		runIn("client", "hatlar paneli", function()
			Router.open("lines")
		end)
		Sim.advance(1)
		local body = guiNamed("Govde")
		local content = body and body:FindFirstChild("lines")
		local toolbar = content and content:FindFirstChild("Toplu")
		local allButton = toolbar and toolbar:FindFirstChild("HepsiniAyarla")
		local switch = toolbar and toolbar:FindFirstChild("Otomatik")
		local list = nil
		for _, child in (if content then content:GetChildren() else {}) do
			if child.ClassName == "ScrollingFrame" then
				list = child
			end
		end
		check(
			"hatlar paneli: 'Hepsini ayarla' ve 'Otomatik' kuruldu",
			toolbar ~= nil and toolbar.Visible == true and allButton ~= nil and switch ~= nil and list ~= nil
		)
		if toolbar and allButton and switch and list then
			check(
				"dar ekranda toplu satır başlığın altında, liste aşağıda (üst üste binmez)",
				toolbar.Position.Y.Offset == 54
					and toolbar.Size.Y.Offset == 44
					and list.Position.Y.Offset >= 54 + 44
					and allButton.Size.Y.Scale == 1
					and switch.Size.Y.Scale == 1
					and switch.Size.X.Offset >= 150,
				`satır y={toolbar.Position.Y.Offset} liste y={list.Position.Y.Offset}`
			)
			check(
				"düğme yazıları",
				allButton.Text == clientText.Lines.allButton
					and switch:FindFirstChild("Ad").Text == clientText.Lines.autoSwitch
					and switch:FindFirstChild("Durum").Text == clientText.Sound.off
			)
			dumpNode("lines-toolbar", toolbar)
			local steps, summary = serverPlanAll()
			check("hepsini ayarla: yapılacak iş var", #steps > 0 and summary.added > 0, tostring(#steps))
			click(allButton)
			local expectedButton = if summary.cost > 0
				then clientText.fill(clientText.Lines.allConfirm, { cost = clientFormat.money(summary.cost) })
				else clientText.Lines.allConfirmFree
			local lineCount = clientText.fill(
				if summary.lines == 1 then clientText.Lines.allLineOne else clientText.Lines.allLineMany,
				{ n = summary.lines }
			)
			local planText = clientText.fill(
				clientText.Lines.allPlan,
				{ lines = lineCount, change = ClientAutoFleet.allChange(summary) }
			)
			check(
				"ilk dokunuş: düğme bedeli gösteriyor, plan bildirimde",
				allButton.Text == expectedButton and toastNamed(planText) ~= nil,
				`"{allButton.Text}" / "{expectedButton}"`
			)
			dumpNode("lines-toolbar-confirm", toolbar)
			local before = wallet(player)
			local notes = #inbox.Notify
			click(allButton)
			Sim.advance(1)
			local spent = spentSince(before)
			local empty = 0
			for _, each in profile.lines do
				if busesOn(profile, each.id) == 0 then
					empty += 1
				end
			end
			check(
				"onay: hatlar doldu, harcanan gösterilen bedeli aşmadı",
				empty < #profile.lines and spent ~= nil and spent <= summary.cost,
				`boş hat {empty}/{#profile.lines}, harcanan {spent} / {summary.cost}`
			)
			check(
				"onay bildirimi (sunucu)",
				notified("Bütün hatlar ayarlandı", notes),
				inbox.Notify[#inbox.Notify] and tostring(inbox.Notify[#inbox.Notify][1])
			)
			check("düğme eski hâline döndü", allButton.Text == clientText.Lines.allButton)
			local again = serverPlanAll()
			check("ikinci basış: değişiklik yok (sunucu planı boş)", #again == 0, tostring(#again))
			Sim.advance(4)
			click(allButton)
			check("ikinci basış: 'zaten ayarlı' bildirimi", toastNamed(clientText.Lines.allNothing) ~= nil)
			-- bütçe: 0 bedelle onay para harcamaz (garajdakiler yine hatta çıkar)
			release()
			before = wallet(player)
			send("AutoFleetAll", 0)
			check("bütçe 0: para harcanmadı", (spentSince(before) or 1) <= 0, tostring(spentSince(before)))
			-- bozuk istekler
			before = wallet(player)
			send("AutoFleetAll", -5)
			send("AutoFleetAll", 0 / 0)
			send("AutoFleetAll", "çok")
			send("AutoFleetAll", 100, "fazla")
			check("bozuk AutoFleetAll istekleri para harcamadı", (spentSince(before) or 1) <= 0)

			-- 3) otomatik dağıtım -------------------------------------------------------
			release()
			-- bir hattı boşaltıp garajda boş otobüs bırak: eldeki son plan sonrası
			serverDo("hatlar dolduruldu", function()
				AutoFleetSys.applyAll(player, profile.money)
				BusTouch.clear(player)
			end)
			local target = profile.lines[1]
			local emptied = {}
			serverDo("bir hat boşaltıldı (elle değil)", function()
				for _, bus in profile.buses do
					if bus.line == target.id then
						bus.line = nil
						BusSim.setLine(player, bus.id, nil)
						table.insert(emptied, bus.id)
					end
				end
				PlayerData.changed.fire(player)
			end)
			check("deneme hattı boşaldı", #emptied > 0 and busesOn(profile, target.id) == 0)
			local idleBefore = {}
			for _, bus in profile.buses do
				if bus.line == nil then
					idleBefore[bus.id] = true
				end
			end
			local notes2 = #inbox.Notify
			before = wallet(player)
			local busCount = #profile.buses
			click(switch)
			Sim.advance(1)
			check(
				"Otomatik açıldı (kayıtta), ipucu bildirimi",
				profile.settings.auto == true
					and switch:FindFirstChild("Durum").Text == clientText.Sound.on
					and toastNamed(clientText.Lines.autoOnHint) ~= nil
			)
			dumpNode("lines-toolbar-auto", toolbar)
			Sim.advance(Config.AUTO_DISPATCH.FIRST_DELAY + 12, 0.25)
			local placed = 0
			for _, bus in profile.buses do
				if idleBefore[bus.id] and bus.line ~= nil then
					placed += 1
				end
			end
			check(
				"otomatik dağıtım: garajdaki boş otobüs hatta geçti, para harcanmadı, otobüs alınmadı",
				placed > 0 and (spentSince(before) or 1) <= 0 and #profile.buses == busCount,
				`{placed} otobüs hatta, harcanan {spentSince(before)}`
			)
			check("otomatik dağıtım bildirimi", notified("Otomatik:", notes2))
			-- elle dokunulan otobüse 60 sn dokunulmaz: hepsi elle garaja çekilir
			serverDo("bütün otobüsler elle garaja", function()
				for _, bus in profile.buses do
					if bus.line then
						Fleet.assign(player, bus, nil)
					end
				end
			end)
			local movedNow = -1
			serverDo("dağıtım (elle bırakılanlar bekliyor)", function()
				movedNow = Dispatch.run(player)
			end)
			local onLines = 0
			for _, bus in profile.buses do
				if bus.line ~= nil then
					onLines += 1
				end
			end
			check(
				"elle bırakılan otobüslere dokunulmadı (60 sn)",
				movedNow == 0 and onLines == 0,
				`{movedNow} taşındı`
			)
			Sim.advance(Config.AUTO_DISPATCH.HOLD_SECONDS + 1)
			before = wallet(player)
			serverDo("dağıtım (süre doldu)", function()
				movedNow = Dispatch.run(player)
			end)
			check(
				"60 sn sonra dağıtım yeniden yapabiliyor (en çok 3 otobüs, para yok)",
				movedNow > 0 and movedNow <= Config.AUTO_DISPATCH.MAX_MOVES and (spentSince(before) or 1) <= 0,
				`{movedNow} taşındı`
			)
			click(switch)
			Sim.advance(1)
			check("Otomatik kapandı (kayıtta)", profile.settings.auto == false)
			send("SetSetting", "auto", "evet")
			check("bozuk ayar isteği otomatiği açmadı", profile.settings.auto == false)
		end
		runIn("client", "panel kapandı", function()
			Router.close()
		end)

		-- 4) deneyim bildirimleri -----------------------------------------------------
		local REAL_NOTIFY = Config.NOTIFY
		local mapName = REAL_NOTIFY.mapName
		local enabledNow = true
		runIn("server", "bildirim kapısı", function()
			enabledNow = Reminders.enabled()
		end)
		check(
			"bildirimler kapalı (şablon boş): izin sorulmadı, kuyruk ve istek yok",
			not enabledNow
				and #inbox.NotifyOptIn == 0
				and Sim.optInPrompts == 0
				and Sim.memory[mapName] == nil
				and #Sim.httpRequests == 0
				and profile.notifyAsked == false,
			`izin {#inbox.NotifyOptIn}, istek {#Sim.httpRequests}`
		)
		local polled = -1
		serverDo("kapalıyken bakış", function()
			polled = Reminders.poll()
		end)
		check("kapalıyken bakış hiçbir şey yapmadı", polled == 0 and Sim.memory[mapName] == nil)
		local testOutcome = nil
		serverDo("kapalıyken yönetici denemesi", function()
			testOutcome = Reminders.test(player)
		end)
		check("kapalıyken yönetici denemesi: 'off'", testOutcome == "off" and #Sim.httpRequests == 0)

		-- aç: şablon ve gizli değer (deneme değerleri)
		local ON = table.clone(REAL_NOTIFY)
		ON.templateId = "sim-template"
		Config.NOTIFY = table.freeze(ON)
		Sim.secrets[ON.secretName] = "sim-key"
		-- ilk "sen yokken" alımından sonra bir kez izin
		serverDo("sen yokken kazanç", function()
			Offline.simulateAway(player, 3600)
		end)
		send("ClaimOffline")
		Sim.advance(2.5)
		check(
			"ilk alımdan sonra bir kez izin istendi",
			profile.notifyAsked == true and #inbox.NotifyOptIn == 1 and Sim.optInChecks == 1 and Sim.optInPrompts == 1,
			`olay {#inbox.NotifyOptIn}, sorgu {Sim.optInChecks}, pencere {Sim.optInPrompts}`
		)
		serverDo("yine sen yokken kazanç", function()
			Offline.simulateAway(player, 3600)
		end)
		Sim.advance(1.5)
		send("ClaimOffline")
		Sim.advance(2.5)
		check("ikinci alımda yeniden sorulmadı", #inbox.NotifyOptIn == 1 and Sim.optInPrompts == 1)
		Sim.canOptIn = false
		serverDo("yönetici denemesi", function()
			testOutcome = Reminders.test(player)
		end)
		Sim.advance(2)
		local last = Sim.httpRequests[#Sim.httpRequests]
		check(
			"yönetici denemesi: istek gitti, Roblox izin vermiyorsa pencere açılmadı",
			testOutcome == "ok" and last ~= nil and last.Url == Reminder.url(player.UserId) and Sim.optInPrompts == 1,
			tostring(testOutcome)
		)
		local requestsBefore = #Sim.httpRequests

		-- çıkışta kuyruğa: izni sorulmuş, geliri ve otobüsü olan oyuncu
		local who = Sim.addPlayer("Bildirim", 4031, "tr-tr")
		Sim.advance(3)
		local whoProfile = serverProfile(who)
		check("ikinci oyuncu yüklendi", whoProfile ~= nil)
		if whoProfile then
			serverDo("izin sorulmuş, gelirli, otobüslü", function()
				whoProfile.notifyAsked = true
				whoProfile.offline.rate = 5
				-- garajda bir otobüs (yalnız kayıt: oyuncu birazdan çıkıyor)
				table.insert(whoProfile.buses, { id = PlayerData.newId(who, "b"), model = Config.BUSES[1].id })
			end)
			local leftAt = Sim.osTime()
			Sim.removePlayer(who)
			Sim.advance(2)
			local entry = Sim.memory[mapName] and Sim.memory[mapName][Reminder.pendingKey(4031)]
			check(
				"çıkışta kuyruğa yazıldı: vade 8 sa sonra (sen yokken sınırı)",
				entry ~= nil
					and math.abs(entry.value.due - (leftAt + Config.OFFLINE.MAX_SECONDS)) <= 3
					and entry.sortKey == entry.value.due
					and entry.value.tries == 0,
				entry and `vade {entry.value.due - leftAt}` or "kayıt yok"
			)
			local sent = -1
			serverDo("vadeden önce bakış", function()
				sent = Reminders.poll()
			end)
			check("vadeden önce gönderilmedi", sent == 0 and #Sim.httpRequests == requestsBefore)
			Sim.shiftClock(Config.OFFLINE.MAX_SECONDS + 60)
			serverDo("vadeden sonra bakış", function()
				sent = Reminders.poll()
			end)
			local request = Sim.httpRequests[#Sim.httpRequests]
			local sentMap = Sim.memory[mapName .. "_sent"]
			check(
				"vadede gönderildi: Open Cloud isteği, anahtar gizli değerden",
				sent == 1
					and #Sim.httpRequests == requestsBefore + 1
					and request.Url == "https://apis.roblox.com/cloud/v2/users/4031/notifications"
					and request.Method == "POST"
					and request.Headers["x-api-key"] == "<secret>"
					and request.secret == "sim-key"
					and string.find(request.Body, '"message_id":"sim-template"', 1, true) ~= nil
					and string.find(request.Body, '"universe":"universes/10783787394"', 1, true) ~= nil
					and Sim.memory[mapName][Reminder.pendingKey(4031)] == nil
					and sentMap ~= nil
					and sentMap[Reminder.sentKey(4031)] ~= nil,
				request and request.Body
			)
			print(`B3|notify-body|{request and request.Body}`)
			-- günde en çok bir
			serverDo("aynı gün yeniden kuyrukta", function()
				Reminders.queue(4031, Sim.osTime() - Config.OFFLINE.MAX_SECONDS - 5)
				sent = Reminders.poll()
			end)
			check(
				"aynı gün ikinci bildirim gitmedi, kayıt silindi",
				sent == 0
					and #Sim.httpRequests == requestsBefore + 1
					and Sim.memory[mapName][Reminder.pendingKey(4031)] == nil
			)
			-- geri gelince silinir
			serverDo("ileri vadeli kayıt", function()
				Reminders.queue(4031, Sim.osTime())
			end)
			check("kayıt kuyrukta", Sim.memory[mapName][Reminder.pendingKey(4031)] ~= nil)
			local back = Sim.addPlayer("Bildirim", 4031, "tr-tr")
			Sim.advance(3)
			check("oyuncu dönünce bekleyen bildirimi silindi", Sim.memory[mapName][Reminder.pendingKey(4031)] == nil)
			-- oyundayken vadesi gelen kayıt gönderilmez
			serverDo("oyundayken vadesi gelmiş kayıt", function()
				Reminders.queue(4031, Sim.osTime() - Config.OFFLINE.MAX_SECONDS - 5)
				sent = Reminders.poll()
			end)
			check(
				"oyundaki oyuncuya gönderilmedi",
				sent == 0
					and #Sim.httpRequests == requestsBefore + 1
					and Sim.memory[mapName][Reminder.pendingKey(4031)] == nil
			)
			Sim.removePlayer(back)
			Sim.advance(2)
			if Sim.memory[mapName] then
				Sim.memory[mapName][Reminder.pendingKey(4031)] = nil
			end
		end
		-- geçici hata: en çok 3 deneme; kalıcı hata: bırakılır
		Sim.httpStatus = 503
		local requests503 = #Sim.httpRequests
		local tries = {}
		serverDo("geçici hata", function()
			Reminders.queue(1004, Sim.osTime() - Config.OFFLINE.MAX_SECONDS - 5)
			Reminders.poll()
		end)
		local retry = Sim.memory[mapName][Reminder.pendingKey(1004)]
		table.insert(tries, retry and retry.value.tries or -1)
		for _ = 1, 2 do
			Sim.shiftClock(Config.NOTIFY.retrySeconds + 5)
			serverDo("yeniden deneme", function()
				Reminders.poll()
			end)
			retry = Sim.memory[mapName][Reminder.pendingKey(1004)]
			table.insert(tries, retry and retry.value.tries or -1)
		end
		check(
			"geçici hata (503): 3 deneme, sonra bırakıldı",
			#Sim.httpRequests - requests503 == 3 and tries[1] == 1 and tries[2] == 2 and tries[3] == -1,
			`{#Sim.httpRequests - requests503} istek, denemeler {table.concat(tries, ",")}`
		)
		Sim.httpStatus = 403
		local requests403 = #Sim.httpRequests
		serverDo("kalıcı hata", function()
			Reminders.queue(1005, Sim.osTime() - Config.OFFLINE.MAX_SECONDS - 5)
			Reminders.poll()
		end)
		check(
			"kalıcı hata (403): bir istek, kayıt silindi",
			#Sim.httpRequests - requests403 == 1 and Sim.memory[mapName][Reminder.pendingKey(1005)] == nil
		)
		Sim.httpStatus = 200
		Sim.secrets[ON.secretName] = nil
		local requestsSecret = #Sim.httpRequests
		serverDo("gizli değer yok", function()
			Reminders.queue(1006, Sim.osTime() - Config.OFFLINE.MAX_SECONDS - 5)
			Reminders.poll()
		end)
		local waiting6 = Sim.memory[mapName][Reminder.pendingKey(1006)]
		check(
			"gizli değer yoksa istek gitmedi, kayıt yeniden denenecek",
			#Sim.httpRequests == requestsSecret and waiting6 ~= nil and waiting6.value.tries == 1
		)
		-- kapat: kuyruktaki kayıt bile gönderilmez
		Config.NOTIFY = REAL_NOTIFY
		Sim.shiftClock(Config.NOTIFY.retrySeconds + 5)
		serverDo("kapalıyken bakış", function()
			polled = Reminders.poll()
		end)
		check("kapatınca kuyruktaki kayıt da gönderilmedi", polled == 0 and #Sim.httpRequests == requestsSecret)
		Sim.memory[mapName] = nil
		Sim.memory[mapName .. "_sent"] = nil
		Sim.canOptIn = true
	end
	check(
		"yoğun saat, hepsini ayarla ve bildirimlerde hata yok",
		#Sim.errors == errorsBefore,
		Sim.errors[errorsBefore + 1]
	)
end
do
	local spent = Sim.now() - b3VirtualStart
	local pad = (120 - spent % 120) % 120
	if pad > 0.5 then
		Sim.advance(pad)
	end
	Sim.shiftClock(b3ClockOffset - (Sim.osTime() - math.floor(Sim.now())))
end

-- ---------------------------------------------------------------- Terminalim
-- Kendi terminalin (garaj binası): kayıt (Profile.terminal, v6'ya ek alan), istekler (renk, stil, süs: doğrulama, hız
-- sınırı, para bir kez), binaya görünüm (WorldApi.setGarageLook; burada izlenir), garaj modelinin sahip nitelikleri,
-- haritadaki işaretler (kendi / başka / boş), yakın bakış (kamera inişi, panel, Hud gizlenir, geri dönüş), binaya
-- dokunmak, telefon yerleşimleri (844×390, 390×844; dokunma hedefleri ≥ 44 px) ve başka şirketin yalnız okunur kartı.
-- Panelin, kartın ve işaretlerin ağacı ile kamera "TUI|" satırlarıyla, terminalin çevresindeki parçalar "TUP|" (P|
-- biçiminde) satırlarıyla basılır: resimleri çizmek için (dünya dökümüne girmez).
section("Terminalim")
do
	local errorsBefore = #Sim.errors
	local scripts = player:FindFirstChild("PlayerScripts")
	local function clientModule(name)
		local module = scripts and scripts:FindFirstChild(name, true)
		local result = nil
		if module and module.ClassName == "ModuleScript" then
			runIn("client", "istemci modülü " .. name, function()
				result = Sim.require("client", module)
			end)
		end
		return result
	end
	local View = clientModule("TerminalView")
	local Markers = clientModule("TerminalMarkers")
	local CameraApi = clientModule("Camera")
	local Router = clientModule("Router")
	local PlayerData, Garages, World, Catalog, Rules, Strings
	runIn("server", "Terminalim sunucu modülleri", function()
		PlayerData = Sim.require("server", Systems.PlayerData)
		Garages = Sim.require("server", Systems.Garages)
		World = Sim.require("server", Systems.World)
		Catalog = Sim.require("server", Shared.TerminalCatalog)
		Rules = Sim.require("server", Shared.Util.Terminal)
		Strings = Sim.require("server", Shared.Strings)
	end)
	local profile = serverProfile(player)
	local state = lastState()
	local depots = city and city:FindFirstChild("Depots")
	local ready = check(
		"Terminalim denemesi kuruldu",
		View ~= nil
			and Markers ~= nil
			and CameraApi ~= nil
			and Router ~= nil
			and Garages ~= nil
			and World ~= nil
			and Catalog ~= nil
			and Rules ~= nil
			and Strings ~= nil
			and profile ~= nil
			and state ~= nil
			and state.garageIndex >= 1
			and depots ~= nil
			and clientText ~= nil
			and clientFormat ~= nil
	)
	if ready then
		local own = state.garageIndex
		local ownModel = depots:FindFirstChild("Depot" .. own)
		local depot = City.depot(own)
		local tr = Strings.tr
		local userInput = game:GetService("UserInputService")
		local function byte(value)
			return math.clamp(math.floor(value * 255 + 0.5), 0, 255)
		end
		local function hexOf(color)
			if typeof(color) ~= "Color3" and type(color) ~= "table" then
				return "-"
			end
			return string.format("%02x%02x%02x", byte(color.R), byte(color.G), byte(color.B))
		end
		local function sameColor(a, b)
			return a ~= nil and b ~= nil and hexOf(a) == hexOf(b)
		end
		local function packed(color)
			return byte(color.R) * 65536 + byte(color.G) * 256 + byte(color.B)
		end
		-- count'tan sonra gelen bildirimlerden metni text olanların sayısı
		local function notedSince(count, text)
			local seen = 0
			for index = count + 1, #inbox.Notify do
				if inbox.Notify[index][1] == text then
					seen += 1
				end
			end
			return seen
		end
		local function serverDo(title, fn)
			runIn("server", title, fn)
			Sim.advance(0.5)
		end
		local function clientDo(title, fn, wait)
			runIn("client", title, fn)
			Sim.advance(wait or 0.5)
		end
		-- kayıttaki Terminalim: "renk/stil/süsler"
		local function saved()
			local terminal = profile.terminal
			return `{terminal.color}/{terminal.style}/{table.concat(terminal.decor, ",")}`
		end
		local function lastLook()
			return terminalLooks[#terminalLooks] or {}
		end
		local function pointer(kind, inputState, position, key)
			return {
				UserInputType = Types.Enum.UserInputType[kind],
				UserInputState = Types.Enum.UserInputState[inputState],
				Position = position,
				Delta = vec3(0, 0, 0),
				KeyCode = if key then Types.Enum.KeyCode[key] else Types.Enum.KeyCode.Unknown,
			}
		end

		-- görünüm izleyicisi: World.setGarageLook çağrıları kaydedilir, asıl işlev yine çağrılır (açık kalır: rebirth
		-- denemesi yeni garaja uygulanan görünümü okur)
		local realLook = World.setGarageLook
		World.setGarageLook = function(index, look)
			table.insert(terminalLooks, {
				index = index,
				color = look.color,
				style = look.style,
				decor = table.concat(look.decor, ","),
			})
			return realLook(index, look)
		end

		-- arayüz ağacının ekrandaki dikdörtgenleri (yerleşim motoru yok: Size/Position/AnchorPoint, UIPadding,
		-- kare simgeler için UIAspectRatioConstraint, kaydırmalı gövdenin tuvali); çizim sırasıyla (ZIndex, sonra sıra)
		local function rectsOf(root, width, height, originX, originY)
			local list = {}
			local function walk(node, px, py, pw, ph, clip, depth, prefix)
				local padding = node:FindFirstChildOfClass("UIPadding")
				if padding then
					local left = padding.PaddingLeft.Scale * pw + padding.PaddingLeft.Offset
					local right = padding.PaddingRight.Scale * pw + padding.PaddingRight.Offset
					local top = padding.PaddingTop.Scale * ph + padding.PaddingTop.Offset
					local bottom = padding.PaddingBottom.Scale * ph + padding.PaddingBottom.Offset
					px, py, pw, ph = px + left, py + top, pw - left - right, ph - top - bottom
				end
				local children = {}
				for order, child in node:GetChildren() do
					if Sim.isA(child.ClassName, "GuiObject") and child.Visible ~= false then
						table.insert(children, { child = child, order = order })
					end
				end
				table.sort(children, function(a, b)
					local za, zb = a.child.ZIndex or 1, b.child.ZIndex or 1
					if za ~= zb then
						return za < zb
					end
					return a.order < b.order
				end)
				for _, item in children do
					local child = item.child
					local size, position = child.Size, child.Position
					local w = size.X.Scale * pw + size.X.Offset
					local h = size.Y.Scale * ph + size.Y.Offset
					local aspect = child:FindFirstChildOfClass("UIAspectRatioConstraint")
					if aspect and w > 0 and h > 0 then
						local ratio = aspect.AspectRatio or 1
						if w / h > ratio then
							w = h * ratio
						else
							h = w / ratio
						end
					end
					local anchor = child.AnchorPoint
					local ax, ay = if anchor then anchor.X else 0, if anchor then anchor.Y else 0
					local x = px + position.X.Scale * pw + position.X.Offset - ax * w
					local y = py + position.Y.Scale * ph + position.Y.Offset - ay * h
					local path = if prefix == "" then child.Name else prefix .. "/" .. child.Name
					local entry = { node = child, x = x, y = y, w = w, h = h, clip = clip, depth = depth, path = path }
					table.insert(list, entry)
					local inner = clip
					local scrolling = child.ClassName == "ScrollingFrame"
					if child.ClipsDescendants or scrolling then
						inner = {
							math.max(clip[1], x),
							math.max(clip[2], y),
							math.min(clip[3], x + w),
							math.min(clip[4], y + h),
						}
					end
					if scrolling then
						local canvas, offset = child.CanvasSize, child.CanvasPosition
						local cw = canvas.X.Scale * w + canvas.X.Offset
						local ch = canvas.Y.Scale * h + canvas.Y.Offset
						local ox, oy = if offset then offset.X else 0, if offset then offset.Y else 0
						local canvasW, canvasH = if cw > 0 then cw else w, if ch > 0 then ch else h
						walk(child, x - ox, y - oy, canvasW, canvasH, inner, depth + 1, path)
					else
						walk(child, x, y, w, h, inner, depth + 1, path)
					end
				end
			end
			local x0, y0 = originX or 0, originY or 0
			walk(root, x0, y0, width, height, { x0, y0, x0 + width, y0 + height }, 0, "")
			return list
		end

		-- arayüz ağacını "TUI|<etiket>|n|derinlik|yol|sınıf|x,y,w,h|kırpma|dönüş|zemin|saydamlık|köşe|çizgi|yazı rengi|
		-- yazı boyu|ölçekli|sınır|yazı tipi|hizalar|yazı" satırlarıyla basar (resim çizimi için)
		local function dumpGui(tag, root, width, height, originX, originY)
			for _, item in rectsOf(root, width, height, originX, originY) do
				local node = item.node
				local class = node.ClassName
				local isText = class == "TextLabel" or class == "TextButton"
				local corner = node:FindFirstChildOfClass("UICorner")
				local radius = 0
				if corner then
					local short = math.min(item.w, item.h)
					radius = math.min(corner.CornerRadius.Scale * short + corner.CornerRadius.Offset, short / 2)
				end
				local stroke = node:FindFirstChildOfClass("UIStroke")
				local strokeText = "-"
				if stroke and stroke.Enabled ~= false then
					strokeText = `{hexOf(stroke.Color)},{stroke.Thickness or 1},{stroke.Transparency or 0}`
				end
				local limit = node:FindFirstChildOfClass("UITextSizeConstraint")
				local text = ""
				if isText then
					text = string.gsub(node.Text or "", "[|\n]", " ")
				end
				local clip = item.clip
				local fields = {
					"TUI",
					tag,
					"n",
					tostring(item.depth),
					item.path,
					class,
					string.format("%.1f,%.1f,%.1f,%.1f", item.x, item.y, item.w, item.h),
					string.format("%.1f,%.1f,%.1f,%.1f", clip[1], clip[2], clip[3], clip[4]),
					tostring(node.Rotation or 0),
					hexOf(node.BackgroundColor3),
					tostring(node.BackgroundTransparency or 0),
					string.format("%.1f", radius),
					strokeText,
					if isText then hexOf(node.TextColor3) else "-",
					if isText then tostring(node.TextSize) else "0",
					if isText and node.TextScaled then "1" else "0",
					if limit then `{limit.MinTextSize},{limit.MaxTextSize}` else "-",
					if isText then tostring(node.Font) else "-",
					if isText then `{tostring(node.TextXAlignment)},{tostring(node.TextYAlignment)}` else "-",
					text,
				}
				print(table.concat(fields, "|"))
			end
		end

		-- kamera (odak, uzaklık, eğim, dönüş; tools/render_sim.py ile aynı tanım) ve ekran boyu
		local function dumpCamera(tag, width, height)
			local fx, fz = CameraApi.focus()
			local eye = camera.CFrame.Position
			local dx, dy, dz = eye.X - fx, eye.Y - City.GROUND_Y, eye.Z - fz
			local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
			print(
				string.format(
					"TUI|%s|cam|%.3f|%.3f|%.3f|%.4f|%.4f|%d|%d",
					tag,
					fx,
					fz,
					distance,
					math.deg(math.asin(dy / distance)),
					math.deg(math.atan2(dx, dz)),
					width,
					height
				)
			)
		end

		-- terminalin çevresindeki parçalar ("TUP|", P| biçimi): yakın bakış resminin zemini
		local function dumpNearby(radius)
			local centre = ownModel.PrimaryPart.Position
			local count = 0
			Dump.parts(Sim, workspace, function(line)
				if string.sub(line, 1, 2) ~= "P|" then
					return
				end
				local fields = string.split(line, "|")
				local x, z = tonumber(fields[5]), tonumber(fields[7])
				if x and z and (x - centre.X) ^ 2 + (z - centre.Z) ^ 2 <= radius * radius then
					count += 1
					print("TU" .. line)
				end
			end)
			return count
		end

		-- 1) başlangıç: varsayılan Terminalim, yeterli para
		local moneyBefore = profile.money
		serverDo("Terminalim varsayılana döndü", function()
			profile.terminal = Rules.default()
			profile.money = math.max(profile.money, 200000)
			PlayerData.changed.fire(player)
			Garages.refreshOwner(player)
		end)
		state = lastState()
		local auto = Garages.autoColor(own)
		check(
			"durumda Terminalim: otomatik renk, Klasik, süs yok, garajın otomatik rengi",
			state.terminal ~= nil
				and state.terminal.color == 0
				and state.terminal.style == 1
				and #state.terminal.decor == 0
				and state.terminal.auto == packed(auto),
			state.terminal and `{state.terminal.color}/{state.terminal.style} auto={state.terminal.auto}`
		)
		check(
			"garaj modelinde sahip nitelikleri (OwnerUserId, OwnerName, OwnerColor)",
			ownModel ~= nil
				and ownModel:GetAttribute("OwnerUserId") == player.UserId
				and ownModel:GetAttribute("OwnerName") == Strings.fill(tr.Company, { name = player.DisplayName })
				and sameColor(ownModel:GetAttribute("OwnerColor"), auto),
			ownModel and `{ownModel:GetAttribute("OwnerUserId")} "{ownModel:GetAttribute("OwnerName")}"`
		)
		check(
			"katalog: 12 renk, 3 stil, 6 süs (birim testlerindeki kopyayla aynı)",
			#Catalog.COLORS == 12
				and #Catalog.STYLES == 3
				and #Catalog.DECOR == 6
				and Catalog.decor("agaclar").cost == 2000
				and Catalog.decor("cesme").cost == 12000
				and Catalog.decor("saatkulesi").cost == 50000
		)

		-- 2) renk: kayda yazılır, durum gelir, binaya ve tabelaya uygulanır, bildirim gelir
		Sim.advance(3) -- hız sınırının birikimi dolsun
		local looks = #terminalLooks
		local notes = #inbox.Notify
		send("TerminalSetColor", 5)
		state = lastState()
		local look = lastLook()
		check("renk seçildi (kayıt ve durum)", profile.terminal.color == 5 and state.terminal.color == 5, saved())
		check(
			"görünüm binaya uygulandı (setGarageLook: seçilen renk, stil, süsler)",
			#terminalLooks == looks + 1
				and look.index == own
				and sameColor(look.color, Catalog.COLORS[5])
				and look.style == 1
				and look.decor == "",
			`{#terminalLooks - looks} çağrı`
		)
		check(
			"tabelanın ve garaj modelinin rengi seçilen renk",
			sameColor(ownModel:GetAttribute("OwnerColor"), Catalog.COLORS[5])
		)
		check("renk bildirimi", notedSince(notes, tr.TerminalColorSet) == 1)
		send("TerminalSetColor", 5)
		check("aynı renk yeniden: görünüm yeniden uygulanmadı", #terminalLooks == looks + 1)

		-- 3) geçersiz istekler yok sayılır (tür, aralık, NaN, sonsuz, kesir, tablo, bilinmeyen süs)
		local errorsMid = #Sim.errors
		-- para denetimleri sefer gelirini düşer (wallet/rewardSince): otobüsler bu sırada da kazandırır
		local money = wallet(player)
		for _, value in { 13, -1, 2.5, 0 / 0, math.huge, "3", { 1 }, true } do
			send("TerminalSetColor", value)
			send("TerminalSetStyle", value)
		end
		send("TerminalSetColor")
		send("TerminalSetStyle", 0)
		send("TerminalSetStyle", 4)
		for _, value in { "havuz", 12, string.rep("a", 500), { "agaclar" }, "AGACLAR", "" } do
			send("TerminalBuyDecor", value)
		end
		check(
			"geçersiz renk / stil / süs istekleri yok sayıldı (kayıt, para ve bina aynı, hata yok)",
			saved() == "5/1/"
				and rewardSince(money, player) == 0
				and #terminalLooks == looks + 1
				and #Sim.errors == errorsMid,
			`{saved()} {rewardSince(money, player)} {Sim.errors[errorsMid + 1] or ""}`
		)

		-- 4) stil
		notes = #inbox.Notify
		send("TerminalSetStyle", 3)
		look = lastLook()
		check(
			"stil seçildi, binaya uygulandı, bildirim",
			profile.terminal.style == 3
				and lastState().terminal.style == 3
				and look.style == 3
				and sameColor(look.color, Catalog.COLORS[5])
				and notedSince(notes, Strings.fill(tr.TerminalStyleSet, { name = Catalog.STYLES[3].nameTr })) == 1,
			saved()
		)

		-- 5) hız sınırı: aynı anda 8 renk isteğinden yalnız birikim (4) kadarı işlenir; renk bildirimi en çok 3 sn'de
		-- bir gider
		send("TerminalSetColor", 0)
		Sim.advance(3)
		looks = #terminalLooks
		notes = #inbox.Notify
		local colorRemote = remotes:FindFirstChild("TerminalSetColor")
		Sim.run("client", function()
			for value = 1, 8 do
				colorRemote:FireServer(value)
			end
		end)
		Sim.advance(1)
		check(
			"hız sınırı: art arda 8 istekten 4'ü işlendi (son renk 4)",
			profile.terminal.color == 4 and #terminalLooks == looks + 4,
			`renk {profile.terminal.color}, {#terminalLooks - looks} görünüm`
		)
		check(
			"art arda renk seçiminde tek bildirim",
			notedSince(notes, tr.TerminalColorSet) == 1,
			`{notedSince(notes, tr.TerminalColorSet)} bildirim`
		)

		-- 6) süs: para önce ve bir kez düşer; alınmışa para alınmaz; çift dokunuş bir kez; para yetmezse verilmez
		local trees = Catalog.decor("agaclar")
		Sim.advance(2)
		money = wallet(player)
		notes = #inbox.Notify
		send("TerminalBuyDecor", "agaclar")
		look = lastLook()
		local treesCost = clientFormat.money(2000, "tr")
		local bought = Strings.fill(tr.TerminalDecorBought, { name = trees.nameTr, cost = treesCost })
		check(
			"süs alındı: 2 000 bir kez düştü, kayıtta, binada, bildirim",
			rewardSince(money, player) == -2000
				and saved() == "4/3/agaclar"
				and look.decor == "agaclar"
				and notedSince(notes, bought) == 1,
			`{rewardSince(money, player)}, {saved()}`
		)
		notes = #inbox.Notify
		send("TerminalBuyDecor", "agaclar")
		check(
			"alınmış süse para alınmadı (bilgi bildirimi)",
			rewardSince(money, player) == -2000
				and saved() == "4/3/agaclar"
				and notedSince(notes, Strings.fill(tr.TerminalDecorOwned, { name = trees.nameTr })) == 1,
			`{rewardSince(money, player)} {saved()}`
		)
		Sim.advance(2)
		money = wallet(player)
		local buyRemote = remotes:FindFirstChild("TerminalBuyDecor")
		Sim.run("client", function()
			buyRemote:FireServer("cesme")
			buyRemote:FireServer("cesme")
		end)
		Sim.advance(1)
		check(
			"aynı anda iki alım isteği: para bir kez düştü (12 000)",
			rewardSince(money, player) == -12000 and saved() == "4/3/agaclar,cesme",
			`{rewardSince(money, player)}, {saved()}`
		)
		serverDo("para azaldı", function()
			profile.money = 100
			PlayerData.changed.fire(player)
		end)
		money = wallet(player)
		notes = #inbox.Notify
		send("TerminalBuyDecor", "saatkulesi")
		check(
			"para yetmeyince süs verilmedi, para değişmedi (hata bildirimi)",
			rewardSince(money, player) == 0
				and profile.money < 50000
				and saved() == "4/3/agaclar,cesme"
				and notedSince(notes, Strings.fill(tr.NotEnoughMoney, { cost = clientFormat.money(50000, "tr") }))
					== 1,
			`{rewardSince(money, player)} {profile.money} {saved()}`
		)
		serverDo("para geri geldi", function()
			profile.money = 200000
			PlayerData.changed.fire(player)
		end)
		send("Cheat", "terminal")
		check("yetkisiz 'terminal' komutu Terminalim'i sıfırlamadı", saved() == "4/3/agaclar,cesme", saved())

		-- 7) haritadaki işaretler: kendi, başka şirketin (misafir), boş garaj
		local guest = Sim.addPlayer("Komsu", 3001, "en-us")
		Sim.advance(3)
		local guestIndex = Garages.indexOf(guest)
		local guestModel = guestIndex and depots:FindFirstChild("Depot" .. guestIndex)
		check(
			"misafirin garajında sahip nitelikleri",
			guestModel ~= nil
				and guestModel:GetAttribute("OwnerUserId") == 3001
				and guestModel:GetAttribute("OwnerName") == Strings.fill(Strings.en.Company, { name = "Komsu" }),
			guestModel and tostring(guestModel:GetAttribute("OwnerName"))
		)
		-- terminal binasını kuran dal (wm-term3d) gibi: etiket ve görünüm nitelikleri (bilinmeyen süs sayılmaz)
		local guestLevel = 1
		if guestModel then
			guestModel:AddTag("Terminal")
			guestModel:SetAttribute("Style", 2)
			guestModel:SetAttribute("Decor", "agaclar,cicekler,bozuk")
			local building = guestModel:FindFirstChild("Building")
			guestLevel = (building and building:GetAttribute("Level")) or 1
		end
		local emptyIndex = nil
		for index = 1, #City.DEPOTS do
			local model = depots:FindFirstChild("Depot" .. index)
			if model and index ~= own and index ~= guestIndex and (model:GetAttribute("OwnerUserId") or 0) == 0 then
				emptyIndex = index
				break
			end
		end
		clientDo("kamera uzakta", function()
			Router.close()
			CameraApi.focusOn(depot.plotX, depot.plotZ, 700)
		end, 3)
		local markerCount = 0
		for index = 1, #City.DEPOTS do
			if Markers.marker(index) then
				markerCount += 1
			end
		end
		check(`her garaja bir işaret ({#City.DEPOTS})`, markerCount == #City.DEPOTS, `{markerCount} işaret`)
		check(
			"işaret türleri: kendi, başka şirketin, boş",
			Markers.kind(own) == "own"
				and guestIndex ~= nil
				and Markers.kind(guestIndex) == "other"
				and emptyIndex ~= nil
				and Markers.kind(emptyIndex) == "empty",
			`{Markers.kind(own)} {guestIndex and Markers.kind(guestIndex)} {emptyIndex and Markers.kind(emptyIndex)}`
		)
		local ownMarker = Markers.marker(own)
		local badge = ownMarker and ownMarker:FindFirstChild("Rozet")
		local caption = ownMarker and ownMarker:FindFirstChild("Yazi")
		local function ringOf(marker)
			local button = marker and marker:FindFirstChild("Rozet")
			local circle = button and button:FindFirstChild("Daire")
			return circle and circle:FindFirstChildOfClass("UIStroke")
		end
		check(
			"kendi işareti: görünür, 'Terminalim' yazısı, halkası seçilen renkte, dokunma alanı ≥ 44 px",
			ownMarker ~= nil
				and ownMarker.Enabled == true
				and caption ~= nil
				and caption.Visible == true
				and caption.Text == clientText.Terminal.marker
				and ringOf(ownMarker) ~= nil
				and sameColor(ringOf(ownMarker).Color, Catalog.COLORS[4])
				and badge.Size.X.Offset >= 44
				and badge.Size.Y.Offset >= 44,
			ownMarker and `görünür={tostring(ownMarker.Enabled)}`
		)
		local guestMarker = guestIndex and Markers.marker(guestIndex)
		local guestCaption = guestMarker and guestMarker:FindFirstChild("Yazi")
		check(
			"başka şirketin işaretinde yazı yok, halkası sahibin renginde",
			guestMarker ~= nil
				and guestCaption ~= nil
				and guestCaption.Visible == false
				and ringOf(guestMarker) ~= nil
				and sameColor(ringOf(guestMarker).Color, guestModel:GetAttribute("OwnerColor"))
		)
		check(
			"işaret terminalin ortasında (modelin PrimaryPart'ı)",
			ownMarker ~= nil
				and ownModel.PrimaryPart ~= nil
				and (ownMarker.Adornee.Position - ownModel.PrimaryPart.Position).Magnitude < 1
		)
		-- işaretlerin ekrandaki yeri ve ağacı (resim: haritada rozetler)
		local viewport = camera.ViewportSize
		dumpCamera("harita", viewport.X, viewport.Y)
		for index = 1, #City.DEPOTS do
			local marker = Markers.marker(index)
			local anchor = marker and marker.Adornee
			if marker and anchor and marker.Enabled then
				local point, onScreen = camera:WorldToViewportPoint(anchor.Position)
				if onScreen then
					local size, shift = marker.Size, marker.SizeOffset
					local w, h = size.X.Offset, size.Y.Offset
					local x = point.X - w / 2 + shift.X * w
					local y = point.Y - h / 2 - shift.Y * h
					dumpGui(`harita-{index}`, marker, w, h, x, y)
				end
			end
		end
		-- uzak kamera: kendi ve misafirin terminali birlikte ekranda; rozetler ekranda yine aynı boyda
		local guestDepot = guestIndex and City.depot(guestIndex)
		if guestDepot then
			local midX, midZ = (depot.plotX + guestDepot.plotX) / 2, (depot.plotZ + guestDepot.plotZ) / 2
			local spanX, spanZ = math.abs(depot.plotX - guestDepot.plotX), math.abs(depot.plotZ - guestDepot.plotZ)
			-- kamera uzaklığı kendi sınırına kırpar (Style.CAMERA_DISTANCE_MAX)
			local far = math.max(math.max(spanX / 0.37, spanZ / 0.22) * 1.3, 900)
			clientDo("kamera çok uzakta", function()
				CameraApi.focusOn(midX, midZ, far)
			end, 4)
			check(
				"uzak kamerada da işaretler görünür, rozet boyu aynı (ekranda sabit)",
				ownMarker ~= nil
					and ownMarker.Enabled == true
					and guestMarker ~= nil
					and guestMarker.Enabled == true
					and badge.Size.X.Offset >= 44,
				string.format("%.0f stud", CameraApi.distance())
			)
			dumpCamera("genis", viewport.X, viewport.Y)
			for index = 1, #City.DEPOTS do
				local marker = Markers.marker(index)
				local anchor = marker and marker.Adornee
				if marker and anchor and marker.Enabled then
					local point, onScreen = camera:WorldToViewportPoint(anchor.Position)
					if onScreen then
						local size, shift = marker.Size, marker.SizeOffset
						local w, h = size.X.Offset, size.Y.Offset
						local x = point.X - w / 2 + shift.X * w
						local y = point.Y - h / 2 - shift.Y * h
						dumpGui(`genis-{index}`, marker, w, h, x, y)
					end
				end
			end
		end
		clientDo("kamera yakında", function()
			CameraApi.focusOn(depot.plotX, depot.plotZ, 180)
		end, 3)
		check(
			"kamera yakınken işaretler gizli (bina zaten görünür)",
			ownMarker ~= nil and ownMarker.Enabled == false
		)
		clientDo("kamera yine uzakta", function()
			CameraApi.focusOn(depot.plotX, depot.plotZ, 700)
		end, 3)

		-- 8) kendi işaretine dokun: yakın bakış, Terminalim paneli; Hud ve işaretler gizlenir
		click(badge)
		Sim.advance(1.5)
		local screen = guiNamed("TerminalEkrani")
		local panel = guiNamed("TerminalPaneli")
		local card = guiNamed("TerminalKarti")
		local index, isOwn = View.current()
		check(
			"kendi işaretine dokununca yakın bakış ve Terminalim paneli açıldı",
			View.isActive()
				and index == own
				and isOwn == true
				and screen ~= nil
				and screen.Enabled == true
				and panel ~= nil
				and panel.Visible == true
				and card ~= nil
				and card.Visible == false,
			`{tostring(index)} {tostring(isOwn)}`
		)
		local bar = guiNamed("AltCubuk")
		check(
			"yakın bakışta para hapı, harita düğmeleri, alt çubuk ve işaretler gizli",
			guiNamed("ParaKarti").Visible == false
				and guiNamed("HaritaDugmeleri").Visible == false
				and bar ~= nil
				and bar.Position.Y.Offset > 0
				and ownMarker.Enabled == false,
			bar and `alt çubuk {bar.Position.Y.Offset}`
		)
		check(
			"kamera terminale indi (yakın bakış uzaklığı)",
			CameraApi.isOrbiting() and CameraApi.distance() >= 70 and CameraApi.distance() <= 260,
			string.format("%.0f stud", CameraApi.distance())
		)
		if screen and panel and card then
			-- 9) panelin içeriği ve dokunuşlar (renk, stil, süs, Otomatik)
			local function item(name)
				return panel:FindFirstChild(name, true)
			end
			local function ringShown(colorIndex)
				local swatch = item("Renk" .. colorIndex)
				local ringFrame = swatch and swatch:FindFirstChild("Halka")
				return ringFrame ~= nil and ringFrame.Visible == true
			end
			local function onlyRing(colorIndex)
				for other = 1, #Catalog.COLORS do
					if ringShown(other) ~= (other == colorIndex) then
						return false
					end
				end
				return true
			end
			local function decorRow(key)
				local row = item("Sus_" .. key)
				return row and row:FindFirstChild("SatinAl"), row and row:FindFirstChild("Alindi")
			end
			state = lastState()
			local levelText = clientText.fill(
				clientText.Garage.level,
				{ level = state.garageLevel, name = Config.garageLevelName(state.garageLevel, "tr") }
			)
			check(
				"panel: başlık, şirket adı, kasa, binanın seviyesi",
				item("Baslik").Text == clientText.Terminal.title
					and item("AltYazi").Text == clientText.fill(clientText.Company, { name = player.DisplayName })
					and item("Para").Text == clientFormat.money(state.money)
					and item("Seviye").Text == levelText,
				`"{item("Baslik").Text}" "{item("AltYazi").Text}" "{item("Para").Text}" "{item("Seviye").Text}"`
			)
			local treesBuy, treesOwned = decorRow("agaclar")
			local clockBuy, clockOwned = decorRow("saatkulesi")
			check(
				"panel: 12 renk + Otomatik, seçili (4) halkalı; 3 stil; alınan süs 'Alındı ✓', alınmayan 'Satın al'",
				item("Renk12") ~= nil
					and item("Renk13") == nil
					and item("RenkOtomatik") ~= nil
					and onlyRing(4)
					and item("Stil3") ~= nil
					and item("Stil4") == nil
					and treesOwned ~= nil
					and treesOwned.Visible == true
					and treesBuy.Visible == false
					and clockBuy ~= nil
					and clockBuy.Visible == true
					and clockOwned.Visible == false
			)
			click(item("Renk7"))
			check(
				"panelden renk: kayıtta, binada, panelde halka",
				profile.terminal.color == 7 and sameColor(lastLook().color, Catalog.COLORS[7]) and onlyRing(7),
				saved()
			)
			click(item("Stil2"))
			check("panelden stil", profile.terminal.style == 2 and lastLook().style == 2, saved())
			money = wallet(player)
			local flagsBuy, flagsOwned = decorRow("bayraklar")
			click(flagsBuy)
			check(
				"panelden süs: para düştü, 'Alındı ✓' göründü",
				rewardSince(money, player) == -6000
					and saved() == "7/2/agaclar,bayraklar,cesme"
					and flagsOwned ~= nil
					and flagsOwned.Visible == true
					and flagsBuy.Visible == false,
				`{rewardSince(money, player)}, {saved()}`
			)
			click(item("RenkOtomatik"))
			local autoLabel = item("RenkOtomatik"):FindFirstChild("Yazi")
			check(
				"panelden Otomatik: renk 0, binada renk yok (otomatik), tabela garajın rengi, '✓'",
				profile.terminal.color == 0
					and lastLook().color == nil
					and sameColor(ownModel:GetAttribute("OwnerColor"), auto)
					and onlyRing(0)
					and autoLabel ~= nil
					and string.find(autoLabel.Text, "✓", 1, true) ~= nil,
				saved()
			)
			click(item("Renk7"))

			-- 10) telefon boyları: panel ekranda, düğmeler ≥ 44 px ve üst üste binmiyor; terminal görünen alanın
			-- ortasında, avlusu o alana sığıyor
			local function fits(frame, width, height, minButtons)
				local problems = {}
				local list = rectsOf(screen, width, height)
				local frameRect = nil
				for _, entry in list do
					if entry.node == frame then
						frameRect = entry
					end
				end
				if not frameRect then
					return false, "çerçeve yok"
				end
				local fx, fy, fw, fh = frameRect.x, frameRect.y, frameRect.w, frameRect.h
				if fx < 0 or fy < 0 or fx + fw > width + 0.5 or fy + fh > height + 0.5 then
					table.insert(problems, `çerçeve {fx},{fy} {fw}×{fh}`)
				end
				local docked = if width >= height
					then math.abs(fx + fw - (width - 12)) < 0.5
					else math.abs(fy + fh - (height - 8)) < 0.5
				if not docked then
					table.insert(problems, `yeri {fx},{fy} {fw}×{fh}`)
				end
				local body = frame:FindFirstChild("Govde")
				local bodyRect = nil
				for _, entry in list do
					if body and entry.node == body then
						bodyRect = entry
					end
				end
				if body and (not bodyRect or bodyRect.h < 150) then
					table.insert(problems, `gövde kısa ({bodyRect and bodyRect.h})`)
				end
				local prefix = frameRect.path .. "/"
				local buttons = {}
				for _, entry in list do
					local inside = string.sub(entry.path, 1, #prefix) == prefix
					if inside and Sim.isA(entry.node.ClassName, "GuiButton") then
						entry.inBody = string.find(entry.path, "/Govde/", 1, true) ~= nil
						table.insert(buttons, entry)
						if entry.w < 44 - 0.01 or entry.h < 44 - 0.01 then
							table.insert(problems, `{entry.node.Name} {entry.w}×{entry.h}`)
						end
						if entry.x < fx - 0.5 or entry.x + entry.w > fx + fw + 0.5 then
							table.insert(problems, `{entry.node.Name} yatayda taşıyor`)
						end
						if entry.inBody and bodyRect then
							local top = entry.y - bodyRect.y + body.CanvasPosition.Y
							if top < 0 or top + entry.h > body.CanvasSize.Y.Offset + 0.5 then
								table.insert(problems, `{entry.node.Name} tuvalden taşıyor`)
							end
						elseif entry.y < fy - 0.5 or entry.y + entry.h > fy + fh + 0.5 then
							table.insert(problems, `{entry.node.Name} dikeyde taşıyor`)
						end
					end
				end
				for i = 1, #buttons do
					for j = i + 1, #buttons do
						local a, b = buttons[i], buttons[j]
						local overlap = a.x < b.x + b.w - 0.5
							and b.x < a.x + a.w - 0.5
							and a.y < b.y + b.h - 0.5
							and b.y < a.y + a.h - 0.5
						if a.inBody == b.inBody and overlap then
							table.insert(problems, `{a.node.Name} ∩ {b.node.Name}`)
						end
					end
				end
				if #buttons < minButtons then
					table.insert(problems, `{#buttons} düğme`)
				end
				return #problems == 0, `{#buttons} düğme, {fw}×{fh}; ` .. table.concat(problems, "; ")
			end
			local function framing(frame, model, width, height)
				local areaW, areaH = width, height
				if width >= height then
					areaW = frame.Position.X.Offset
				else
					areaH = frame.Position.Y.Offset
				end
				local primary = model.PrimaryPart
				local point = camera:WorldToViewportPoint(primary.Position)
				local cx, cy = areaW / 2, areaH / 2
				local problems = {}
				if math.abs(point.X - cx) > width * 0.05 or math.abs(point.Y - cy) > height * 0.05 then
					table.insert(problems, `terminal {math.floor(point.X)},{math.floor(point.Y)} ≠ orta {cx},{cy}`)
				end
				local cf, size = primary.CFrame, primary.Size
				for _, sx in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local corner = cf.Position
							+ cf.RightVector * (sx * size.X / 2)
							+ cf.LookVector * (sz * size.Z / 2)
						local p = camera:WorldToViewportPoint(corner)
						if p.X < 0 or p.Y < 0 or p.X > areaW or p.Y > areaH then
							table.insert(problems, `köşe {math.floor(p.X)},{math.floor(p.Y)}`)
						end
					end
				end
				local distance = string.format("%.0f stud", CameraApi.distance())
				return #problems == 0, `{distance}; ` .. table.concat(problems, "; ")
			end
			local fullViewport = camera.ViewportSize
			local fullScreen = screen.AbsoluteSize
			local function resize(width, height)
				camera.ViewportSize = Types.vec2(width, height)
				screen.AbsoluteSize = Types.vec2(width, height)
				Sim.advance(0.3)
			end
			local function restoreSize()
				camera.ViewportSize = fullViewport
				screen.AbsoluteSize = fullScreen
				Sim.advance(0.3)
			end
			local function reenter(target)
				clientDo("yakın bakış kapandı", function()
					View.leave()
				end, 1)
				clientDo("yakın bakış yeniden", function()
					View.enter(target)
				end, 1.5)
			end
			print(`  terminalin çevresinde {dumpNearby(170)} parça (TUP)`)
			local body = panel:FindFirstChild("Govde")
			-- yakın bakış açıkken ekran değişir (1920×1080 → yatay telefon → dikey: telefon döndü); yeniden girmeden
			-- kamera yeni görünen alana sığar (TerminalView, REFIT_DELAY + geçiş)
			check("ekran değişmeden önce yakın bakış açık", View.isActive() and CameraApi.isOrbiting())
			for _, size in { { 844, 390 }, { 390, 844 } } do
				local width, height = size[1], size[2]
				resize(width, height)
				Sim.advance(2)
				local ok, detail = fits(panel, width, height, 20)
				check(`Terminalim paneli {width}×{height}: yerinde, düğmeler ≥ 44 px ve ayrık`, ok, detail)
				local placed, where = framing(panel, ownModel, width, height)
				check(`{width}×{height}: terminal görünen alanın ortasında, avlusu sığıyor`, placed, where)
				local tag = `own-{width}x{height}`
				dumpCamera(tag, width, height)
				dumpGui(tag, screen, width, height)
				if body then
					-- gövdenin sonu (süsler) da çizilsin
					local visible = body.Size.Y.Offset
					body.CanvasPosition = Types.vec2(0, math.max(0, body.CanvasSize.Y.Offset - visible))
					dumpCamera(tag .. "-alt", width, height)
					dumpGui(tag .. "-alt", screen, width, height)
					body.CanvasPosition = Types.vec2(0, 0)
				end
			end
			restoreSize()

			-- 11) binaya (avluya) dokunmak da yakın bakışı açar; Esc kapatır, kamera önceki görünüme döner
			clientDo("yakın bakış kapandı", function()
				View.leave()
			end, 1)
			clientDo("kamera garaja", function()
				CameraApi.focusOn(depot.plotX, depot.plotZ, 400)
			end, 3)
			local point = camera:WorldToViewportPoint(ownModel.PrimaryPart.Position)
			local tap = vec3(point.X, point.Y - 36, 0)
			Sim.fire(userInput, "InputBegan", pointer("MouseButton1", "Begin", tap), false)
			Sim.fire(userInput, "InputEnded", pointer("MouseButton1", "End", tap), false)
			Sim.advance(1.5)
			index, isOwn = View.current()
			check(
				"terminalin avlusuna dokununca da yakın bakış açıldı",
				View.isActive() and index == own and isOwn == true,
				tostring(index)
			)
			local keyAt = vec3(0, 0, 0)
			Sim.fire(userInput, "InputBegan", pointer("Keyboard", "Begin", keyAt, "Escape"), false)
			Sim.fire(userInput, "InputEnded", pointer("Keyboard", "End", keyAt, "Escape"), false)
			Sim.advance(1.5)
			check(
				"Esc yakın bakışı kapattı: kamera önceki uzaklığa döndü, Hud ve işaretler geri geldi",
				not View.isActive()
					and not CameraApi.isOrbiting()
					and math.abs(CameraApi.distance() - 400) < 40
					and screen.Enabled == false
					and guiNamed("ParaKarti").Visible == true
					and guiNamed("HaritaDugmeleri").Visible == true
					and bar.Position.Y.Offset < 0
					and ownMarker.Enabled == true,
				string.format("%.0f stud, alt çubuk %d", CameraApi.distance(), bar.Position.Y.Offset)
			)

			-- 12) Garaj panelindeki "Terminalim" düğmesi; yakın bakışta panel açılınca yakın bakış biter
			clientDo("garaj paneli", function()
				Router.open("garage")
			end, 1)
			local garageButton = guiNamed("Terminalim")
			check(
				"Garaj panelinde 'Terminalim' düğmesi (≥ 44 px)",
				garageButton ~= nil
					and garageButton.Text == clientText.Terminal.open
					and garageButton.Size.Y.Offset >= 44
			)
			click(garageButton)
			Sim.advance(1.5)
			index = View.current()
			check(
				"'Terminalim' düğmesi paneli kapatıp kendi terminaline yakın bakışı açtı",
				View.isActive() and index == own and Router.current() == nil and panel.Visible == true,
				tostring(Router.current())
			)
			clientDo("hatlar paneli", function()
				Router.open("lines")
			end, 1.5)
			check(
				"yakın bakışta bir panel açılınca yakın bakış biter",
				not View.isActive() and not CameraApi.isOrbiting() and Router.current() == "lines",
				tostring(Router.current())
			)
			clientDo("panel kapandı", function()
				Router.close()
			end, 1)

			-- 13) başka şirketin terminali: yalnız okunur kart; sahibi çıkınca kapanır
			clientDo("kamera uzakta (misafir)", function()
				CameraApi.focusOn(depot.plotX, depot.plotZ, 700)
			end, 3)
			click(guestMarker and guestMarker:FindFirstChild("Rozet"))
			Sim.advance(1.5)
			index, isOwn = View.current()
			local function cardItem(name)
				return card:FindFirstChild(name, true)
			end
			check(
				"başka şirketin işaretine dokununca yalnız okunur kart açıldı",
				View.isActive()
					and guestIndex ~= nil
					and index == guestIndex
					and isOwn == false
					and card.Visible == true
					and panel.Visible == false
					and CameraApi.isOrbiting(),
				`{tostring(index)} {tostring(isOwn)}`
			)
			if guestModel then
				local guestLevelText = clientText.fill(
					clientText.Garage.level,
					{ level = guestLevel, name = Config.garageLevelName(guestLevel, "tr") }
				)
				check(
					"kart: sahibin adı, binanın seviyesi, stil ve süs sayısı (modelin niteliklerinden)",
					cardItem("Baslik").Text == guestModel:GetAttribute("OwnerName")
						and cardItem("Seviye").Text == guestLevelText
						and cardItem("Stil").Text == clientText.fill(
							clientText.Terminal.styleLine,
							{ name = Catalog.STYLES[2].nameTr }
						)
						and cardItem("Susler").Text
							== clientText.fill(clientText.Terminal.decorLine, { n = 2, total = #Catalog.DECOR }),
					`"{cardItem("Baslik").Text}" "{cardItem("Seviye").Text}" "{cardItem("Stil").Text}"`
						.. ` "{cardItem("Susler").Text}"`
				)
			end
			local cardButtons = {}
			for _, node in card:GetDescendants() do
				if Sim.isA(node.ClassName, "GuiButton") then
					table.insert(cardButtons, node.Name)
				end
			end
			table.sort(cardButtons)
			check(
				"kartta değiştiren düğme yok (yalnız ✕ ve 'Haritaya dön')",
				table.concat(cardButtons, ",") == "HaritayaDon,Kapat",
				table.concat(cardButtons, ",")
			)
			if guestModel then
				for _, size in { { 844, 390 }, { 390, 844 } } do
					local width, height = size[1], size[2]
					resize(width, height)
					reenter(guestIndex)
					local ok, detail = fits(card, width, height, 2)
					check(`başka şirketin kartı {width}×{height}: yerinde, düğmeler ≥ 44 px`, ok, detail)
					local placed, where = framing(card, guestModel, width, height)
					check(`{width}×{height}: başka şirketin terminali görünen alanın ortasında`, placed, where)
					local tag = `visit-{width}x{height}`
					dumpCamera(tag, width, height)
					dumpGui(tag, screen, width, height)
				end
				restoreSize()
				Sim.removePlayer(guest)
				Sim.advance(2.5)
				check(
					"sahibi çıkınca kart kapandı, garaj boşaldı (OwnerUserId 0), işareti boş",
					not View.isActive()
						and guestModel:GetAttribute("OwnerUserId") == 0
						and guestModel:GetAttribute("OwnerName") == ""
						and Markers.kind(guestIndex) == "empty",
					`{tostring(guestModel:GetAttribute("OwnerUserId"))} {tostring(Markers.kind(guestIndex))}`
				)
				guestModel:RemoveTag("Terminal")
				guestModel:SetAttribute("Style", nil)
				guestModel:SetAttribute("Decor", nil)
			end
		else
			check("Terminalim ekranı kuruldu (TerminalEkrani, TerminalPaneli, TerminalKarti)", false)
		end

		-- 14) sonraki bölümler için: harita görünümü ve ilk para; Terminalim seçimleri kalır (rebirth ve kayıt
		-- denemeleri ömür boyu kaldığını sınar)
		Sim.removePlayer(guest)
		clientDo("kamera eve", function()
			View.leave()
			CameraApi.home()
		end, 2)
		serverDo("para eski hâline", function()
			profile.money = moneyBefore
			PlayerData.changed.fire(player)
		end)
		check(
			"Terminalim seçimleri sonraki bölümlere kalıyor (renk 7, Modern, üç süs)",
			saved() == "7/2/agaclar,bayraklar,cesme",
			saved()
		)
	end
	check("Terminalim bölümünde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- kalabalık sunucu
section("Kalabalık sunucu")
do
	local errorsBefore = #Sim.errors
	local guests = {}
	for index = 2, #City.DEPOTS do
		table.insert(
			guests,
			Sim.addPlayer("Misafir" .. index, 2000 + index, if index % 2 == 0 then "en-us" else "tr-tr")
		)
		Sim.advance(0.5)
	end
	Sim.advance(3)
	local kickedCount = 0
	for _, guest in guests do
		if Sim.kicked[guest] then
			kickedCount += 1
		end
	end
	check(`{#City.DEPOTS} oyuncu sığıyor`, kickedCount == 0, `{kickedCount} oyuncu atıldı`)
	local depotsFolder = city and city:FindFirstChild("Depots")
	if depotsFolder then
		local owners = {}
		local owned = 0
		for index = 1, #City.DEPOTS do
			local model = depotsFolder:FindFirstChild("Depot" .. index)
			local label = model and model:FindFirstChild("OwnerLabel", true)
			if label and label.Text ~= "" and not string.find(label.Text, "FREE", 1, true) then
				owned += 1
				owners[label.Text] = (owners[label.Text] or 0) + 1
			end
		end
		check("her oyuncunun garajı var", owned == #City.DEPOTS, `{owned}/{#City.DEPOTS} garaj sahipli`)
		-- Terminalim işaretleri sahibi garaj modelinin niteliğinden okur: her garajda sahibin numarası
		local marked = 0
		for index = 1, #City.DEPOTS do
			local model = depotsFolder:FindFirstChild("Depot" .. index)
			if model and (model:GetAttribute("OwnerUserId") or 0) ~= 0 then
				marked += 1
			end
		end
		check("her garaj modelinde sahibin numarası (OwnerUserId)", marked == #City.DEPOTS, `{marked}/{#City.DEPOTS}`)
	end
	local extra = Sim.addPlayer("Fazla", 2999, "tr-tr")
	Sim.advance(3)
	print(
		`  {#City.DEPOTS + 1}. oyuncu: {if Sim.kicked[extra]
			then "atıldı (" .. Sim.kicked[extra] .. ")"
			else "kabul edildi"}`
	)
	for _, guest in guests do
		Sim.removePlayer(guest)
	end
	Sim.removePlayer(extra)
	Sim.advance(3)
	if depotsFolder then
		local stale = {}
		for index = 1, #City.DEPOTS do
			local model = depotsFolder:FindFirstChild("Depot" .. index)
			local userId = model and model:GetAttribute("OwnerUserId")
			if userId and userId ~= 0 and userId ~= player.UserId then
				table.insert(stale, `{index}:{userId}`)
			end
		end
		check("çıkanların garajında sahip niteliği kalmadı", #stale == 0, table.concat(stale, ", "))
	end
	check("kalabalık sunucuda hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- rebirth ve şehir yolculuğu
-- Eşik → rebirth paneli (iki adımlı onay) → tur sıfırlanır, Avrupa açılır → seçim kartı → Berlin'e ışınlanma
-- (önce başarısız, sonra açık sunucuya) → süre dolar → "Burada devam et" ile İstanbul'da kalır.
section("Rebirth ve şehir yolculuğu")
if remotes and Systems then
	local errorsBefore = #Sim.errors
	local Rebirth, Strings, PlayerData, Passengers, CityScreen
	runIn("server", "rebirth modülleri", function()
		Rebirth = Sim.require("server", Shared.Util.Rebirth)
		Strings = Sim.require("server", Shared.Strings)
		PlayerData = Sim.require("server", Systems.PlayerData)
		Passengers = Sim.require("server", Systems.Passengers)
	end)
	do
		local scripts = player:FindFirstChild("PlayerScripts")
		local module = scripts and scripts:FindFirstChild("CityScreen", true)
		if module and module.ClassName == "ModuleScript" then
			runIn("client", "şehir kartı modülü", function()
				CityScreen = Sim.require("client", module)
			end)
		end
	end
	local function notified(text)
		for _, entry in inbox.Notify do
			if entry[1] == text then
				return true
			end
		end
		return false
	end
	local function cardMode()
		return if CityScreen then CityScreen.mode() else "?"
	end

	local ready = check(
		"rebirth denemesi kuruldu",
		Rebirth ~= nil
			and Strings ~= nil
			and PlayerData ~= nil
			and clientText ~= nil
			and clientFormat ~= nil
			and serverProfile(player) ~= nil
	)
	if ready then
		local profile = serverProfile(player)
		local need = Rebirth.requirement(Config, 0)
		send("Rebirth")
		check("eşik aşılmadan rebirth olmadı", profile ~= nil and profile.rebirths == 0)
		check(
			"eşik bildirimi geldi",
			notified(Strings.fill(Strings.tr.RebirthNotReady, { need = clientFormat.money(need, "tr") }))
		)
		Sim.advance(6) -- Rebirth isteği en çok 5 sn'de bir (Guard)

		-- ömür boyu alanlar (rebirth'ten sonra aynı kalmalı)
		local kept = {
			totalEarned = profile.totalEarned,
			passengers = profile.stats.passengers,
			claims = profile.daily.claims,
			tutorial = profile.tutorial,
			music = profile.settings.music,
			bus1 = profile.goals.bus1,
			-- Terminalim (Terminalim bölümünden kaldı: renk 7, Modern, üç süs)
			terminal = `{profile.terminal.color}/{profile.terminal.style}/{table.concat(profile.terminal.decor, ",")}`,
		}
		-- otobüsler rebirth'e dek sefer bitirebilir: anlık görüntüden sonra, rebirth'ten önce yazılan kazanç ve yolcu
		-- ayrıca sayılır; denetim eşitliktir (rebirth ömür boyu alanları ne sıfırlar ne de fazladan ekler)
		local late = { earned = 0, passengers = 0 }
		local restoreCounters = nil
		local dataModule = Systems:FindFirstChild("PlayerData")
		runIn("server", "sefer sayacı kuruldu", function()
			local Data = Sim.require("server", dataModule)
			local addMoney, addPassengers = Data.addMoney, Data.addPassengers
			local function lifetime(who, field)
				local live = Data.get(who)
				if not live then
					return 0
				end
				return if field == "earned" then live.totalEarned else live.stats.passengers
			end
			local function counted(who, field, run)
				local before = lifetime(who, field)
				local result = run()
				local live = Data.get(who)
				if who == player and live and live.rebirths == 0 then
					late[field] += lifetime(who, field) - before
				end
				return result
			end
			Data.addMoney = function(who, amount, earned)
				return counted(who, "earned", function()
					return addMoney(who, amount, earned)
				end)
			end
			Data.addPassengers = function(who, count)
				return counted(who, "passengers", function()
					return addPassengers(who, count)
				end)
			end
			restoreCounters = function()
				Data.addMoney, Data.addPassengers = addMoney, addPassengers
			end
		end)
		check("rebirth öncesi filo ve hat var", #profile.buses > 0 and #profile.lines > 0)
		-- tur başına: büyümüş garaj binası ve durak yükseltmesi (Vitrin ve durak kartı bölümlerinden kaldı)
		local garageBefore = if lastState() then lastState().garageIndex else 0
		local grownBefore = buildingStats(garageBefore)
		check(
			"rebirth öncesi garaj binası büyük, durak yükseltmesi var",
			grownBefore ~= nil
				and profile.garageLevel > 1
				and grownBefore.level == profile.garageLevel
				and (upgradedStop == nil or profile.stopLevels[upgradedStop] == 3),
			`garaj {profile.garageLevel}, bina {grownBefore and grownBefore.level}`
		)
		profile.runEarned = need
		send("RequestSync")
		local state = lastState()
		check(
			"rebirth hazır (State)",
			state ~= nil and state.rebirth.ready == true and state.rebirth.required == need and state.rebirth.count == 0,
			state and `{state.rebirth.earned}/{state.rebirth.required}`
		)
		local rebirthButton = barButton("rebirth")
		local badge = rebirthButton and rebirthButton:FindFirstChild("Rozet")
		check("rebirth düğmesinin rozeti yanıyor", badge ~= nil and badge.Visible == true)

		click(rebirthButton)
		local confirm = guiNamed("RebirthYap")
		check("rebirth paneli açıldı", confirm ~= nil)
		-- ilk rebirth Avrupa haritasını açar: küçük dünya kartında Avrupa vurgulu, öbürleri kilitli
		local unlockLabel = guiNamed("Bolge")
		local unlockMap = unlockLabel and unlockLabel.Parent:FindFirstChild("Harita")
		check(
			"rebirth paneli: Avrupa haritası açılır",
			unlockLabel ~= nil
				and unlockLabel.Text == "Avrupa haritası açılır"
				and unlockMap ~= nil
				and unlockMap:FindFirstChild("europe"):GetAttribute("Durum") == "focus"
				and unlockMap:FindFirstChild("china"):GetAttribute("Durum") == "locked",
			unlockLabel and unlockLabel.Text
		)
		click(confirm)
		check(
			"ilk dokunuş onay istiyor (rebirth henüz yok)",
			profile.rebirths == 0 and confirm ~= nil and confirm.Text == clientText.Rebirth.confirm,
			confirm and confirm.Text
		)
		-- konfeti yalnız büyük anlarda: buraya dek (otobüs, hat, garaj, durak, hedef, günlük ödül…) hiç atılmadı
		local confettiModule = player:FindFirstChild("PlayerScripts")
		confettiModule = confettiModule and confettiModule:FindFirstChild("Confetti", true)
		local function confetti()
			local shown, pooled, bursts = 0, 0, -1
			if confettiModule then
				runIn("client", "konfeti sayıldı", function()
					shown, pooled, bursts = Sim.require("client", confettiModule).stats()
				end)
			end
			return shown, pooled, bursts
		end
		local _, _, burstsBefore = confetti()
		check("rebirth'ten önce hiç konfeti atılmadı", burstsBefore == 0, `{burstsBefore} patlama`)
		click(confirm)
		Sim.advance(1)
		local shownNow, pooledNow, burstsNow = confetti()
		check(
			"rebirth'te kısa konfeti (tek patlama, en çok 28 parça)",
			burstsNow == 1 and shownNow > 0 and shownNow <= 28 and pooledNow <= 28,
			`{burstsNow} patlama, {shownNow} parça görünür, havuzda {pooledNow}`
		)
		Sim.advance(1.5)
		local shownLater = confetti()
		check("konfeti 2 sn içinde bitti", shownLater == 0, `{shownLater} parça görünür`)
		profile = serverProfile(player)
		check(
			"rebirth yapıldı: 1 rebirth, Avrupa açıldı",
			profile.rebirths == 1 and table.concat(profile.regions, ",") == "europe",
			`{profile.rebirths} {table.concat(profile.regions, ",")}`
		)
		check(
			"tur sıfırlandı (para, garaj, filo, hatlar, tur kazancı)",
			profile.money == Config.START_MONEY
				and profile.garageLevel == 1
				and #profile.buses == 0
				and #profile.lines == 0
				and profile.runEarned == 0,
			`para {profile.money}, {#profile.buses} araç, {#profile.lines} hat`
		)
		local extraLeft = 0
		if upgradedStop and Passengers then
			runIn("server", "durak havuzu", function()
				extraLeft = Passengers.extra(player, upgradedStop)
			end)
		end
		check(
			"durak yükseltmeleri sıfırlandı (kayıt, ek yolcu havuzu)",
			next(profile.stopLevels) == nil and extraLeft == 0,
			`{extraLeft} ek yolcu`
		)
		local shrunk = buildingStats(garageBefore)
		check(
			"bırakılan garajın binası kulübeye döndü",
			shrunk ~= nil and shrunk.level == 1,
			shrunk and `seviye {shrunk.level}`
		)
		if restoreCounters then
			restoreCounters()
		end
		local lifetimeNote = `kazanç {kept.totalEarned} + {late.earned} → {profile.totalEarned}, `
			.. `yolcu {kept.passengers} + {late.passengers} → {profile.stats.passengers}`
		-- kazanç ve yolcu: rebirth'ten önceki değer + o arada biten seferler, tam olarak (sıfırlanmaz, fazla eklenmez)
		check(
			"ömür boyu alanlar korundu (kazanç, yolcu, seri, rehber, ayarlar, hedefler)",
			restoreCounters ~= nil
				and profile.totalEarned == kept.totalEarned + late.earned
				and profile.stats.passengers == kept.passengers + late.passengers
				and profile.daily.claims == kept.claims
				and profile.tutorial == kept.tutorial
				and profile.settings.music == kept.music
				and profile.goals.bus1 == kept.bus1,
			lifetimeNote
		)
		local decorNow = table.concat(profile.terminal.decor, ",")
		local terminalNow = `{profile.terminal.color}/{profile.terminal.style}/{decorNow}`
		check(
			"Terminalim rebirth'te kaldı (renk, stil, süsler; ömür boyu)",
			kept.terminal == terminalNow and kept.terminal ~= "0/1/",
			`{kept.terminal} → {terminalNow}`
		)
		local released = city and city:FindFirstChild("Depots")
		released = released and released:FindFirstChild("Depot" .. garageBefore)
		check(
			"bırakılan garajın sahip niteliği silindi; durumda otomatik renk yok (garaj yok)",
			released ~= nil
				and released:GetAttribute("OwnerUserId") == 0
				and lastState() ~= nil
				and lastState().terminal.auto == 0
				and lastState().terminal.color == profile.terminal.color,
			released and tostring(released:GetAttribute("OwnerUserId"))
		)
		state = lastState()
		check(
			"seçim kartı: başlangıç şehri + Dünya Haritası",
			state ~= nil
				and state.city.pick == "travel"
				and table.concat(state.city.choices, ",") == "istanbul,world"
				and state.city.settled == false,
			state and table.concat(state.city.choices, ",")
		)
		check(
			"kalıcı çarpan ×1,5 (sonraki ×2)",
			state ~= nil
				and state.rebirth.multiplier == 1.5
				and state.rebirth.nextMultiplier == 2
				and state.multiplier == 1.5,
			state and tostring(state.multiplier)
		)
		check("rebirth sonrası garaj bırakıldı", state ~= nil and state.garageIndex == 0)
		check(
			"durumda durak yükseltmesi yok",
			state ~= nil and next(state.stopLevels) == nil,
			state and upgradedStop and tostring(state.stopLevels[upgradedStop])
		)
		check(
			"rebirth bildirimi geldi",
			notified(Strings.fill(Strings.tr.RebirthDone, { multiplier = "1,5", region = "Avrupa" }))
		)
		check(
			"şehir kartı açık (seçim)",
			cardMode() == "pick" and guiNamed("Sehir_world") ~= nil and guiNamed("Sehir_istanbul") ~= nil,
			cardMode()
		)
		-- Alçak ekran (yatay telefon, üst çubuk düşülmüş): kart ekrana sığar, seçenekler gerekirse kayar
		local cityCard = guiNamed("SehirKarti")
		local cardScreen = cityCard and cityCard.Parent
		local options = cityCard and cityCard:FindFirstChild("Secenekler")
		if check("şehir kartının ekranı ve seçenek listesi var", cardScreen ~= nil and options ~= nil) then
			local fullSize = cardScreen.AbsoluteSize
			cardScreen.AbsoluteSize = Types.vec2(780, 320)
			Sim.advance(0.5)
			check(
				"alçak ekranda şehir kartı sığıyor, seçenekler kayıyor",
				cityCard.Size.Y.Offset <= 320
					and options.ClassName == "ScrollingFrame"
					and options.CanvasSize.Y.Offset >= options.Size.Y.Offset,
				`kart {cityCard.Size.Y.Offset}, liste {options.Size.Y.Offset}/{options.CanvasSize.Y.Offset}`
			)
			cardScreen.AbsoluteSize = fullSize
			Sim.advance(0.5)
			check(
				"geniş ekranda bütün seçenekler görünüyor",
				options.CanvasSize.Y.Offset == options.Size.Y.Offset,
				`{options.Size.Y.Offset}/{options.CanvasSize.Y.Offset}`
			)
		end

		-- Dünya Haritası: ışınlanma üç denemede de başlamaz → hata kartı (sunucu kaydı ışınlamadan ÖNCE yazılmış olmalı)
		Sim.teleportError = "deneme: ışınlanma kapalı"
		local teleportsBefore = #Sim.teleports
		click(guiNamed("Sehir_world"))
		Sim.advance(12)
		state = lastState()
		check(
			"ışınlanma olmadı: hata kartı",
			state ~= nil
				and state.city.travel == "failed"
				and state.city.target == "world"
				and state.city.canStay == true
				and cardMode() == "failed",
			state and `{state.city.travel} {state.city.target} {cardMode()}`
		)
		check("hata kartında iki düğme", guiNamed("TekrarDene") ~= nil and guiNamed("BuradaKal") ~= nil)
		check("başarısız ışınlanma kaydedilmedi", #Sim.teleports == teleportsBefore)
		check("ışınlanma hatası bildirildi", notified(Strings.tr.TravelFailedWorld))
		local reservation = Sim.reservations[1]
		local servers = Sim.stores["DataStore:OtobusImparatoru_servers:global"]
		local record = reservation and servers and servers["ps_" .. reservation.privateId]
		check(
			"ayrılmış sunucunun kaydı yazıldı (şehir + kod)",
			#Sim.reservations == 1
				and record ~= nil
				and record.city == "world"
				and record.kind == "world"
				and record.code == reservation.code,
			`{#Sim.reservations} ayırma`
		)
		local openMap = Sim.memory["OtobusImparatoru_open_world"]
		local open = reservation and openMap and openMap[reservation.privateId]
		check("açık sunucu listesine eklendi", open ~= nil and open.value.code == reservation.code)

		-- Tekrar dene: bu kez ışınlanma başlar; yeni sunucu ayrılmaz, açık sunucuda yer tutulur
		Sim.teleportError = nil
		local playersBefore = if open then open.value.players else 0
		click(guiNamed("TekrarDene"))
		Sim.advance(1)
		local teleport = Sim.teleports[#Sim.teleports]
		check(
			"ışınlanma başladı (açık sunucuya, TeleportData ile)",
			teleport ~= nil
				and teleport.players[1] == player
				and teleport.code == (reservation and reservation.code)
				and teleport.data ~= nil
				and teleport.data.cityId == "world"
				and #Sim.reservations == 1,
			teleport and tostring(teleport.code)
		)
		open = reservation and openMap and openMap[reservation.privateId]
		check("açık sunucuda yer tutuldu", open ~= nil and open.value.players == playersBefore + 1)
		state = lastState()
		check(
			"kart: şehrine gidiliyor",
			state ~= nil and state.city.travel == "going" and cardMode() == "going",
			state and `{state.city.travel} {cardMode()}`
		)

		-- TeleportInitFailed: yeniden denenir
		teleportsBefore = #Sim.teleports
		Sim.fire(game:GetService("TeleportService"), "TeleportInitFailed", player, nil, "deneme")
		Sim.advance(3)
		check("TeleportInitFailed sonrası yeniden denendi", #Sim.teleports == teleportsBefore + 1, `{#Sim.teleports}`)

		-- oyuncu sunucudan hiç çıkmadı: süre dolunca başarısız sayılır; "Burada devam et" İstanbul'u benimser
		Sim.advance(50)
		state = lastState()
		check(
			"süre doldu: yeniden hata kartı",
			state ~= nil and state.city.travel == "failed" and cardMode() == "failed"
		)
		click(guiNamed("BuradaKal"))
		Sim.advance(2)
		profile = serverProfile(player)
		state = lastState()
		check(
			"burada kaldı: İstanbul'a yerleşti",
			profile ~= nil
				and profile.cityId == "istanbul"
				and profile.pick == "none"
				and state ~= nil
				and state.city.settled == true
				and state.city.travel == "idle"
				and state.city.home == "istanbul",
			state and profile and `{profile.cityId} {state.city.travel}`
		)
		check("garaj yeniden verildi", state ~= nil and state.garageIndex >= 1, state and tostring(state.garageIndex))
		-- Terminalim yeni garaja uygulandı (Garages.assigned → WorldApi.setGarageLook): kayıttaki renk, stil, süsler
		local applied = terminalLooks[#terminalLooks]
		local function depotOwner(index)
			local folder = city and city:FindFirstChild("Depots")
			local model = folder and folder:FindFirstChild("Depot" .. index)
			return model and model:GetAttribute("OwnerUserId")
		end
		local wantColor = if profile then profile.terminal.color else 0
		check(
			"Terminalim yeni garaja uygulandı (görünüm ve sahip nitelikleri)",
			state ~= nil
				and applied ~= nil
				and applied.index == state.garageIndex
				and applied.style == profile.terminal.style
				and applied.decor == table.concat(profile.terminal.decor, ",")
				and (applied.color ~= nil) == (wantColor ~= 0)
				and depotOwner(state.garageIndex) == player.UserId,
			applied and `garaj {applied.index}, stil {applied.style}, süsler {applied.decor}`
		)
		check("şehir kartı kapandı", cardMode() == "hidden", cardMode())
		check("hoş geldin bildirimi", notified(Strings.fill(Strings.tr.CityWelcome, { city = "İstanbul" })))
		local cityLabel = guiNamed("SehirAdi")
		check(
			"üst bilgide şehir ve çarpan",
			cityLabel ~= nil
				and string.find(cityLabel.Text, "İstanbul", 1, true) ~= nil
				and string.find(cityLabel.Text, "1,5", 1, true) ~= nil,
			cityLabel and cityLabel.Text
		)
		check(
			"yeni turda yine araç alınabiliyor",
			(function()
				send("BuyBus", "dolmus")
				local after = serverProfile(player)
				return after ~= nil and #after.buses == 1
			end)()
		)
		local regrown = buildingStats(state and state.garageIndex or 0)
		check(
			"yeni turun garaj binası kulübe",
			regrown ~= nil and regrown.level == 1,
			regrown and `seviye {regrown.level}`
		)
		-- kayıt denemesi durak yükseltmesinin kayıtta kaldığını yine denetlesin: seviye yeni tura geri konur
		local resumed = serverProfile(player)
		if upgradedStop and resumed then
			resumed.stopLevels[upgradedStop] = 3
			runIn("server", "durak yükseltmesi geri kondu", function()
				PlayerData.changed.fire(player)
			end)
		end

		-- Başlangıç şehri seçimi: birden çok başlangıç şehri varken yeni oyuncu seçer (tek şehirde kart kendiliğinden geçer)
		table.insert(Cities.START, "paris")
		local chooseRemote = remotes:FindFirstChild("ChooseCity")
		local newcomer = Sim.addPlayer("YeniSehir", 1020, "en-us")
		Sim.advance(2)
		local fresh = serverProfile(newcomer)
		check(
			"yeni oyuncu başlangıç şehrini seçecek (garaj yok)",
			fresh ~= nil and fresh.pick == "start" and not PlayerData.isSettled(newcomer),
			fresh and fresh.pick
		)
		Sim.fireServerAs(newcomer, chooseRemote, "berlin")
		Sim.advance(1)
		check(
			"başlangıçta olmayan şehir seçilemez",
			fresh ~= nil and fresh.pick == "start" and fresh.cityId == Cities.DEFAULT
		)
		Sim.fireServerAs(newcomer, chooseRemote, "istanbul")
		Sim.advance(1)
		check(
			"başlangıç şehri seçildi ve yerleşti",
			fresh ~= nil and fresh.pick == "none" and fresh.cityId == "istanbul" and PlayerData.isSettled(newcomer)
		)
		Sim.removePlayer(newcomer)
		Sim.advance(2)
		local traveller = Sim.addPlayer("YeniParis", 1021, "tr-tr")
		Sim.advance(2)
		teleportsBefore = #Sim.teleports
		Sim.fireServerAs(traveller, chooseRemote, "paris")
		Sim.advance(2)
		teleport = Sim.teleports[#Sim.teleports]
		check(
			"Paris'i seçen Paris sunucusuna ışınlandı",
			#Sim.teleports == teleportsBefore + 1
				and teleport.players[1] == traveller
				and teleport.data.cityId == "paris"
				and teleport.code ~= nil,
			`{#Sim.teleports - teleportsBefore} ışınlanma`
		)
		check("ışınlanan oyuncu yerleşmedi", not PlayerData.isSettled(traveller))
		Sim.removePlayer(traveller)
		Sim.advance(2)
		table.remove(Cities.START)
	end
	check("rebirth ve yolculukta hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- oyuncu getiren oyuncu
-- "Arkadaşını davet et" hapı, davet ödülleri (ayrı DataStore sırası), grup bonusu ve rozetler (Util/Growth)
section("Davet, grup ve rozetler")
if remotes and Systems then
	local errorsBefore = #Sim.errors
	local PlayerData, Growth, State, Strings, Format, DailyReward, clientConfig, inviteModule
	runIn("server", "büyüme modülleri", function()
		PlayerData = Sim.require("server", Systems.PlayerData)
		State = Sim.require("server", Systems.State)
		Growth = Sim.require("server", Shared.Util.Growth)
		Strings = Sim.require("server", Shared.Strings)
		Format = Sim.require("server", Shared.Util.Format)
		DailyReward = Sim.require("server", Shared.Util.DailyReward)
	end)
	do
		local scripts = player:FindFirstChild("PlayerScripts")
		local module = scripts and scripts:FindFirstChild("InviteButton", true)
		runIn("client", "istemci ayarları", function()
			clientConfig = Sim.require("client", Shared.Config)
			inviteModule = if module then Sim.require("client", module) else nil
		end)
	end
	local PLAYERS = "DataStore:OtobusImparatoru_v1:global"
	local REFERRALS = "DataStore:OtobusImparatoru_referrals_v1:global"
	local function referrals()
		return Sim.stores[REFERRALS] or {}
	end
	local function notifiedSince(count, text)
		for index = count + 1, #inbox.Notify do
			if inbox.Notify[index][1] == text then
				return true
			end
		end
		return false
	end
	local function join(name, userId, data)
		Sim.joinData[userId] = data
		local who = Sim.addPlayer(name, userId, "tr-tr")
		Sim.advance(3)
		return who
	end
	local function leave(who, userId)
		Sim.removePlayer(who)
		Sim.advance(2)
		Sim.joinData[userId] = nil
	end
	local function moneyOf(who)
		local profile = serverProfile(who)
		return if profile then profile.money else -1
	end
	-- UI ağacını "UI|" satırlarıyla yazar (tools/render_sim.py'den bağımsız küçük arayüz resmi için)
	local function dumpGui(tag, root)
		if not root then
			return
		end
		local function hexOf(color)
			if typeof(color) ~= "Color3" and type(color) ~= "table" then
				return "-"
			end
			local function byte(value)
				return math.clamp(math.floor((value or 0) * 255 + 0.5), 0, 255)
			end
			return string.format("%02x%02x%02x", byte(color.R), byte(color.G), byte(color.B))
		end
		local nodes = { root }
		for _, node in root:GetDescendants() do
			table.insert(nodes, node)
		end
		for _, node in nodes do
			local class = node.ClassName
			if class == "Frame" or class == "TextLabel" or class == "TextButton" then
				local path = {}
				local walk = node
				while walk and walk ~= root do
					table.insert(path, 1, walk.Name)
					walk = walk.Parent
				end
				local size, position = node.Size, node.Position
				local isText = class ~= "Frame"
				local text = if isText then string.gsub(node.Text, "[|\n]", " ") else ""
				print(table.concat({
					"UI",
					tag,
					if #path > 0 then table.concat(path, "/") else ".",
					class,
					tostring(node.Visible ~= false),
					tostring(node.LayoutOrder or 0),
					`{size.X.Scale},{size.X.Offset},{size.Y.Scale},{size.Y.Offset}`,
					`{position.X.Scale},{position.X.Offset},{position.Y.Scale},{position.Y.Offset}`,
					hexOf(node.BackgroundColor3),
					tostring(node.BackgroundTransparency or 0),
					if isText then hexOf(node.TextColor3) else "-",
					if isText then tostring(node.TextSize) else "0",
					text,
				}, "|"))
			end
		end
	end

	check(
		"büyüme ayarları: davet açık, grup kapalı (0), beş rozetin numarası yazılı",
		Config.INVITE_ENABLED == true
			and Config.GROUP_ID == 0
			and REAL_BADGES.welcome > 0
			and REAL_BADGES.firstLine > 0
			and REAL_BADGES.millionaire > 0
			and REAL_BADGES.firstRebirth > 0
			and REAL_BADGES.worldTraveler > 0
	)

	-- 1) "Arkadaşını davet et" hapı: sol üstte, 44 px, Roblox'un davet penceresi
	local invite = guiNamed("DavetEt")
	local holder = guiNamed("ParaKarti")
	check(
		"davet hapı sol üstteki haplarda, 44 px dokunma hedefi",
		invite ~= nil and holder ~= nil and invite.Parent == holder and invite.Size.Y.Offset >= 44,
		invite and `{invite.Size.Y.Offset} px`
	)
	local inviteText = invite and invite:FindFirstChild("Yazi", true)
	check(
		"davet hapının yazısı oyuncunun dilinde",
		inviteText ~= nil and clientText ~= nil and inviteText.Text == clientText.Invite.button,
		inviteText and inviteText.Text
	)
	dumpGui("growth-hud", holder)
	Sim.canInvite = false
	local promptsBefore = #Sim.invitePrompts
	click(invite)
	Sim.advance(0.5)
	check(
		"davet gönderilemiyorsa bildirim çıkar, pencere açılmaz",
		#Sim.invitePrompts == promptsBefore and clientText ~= nil and toastShown(clientText.Invite.unavailable)
	)
	Sim.canInvite = true
	click(invite)
	Sim.advance(0.5)
	check(
		"davet hapı Roblox'un davet penceresini açtı",
		#Sim.invitePrompts == promptsBefore + 1 and Sim.invitePrompts[#Sim.invitePrompts] == player,
		`{#Sim.invitePrompts - promptsBefore} pencere`
	)
	Sim.canInvite = false
	if inviteModule and clientConfig then
		local built = nil
		runIn("client", "davet kapalıyken hap", function()
			clientConfig.INVITE_ENABLED = false
			built = inviteModule.new()
			clientConfig.INVITE_ENABLED = true
		end)
		check("davet kapalıyken (INVITE_ENABLED false) hap kurulmaz", built == nil)
	end

	-- 2) grup bonusu: GROUP_ID 0 iken kart gizli, sorgu yok; ayarlıyken yalnız üyeye +%5 (sunucu sorar)
	local state = lastState()
	local baseMultiplier = state and state.multiplier or 0
	local queries = Sim.groupQueries
	send("CheckGroup")
	Sim.advance(1)
	state = lastState()
	check(
		"grup kapalı: durumda grup yok, sorgu yapılmadı, çarpan değişmedi",
		state ~= nil
			and state.group ~= nil
			and state.group.id == 0
			and state.group.member == false
			and Sim.groupQueries == queries
			and state.multiplier == baseMultiplier,
		state and state.group and `id {state.group.id}, {Sim.groupQueries - queries} sorgu`
	)
	click(barButton("passes"))
	local groupCard = guiNamed("Grup")
	check("grup kapalıyken Mağaza'da grup kartı gizli", groupCard ~= nil and groupCard.Visible == false)
	local GROUP = 4242
	Config.GROUP_ID = GROUP
	local notifies = #inbox.Notify
	send("CheckGroup")
	Sim.advance(1)
	state = lastState()
	local serverTexts = Strings and Strings.tr
	check(
		"grup açık, oyuncu üye değil: bonus yok, bildirim",
		state ~= nil
			and state.group.id == GROUP
			and state.group.member == false
			and state.multiplier == baseMultiplier
			and Sim.groupQueries == queries + 1
			and serverTexts ~= nil
			and notifiedSince(notifies, serverTexts.GroupNotMember),
		state and `id {state.group.id}, üye {tostring(state.group.member)}, ×{state.multiplier}`
	)
	local joinButton = groupCard and groupCard:FindFirstChild("Katil")
	check(
		'grup açıkken kart görünür, "Katıl" düğmesi',
		groupCard ~= nil
			and groupCard.Visible == true
			and joinButton ~= nil
			and clientText ~= nil
			and joinButton.Text == clientText.Group.join
			and joinButton.Size.Y.Offset >= 44,
		joinButton and joinButton.Text
	)
	-- oyun içinde gruba katılır: "Katıl" Roblox penceresini açar, sonra sunucu yeniden sorar (bekleme süresinden sonra)
	Sim.groups[player.UserId] = { [GROUP] = true }
	Sim.advance(Config.GROUP_RECHECK_SECONDS)
	local promptsJoin = #Sim.groupPrompts
	notifies = #inbox.Notify
	click(joinButton)
	Sim.advance(1)
	state = lastState()
	local expected = baseMultiplier * (1 + Config.GROUP_BONUS)
	check(
		'"Katıl": grup penceresi açıldı, sunucu üyeliği gördü, çarpan ×1,05',
		#Sim.groupPrompts == promptsJoin + 1
			and Sim.groupPrompts[#Sim.groupPrompts] == GROUP
			and state ~= nil
			and state.group.member == true
			and math.abs(state.multiplier - expected) < 1e-9,
		state and `×{baseMultiplier} → ×{state.multiplier} (beklenen ×{expected})`
	)
	check(
		"grup bonusu bildirildi (TR)",
		serverTexts ~= nil and notifiedSince(notifies, Strings.fill(serverTexts.GroupBonusOn, { p = 5 }))
	)
	check(
		'grup kartı üyede "Üyesin ✓"',
		joinButton ~= nil and clientText ~= nil and joinButton.Text == clientText.Group.member
	)
	local company = guiNamed("Sirket")
	local companyLabel = company and company:FindFirstChildWhichIsA("TextLabel")
	local bonusText = clientText and clientText.fill(clientText.GroupBonus, { p = 5 })
	check(
		"şirket hapı grup bonusunu gösteriyor",
		companyLabel ~= nil and bonusText ~= nil and string.find(companyLabel.Text, bonusText, 1, true) ~= nil,
		companyLabel and companyLabel.Text
	)
	dumpGui("growth-group", groupCard)
	dumpGui("growth-hud-member", holder)
	-- istemci üyeliği zorlayamaz: art arda istekler hız sınırı ve bekleme yüzünden yeni sorgu yapmaz
	queries = Sim.groupQueries
	Sim.groups[player.UserId] = nil
	send("CheckGroup")
	send("CheckGroup")
	Sim.advance(1)
	state = lastState()
	check(
		"art arda CheckGroup: yeni sorgu yok (bekleme), üyelik sunucudaki gibi",
		Sim.groupQueries == queries and state ~= nil and state.group.member == true,
		`{Sim.groupQueries - queries} sorgu`
	)
	-- bekleme içindeki istek yok sayılmaz: bekleme bitince tek bir sorgu (art arda basışlar birleşir), sonuç bildirilir
	Sim.groups[player.UserId] = { [GROUP] = true }
	notifies = #inbox.Notify
	Sim.advance(Config.GROUP_RECHECK_SECONDS + 1)
	state = lastState()
	check(
		"bekleme içindeki CheckGroup bekleme bitince bir kez soruldu ve bildirildi",
		Sim.groupQueries == queries + 1
			and state ~= nil
			and state.group.member == true
			and serverTexts ~= nil
			and notifiedSince(notifies, Strings.fill(serverTexts.GroupBonusOn, { p = 5 })),
		`{Sim.groupQueries - queries} sorgu`
	)
	click(guiNamed("Kapat"))
	-- grup kapatılınca (GROUP_ID 0) bonus ve kart kalkar
	Config.GROUP_ID = 0
	runIn("server", "durum yenilendi", function()
		State.markDirty(player)
	end)
	Sim.advance(1)
	click(barButton("passes"))
	state = lastState()
	check(
		"GROUP_ID 0: bonus yok, kart gizli",
		state ~= nil
			and state.group.id == 0
			and state.group.member == false
			and state.multiplier == baseMultiplier
			and groupCard ~= nil
			and groupCard.Visible == false,
		state and `×{state.multiplier}`
	)
	click(guiNamed("Kapat"))
	Sim.groups[player.UserId] = nil

	-- 3) davet ödülleri
	local today = DailyReward and DailyReward.dayOf(Sim.env().os.time()) or 0 -- sunucunun duvar saati
	local inviterProfile = serverProfile(player)
	local each = if inviterProfile and Growth
		then Growth.inviterReward(Config, DailyReward.reference(inviterProfile.income, today))
		else -1
	local before = wallet(player)
	notifies = #inbox.Notify
	local invitee = join("Davetli", 2101, { ReferredByPlayerId = player.UserId })
	check(
		"davetle gelen yeni oyuncu hoş geldin hediyesi aldı",
		moneyOf(invitee) == Config.START_MONEY + Config.INVITE_WELCOME,
		tostring(moneyOf(invitee))
	)
	local reward = rewardSince(before, player)
	check(
		"aynı sunucudaki davet eden hemen ödül aldı (gelirine göre)",
		reward ~= nil and reward == each and each >= Config.INVITE_REWARD,
		`{reward} (beklenen {each})`
	)
	local friendText = serverTexts
		and Strings.fill(serverTexts.InviteFriendJoined, { name = "Davetli", amount = Format.money(each, "tr") })
	check("davet edene bildirim (TR)", friendText ~= nil and notifiedSince(notifies, friendText), friendText)
	local mark = referrals()["in_2101"]
	check(
		"davetli tek davet edene yazıldı (ayrı DataStore; profil sürümü değişmedi)",
		mark ~= nil
			and mark.by == player.UserId
			and serverProfile(invitee) ~= nil
			and serverProfile(invitee).version == 6,
		mark and tostring(mark.by)
	)
	leave(invitee, 2101)
	-- aynı davetli yeniden girer (kayıt artık var): ödül yok
	before = wallet(player)
	invitee = join("Davetli", 2101, { ReferredByPlayerId = player.UserId })
	check(
		"yeniden giren davetli yeniden ödül almaz",
		moneyOf(invitee) == Config.START_MONEY + Config.INVITE_WELCOME and rewardSince(before, player) == 0,
		`{moneyOf(invitee)}, davet eden +{rewardSince(before, player)}`
	)
	leave(invitee, 2101)
	-- kaydı silinse de (yeniden "yeni oyuncu") davetli ikinci kez sayılmaz
	local playerStore = Sim.stores[PLAYERS]
	if playerStore then
		playerStore["u_2101"] = nil
	end
	before = wallet(player)
	invitee = join("Davetli", 2101, { ReferredByPlayerId = player.UserId })
	check(
		"davetli ömründe bir kez sayılır (kaydı silinse de)",
		moneyOf(invitee) == Config.START_MONEY and rewardSince(before, player) == 0,
		`{moneyOf(invitee)}, davet eden +{rewardSince(before, player)}`
	)
	leave(invitee, 2101)
	-- kendini davet sayılmaz
	local selfInvited = join("Kendisi", 2102, { ReferredByPlayerId = 2102 })
	check(
		"kendini davet: ödül yok",
		moneyOf(selfInvited) == Config.START_MONEY and referrals()["in_2102"] == nil and referrals()["q_2102"] == nil
	)
	leave(selfInvited, 2102)
	-- ışınlanmayla gelen (şehir yolculuğu, dünya haritası) yeni kayıt bile olsa ödül almaz
	before = wallet(player)
	local teleported = join("Isinlanan", 2103, { ReferredByPlayerId = player.UserId, SourcePlaceId = 134999638558618 })
	check(
		"ışınlanmayla gelen davetli: ödül yok",
		moneyOf(teleported) == Config.START_MONEY and referrals()["in_2103"] == nil and rewardSince(before, player) == 0
	)
	leave(teleported, 2103)
	-- çevrimdışı davet eden: günde en çok INVITE_DAILY_CAP arkadaş sıraya yazılır, girince alır
	local OFFLINE = 1050
	for index = 1, Config.INVITE_DAILY_CAP + 1 do
		local friend = join(`Arkadas{index}`, 2110 + index, { ReferredByPlayerId = OFFLINE })
		check(
			`çevrimdışı davet edenin arkadaşı {index} hoş geldin hediyesi aldı`,
			moneyOf(friend) == Config.START_MONEY + Config.INVITE_WELCOME
		)
		leave(friend, 2110 + index)
	end
	local queue = referrals()["q_" .. OFFLINE]
	check(
		"günlük sınır: sırada en çok INVITE_DAILY_CAP arkadaş",
		queue ~= nil and #queue.items == Config.INVITE_DAILY_CAP and queue.today == Config.INVITE_DAILY_CAP,
		queue and `{#queue.items} bekleyen, bugün {queue.today}`
	)
	local offline = join("DavetEden", OFFLINE, {})
	check(
		"çevrimdışı davet eden girişte bekleyen ödüllerini aldı",
		moneyOf(offline) == Config.START_MONEY + Config.INVITE_DAILY_CAP * Config.INVITE_REWARD
			and #referrals()["q_" .. OFFLINE].items == 0,
		tostring(moneyOf(offline))
	)
	leave(offline, OFFLINE)
	offline = join("DavetEden", OFFLINE, {})
	check(
		"yeniden girişte ödül tekrar verilmez",
		moneyOf(offline) == Config.START_MONEY + Config.INVITE_DAILY_CAP * Config.INVITE_REWARD
	)
	leave(offline, OFFLINE)
	-- DataStore hataları: "in_" yazıldı ama yanıt kayboldu → yeniden denemede kendi kaydı tanınır (ödül kaybolmaz)
	local SHAKY = 1051
	Sim.updateFaults["in_2130"] = { "commit" }
	local shakyFriend = join("Arkadas30", 2130, { ReferredByPlayerId = SHAKY })
	Sim.advance(4)
	local shakyQueue = referrals()["q_" .. SHAKY]
	check(
		"yanıtı kaybolan davet yazması: davetli hediyesini aldı, davet eden sıraya yazıldı (bir kez)",
		moneyOf(shakyFriend) == Config.START_MONEY + Config.INVITE_WELCOME
			and shakyQueue ~= nil
			and #shakyQueue.items == 1
			and referrals()["in_2130"] ~= nil
			and referrals()["in_2130"].by == SHAKY,
		`{moneyOf(shakyFriend)}, sırada {shakyQueue and #shakyQueue.items}`
	)
	leave(shakyFriend, 2130)
	-- sıra okunup yazılamazsa (dönüşüm çalıştı, yazma ve yeniden denemeler başarısız) ödeme yok, sıra yerinde kalır
	Sim.updateFaults["q_" .. SHAKY] = { "after", "before", "before" }
	local shaky = join("DavetEden2", SHAKY, {})
	Sim.advance(8)
	check(
		"sıra boşaltılamadı: ödeme yok, bekleyen ödül sırada",
		moneyOf(shaky) == Config.START_MONEY and #referrals()["q_" .. SHAKY].items == 1,
		`{moneyOf(shaky)}, sırada {#referrals()["q_" .. SHAKY].items}`
	)
	leave(shaky, SHAKY)
	shaky = join("DavetEden2", SHAKY, {})
	check(
		"sonraki girişte bekleyen ödül bir kez alındı",
		moneyOf(shaky) == Config.START_MONEY + Config.INVITE_REWARD and #referrals()["q_" .. SHAKY].items == 0,
		tostring(moneyOf(shaky))
	)
	leave(shaky, SHAKY)
	Sim.updateFaults = {}

	-- 4) rozetler: numarası 0 iken hiç verilmez; numaralar yazılınca koşulu sağlananlar oturumda bir kez
	check("rozet numaraları 0 iken hiç rozet verilmedi", #Sim.badgeAwards == 0, `{#Sim.badgeAwards} rozet`)
	local IDS = { welcome = 9001, firstLine = 9002, millionaire = 9003, firstRebirth = 9004, worldTraveler = 9005 }
	Config.BADGES = table.freeze(table.clone(IDS))
	Sim.badgeFailures = 1 -- ilk deneme hata verir: yeniden denenir
	local profile = serverProfile(player)
	runIn("server", "rozet değerlendirmesi", function()
		PlayerData.changed.fire(player)
	end)
	Sim.advance(6)
	local function awardsOf(userId)
		local list = {}
		for _, award in Sim.badgeAwards do
			if award.userId == userId then
				list[award.badgeId] = (list[award.badgeId] or 0) + 1
			end
		end
		return list
	end
	local got = awardsOf(player.UserId)
	local rich = profile ~= nil and profile.totalEarned >= Config.MILLIONAIRE
	check(
		"rozetler: hoş geldin, ilk hat, ilk rebirth verildi (birer kez); dünya gezgini şehirde verilmez",
		got[IDS.welcome] == 1
			and got[IDS.firstLine] == 1
			and got[IDS.firstRebirth] == 1
			and got[IDS.worldTraveler] == nil
			and (got[IDS.millionaire] == 1) == rich,
		`hoş geldin {got[IDS.welcome]}, hat {got[IDS.firstLine]}, rebirth {got[IDS.firstRebirth]}, `
			.. `milyoner {got[IDS.millionaire]}`
	)
	check("rozet: geçici hatada yeniden denendi", Sim.badgeFailures == 0)
	local count = #Sim.badgeAwards
	if profile then
		profile.totalEarned = math.max(profile.totalEarned, Config.MILLIONAIRE)
	end
	runIn("server", "rozet değerlendirmesi 2", function()
		PlayerData.changed.fire(player)
	end)
	Sim.advance(4)
	got = awardsOf(player.UserId)
	check(
		"rozetler oturumda bir kez; milyoner eşiği aşılınca verildi",
		got[IDS.welcome] == 1
			and got[IDS.firstLine] == 1
			and got[IDS.millionaire] == 1
			and #Sim.badgeAwards == count + (if rich then 0 else 1),
		`{#Sim.badgeAwards - count} yeni`
	)
	-- zaten sahip olunan rozet yeniden verilmez
	Sim.badgesOwned[2120] = { [IDS.welcome] = true }
	local owner = join("Rozetli", 2120, {})
	Sim.advance(3)
	check("sahip olunan rozet yeniden verilmez", next(awardsOf(2120)) == nil)
	leave(owner, 2120)
	Config.BADGES = table.freeze({ welcome = 0, firstLine = 0, millionaire = 0, firstRebirth = 0, worldTraveler = 0 })

	check("davet, grup ve rozetlerde hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- kayıt ve yeniden giriş
section("Kayıt ve yeniden giriş")
do
	local errorsBefore = #Sim.errors
	local before = lastState()
	local savedProfile = serverProfile(player)
	local carriedBefore = if savedProfile then savedProfile.stats.passengers else -1
	local claimsBefore = if savedProfile then savedProfile.daily.claims else -1
	local garageBefore = if before then before.garageIndex else 0
	Sim.removePlayer(player)
	Sim.advance(5)
	local vacated = buildingStats(garageBefore)
	check(
		"çıkan oyuncunun garajı kulübeye döndü",
		vacated ~= nil
			and vacated.level == 1
			and vacated.label ~= nil
			and string.find(vacated.label.Text, "FREE", 1, true) ~= nil,
		vacated and `seviye {vacated.level}`
	)
	local saved = 0
	for _, data in Sim.stores do
		for _ in data do
			saved += 1
		end
	end
	check("çıkışta kayıt yazıldı", saved >= 1, `{saved} kayıt`)
	-- Terminalim kayıtta düz tablo (renk ve stil sayı, süsler anahtar listesi); sürüm 6 kalır: eski sunucular kaydı
	-- reddetmez, bilmedikleri alanı düşürür
	local savedData = nil
	for _, data in Sim.stores do
		local record = data["u_1001"]
		if record and type(record.data) == "table" then
			savedData = record.data
		end
	end
	local savedTerminal = savedData and savedData.terminal
	check(
		"kayıtta Terminalim: v6, düz tablo (renk, stil, süs anahtarları)",
		savedData ~= nil
			and savedData.version == 6
			and type(savedTerminal) == "table"
			and type(savedTerminal.color) == "number"
			and type(savedTerminal.style) == "number"
			and type(savedTerminal.decor) == "table"
			and #savedTerminal.decor >= 1
			and type(savedTerminal.decor[1]) == "string",
		savedData and `v{savedData.version} {type(savedTerminal)}`
	)
	inbox.State = {}
	local again = Sim.addPlayer("Deneme", 1001, "tr-tr")
	Sim.localPlayer = again
	Sim.advance(3)
	send("RequestSync")
	local state = lastState()
	check("yeniden girişte State geldi", state ~= nil)
	if state and before then
		check("para korundu", math.abs(state.money - before.money) < 1, `{before.money} → {state.money}`)
		check("hatlar korundu", #state.lines == #before.lines, `{#before.lines} → {#state.lines}`)
		check("araçlar korundu", #state.buses == #before.buses, `{#before.buses} → {#state.buses}`)
		check(
			"rehber bitmiş olarak kaldı",
			state.tutorial == "done" and state.tutorialStep == 0,
			`{state.tutorial} adım {state.tutorialStep}`
		)
		check("günlük ödül: yeniden girişte bugün alınmış", state.daily.claimable == false)
		check(
			"Terminalim korundu (renk, stil, süsler)",
			state.terminal ~= nil
				and before.terminal ~= nil
				and state.terminal.color == before.terminal.color
				and state.terminal.style == before.terminal.style
				and table.concat(state.terminal.decor, ",") == table.concat(before.terminal.decor, ",")
				and #state.terminal.decor > 0,
			state.terminal and `{state.terminal.color}/{state.terminal.style}/{table.concat(state.terminal.decor, ",")}`
		)
		check(
			"ses ayarları korundu (müzik kapalı, efektler açık)",
			state.settings ~= nil and state.settings.music == false and state.settings.sfx == true,
			state.settings and `müzik={tostring(state.settings.music)} efekt={tostring(state.settings.sfx)}`
		)
		local bus1 = goalOf(state, "bus1")
		check("alınan hedef ödülü kayıtta kaldı", bus1 ~= nil and bus1.status == "claimed", bus1 and bus1.status)
		check(
			"rebirth, açılan bölge ve şehir kayıtta kaldı",
			state.rebirth.count == before.rebirth.count
				and state.multiplier == before.multiplier
				and table.concat(state.rebirth.regions, ",") == table.concat(before.rebirth.regions, ",")
				and state.city.home == before.city.home
				and state.city.settled == true,
			`{state.rebirth.count} rebirth, ×{state.multiplier}, {state.city.home}`
		)
		local rebuilt = buildingStats(state.garageIndex)
		check(
			"yeniden girişte garaj binası kayıttaki seviyede",
			state.garageLevel == before.garageLevel and rebuilt ~= nil and rebuilt.level == state.garageLevel,
			`kayıt {state.garageLevel}, bina {rebuilt and rebuilt.level}`
		)
		if upgradedStop then
			check(
				"durak yükseltmesi kayıtta kaldı",
				state.stopLevels ~= nil and state.stopLevels[upgradedStop] == 3,
				state.stopLevels and tostring(state.stopLevels[upgradedStop])
			)
		end
		local againProfile = serverProfile(again)
		check(
			"yolcu sayacı ve günlük seri korundu",
			againProfile ~= nil
				and againProfile.stats.passengers >= carriedBefore
				and carriedBefore > 0
				and againProfile.daily.claims == claimsBefore,
			againProfile
				and `{carriedBefore} → {againProfile.stats.passengers} yolcu, seri {againProfile.daily.claims}`
		)
	end
	Sim.removePlayer(again)
	Sim.advance(2)

	-- ilk dakika rehberini atlamak: ödülsüz kapanır, kayda yazılır, yeniden girişte de kapalı kalır
	inbox.State = {}
	local fresh = Sim.addPlayer("Yeni", 1003, "en-us")
	Sim.localPlayer = fresh
	Sim.advance(3)
	send("RequestSync")
	state = lastState()
	check(
		"rehber: başka yeni oyuncu da 1. adımda",
		state ~= nil and state.tutorial == "active" and state.tutorialStep == 1,
		state and `{state.tutorial} adım {state.tutorialStep}`
	)
	send("SkipTutorial")
	state = lastState()
	check(
		"rehber atlandı",
		state ~= nil and state.tutorial == "skipped" and state.tutorialStep == 0,
		state and `{state.tutorial} adım {state.tutorialStep}`
	)
	check(
		"atlayana ödül verilmedi",
		state ~= nil and state.money == Config.START_MONEY,
		state and tostring(state.money)
	)
	Sim.removePlayer(fresh)
	Sim.advance(3)
	inbox.State = {}
	local back = Sim.addPlayer("Yeni", 1003, "en-us")
	Sim.localPlayer = back
	Sim.advance(3)
	send("RequestSync")
	state = lastState()
	check(
		"rehber atlaması kayıtta kaldı (yeniden giriş)",
		state ~= nil and state.tutorial == "skipped" and state.tutorialStep == 0,
		state and `{state.tutorial} adım {state.tutorialStep}`
	)
	Sim.removePlayer(back)
	Sim.advance(2)

	-- eski kayıt (v1, rehber alanı yok): otobüsü olan oyuncu rehberi bitirmiş sayılır, boş kayıt rehbere başlar
	-- oyuncu kayıtlarının deposu: ilk oyuncunun ("u_1001") kaydını tutan depo
	local legacyStore = nil
	for _, data in Sim.stores do
		if data["u_1001"] ~= nil then
			legacyStore = data
		end
	end
	check("kayıt deposu bulundu", legacyStore ~= nil)
	if legacyStore then
		legacyStore["u_1004"] = {
			data = {
				version = 1,
				money = 7000,
				totalEarned = 1200,
				garageLevel = 1,
				nextId = 2,
				buses = { { id = "b1", model = "dolmus" } },
				lines = {},
			},
		}
		legacyStore["u_1005"] = {
			data = { version = 1, money = 4000, totalEarned = 0, garageLevel = 1, nextId = 1, buses = {}, lines = {} },
		}
		local cases = {
			{ id = 1004, expected = "done", money = 7000 },
			{ id = 1005, expected = "active", money = 4000 },
		}
		for _, case in cases do
			local legacy = Sim.addPlayer("Eski" .. case.id, case.id, "tr-tr")
			Sim.advance(2)
			local profile = serverProfile(legacy)
			check(
				`eski kayıt (v1) yüklendi, rehber: {case.expected}`,
				profile ~= nil and profile.tutorial == case.expected and profile.money == case.money,
				profile and `{profile.tutorial}, para {profile.money}`
			)
			Sim.removePlayer(legacy)
			Sim.advance(2)
		end
		local record = legacyStore["u_1004"]
		check(
			"eski kayıt yeni sürümle yazıldı",
			record ~= nil and record.data.version >= 2 and record.data.tutorial == "done",
			record and `v{record.data.version} {tostring(record.data.tutorial)}`
		)

		-- v2 kaydı (günlük ödül, gelir sayacı, yolcu sayacı ve hedefler yok): varsayılanlarla yüklenir, hedefleri
		-- o anki duruma göre tamamlanır (ödül vermeden), güncel sürümle (v6) yazılır
		legacyStore["u_1006"] = {
			data = {
				version = 2,
				money = 9000,
				totalEarned = 50000,
				garageLevel = 2,
				nextId = 3,
				tutorial = "done",
				buses = { { id = "b1", model = "dolmus" }, { id = "b2", model = "dolmus" } },
				lines = {},
			},
		}
		local legacy = Sim.addPlayer("Eski1006", 1006, "tr-tr")
		Sim.advance(2)
		local profile = serverProfile(legacy)
		check(
			"eski kayıt (v2) varsayılanlarla yüklendi",
			profile ~= nil
				and profile.money == 9000
				and profile.daily.lastDay == 0
				and profile.daily.streak == 0
				and profile.income.today == 0
				and profile.stats.passengers == 0,
			profile and `para {profile.money}, yolcu {profile.stats.passengers}`
		)
		local goals = if profile then profile.goals else {}
		check(
			"eski kayıtta hedefler o anki duruma göre tamamlandı",
			goals.bus1 == "done" and goals.earn10k == "done" and goals.garage2 == "done" and goals.line1 == nil,
			`bus1={tostring(goals.bus1)} earn10k={tostring(goals.earn10k)} line1={tostring(goals.line1)}`
		)
		Sim.removePlayer(legacy)
		Sim.advance(2)
		record = legacyStore["u_1006"]
		check(
			"v2 kaydı v6 olarak yazıldı",
			record ~= nil
				and record.data.version == 6
				and type(record.data.daily) == "table"
				and type(record.data.stats) == "table"
				and record.data.goals.bus1 == "done"
				and type(record.data.settings) == "table",
			record and `v{record.data.version}`
		)

		-- v3 kaydı (ses ayarları yok): bütün sesler açık başlar, v6 olarak yazılır; v4 kaydındaki bozuk ayar alanı
		-- varsayılana döner (geçerli olan korunur)
		legacyStore["u_1007"] = {
			data = {
				version = 3,
				money = 6000,
				totalEarned = 100,
				garageLevel = 1,
				nextId = 1,
				tutorial = "done",
				buses = {},
				lines = {},
				daily = { lastDay = 0, streak = 0, claims = 0 },
				income = { day = 0, today = 0, previous = 0 },
				stats = { passengers = 0 },
				goals = {},
			},
		}
		legacyStore["u_1008"] = {
			data = {
				version = 4,
				money = 6000,
				totalEarned = 100,
				garageLevel = 1,
				nextId = 1,
				tutorial = "done",
				buses = {},
				lines = {},
				settings = { music = false, sfx = "bozuk" },
				-- sürüm artmadan önce v4 olarak yazılmış durak yükseltmesi: v5 ve v6 geçişlerinde korunmalı
				stopLevels = { [City.STOPS[1].id] = 2 },
				-- daha yeni bir sürümün eklediği hedef (bu sunucu bilmiyor): durumu kayıtta kalmalı
				goals = { bus1 = "claimed", gelecek_hedef = "claimed", ["bozuk kimlik!"] = "done" },
			},
		}
		local settingCases = {
			{ id = 1007, music = true, sfx = true, title = "eski kayıt (v3) ses ayarları açık yüklendi" },
			{
				id = 1008,
				music = false,
				sfx = true,
				title = "bozuk ses ayarı varsayılana döndü, geçerli olan korundu",
			},
		}
		for _, case in settingCases do
			local who = Sim.addPlayer("Eski" .. case.id, case.id, "tr-tr")
			Sim.advance(2)
			local loaded = serverProfile(who)
			local settings = loaded and loaded.settings
			check(
				case.title,
				settings ~= nil and settings.music == case.music and settings.sfx == case.sfx and loaded.money == 6000,
				settings and `müzik={tostring(settings.music)} efekt={tostring(settings.sfx)}`
			)
			Sim.removePlayer(who)
			Sim.advance(2)
		end
		record = legacyStore["u_1007"]
		check(
			"v3 kaydı v6 olarak yazıldı (ses ayarları kayıtta, durak yükseltmesi boş)",
			record ~= nil
				and record.data.version == 6
				and type(record.data.stopLevels) == "table"
				and next(record.data.stopLevels) == nil
				and type(record.data.settings) == "table"
				and record.data.settings.music == true
				and record.data.settings.sfx == true,
			record and `v{record.data.version}`
		)
		-- güncelleme sırasında eski sürümle açık kalan sunucu, bilmediği hedefin "claimed" durumunu silmez (yoksa yeni
		-- sunucuda aynı ödül ikinci kez alınırdı); bozuk kimlik düşer
		record = legacyStore["u_1008"]
		local savedGoals = if record and type(record.data.goals) == "table" then record.data.goals else {}
		check(
			"bilinmeyen hedefin durumu kayıtta korundu",
			savedGoals.gelecek_hedef == "claimed"
				and savedGoals.bus1 == "claimed"
				and savedGoals["bozuk kimlik!"] == nil,
			`gelecek_hedef={tostring(savedGoals.gelecek_hedef)} bus1={tostring(savedGoals.bus1)}`
		)
		-- v4 → v6: durak yükseltmesi (v5) korunur; çok şehir ve rebirth (v6): eski oyuncu İstanbul'daki ilerlemesiyle
		-- sürer, şimdiye dek kazandığı bu turun kazancı sayılır
		local v6 = if record then record.data else {}
		local savedLevels = if type(v6.stopLevels) == "table" then v6.stopLevels else {}
		check(
			"v4 kaydı v6'ya geçti: İstanbul, rebirth 0, tur kazancı = toplam kazanç, durak yükseltmesi korundu",
			v6.version == 6
				and v6.cityId == "istanbul"
				and v6.rebirths == 0
				and type(v6.regions) == "table"
				and #v6.regions == 0
				and v6.runEarned == 100
				and v6.pick == "none"
				and savedLevels[City.STOPS[1].id] == 2,
			`v{tostring(v6.version)} {tostring(v6.cityId)} rebirth={tostring(v6.rebirths)} tur={tostring(v6.runEarned)}`
				.. ` seviye={tostring(savedLevels[City.STOPS[1].id])}`
		)
		-- şu an yayında olan v5 kaydı (durak yükseltmeleri var, şehir alanları yok): v6'ya geçer, yükseltmeler kalır;
		-- şehirde olmayan durağın seviyesi düşer
		legacyStore["u_1010"] = {
			data = {
				version = 5,
				money = 8000,
				totalEarned = 250000,
				garageLevel = 3,
				nextId = 1,
				tutorial = "done",
				buses = {},
				lines = {},
				settings = { music = true, sfx = false },
				stopLevels = { [City.STOPS[1].id] = 3, [City.STOPS[2].id] = 1, olmayan_durak = 2 },
				goals = { bus1 = "claimed" },
			},
		}
		local live = Sim.addPlayer("Eski1010", 1010, "tr-tr")
		Sim.advance(2)
		local liveProfile = serverProfile(live)
		check(
			"yayındaki v5 kaydı yüklendi: durak yükseltmeleri ve garaj seviyesi korundu",
			liveProfile ~= nil
				and liveProfile.stopLevels[City.STOPS[1].id] == 3
				and liveProfile.stopLevels[City.STOPS[2].id] == 1
				and liveProfile.stopLevels.olmayan_durak == nil
				and liveProfile.garageLevel == 3
				and liveProfile.cityId == "istanbul"
				and liveProfile.runEarned == 250000,
			liveProfile
				and `seviye {tostring(liveProfile.stopLevels[City.STOPS[1].id])}, garaj {liveProfile.garageLevel}`
		)
		Sim.removePlayer(live)
		Sim.advance(2)
		record = legacyStore["u_1010"]
		local liveLevels = if record and type(record.data.stopLevels) == "table" then record.data.stopLevels else {}
		check(
			"v5 kaydı v6 olarak yazıldı, durak yükseltmeleri kayıtta",
			record ~= nil
				and record.data.version == 6
				and record.data.cityId == "istanbul"
				and record.data.pick == "none"
				and liveLevels[City.STOPS[1].id] == 3
				and liveLevels[City.STOPS[2].id] == 1,
			record and `v{record.data.version} seviye {tostring(liveLevels[City.STOPS[1].id])}`
		)
		local liveTerminal = if record then record.data.terminal else nil
		check(
			"Terminalim'siz eski kayıt varsayılanla yüklendi ve yazıldı (otomatik renk, Klasik, süs yok)",
			liveProfile ~= nil
				and liveProfile.terminal.color == 0
				and liveProfile.terminal.style == 1
				and #liveProfile.terminal.decor == 0
				and type(liveTerminal) == "table"
				and liveTerminal.color == 0
				and liveTerminal.style == 1,
			type(liveTerminal)
		)
		-- v6 kaydında bozuk Terminalim (elle bozulmuş ya da yeni bir sürümün eklediği): kayıt reddedilmez, sürüm 6
		-- kalır; geçersiz renk ve stil varsayılana döner, bilinmeyen ve tekrar eden süs düşer, bilinmeyen alan silinir
		legacyStore["u_1011"] = {
			data = {
				version = 6,
				money = 5000,
				totalEarned = 100,
				garageLevel = 1,
				nextId = 1,
				tutorial = "done",
				buses = {},
				lines = {},
				cityId = "istanbul",
				pick = "none",
				rebirths = 0,
				regions = {},
				runEarned = 100,
				terminal = { color = 99, style = "modern", decor = { "cesme", "havuz", "cesme", 7, "agaclar" }, x = 1 },
			},
		}
		local odd = Sim.addPlayer("Eski1011", 1011, "tr-tr")
		Sim.advance(2)
		local oddProfile = serverProfile(odd)
		check(
			"bozuk Terminalim düzeltildi: otomatik renk, Klasik, bilinen süsler katalog sırasıyla",
			oddProfile ~= nil
				and oddProfile.money == 5000
				and oddProfile.terminal.color == 0
				and oddProfile.terminal.style == 1
				and table.concat(oddProfile.terminal.decor, ",") == "agaclar,cesme",
			oddProfile and table.concat(oddProfile.terminal.decor, ",")
		)
		Sim.removePlayer(odd)
		Sim.advance(2)
		record = legacyStore["u_1011"]
		local oddSaved = if record then record.data.terminal else nil
		check(
			"düzeltilmiş Terminalim v6 olarak yazıldı",
			record ~= nil
				and record.data.version == 6
				and type(oddSaved) == "table"
				and oddSaved.color == 0
				and oddSaved.x == nil
				and table.concat(oddSaved.decor, ",") == "agaclar,cesme",
			record and `v{record.data.version}`
		)
		-- daha yeni sürümün kaydı (ör. v7) bu sunucuda yüklenmez ve üzerine yazılmaz: eski sunucu bilmediği alanları
		-- silemez (oyuncu atılır, kayıt olduğu gibi kalır)
		legacyStore["u_1009"] = {
			data = {
				version = 7,
				money = 7000,
				totalEarned = 100,
				garageLevel = 1,
				nextId = 1,
				tutorial = "done",
				buses = {},
				lines = {},
				gelecekAlan = { x = 1 },
			},
		}
		local future = Sim.addPlayer("Gelecek", 1009, "tr-tr")
		Sim.advance(2)
		local futureProfile = serverProfile(future)
		Sim.removePlayer(future)
		Sim.advance(2)
		record = legacyStore["u_1009"]
		check(
			"daha yeni sürümün kaydı yüklenmedi, olduğu gibi kaldı, kilit bırakıldı",
			futureProfile == nil
				and Sim.kicked[future] ~= nil
				and record ~= nil
				and record.lock == nil
				and record.data.version == 7
				and type(record.data.gelecekAlan) == "table",
			record and `v{record.data.version} profil={tostring(futureProfile ~= nil)}`
		)
	end

	Sim.close()
	check("kayıt ve kapanışta hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
end

-- ---------------------------------------------------------------- döküm
section("Dünya dökümü")
local stats = Dump.parts(Sim, workspace, print)
local terrainCounts = Dump.terrain(Sim, print)
Dump.city(City, print)
print(`  {stats.parts} parça, {stats.lights} ışık, {stats.labels} yazı`)
local groupNames = {}
for name in stats.groups do
	table.insert(groupNames, name)
end
table.sort(groupNames)
for _, name in groupNames do
	print(`    {name}: {stats.groups[name]}`)
end
print(
	string.format(
		"  sınırlar: X %.0f…%.0f, Y %.1f…%.1f, Z %.0f…%.0f",
		stats.minX,
		stats.maxX,
		stats.minY,
		stats.maxY,
		stats.minZ,
		stats.maxZ
	)
)
local terrainCalls = {}
for name, count in Sim.terrain.calls do
	table.insert(terrainCalls, `{name}×{count}`)
end
table.sort(terrainCalls)
print(`  arazi çağrıları: {table.concat(terrainCalls, ", ")}`)
local filled = 0
for id, count in terrainCounts do
	if id ~= 0 then
		filled += count
		print(`    {Sim.terrain.names[id]}: {count} hücre`)
	end
end

check("dünyada parça var", stats.parts > 1000, `{stats.parts} parça`)
local cityParts = 0
for name, count in stats.groups do
	if name == "City" or string.sub(name, 1, 5) == "City/" then
		cityParts += count
	end
end
check("şehrin parçası 56.000'in altında", cityParts <= 56000, `{cityParts} parça (bütün dünyada {stats.parts})`)
-- en kötü durum: bütün garajlar en üst seviyede (her bina en büyük hâlinde)
local grownParts = 0
for _, depot in City.DEPOTS do
	local building = buildingStats(depot.index)
	if building then
		grownParts += math.max(topBuildingParts - building.parts, 0)
	end
end
check(
	"bütün garajlar en üst seviyedeyken şehrin parçası 57.000'in altında",
	topBuildingParts > 0 and cityParts + grownParts <= 57000,
	`{cityParts + grownParts} parça ({#City.DEPOTS} garaj, en üst binada {topBuildingParts} parça)`
)
check("bütün parçalar sabit (Anchored)", stats.unanchored == 0, table.concat(stats.unanchoredNames, ", "))
check(
	"düz harita zemini kuruldu (kara, yeşil, deniz)",
	(stats.groups["City/Ground"] or 0) > 1500 and (stats.groups["City/Sea"] or 0) > 10,
	`zemin {stats.groups["City/Ground"] or 0}, deniz {stats.groups["City/Sea"] or 0}`
)
check("Roblox arazisi boş (düz harita)", filled == 0, `{filled} hücre dolu`)
-- Kenar halkası (yalnız istemcide, harita dışı): sunucunun kenar profilinden kuruldu, süs, harita dışında, bütçede
local ringGround = stats.groups["ClientOutskirts/Ground"] or 0
local ringRoads = stats.groups["ClientOutskirts/Roads"] or 0
local ringBlocks = stats.groups["ClientOutskirts/Blocks"] or 0
local ringTotal = ringGround + ringRoads + ringBlocks
local cityFolder = workspace:FindFirstChild("City")
check(
	"kenar profili şehir klasöründe",
	cityFolder ~= nil and type(cityFolder:GetAttribute("Outskirts")) == "string",
	if cityFolder then tostring(cityFolder:GetAttribute("Outskirts")):sub(1, 40) else "şehir yok"
)
check(
	"kenar halkası kuruldu (zemin, yol, blok)",
	ringGround > 100 and ringRoads > 30 and ringBlocks > 100,
	`zemin {ringGround}, yol {ringRoads}, blok {ringBlocks}`
)
check("kenar halkası bütçesi (≤ 2.500)", ringTotal <= 2500, `{ringTotal} parça`)
local ringFolder = workspace:FindFirstChild("ClientOutskirts")
local ringActive, ringInside = 0, 0
if ringFolder then
	for _, part in ringFolder:GetDescendants() do
		if Sim.isA(part.ClassName, "BasePart") then
			if part.CanCollide or part.CanQuery or part.CanTouch or part.CastShadow or not part.Anchored then
				ringActive += 1
			end
			local cf = part.CFrame
			local depth = math.min(cf.X - City.MIN_X, City.MAX_X - cf.X, cf.Z - City.MIN_Z, City.MAX_Z - cf.Z)
			if depth > 8 then
				ringInside += 1
			end
		end
	end
end
check(
	"kenar halkası süs (çarpışma, sorgu, dokunma, gölge yok)",
	ringFolder ~= nil and ringActive == 0,
	`{ringActive} parça`
)
check("kenar halkası harita dışında", ringFolder ~= nil and ringInside == 0, `{ringInside} parça içeride`)
-- Sınırda renk dikişi yok: halkanın sınıra yakın blokları (≤ 150 stud dışarıda) şehrin kenar yapıları (≤ 150 stud
-- içeride) gibi hafif renkli (Style.buildingTint): ortalama HSV doygunluğu en az %60'ı kadar, en canlısı yapılardan
-- soluk
do
	local function saturation(color)
		local high, low = math.max(color.R, color.G, color.B), math.min(color.R, color.G, color.B)
		return if high > 0 then (high - low) / high else 0
	end
	local function depthOf(position)
		local x, z = position.X, position.Z
		return math.min(x - City.MIN_X, City.MAX_X - x, z - City.MIN_Z, City.MAX_Z - z)
	end
	local edgeSum, edgeCount, edgeMax, ringSum, ringCount, ringMax = 0, 0, 0, 0, 0, 0
	local buildingsFolder = cityFolder and cityFolder:FindFirstChild("Buildings")
	for _, part in (if buildingsFolder then buildingsFolder:GetDescendants() else {}) do
		if Sim.isA(part.ClassName, "BasePart") then
			local depth = depthOf(part.Position)
			if depth >= 0 and depth <= 150 then
				local value = saturation(part.Color)
				edgeSum, edgeCount, edgeMax = edgeSum + value, edgeCount + 1, math.max(edgeMax, value)
			end
		end
	end
	local blocksFolder = ringFolder and ringFolder:FindFirstChild("Blocks")
	for _, part in (if blocksFolder then blocksFolder:GetDescendants() else {}) do
		if Sim.isA(part.ClassName, "BasePart") and -depthOf(part.Position) <= 150 then
			local value = saturation(part.Color)
			ringSum, ringCount, ringMax = ringSum + value, ringCount + 1, math.max(ringMax, value)
		end
	end
	local edgeMean = if edgeCount > 0 then edgeSum / edgeCount else 0
	local ringMean = if ringCount > 0 then ringSum / ringCount else 0
	local seamNote = string.format("yapılar %.3f (en çok %.3f, %d parça), ", edgeMean, edgeMax, edgeCount)
		.. string.format("halka %.3f (en çok %.3f, %d blok)", ringMean, ringMax, ringCount)
	check(
		"kenar halkasının blokları sınırdaki yapılar gibi hafif renkli (renk dikişi yok)",
		edgeCount > 20 and ringCount > 20 and ringMean >= edgeMean * 0.6 and ringMax <= edgeMax,
		seamNote
	)
end
check(
	"parçalar harita sınırında",
	stats.minX >= City.MIN_X - 400
		and stats.maxX <= City.MAX_X + 400
		and stats.minZ >= City.MIN_Z - 400
		and stats.maxZ <= City.MAX_Z + 400
)
local budgets = {
	["City/Roads"] = 28000,
	["City/Bridges"] = 500,
	["City/Buildings"] = 19000,
	["City/Trees"] = 3000,
	["City/Ground"] = 14000,
}
for name, limit in budgets do
	local count = stats.groups[name] or 0
	check(`{name} bütçesi (≤ {limit})`, count <= limit, `{count} parça`)
end

-- ---------------------------------------------------------------- özet
section("Özet")
print(`  uzak olay sayıları:`)
local remoteNames = {}
for name in Sim.remoteCounts do
	table.insert(remoteNames, name)
end
table.sort(remoteNames)
for _, name in remoteNames do
	print(`    {name}: {Sim.remoteCounts[name]}`)
end
print(`  uyarı: {#Sim.warnings}, hata: {#Sim.errors}, süre: {string.format("%.1f", os.clock() - startedAt)} sn`)
print(`{passed} denetim geçti, {failed} düştü`)
for _, text in failures do
	print("  ✗ " .. text)
end
-- Son satır sonucu söyler (CI bu satıra bakar). Hata fırlatılmaz: luau CLI hatayla çıkarken çıktının sonunu yutabiliyor.
print(if failed > 0 or #Sim.errors > 0 then "SONUÇ: BAŞARISIZ" else "SONUÇ: BAŞARILI")
