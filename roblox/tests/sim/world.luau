--!nocheck
-- Dünya haritası sunucusu açılış denemesi (tests/sim/boot.luau "world" durumu): oyunun sunucu kodunu sahte Roblox
-- üstünde dünya sunucusu (kind "world") olarak çalıştırır. Beş bölge (RegionData) üst üste kurulur; şehirler durak.
-- Denetimler: açılış hatasız; CityId "world" ve istemciye yalnız bölge özetleri (RegionMeta) gider; dünya çizimi
-- (deniz, kara, sınırlar, otoyollar, şehirler, 16 garaj) parça bütçesinde; açık dünya sunucuları listesinde nabız;
-- Avrupa'yı açmış oyuncu yerleşir (garajı Avrupa'da), şehir otobüsü alamaz, koç alır, Paris–Berlin hattını açar ve
-- seferden kazanır; kilitli bölgenin şehrine hat açılamaz; rebirth'te bölge seçer (ChooseRegion), sonra dünya
-- haritasını seçip burada sürer; çıkışta v6 kayıt (şehir "world", bölgeler) yazılır.
-- Parça dökümü "W" önekli satırlarla basılır (resim: tools/render_sim.py; CI sim-regions.txt.gz).

local Sim = require("./Roblox")
local Dump = require("./Dump")
local tree = require("./gen/tree")

local PART_BUDGET = 45000 -- dünya haritasının parça sınırı (şehrin 56 000'inin altında)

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
	local VISITOR = 3101
	profiles["u_" .. VISITOR] = {
		data = {
			version = 6,
			money = 200000,
			totalEarned = 1500000,
			garageLevel = 3,
			stopLevels = {},
			nextId = 1,
			tutorial = "done",
			buses = {},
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
		for _, layer in { "Sea", "Land", "Borders", "Roads" } do
			local folder = map:FindFirstChild(layer)
			local count = if folder then #folder:GetChildren() else 0
			print(`  {layer}: {count} parça`)
			check(`{layer} katmanı kuruldu`, count > 0)
		end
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
	check("açık dünya sunucuları listesinde nabız var", entry ~= nil and entry.value.code == code, entry and "var")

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

	-- Rebirth (Avrupa zaten açık): oyuncu kilitli bölgelerden birini seçer, sonra dünya haritasında sürer
	if home and remotes and Progress then
		home.runEarned = 10 ^ 9
		Sim.fireServerAs(visitor, remotes:FindFirstChild("Rebirth"))
		Sim.advance(2)
		check(
			"rebirth sonrası bölge seçimi bekleniyor",
			home.rebirths == 2 and home.pick == "region" and not PlayerData.isSettled(visitor),
			`{home.rebirths} {home.pick}`
		)
		Sim.fireServerAs(visitor, remotes:FindFirstChild("ChooseRegion"), "europe")
		Sim.advance(1)
		check("açık bölge yeniden seçilemez", home.pick == "region" and #home.regions == 1)
		Sim.fireServerAs(visitor, remotes:FindFirstChild("ChooseRegion"), "china")
		Sim.advance(1)
		check(
			"Çin seçildi",
			home.pick == "travel" and table.concat(home.regions, ",") == "europe,china",
			table.concat(home.regions, ",")
		)
		Sim.fireServerAs(visitor, remotes:FindFirstChild("ChooseCity"), "world")
		Sim.advance(3)
		check(
			"dünya haritası seçildi, burada sürüyor",
			home.pick == "none" and home.cityId == "world" and PlayerData.isSettled(visitor),
			`{home.pick} {home.cityId}`
		)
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
