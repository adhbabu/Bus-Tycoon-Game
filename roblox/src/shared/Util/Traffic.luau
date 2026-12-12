--!strict
-- Yollardaki süs arabalarının kuralları (saf: Roblox servisi kullanmaz; istemci Controllers/Traffic kullanır, saf
-- testler de okur). Arabalar yalnız şehir haritasında ve yakın görünümde vardır: en çok MAX tane, kamera NEAR'dan
-- yakınsa hepsi, NEAR–FAR arasında azalarak, FAR'dan uzakta hiç (orada küçücük kalırlar; harita sakin görünür).
-- Hepsi kameranın baktığı yerin çevresindedir (radius). Arabalar yassıdır: tepesi yol yüzünün HEIGHT kadar
-- üstünde, yani bütün hat şeritlerinin (yol + 0,12'den yüksek) altında kalır.

local Traffic = {}

Traffic.MAX = 15 -- en çok araba
Traffic.NEAR = 380 -- kamera bundan yakınsa MAX araba
Traffic.FAR = 600 -- kamera bundan uzaksa araba yok
Traffic.FAR_SHARE = 0.4 -- FAR'da MAX'ın bu kadarı
Traffic.SPEED_MIN = 7 -- stud/sn (otobüslerden yavaş)
Traffic.SPEED_MAX = 11
Traffic.WIDTH = 1.5 -- araba (stud): en, boy, yükseklik (600 stud'dan da seçilir, otobüsten küçük)
Traffic.LENGTH = 3
Traffic.HEIGHT = 0.1
Traffic.RADIUS_RATIO = 0.42 -- doğum yarıçapı = kamera uzaklığı × bu (≈ ekranın yarı genişliği)
Traffic.RADIUS_MIN = 60
Traffic.RADIUS_MAX = 260
Traffic.DESPAWN_SLACK = 1.35 -- doğum yarıçapının bu katından uzaklaşan araba havuza döner

--- Kamera uzaklığına göre istenen araba sayısı (dünya haritasında hep 0).
function Traffic.count(distance: number, world: boolean): number
	if world or distance ~= distance or distance > Traffic.FAR then
		return 0
	end
	if distance <= Traffic.NEAR then
		return Traffic.MAX
	end
	local t = (distance - Traffic.NEAR) / (Traffic.FAR - Traffic.NEAR)
	local share = 1 - t * (1 - Traffic.FAR_SHARE)
	return math.clamp(math.floor(Traffic.MAX * share + 0.5), 1, Traffic.MAX)
end

--- Arabaların doğduğu çevrenin yarıçapı (stud), kamera uzaklığına göre.
function Traffic.radius(distance: number): number
	return math.clamp(distance * Traffic.RADIUS_RATIO, Traffic.RADIUS_MIN, Traffic.RADIUS_MAX)
end

return table.freeze(Traffic)
