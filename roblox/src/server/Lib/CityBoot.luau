--!strict
-- Sunucunun şehri: açılışta, hiçbir sistem şehir verisini istemeden ÖNCE bir kez seçilir (init.server.luau). "Şehir"
-- burada bir yerdir: sokak ölçeğinde bir şehir ya da dünya haritası (Cities.WORLD: bütün bölgeler, ayrılmış sunucuda).
--   - Herkese açık sunucu (PrivateServerId boş ya da sahibi olan özel sunucu): Cities.DEFAULT (İstanbul).
--     Studio'da ServerStorage'ın "DevCityId" niteliği başka şehri açtırabilir (yalnız deneme).
--   - Ayrılmış sunucu (Travel ayırır): şehri DataStore kaydından okunur ("ps_<PrivateServerId>", birkaç deneme);
--     kayıt yoksa ilk gelen oyuncunun TeleportData'sından (doğrulanır), o da yoksa varsayılan şehir.
-- Seçilen şehrin özet modülü (Data/<Şehir>/Meta) ReplicatedStorage'a "CityMeta" adıyla kopyalanır, sonra
-- ReplicatedStorage'ın "CityId" niteliği yazılır: ortak City.luau bunu bekler. Öteki şehirlerin verisi
-- ServerScriptService'te kalır, istemciye gitmez.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Cities = require(ReplicatedStorage.Shared.Cities)
local Matchmaking = require(ReplicatedStorage.Shared.Util.Matchmaking)

export type Source = "public" | "studio" | "record" | "teleport" | "fallback"

export type Info = {
	id: string, -- şehir (Cities kimliği)
	source: Source, -- nereden öğrenildi
	reserved: boolean, -- ayrılmış (Travel'in açtığı) sunucu mu
	privateId: string, -- game.PrivateServerId ("" herkese açık)
	code: string?, -- ayrılmış sunucunun giriş kodu (kayıttan; nabız ve eşleştirme için)
}

local CityBoot = {}

CityBoot.STORE_NAME = "OtobusImparatoru_servers"
CityBoot.DEV_ATTRIBUTE = "DevCityId"

local RECORD_ATTEMPTS = 4
local JOIN_WAIT = 20 -- kayıt yoksa ilk oyuncuyu bu kadar saniye bekler
local JOIN_POLL = 0.5

local info: Info? = nil

-- Sunucunun çalıştırabileceği yer: bir şehir ya da dünya haritası (Cities.WORLD)
local function isCity(id: string): boolean
	local destination = Cities.get(id)
	return destination ~= nil and (destination.kind == "city" or destination.kind == "world")
end

-- Dünya haritası: bütün bölgelerin özeti (RegionData/<Bölge>/Meta) ReplicatedStorage.RegionMeta altına kopyalanır
-- (ortak City.luau duraklarını, garajlarını ve sınırlarını onlardan hesaplar); Graph/Land/Lines parçaları sunucuda kalır.
local function publishWorld(): boolean
	local regionRoot = script.Parent.Parent:FindFirstChild("RegionData")
	if not regionRoot then
		warn("[CityBoot] dünya: bölge verisi yok")
		return false
	end
	local folder = Instance.new("Folder")
	folder.Name = Cities.REGION_META_NAME
	for _, region in Cities.REGIONS do
		local regionFolder = regionRoot:FindFirstChild(region.folder)
		local meta = regionFolder and regionFolder:FindFirstChild("Meta")
		if not meta or not meta:IsA("ModuleScript") then
			warn(`[CityBoot] dünya: {region.id} bölgesinin özeti yok`)
			folder:Destroy()
			return false
		end
		local copy = meta:Clone()
		copy.Name = region.folder
		copy.Parent = folder
	end
	local old = ReplicatedStorage:FindFirstChild(Cities.REGION_META_NAME)
	if old then
		old:Destroy()
	end
	folder.Parent = ReplicatedStorage
	ReplicatedStorage:SetAttribute(Cities.ATTRIBUTE, Cities.WORLD)
	return true
end

-- DataStore'daki sunucu kaydı (birkaç deneme; okunamazsa nil)
local function readRecord(privateId: string): Matchmaking.Record?
	local ok, store = pcall(function(): DataStore
		return DataStoreService:GetDataStore(CityBoot.STORE_NAME)
	end)
	if not ok then
		warn(`[CityBoot] sunucu kaydı deposu açılamadı: {store}`)
		return nil
	end
	for attempt = 1, RECORD_ATTEMPTS do
		local readOk, raw = pcall(function(): any
			return store:GetAsync(Matchmaking.recordKey(privateId))
		end)
		if readOk then
			local record = Matchmaking.readRecord(raw, isCity)
			if record then
				return record
			end
			if raw == nil and attempt < RECORD_ATTEMPTS then
				-- kayıt yazılırken oyuncu ondan önce gelmiş olabilir: kısa bekleyip yeniden bak
				task.wait(Matchmaking.backoff(attempt))
				continue
			end
			warn("[CityBoot] sunucu kaydı geçersiz ya da yok")
			return nil
		end
		warn(`[CityBoot] sunucu kaydı okunamadı ({attempt}/{RECORD_ATTEMPTS}): {raw}`)
		if attempt < RECORD_ATTEMPTS then
			task.wait(Matchmaking.backoff(attempt))
		end
	end
	return nil
end

-- İlk gelen oyuncunun TeleportData'sındaki şehir (yalnız kayıt okunamazsa). TeleportData istemciden geçer: yalnız
-- bu oyunun kendi yerinden (SourcePlaceId) gelen ışınlanmanınki okunur.
local function teleportCity(): string?
	for _ = 1, math.ceil(JOIN_WAIT / JOIN_POLL) do
		for _, player in Players:GetPlayers() do
			local ok, joinData = pcall(function(): any
				return player:GetJoinData()
			end)
			if ok and typeof(joinData) == "table" and joinData.SourcePlaceId == game.PlaceId then
				local city = Matchmaking.teleportCity(joinData.TeleportData, isCity)
				if city then
					return city
				end
			end
		end
		task.wait(JOIN_POLL)
	end
	return nil
end

-- Şehrin özet modülünü istemcinin okuyacağı yere koyar ve niteliği yazar
local function publish(id: string): boolean
	local destination = Cities.get(id)
	if not destination then
		return false
	end
	if destination.kind == "world" then
		return publishWorld()
	end
	local dataRoot = script.Parent.Parent:WaitForChild("Data")
	local folder = dataRoot:FindFirstChild(destination.folder)
	local meta = folder and folder:FindFirstChild("Meta")
	if not meta or not meta:IsA("ModuleScript") then
		warn(`[CityBoot] {id}: şehir verisi yok`)
		return false
	end
	local old = ReplicatedStorage:FindFirstChild(Cities.META_NAME)
	if old then
		old:Destroy()
	end
	local copy = meta:Clone()
	copy.Name = Cities.META_NAME
	copy.Parent = ReplicatedStorage
	ReplicatedStorage:SetAttribute(Cities.ATTRIBUTE, id)
	return true
end

--- Şehri seçer ve yayımlar (bir kez; sonraki çağrılar aynı bilgiyi döndürür).
function CityBoot.run(): Info
	local current = info
	if current then
		return current
	end
	local privateId = game.PrivateServerId
	local reserved = privateId ~= "" and game.PrivateServerOwnerId == 0
	local result: Info = { id = Cities.DEFAULT, source = "public", reserved = reserved, privateId = privateId }
	if reserved then
		local record = readRecord(privateId)
		if record then
			result.id = record.city
			result.code = record.code
			result.source = "record"
		else
			local city = teleportCity()
			if city then
				result.id = city
				result.source = "teleport"
			else
				result.source = "fallback"
			end
		end
	elseif RunService:IsStudio() then
		local dev = ServerStorage:GetAttribute(CityBoot.DEV_ATTRIBUTE)
		if typeof(dev) == "string" and isCity(dev) then
			result.id = dev
			result.source = "studio"
		end
	end
	if not publish(result.id) then
		result.id = Cities.DEFAULT
		result.source = "fallback"
		assert(publish(result.id), "varsayılan şehrin verisi yok")
	end
	info = result
	print(`[CityBoot] şehir: {result.id} ({result.source}{if reserved then ", ayrılmış sunucu" else ""})`)
	return result
end

--- Seçilmiş şehrin bilgisi (run çağrılmadıysa çağırır).
function CityBoot.info(): Info
	return info or CityBoot.run()
end

return CityBoot
