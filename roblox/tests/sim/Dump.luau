--!nocheck
-- Deneme dökümü: çalışma alanındaki parçalar ("P|" satırları), arazi ızgarası ("T…|" satırları) ve özet sayılar.
-- tools/render_sim.py bu satırlardan kuş bakışı resim üretir.
--
--   P|grup|sınıf|biçim|x|y|z|sx|sy|sz|dönüş|renk|saydamlık|malzeme|bayraklar
--     dönüş: "0" (yok) · "y<derece>" (yalnız dikey eksen) · dokuz sayı (tam matris, satır satır)
--     bayraklar: A sabit (Anchored) · C çarpışır · Q sorgulanır · T dokunur · S gölge düşürür
--   TG|minX|minZ|sütun|satır|hücre        TM|no|malzeme|renk|enAlçak|enYüksek|hücre sayısı
--   TR|satır|no*adet,no*adet,…            (0 = boş)        TW|su rengi|su saydamlığı
--   CS|durak no|ad|x|z|ağırlık   CD|garaj|x|z|arsaX|arsaZ|yönX|yönZ   CL|simge yapı|tür|x|z|ün
--   LB|x|y|z|en|boy|açı|renk|saydamlık|biçim|yazı   yere yatık yazı (SurfaceGui; açı derece +X'ten +Z'ye, biçim i italik)

local Dump = {}

local function hex(color)
	return string.format(
		"%02x%02x%02x",
		math.clamp(math.floor(color.R * 255 + 0.5), 0, 255),
		math.clamp(math.floor(color.G * 255 + 0.5), 0, 255),
		math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
	)
end

local function near(a, b)
	return math.abs(a - b) < 1e-5
end

local function rotationText(cf)
	if near(cf.r01, 0) and near(cf.r11, 1) and near(cf.r21, 0) and near(cf.r10, 0) and near(cf.r12, 0) then
		if near(cf.r00, 1) and near(cf.r22, 1) and near(cf.r02, 0) then
			return "0"
		end
		return string.format("y%.2f", math.deg(math.atan2(cf.r02, cf.r22)))
	end
	return string.format(
		"%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f",
		cf.r00,
		cf.r01,
		cf.r02,
		cf.r10,
		cf.r11,
		cf.r12,
		cf.r20,
		cf.r21,
		cf.r22
	)
end

local function shapeOf(part)
	local class = part.ClassName
	local shape = "Block"
	if class == "Part" or class == "SpawnLocation" then
		shape = part.Shape.Name
	elseif class == "WedgePart" then
		shape = "Wedge"
	elseif class == "CornerWedgePart" then
		shape = "CornerWedge"
	elseif class == "MeshPart" or class == "UnionOperation" then
		shape = "Mesh"
	end
	for _, child in part:GetChildren() do
		if child.ClassName == "SpecialMesh" then
			local meshType = child.MeshType
			shape = "Mesh:" .. (if meshType then meshType.Name else "Head")
		elseif child.ClassName == "CylinderMesh" then
			shape = "CylinderY"
		end
	end
	return shape
end

--- root altındaki bütün parçaları yazar; özet sayıları döndürür.
function Dump.parts(Sim, root, emit)
	local stats = {
		parts = 0,
		unanchored = 0,
		colliding = 0,
		shadows = 0,
		groups = {},
		classes = {},
		lights = 0,
		labels = 0,
		minX = math.huge,
		maxX = -math.huge,
		minY = math.huge,
		maxY = -math.huge,
		minZ = math.huge,
		maxZ = -math.huge,
		unanchoredNames = {},
	}
	local function visit(instance, depth, group)
		for _, child in instance:GetChildren() do
			local class = child.ClassName
			local childGroup = group
			if depth < 2 then
				childGroup = if group == "" then tostring(child.Name) else group .. "/" .. tostring(child.Name)
			end
			if class ~= "Terrain" and Sim.isA(class, "BasePart") then
				local cf, size = child.CFrame, child.Size
				local flags = (if child.Anchored then "A" else "")
					.. (if child.CanCollide then "C" else "")
					.. (if child.CanQuery then "Q" else "")
					.. (if child.CanTouch then "T" else "")
					.. (if child.CastShadow then "S" else "")
				emit(
					string.format(
						"P|%s|%s|%s|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%s|%s|%.2f|%s|%s",
						childGroup,
						class,
						shapeOf(child),
						cf.X,
						cf.Y,
						cf.Z,
						size.X,
						size.Y,
						size.Z,
						rotationText(cf),
						hex(child.Color),
						child.Transparency,
						child.Material.Name,
						flags
					)
				)
				stats.parts += 1
				stats.groups[childGroup] = (stats.groups[childGroup] or 0) + 1
				if not child.Anchored then
					stats.unanchored += 1
					if #stats.unanchoredNames < 8 then
						table.insert(stats.unanchoredNames, child:GetFullName())
					end
				end
				if child.CanCollide then
					stats.colliding += 1
				end
				if child.CastShadow then
					stats.shadows += 1
				end
				-- eksenlere hizalı kutu; ufka uzanan deniz levhaları (…/Sea), istemcinin zemin yedeği (ClientBackdrop) ve
				-- kenar halkası (ClientOutskirts) sınır ölçümüne girmez
				if
					not string.find(childGroup, "/Sea", 1, true)
					and not string.find(childGroup, "ClientBackdrop", 1, true)
					and not string.find(childGroup, "ClientOutskirts", 1, true)
				then
					local hx = (math.abs(cf.r00) * size.X + math.abs(cf.r01) * size.Y + math.abs(cf.r02) * size.Z) / 2
					local hy = (math.abs(cf.r10) * size.X + math.abs(cf.r11) * size.Y + math.abs(cf.r12) * size.Z) / 2
					local hz = (math.abs(cf.r20) * size.X + math.abs(cf.r21) * size.Y + math.abs(cf.r22) * size.Z) / 2
					stats.minX, stats.maxX = math.min(stats.minX, cf.X - hx), math.max(stats.maxX, cf.X + hx)
					stats.minY, stats.maxY = math.min(stats.minY, cf.Y - hy), math.max(stats.maxY, cf.Y + hy)
					stats.minZ, stats.maxZ = math.min(stats.minZ, cf.Z - hz), math.max(stats.maxZ, cf.Z + hz)
				end
			elseif Sim.isA(class, "Light") then
				stats.lights += 1
			elseif class == "TextLabel" then
				stats.labels += 1
			end
			stats.classes[class] = (stats.classes[class] or 0) + 1
			visit(child, depth + 1, childGroup)
		end
	end
	visit(root, 0, "")
	return stats
end

--- Arazi ızgarasını yazar; malzeme başına hücre sayılarını döndürür.
function Dump.terrain(Sim, emit)
	local terrain = Sim.terrain
	local counts = {}
	if not terrain.material then
		return counts
	end
	local cols, rows = terrain.cols, terrain.rows
	emit(string.format("TG|%d|%d|%d|%d|%d", terrain.minX, terrain.minZ, cols, rows, terrain.cell))
	local instance = Sim.game:GetService("Workspace"):FindFirstChildOfClass("Terrain")
	if instance then
		emit(string.format("TW|%s|%.2f", hex(instance.WaterColor), instance.WaterTransparency))
	end
	local lowest, highest = {}, {}
	for row = 0, rows - 1 do
		local runs = {}
		local current, length = -1, 0
		local base = row * cols
		for col = 0, cols - 1 do
			local id = buffer.readu8(terrain.material, base + col)
			if id ~= 0 then
				local top = buffer.readf32(terrain.height, (base + col) * 4)
				counts[id] = (counts[id] or 0) + 1
				if not lowest[id] or top < lowest[id] then
					lowest[id] = top
				end
				if not highest[id] or top > highest[id] then
					highest[id] = top
				end
			else
				counts[0] = (counts[0] or 0) + 1
			end
			if id == current then
				length += 1
			else
				if length > 0 then
					table.insert(runs, current .. "*" .. length)
				end
				current, length = id, 1
			end
		end
		if length > 0 then
			table.insert(runs, current .. "*" .. length)
		end
		emit("TR|" .. row .. "|" .. table.concat(runs, ","))
	end
	for id, name in terrain.names do
		local color = terrain.colors[name]
		emit(
			string.format(
				"TM|%d|%s|%s|%.2f|%.2f|%d",
				id,
				name,
				if color then hex(color) else "",
				lowest[id] or 0,
				highest[id] or 0,
				counts[id] or 0
			)
		)
	end
	return counts
end

--- Şehir verisini yazar (resimde bakış noktaları için): duraklar, garajlar, simge yapılar.
function Dump.city(City, emit)
	for _, stop in City.STOPS do
		emit(string.format("CS|%s|%s|%.1f|%.1f|%s", stop.id, stop.name, stop.x, stop.z, tostring(stop.weight)))
	end
	for _, depot in City.DEPOTS do
		emit(
			string.format(
				"CD|%d|%.1f|%.1f|%.1f|%.1f|%.3f|%.3f",
				depot.index,
				depot.x,
				depot.z,
				depot.plotX,
				depot.plotZ,
				depot.dirX,
				depot.dirZ
			)
		)
	end
	for _, landmark in City.LANDMARKS do
		emit(
			string.format(
				"CL|%s|%d|%.1f|%.1f|%s",
				landmark.name,
				landmark.kind,
				landmark.x,
				landmark.z,
				tostring(landmark.fame)
			)
		)
	end
end

--- Yere yatık yazıları yazar (root altındaki "Yazi" adlı, açık SurfaceGui'li parçalar: dünya haritasının ülke ve deniz
--- adları, Controllers/MapLabels). Yazının okunduğu yön parçanın yerel −X'i. Yazı sayısını döndürür.
function Dump.labels(root, emit)
	local count = 0
	for _, part in root:GetDescendants() do
		local gui = part:FindFirstChild("Yazi")
		if not gui or gui.ClassName ~= "SurfaceGui" or not gui.Enabled then
			continue
		end
		local label = gui:FindFirstChildOfClass("TextLabel")
		if not label or label.Text == "" then
			continue
		end
		local cf, size = part.CFrame, part.Size
		local angle = math.deg(math.atan2(-cf.r20, -cf.r00))
		local font = label.FontFace
		local italic = font and font.Style and font.Style.Name == "Italic"
		emit(
			string.format(
				"LB|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%s|%.2f|%s|%s",
				cf.X,
				cf.Y,
				cf.Z,
				size.X,
				size.Y,
				angle,
				hex(label.TextColor3),
				label.TextTransparency,
				if italic then "i" else "c",
				label.Text
			)
		)
		count += 1
	end
	return count
end

return Dump
