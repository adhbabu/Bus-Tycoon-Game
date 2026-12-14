--!nocheck
-- Dünya haritası sunucusu açılış denemesi (tests/sim/boot.luau "world" durumu): oyunun sunucu kodunu sahte Roblox
-- üstünde dünya sunucusu (kind "world") olarak çalıştırır. Beş bölge (RegionData) üst üste kurulur; şehirler durak.
-- Denetimler: açılış hatasız; CityId "world" ve istemciye yalnız bölge özetleri (RegionMeta) gider; dünya çizimi
-- (deniz, kara, sınırlar, otoyollar, şehirler, 16 garaj) parça bütçesinde; açık dünya sunucuları listesinde nabız;
-- Avrupa'yı açmış oyuncu yerleşir (garajı Avrupa'da), şehir otobüsü alamaz, koç alır, Paris–Berlin hattını açar ve
-- seferden kazanır; kilitli bölgenin şehrine hat açılamaz; rebirth'te bölge seçer (ChooseRegion), sonra dünya
-- haritasını seçip burada sürer; çıkışta v6 kayıt (şehir "world", bölgeler) yazılır.
-- İstemci de açılır (oyuncu oyunun sahibi): şehir hapı "Dünya Haritası · ×1,5", yol lejantı, kilitli bölgelerin soluk
-- karası ve kilit tabelası, şehir yazılarının uzaklık bantları, şehir kartı (nüfus, bölge, kilit), kilitli şehre hat
-- seçici, yönetici paneli (rebirth, bölgeler, dünya, şehir listesi), rebirth paneli; rebirth'ten sonra bölge seçim kartı
-- (satırlar, küçük haritalar, iki adımlı onay) → yer seçim kartı (öbekler, dünya haritası) → dünya sunucusunda sürer;
-- iki kart da telefon boylarında (844×390, 390×844) denenir.
-- Parça dökümü "W" önekli satırlarla basılır (resim: tools/render_sim.py; CI sim-regions.txt.gz).

local Sim = require("./Roblox")
local Dump = require("./Dump")
local tree = require("./gen/tree")

local PART_BUDGET = 45000 -- dünya haritasının parça sınırı (şehrin 56 000'inin altında)
local OWNER = 12013472490 -- Util/Admin.OWNER_IDS: yönetici paneli bu oyuncuda kurulur

return function()
	Sim.setMainThread(coroutine.running())

	local passed, failed = 0, 0
	local failures = {}
	local function check(title, condition, detail)
		if condition then
			passed += 1
			print("  ✓ " .. title)
		else
			failed += 1
			local text = title .. (if detail then " — " .. tostring(detail) else "")
			table.insert(failures, text)
			print("  ✗ " .. text)
		end
		return condition
	end
	local function runIn(realm, title, fn, maxFrames)
		local before = #Sim.errors
		local co = Sim.run(realm, fn)
		local done = Sim.settle({ { co = co } }, maxFrames or 3000)
		Sim.flush()
		local ok = done and #Sim.errors == before
		if not ok then
			check(title, false, if not done then "bitmedi (bekliyor)" else Sim.errors[#Sim.errors]:match("^[^\n]*"))
		end
		return ok
	end
	local function finish()
		print("")
		print(`uyarı: {#Sim.warnings}, hata: {#Sim.errors}`)
		print(`{passed} denetim geçti, {failed} düştü`)
		for _, text in failures do
			print("  ✗ " .. text)
		end
		print(if failed > 0 or #Sim.errors > 0 then "SONUÇ: BAŞARISIZ" else "SONUÇ: BAŞARILI")
	end

	local startedAt = os.clock()
	print("")
	print("== Dünya haritası sunucusu: world (record)")
	Sim.build(tree)
	local game = Sim.game
	local workspace = game:GetService("Workspace")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage:FindFirstChild("Shared")
	local serverRoot = game:GetService("ServerScriptService"):FindFirstChild("Server")

	-- Ayrılmış dünya sunucusu: kaydı sunucuyu ayıran yazmıştır (tür "world")
	local privateId = "sim-ps-world"
	local code = "sim-code-world"
	game.PrivateServerId = privateId
	local servers = {}
	Sim.stores["DataStore:OtobusImparatoru_servers:global"] = servers
	servers["ps_" .. privateId] = { city = "world", code = code, time = os.time(), kind = "world" }

	-- Avrupa'yı açmış oyuncu (v6 kaydı): 1 rebirth, şehri dünya haritası
	local profiles = {}
	Sim.stores["DataStore:OtobusImparatoru_v1:global"] = profiles
	local VISITOR = OWNER
	profiles["u_" .. VISITOR] = {
		data = {
			version = 6,
			money = 200000,
			totalEarned = 1500000,
			garageLevel = 3,
			stopLevels = {},
			nextId = 1,
			tutorial = "done",
			buses = { { id = "o9", model = "dolmus" } },
			lines = {},
			cityId = "world",
			rebirths = 1,
			regions = { "europe" },
			runEarned = 0,
			pick = "none",
		},
	}

	local bootStart = os.clock()
	local threads = Sim.startServer()
	local bootDone, bootFrames = Sim.settle(threads, 30000)
	Sim.advance(2)
	print(string.format("  açılış: %d kare, %.1f gerçek sn", bootFrames, os.clock() - bootStart))
	check("sunucu açılışı tamamlandı", bootDone)
	check("sunucu açılışında hata yok", #Sim.errors == 0, Sim.errors[1])
	check(
		"sunucunun yeri: world",
		ReplicatedStorage:GetAttribute("CityId") == "world",
		tostring(ReplicatedStorage:GetAttribute("CityId"))
	)

	local Cities, City, CityBoot, PlayerData, Config, Garages, Progress
	runIn("server", "dünya modülleri", function()
		Cities = Sim.require("server", Shared.Cities)
		City = Sim.require("server", Shared.City)
		CityBoot = Sim.require("server", serverRoot.Lib.CityBoot)
		PlayerData = Sim.require("server", serverRoot.Systems.PlayerData)
		Config = Sim.require("server", Shared.Config)
		Garages = Sim.require("server", serverRoot.Systems.Garages)
		Progress = Sim.require("server", serverRoot.Systems.Progress)
	end)
	if not City or not CityBoot or not PlayerData then
		finish()
		return
	end
	local info = CityBoot.info()
	check(
		"dünya kayıttan öğrenildi (ayrılmış sunucu)",
		City.ID == "world" and City.IS_WORLD and info.source == "record" and info.reserved == true,
		`{info.id} {info.source}`
	)

	-- İstemciye yalnız bölge özetleri gider (şehir özeti ya da yol ağı parçaları değil)
	local regionMeta = ReplicatedStorage:FindFirstChild(Cities.REGION_META_NAME)
	local metaCount = if regionMeta then #regionMeta:GetChildren() else 0
	local leaked = 0
	for _, item in ReplicatedStorage:GetDescendants() do
		local name = item.Name
		if name == Cities.META_NAME or string.match(name, "^Graph%d") or string.match(name, "^Land%d") then
			leaked += 1
		end
	end
	check(
		"istemciye beş bölge özeti gidiyor",
		metaCount == 5 and leaked == 0,
		`{metaCount} özet, {leaked} başka veri`
	)
	local clientCity
	runIn("client", "istemcide dünya modülü", function()
		clientCity = Sim.require("client", Shared.City)
	end)
	check(
		"istemci aynı dünyayı okuyor",
		clientCity ~= nil and clientCity.IS_WORLD and #clientCity.STOPS == #City.STOPS and #City.STOPS > 150,
		`{#City.STOPS} şehir`
	)

	-- Dünya çizimi: katmanlar, şehir modelleri, garajlar; parça bütçesi
	local cityFolder = workspace:FindFirstChild("City")
	local map = cityFolder and cityFolder:FindFirstChild("WorldMap")
	check("workspace.City.WorldMap var", map ~= nil)
	if map then
		for _, layer in { "Sea", "Coast", "Land", "Borders", "Roads" } do
			local folder = map:FindFirstChild(layer)
			local count = if folder then #folder:GetChildren() else 0
			print(`  {layer}: {count} parça`)
			check(`{layer} katmanı kuruldu`, count > 0)
		end
	end

	-- Dünya haritasının ışığı (Style.worldLight; şehirde Style.light) ve boyası (Style.world)
	local Lighting = game:GetService("Lighting")
	local ServerStyle, WorldPaint
	runIn("server", "Style ve WorldPaint", function()
		ServerStyle = Sim.require("server", Shared.Style)
		WorldPaint = Sim.require("server", Shared.Util.WorldPaint)
	end)
	if ServerStyle and WorldPaint and map then
		local light = ServerStyle.worldLight
		local function linear(value)
			return if value <= 0.04045 then value / 12.92 else ((value + 0.055) / 1.055) ^ 2.4
		end
		-- yukarı bakan yüze düşen ışık: ortam (doğrusal) + π · Brightness · sin(güneş ~63,6°)
		local level = linear(Lighting.OutdoorAmbient.G) + math.pi * Lighting.Brightness * 0.895
		check(
			"dünya haritasının ışığı Style.worldLight (L ≈ 1,3; gölgeler yumuşak)",
			Lighting.Brightness == light.brightness
				and Lighting.OutdoorAmbient == light.outdoorAmbient
				and Lighting.Ambient == light.ambient
				and Lighting.ClockTime == light.clockTime
				and Lighting.ExposureCompensation == 0
				and level > 1.15
				and level < 1.45,
			string.format("L %.2f, parlaklık %s", level, tostring(Lighting.Brightness))
		)
		local land = map:FindFirstChild("Land")
		local used, foreign, wedges, tagged, badTag = {}, 0, 0, 0, 0
		for _, part in (land and land:GetChildren() or {}) do
			for index, color in ServerStyle.world.tints do
				if part.Color == color then
					used[index] = true
				end
			end
			if part.Color == ServerStyle.world.foreign then
				foreign += 1
			end
			if part.ClassName == "WedgePart" then
				wedges += 1
			end
		end
		for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
			tagged += 1
			local region = part:GetAttribute("Region")
			if type(region) ~= "string" or region == "" or part:GetAttribute("BaseColor") ~= part.Color then
				badTag += 1
			end
		end
		local tintCount = 0
		for _ in used do
			tintCount += 1
		end
		print(
			`  kara: {tintCount} ülke tonu, {foreign} yabancı kara, {wedges} kıyı üçgeni, {tagged} bölge boyalı parça`
		)
		check(
			"kara ülke ülke tonlu, yabancı kara gri bej, kıyı üçgenli",
			tintCount == #ServerStyle.world.tints and foreign > 100 and wedges > 1000
		)
		check("bölgeye ait parçalar RegionTint (Region, BaseColor)", tagged > 3000 and badTag == 0, `{badTag} bozuk`)
		-- kıyı: sığlık bandının dış kenarı ve karanın kıyısı dik üçgenlerle düz çizgiye tamamlanır, köşegen boğazda 45°
		-- dönük kare; hepsi kendi katmanının yüksekliğinde, yatay
		local function flatTop(part)
			local wedge = part.ClassName == "WedgePart"
			local thick = if wedge then part.Size.X else part.Size.Y
			local axis = if wedge then part.CFrame.RightVector else part.CFrame.UpVector
			return part.CFrame.Y + thick / 2, thick, math.abs(math.abs(axis.Y) - 1) < 1e-6
		end
		local coast = map:FindFirstChild("Coast")
		local edgeWedges, edgeSquares, edgeBad = 0, 0, 0
		for _, part in (coast and coast:GetChildren() or {}) do
			if part.Name == "ShallowEdge" then
				local top, thick, flat = flatTop(part)
				if part.ClassName == "WedgePart" then
					edgeWedges += 1
				else
					edgeSquares += 1
				end
				local color = part.Color == ServerStyle.world.shallow
				if math.abs(top + 0.3) > 1e-3 or thick > 0.2 + 1e-6 or not flat or not color then
					edgeBad += 1
				end
			end
		end
		print(`  sığlık kenarı: {edgeWedges} üçgen, {edgeSquares} köşegen kare`)
		check(
			"sığlık bandının kenarı düz (dik üçgenler, bandın yüksekliğinde)",
			edgeWedges > 500 and edgeBad == 0,
			`{edgeBad}`
		)
		local coastWedges, coastSquares, coastBad = 0, 0, 0
		for _, part in (land and land:GetChildren() or {}) do
			if part.Name == "Coast" then
				local top, thick, flat = flatTop(part)
				if part.ClassName == "WedgePart" then
					coastWedges += 1
				else
					coastSquares += 1
				end
				if math.abs(top) > 1e-3 or math.abs(thick - 1) > 1e-6 or not flat then
					coastBad += 1
				end
			end
		end
		print(`  kara kıyısı: {coastWedges} üçgen, {coastSquares} köşegen kare`)
		check(
			"kara kıyısı dik üçgenlerle düz, köşegen boğazlar köprülü (karanın yüksekliğinde)",
			coastWedges > 1000 and coastSquares > 100 and coastBad == 0,
			`{coastBad}`
		)
		-- kilitli bölgede bütün harita soluklaşsın: yollar, feribotlar (Dim = Style.ROAD_DIM, karadan az), sınırlar ve
		-- bölge kenarları (tam) da bölgesiyle etiketli
		local lineCount, lineBad = 0, 0
		local DIMMED = { Motorway = true, Major = true, Ferry = true }
		for _, layer in { "Roads", "Borders" } do
			local folder = map:FindFirstChild(layer)
			for _, part in (folder and folder:GetChildren() or {}) do
				lineCount += 1
				local region = part:GetAttribute("Region")
				local dim = part:GetAttribute("Dim")
				local wanted = if DIMMED[part.Name] then ServerStyle.ROAD_DIM else nil
				if
					not part:HasTag("RegionTint")
					or type(region) ~= "string"
					or region == ""
					or part:GetAttribute("BaseColor") ~= part.Color
					or dim ~= wanted
				then
					lineBad += 1
				end
			end
		end
		check(
			"yollar, feribotlar ve sınırlar bölgesiyle etiketli (yollar az soluklaşır)",
			lineCount > 1000 and lineBad == 0,
			`{lineBad} / {lineCount}`
		)
		local function topOf(part)
			return part.CFrame.Y + part.Size.Y / 2
		end
		local layersOk, layersDetail = true, ""
		local expected = {
			Shallow = -0.3,
			Border = 0.12,
			RegionEdge = 0.13,
			Major = 0.28,
			Motorway = 0.3,
			Ferry = -0.15,
		}
		for _, folder in map:GetChildren() do
			for _, part in folder:GetChildren() do
				local top = expected[part.Name]
				if top and math.abs(topOf(part) - top) > 1e-3 then
					layersOk = false
					layersDetail = `{part.Name} {topOf(part)}`
				end
				if top and part.Size.Y > 0.2 then
					layersOk = false
					layersDetail = `{part.Name} kalınlık {part.Size.Y}`
				end
			end
		end
		check("katmanların yüksekliği sözleşmedeki gibi (ince levhalar)", layersOk, layersDetail)
		local roads = map:FindFirstChild("Roads")
		local motorway, major, ferry = 0, 0, 0
		for _, part in (roads and roads:GetChildren() or {}) do
			if part.Name == "Motorway" and part.Color == ServerStyle.world.motorway then
				motorway += 1
			elseif part.Name == "Major" and part.Color == ServerStyle.world.major then
				major += 1
			elseif part.Name == "Ferry" and part.Color == ServerStyle.world.ferry then
				ferry += 1
			end
		end
		print(`  yollar: {motorway} otoyol, {major} ana yol, {ferry} feribot parçası`)
		check("yollar: otoyol, ana yol, kesik feribot", motorway > 1000 and major > 1000 and ferry > 100)

		-- Harita yazıları: yerleri sunucuda (City "MapLabels"), ülke ve deniz adları
		local encoded = cityFolder and cityFolder:GetAttribute(WorldPaint.ATTRIBUTE)
		local labels = if type(encoded) == "string" then WorldPaint.decode(encoded) else {}
		local countryLabels, seaLabels = 0, 0
		for _, label in labels do
			if label.kind == "country" then
				countryLabels += 1
			else
				seaLabels += 1
			end
		end
		print(`  harita yazıları: {countryLabels} ülke, {seaLabels} deniz`)
		check("harita yazılarının yeri hesaplandı (ülkeler, denizler)", countryLabels >= 30 and seaLabels >= 12)
	end
	local stops = cityFolder and cityFolder:FindFirstChild("Stops")
	local missing = 0
	for _, stop in City.STOPS do
		if not (stops and stops:FindFirstChild(stop.id)) then
			missing += 1
		end
	end
	check(`{#City.STOPS} şehrin modeli var`, missing == 0, `{missing} eksik`)
	local depots = cityFolder and cityFolder:FindFirstChild("Depots")
	local depotCount = 0
	for index = 1, #City.DEPOTS do
		if depots and depots:FindFirstChild("Depot" .. index) then
			depotCount += 1
		end
	end
	check("16 garaj kuruldu", #City.DEPOTS == 16 and depotCount == 16, `{depotCount}`)
	-- dünya sunucusunun oyuncu sınırı: Avrupa'daki garaj sayısı (fazlası kilitli bölgede garaj alırdı)
	local firstRegionDepots = 0
	for _, depot in City.DEPOTS do
		if depot.region == Cities.FIRST_REGION then
			firstRegionDepots += 1
		end
	end
	local Travel
	runIn("server", "Travel", function()
		Travel = Sim.require("server", serverRoot.Systems.Travel)
	end)
	check(
		"dünya sunucusu sınırı = Avrupa garajları",
		Travel ~= nil and Travel.WORLD_MAX == firstRegionDepots and firstRegionDepots == 8,
		`{Travel and Travel.WORLD_MAX} / {firstRegionDepots}`
	)
	local function emit(line)
		print("W" .. line)
	end
	local stats = Dump.parts(Sim, workspace, emit)
	Dump.city(City, emit)
	local worldParts = 0
	for group, count in stats.groups do
		if group == "City" or string.sub(group, 1, 5) == "City/" then
			worldParts += count
		end
	end
	print(`  dünyanın parçası: {worldParts} (bütün dünyada {stats.parts})`)
	check(
		`dünyanın parçası {PART_BUDGET}'in altında`,
		worldParts > 3000 and worldParts <= PART_BUDGET,
		`{worldParts}`
	)
	check("bütün parçalar sabit (Anchored)", stats.unanchored == 0)
	check(
		"parçalar ±25 000 stud içinde",
		stats.minX >= -25000 and stats.maxX <= 25000 and stats.minZ >= -25000 and stats.maxZ <= 25000,
		`{stats.minX}..{stats.maxX}, {stats.minZ}..{stats.maxZ}`
	)

	-- Açık dünya sunucuları listesinde nabız
	local open = Sim.memory["OtobusImparatoru_open_world"]
	local entry = open and open[privateId]
	check(
		"açık dünya sunucuları listesinde nabız var (en çok 8 oyuncu)",
		entry ~= nil and entry.value.code == code and entry.value.max == 8,
		entry and `{entry.value.players}/{entry.value.max}`
	)

	-- Oyuncu yerleşir; garajı açtığı bölgede (Avrupa)
	local errorsBefore = #Sim.errors
	local visitor = Sim.addPlayer("Gezgin", VISITOR, "tr-tr")
	Sim.advance(3)
	check(
		"oyuncu dünyada yerleşti",
		PlayerData.isSettled(visitor) and Sim.kicked[visitor] == nil,
		Sim.kicked[visitor]
	)
	local garageIndex = if Garages then Garages.indexOf(visitor) else nil
	local garage = garageIndex and City.depot(garageIndex)
	check("garajı Avrupa'da", garage ~= nil and garage.region == "europe", garage and garage.name)

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local home = PlayerData.home(visitor)
	if check("oyun istekleri hazır", remotes ~= nil and home ~= nil and Config ~= nil) then
		-- eski haritanın aracı (yönetici yolculuğu): kayıttaki dolmuş dünyada satılmış sayılır
		local refund = math.floor(Config.BUSES[1].price * Config.SELL_REFUND)
		check(
			"başka haritanın aracı satıldı, bedeli iade edildi",
			#home.buses == 0 and home.money == 200000 + refund,
			`{#home.buses} araç, {home.money}`
		)
		-- rebirth sonrası taze tur: araçsız $5.000 ile uzun hat (Madrid–Berlin) ilk koçun parasını yerdi → reddedilir
		local savedMoney = home.money
		home.money = Config.START_MONEY
		Sim.fireServerAs(visitor, remotes:FindFirstChild("CreateLine"), "madrid", "berlin")
		Sim.advance(1.5)
		check(
			"araçsızken ilk koçu alamayacak kadar pahalı hat reddedildi",
			#home.lines == 0 and home.money == Config.START_MONEY,
			`{#home.lines} hat, {home.money}`
		)
		home.money = savedMoney
		-- şehir otobüsü dünyada satılmaz; koç alınır
		Sim.fireServerAs(visitor, remotes:FindFirstChild("BuyBus"), Config.BUSES[1].id)
		Sim.advance(1)
		check("şehir otobüsü reddedildi", #home.buses == 0, `{#home.buses} araç`)
		local coach = Config.COACHES[1]
		Sim.fireServerAs(visitor, remotes:FindFirstChild("BuyBus"), coach.id)
		Sim.advance(1)
		check(`koç alındı ({coach.id})`, #home.buses == 1 and home.buses[1].model == coach.id, `{#home.buses} araç`)

		-- Paris–Berlin: şehirlerarası hat (ruhsat uzunlukla), araç hatta çıkar
		local moneyBefore = home.money
		Sim.fireServerAs(visitor, remotes:FindFirstChild("CreateLine"), "paris", "berlin")
		Sim.advance(2)
		local line = home.lines[1]
		check(
			"Paris–Berlin hattı açıldı",
			#home.lines == 1 and line.a == "paris" and line.b == "berlin" and home.money < moneyBefore,
			`{#home.lines} hat`
		)
		check("koç hatta çıktı", line ~= nil and home.buses[1].line == line.id)

		-- kilitli bölgenin şehri: hat açılmaz
		local locked = nil
		for _, stop in City.STOPS do
			if stop.region == "china" then
				locked = stop
				break
			end
		end
		if locked then
			Sim.fireServerAs(visitor, remotes:FindFirstChild("CreateLine"), "paris", locked.id)
			Sim.fireServerAs(visitor, remotes:FindFirstChild("CreateLine"), "berlin", locked.id)
			Sim.advance(2)
		end
		check("kilitli bölgeye hat reddedildi", locked ~= nil and #home.lines == 1, `{#home.lines} hat`)

		-- seferler: birkaç dakika sonra bu turda kazanç var (Paris–Berlin ~2 190 stud, koç 30 stud/sn)
		local earnedBefore = home.runEarned
		Sim.advance(300, 0.25)
		local earned = home.runEarned - earnedBefore
		print(`  5 dakikada kazanç: {earned}`)
		check("şehirlerarası seferden kazanç", earned > 0, `{earned}`)
	end

	-- ---------------------------------------------------------------- istemci (dünya haritası)
	print("")
	print("== Dünya haritası istemcisi")
	local Types = Sim.Types
	local clientThreads = Sim.startClient(visitor)
	local clientDone = Sim.settle(clientThreads, 3000)
	Sim.advance(3)
	check(
		"istemci açılışı tamamlandı, hata yok",
		clientDone and #Sim.errors == errorsBefore,
		if clientDone then Sim.errors[errorsBefore + 1] else "bitmedi"
	)
	local playerGui = visitor:FindFirstChild("PlayerGui")
	local playerScripts = visitor:FindFirstChild("PlayerScripts")
	local function guiNamed(name)
		return playerGui and playerGui:FindFirstChild(name, true)
	end
	local function clientModule(name)
		local module = playerScripts and playerScripts:FindFirstChild(name, true)
		local result = nil
		if module then
			runIn("client", "istemci modülü " .. name, function()
				result = Sim.require("client", module)
			end)
		end
		return result
	end
	local clickInput = {
		UserInputType = Types.Enum.UserInputType.MouseButton1,
		UserInputState = Types.Enum.UserInputState.End,
		Position = Types.vec3(960, 540, 0),
		KeyCode = Types.Enum.KeyCode.Unknown,
		Delta = Types.vec3(0, 0, 0),
	}
	local function click(instance)
		if instance then
			Sim.fire(instance, "Activated", clickInput, 1)
			Sim.advance(0.5)
		end
	end
	local Text = clientModule("Text")
	local CityScreen = clientModule("CityScreen")
	local Camera = clientModule("Camera")
	local StopCard = clientModule("StopCard")
	local LinePicker = clientModule("LinePicker")
	local MapPicker = clientModule("MapPicker")
	local Router = clientModule("Router")
	local TrafficApi = clientModule("Traffic")
	local ConfettiApi = clientModule("Confetti")
	local function confettiBursts()
		local bursts = -1
		if ConfettiApi then
			runIn("client", "konfeti sayıldı", function()
				local _, _, count = ConfettiApi.stats()
				bursts = count
			end)
		end
		return bursts
	end
	local Style = nil
	runIn("server", "Style", function()
		Style = Sim.require("server", Shared.Style)
	end)
	local ready = check(
		"istemci modülleri okundu",
		Text and CityScreen and Camera and StopCard and LinePicker and MapPicker and Router and Style
	)
	local lockedCity = nil -- kilitli bölgenin (Çin) en kalabalık şehri
	for _, stop in City.STOPS do
		if stop.region == "china" and (lockedCity == nil or stop.weight > lockedCity.weight) then
			lockedCity = stop
		end
	end

	if ready and home and remotes and lockedCity then
		-- şehir hapı ve yol lejantı
		local pill = guiNamed("SehirAdi")
		check(
			"şehir hapı: Dünya Haritası · ×1,5",
			pill and pill.Text == "Dünya Haritası · ×1,5",
			pill and pill.Text
		)
		local legend = guiNamed("Lejant")
		check(
			"yol lejantı: otoyol, ana yol, feribot, kilitli",
			legend ~= nil
				and legend:FindFirstChild("Otoyol") ~= nil
				and legend:FindFirstChild("AnaYol") ~= nil
				and legend:FindFirstChild("Feribot") ~= nil
				and legend:FindFirstChild("Kilitli") ~= nil
				and legend:FindFirstChild("OtoyolYazi").Text == Text.World.motorway
		)

		-- kilitli bölgeler soluk ("RegionTint" etiketli kara, kıyı üçgeni, şehir lekesi: Style.dimRegion(BaseColor)),
		-- durak simgesi; kilit tabelası
		local function landColors(region)
			local dim, normal = 0, 0
			for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
				local base = part:GetAttribute("BaseColor")
				if part:GetAttribute("Region") == region and base then
					if part.Color == Style.dimRegion(base) then
						dim += 1
					elseif part.Color == base then
						normal += 1
					end
				end
			end
			return dim, normal
		end
		local chinaDim, chinaNormal = landColors("china")
		local europeDim, europeNormal = landColors("europe")
		check(
			"kilitli bölgenin karası soluk, açık bölgeninki olağan",
			chinaDim > 0 and chinaNormal == 0 and europeDim == 0 and europeNormal > 0,
			`Çin {chinaDim}/{chinaNormal}, Avrupa {europeDim}/{europeNormal}`
		)
		-- bütün bölge birlikte soluklaşır: yollar ("Dim" = Style.ROAD_DIM, karadan az; ağ okunur), sınırlar ve bölge
		-- kenarları kara gibi; açık bölgede asıl renk
		local function lineColors(region, names)
			local dimmed, normal, total = 0, 0, 0
			for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
				local base = part:GetAttribute("BaseColor")
				if names[part.Name] and part:GetAttribute("Region") == region and base then
					total += 1
					local amount = part:GetAttribute("Dim")
					local want = if amount then base:Lerp(Style.dimRegion(base), amount) else Style.dimRegion(base)
					if part.Color == want then
						dimmed += 1
					elseif part.Color == base then
						normal += 1
					end
				end
			end
			return dimmed, normal, total
		end
		local ROADS = { Motorway = true, Major = true }
		local LINES = { Border = true, RegionEdge = true }
		local chinaRoads, _, chinaRoadTotal = lineColors("china", ROADS)
		local chinaLines, _, chinaLineTotal = lineColors("china", LINES)
		local _, europeRoads, europeRoadTotal = lineColors("europe", ROADS)
		local chinaSample = nil
		for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
			if part.Name == "Motorway" and part:GetAttribute("Region") == "china" then
				chinaSample = part
				break
			end
		end
		check(
			"kilitli bölgenin yolları ve sınırları da soluk (yollar karadan az), açık bölgeninki olağan",
			chinaRoadTotal > 100
				and chinaRoads == chinaRoadTotal
				and chinaLineTotal > 10
				and chinaLines == chinaLineTotal
				and europeRoadTotal > 100
				and europeRoads == europeRoadTotal
				and chinaSample ~= nil
				and chinaSample.Color ~= chinaSample:GetAttribute("BaseColor")
				and chinaSample.Color ~= Style.dimRegion(chinaSample:GetAttribute("BaseColor")),
			`Çin yol {chinaRoads}/{chinaRoadTotal}, sınır {chinaLines}/{chinaLineTotal}, `
				.. `Avrupa yol {europeRoads}/{europeRoadTotal}`
		)
		local locks = workspace:FindFirstChild("ClientRegionLocks")
		local function sign(region)
			local anchor = locks and locks:FindFirstChild("Kilit_" .. region)
			return anchor and anchor:FindFirstChild("KilitTabelasi")
		end
		local chinaSign, europeSign = sign("china"), sign("europe")
		check(
			"kilit tabelası: kilitli bölgede açık, Avrupa'da kapalı",
			chinaSign ~= nil
				and chinaSign.Enabled == true
				and string.find(chinaSign:FindFirstChild("Baslik", true).Text, "Çin", 1, true) ~= nil
				and chinaSign:FindFirstChild("Ipucu", true).Text == Text.World.lockHint
				and europeSign ~= nil
				and europeSign.Enabled == false
		)
		local cityModels = cityFolder and cityFolder:FindFirstChild("Stops")
		local lockedModel = cityModels and cityModels:FindFirstChild(lockedCity.id)
		local parisModel = cityModels and cityModels:FindFirstChild("paris")
		local symbols = workspace:FindFirstChild("ClientStops")
		local function dotsOf(stopId)
			local count = 0
			for _, part in (symbols and symbols:GetChildren() or {}) do
				if part.Name == "Bekleyen" and part:GetAttribute("Durak") == stopId then
					count += 1
				end
			end
			return count
		end
		local function waitingAt(model)
			local value = model and model:GetAttribute("Waiting")
			return if typeof(value) == "number" then math.floor(value) else 0
		end
		check(
			"kilitli bölgenin şehri soluk çiziliyor",
			lockedModel ~= nil
				and lockedModel:GetAttribute("Kilitli") == true
				and parisModel ~= nil
				and parisModel:GetAttribute("Kilitli") == false
		)
		local lockedWaiting, parisWaiting = waitingAt(lockedModel), waitingAt(parisModel)
		local lockedDots, parisDots = dotsOf(lockedCity.id), dotsOf("paris")
		check(
			"kilitli bölgenin şehrinde bekleyen noktası yok, Paris'te bekleyene göre",
			lockedDots == 0 and parisDots == math.min(6, math.ceil(parisWaiting / 8)),
			`kilitli {lockedWaiting} bekleyen/{lockedDots} nokta, Paris {parisWaiting}/{parisDots}`
		)

		-- şehir yazıları: uzakta her bölgenin ilk birkaç şehri, yakında hepsi
		local function labelCount()
			local folder = workspace:FindFirstChild("ClientStops")
			local count = 0
			for _, item in (folder and folder:GetDescendants() or {}) do
				if item.Name == "DurakYazisi" and item.Enabled then
					count += 1
				end
			end
			return count
		end
		local paris = City.stopById("paris")
		-- haritanın ülke ve deniz adları (Controllers/MapLabels) ve yolların kenarı (Controllers/RoadCasing)
		local RoadCasing = clientModule("RoadCasing")
		local function mapLabels()
			local folder = workspace:FindFirstChild("ClientMapLabels")
			local countries, seas, shown, flat = {}, {}, 0, true
			for _, part in (folder and folder:GetChildren() or {}) do
				local gui = part:FindFirstChild("Yazi")
				local text = gui and gui:FindFirstChild("Ad")
				if text then
					if part.Name == "Ulke" then
						countries[text.Text] = true
					else
						seas[text.Text] = true
					end
					if gui.Enabled then
						shown += 1
					end
					flat = flat
						and math.abs(part.CFrame.Y - 0.2) < 1e-6
						and part.Transparency == 1
						and not part.CanQuery
						and not part.CanCollide
						and gui.LightInfluence == 0
				end
			end
			return countries, seas, shown, flat
		end
		local function casingCount()
			local folder = workspace:FindFirstChild("ClientRoadCasing")
			return if folder then #folder:GetChildren() else 0
		end
		runIn("client", "kamera uzak", function()
			Camera.focusOn(paris.x, paris.z, 10000)
		end)
		Sim.advance(3)
		local far = labelCount()
		local countryNames, seaNames, farShown, flatLabels = mapLabels()
		local farCasing = casingCount()
		-- genel bakışta otoyollar açık ana yol rengine doğru yumuşar (yalnız renk; yakında asıl renk)
		local RegionShade = clientModule("RegionShade")
		local function motorways(soft)
			local good, total = 0, 0
			for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
				local base = part:GetAttribute("BaseColor")
				if part.Name == "Motorway" and part:GetAttribute("Region") == "europe" and base then
					total += 1
					local want = if soft then base:Lerp(Style.world.major, Style.WORLD_ROAD_FAR_SOFTEN) else base
					if part.Color == want then
						good += 1
					end
				end
			end
			return good, total
		end
		local softGood, softTotal = motorways(true)
		local farFlag = RegionShade ~= nil and RegionShade.isFar()
		runIn("client", "kamera yakın", function()
			Camera.focusOn(paris.x, paris.z, 900)
		end)
		Sim.advance(3)
		local near = labelCount()
		local _, _, nearShown = mapLabels()
		local nearCasing = casingCount()
		local plainGood, plainTotal = motorways(false)
		check(
			"genel bakışta otoyollar yumuşak, yakında asıl renginde",
			farFlag
				and softTotal > 500
				and softGood == softTotal
				and plainGood == plainTotal
				and plainTotal == softTotal
				and RegionShade ~= nil
				and not RegionShade.isFar(),
			`uzak {softGood}/{softTotal}, yakın {plainGood}/{plainTotal}`
		)
		-- yol kenarı da yolunun bölgesini taşır: açık bölgede (Avrupa) asıl renginde, kilitli komşu bölgede (Paris'in
		-- 1 500 stud çevresine giren Doğu Avrupa yolları) yolla birlikte az soluk
		local casingFolder = workspace:FindFirstChild("ClientRoadCasing")
		local casingTagged, casingBad, casingEurope = 0, 0, 0
		for _, part in (casingFolder and casingFolder:GetChildren() or {}) do
			if part:HasTag("RegionTint") then
				casingTagged += 1
			end
			local base = part:GetAttribute("BaseColor")
			local region = part:GetAttribute("Region")
			local amount = part:GetAttribute("Dim")
			local known = base == Style.world.motorwayCase or base == Style.world.majorCase
			local want = nil
			if known and region == "europe" then
				casingEurope += 1
				want = base
			elseif known and type(region) == "string" and region ~= "" and amount == Style.ROAD_DIM then
				want = base:Lerp(Style.dimRegion(base), amount)
			end
			if want == nil or part.Color ~= want or amount ~= Style.ROAD_DIM then
				casingBad += 1
			end
		end
		check(
			"yol kenarı bölgesiyle etiketli (RegionTint, Region, BaseColor, Dim; kilitli bölgede az soluk)",
			casingTagged > 50 and casingTagged == nearCasing and casingEurope > 50 and casingBad == 0,
			`{casingTagged} / {nearCasing}, Avrupa {casingEurope}, {casingBad} bozuk`
		)
		print(`  şehir yazıları: uzakta {far}, yakında {near} / {#City.STOPS}`)
		check(
			"uzakta yalnız büyük şehirlerin yazısı, yakında hepsi",
			far >= 10 and far <= 20 and near == #City.STOPS,
			`{far} / {near}`
		)
		local countryCount, seaCount = 0, 0
		for _ in countryNames do
			countryCount += 1
		end
		for _ in seaNames do
			seaCount += 1
		end
		print(`  harita yazıları: {countryCount} ülke adı, {seaCount} deniz adı; uzakta {farShown} görünür`)
		check(
			"ülke adları Türkçe, harfleri aralıklı büyük harf (F R A N S A, A L M A N Y A, İ S P A N Y A)",
			countryNames["F R A N S A"] and countryNames["A L M A N Y A"] and countryNames["İ S P A N Y A"] or false
		)
		check(
			"deniz adları Türkçe (Atlantik Okyanusu, Akdeniz, Karadeniz)",
			seaNames["Atlantik Okyanusu"] and seaNames["Akdeniz"] and seaNames["Karadeniz"] or false
		)
		check("yazılar yere yatık, görünmez parçada, ışıktan etkilenmez", flatLabels and countryCount >= 30)
		check(
			"yazılar uzakta ve orta yakınlıkta görünür",
			farShown >= countryCount + seaCount - 2 and nearShown == farShown,
			`{farShown} / {nearShown}`
		)
		check(
			"yol kenarı yalnız yakında (uzakta yok)",
			farCasing == 0 and nearCasing > 50 and RoadCasing ~= nil and RoadCasing.count() == nearCasing,
			`{farCasing} / {nearCasing}`
		)
		runIn("client", "kamera çok yakın", function()
			Camera.focusOn(paris.x, paris.z, 400)
		end)
		Sim.advance(3)
		local _, _, closeShown = mapLabels()
		check("kamera çok yakınken harita yazıları gizli", closeShown == 0, `{closeShown}`)
		runIn("client", "kamera orta", function()
			Camera.focusOn(paris.x, paris.z, 3600)
		end)
		Sim.advance(2)
		check("kamera uzaklaşınca yol kenarı kalktı", casingCount() == 0, `{casingCount()}`)

		-- şehir kartı: nüfus ve bölge; kilitli bölgenin şehrinde kilit
		runIn("client", "şehir kartı Paris", function()
			StopCard.open("paris")
		end)
		Sim.advance(2)
		local info = guiNamed("SehirBilgisi")
		local upgrade = guiNamed("Yukselt")
		check(
			"şehir kartı: nüfus ve bölge",
			info ~= nil
				and string.find(info.Text, "nüfus", 1, true) ~= nil
				and string.find(info.Text, "Avrupa", 1, true) ~= nil
				and upgrade ~= nil
				and upgrade:GetAttribute("Kilitli") == false,
			info and info.Text
		)
		runIn("client", "şehir kartı kilitli", function()
			StopCard.open(lockedCity.id)
		end)
		Sim.advance(2)
		check(
			"kilitli şehrin kartı: rebirth ile açılır",
			upgrade ~= nil and upgrade.Text == Text.Stops.lockedRegion and upgrade:GetAttribute("Kilitli") == true,
			upgrade and upgrade.Text
		)
		local waitingCard = guiNamed("DurakKartiEkrani")
		local waitingLabel = waitingCard and waitingCard:FindFirstChild("Bekleyen", true)
		check(
			"kilitli şehrin kartı bekleyen yolcu yazmaz",
			waitingLabel ~= nil and waitingLabel.Text == "",
			waitingLabel and waitingLabel.Text
		)
		runIn("client", "şehir kartı kapandı", function()
			StopCard.close()
		end)

		-- hat seçici şehirlerle: kilitli şehre hat açılmaz, açık bölgede önizleme gelir
		runIn("client", "hat seçici", function()
			LinePicker.start()
			MapPicker.picked.fire("berlin")
			MapPicker.picked.fire(lockedCity.id)
		end)
		Sim.advance(1)
		local openButton = guiNamed("HattiAc")
		check(
			"hat seçici: kilitli şehir için kilit yazısı",
			openButton ~= nil
				and string.find(openButton.Text, clientCity.stopById(lockedCity.id).name, 1, true) ~= nil
				and string.find(openButton.Text, "rebirth", 1, true) ~= nil,
			openButton and openButton.Text
		)
		runIn("client", "hat seçici açık bölge", function()
			MapPicker.picked.fire(lockedCity.id) -- ikinciyi bırak
			MapPicker.picked.fire("frankfurt")
		end)
		Sim.advance(2)
		check(
			"hat seçici: Berlin–Frankfurt önizlemesi, açılabilir",
			openButton ~= nil and openButton.Text == Text.Lines.open,
			openButton and openButton.Text
		)
		runIn("client", "hat seçici kapandı", function()
			LinePicker.cancel()
		end)
		Sim.advance(0.5)

		-- yönetici paneli (yalnız sahip): rebirth, bölgeler, dünya, şehir listesi
		local admin = guiNamed("Yonetici")
		check("sahibe yönetici düğmesi kuruldu (44 px)", admin ~= nil and admin.Size.Y.Offset >= 44)
		click(admin)
		local cityToggle = guiNamed("Admin_Sehirler")
		local istanbulButton = guiNamed("Admin_Sehir_istanbul")
		check(
			"yönetici paneli: rebirth, bölgeleri aç, dünya, şehir listesi",
			guiNamed("Admin_Rebirth") ~= nil
				and guiNamed("Admin_Bolgeler") ~= nil
				and guiNamed("Admin_Dunya") ~= nil
				and cityToggle ~= nil
				and istanbulButton ~= nil
				and istanbulButton.Visible == false
		)
		click(cityToggle)
		check("şehir listesi açıldı", istanbulButton ~= nil and istanbulButton.Visible == true)
		runIn("client", "panel kapandı", function()
			Router.close()
		end)
		Sim.advance(0.5)

		-- istemcinin gördüğü dünya (soluk bölgeler, şehir simgeleri, Paris çevresinde yol kenarları, harita yazıları):
		-- "V" önekli döküm (CI sim-regions-client.txt.gz). Kamera Paris'e yakın (1 000 stud): yazılar tam görünür
		runIn("client", "kamera Paris'e yakın (döküm)", function()
			local parisStop = City.stopById("paris")
			Camera.focusOn(parisStop.x, parisStop.z, 1000)
		end)
		Sim.advance(2)
		Dump.parts(Sim, workspace, function(line)
			print("V" .. line)
		end)
		Dump.city(City, function(line)
			print("V" .. line)
		end)
		local dumpedLabels = Dump.labels(workspace, function(line)
			print("V" .. line)
		end)
		check("harita yazıları dökümde", dumpedLabels >= 40, `{dumpedLabels}`)
		runIn("client", "kamera orta (döküm sonrası)", function()
			local parisStop = City.stopById("paris")
			Camera.focusOn(parisStop.x, parisStop.z, 3600)
		end)
		Sim.advance(1)

		-- rebirth paneli: sıradaki rebirth yeni bölge seçtirir
		runIn("client", "rebirth paneli", function()
			Router.open("rebirth")
		end)
		Sim.advance(0.5)
		local unlock = guiNamed("Bolge")
		local unlockHint = guiNamed("BolgeAciklama")
		local panelMap = unlock and unlock.Parent:FindFirstChild("Harita")
		check(
			"rebirth paneli: yeni bölge seç (Çin seçenek, Avrupa açık)",
			unlock ~= nil
				and unlock.Text == Text.Rebirth.unlockPick
				and string.find(unlockHint.Text, "Çin", 1, true) ~= nil
				and panelMap ~= nil
				and panelMap:FindFirstChild("china"):GetAttribute("Durum") == "focus"
				and panelMap:FindFirstChild("europe"):GetAttribute("Durum") == "open",
			unlock and unlock.Text
		)
		runIn("client", "rebirth paneli kapandı", function()
			Router.close()
		end)
		Sim.advance(0.5)
	end

	-- Kart ekranını telefon boylarına getirir: (en, boy) → denetim
	local function onScreens(card, label, test)
		local screen = card and card.Parent
		if not screen then
			check(label .. ": kart yok", false)
			return
		end
		local full = screen.AbsoluteSize
		for _, size in { { 844, 390 }, { 390, 844 } } do
			screen.AbsoluteSize = Types.vec2(size[1], size[2])
			Sim.advance(0.5)
			local ok, detail = test(size[1], size[2])
			check(`{label} ({size[1]}×{size[2]})`, ok, detail)
		end
		screen.AbsoluteSize = full
		Sim.advance(0.5)
	end

	-- Rebirth (Avrupa zaten açık): bölge seçim kartı → Çin → yer seçim kartı → dünya haritası
	if home and remotes and Progress then
		-- dünya haritasında yol arabası yok (yakın görünümde de)
		local cars, pooledCars = -1, -1
		if TrafficApi and Camera then
			runIn("client", "dünya arabaları", function()
				Camera.focusOn(City.STOPS[1].x, City.STOPS[1].z, 350)
			end)
			Sim.advance(1.5)
			runIn("client", "dünya arabaları sayıldı", function()
				cars, pooledCars = TrafficApi.stats()
			end)
		end
		check(
			"dünya haritasında yol arabası yok",
			cars == 0 and pooledCars == 0 and workspace:FindFirstChild("ClientTraffic") == nil,
			`{cars} araba, {pooledCars} örnek`
		)
		local burstsBefore = confettiBursts()
		home.runEarned = 10 ^ 9
		Sim.fireServerAs(visitor, remotes:FindFirstChild("Rebirth"))
		Sim.advance(2)
		check("rebirth'te konfeti (bir patlama)", burstsBefore >= 0 and confettiBursts() == burstsBefore + 1)
		check(
			"rebirth sonrası bölge seçimi bekleniyor",
			home.rebirths == 2 and home.pick == "region" and not PlayerData.isSettled(visitor),
			`{home.rebirths} {home.pick}`
		)
		local card = guiNamed("SehirKarti")
		local rows = {}
		for _, id in { "eastern_europe", "china", "japan", "america" } do
			rows[id] = guiNamed("Bolge_" .. id)
		end
		local confirm = guiNamed("BolgeOnay")
		local chinaMap = rows.china and rows.china:FindFirstChild("Harita")
		check(
			"bölge seçim kartı: dört bölge, küçük haritalar, Avrupa listede değil",
			CityScreen ~= nil
				and CityScreen.mode() == "pick"
				and rows.eastern_europe ~= nil
				and rows.china ~= nil
				and rows.japan ~= nil
				and rows.america ~= nil
				and guiNamed("Bolge_europe") == nil
				and chinaMap ~= nil
				and chinaMap:FindFirstChild("china"):GetAttribute("Durum") == "focus"
				and chinaMap:FindFirstChild("europe"):GetAttribute("Durum") == "open"
				and chinaMap:FindFirstChild("japan"):GetAttribute("Durum") == "locked",
			CityScreen and CityScreen.mode()
		)
		check(
			"onay düğmesi seçim bekliyor",
			confirm ~= nil and Text ~= nil and confirm.Text == Text.City.regionIdle,
			confirm and confirm.Text
		)
		onScreens(card, "bölge kartı telefonda sığıyor, satırlar ve onay 44 px", function(width, height)
			local list = card:FindFirstChild("Secenekler")
			local footer = card:FindFirstChild("Alt")
			local ok = card.Size.Y.Offset <= height - 24
				and card.Size.X.Offset <= width
				and footer ~= nil
				and footer.Visible
				and footer.Size.Y.Offset >= 44
				and rows.china.Size.Y.Offset >= 44
				and list.Size.Y.Offset >= 44
			if height > width then
				ok = ok and list.CanvasSize.Y.Offset == list.Size.Y.Offset -- dikey telefonda kaymadan sığar
			end
			local shown = `liste {list.Size.Y.Offset}/{list.CanvasSize.Y.Offset}`
			return ok, `kart {card.Size.X.Offset}×{card.Size.Y.Offset}, {shown}`
		end)

		Sim.fireServerAs(visitor, remotes:FindFirstChild("ChooseRegion"), "europe")
		Sim.advance(1)
		check("açık bölge yeniden seçilemez", home.pick == "region" and #home.regions == 1)
		click(rows.china)
		check(
			"Çin satırı seçildi, onay düğmesi hazır",
			confirm ~= nil and confirm.Text == "Çin bölgesini aç" and home.pick == "region",
			confirm and confirm.Text
		)
		click(confirm)
		Sim.advance(1)
		check(
			"Çin seçildi (karttan)",
			home.pick == "travel" and table.concat(home.regions, ",") == "europe,china",
			table.concat(home.regions, ",")
		)
		check(
			"yeni bölge açılınca konfeti (açık bölgeyi yeniden seçmek atmaz)",
			burstsBefore >= 0 and confettiBursts() == burstsBefore + 2,
			`{confettiBursts() - burstsBefore} patlama`
		)

		-- yer seçim kartı: şehirlerarası (dünya haritası) ve öbekler
		local titles = {}
		for _, group in { "intercity", "turkey", "world", "europe" } do
			titles[group] = guiNamed("Grup_" .. group)
		end
		local worldButton = guiNamed("Sehir_world")
		local function inGrid(id, group)
			local button = guiNamed("Sehir_" .. id)
			return button ~= nil and button.Parent ~= nil and button.Parent.Name == "Izgara_" .. group
		end
		check(
			"yer seçim kartı: Şehirlerarası, Türkiye, Dünya, Avrupa öbekleri sırayla",
			CityScreen.mode() == "pick"
				and titles.intercity ~= nil
				and titles.turkey ~= nil
				and titles.world ~= nil
				and titles.europe ~= nil
				and titles.intercity.LayoutOrder < titles.turkey.LayoutOrder
				and titles.turkey.LayoutOrder < titles.world.LayoutOrder
				and titles.world.LayoutOrder < titles.europe.LayoutOrder
				and titles.turkey.Text == "Türkiye"
				and titles.europe.Text == "Avrupa",
			CityScreen.mode()
		)
		check(
			"şehirler öbeklerinde; dünya haritası düğmesi (2 bölge, buradasın)",
			inGrid("istanbul", "turkey")
				and inGrid("tokyo", "world")
				and inGrid("paris", "europe")
				and worldButton ~= nil
				and string.find(worldButton.Text, "Dünya Haritası · 2 bölge", 1, true) ~= nil,
			worldButton and worldButton.Text
		)
		onScreens(card, "yer kartı telefonda sığıyor, düğmeler 44 px", function(width, height)
			local list = card:FindFirstChild("Secenekler")
			local grid = guiNamed("Izgara_turkey")
			local cells = grid and grid:FindFirstChildOfClass("UIGridLayout")
			local ok = card.Size.Y.Offset <= height - 24
				and card.Size.X.Offset <= width - 24
				and cells ~= nil
				and cells.CellSize.Y.Offset >= 44
				and worldButton.Size.Y.Offset >= 44
				and list.CanvasSize.Y.Offset >= list.Size.Y.Offset
			local shown = `liste {list.Size.Y.Offset}/{list.CanvasSize.Y.Offset}`
			return ok, `kart {card.Size.X.Offset}×{card.Size.Y.Offset}, {shown}`
		end)

		click(worldButton)
		Sim.advance(3)
		check(
			"dünya haritası seçildi, burada sürüyor",
			home.pick == "none" and home.cityId == "world" and PlayerData.isSettled(visitor),
			`{home.pick} {home.cityId}`
		)
		check("kart kapandı", CityScreen.mode() == "hidden", CityScreen.mode())
		local pill = guiNamed("SehirAdi")
		check(
			"şehir hapı: Dünya Haritası · ×2,0",
			pill and pill.Text == "Dünya Haritası · ×2,0",
			pill and pill.Text
		)
		if Style then
			local dim, restored = 0, 0
			for _, part in game:GetService("CollectionService"):GetTagged("RegionTint") do
				local base = part:GetAttribute("BaseColor")
				if part:GetAttribute("Region") == "china" and base then
					if part.Color == Style.dimRegion(base) then
						dim += 1
					elseif part.Color == base then
						restored += 1
					end
				end
			end
			local locks = workspace:FindFirstChild("ClientRegionLocks")
			local anchor = locks and locks:FindFirstChild("Kilit_china")
			local tag = anchor and anchor:FindFirstChild("KilitTabelasi")
			check(
				"Çin açıldı: kara olağan (asıl renginde), kilit tabelası kalktı",
				dim == 0 and restored > 100 and tag ~= nil and tag.Enabled == false,
				`{dim} soluk, {restored} olağan`
			)
		end
	end

	Sim.removePlayer(visitor)
	Sim.advance(3)
	local saved = profiles["u_" .. VISITOR]
	check(
		"çıkışta kayıt yazıldı (v6; dünya, iki bölge)",
		saved ~= nil
			and saved.data.version == 6
			and saved.data.cityId == "world"
			and saved.data.rebirths == 2
			and table.concat(saved.data.regions, ",") == "europe,china"
			and saved.lock == nil,
		saved and `v{tostring(saved.data.version)} {tostring(saved.data.cityId)}`
	)
	Sim.close()
	check("oyuncu ve kapanışta hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	print(string.format("  süre: %.1f gerçek sn", os.clock() - startedAt))
	finish()
end
