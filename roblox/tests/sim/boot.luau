--!nocheck
-- Şehir sunucusu açılış denemesi: oyunun sunucu kodunu sahte Roblox (tests/sim/Roblox.luau) üstünde, başka bir
-- şehrin ayrılmış sunucusu olarak çalıştırır. Şehir açılışta kayıttan ("ps_<PrivateServerId>"), kayıt yoksa gelen
-- oyuncunun TeleportData'sından, o da yoksa varsayılan şehirden okunur; dünya o şehrin haritasıyla kurulur.
-- Her durum ayrı bir luau sürecinde çalışır (sahte Roblox tek dünya tutar):
--   python3 tools/sim_bundle.py
--   printf 'return require("../boot")("berlin")\n' > tests/sim/gen/boot_case.luau && luau tests/sim/gen/boot_case.luau
-- Denetimler: açılış hatasız; CityId niteliği ve istemciye giden tek şehir özeti; duraklar, garajlar ve simge yapılar
-- (karada); parça bütçesi; ayrılmış sunucunun nabzı (açık sunucu listesi); bu şehrin oyuncusu yerleşir, bütün durak
-- kimlikleri istek kapısından geçer, oyuncu araç alır ve hat açar; yeni oyuncu başlangıç şehrini seçer (bu şehri seçince
-- burada başlar; tek başlangıç şehri varken oraya ışınlanır). Ortak sistemler bu şehrin verisiyle çalışır: kenar
-- halkası bu şehrin kenar profilinden kurulur, garaj binası oyuncunun seviyesinde, durak yükseltmesi ve "Otobüsleri
-- ayarla" bu şehrin duraklarında.
-- "world" durumu dünya haritası sunucusudur (tests/sim/world.luau).
-- Son satır "SONUÇ: BAŞARILI" ya da "SONUÇ: BAŞARISIZ".

local Sim = require("./Roblox")
local Dump = require("./Dump")
local World = require("./world")
local tree = require("./gen/tree")

local WATER = 6 -- arazi sınıfı: su (CityStore)
local PART_BUDGET = 56000 -- şehrin parça sınırı (main.luau ile aynı)

-- Durumlar: beklenen şehir ve şehrin nereden öğrenildiği (CityBoot.Info.source)
local CASES = {
	ankara = { city = "ankara", source = "record" },
	izmir = { city = "izmir", source = "record" },
	antalya = { city = "antalya", source = "record" },
	bursa = { city = "bursa", source = "record" },
	konya = { city = "konya", source = "record" },
	adana = { city = "adana", source = "record" },
	gaziantep = { city = "gaziantep", source = "record" },
	kayseri = { city = "kayseri", source = "record" },
	samsun = { city = "samsun", source = "record" },
	new_york = { city = "new_york", source = "record" },
	tokyo = { city = "tokyo", source = "record" },
	dubai = { city = "dubai", source = "record" },
	rio_de_janeiro = { city = "rio_de_janeiro", source = "record" },
	berlin = { city = "berlin", source = "record" },
	paris = { city = "paris", source = "record" },
	london = { city = "london", source = "record" },
	rome = { city = "rome", source = "record" },
	paris_teleport = { city = "paris", source = "teleport", join = "paris" },
	-- başka bir yerden (SourcePlaceId) gelen TeleportData'ya güvenilmez: kayıt yoksa varsayılan şehir
	paris_foreign = { city = "istanbul", source = "fallback", join = "paris", foreign = true },
	fallback = { city = "istanbul", source = "fallback" },
}

return function(name)
	if name == "world" then
		-- dünya haritası sunucusu ayrı denenir (tests/sim/world.luau)
		return World()
	end
	local case = CASES[name]
	if not case then
		error(`bilinmeyen durum: {tostring(name)}`)
	end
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
	print(`== Şehir sunucusu: {name} ({case.city}, {case.source})`)
	Sim.build(tree)
	local game = Sim.game
	local workspace = game:GetService("Workspace")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage:FindFirstChild("Shared")
	local serverRoot = game:GetService("ServerScriptService"):FindFirstChild("Server")

	local Cities, meta
	runIn("server", "ortak modüller ve şehir verisi", function()
		Cities = Sim.require("server", Shared.Cities)
		meta = Sim.require("server", serverRoot.Data[Cities.get(case.city).folder].Meta)
	end)
	if not meta then
		check("şehir verisi okundu", false)
		finish()
		return
	end
	Sim.terrainGrid(meta.minX, meta.minZ, meta.cols, meta.rows, meta.cell)

	-- Ayrılmış sunucu: PrivateServerId dolu, sahibi yok. Kaydı (varsa) sunucuyu ayıran yazmıştır.
	local privateId = `sim-ps-{name}`
	local code = `sim-code-{name}`
	game.PrivateServerId = privateId
	local servers = {}
	Sim.stores["DataStore:OtobusImparatoru_servers:global"] = servers
	if case.source == "record" then
		servers["ps_" .. privateId] = { city = case.city, code = code, time = os.time() }
	elseif case.source == "fallback" and not case.join then
		servers["ps_" .. privateId] = { city = "bilinmeyen_sehir", code = code, time = os.time() } -- bozuk kayıt
	end

	-- Bu şehrin oyuncusu (v6 kaydı): rebirth yapmış, Avrupa açık, şehri bu şehir, garajı 3. seviye, bu şehrin ilk
	-- durağında 2. seviye yükseltme (şehirde olmayan durağınki yüklemede düşer)
	local profiles = {}
	Sim.stores["DataStore:OtobusImparatoru_v1:global"] = profiles
	local VISITOR, NEWCOMER = 3001, 3002
	local upgraded = meta.stops[1].id
	profiles["u_" .. VISITOR] = {
		data = {
			version = 6,
			money = 200000,
			totalEarned = 450000,
			garageLevel = 3,
			stopLevels = { [upgraded] = 2, olmayan_durak = 1 },
			nextId = 1,
			tutorial = "done",
			buses = {},
			lines = {},
			cityId = case.city,
			rebirths = 1,
			regions = { "europe" },
			runEarned = 0,
			pick = "none",
		},
	}
	local visitor = nil
	if case.join then
		-- kayıt yok: şehir ilk gelen oyuncunun TeleportData'sından öğrenilir (oyuncu açılış sırasında katılır); yalnız
		-- bu oyunun yerinden gelen ışınlanmanınki
		Sim.joinData[VISITOR] = {
			SourcePlaceId = if case.foreign then 1 else game.PlaceId,
			TeleportData = { cityId = case.join },
		}
		visitor = Sim.addPlayer("Gezgin", VISITOR, "tr-tr")
	end

	local bootStart = os.clock()
	local threads = Sim.startServer()
	local bootDone, bootFrames = Sim.settle(threads, 30000)
	Sim.advance(2)
	print(string.format("  açılış: %d kare, %.1f gerçek sn", bootFrames, os.clock() - bootStart))
	check("sunucu açılışı tamamlandı", bootDone)
	check("sunucu açılışında hata yok", #Sim.errors == 0, Sim.errors[1])
	check(
		`sunucunun şehri: {case.city}`,
		ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE) == case.city,
		tostring(ReplicatedStorage:GetAttribute(Cities.ATTRIBUTE))
	)

	local City, CityBoot, CityStore, PlayerData, Guard, Config
	runIn("server", "şehir modülleri", function()
		City = Sim.require("server", Shared.City)
		CityBoot = Sim.require("server", serverRoot.Lib.CityBoot)
		CityStore = Sim.require("server", serverRoot.Lib.CityStore)
		PlayerData = Sim.require("server", serverRoot.Systems.PlayerData)
		Guard = Sim.require("server", serverRoot.Lib.Guard)
		Config = Sim.require("server", Shared.Config)
	end)
	if not City or not CityBoot then
		finish()
		return
	end
	local info = CityBoot.info()
	check(
		`şehir {case.source} ile öğrenildi (ayrılmış sunucu)`,
		City.ID == case.city and info.source == case.source and info.reserved == true,
		`{info.id} {info.source}`
	)

	-- İstemciye yalnız bu şehrin özeti gider; istemci tarafı da aynı şehri okur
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
	local clientCity
	runIn("client", "istemcide şehir modülü", function()
		clientCity = Sim.require("client", Shared.City)
	end)
	check(
		"istemci aynı şehri okuyor",
		clientCity ~= nil and clientCity.ID == case.city and #clientCity.STOPS == #meta.stops
	)

	-- Dünya: duraklar, garajlar, simge yapılar karada
	local cityFolder = workspace:FindFirstChild("City")
	check("workspace.City var", cityFolder ~= nil)
	if cityFolder then
		local stops = cityFolder:FindFirstChild("Stops")
		local missing = 0
		for _, stop in City.STOPS do
			if not (stops and stops:FindFirstChild(stop.id)) then
				missing += 1
			end
		end
		check(`{#City.STOPS} durağın modeli var`, missing == 0, `{missing} eksik`)
		local depots = cityFolder:FindFirstChild("Depots")
		local depotCount = 0
		for index = 1, #City.DEPOTS do
			if depots and depots:FindFirstChild("Depot" .. index) then
				depotCount += 1
			end
		end
		check("16 garaj kuruldu", #City.DEPOTS == 16 and depotCount == 16, `{depotCount}`)
		local landmarks = cityFolder:FindFirstChild("Landmarks")
		local wet, placed = {}, 0
		runIn("server", "simge yapıların arazisi", function()
			for _, model in (if landmarks then landmarks:GetChildren() else {}) do
				placed += 1
				local position = model:GetPivot().Position
				if CityStore.classAt(position.X, position.Z) == WATER then
					table.insert(wet, model.Name)
				end
			end
		end)
		check(`{#City.LANDMARKS} simge yapı kuruldu`, placed == #City.LANDMARKS, `{placed}`)
		if case.city ~= Cities.DEFAULT then
			-- (İstanbul'un ada kulesi bilerek denizde)
			check("simge yapılar karada", #wet == 0, table.concat(wet, ", "))
		end
	end
	local stats = Dump.parts(Sim, workspace, function() end)
	local cityParts = 0
	for group, count in stats.groups do
		if group == "City" or string.sub(group, 1, 5) == "City/" then
			cityParts += count
		end
	end
	print(`  şehrin parçası: {cityParts} (bütün dünyada {stats.parts})`)
	check(`şehrin parçası {PART_BUDGET}'in altında`, cityParts > 1000 and cityParts <= PART_BUDGET, `{cityParts}`)
	check("bütün parçalar sabit (Anchored)", stats.unanchored == 0)
	check(
		"parçalar harita sınırında",
		stats.minX >= City.MIN_X - 400
			and stats.maxX <= City.MAX_X + 400
			and stats.minZ >= City.MIN_Z - 400
			and stats.maxZ <= City.MAX_Z + 400
	)

	-- Kenar halkası: sunucunun yazdığı profil bu şehrin haritasından (İstanbul'unkinden değil); istemci onu kendi
	-- şehrinin sınırlarıyla çözer (sınırla uyuşmayan profil reddedilir) ve halkayı bütçede, harita dışında kurar
	local edgeText = if cityFolder then cityFolder:GetAttribute("Outskirts") else nil
	local expectedEdge = nil
	runIn("server", "bu şehrin kenar profili", function()
		local Outskirts = Sim.require("server", Shared.Util.Outskirts)
		local grid = { cols = City.COLS, rows = City.ROWS, cell = City.CELL, minX = City.MIN_X, minZ = City.MIN_Z }
		local profile = Outskirts.profile(CityStore.land(), CityStore.buildings(), CityStore.graph(), grid)
		expectedEdge = Outskirts.encode(profile)
	end)
	check(
		"kenar profili bu şehrin haritasından",
		type(edgeText) == "string" and edgeText == expectedEdge,
		if type(edgeText) == "string" then edgeText:sub(1, 40) else "profil yok"
	)
	local ring = nil
	runIn("client", "istemcide kenar halkası", function()
		local Outskirts = Sim.require("client", Shared.Util.Outskirts)
		local bounds = {
			minX = clientCity.MIN_X,
			minZ = clientCity.MIN_Z,
			maxX = clientCity.MAX_X,
			maxZ = clientCity.MAX_Z,
		}
		local profile = if type(edgeText) == "string" then Outskirts.decode(edgeText, bounds) else nil
		if profile then
			local layout = Outskirts.layout(profile, bounds)
			local inside = 0
			for _, piece in layout.pieces do
				local depth =
					math.min(piece.x - bounds.minX, bounds.maxX - piece.x, piece.z - bounds.minZ, bounds.maxZ - piece.z)
				if depth > 8 then
					inside += 1
				end
			end
			ring = { total = #layout.pieces, ground = layout.ground, inside = inside }
		end
	end)
	check("istemci kenar profilini bu şehrin sınırlarıyla çözdü", ring ~= nil)
	if ring then
		print(`  kenar halkası: {ring.total} parça ({ring.ground} zemin)`)
		check(
			"kenar halkası bütçede (≤ 2.500) ve harita dışında",
			ring.ground > 20 and ring.total <= 2500 and ring.inside == 0,
			`{ring.total} parça, {ring.inside} içeride`
		)
	end

	-- Ayrılmış sunucunun nabzı: açık sunucu listesinde (kayıttaki giriş koduyla)
	if case.source == "record" then
		local map = Sim.memory["OtobusImparatoru_open_" .. case.city]
		local entry = map and map[privateId]
		check(
			"açık sunucu listesinde nabız var",
			entry ~= nil and entry.value.code == code and entry.value.max == 16,
			entry and `{entry.value.players}/{entry.value.max}`
		)
	end

	-- Bu şehrin oyuncusu yerleşir (garaj alır); şehri başka olan yeni oyuncu kendi şehrine ışınlanır
	local errorsBefore = #Sim.errors
	if not visitor then
		visitor = Sim.addPlayer("Gezgin", VISITOR, "tr-tr")
	end
	Sim.advance(3)
	check(
		"bu şehrin oyuncusu yerleşti",
		PlayerData ~= nil and PlayerData.isSettled(visitor) and Sim.kicked[visitor] == nil,
		Sim.kicked[visitor]
	)
	-- garaj binası oyuncunun kayıttaki seviyesinde (bu şehrin garaj arsasında)
	local Garages, StopUpgrades, AutoFleet
	runIn("server", "garaj, durak ve filo modülleri", function()
		Garages = Sim.require("server", serverRoot.Systems.Garages)
		StopUpgrades = Sim.require("server", serverRoot.Systems.StopUpgrades)
		AutoFleet = Sim.require("server", serverRoot.Systems.AutoFleet)
	end)
	local garageIndex = if Garages then Garages.indexOf(visitor) else nil
	local function buildingLevel(index)
		local depots = cityFolder and cityFolder:FindFirstChild("Depots")
		local depot = depots and index and depots:FindFirstChild("Depot" .. index)
		local building = depot and depot:FindFirstChild("Building")
		return building and building:GetAttribute("Level")
	end
	check(
		"garaj binası kayıttaki seviyede (3)",
		garageIndex ~= nil and buildingLevel(garageIndex) == 3,
		`garaj {tostring(garageIndex)}, bina {tostring(buildingLevel(garageIndex))}`
	)
	local loaded = PlayerData and PlayerData.get(visitor)
	check(
		"durak yükseltmesi yüklendi, şehirde olmayan durağınki düştü",
		loaded ~= nil and loaded.stopLevels[upgraded] == 2 and loaded.stopLevels.olmayan_durak == nil,
		loaded and tostring(loaded.stopLevels[upgraded])
	)

	-- Durak kimlikleri istek kapısından geçer (hat önizleme ve açma Guard.id ile doğrular); oyuncu bu şehirde araç alır
	-- ve kimliği en uzun durağa hat açar, araç hatta çıkar (istekler oyuncunun istemcisinden gelir gibi)
	if Guard then
		local rejected = {}
		for _, stop in City.STOPS do
			if Guard.id(stop.id) ~= stop.id then
				table.insert(rejected, stop.id)
			end
		end
		check("bütün durak kimlikleri isteklerde geçerli", #rejected == 0, table.concat(rejected, ", "))
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local home = PlayerData and PlayerData.home(visitor)
	if check("oyun istekleri hazır", remotes ~= nil and home ~= nil and Config ~= nil) then
		local longest = City.STOPS[1]
		for _, stop in City.STOPS do
			if #stop.id > #longest.id then
				longest = stop
			end
		end
		local other = if longest.id ~= City.STOPS[1].id then City.STOPS[1] else City.STOPS[#City.STOPS]
		local cheapest = nil
		for _, model in Config.BUSES do
			if not model.pass and (not cheapest or model.price < cheapest.price) then
				cheapest = model
			end
		end
		Sim.fireServerAs(visitor, remotes:FindFirstChild("BuyBus"), cheapest.id)
		Sim.advance(1)
		Sim.fireServerAs(visitor, remotes:FindFirstChild("CreateLine"), other.id, longest.id)
		Sim.advance(2)
		local line = home.lines[1]
		check(
			`hat açıldı ({other.id} → {longest.id})`,
			#home.lines == 1 and line.a == other.id and line.b == longest.id,
			`{#home.lines} hat`
		)
		check(
			"araç alındı ve hatta çıktı",
			#home.buses == 1 and line ~= nil and home.buses[1].line == line.id,
			`{#home.buses} araç`
		)
		-- durak yükseltmesi bu şehrin durağında (hat ilk duraktan geçer): 2 → 3, durak kartı bilgisi
		Sim.fireServerAs(visitor, remotes:FindFirstChild("UpgradeStop"), upgraded, 3)
		Sim.advance(1)
		local stopInfo = nil
		if StopUpgrades then
			runIn("server", "durak kartı bilgisi", function()
				stopInfo = StopUpgrades.info(visitor, upgraded)
			end)
		end
		check(
			"bu şehrin durağı yükseltildi (2 → 3), kart bilgisi geldi",
			home.stopLevels[upgraded] == 3 and stopInfo ~= nil and stopInfo.level == 3 and stopInfo.served == true,
			`seviye {tostring(home.stopLevels[upgraded])}`
		)
		-- "Otobüsleri ayarla" bu şehrin duraklarının talebiyle plan kurar ve uygular
		local plan = nil
		if AutoFleet and line then
			runIn("server", "otobüs planı", function()
				plan = AutoFleet.plan(visitor, line.id)
			end)
		end
		check(
			"otobüs planı bu şehrin hattında kuruldu",
			plan ~= nil and plan.line == line.id and plan.demand > 0 and plan.target >= 1,
			plan and `talep {plan.demand}, hedef {plan.target}`
		)
		if plan and line then
			Sim.fireServerAs(visitor, remotes:FindFirstChild("AutoFleet"), line.id, true, plan.cost)
			Sim.advance(2)
			local onLine = 0
			for _, bus in home.buses do
				if bus.line == line.id then
					onLine += 1
				end
			end
			check("otobüs planı uygulandı", onLine == plan.target, `{onLine}/{plan.target} otobüs`)
		end
	end
	local teleportsBefore = #Sim.teleports
	local newcomer = Sim.addPlayer("Yeni", NEWCOMER, "en-us")
	Sim.advance(3)
	local fresh = PlayerData and PlayerData.get(newcomer)
	if #Cities.START > 1 then
		-- birden çok başlangıç şehri: yeni oyuncu seçim kartını görür (ışınlanmaz), bu şehri seçince burada başlar
		check(
			"yeni oyuncu başlangıç şehrini seçecek",
			fresh ~= nil
				and fresh.pick == "start"
				and not PlayerData.isSettled(newcomer)
				and #Sim.teleports == teleportsBefore,
			fresh and fresh.pick
		)
		local chooseRemote = remotes and remotes:FindFirstChild("ChooseCity")
		if chooseRemote then
			Sim.fireServerAs(newcomer, chooseRemote, case.city)
			Sim.advance(2)
		end
		check(
			"yeni oyuncu bu şehri seçip burada başladı",
			fresh ~= nil
				and fresh.pick == "none"
				and fresh.cityId == case.city
				and PlayerData.isSettled(newcomer)
				and #Sim.teleports == teleportsBefore,
			fresh and `{fresh.pick} {fresh.cityId}`
		)
	elseif case.city == Cities.DEFAULT then
		check("yeni oyuncu burada başladı", PlayerData.isSettled(newcomer) and #Sim.teleports == teleportsBefore)
	else
		local teleport = Sim.teleports[#Sim.teleports]
		check(
			"yeni oyuncu başlangıç şehrine ışınlandı",
			fresh ~= nil
				and not PlayerData.isSettled(newcomer)
				and #Sim.teleports == teleportsBefore + 1
				and teleport.players[1] == newcomer
				and teleport.code == nil
				and teleport.data.cityId == Cities.DEFAULT,
			`{#Sim.teleports - teleportsBefore} ışınlanma`
		)
	end
	Sim.removePlayer(newcomer)
	Sim.removePlayer(visitor)
	Sim.advance(3)
	check(
		"çıkan oyuncunun garajı kulübeye döndü",
		garageIndex == nil or buildingLevel(garageIndex) == 1,
		tostring(buildingLevel(garageIndex))
	)
	local saved = profiles["u_" .. VISITOR]
	local savedLevels = if saved and type(saved.data.stopLevels) == "table" then saved.data.stopLevels else {}
	check(
		"çıkışta kayıt yazıldı (v6; şehir, rebirth ve durak yükseltmesi korundu)",
		saved ~= nil
			and saved.data.version == 6
			and saved.data.cityId == case.city
			and saved.data.rebirths == 1
			and savedLevels[upgraded] == 3
			and saved.lock == nil,
		saved and `v{tostring(saved.data.version)} {tostring(saved.data.cityId)}`
	)
	Sim.close()
	check("oyuncular ve kapanışta hata yok", #Sim.errors == errorsBefore, Sim.errors[errorsBefore + 1])
	print(string.format("  süre: %.1f gerçek sn", os.clock() - startedAt))
	finish()
end
