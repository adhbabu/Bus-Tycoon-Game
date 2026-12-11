--!strict
-- İlk dakika rehberinin saf kuralları (Roblox'suz; CI testleri de okur). Adım oyuncunun gerçek durumundan çıkar,
-- böylece rehber kendiliğinden ilerler (sırayla değil, o anki duruma göre):
--   1) otobüs yok          → Galeri'den ilk otobüsü al
--   2) hat yok             → Hatlar ▸ Yeni hat: haritada iki durağa dokun
--   3) hatta araç yok      → Hatlar ▸ Araç ekle
--   4) bir araç hatta      → ilk bilet parasını bekle (oyuncunun ilk sefer geliriyle rehber biter)
-- Durum kayıtta tutulur: "active" sürüyor, "done" bitti, "skipped" atlandı. Bitiş ve atlama tek yönlüdür: başlangıç
-- ödülü yalnız "active" → "done" geçişinde verilir, bu yüzden bir oyuncuya en çok bir kez verilir. Rehber ömür
-- boyudur: ileride rebirth parayı, araçları ve hatları sıfırlasa da bu durum korunur.

export type Status = "active" | "done" | "skipped"

local TutorialFlow = {}

TutorialFlow.STEPS = 4

--- Sıradaki adım (1..STEPS): otobüs sayısı, hat sayısı, bir hatta atanmış otobüs sayısı.
function TutorialFlow.step(buses: number, lines: number, assigned: number): number
	if not (buses > 0) then -- NaN da "yok" sayılır
		return 1
	end
	if not (lines > 0) then
		return 2
	end
	if not (assigned > 0) then
		return 3
	end
	return 4
end

--- Arayüzde gösterilecek adım: rehber sürmüyorsa 0, sürüyorsa TutorialFlow.step.
function TutorialFlow.visibleStep(status: Status, buses: number, lines: number, assigned: number): number
	if status ~= "active" then
		return 0
	end
	return TutorialFlow.step(buses, lines, assigned)
end

--- Kayıttan gelen durum. Geçerli değilse (eski kayıt, bozuk alan) oyuncunun ilerlemesine bakılır: otobüsü ya da
--- hattı olan eski oyuncu rehberi bitirmiş sayılır (ödülsüz), hiçbir şeyi olmayan yeni oyuncu rehbere başlar.
function TutorialFlow.status(raw: any, hasProgress: boolean): Status
	if raw == "active" then
		return "active"
	elseif raw == "done" then
		return "done"
	elseif raw == "skipped" then
		return "skipped"
	end
	return if hasProgress then "done" else "active"
end

--- Oyuncunun ilk sefer geliri geldi: (yeni durum, başlangıç ödülü verilsin mi). Yalnız süren rehber biter.
function TutorialFlow.complete(status: Status): (Status, boolean)
	if status == "active" then
		return "done", true
	end
	return status, false
end

--- "Atla": (yeni durum, değişti mi). Bitmiş ya da atlanmış rehber olduğu gibi kalır.
function TutorialFlow.skip(status: Status): (Status, boolean)
	if status == "active" then
		return "skipped", true
	end
	return status, false
end

--- Adımın önerdiği alt çubuk düğmesi (panel kimliği) ve panel argümanı; 4. adımda (bekleme) düğme yok.
function TutorialFlow.target(step: number): (string?, string?)
	if step == 1 then
		return "gallery", nil
	elseif step == 2 then
		return "lines", "new"
	elseif step == 3 then
		return "lines", nil
	end
	return nil, nil
end

return TutorialFlow
