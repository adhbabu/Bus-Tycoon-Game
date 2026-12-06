--!strict
-- Sunucunun oyuncuya gönderdiği bildirim metinleri (Türkçe). {ad} yer tutucuları Strings.fill ile doldurulur.
-- Arayüzün kendi metinleri istemcide (client/Ui/Text.luau).

local Strings = {
	Welcome = "Otobüs İmparatoru'na hoş geldin! Garajın: {garage}. Galeriden ilk dolmuşunu al.",
	WelcomeBack = "Tekrar hoş geldin! Filon garajında seni bekliyor.",
	NoGarage = "Bu sunucuda boş garaj kalmadı. Başka bir sunucuya katılmayı dene.",
	DataLoadFailed = "Kaydın yüklenemedi. Lütfen birazdan yeniden katıl.",
	DataLocked = "Kaydın başka bir sunucuda hâlâ kaydediliyor. Birazdan yeniden katıl.",

	NotEnoughMoney = "Yeterli paran yok: {cost} gerekiyor.",
	GarageFull = "Garajın dolu. Garajı büyüt ya da bir aracı sat.",
	BusBought = "{name} garajına geldi!",
	BusSold = "{name} satıldı: +{amount}",
	NeedPass = "Bu araç için “{pass}” geçişi gerekiyor.",

	LineCreated = "Yeni hat açıldı: {a} – {b} (ruhsat {fee})",
	LineDeleted = "Hat kapatıldı; araçları garaja döndü.",
	LineExists = "Bu iki durak arasında zaten hattın var.",
	LineSameStop = "İki farklı durak seç.",
	TooManyLines = "En çok {max} hat açabilirsin.",
	BusAssigned = "{name}, {line} hattına çıktı.",
	BusUnassigned = "{name} garaja dönüyor.",

	GarageUpgraded = "Garaj {level}. seviyeye çıktı: {slots} park yeri!",
	GarageMaxed = "Garajın en üst seviyede.",

	PassThanks = "Teşekkürler! “{pass}” etkin.",
}

--- "{ad}" yer tutucularını doldurur: Strings.fill(Strings.BusBought, { name = "Dolmuş" }).
function Strings.fill(template: string, values: { [string]: string | number }): string
	return (
		string.gsub(template, "{(%w+)}", function(key: string): string
			local value = values[key]
			return if value ~= nil then tostring(value) else "{" .. key .. "}"
		end)
	)
end

return Strings
