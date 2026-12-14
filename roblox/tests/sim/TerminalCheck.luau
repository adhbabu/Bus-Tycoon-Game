--!nocheck
-- Terminal denetimlerinin ortak yardımcıları (tests/sim/main.luau: şehir garajı, tests/sim/world.luau: dünya
-- terminali). Parçalar arsanın yerel çerçevesine çevrilir: u yola (şehre) doğru, v yan (yolun sağı), y avlu
-- yüzeyinden yükseklik. Bugünkü görünümün parmak iziyle (DepotFixture) karşılaştırma, kutu çakışmaları ve
-- Systems/BusSim'in park giriş / çıkış yolu boyunca aracın taradığı alan burada.

local TerminalCheck = {}

local HUGE = math.huge

--- Arsanın yerel çerçevesi: (x, z) → (u, v). Yön birim olmayabilir; sıfırsa kuzey.
function TerminalCheck.frame(depot)
	local length = math.sqrt(depot.dirX * depot.dirX + depot.dirZ * depot.dirZ)
	local ux, uz = 0, -1
	if length > 1e-3 then
		ux, uz = depot.dirX / length, depot.dirZ / length
	end
	return function(x, z)
		local dx, dz = x - depot.plotX, z - depot.plotZ
		return dx * ux + dz * uz, -dx * uz + dz * ux
	end
end

--- Parçanın yerel kutusu (8 köşesinin u, v, y aralığı; y = mutlak yükseklik − ground).
function TerminalCheck.box(part, toLocal, vec3, ground)
	local cf, size = part.CFrame, part.Size
	local box = {
		name = part.Name,
		part = part,
		minU = HUGE,
		maxU = -HUGE,
		minV = HUGE,
		maxV = -HUGE,
		minY = HUGE,
		maxY = -HUGE,
	}
	for _, sx in { -0.5, 0.5 } do
		for _, sy in { -0.5, 0.5 } do
			for _, sz in { -0.5, 0.5 } do
				local point = cf:PointToWorldSpace(vec3(sx * size.X, sy * size.Y, sz * size.Z))
				local u, v = toLocal(point.X, point.Z)
				box.minU, box.maxU = math.min(box.minU, u), math.max(box.maxU, u)
				box.minV, box.maxV = math.min(box.minV, v), math.max(box.maxV, v)
				box.minY, box.maxY = math.min(box.minY, point.Y - ground), math.max(box.maxY, point.Y - ground)
			end
		end
	end
	return box
end

--- Modelin altındaki bütün parçaların kutuları.
function TerminalCheck.boxes(Sim, model, toLocal, vec3, ground)
	local list = {}
	if not model then
		return list
	end
	for _, item in model:GetDescendants() do
		if Sim.isA(item.ClassName, "BasePart") then
			table.insert(list, TerminalCheck.box(item, toLocal, vec3, ground))
		end
	end
	return list
end

--- İki kutu (u, v, y) en az `tolerance` kadar iç içe mi?
function TerminalCheck.overlap(a, b, tolerance)
	local t = tolerance or 0
	return a.minU < b.maxU - t
		and a.maxU > b.minU + t
		and a.minV < b.maxV - t
		and a.maxV > b.minV + t
		and a.minY < b.maxY - t
		and a.maxY > b.minY + t
end

local function hex(color)
	return string.format(
		"%02x%02x%02x",
		math.clamp(math.floor(color.R * 255 + 0.5), 0, 255),
		math.clamp(math.floor(color.G * 255 + 0.5), 0, 255),
		math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
	)
end
TerminalCheck.hex = hex

local function shapeOf(part)
	if part.ClassName == "WedgePart" then
		return "Wedge"
	end
	return part.Shape.Name
end

--- Modelin parçalarını parmak iziyle (satır: biçim|enX|enY|enZ|u|v|y|renk; u, v arsanın ortasına göre, y mutlak)
--- karşılaştırır. Döner: eşleşmeyen gerçek parçalar ve eşleşmeyen satırlar (ilk birkaçı metin olarak).
function TerminalCheck.compare(Sim, model, toLocal, rows)
	local wanted = {}
	for _, row in rows do
		local f = string.split(row, "|")
		table.insert(wanted, {
			text = row,
			shape = f[1],
			sx = tonumber(f[2]),
			sy = tonumber(f[3]),
			sz = tonumber(f[4]),
			u = tonumber(f[5]),
			v = tonumber(f[6]),
			y = tonumber(f[7]),
			hex = f[8],
			used = false,
		})
	end
	local extra = {}
	for _, item in model:GetDescendants() do
		if Sim.isA(item.ClassName, "BasePart") then
			local cf, size = item.CFrame, item.Size
			local u, v = toLocal(cf.X, cf.Z)
			local shape, color = shapeOf(item), hex(item.Color)
			local found = false
			for _, row in wanted do
				if
					not row.used
					and row.shape == shape
					and row.hex == color
					and math.abs(row.sx - size.X) < 0.011
					and math.abs(row.sy - size.Y) < 0.011
					and math.abs(row.sz - size.Z) < 0.011
					and math.abs(row.u - u) < 0.03
					and math.abs(row.v - v) < 0.03
					and math.abs(row.y - cf.Y) < 0.011
				then
					row.used = true
					found = true
					break
				end
			end
			if not found then
				table.insert(
					extra,
					string.format(
						"%s %s %.2f×%.2f×%.2f @%.2f,%.2f,%.2f %s",
						item.Name,
						shape,
						size.X,
						size.Y,
						size.Z,
						u,
						v,
						cf.Y,
						color
					)
				)
			end
		end
	end
	local missing = {}
	for _, row in wanted do
		if not row.used then
			table.insert(missing, row.text)
		end
	end
	return extra, missing
end

-- Döndürülmüş dikdörtgen (araç: merkez c, yön h birim, yarı boy a, yarı en b) ile eksenlere hizalı kutu (u, v)
-- çakışıyor mu (ayırma ekseni sınaması; `tolerance` kadar değme sayılmaz)?
local function vehicleHits(cu, cv, hu, hv, a, b, box, tolerance)
	local bu, bv = (box.minU + box.maxU) / 2, (box.minV + box.maxV) / 2
	local eu, ev = (box.maxU - box.minU) / 2, (box.maxV - box.minV) / 2
	local du, dv = bu - cu, bv - cv
	if math.abs(du) >= a * math.abs(hu) + b * math.abs(hv) + eu - tolerance then
		return false
	end
	if math.abs(dv) >= a * math.abs(hv) + b * math.abs(hu) + ev - tolerance then
		return false
	end
	if math.abs(du * hu + dv * hv) >= a + eu * math.abs(hu) + ev * math.abs(hv) - tolerance then
		return false
	end
	if math.abs(-du * hv + dv * hu) >= b + eu * math.abs(hv) + ev * math.abs(hu) - tolerance then
		return false
	end
	return true
end
TerminalCheck.vehicleHits = vehicleHits

--- Systems/BusSim'in yolları (yerel u, v): park yerine giriş (kapının giriş şeridinden, yerin arsa ortasına bakan
--- yanından geçip arkasında dönerek burnu yola dönük) ve çıkış (düz ileri, kapının çıkış şeridinden). Yol düğümü
--- (u = nodeU, v = 0) ile kapı arasındaki parça da eklenir. p: { gate, lane, side, ahead, behind, exitAhead, nodeU }
function TerminalCheck.paths(slot, p)
	local s = if slot.v >= 0 then -p.side else p.side
	local enter = {
		{ u = p.nodeU, v = 0 },
		{ u = p.gate, v = -p.lane },
		{ u = slot.u + p.ahead, v = slot.v + s },
		{ u = slot.u - p.behind, v = slot.v + s },
		{ u = slot.u - p.behind, v = slot.v },
		{ u = slot.u, v = slot.v },
	}
	local leave = {
		{ u = slot.u, v = slot.v },
		{ u = slot.u + p.exitAhead, v = slot.v },
		{ u = p.gate, v = p.lane },
		{ u = p.nodeU, v = 0 },
	}
	return { enter, leave }
end

--- Aracın (boy × en) yol boyunca taradığı alana giren kutular: her parçada yön o parçanın yönü, `step` stud arayla.
--- Park hâli (burun +u) de denenir. Döner: çarpan kutuların adları (tekrarsız).
function TerminalCheck.sweep(slot, path, boxes, length, width, tolerance, step)
	local hits, seen = {}, {}
	local a, b = length / 2, width / 2
	local function test(cu, cv, hu, hv)
		for _, box in boxes do
			if not seen[box] and vehicleHits(cu, cv, hu, hv, a, b, box, tolerance) then
				seen[box] = true
				table.insert(hits, box.name)
			end
		end
	end
	test(slot.u, slot.v, 1, 0)
	for k = 1, #path - 1 do
		local from, to = path[k], path[k + 1]
		local du, dv = to.u - from.u, to.v - from.v
		local distance = math.sqrt(du * du + dv * dv)
		if distance > 1e-3 then
			local hu, hv = du / distance, dv / distance
			local count = math.max(1, math.ceil(distance / step))
			for i = 0, count do
				local t = i / count
				test(from.u + du * t, from.v + dv * t, hu, hv)
			end
		end
	end
	return hits
end

return TerminalCheck
