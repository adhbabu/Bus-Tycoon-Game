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
local TerminalCheck = require("./TerminalCheck")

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
	-- Terminaller (World/WorldDepots): "Terminal" etiketi ve nitelikler; sahipsiz terminal küçük nötr parsel ve küçük
	-- "BOŞ TERMİNAL · FREE TERMINAL" etiketi. Vitrin: altı terminal sahipli, seviye / stil / renk / süslerle (dökümde
	-- görünür, sonra kalkar). Her seviye × stil × bütün süslerde: terminal ≤ 220 parça; 25 koç yeri asfaltta; koçun
	-- boyundan (8 stud) alçak hiçbir bina / süs / avlu parçası koçların park yerine, giriş ve çıkış yoluna (Systems/BusSim)
	-- girmez; süsler binaya ve avlu lambalarına girmez; her parça arsada (giriş yolu dışında).
	local TerminalCatalog, World
	runIn("server", "terminal modülleri", function()
		TerminalCatalog = Sim.require("server", Shared.TerminalCatalog)
		World = Sim.require("server", serverRoot.Systems.World)
	end)
	local CollectionService = game:GetService("CollectionService")
	local Types = Sim.Types
	local function terminal(index)
		return depots and depots:FindFirstChild("Depot" .. index)
	end
	local untagged, badVacant, badSign = 0, 0, 0
	for index = 1, #City.DEPOTS do
		local model = terminal(index)
		if not model then
			continue
		end
		if not CollectionService:HasTag(model, "Terminal") then
			untagged += 1
		end
		local yard = model:FindFirstChild("Yard")
		local lot = yard and yard:FindFirstChild("Lot")
		local parts = 0
		for _, item in model:GetDescendants() do
			if Sim.isA(item.ClassName, "BasePart") then
				parts += 1
			end
		end
		if
			model:GetAttribute("OwnerName") ~= ""
			or Types.typeof(model:GetAttribute("OwnerColor")) ~= "Color3"
			or model:GetAttribute("Level") ~= 1
			or model:GetAttribute("Style") ~= 1
			or model:GetAttribute("Decor") ~= ""
			or model:FindFirstChild("Building") ~= nil
			or not lot
			or model.PrimaryPart ~= lot
			or parts > 8
		then
			badVacant += 1
		end
		local gui = model:FindFirstChild("OwnerSign", true)
		local label = gui and gui:FindFirstChild("OwnerLabel")
		if
			not gui
			or gui.ClassName ~= "BillboardGui"
			or gui.LightInfluence ~= 0
			or gui.Size.X.Scale ~= 0
			or gui.Size.X.Offset > 220
			or not label
			or not string.find(label.Text, "FREE TERMINAL", 1, true)
			or not string.find(label.Text, "BOŞ TERMİNAL", 1, true)
		then
			badSign += 1
		end
	end
	check('terminaller "Terminal" etiketli', untagged == 0, `{untagged} etiketsiz`)
	check(
		"sahipsiz terminal küçük nötr parsel (nitelikler, PrimaryPart)",
		badVacant == 0,
		`{badVacant} terminalde değil`
	)
	check(
		"sahipsiz terminalde küçük iki dilli etiket (ışıktan etkilenmez)",
		badSign == 0,
		`{badSign} terminalde değil`
	)

	-- her seviye × stil, bütün süslerle (terminal 1): parça bütçesi ve yerleşim
	local GROUND = 0.22
	local CLEAR = 8 -- en yüksek koçun boyu (iki katlı ≈ 7,8)
	local COACH_LENGTH, COACH_WIDTH = 24 * 1.4, 3.6 * 1.4
	local PATHS = { gate = 23, lane = City.LANE_OFFSET, side = 2.15, ahead = 3, behind = 6, exitAhead = 2, nodeU = 64 }
	local SIGN = { OwnerSign = true, Accent = true, SignStand = true }
	local allDecor = {}
	for _, item in (if TerminalCatalog then TerminalCatalog.DECOR else {}) do
		table.insert(allDecor, item.key)
	end
	local function survey(index, tag)
		local model = terminal(index)
		local depot = City.depot(index)
		local report = { parts = 0, problems = {}, slots = 0, outside = 0, hits = 0, clash = 0, stray = 0 }
		if not model or not depot then
			table.insert(report.problems, `{tag}: terminal yok`)
			return report
		end
		local toLocal = TerminalCheck.frame(depot)
		local function note(text)
			if #report.problems < 6 then
				table.insert(report.problems, `{tag} {text}`)
			end
		end
		local obstacles, decorBoxes, buildingBoxes = {}, {}, {}
		for _, child in model:GetChildren() do
			for _, box in TerminalCheck.boxes(Sim, child, toLocal, Types.vec3, GROUND) do
				report.parts += 1
				if box.name ~= "Driveway" then
					if
						box.minU < -96.4
						or box.maxU > 25.4
						or math.abs(box.minV) > 50.4
						or math.abs(box.maxV) > 50.4
					then
						report.stray += 1
						note(`{box.name} arsa dışı`)
					end
				end
				if child.Name == "Decor" then
					table.insert(decorBoxes, box)
				elseif child.Name == "Building" and not SIGN[box.name] then
					table.insert(buildingBoxes, box)
				end
				if box.maxY > 0.25 and box.minY < CLEAR and not SIGN[box.name] then
					table.insert(obstacles, box)
				end
			end
		end
		-- koç yerleri asfaltta, koçların yolu engelsiz
		local slots = World.parkingSlots(index)
		report.slots = #slots
		for _, slot in slots do
			local u, v = toLocal(slot.Position.X, slot.Position.Z)
			if u + COACH_LENGTH / 2 > 18 or u - COACH_LENGTH / 2 < -58.5 or math.abs(v) + COACH_WIDTH / 2 > 46.5 then
				report.outside += 1
				note(string.format("koç yeri asfalt dışı (%.1f, %.1f)", u, v))
			end
			local place = { u = u, v = v }
			for _, path in TerminalCheck.paths(place, PATHS) do
				local hits = TerminalCheck.sweep(place, path, obstacles, COACH_LENGTH, COACH_WIDTH, 0.05, 3)
				report.hits += #hits
				for _, name in hits do
					note(string.format("koç (%.0f, %.0f) ↔ %s", u, v, name))
				end
			end
		end
		-- süsler binaya ve avlu lambalarına girmez
		local lamps = {}
		for _, box in obstacles do
			if box.name == "LampPole" or box.name == "LampHead" then
				table.insert(lamps, box)
			end
		end
		for _, box in decorBoxes do
			for _, list in { buildingBoxes, lamps } do
				for _, other in list do
					if TerminalCheck.overlap(box, other, 0.05) then
						report.clash += 1
						note(`{box.name} ↔ {other.name}`)
					end
				end
			end
		end
		return report
	end
	local largest, slotsWrong, outsideSlots, blocked, clashes, strays = 0, 0, 0, 0, 0, 0
	local problems = {}
	if World and TerminalCatalog then
		runIn("server", "terminal yerleşimi", function()
			World.setGarageOwner(1, "Deneme", Types.Color3.fromRGB(240, 120, 60))
			for level = 1, 6 do
				for style = 1, 3 do
					World.setGarageLevel(1, level)
					World.setGarageLook(1, { style = style, decor = allDecor })
					local report = survey(1, `{level}/{style}`)
					largest = math.max(largest, report.parts)
					slotsWrong += if report.slots == 25 then 0 else 1
					outsideSlots += report.outside
					blocked += report.hits
					clashes += report.clash
					strays += report.stray
					for _, text in report.problems do
						if #problems < 8 then
							table.insert(problems, text)
						end
					end
				end
			end
			World.setGarageOwner(1, nil, nil)
			World.setGarageLevel(1, 1)
		end)
	end
	local detail = table.concat(problems, ", ")
	print(`  terminal: en büyük terminal (6. seviye, bütün süsler) {largest} parça`)
	check("terminal ≤ 220 parça (en üst seviye, bütün süsler)", largest > 100 and largest <= 220, `{largest}`)
	check("her terminalde 25 koç yeri", slotsWrong == 0, `{slotsWrong} durumda farklı`)
	check("koç yerleri asfaltta (koç 33,6 × 5,04)", outsideSlots == 0, detail)
	check("koçların park yeri, giriş ve çıkış yolu engelsiz", blocked == 0, detail)
	check("süsler binaya ve lambalara girmiyor", clashes == 0, detail)
	check("terminal arsasında (giriş yolu dışında)", strays == 0, detail)
	local reverted = terminal(1)
	check(
		"boşalan terminal parsele ve varsayılan görünüme döner",
		reverted ~= nil
			and reverted:FindFirstChild("Building") == nil
			and reverted:FindFirstChild("Decor") == nil
			and reverted:GetAttribute("Style") == 1
			and reverted:GetAttribute("OwnerName") == ""
			and reverted:FindFirstChild("OwnerSign", true) ~= nil
	)

	-- vitrin: altı terminal sahipli (dökümde görünür; tools/render_sim.py --at ile çizilir)
	local showcase = {}
	if World and TerminalCatalog then
		runIn("server", "terminal vitrini kuruldu", function()
			local samples = {
				{ level = 6, style = 3, decor = allDecor, color = 1, name = "6 Tarihî, bütün süsler" },
				{ level = 4, style = 2, decor = { "agaclar", "cicekler", "sacak" }, name = "4 Modern" },
				{ level = 1, style = 1, decor = {}, name = "1 Klasik" },
				{ level = 5, style = 1, decor = { "bayraklar", "cesme" }, color = 5, name = "5 Klasik" },
				{ level = 2, style = 3, decor = { "saatkulesi", "agaclar" }, name = "2 Tarihî" },
				{ level = 3, style = 2, decor = { "saatkulesi" }, color = 7, name = "3 Modern" },
			}
			for k, sample in samples do
				local depot = City.DEPOTS[k]
				World.setGarageOwner(depot.index, `Vitrin {depot.index}`, Types.Color3.fromRGB(64, 140, 204))
				World.setGarageLevel(depot.index, sample.level)
				World.setGarageLook(depot.index, {
					color = if sample.color then TerminalCatalog.COLORS[sample.color] else nil,
					style = sample.style,
					decor = sample.decor,
				})
				table.insert(showcase, depot.index)
				print(
					string.format(
						"  terminal vitrini: %s → terminal %d %s (arsa %.1f, %.1f; şehre doğru %.3f, %.3f)",
						sample.name,
						depot.index,
						depot.name,
						depot.plotX,
						depot.plotZ,
						depot.dirX,
						depot.dirZ
					)
				)
			end
		end)
	end
	local ownedOk = 0
	for _, index in showcase do
		local model = terminal(index)
		local building = model and model:FindFirstChild("Building")
		local label = building and building:FindFirstChild("OwnerLabel", true)
		if
			model
			and building
			and model.PrimaryPart
			and model.PrimaryPart:IsDescendantOf(building)
			and model:GetAttribute("OwnerName") == `Vitrin {index}`
			and label
			and label.Text == `Vitrin {index}`
			and model:FindFirstChild("Yard"):FindFirstChild("Lot") == nil
			and model:FindFirstChild("Yard"):FindFirstChild("OwnerSign", true) == nil
		then
			ownedOk += 1
		end
	end
	check(
		"sahipli terminal: avlu, bina, tabelada sahibin adı, PrimaryPart binada",
		ownedOk == #showcase and #showcase == 6,
		`{ownedOk}/{#showcase}`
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
	if World and #showcase > 0 then
		runIn("server", "terminal vitrini kalktı", function()
			for _, index in showcase do
				World.setGarageOwner(index, nil, nil)
				World.setGarageLevel(index, 1)
			end
		end)
	end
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

		-- kilitli bölgeler soluk: kara, şehir lekesi, durak simgesi; kilit tabelası
		local function landColors(region)
			local land = map and map:FindFirstChild("Land")
			local dim, normal = 0, 0
			for _, part in (land and land:GetChildren() or {}) do
				if part:GetAttribute("Region") == region then
					if part.Color == Style.world.locked then
						dim += 1
					elseif part.Color == Style.world.land then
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
		runIn("client", "kamera uzak", function()
			Camera.focusOn(paris.x, paris.z, 10000)
		end)
		Sim.advance(3)
		local far = labelCount()
		runIn("client", "kamera yakın", function()
			Camera.focusOn(paris.x, paris.z, 900)
		end)
		Sim.advance(3)
		local near = labelCount()
		print(`  şehir yazıları: uzakta {far}, yakında {near} / {#City.STOPS}`)
		check(
			"uzakta yalnız büyük şehirlerin yazısı, yakında hepsi",
			far >= 10 and far <= 20 and near == #City.STOPS,
			`{far} / {near}`
		)
		runIn("client", "kamera orta", function()
			Camera.focusOn(paris.x, paris.z, 3600)
		end)
		Sim.advance(2)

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

		-- istemcinin gördüğü dünya (soluk bölgeler, şehir simgeleri): "V" önekli döküm (CI sim-regions-client.txt.gz)
		Dump.parts(Sim, workspace, function(line)
			print("V" .. line)
		end)
		Dump.city(City, function(line)
			print("V" .. line)
		end)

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
			local land = map and map:FindFirstChild("Land")
			local dim = 0
			for _, part in (land and land:GetChildren() or {}) do
				if part:GetAttribute("Region") == "china" and part.Color == Style.world.locked then
					dim += 1
				end
			end
			local locks = workspace:FindFirstChild("ClientRegionLocks")
			local anchor = locks and locks:FindFirstChild("Kilit_china")
			local tag = anchor and anchor:FindFirstChild("KilitTabelasi")
			check(
				"Çin açıldı: kara olağan, kilit tabelası kalktı",
				dim == 0 and tag ~= nil and tag.Enabled == false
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
