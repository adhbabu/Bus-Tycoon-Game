--!strict
-- Gidilebilecek yerlerin kaydı (saf veri + kurallar; Roblox API'si yok, CI testleri de okur).
--
-- Her sunucu tek bir yeri çalıştırır (server/Lib/CityBoot): bir şehir ya da dünya haritası. Oyuncu bir başlangıç şehri
-- seçer (START: Türkiye'nin on şehri, dünya şehirleri ve Avrupa şehirleri). İlk rebirth Avrupa'yı açar: dünya haritasında
-- (WORLD) şehirler durak, otobüsler otoyollarda. Sonraki her rebirth'te oyuncu kilitli bölgelerden birini seçer (REGIONS).
-- Rebirth sonrası oyuncu START + (bir bölge açıksa) dünya haritası arasından nerede oynayacağını seçer.
--
-- Her yerin bir türü (kind) var: "city" (gerçek haritalı şehir; verisi server/Data/<folder>/) ya da "world" (bütün
-- bölgeler tek haritada, gerçek konumlarında; verisi server/RegionData/<bölge>/, Util/RegionLoader üst üste koyar).

export type Kind = "city" | "world"

export type Destination = {
	id: string, -- kayıt anahtarı (Profile.cityId, ReplicatedStorage "CityId" niteliği)
	name: string, -- Türkçe ad
	nameEn: string,
	country: string, -- Türkçe ülke adı
	countryEn: string,
	kind: Kind, -- "city": sokak ölçeğinde şehir; "world": bütün bölgelerin şehirlerarası haritası (tek)
	folder: string, -- veri klasörü: ServerScriptService.Server.Data.<folder> (Meta + parçalar; dünyada "")
}

export type Region = {
	id: string, -- Profile.regions'ta tutulan anahtar
	name: string,
	nameEn: string,
	folder: string, -- veri klasörü: ServerScriptService.Server.RegionData.<folder> (Meta, Graph, Land, Lines)
	order: number, -- dünya haritasındaki sıra (RegionData Meta.order ile aynı)
}

local Cities = {}

--- Varsayılan şehir: herkese açık sunucular bunu çalıştırır; bilinmeyen ya da bozuk kayıt buraya döner.
Cities.DEFAULT = "istanbul"
--- Sunucunun şehri: ReplicatedStorage niteliği (CityBoot yazar, istemci ve ortak City.luau okur).
Cities.ATTRIBUTE = "CityId"
--- Etkin şehrin ortak verisi (Meta modülünün kopyası) ReplicatedStorage'da bu adla durur.
Cities.META_NAME = "CityMeta"
--- Dünya sunucusu: bütün bölgelerin şehirlerarası haritası (tek yer; Lib/CityBoot bölge özetlerini buraya kopyalar).
Cities.WORLD = "world"
Cities.REGION_META_NAME = "RegionMeta" -- ReplicatedStorage'daki bölge özetleri klasörü (dünya sunucusunda)

-- Bütün yerler (sıra: seçim kartlarındaki sıra; önce Türkiye, sonra dünya ve Avrupa şehirleri)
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
		id = "ankara",
		name = "Ankara",
		nameEn = "Ankara",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Ankara",
	},
	{
		id = "izmir",
		name = "İzmir",
		nameEn = "Izmir",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Izmir",
	},
	{
		id = "antalya",
		name = "Antalya",
		nameEn = "Antalya",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Antalya",
	},
	{
		id = "bursa",
		name = "Bursa",
		nameEn = "Bursa",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Bursa",
	},
	{
		id = "konya",
		name = "Konya",
		nameEn = "Konya",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Konya",
	},
	{
		id = "adana",
		name = "Adana",
		nameEn = "Adana",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Adana",
	},
	{
		id = "gaziantep",
		name = "Gaziantep",
		nameEn = "Gaziantep",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Gaziantep",
	},
	{
		id = "kayseri",
		name = "Kayseri",
		nameEn = "Kayseri",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Kayseri",
	},
	{
		id = "samsun",
		name = "Samsun",
		nameEn = "Samsun",
		country = "Türkiye",
		countryEn = "Türkiye",
		kind = "city",
		folder = "Samsun",
	},
	{
		id = "new_york",
		name = "New York",
		nameEn = "New York",
		country = "ABD",
		countryEn = "United States",
		kind = "city",
		folder = "NewYork",
	},
	{
		id = "tokyo",
		name = "Tokyo",
		nameEn = "Tokyo",
		country = "Japonya",
		countryEn = "Japan",
		kind = "city",
		folder = "Tokyo",
	},
	{
		id = "dubai",
		name = "Dubai",
		nameEn = "Dubai",
		country = "Birleşik Arap Emirlikleri",
		countryEn = "United Arab Emirates",
		kind = "city",
		folder = "Dubai",
	},
	{
		id = "rio_de_janeiro",
		name = "Rio de Janeiro",
		nameEn = "Rio de Janeiro",
		country = "Brezilya",
		countryEn = "Brazil",
		kind = "city",
		folder = "RioDeJaneiro",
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
	{
		id = "world",
		name = "Dünya Haritası",
		nameEn = "World Map",
		country = "Şehirlerarası",
		countryEn = "Intercity",
		kind = "world",
		folder = "",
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

--- Yeni oyuncunun seçebileceği başlangıç şehirleri (kayıttaki bütün şehirler, LIST sırasıyla: önce Türkiye). Tek şehir
--- varken seçim kartı kendiliğinden geçilir. (Dondurulmaz: denemeler seçim kartını sınamak için listeyi geçici değiştirir.)
Cities.START = {
	"istanbul",
	"ankara",
	"izmir",
	"antalya",
	"bursa",
	"konya",
	"adana",
	"gaziantep",
	"kayseri",
	"samsun",
	"new_york",
	"tokyo",
	"dubai",
	"rio_de_janeiro",
	"berlin",
	"paris",
	"london",
	"rome",
} :: { string }

--- Rebirth'lerin açtığı şehirlerarası bölgeler (server/RegionData/<folder>/; sıra: dünya haritasındaki sıra). 1. rebirth
--- Avrupa'yı kendiliğinden açar (FIRST_REGION); sonraki her rebirth'te oyuncu kilitli kalanlardan BİRİNİ seçer.
Cities.REGIONS = table.freeze({
	table.freeze({ id = "europe", name = "Avrupa", nameEn = "Europe", folder = "Europe", order = 1 }),
	table.freeze({
		id = "eastern_europe",
		name = "Doğu Avrupa",
		nameEn = "Eastern Europe",
		folder = "EasternEurope",
		order = 2,
	}),
	table.freeze({ id = "china", name = "Çin", nameEn = "China", folder = "China", order = 3 }),
	table.freeze({ id = "japan", name = "Japonya", nameEn = "Japan", folder = "Japan", order = 4 }),
	table.freeze({ id = "america", name = "Kuzey Amerika", nameEn = "North America", folder = "America", order = 5 }),
} :: { Region })

--- İlk rebirth'in kendiliğinden açtığı bölge.
Cities.FIRST_REGION = "europe"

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
		-- bölge seçim kartı aynı adı okur
		local region = Cities.region(id)
		if region then
			return if lang == "en" then region.nameEn else region.name
		end
		return id
	end
	return if lang == "en" then destination.nameEn else destination.name
end

--- Yerin ülkesi (oyuncunun dilinde).
function Cities.country(id: string, lang: string): string
	local destination = byId[id]
	if not destination then
		if Cities.region(id) then
			return if lang == "en" then "New region" else "Yeni bölge"
		end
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

--- Sıradaki rebirth'in kendiliğinden açacağı bölge: Avrupa açık değilse Avrupa, değilse nil (o rebirth'te oyuncu
--- regionChoices'tan birini seçer; seçenek de kalmadıysa yeni bölgeler yakında).
function Cities.nextRegion(unlocked: { string }): Region?
	if table.find(unlocked, Cities.FIRST_REGION) then
		return nil
	end
	return Cities.region(Cities.FIRST_REGION)
end

--- Rebirth sonrası seçilebilecek bölgeler: Avrupa açıksa kilitli kalanlar (REGIONS sırasıyla), değilse boş.
function Cities.regionChoices(unlocked: { string }): { string }
	local list: { string } = {}
	if not table.find(unlocked, Cities.FIRST_REGION) then
		return list
	end
	for _, region in Cities.REGIONS do
		if not table.find(unlocked, region.id) then
			table.insert(list, region.id)
		end
	end
	return list
end

--- Oyuncunun gidebileceği yerler: başlangıç şehirleri + (en az bir bölge açıksa) dünya haritası (sıralı, tekrarsız).
function Cities.available(unlocked: { string }): { string }
	local list: { string } = {}
	for _, id in Cities.START do
		if byId[id] and not table.find(list, id) then
			table.insert(list, id)
		end
	end
	if #unlocked > 0 and byId[Cities.WORLD] then
		table.insert(list, Cities.WORLD)
	end
	return list
end

--- Seçim kartındaki öbek: "turkey" (Türkiye'nin şehirleri), "europe" (Avrupa'nın sokak ölçeğindeki şehirleri),
--- "world" (öteki dünya şehirleri), "intercity" (dünya haritası). Bilinmeyen kimlik "world".
export type Group = "turkey" | "europe" | "world" | "intercity"
Cities.GROUPS = table.freeze({ "turkey", "world", "europe" } :: { Group }) -- kart sırası
local EUROPE_CITIES = table.freeze({ berlin = true, paris = true, london = true, rome = true } :: { [string]: boolean })
function Cities.group(id: string): Group
	local destination = byId[id]
	if not destination then
		return "world"
	end
	if destination.kind == "world" then
		return "intercity"
	elseif destination.country == "Türkiye" then
		return "turkey"
	elseif EUROPE_CITIES[id] then
		return "europe"
	end
	return "world"
end

--- Oyuncu bu yere gidebilir mi (açtığı bölgelere göre)?
function Cities.canVisit(id: unknown, unlocked: { string }): boolean
	if typeof(id) ~= "string" or not byId[id] then
		return false
	end
	return table.find(Cities.available(unlocked), id) ~= nil
end

return Cities
