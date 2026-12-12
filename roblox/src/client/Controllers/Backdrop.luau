--!strict
-- Harita dışı, yalnız bu istemcide:
-- * Zemin yedeği: haritanın her katmanının altında (deniz levhalarının da altında) krem renkli büyük levhalar.
--   Sunucunun zemini (kara, park, deniz) görünürken bunlar hiç görünmez; zemin herhangi bir nedenle gelmezse ya da
--   çizilmezse ekranda gökyüzü yerine düz bir harita zemini kalır.
-- * Kenar halkası ("ClientOutskirts"): şehir klasörünün "Outskirts" niteliğindeki kenar profilinden
--   (Shared.Util.Outskirts) haritanın çevresine kara, yeşil ve deniz bantları, dışarı süren soluk yol şeritleri ve
--   seyrek alçak bloklar (şehrin yapıları gibi hafif renkli) kurulur; uzaklaştıkça incelir, seyrelir ve hafif bir
--   pusa (Style.map.haze*) karışır. Şehir haritanın sınırında bitmiyormuş gibi görünür. Hepsi süstür: çarpışma,
--   sorgu, dokunma ve gölge kapalı; oyunun sınırlarını ve sunucuyu etkilemez. Parçalar birkaç kareye bölünerek kurulur.
-- Şehir klasörü gelince istemci kaydına alınan zemin ve kurulan halka parçalarının sayısı yazılır (F9 ▸ Client).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))
local Outskirts = require(Shared:WaitForChild("Util"):WaitForChild("Outskirts"))
local Palette = require(Shared:WaitForChild("Models"):WaitForChild("Palette"))

local Backdrop = {}

local FOLDER_NAME = "ClientBackdrop"
local TILE = 2048 -- Roblox'ta bir parçanın en büyük kenarı
local REACH = 3 * TILE -- harita sınırının dışına taşma (en uzak kamerada da kenar boş görünmesin)
local TOP = City.GROUND_Y - 1.5 -- denizin (GROUND_Y − 0.9) de altında
local THICKNESS = 0.3
local WAIT_CITY = 120 -- sn: şehir klasörünü bu kadar bekler
local RING_NAME = "ClientOutskirts"
local WAIT_PROFILE = 10 -- sn: kenar profili niteliğini bu kadar bekler
local FRAME_BUDGET = 0.004 -- sn: kenar halkası kurulurken kare başına en çok bu kadar iş

local folder: Folder? = nil
local ring: Folder? = nil
local alive = true

local ROAD_COLORS = { Style.map.road, Style.map.roadSecondary, Style.map.roadMinor }
-- Seyrek bloklar şehrin sıradan yapılarıyla aynı hafif renkte (Style.buildingTint, sunucunun maket boyasıyla aynı
-- ölçü): kâğıt tonları ağır basar, aralarına soluk kiremit ve deniz yeşili çatılar karışır (sınırda renk dikişi yok).
local BLOCK_COLORS = {
	Style.map.building,
	Style.map.buildingTop,
	Style.map.buildingTall,
	Style.buildingTint(Palette.wall),
	Style.buildingTint(Palette.terracotta),
	Style.buildingTint(Palette.orange),
	Style.buildingTint(Palette.teal),
}
assert(#BLOCK_COLORS == Outskirts.BLOCK_TONES, "kenar halkası: blok renk sayısı Outskirts.BLOCK_TONES olmalı")
local GROUPS: { [string]: string } =
	{ Land = "Ground", Green = "Ground", Sea = "Ground", Road = "Roads", Block = "Blocks" }

-- [low, high] aralığını en çok TILE boyunda eş parçalara böler
local function edges(low: number, high: number): { number }
	local pieces = math.max(1, math.ceil((high - low) / TILE))
	local list: { number } = table.create(pieces + 1)
	for k = 0, pieces do
		table.insert(list, low + (high - low) * k / pieces)
	end
	return list
end

local function build(): Folder
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	local xs = edges(City.MIN_X - REACH, City.MAX_X + REACH)
	local zs = edges(City.MIN_Z - REACH, City.MAX_Z + REACH)
	local y = TOP - THICKNESS / 2
	for i = 1, #xs - 1 do
		for j = 1, #zs - 1 do
			local part = Instance.new("Part")
			part.Name = "Zemin"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.TopSurface = Enum.SurfaceType.Smooth
			part.BottomSurface = Enum.SurfaceType.Smooth
			part.Color = if City.IS_WORLD then Style.world.sea else Style.map.land
			part.Size = Vector3.new(xs[i + 1] - xs[i], THICKNESS, zs[j + 1] - zs[j])
			part.CFrame = CFrame.new((xs[i] + xs[i + 1]) / 2, y, (zs[j] + zs[j + 1]) / 2)
			part.Parent = created
		end
	end
	created.Parent = workspace
	return created
end

local function groundColor(class: number, fade: number): Color3
	if class == Outskirts.WATER then
		return Style.map.water:Lerp(Style.map.hazeWater, fade)
	elseif class == Outskirts.GREEN then
		return Style.map.green:Lerp(Style.map.hazeGreen, fade)
	end
	return Style.map.land:Lerp(Style.map.haze, fade)
end

local function pieceColor(piece: Outskirts.Piece): Color3
	local kind = piece.kind
	if kind == "Road" or kind == "Block" then
		local base = BLOCK_COLORS[math.floor(piece.tone) % #BLOCK_COLORS + 1]
		if kind == "Road" then
			base = ROAD_COLORS[math.clamp(piece.tone, 0, #ROAD_COLORS - 1) + 1]
		end
		return base:Lerp(groundColor(piece.ground, piece.fade), math.clamp(piece.blend, 0, 1))
	end
	return groundColor(piece.ground, piece.fade)
end

-- Kenar halkasını kurar: profil dizgesi → parçalar (kare başına FRAME_BUDGET kadar). Kurulan parça sayısı.
local function buildRing(text: string): number
	local bounds = { minX = City.MIN_X, minZ = City.MIN_Z, maxX = City.MAX_X, maxZ = City.MAX_Z }
	local profile = Outskirts.decode(text, bounds)
	if not profile then
		warn("[Harita] kenar profili okunamadı")
		return 0
	end
	local layout = Outskirts.layout(profile, bounds)
	local existing = workspace:FindFirstChild(RING_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = RING_NAME
	local groups: { [string]: Folder } = {}
	for _, name in { "Ground", "Roads", "Blocks" } do
		local group = Instance.new("Folder")
		group.Name = name
		group.Parent = created
		groups[name] = group
	end
	local template = Instance.new("Part")
	template.Anchored = true
	template.CanCollide = false
	template.CanQuery = false
	template.CanTouch = false
	template.CastShadow = false
	template.Material = Enum.Material.SmoothPlastic
	template.TopSurface = Enum.SurfaceType.Smooth
	template.BottomSurface = Enum.SurfaceType.Smooth
	local made = 0
	local started = os.clock()
	for _, piece in layout.pieces do
		if not alive then
			created:Destroy()
			return 0
		end
		local part = template:Clone()
		part.Name = piece.kind
		part.Color = pieceColor(piece)
		part.Size = Vector3.new(piece.sx, piece.sy, piece.sz)
		part.CFrame = CFrame.new(piece.x, piece.y, piece.z) * CFrame.Angles(0, piece.yaw, 0)
		part.Parent = groups[GROUPS[piece.kind] or "Ground"]
		made += 1
		if os.clock() - started > FRAME_BUDGET then
			task.wait()
			started = os.clock()
		end
	end
	template:Destroy()
	created.Parent = workspace
	ring = created
	print(`[Harita] kenar halkası: {layout.ground} zemin, {layout.roads} yol, {layout.blocks} blok parçası`)
	return made
end

-- Şehir klasörü gelince zemin katmanlarının parça sayısını istemci kaydına yazar, kenar halkasını kurar
local function report()
	local city = workspace:WaitForChild("City", WAIT_CITY)
	if not city then
		warn("[Harita] şehir klasörü gelmedi")
		return
	end
	if City.IS_WORLD then
		return -- dünya haritasının kenar profili yok: haritanın dışı düz deniz
	end
	local text = city:GetAttribute(Outskirts.ATTRIBUTE)
	local waited = 0
	while typeof(text) ~= "string" and waited < WAIT_PROFILE and alive do
		waited += task.wait(0.5)
		text = city:GetAttribute(Outskirts.ATTRIBUTE)
	end
	if typeof(text) == "string" and alive then
		buildRing(text)
	else
		warn("[Harita] kenar profili gelmedi: harita dışı yalnız düz zemin")
	end
	local function count(name: string): number
		local layer = city:WaitForChild(name, 10)
		local total = 0
		if layer then
			for _, descendant in layer:GetDescendants() do
				if descendant:IsA("BasePart") then
					total += 1
				end
			end
		end
		return total
	end
	print(`[Harita] alınan zemin: {count("Sea")} deniz, {count("Ground")} kara/yeşil parça`)
end

function Backdrop.init()
	folder = build()
end

function Backdrop.start()
	report()
end

function Backdrop.destroy()
	alive = false
	local current = folder
	if current then
		current:Destroy()
		folder = nil
	end
	local built = ring
	if built then
		built:Destroy()
		ring = nil
	end
end

return Backdrop
