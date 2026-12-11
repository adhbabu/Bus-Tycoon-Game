--!strict
-- Şehir verisinin çözücüsü (saf): base64 parçaları → buffer; yol ağı ve hücre ızgaraları (RLE).
-- Biçimler roblox/tools/build_city_data.py ile aynı. Roblox API'si yok: CI'da düz Luau ile test edilir.

export type Graph = {
	nodeCount: number,
	x: { number }, -- düğüm konumu (stud)
	z: { number },
	edgeCount: number,
	a: { number }, -- kenarın uçları (düğüm numarası, 1'den başlar)
	b: { number },
	flags: { number }, -- yol sınıfı (0 ana, 1 ara, 2 mahalle) | köprü << 2 | su altı tüneli << 3
}

local CityCodec = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local PAD = 61 -- "="

local lookup: { number } = table.create(256, 0)
for i = 1, #ALPHABET do
	lookup[string.byte(ALPHABET, i) + 1] = i - 1
end

--- Base64 parçalarını tek buffer'a çözer. Her parça kendi başına geçerli base64'tür (boyu 4'ün katı).
function CityCodec.decode(chunks: { string }): buffer
	local total = 0
	for _, chunk in chunks do
		local n = #chunk
		local padding = 0
		if n >= 1 and string.byte(chunk, n) == PAD then
			padding += 1
		end
		if n >= 2 and string.byte(chunk, n - 1) == PAD then
			padding += 1
		end
		total += (n // 4) * 3 - padding
	end
	local out = buffer.create(total)
	local at = 0
	for _, chunk in chunks do
		for i = 1, #chunk - 3, 4 do
			local c1, c2, c3, c4 = string.byte(chunk, i, i + 3)
			local value = lookup[c1 + 1] * 262144 + lookup[c2 + 1] * 4096 + lookup[c3 + 1] * 64 + lookup[c4 + 1]
			buffer.writeu8(out, at, value // 65536)
			at += 1
			if c3 ~= PAD then
				buffer.writeu8(out, at, (value // 256) % 256)
				at += 1
			end
			if c4 ~= PAD then
				buffer.writeu8(out, at, value % 256)
				at += 1
			end
		end
	end
	return out
end

--- Yol ağı: u32 düğüm, u32 kenar; düğüm i16 x·4, i16 z·4; kenar u16 a, u16 b (0'dan), u8 bayrak.
function CityCodec.graph(data: buffer): Graph
	local nodeCount = buffer.readu32(data, 0)
	local edgeCount = buffer.readu32(data, 4)
	local x: { number } = table.create(nodeCount, 0)
	local z: { number } = table.create(nodeCount, 0)
	local at = 8
	for i = 1, nodeCount do
		x[i] = buffer.readi16(data, at) / 4
		z[i] = buffer.readi16(data, at + 2) / 4
		at += 4
	end
	local a: { number } = table.create(edgeCount, 0)
	local b: { number } = table.create(edgeCount, 0)
	local flags: { number } = table.create(edgeCount, 0)
	for i = 1, edgeCount do
		a[i] = buffer.readu16(data, at) + 1
		b[i] = buffer.readu16(data, at + 2) + 1
		flags[i] = buffer.readu8(data, at + 4)
		at += 5
	end
	return { nodeCount = nodeCount, x = x, z = z, edgeCount = edgeCount, a = a, b = b, flags = flags }
end

--- Hücre ızgarası: satır satır RLE (u16 = değer << (16 − bits) | uzunluk) → cols × rows bayt.
--- Hücre (sütun c, satır r; 0'dan) = buffer.readu8(out, r * cols + c). Satır 0 kuzey, sütun 0 batı.
function CityCodec.cells(data: buffer, bits: number, cols: number, rows: number): buffer
	local out = buffer.create(cols * rows)
	local span = 2 ^ (16 - bits)
	local at = 0
	for offset = 0, buffer.len(data) - 2, 2 do
		local word = buffer.readu16(data, offset)
		local length = word % span
		buffer.fill(out, at, word // span, length)
		at += length
	end
	assert(at == cols * rows, "CityCodec.cells: veri boyu ızgarayla uyuşmuyor")
	return out
end

return CityCodec
