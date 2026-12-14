--!strict
-- Dünya: şehri açılışta bir kez kurar (ışık, düz harita zemini ve deniz, yollar, köprüler, garajlar, duraklar,
-- ünlü mekânlar, binalar, ağaçlar) ve diğer sistemlere garaj / durak bilgisini verir. Bütün parçalar
-- workspace.City altında (Roblox arazisi kullanılmaz). Klasörün "Outskirts" niteliği haritanın kenar profilidir
-- (Shared.Util.Outskirts): istemci haritanın çevresine kenar halkasını bundan kurar. Her aşama kendi pcall'ında:
-- biri bozulursa ötekiler yine kurulur. Son aşama "maket" boyamasıdır: simgeler, ağaçlar ve garajlar soluk
-- tonlara çekilir (Style.mute), sıradan yapılar kâğıt tonuna %60 (Style.buildingTint: hafif pastel renk kalır);
-- sahnede canlı renk hatlara ve otobüslere kalır. Klasör kurulum bitince dünyaya
-- girer (boşta kurmak hızlıdır); kurulum birkaç kare beklediği için init() bekleyebilir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local City = require(ReplicatedStorage.Shared.City)
local Outskirts = require(ReplicatedStorage.Shared.Util.Outskirts)
local Style = require(ReplicatedStorage.Shared.Style)
local CityStore = require(script.Parent.Parent.Lib.CityStore)

local WorldFolder = script.Parent.Parent.World
local Atmosphere = require(WorldFolder.Atmosphere)
local Bridges = require(WorldFolder.Bridges)
local Roads = require(WorldFolder.Roads)
local TerminalPlan = require(WorldFolder.TerminalPlan)
local Terrain = require(WorldFolder.Terrain)

-- Süs kurucularının sözleşmesi (World/Depots, Stops, Landmarks, Buildings, Trees): aşamasında ada göre yüklenir.
type Builder = { build: (parent: Instance) -> () }
type StopsModule = { build: (parent: Instance) -> (), model: (stopId: string) -> Model? }
type DepotsModule = {
	build: (parent: Instance) -> (),
	parkingSlots: (index: number) -> { CFrame },
	setOwner: (index: number, ownerName: string?, color: Color3?) -> (),
	setLevel: (index: number, level: number) -> (),
	setLook: (index: number, look: GarageLook) -> (),
	markPainted: () -> (),
}
-- Terminalin görünümü (Lib/WorldApi.GarageLook ile aynı)
type GarageLook = { color: Color3?, style: number, decor: { string } }

local MUTED = { "Bridges", "Depots", "Stops", "Landmarks", "Buildings", "Trees" } -- maket boyası alan klasörler
local KEEP_COLOR = { Ring = true, Plaza = true } -- durak simgesi (Style renkleriyle kurulur)

-- Maket boyası: renkleri soluklaştırır, parlayan / cam malzemeyi düz yapar, ışıkları söndürür (gece yok)
-- Sıradan yapılar Style.mute yerine yalnız kâğıt tonuna çekilir (Style.buildingTint): duvarlar soluk pastel, çatılar
-- yumuşak kiremit / deniz yeşili kalır ama krem haritada sakin görünür; hat şeritleri yine öne çıkar.
local TINTED: { [string]: boolean } = { Buildings = true }

local function maquette(city: Instance)
	for _, name in MUTED do
		local folder = city:FindFirstChild(name)
		if not folder then
			continue
		end
		local tinted = TINTED[name] == true
		for _, descendant in folder:GetDescendants() do
			if descendant:IsA("BasePart") then
				if not KEEP_COLOR[descendant.Name] then
					local color = descendant.Color
					descendant.Color = if tinted then Style.buildingTint(color) else Style.mute(color)
				end
				local material = descendant.Material
				if material == Enum.Material.Neon or material == Enum.Material.Glass then
					descendant.Material = Enum.Material.SmoothPlastic
				end
			elseif descendant:IsA("Light") then
				descendant.Enabled = false
			end
		end
	end
end

local World = {}

local state = 0 -- 0 kurulmadı, 1 kuruluyor, 2 hazır
local buildThread: thread? = nil
local cityFolder: Folder? = nil
local depots: DepotsModule? = nil
local stops: StopsModule? = nil
local timings: { string } = {}

local function builder(name: string): any
	local module = WorldFolder:FindFirstChild(name)
	assert(module and module:IsA("ModuleScript"), `kurucu modül yok: World/{name}`)
	return (require :: any)(module)
end

-- Bir kurulum aşaması: hata aşamada kalır (uyarı yazılır), süresi özet satırına eklenir.
local function stage(name: string, run: () -> ())
	local started = os.clock()
	local ok, err = pcall(function(): boolean
		run()
		return true
	end)
	if not ok then
		warn(`[World] {name} aşaması başarısız: {tostring(err)}`)
	end
	local seconds = string.format("%.2f", os.clock() - started)
	table.insert(timings, `{name} {seconds}`)
end

-- Kurulumu bitirir: klasör dünyaya girer, parça sayısı ve aşama süreleri yazılır.
local function finish(city: Folder, started: number)
	city.Parent = Workspace
	cityFolder = city
	state = 2

	local parts = 0
	for _, descendant in city:GetDescendants() do
		if descendant:IsA("BasePart") then
			parts += 1
		end
	end
	local seconds = string.format("%.2f", os.clock() - started)
	local detail = table.concat(timings, ", ")
	print(`[World] şehir kuruldu: {seconds} sn, {parts} parça ({detail})`)
end

--- Bütün şehri kurar; bitene kadar bekleyebilir. İkinci çağrı bir şey yapmaz (kurulum sürüyorsa bitmesini bekler).
function World.init()
	if state == 2 then
		return
	end
	if state == 1 then
		-- kurulumun kendi içinden gelen çağrı beklemez; başka iş parçacığı kurulumun bitmesini bekler
		while state ~= 2 and coroutine.running() ~= buildThread do
			task.wait()
		end
		return
	end
	state = 1
	buildThread = coroutine.running()
	local started = os.clock()

	local old = Workspace:FindFirstChild("City")
	if old then
		old:Destroy()
	end
	local city = Instance.new("Folder")
	city.Name = "City"

	stage("Atmosphere", Atmosphere.apply)
	if City.IS_WORLD then
		-- dünya haritası: sade harita (World/WorldMap: deniz, kara, sınırlar, otoyollar, şehirler) ve sade garajlar
		stage("WorldMap", function()
			local module = builder("WorldMap") :: StopsModule
			stops = module
			module.build(city)
		end)
		stage("Depots", function()
			local module = builder("WorldDepots") :: DepotsModule
			depots = module
			module.build(city)
		end)
		finish(city, started)
		return
	end
	stage("Terrain", function()
		Terrain.build(city)
	end)
	stage("Roads", function()
		Roads.build(city)
	end)
	stage("Bridges", function()
		Bridges.build(city)
	end)
	stage("Outskirts", function()
		local grid = { cols = City.COLS, rows = City.ROWS, cell = City.CELL, minX = City.MIN_X, minZ = City.MIN_Z }
		local profile = Outskirts.profile(CityStore.land(), CityStore.buildings(), CityStore.graph(), grid)
		city:SetAttribute(Outskirts.ATTRIBUTE, Outskirts.encode(profile))
	end)
	stage("Depots", function()
		local module = builder("Depots") :: DepotsModule
		depots = module
		module.build(city)
	end)
	stage("Stops", function()
		local module = builder("Stops") :: StopsModule
		stops = module
		module.build(city)
	end)
	for _, name in { "Landmarks", "Buildings", "Trees" } do
		stage(name, function()
			local module = builder(name) :: Builder
			module.build(city)
		end)
	end
	stage("Style", function()
		maquette(city)
		local module = depots
		if module then
			module.markPainted() -- sonradan büyüyen garaj binaları renklerini kendileri soluklaştırır
		end
	end)

	finish(city, started)
end

-- Yedek park yerleri (Depots yoksa ya da bozuksa): kurucuyla aynı düzen (World/TerminalPlan), burunlar yola dönük,
-- ön sıra yola en yakın.
local function fallbackSlots(index: number): { CFrame }
	local depot = City.depot(index) or City.DEPOTS[1]
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local facing = if length > 1e-3
		then Vector3.new(depot.dirX / length, 0, depot.dirZ / length)
		else Vector3.new(0, 0, -1)
	local slots: { CFrame } = {}
	for _, point in TerminalPlan.slotPositions(depot.plotX, depot.plotZ, depot.dirX, depot.dirZ, City.IS_WORLD) do
		local position = Vector3.new(point.x, City.ROAD_Y, point.z)
		table.insert(slots, CFrame.lookAt(position, position + facing))
	end
	return slots
end

--- Garajdaki 25 park yeri (ön sıralar önce). Konum otobüsün taban ortası (Y = City.ROAD_Y), LookVector yola bakar.
function World.parkingSlots(index: number): { CFrame }
	World.init()
	local module = depots
	if module then
		local ok, slots = pcall(module.parkingSlots, index)
		if ok and typeof(slots) == "table" and #slots > 0 then
			return slots :: { CFrame }
		end
		warn(`[World] Depots.parkingSlots({index}) okunamadı, yedek park yerleri kullanılıyor`)
	end
	return fallbackSlots(index)
end

--- Garaj tabelası (ownerName yoksa "BOŞ GARAJ · FREE GARAGE") ve vurgu rengi.
function World.setGarageOwner(index: number, ownerName: string?, color: Color3?)
	World.init()
	local module = depots
	if not module then
		return
	end
	local setOwner = module.setOwner
	local ok, err = pcall(function(): boolean
		setOwner(index, ownerName, color)
		return true
	end)
	if not ok then
		warn(`[World] Depots.setOwner({index}) başarısız: {tostring(err)}`)
	end
end

--- Garaj binasının seviyesi (Config.GARAGE_LEVELS sırası; boş garaj 1).
function World.setGarageLevel(index: number, level: number)
	World.init()
	local module = depots
	if not module then
		return
	end
	local setLevel = module.setLevel
	local ok, err = pcall(function(): boolean
		setLevel(index, level)
		return true
	end)
	if not ok then
		warn(`[World] Depots.setLevel({index}, {level}) başarısız: {tostring(err)}`)
	end
end

--- Terminalin görünümü (renk, cephe stili, süsler; Shared/TerminalCatalog): kurucu (şehirde World/Depots, dünyada
--- World/WorldDepots) doğrular ve uygular. Stil ya da süs değişince yalnız bina ve süsler yeniden kurulur, yalnız
--- renk değişince boyanır; aynı görünüm bir şey değiştirmez. Hata olursa uyarır, oyunu durdurmaz.
function World.setGarageLook(index: number, look: GarageLook)
	World.init()
	local module = depots
	if not module then
		return
	end
	local setLook = module.setLook
	local ok, err = pcall(function(): boolean
		setLook(index, look)
		return true
	end)
	if not ok then
		warn(`[World] Depots.setLook({index}) başarısız: {tostring(err)}`)
	end
end

--- Durağın modeli (sunucu "Waiting" niteliğini bunun üstüne yazar); bilinmeyen durakta nil.
function World.stopModel(stopId: string): Model?
	World.init()
	local module = stops
	if module then
		local ok, model = pcall(module.model, stopId)
		if ok then
			return model
		end
	end
	-- yedek: kurulmuş klasörden ada göre
	local city = cityFolder
	local folder = if city then city:FindFirstChild("Stops") else nil
	local found = if folder then folder:FindFirstChild(stopId) else nil
	if found and found:IsA("Model") then
		return found :: Model
	end
	return nil
end

return World
