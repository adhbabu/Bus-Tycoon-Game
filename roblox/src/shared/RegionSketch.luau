--!strict
-- Bölgelerin küçük özeti (tools/region_sketch.py üretir; elle düzenlemeyin): dünya haritasındaki sınırlar (stud),
-- şehir sayısı ve en kalabalık şehirlerin konumu (x, z, x, z, …). Bölge seçim kartı ve rebirth paneli
-- (Ui/RegionMap) bununla bölgenin dünyadaki yerini çizer; şehir sunucularında bölge verisi yoktur.

export type Sketch = { minX: number, minZ: number, maxX: number, maxZ: number, cities: number, dots: { number } }

local SKETCH: { [string]: Sketch } = {
	europe = table.freeze({ minX = -2912, minZ = -3824, maxX = 1352, maxZ = 1704, cities = 40, dots = table.freeze({ -1071, -792, -1413, -1366, -1911, 874, -1092, 692, 475, -1598, 346, 597, -111, -94, -112, -773, -185, -1056, -2674, 1178, 889, -651, -1664, -1587 }) }),
	eastern_europe = table.freeze({ minX = 240, minZ = -3448, maxX = 3144, maxZ = 1912, cities = 38, dots = table.freeze({ 2654, 744, 1917, 1310, 2864, -1129, 2248, 111, 1536, -1536, 1268, -506, 1859, 448, 622, -1052, 1461, 35, 2891, -299, 1371, 703, 1799, 820 }) }),
	china = table.freeze({ minX = 12792, minZ = -560, maxX = 17016, maxZ = 4520, cities = 36, dots = table.freeze({ 15558, 2459, 14854, 960, 14427, 3728, 14538, 3817, 14558, 2562, 14546, 3855, 14968, 1105, 13488, 2726, 15840, 614, 13134, 2548, 13808, 1951, 15188, 2322 }) }),
	japan = table.freeze({ minX = 16504, minZ = -152, maxX = 19016, maxZ = 2544, cities = 30, dots = table.freeze({ 18117, 1711, 17517, 1871, 18096, 1755, 17721, 1801, 16812, 2066, 18338, 374, 18294, 1256, 17096, 1932, 17558, 1823, 17477, 1883, 16870, 2020, 17835, 1876 }) }),
	america = table.freeze({ minX = -18968, minZ = -1992, maxX = -10640, maxZ = 3568, cities = 40, dots = table.freeze({ -11726, 810, -17898, 1999, -13649, 609, -12598, 3323, -11892, 947, -12486, 254, -14918, 2195, -13181, 2026, -11320, 515, -14708, 2685, -12148, 1146, -12997, 515 }) }),
}

return table.freeze(SKETCH)
