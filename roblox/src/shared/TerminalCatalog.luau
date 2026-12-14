--!strict
-- "Terminalim" kataloğu (ortak sözleşme): oyuncunun terminalinde (garaj binası; şehirde ve dünya haritasında aynı
-- terminal) seçebileceği renkler, cephe stilleri ve bir kez satın alınan süsler. Sunucu (Systems/Terminal) seçimi bu
-- listeye göre doğrular; yapıyı World/TerminalBuilding kurar; istemci paneli (Ui/TerminalPanel) bu listeyi gösterir.
-- Anahtarlar kalıcıdır (kayıtta saklanır): değiştirilmez, yalnız sona yeni öğe eklenir.
--
--   COLORS : renk 1..#COLORS (kayıtta 0 = otomatik: garajın sırasına göre Systems/Garages'ın rengi)
--   STYLES : cephe stili 1..#STYLES (kayıtta 0 ya da geçersiz = 1, Klasik); yalnız boya ve süs çizgisi değişir
--   DECOR  : süs anahtarı → ad ve bedel ($, oyun parası). Bir kez alınır, rebirth'te gitmez.

export type Style = { key: string, nameTr: string, nameEn: string }
export type Decor = { key: string, nameTr: string, nameEn: string, cost: number }

local TerminalCatalog = {}

TerminalCatalog.COLORS = table.freeze({
	Color3.fromRGB(231, 76, 60),
	Color3.fromRGB(52, 152, 219),
	Color3.fromRGB(46, 204, 113),
	Color3.fromRGB(241, 196, 15),
	Color3.fromRGB(155, 89, 182),
	Color3.fromRGB(230, 126, 34),
	Color3.fromRGB(26, 188, 156),
	Color3.fromRGB(236, 112, 160),
	Color3.fromRGB(192, 57, 43),
	Color3.fromRGB(41, 128, 185),
	Color3.fromRGB(39, 174, 96),
	Color3.fromRGB(214, 162, 46),
} :: { Color3 })

TerminalCatalog.STYLES = table.freeze({
	table.freeze({ key = "klasik", nameTr = "Klasik", nameEn = "Classic" }),
	table.freeze({ key = "modern", nameTr = "Modern", nameEn = "Modern" }),
	table.freeze({ key = "tarihi", nameTr = "Tarihî", nameEn = "Heritage" }),
} :: { Style })

TerminalCatalog.DECOR = table.freeze({
	table.freeze({ key = "agaclar", nameTr = "Ağaçlar", nameEn = "Trees", cost = 2000 }),
	table.freeze({ key = "cicekler", nameTr = "Çiçek tarhları", nameEn = "Flower beds", cost = 3500 }),
	table.freeze({ key = "bayraklar", nameTr = "Bayraklar", nameEn = "Flags", cost = 6000 }),
	table.freeze({ key = "cesme", nameTr = "Çeşme", nameEn = "Fountain", cost = 12000 }),
	table.freeze({ key = "sacak", nameTr = "Bekleme saçağı", nameEn = "Waiting canopy", cost = 25000 }),
	table.freeze({ key = "saatkulesi", nameTr = "Saat kulesi", nameEn = "Clock tower", cost = 50000 }),
} :: { Decor })

--- Kayıttaki renk numarasının rengi; 0 ya da geçersizse nil (otomatik renk kullanılır).
function TerminalCatalog.color(index: number): Color3?
	if typeof(index) ~= "number" or index ~= index then
		return nil
	end
	return TerminalCatalog.COLORS[math.floor(index)]
end

--- Kayıttaki stil numarası 1..#STYLES aralığında; değilse 1 (Klasik).
function TerminalCatalog.style(index: number): number
	if typeof(index) ~= "number" or index ~= index then
		return 1
	end
	local value = math.floor(index)
	return if value >= 1 and value <= #TerminalCatalog.STYLES then value else 1
end

--- Süs anahtarının kaydı; bilinmeyen anahtar nil.
function TerminalCatalog.decor(key: string): Decor?
	for _, item in TerminalCatalog.DECOR do
		if item.key == key then
			return item
		end
	end
	return nil
end

return table.freeze(TerminalCatalog)
