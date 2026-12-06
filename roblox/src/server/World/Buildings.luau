--!strict
-- Sıradan adalar: 2–4 alçak, pastel duvarlı bina (kiremit ya da deniz yeşili çatı, gece yanan pencereler, kapı,
-- bazen dükkân tentesi ve balkon), aralarda ağaç ve bank. Her ada kendi tohumuyla kurulur (her açılışta aynı şehir).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local Buildings = {}

local FLOOR = 7 -- kat yüksekliği
local LOT = CityLayout.BLOCK - 2 * Parts.SIDEWALK -- ada içinin kenarı
local FRONT = LOT / 2 - 4 -- bina ön yüzünün ada merkezine uzaklığı (4 stud bahçe)
local QUARTER = 24 -- köşe binalarının yan ekseni

local QUADRANTS = { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } :: { { number } }

export type Spec = {
	cframe: CFrame, -- taban ortası (ada zemininde); LookVector ön cephe (sokak) yönü
	width: number, -- cephe genişliği (yerel X)
	depth: number, -- derinlik (yerel Z)
	floors: number,
	wall: Color3,
	roof: Color3,
	gable: boolean, -- beşik çatı (yoksa düz çatı + renkli korniş)
	shop: boolean, -- zemin katta dükkân camı ve tente
	balcony: boolean,
	sides: number, -- yan pencereler: 0 yok, -1 sol, 1 sağ, 2 iki yan
}

-- ---------------------------------------------------------------- tek bina

local function roof(model: Model, spec: Spec, height: number, rng: Random)
	local cf, w, d = spec.cframe, spec.width, spec.depth
	if spec.gable then
		local rise = math.min(7, d * 0.32)
		local half = d / 2 + 0.7
		local size = Vector3.new(w + 1.2, rise, half)
		local y = height + rise / 2
		Parts.wedge(model, size, cf * CFrame.new(0, y, -half / 2), spec.roof, "soft")
		Parts.wedge(model, size, cf * CFrame.new(0, y, half / 2) * CFrame.Angles(0, math.pi, 0), spec.roof, "soft")
		if rng:NextNumber() < 0.5 then
			local x = (rng:NextNumber() - 0.5) * w * 0.6
			local chimney = cf * CFrame.new(x, height + rise / 2 + 0.6, d * 0.2)
			Parts.block(model, Vector3.new(1.6, rise + 1, 1.6), chimney, Palette.terracottaDark, "soft")
		end
	else
		Parts.block(model, Vector3.new(w + 0.8, 1.0, d + 0.8), cf * CFrame.new(0, height + 0.3, 0), spec.roof, "soft")
		-- çatı üstünde su deposu ya da klima kutusu
		local x = (rng:NextNumber() - 0.5) * w * 0.5
		local z = (rng:NextNumber() - 0.5) * d * 0.5
		if rng:NextNumber() < 0.5 then
			local base = (cf * CFrame.new(x, height + 0.8, z)).Position
			Parts.column(model, base, 2.6, 3, Palette.stone, "soft")
		else
			Parts.block(model, Vector3.new(3, 1.4, 2.2), cf * CFrame.new(x, height + 1.5, z), Palette.hub, "soft")
		end
	end
end

local function frontFace(model: Model, spec: Spec)
	local cf, w, d = spec.cframe, spec.width, spec.depth
	local face = -d / 2 - 0.1
	local columns = math.max(1, math.floor((w - 2) / 7))
	local spacing = w / columns
	local windowSize = Vector3.new(2.4, 3.2, 0.3)

	-- zemin kat: kapı (+ dükkân camı ve tente)
	local doorX = if spec.shop then w / 2 - 3.5 else 0
	Parts.block(model, Vector3.new(3.2, 5, 0.3), cf * CFrame.new(doorX, 2.5, face), Palette.woodDark, "decor")
	Parts.block(model, Vector3.new(4.4, 0.35, 1.6), cf * CFrame.new(doorX, 5.6, -d / 2 - 0.8), Palette.trim, "soft")
	if spec.shop then
		local shopWidth = w - 7.5
		local shopX = -2.25
		Parts.window(model, Vector3.new(shopWidth, 3.6, 0.3), cf * CFrame.new(shopX, 2.9, face), Palette.glassBright)
		local awning = Vector3.new(shopWidth + 0.8, 1.2, 2.6)
		local color = Palette.awnings[(math.floor(w) % #Palette.awnings) + 1]
		Parts.wedge(model, awning, cf * CFrame.new(shopX, 6.0, -d / 2 - 1.3), color, "soft")
	else
		for c = 1, columns do
			local x = -w / 2 + (c - 0.5) * spacing
			if math.abs(x - doorX) > 3.4 then
				Parts.window(model, windowSize, cf * CFrame.new(x, 3.9, face))
			end
		end
	end

	-- üst katlar
	local middle = math.ceil(columns / 2)
	for floor = 1, spec.floors - 1 do
		local base = floor * FLOOR
		for c = 1, columns do
			local x = -w / 2 + (c - 0.5) * spacing
			Parts.window(model, windowSize, cf * CFrame.new(x, base + 3.9, face))
			if spec.balcony and c == middle then
				local slab = cf * CFrame.new(x, base + 2.0, -d / 2 - 0.7)
				Parts.block(model, Vector3.new(3.6, 0.3, 1.4), slab, Palette.trim, "soft")
				local rail = cf * CFrame.new(x, base + 2.65, -d / 2 - 1.35)
				Parts.block(model, Vector3.new(3.6, 1.0, 0.15), rail, Palette.trim, "decor")
			end
		end
	end
end

local function sideFaces(model: Model, spec: Spec)
	if spec.sides == 0 then
		return
	end
	local cf, w, d = spec.cframe, spec.width, spec.depth
	local rows = math.max(1, math.floor((d - 2) / 7.5))
	local spacing = d / rows
	local size = Vector3.new(0.3, 3.2, 2.4)
	for _, side in { -1, 1 } do
		if spec.sides == 2 or spec.sides == side then
			for floor = 0, spec.floors - 1 do
				for r = 1, rows do
					local z = -d / 2 + (r - 0.5) * spacing
					Parts.window(model, size, cf * CFrame.new(side * (w / 2 + 0.1), floor * FLOOR + 3.9, z))
				end
			end
		end
	end
end

--- Tek bina modeli.
function Buildings.house(parent: Instance, spec: Spec, rng: Random): Model
	local model = Instance.new("Model")
	model.Name = "Building"
	local height = spec.floors * FLOOR
	local cf = spec.cframe
	local body =
		Parts.block(model, Vector3.new(spec.width, height, spec.depth), cf * CFrame.new(0, height / 2, 0), spec.wall)
	body.Name = "Body"
	local plinth = Vector3.new(spec.width + 0.5, 0.9, spec.depth + 0.5)
	Parts.block(model, plinth, cf * CFrame.new(0, 0.45, 0), Palette.stone, "soft")
	roof(model, spec, height, rng)
	frontFace(model, spec)
	sideFaces(model, spec)
	model.PrimaryPart = body
	model.Parent = parent
	return model
end

-- ---------------------------------------------------------------- ada düzenleri

local function randomSpec(rng: Random, cframe: CFrame, width: number, depth: number, sides: number): Spec
	return {
		cframe = cframe,
		width = width,
		depth = depth,
		floors = rng:NextInteger(2, 4),
		wall = Parts.pick(rng, Palette.walls),
		roof = Parts.pick(rng, Palette.roofs),
		gable = rng:NextNumber() < 0.55,
		shop = width >= 18 and rng:NextNumber() < 0.45,
		balcony = rng:NextNumber() < 0.4,
		sides = sides,
	}
end

-- Köşe binası: (qx, qz) çeyreğinde, ön yüzü X yönündeki (facingX) ya da Z yönündeki sokağa bakar
local function cornerBuilding(
	parent: Instance,
	rng: Random,
	cx: number,
	cz: number,
	qx: number,
	qz: number,
	facingX: boolean
)
	local width = rng:NextInteger(24, 38)
	local depth = rng:NextInteger(22, 34)
	local fx = if facingX then qx else 0
	local fz = if facingX then 0 else qz
	local px = if facingX then cx + qx * (FRONT - depth / 2) else cx + qx * QUARTER
	local pz = if facingX then cz + qz * QUARTER else cz + qz * (FRONT - depth / 2)
	local base = Vector3.new(px, Parts.LOT_Y, pz)
	local cframe = CFrame.lookAt(base, base + Vector3.new(fx, 0, fz))
	-- diğer sokağa bakan yan (sağ vektör ile dış yön aynı taraftaysa sağ)
	local ox = if facingX then 0 else qx
	local oz = if facingX then qz else 0
	local right = cframe.RightVector
	local sides = if right.X * ox + right.Z * oz > 0 then 1 else -1
	Buildings.house(parent, randomSpec(rng, cframe, width, depth, sides), rng)
end

-- Uzun sıra binası: adanın bir yarısını kaplar, `sign` tarafındaki sokağa bakar
local function rowBuilding(parent: Instance, rng: Random, cx: number, cz: number, sign: number, alongX: boolean)
	local width = rng:NextInteger(70, 86)
	local depth = rng:NextInteger(24, 32)
	local offset = FRONT - depth / 2
	local base = if alongX
		then Vector3.new(cx, Parts.LOT_Y, cz + sign * offset)
		else Vector3.new(cx + sign * offset, Parts.LOT_Y, cz)
	local facing = if alongX then Vector3.new(0, 0, sign) else Vector3.new(sign, 0, 0)
	local cframe = CFrame.lookAt(base, base + facing)
	local spec = randomSpec(rng, cframe, width, depth, 2)
	spec.floors = rng:NextInteger(2, 3)
	Buildings.house(parent, spec, rng)
end

local function garden(parent: Instance, rng: Random, x: number, z: number)
	for _ = 1, rng:NextInteger(2, 3) do
		local position = Vector3.new(x + rng:NextNumber(-13, 13), Parts.LOT_Y, z + rng:NextNumber(-13, 13))
		Props.tree(parent, position, rng:NextNumber(0.9, 1.3), rng)
	end
	local bench = Vector3.new(x, Parts.LOT_Y, z)
	Props.bench(parent, CFrame.lookAt(bench, bench + Vector3.new(0, 0, -1)))
	Props.bush(parent, Vector3.new(x + 6, Parts.LOT_Y, z + 3), 2.4, rng)
end

local function isLandmark(bi: number, bj: number): boolean
	for _, landmark in CityLayout.LANDMARKS do
		if landmark.block[1] == bi and landmark.block[2] == bj then
			return true
		end
	end
	return false
end

local function block(folder: Folder, bi: number, bj: number)
	local cx, cz = CityLayout.blockCenter(bi, bj)
	local rng = Random.new(bi * 131 + bj * 17 + 7)
	local model = Parts.model(folder, `Block{bi}_{bj}`)

	-- ada içi: çimen ya da taş döşeme (kaldırımdan biraz yüksek)
	local paved = rng:NextNumber() < 0.45
	local lotSize = Vector3.new(LOT, Parts.LOT_Y - Parts.CURB_Y, LOT)
	local lotCFrame = CFrame.new(cx, (Parts.LOT_Y + Parts.CURB_Y) / 2, cz)
	local lot = Parts.block(model, lotSize, lotCFrame, if paved then Palette.paving else Palette.grassLight)
	lot.Name = "Lot"

	local kind = rng:NextInteger(1, 3)
	if kind == 1 then
		-- dört köşe (biri bahçe olabilir) ve ortada bir ağaç
		for _, q in QUADRANTS do
			if rng:NextNumber() < 0.82 then
				cornerBuilding(model, rng, cx, cz, q[1], q[2], rng:NextNumber() < 0.5)
			else
				garden(model, rng, cx + q[1] * QUARTER, cz + q[2] * QUARTER)
			end
		end
		Props.tree(model, Vector3.new(cx, Parts.LOT_Y, cz), 1.1, rng)
	elseif kind == 2 then
		-- karşılıklı iki uzun sıra, aralarında ağaçlı bahçe şeridi
		local alongX = rng:NextNumber() < 0.5
		rowBuilding(model, rng, cx, cz, -1, alongX)
		rowBuilding(model, rng, cx, cz, 1, alongX)
		for k = -1, 1 do
			local x = if alongX then cx + k * 30 else cx
			local z = if alongX then cz else cz + k * 30
			Props.tree(model, Vector3.new(x, Parts.LOT_Y, z), rng:NextNumber(0.9, 1.2), rng)
		end
		for _, k in { -0.5, 0.5 } do
			local x = if alongX then cx + k * 30 else cx
			local z = if alongX then cz else cz + k * 30
			local seat = Vector3.new(x, Parts.LOT_Y, z)
			local look = if alongX then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
			Props.bench(model, CFrame.lookAt(seat, seat + look))
		end
	else
		-- bir uzun sıra + karşı yarıda iki köşe binası (ya da bahçe)
		local sign = if rng:NextNumber() < 0.5 then -1 else 1
		local alongX = rng:NextNumber() < 0.5
		rowBuilding(model, rng, cx, cz, sign, alongX)
		for _, t in { -1, 1 } do
			local qx = if alongX then t else -sign
			local qz = if alongX then -sign else t
			if rng:NextNumber() < 0.8 then
				cornerBuilding(model, rng, cx, cz, qx, qz, rng:NextNumber() < 0.5)
			else
				garden(model, rng, cx + qx * QUARTER, cz + qz * QUARTER)
			end
		end
	end
end

--- Simge (landmark) olmayan bütün adaları kurar.
function Buildings.build(city: Folder)
	local folder = Parts.folder(city, "Blocks")
	for bi = 0, CityLayout.GRID - 1 do
		for bj = 0, CityLayout.GRID - 1 do
			if not isLandmark(bi, bj) then
				block(folder, bi, bj)
			end
		end
	end
end

return Buildings
