--!strict
-- Oyunun sesleri: Roblox'a yüklenen iki ses varlığı ve efekt dosyasındaki parçaların saniye aralıkları. Sesler
-- tamamen sentezle üretilir (tools/make_sounds.py, kaynaklar roblox/assets/audio): bütün kısa efektler tek dosyada
-- (aralarında ~0,3 sn sessizlik); istemci (Controllers/SoundController) parçayı Sound.PlaybackRegion ile çalar.
-- Müzik ayrı, dikişsiz dönen tek dosyadır. Varlık numarası 0 olan ses hiç kurulmaz: ses sistemi sessizce hiçbir şey
-- yapmaz (yükleme yapılamadıysa oyun yine çalışır). Bölge bloğunu tools/make_sounds.py yeniden yazar: elle
-- değiştirmeyin. Bu modül saftır (Roblox servisi kullanmaz): saf testler de okur.

export type Effect = "tap" | "open" | "close" | "purchase" | "cash" | "arrival" | "fanfare" | "error"

export type Region = {
	start: number, -- saniye (dosyanın başından)
	stop: number,
}

local Sounds = {}

-- Open Cloud ile yüklenen ses varlıkları (rbxassetid; sahibi oyunun sahibi olan kullanıcı). 0: yüklenmedi, o ses
-- çalınmaz. Dosya değişirse yeniden yüklenir ve numara buraya yazılır (README ▸ Sesler).
Sounds.SPRITE_ID = 99642543062515 -- assets/audio/sfx-sprite.ogg
Sounds.MUSIC_ID = 78993260551248 -- assets/audio/music-loop.ogg

-- Efektlerin ses düzeyi (Sound.Volume). Sık duyulanlar (dokunuş, gelir) kısık; seyrek olanlar biraz daha açık.
Sounds.VOLUMES = table.freeze({
	tap = 0.3,
	open = 0.32,
	close = 0.26,
	purchase = 0.45,
	cash = 0.32,
	arrival = 0.45,
	fanfare = 0.5,
	error = 0.38,
} :: { [string]: number })

-- Aynı efekt bundan sık çalınmaz (sn): üst üste binen istekler tek ses olur
Sounds.MIN_GAPS = table.freeze({
	tap = 0.05,
	open = 0.08,
	close = 0.08,
	purchase = 0.15,
	cash = 0.6, -- gelir "dinn"i: art arda seferlerde en çok 0,6 sn'de bir
	arrival = 0.5,
	fanfare = 0.8,
	error = 0.25,
} :: { [string]: number })

Sounds.MUSIC_VOLUME = 0.28 -- uzun oturumlara uygun, arka planda kısık
Sounds.MUSIC_FADE_IN = 4 -- müzik açılırken (sn)
Sounds.MUSIC_FADE_OUT = 0.8 -- müzik kapatılırken (sn)

-- Gelirin sıklığa göre kısılması (Sounds.throttle): "ısı" her çalışta 1 artar, HEAT_TAU sn'de e kat söner
Sounds.HEAT_TAU = 3
Sounds.HEAT_STEP = 0.15 -- ısının her birimi sesi bu kadar kısar
Sounds.MIN_SCALE = 0.4 -- en kısık hâl (sesin oranı)

-- Gelir "dinn"inin perdesi her çalışta biraz oynar (art arda gelenler aynı ses gibi duyulmasın): hız 1 ± bu kadar
Sounds.CASH_PITCH = 0.05

--- Efektin çalma hızı (Sound.PlaybackSpeed; perde). roll: 0..1 arası rastgele sayı. Yalnız "cash" oynar, öbürleri 1.
function Sounds.pitch(name: string, roll: number): number
	if name ~= "cash" then
		return 1
	end
	return 1 + (math.clamp(roll, 0, 1) * 2 - 1) * Sounds.CASH_PITCH
end

-- <bolgeler: tools/make_sounds.py yazar>
Sounds.SPRITE_LENGTH = 7.441
Sounds.MUSIC_LENGTH = 80.000
Sounds.REGIONS = table.freeze({
	tap = table.freeze({ start = 0.050, stop = 0.125 }),
	open = table.freeze({ start = 0.425, stop = 0.745 }),
	close = table.freeze({ start = 1.045, stop = 1.345 }),
	purchase = table.freeze({ start = 1.645, stop = 2.521 }),
	cash = table.freeze({ start = 2.821, stop = 3.241 }),
	arrival = table.freeze({ start = 3.541, stop = 4.741 }),
	fanfare = table.freeze({ start = 5.041, stop = 6.742 }),
	error = table.freeze({ start = 7.042, stop = 7.391 }),
} :: { [string]: Region })
-- </bolgeler>

export type Gate = {
	last: number, -- son çalışın zamanı (os.clock); hiç çalmadıysa -math.huge
	heat: number,
}

--- Sıklık kapısı: her efekt için bir tane (istemci).
function Sounds.gate(): Gate
	return { last = -math.huge, heat = 0 }
end

--- Kapıdan geçiş: (çalınsın mı, ses oranı 0..1). En az `minGap` sn geçmediyse çalınmaz. Sık çalındıkça ses kısılır
--- (MIN_SCALE'e kadar), seyrek çalınca tam sese döner. Çalınmayan istek kapıyı değiştirmez.
function Sounds.throttle(gate: Gate, now: number, minGap: number): (boolean, number)
	local elapsed = now - gate.last
	if elapsed < minGap then
		return false, 0
	end
	local decay = if elapsed == math.huge then 0 else math.exp(-elapsed / Sounds.HEAT_TAU)
	gate.heat = gate.heat * decay + 1
	gate.last = now
	local scale = 1 - (gate.heat - 1) * Sounds.HEAT_STEP
	return true, math.clamp(scale, Sounds.MIN_SCALE, 1)
end

--- Efektin bölgesi (bilinmeyen ad: nil).
function Sounds.region(name: string): Region?
	return Sounds.REGIONS[name]
end

--- "rbxassetid://…" ya da yüklenmemişse nil.
function Sounds.uri(id: number): string?
	if typeof(id) ~= "number" or id <= 0 or id ~= math.floor(id) then
		return nil
	end
	return `rbxassetid://{string.format("%d", id)}`
end

--- Bütün bölgeler dosyanın içinde, sıralı, boş değil ve üst üste binmiyor mu? (Saf testler ve sim denetler.)
function Sounds.validRegions(): (boolean, string?)
	local list: { { name: string, region: Region } } = {}
	for name, region in Sounds.REGIONS do
		table.insert(list, { name = name, region = region })
	end
	table.sort(list, function(a, b)
		return a.region.start < b.region.start
	end)
	local previous = 0
	for _, entry in list do
		local region = entry.region
		if region.start < previous or region.stop <= region.start or region.stop > Sounds.SPRITE_LENGTH + 1e-6 then
			return false, entry.name
		end
		previous = region.stop
	end
	return true, nil
end

return Sounds
