--!strict
-- Gidilebilecek yerlerin kaydı (saf veri + kurallar; Roblox API'si yok, CI testleri de okur).
--
-- Her sunucu tek bir şehri çalıştırır (server/Lib/CityBoot). Oyuncu bir başlangıç şehri seçer (START); ilk
-- rebirth dünyasını Avrupa'ya açar, sonraki her rebirth sıradaki bölgeyi (REGIONS) açar. Rebirth sonrası oyuncu
-- START + açtığı bölgelerin yerleri arasından bir sonraki durağını seçer ve oraya gider.
--
-- Kayıt geneldir: her yerin bir türü (kind) var. Bugün bütün yerler "city" (gerçek haritalı şehir; verisi
-- server/Data/<folder>/); ileride "region" (şehirler arası bölge haritası) aynı kayda eklenir.

export type Kind = "city" | "region"

export type Destination = {
	id: string, -- kayıt anahtarı (Profile.cityId, ReplicatedStorage "CityId" niteliği)
	name: string, -- Türkçe ad
	nameEn: string,
	country: string, -- Türkçe ülke adı
	countryEn: string,
	kind: Kind,
	folder: string, -- veri klasörü: ServerScriptService.Server.Data.<folder> (Meta + parçalar)
}

export type Region = {
	id: string, -- Profile.regions'ta tutulan anahtar
	name: string,
	nameEn: string,
	destinations: { string }, -- bölgenin açtığı yerler (Destination.id)
}

local Cities = {}

--- Varsayılan şehir: herkese açık sunucular bunu çalıştırır; bilinmeyen ya da bozuk kayıt buraya döner.
Cities.DEFAULT = "istanbul"
--- Sunucunun şehri: ReplicatedStorage niteliği (CityBoot yazar, istemci ve ortak City.luau okur).
Cities.ATTRIBUTE = "CityId"
--- Etkin şehrin ortak verisi (Meta modülünün kopyası) ReplicatedStorage'da bu adla durur.
Cities.META_NAME = "CityMeta"

-- Bütün yerler (sıra: seçim kartlarındaki sıra)
local LIST: { Destination } = {
	{
		id = "istanbul",
		name = "İstanbul",
		nameEn = "Istanbul",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Istanbul",
	},
	{
		id = "berlin",
		name = "Berlin",
		nameEn = "Berlin",
		country = "Almanya",
		countryEn = "Germany",
		kind = "city",
		folder = "Berlin",
	},
	{
		id = "paris",
		name = "Paris",
		nameEn = "Paris",
		country = "Fransa",
		countryEn = "France",
		kind = "city",
		folder = "Paris",
	},
	{
		id = "london",
		name = "Londra",
		nameEn = "London",
		country = "Birleşik Krallık",
		countryEn = "United Kingdom",
		kind = "city",
		folder = "London",
	},
	{
		id = "rome",
		name = "Roma",
		nameEn = "Rome",
		country = "İtalya",
		countryEn = "Italy",
		kind = "city",
		folder = "Rome",
	},
}
for _, destination in LIST do
	table.freeze(destination)
end
Cities.LIST = table.freeze(LIST)

local byId: { [string]: Destination } = {}
for _, destination in LIST do
	byId[destination.id] = destination
end

--- Yeni oyuncunun seçebileceği başlangıç şehirleri. Tek şehir varken seçim kartı kendiliğinden geçilir.
--- (Dondurulmaz: deneme senaryosu seçim kartını sınamak için bir şehir ekleyebilir.)
Cities.START = { "istanbul" } :: { string }

--- Rebirth'lerin sırayla açtığı bölgeler: 1. rebirth Avrupa'yı açar, sonraki her rebirth bir sonrakini.
Cities.REGIONS = table.freeze({
	table.freeze({
		id = "europe",
		name = "Avrupa",
		nameEn = "Europe",
		destinations = table.freeze({ "berlin", "paris", "london", "rome" }),
	}),
} :: { Region })

--- Kayıttaki yer (bilinmeyen ya da geçersiz kimlikte nil).
function Cities.get(id: unknown): Destination?
	if typeof(id) ~= "string" then
		return nil
	end
	return byId[id]
end

--- Yerin oyuncunun dilindeki adı ("en" İngilizce, öteki her şey Türkçe). Bilinmeyen kimlik olduğu gibi döner.
function Cities.name(id: string, lang: string): string
	local destination = byId[id]
	if not destination then
		return id
	end
	return if lang == "en" then destination.nameEn else destination.name
end

--- Yerin ülkesi (oyuncunun dilinde).
function Cities.country(id: string, lang: string): string
	local destination = byId[id]
	if not destination then
		return ""
	end
	return if lang == "en" then destination.countryEn else destination.country
end

--- Bölge (kimliğiyle).
function Cities.region(id: unknown): Region?
	if typeof(id) ~= "string" then
		return nil
	end
	for _, region in Cities.REGIONS do
		if region.id == id then
			return region
		end
	end
	return nil
end

--- Bölgenin oyuncunun dilindeki adı.
function Cities.regionName(id: string, lang: string): string
	local region = Cities.region(id)
	if not region then
		return id
	end
	return if lang == "en" then region.nameEn else region.name
end

--- Yerin bağlı olduğu bölge (başlangıç şehri hiçbir bölgeye bağlı değilse nil).
function Cities.regionOf(id: string): Region?
	for _, region in Cities.REGIONS do
		if table.find(region.destinations, id) then
			return region
		end
	end
	return nil
end

--- Başlangıç şehri mi?
function Cities.isStart(id: unknown): boolean
	return typeof(id) == "string" and byId[id] ~= nil and table.find(Cities.START, id) ~= nil
end

--- Kayıttan gelen açılmış bölge listesini temizler: bilinen bölgeler, REGIONS sırasıyla, tekrarsız.
function Cities.sanitizeRegions(raw: unknown): { string }
	local list: { string } = {}
	if typeof(raw) ~= "table" then
		return list
	end
	local seen: { [string]: boolean } = {}
	for _, value in raw :: { any } do
		if typeof(value) == "string" then
			seen[value] = true
		end
	end
	for _, region in Cities.REGIONS do
		if seen[region.id] then
			table.insert(list, region.id)
		end
	end
	return list
end

--- Sıradaki rebirth'in açacağı bölge (hepsi açıksa nil: yeni bölgeler yakında).
function Cities.nextRegion(unlocked: { string }): Region?
	for _, region in Cities.REGIONS do
		if not table.find(unlocked, region.id) then
			return region
		end
	end
	return nil
end

--- Oyuncunun gidebileceği yerler: başlangıç şehirleri + açtığı bölgelerin yerleri (sıralı, tekrarsız).
function Cities.available(unlocked: { string }): { string }
	local list: { string } = {}
	for _, id in Cities.START do
		if byId[id] and not table.find(list, id) then
			table.insert(list, id)
		end
	end
	for _, region in Cities.REGIONS do
		if table.find(unlocked, region.id) then
			for _, id in region.destinations do
				if byId[id] and not table.find(list, id) then
					table.insert(list, id)
				end
			end
		end
	end
	return list
end

--- Oyuncu bu yere gidebilir mi (açtığı bölgelere göre)?
function Cities.canVisit(id: unknown, unlocked: { string }): boolean
	if typeof(id) ~= "string" or not byId[id] then
		return false
	end
	return table.find(Cities.available(unlocked), id) ~= nil
end

return Cities
