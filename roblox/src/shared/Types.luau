--!strict
-- Sunucu ile istemci arasında gidip gelen veri türleri. İki taraf da bu dosyadan okur.

-- ---------------------------------------------------------------- kayıt (DataStore; yalnız sunucu)

-- İlk dakika rehberi (Util/TutorialFlow): "active" sürüyor, "done" bitti, "skipped" atlandı
export type TutorialStatus = "active" | "done" | "skipped"

export type SavedBus = {
	id: string, -- oyuncu içinde benzersiz ("b12")
	model: string, -- Config.BUSES[].id
	line: string?, -- atandığı hat (yoksa garajda)
}

export type SavedLine = {
	id: string, -- oyuncu içinde benzersiz ("h3")
	a: string, -- durak kimliği (City.STOPS[].id)
	b: string,
}

export type Profile = {
	version: number,
	money: number,
	totalEarned: number,
	garageLevel: number,
	nextId: number, -- araç ve hat kimlikleri için sayaç
	buses: { SavedBus },
	lines: { SavedLine },
	tutorial: TutorialStatus, -- ömür boyu (ileride rebirth'te de korunur); v2'de eklendi
}

-- ---------------------------------------------------------------- istemciye giden durum (State)

export type BusStatus = "garage" | "toLine" | "driving" | "loading" | "returning"

export type BusInfo = {
	id: string, -- oyuncu içindeki kimlik
	model: string,
	line: string?,
	status: BusStatus,
	passengers: number,
}

export type LineInfo = {
	id: string,
	a: string,
	b: string,
	length: number, -- stud (gidiş)
	buses: number, -- atanmış araç sayısı
	earned: number, -- bu oturumda kazandırdığı (TL)
}

export type PlayerState = {
	money: number,
	totalEarned: number,
	garageIndex: number, -- 1..#City.DEPOTS, 0 = henüz yok
	garageLevel: number,
	slots: number, -- park yeri (geçiş dahil)
	nextUpgradeCost: number?, -- nil: en üst seviye
	multiplier: number, -- gelir çarpanı (2x geçişi)
	passes: { [string]: boolean }, -- Config.GAME_PASSES[].key → sahip mi
	buses: { BusInfo },
	lines: { LineInfo },
	tutorial: TutorialStatus, -- ilk dakika rehberinin durumu
	tutorialStep: number, -- rehber sürüyorsa sıradaki adım (1..4, gerçek durumdan), sürmüyorsa 0
}

-- ---------------------------------------------------------------- herkese giden araç hareketi (BusLeg)

-- Sunucu otobüsü soyut olarak yürütür; her yeni ayakta (yola çıkış, durakta bekleme) bütün istemcilere bir
-- BusLeg yollar. İstemci aracı bu veriden kendi çizer: konum = çizgi üzerinde (sunucuSaati - startTime) × speed.
export type BusLeg = {
	key: string, -- dünyada benzersiz araç anahtarı: "<UserId>:<busId>"
	owner: number, -- UserId
	model: string,
	kind: "drive" | "dwell", -- yolda mı, durakta mı
	points: { number }, -- düz XZ dizisi {x1, z1, x2, z2, ...} (şerit kaydırılmış, köşeler yuvarlanmış)
	startTime: number, -- workspace:GetServerTimeNow() cinsinden
	speed: number, -- stud/sn (dwell'de 0)
	duration: number, -- ayağın süresi (sn)
	passengers: number,
	capacity: number,
	line: string?, -- aracın çalıştığı hat (renk için); garajda/boşta nil
}

export type Earned = {
	key: string, -- BusLeg.key
	amount: number,
	x: number,
	z: number,
}

-- Hat önizlemesi: istemci iki durak seçince sunucudan ister (PreviewLine → LinePreview)
export type LinePreview = {
	a: string,
	b: string,
	ok: boolean, -- false: yol yok ya da durak geçersiz
	length: number, -- stud
	fee: number, -- ruhsat (TL)
	fare: number, -- yolcu başına bilet (TL)
	points: { number }, -- güzergâh, düz XZ dizisi (yol ortası)
}

export type NotifyKind = "info" | "success" | "error"

return table.freeze({}) -- yalnız türler; Roblox modülü bir değer döndürmeli
