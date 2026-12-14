--!nocheck
-- Dünya haritasının doğa ayrıntısının denetimleri (tests/sim/world.luau çağırır): World/WorldDetail'in kurduğu
-- workspace.City.Detail. Katmanlar (Forest, Relief, Snow, Lakes, Rivers) kurulmuş ve boş değil; parça sayısı beş
-- bölgede 12 000'in altında (bölge ve katman başına yazılır); her parçanın üstü sözleşmedeki yükseklikte, hiçbiri
-- 0,1'in üstüne çıkmıyor, kalınlığı en çok 0,2; parçalar sabit, çarpışma / sorgu / dokunma / gölge kapalı; hepsi
-- "RegionTint" etiketli, "Region" (bölge kimliği) ve "BaseColor" (parçanın rengi) nitelikli; bölgesinin sınırları
-- içinde; orman, yükselti ve kar kaba arazi ızgarasında (16 stud) bölgenin kendi karasında (kıyıdan taşmaz).

local LAYERS = { "Forest", "Relief", "Snow", "Lakes", "Rivers" }
local TOPS = { Forest = 0.03, Relief = 0.05, Snow = 0.06, Lakes = 0.08, Rivers = 0.09 }
local MAX_TOP = 0.1
local MAX_THICK = 0.2
local BUDGET = 12000
local TAG = "RegionTint"
local MARGIN = 16 -- kaba hücre: bölgenin kenarındaki hücreler sınırdan bu kadar taşabilir

return function(ctx)
	local Sim, check, runIn, city, City, serverRoot = ctx.Sim, ctx.check, ctx.runIn, ctx.city, ctx.City, ctx.serverRoot
	local CollectionService = Sim.game:GetService("CollectionService")

	local detail = city and city:FindFirstChild("Detail")
	if not check("workspace.City.Detail var (doğa ayrıntısı)", detail ~= nil) then
		return
	end
	local bounds = {}
	for _, region in City.REGIONS do
		bounds[region.id] = region
	end
	local grid
	runIn("server", "dünyanın kaba arazisi", function()
		grid = Sim.require("server", serverRoot.Lib.CityStore).worldLand()
	end)
	local function landAt(column, row)
		if not grid or column < 0 or row < 0 or column >= City.COLS or row >= City.ROWS then
			return 0
		end
		return buffer.readu8(grid, row * City.COLS + column)
	end
	local function sameColor(a, b)
		if a == nil then
			return false
		end
		return math.abs(a.R - b.R) < 1e-6 and math.abs(a.G - b.G) < 1e-6 and math.abs(a.B - b.B) < 1e-6
	end

	local total = 0
	local perRegion = {}
	local wrongTop, above, thick, loose, untagged, outside, offLand = 0, 0, 0, 0, 0, 0, 0
	for _, layer in LAYERS do
		local folder = detail:FindFirstChild(layer)
		local parts = if folder then folder:GetChildren() else {}
		check(`doğa ayrıntısı: {layer} katmanı kuruldu`, #parts > 0, `{#parts} parça`)
		local top = TOPS[layer]
		local flat = layer == "Forest" or layer == "Relief" or layer == "Snow"
		for _, part in parts do
			total += 1
			local cf, size = part.CFrame, part.Size
			-- dönüşten bağımsız eksen hizalı yarı boylar
			local hx = (math.abs(cf.r00) * size.X + math.abs(cf.r01) * size.Y + math.abs(cf.r02) * size.Z) / 2
			local hy = (math.abs(cf.r10) * size.X + math.abs(cf.r11) * size.Y + math.abs(cf.r12) * size.Z) / 2
			local hz = (math.abs(cf.r20) * size.X + math.abs(cf.r21) * size.Y + math.abs(cf.r22) * size.Z) / 2
			local partTop = cf.Y + hy
			if math.abs(partTop - top) > 0.002 then
				wrongTop += 1
			end
			if partTop > MAX_TOP + 1e-6 then
				above += 1
			end
			if 2 * hy > MAX_THICK + 1e-6 then
				thick += 1
			end
			if not part.Anchored or part.CanCollide or part.CanQuery or part.CanTouch or part.CastShadow then
				loose += 1
			end
			local region = part:GetAttribute("Region")
			local box = bounds[region]
			local tinted = CollectionService:HasTag(part, TAG) and sameColor(part:GetAttribute("BaseColor"), part.Color)
			if not tinted or not box then
				untagged += 1
			end
			if box then
				local counts = perRegion[region]
				if not counts then
					counts = { Forest = 0, Relief = 0, Snow = 0, Lakes = 0, Rivers = 0, total = 0 }
					perRegion[region] = counts
				end
				counts[layer] += 1
				counts.total += 1
				local x0, x1, z0, z1 = cf.X - hx, cf.X + hx, cf.Z - hz, cf.Z + hz
				local inX = x0 >= box.minX - MARGIN and x1 <= box.maxX + MARGIN
				local inZ = z0 >= box.minZ - MARGIN and z1 <= box.maxZ + MARGIN
				if not (inX and inZ) then
					outside += 1
				end
				if flat and grid then
					local c0 = math.floor((x0 - City.MIN_X) / City.CELL + 0.5)
					local c1 = math.floor((x1 - City.MIN_X) / City.CELL + 0.5) - 1
					local r0 = math.floor((z0 - City.MIN_Z) / City.CELL + 0.5)
					local r1 = math.floor((z1 - City.MIN_Z) / City.CELL + 0.5) - 1
					local owned = 1 + box.order
					local bad = false
					for row = r0, r1 do
						for column = c0, c1 do
							if landAt(column, row) ~= owned then
								bad = true
							end
						end
					end
					if bad then
						offLand += 1
					end
				end
			end
		end
	end
	for _, region in City.REGIONS do
		local counts = perRegion[region.id]
		if counts then
			print(
				`  doğa ayrıntısı {region.id}: {counts.total} parça (Forest {counts.Forest}, Relief {counts.Relief}, `
					.. `Snow {counts.Snow}, Lakes {counts.Lakes}, Rivers {counts.Rivers})`
			)
		end
		check(`doğa ayrıntısı: {region.id} bölgesinde parça var`, counts ~= nil and counts.total > 0)
	end
	print(`  doğa ayrıntısı: {total} parça`)
	check(`doğa ayrıntısı {BUDGET} parçanın altında`, total > 3000 and total <= BUDGET, `{total}`)
	check("doğa ayrıntısı: üstler sözleşmedeki yükseklikte", wrongTop == 0, `{wrongTop} parça`)
	check("doğa ayrıntısı: hiçbir parça 0,1'in üstüne çıkmıyor", above == 0, `{above} parça`)
	check("doğa ayrıntısı: levhalar ince (≤ 0,2)", thick == 0, `{thick} parça`)
	check("doğa ayrıntısı: sabit, çarpışma/sorgu/dokunma/gölge kapalı", loose == 0, `{loose} parça`)
	check("doğa ayrıntısı: RegionTint etiketi, Region ve BaseColor nitelikleri", untagged == 0, `{untagged} parça`)
	check("doğa ayrıntısı: bölgesinin sınırları içinde", outside == 0, `{outside} parça`)
	check(
		"doğa ayrıntısı: orman, yükselti, kar bölgenin kendi karasında",
		grid ~= nil and offLand == 0,
		`{offLand} parça`
	)
end
