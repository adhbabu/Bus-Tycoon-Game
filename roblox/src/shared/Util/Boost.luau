--!strict
-- "Süreli 2x Gelir Bileti" kuralları (saf): kalan süre, ekleme ve sınır, ürün numarasından bilet, süre yazısı.
-- Kurallar (Config) parametreyle verilir: modül hiçbir şey require etmez (CI testleri de okur). Sunucu tek yetkilidir
-- (Systems/Boost, Systems/Products); istemci yalnız Mağaza kartında ve şirket hapında gösterir.
--
-- Kalan süre kayıtta saniyedir (Profile.boostLeft; ömür boyu). Satın alınan süre her zaman eksiksiz eklenir (ödenmiş
-- süre kaybolmaz): BOOST_CAP_MINUTES satın almayı keser (Mağaza düğmesi "Dolu"), kayıttaki üst sınır bunun üstüne en
-- büyük bilet kadar pay bırakır (art arda iki alım). Ücretsiz süre (kod, yönetici) en çok BOOST_CAP_MINUTES'e dek.

export type Option = { key: string, minutes: number }

export type Rules = {
	BOOSTS: { Option },
	BOOST_MULTIPLIER: number,
	BOOST_CAP_MINUTES: number,
	DEV_PRODUCTS: { [string]: number },
}

local Boost = {}

local function largest(rules: Rules): number
	local most = 0
	for _, option in rules.BOOSTS do
		most = math.max(most, option.minutes)
	end
	return most
end

--- Kayıttaki kalan sürenin üst sınırı (sn): BOOST_CAP_MINUTES + en büyük bilet.
function Boost.hardCap(rules: Rules): number
	return (rules.BOOST_CAP_MINUTES + largest(rules)) * 60
end

--- Kayıttan okunan kalan süre → 0..hardCap saniye (bozuksa 0).
function Boost.sanitize(rules: Rules, raw: unknown): number
	if typeof(raw) ~= "number" then
		return 0
	end
	local n = raw :: number
	if n ~= n then
		return 0
	end
	return math.clamp(math.floor(n), 0, Boost.hardCap(rules))
end

--- Süre ekler: (yeni kalan, eklenen sn). paid: satın alınan, ya hepsi eklenir ya hiç (hardCap'i aşacaksa 0: alım
--- onaylanmaz, Roblox süre azalınca yeniden sorar); değilse BOOST_CAP_MINUTES'e dek kırpılır.
function Boost.add(rules: Rules, left: number, minutes: number, paid: boolean): (number, number)
	local current = math.max(if left == left then left else 0, 0)
	if minutes ~= minutes or minutes <= 0 or minutes == math.huge then
		return current, 0
	end
	if paid and current + math.floor(minutes * 60) > Boost.hardCap(rules) then
		return current, 0
	end
	local cap = if paid then Boost.hardCap(rules) else rules.BOOST_CAP_MINUTES * 60
	local target = math.max(math.min(current + math.floor(minutes * 60), cap), current)
	return target, target - current
end

--- Bu bilet satın alınabilir mi (kalan + bilet BOOST_CAP_MINUTES'i aşmıyor)?
function Boost.canBuy(rules: Rules, left: number, minutes: number): boolean
	return math.max(left, 0) + minutes * 60 <= rules.BOOST_CAP_MINUTES * 60
end

--- Sefer gelirinin bilet çarpanı: süre varsa BOOST_MULTIPLIER, yoksa 1.
function Boost.multiplier(rules: Rules, left: number): number
	return if left > 0 then rules.BOOST_MULTIPLIER else 1
end

--- Geliştirici ürün numarasının bileti (numara 0 olan ürün yoktur).
function Boost.option(rules: Rules, productId: unknown): Option?
	if typeof(productId) ~= "number" then
		return nil
	end
	local wanted = productId :: number
	if wanted ~= wanted or wanted <= 0 then
		return nil
	end
	for _, option in rules.BOOSTS do
		local id = rules.DEV_PRODUCTS[option.key]
		if typeof(id) == "number" and id > 0 and id == wanted then
			return option
		end
	end
	return nil
end

--- Kalan süre yazısı: "14:32", bir saatten uzunsa "1:02:05" (yukarı yuvarlı saniye).
function Boost.clock(seconds: number): string
	local total = math.max(math.ceil(if seconds == seconds then seconds else 0), 0)
	local hours = total // 3600
	local minutes = (total % 3600) // 60
	local rest = total % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, minutes, rest)
	end
	return string.format("%d:%02d", minutes, rest)
end

return Boost
