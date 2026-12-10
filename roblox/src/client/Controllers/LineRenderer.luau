--!strict
-- Hat çizici: oyuncunun kendi hatlarını haritada renkli şerit olarak çizer (workspace.ClientLines; yalnız bu
-- istemcide). Güzergâh sunucudan LineRoute(lineId, points | nil) ile gelir: düz XZ dizisi, yol ortası. Aynı hat
-- yeniden gelirse (RequestSync) şerit yerinde kalır; nil gelirse ya da hat State'ten düşerse silinir.
-- Şerit: çizgi boyunca yassı ince parçalar + her kırılma noktasında aynı genişlikte yassı yuvarlak disk (silindir):
-- dönemeçler yuvarlak görünür, köşe çıkıntısı ve boşluk kalmaz; iki uç da yuvarlaktır.
-- Uzun çizgiler sadeleştirilir (hat başına en çok MAX_PARTS parça). Genişlik kamera uzaklaştıkça büyür (yakınlaşma
-- ~%15 değişince, kare başına bir şerit yeniden boyutlanır): hatlar uzaktan da seçilir.
-- Her hattın rengi sabit bir listeden, hat kimliğine göre. Aynı yoldan geçen hatlar titremesin diye her şerit
-- ayrı kalınlıktadır (hepsi yola oturur, üst yüzleri farklı yüksekliktedir) ve alçak olan biraz daha geniştir.
-- setPreview: hat açılırken altın önizleme şeridi.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Ui = script.Parent.Parent.Ui
local Signal = require(Ui.Signal)
local Theme = require(Ui.Theme)

local LineRenderer = {}

type Ribbon = {
	folder: Folder,
	segments: { Part }, -- i. parça: i. noktadan (i + 1). noktaya
	joints: { Part }, -- her noktada bir disk
	flat: { number }, -- sunucudan gelen ham dizi (aynısı gelirse yeniden kurulmaz)
	color: Color3,
	material: Enum.Material,
	thickness: number,
	y: number, -- şeridin orta yüksekliği
	scale: number, -- genişlik çarpanı
	width: number, -- uygulanan genişlik (stud)
	slot: number, -- renk sırası (kalınlığı da belirler)
}

local FOLDER_NAME = "ClientLines"
local MAX_PARTS = 150 -- hat başına parça + disk üst sınırı
local MAX_SEGMENTS = MAX_PARTS // 2 - 1
local MIN_SPACING = 1.5 -- birbirine bundan yakın noktalar birleştirilir (stud)
local TOLERANCE = 0.3 -- sadeleştirmede çizgiden en çok sapma (stud); parça sınırı aşılırsa büyütülür
local TOLERANCE_GROWTH = 1.5
local BOTTOM_Y = City.ROAD_Y + 0.06 -- şeritlerin tabanı: yol yüzeyinin hemen üstü
local THICKNESS = 0.12 -- en alçak şeridin kalınlığı
local LAYER_STEP = 0.025 -- renk sırası başına ek kalınlık (üst yüzler çakışmasın)
local JOINT_LIFT = 0.004 -- diskler şerit parçalarının kıl payı üstünde
local WIDTH_RATIO = 0.0075 -- genişlik = kamera uzaklığı × oran
local MIN_WIDTH = 1.6
local MAX_WIDTH = 13
local LAYER_WIDEN = 0.03 -- alttaki hat, üstündeki her hat için bu oranda daha geniş
local PREVIEW_SCALE = 1.3
local PREVIEW_SLOT = 14 -- önizlemenin kalınlık sırası: bütün hat renklerinden (12) yüksek
local ZOOM_CHANGE = 0.15
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

-- Birbirinden kolay ayrılan sıcak renkler (krem yol ve yeşil zemin üstünde okunur); altın önizlemeye ayrıldı
local COLORS: { Color3 } = {
	Color3.fromHex("E0533D"), -- domates
	Color3.fromHex("3F8FD0"), -- mavi
	Color3.fromHex("2E9E5B"), -- yeşil
	Color3.fromHex("F08A4B"), -- turuncu
	Color3.fromHex("9B5FCB"), -- mor
	Color3.fromHex("22A6A1"), -- turkuaz
	Color3.fromHex("D6519C"), -- pembe
	Color3.fromHex("8DB33A"), -- fıstık
	Color3.fromHex("4E5BC4"), -- çivit
	Color3.fromHex("8A5A3C"), -- kahve
	Color3.fromHex("A8324A"), -- vişne
	Color3.fromHex("4F6272"), -- arduvaz
}

local root: Folder? = nil
local ribbons: { [string]: Ribbon } = {}
local slots: { [number]: string } = {} -- renk sırası → hat kimliği
local preview: Ribbon? = nil
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local zoomApplied = 0 -- genişliğin hesaplandığı kamera uzaklığı
local baseWidth = MIN_WIDTH

local function finite(value: any): boolean
	return typeof(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Douglas–Peucker: tutulacak noktaları işaretler (uçlar hep kalır). Özyinelemesiz, yığınla.
local function reduce(xs: { number }, zs: { number }, tolerance: number): { boolean }
	local count = #xs
	local keep: { boolean } = table.create(count, false)
	keep[1], keep[count] = true, true
	local stack: { number } = { 1, count }
	while #stack > 0 do
		local last = table.remove(stack) :: number
		local first = table.remove(stack) :: number
		local ax, az = xs[first], zs[first]
		local bx, bz = xs[last] - ax, zs[last] - az
		local lengthSquared = bx * bx + bz * bz
		local worst, worstIndex = tolerance * tolerance, 0
		for i = first + 1, last - 1 do
			-- noktanın first–last parçasına uzaklığı (parçanın dışına taşarsa uca uzaklık)
			local px, pz = xs[i] - ax, zs[i] - az
			local t = if lengthSquared > 1e-9 then math.clamp((px * bx + pz * bz) / lengthSquared, 0, 1) else 0
			local ex, ez = px - bx * t, pz - bz * t
			local squared = ex * ex + ez * ez
			if squared > worst then
				worst, worstIndex = squared, i
			end
		end
		if worstIndex > 0 then
			keep[worstIndex] = true
			table.insert(stack, first)
			table.insert(stack, worstIndex)
			table.insert(stack, worstIndex)
			table.insert(stack, last)
		end
	end
	return keep
end

-- Düz XZ dizisini şerit noktalarına indirger: bozuk ve üst üste noktalar atılır, sonra parça sınırına sığana
-- kadar tolerans büyütülerek sadeleştirilir. İkiden az nokta kalırsa boş döner.
local function simplify(flat: { number }): ({ number }, { number })
	local xs: { number } = {}
	local zs: { number } = {}
	local total = #flat // 2
	for i = 1, total do
		local x, z = flat[i * 2 - 1], flat[i * 2]
		if finite(x) and finite(z) then
			local count = #xs
			if count == 0 then
				xs[1], zs[1] = x, z
			else
				local dx, dz = x - xs[count], z - zs[count]
				if dx * dx + dz * dz >= MIN_SPACING * MIN_SPACING then
					xs[count + 1], zs[count + 1] = x, z
				elseif i == total and count > 1 then
					xs[count], zs[count] = x, z -- son nokta (durak) yerinde kalsın
				end
			end
		end
	end
	if #xs < 2 then
		return {}, {}
	end

	local tolerance = TOLERANCE
	for _ = 1, 16 do
		local keep = reduce(xs, zs, tolerance)
		local keptXs: { number } = {}
		local keptZs: { number } = {}
		for i = 1, #xs do
			if keep[i] then
				table.insert(keptXs, xs[i])
				table.insert(keptZs, zs[i])
			end
		end
		if #keptXs - 1 <= MAX_SEGMENTS then
			return keptXs, keptZs
		end
		tolerance *= TOLERANCE_GROWTH
	end

	-- hâlâ sığmadıysa (çok kıvrımlı, çok uzun çizgi): eşit aralıklı seyreltme
	local sparseXs: { number } = {}
	local sparseZs: { number } = {}
	local last = #xs
	for k = 0, MAX_SEGMENTS do
		local index = 1 + math.round((last - 1) * k / MAX_SEGMENTS)
		table.insert(sparseXs, xs[index])
		table.insert(sparseZs, zs[index])
	end
	return sparseXs, sparseZs
end

local function sameFlat(a: { number }, b: { number }): boolean
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local function makePart(ribbon: Ribbon, name: string, disc: boolean): Part
	local part = Instance.new("Part")
	part.Name = name
	if disc then
		part.Shape = Enum.PartType.Cylinder
	end
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = ribbon.material
	part.Color = ribbon.color
	return part
end

-- Listeyi istenen sayıya getirir: fazlası silinir, eksiği kurulur (yeniler henüz ebeveynsiz)
local function fit(ribbon: Ribbon, list: { Part }, wanted: number, name: string, disc: boolean)
	while #list > wanted do
		local extra = table.remove(list)
		if extra then
			extra:Destroy()
		end
	end
	while #list < wanted do
		table.insert(list, makePart(ribbon, name, disc))
	end
end

-- Şeridi verilen noktalara kurar (var olan parçalar yeniden kullanılır)
local function build(ribbon: Ribbon, xs: { number }, zs: { number })
	local count = #xs
	local width, thickness, y = ribbon.width, ribbon.thickness, ribbon.y
	local segments, joints = ribbon.segments, ribbon.joints
	fit(ribbon, segments, math.max(count - 1, 0), "Serit", false)
	fit(ribbon, joints, count, "Dirsek", true)
	for i = 1, count - 1 do
		local ax, az, bx, bz = xs[i], zs[i], xs[i + 1], zs[i + 1]
		local dx, dz = bx - ax, bz - az
		local length = math.sqrt(dx * dx + dz * dz)
		local part = segments[i]
		part.Size = Vector3.new(width, thickness, math.max(length, 0.05))
		-- parçanın Z ekseni çizgi boyunca: dönüş açısı yaw, ön (−sin yaw, −cos yaw)
		local yaw = math.atan2(-dx, -dz)
		local c, s = math.cos(yaw), math.sin(yaw)
		part.CFrame = CFrame.new((ax + bx) / 2, y, (az + bz) / 2, c, 0, s, 0, 1, 0, -s, 0, c)
		if part.Parent ~= ribbon.folder then
			part.Parent = ribbon.folder
		end
	end
	for i = 1, count do
		local part = joints[i]
		part.Size = Vector3.new(thickness, width, width)
		part.CFrame = CFrame.new(xs[i], y + JOINT_LIFT, zs[i]) * UPRIGHT
		if part.Parent ~= ribbon.folder then
			part.Parent = ribbon.folder
		end
	end
end

local function applyWidth(ribbon: Ribbon, width: number)
	ribbon.width = width
	local thickness = ribbon.thickness
	for _, part in ribbon.segments do
		part.Size = Vector3.new(width, thickness, part.Size.Z)
	end
	for _, part in ribbon.joints do
		part.Size = Vector3.new(thickness, width, width)
	end
end

local function newRibbon(name: string, color: Color3, material: Enum.Material, slot: number, scale: number): Ribbon
	local folder = Instance.new("Folder")
	folder.Name = name
	local thickness = THICKNESS + slot * LAYER_STEP
	return {
		folder = folder,
		segments = {},
		joints = {},
		flat = {},
		color = color,
		material = material,
		thickness = thickness,
		y = BOTTOM_Y + thickness / 2,
		scale = scale,
		width = baseWidth * scale,
		slot = slot,
	}
end

-- Hattın renk sırası: kimliğindeki sayıya göre (aynı hat hep aynı renk); doluysa sıradaki boş renk
local function slotFor(lineId: string): number
	local digits = string.match(lineId, "%d+")
	local parsed = if digits then tonumber(digits) else nil
	local seed = 0
	if parsed then
		seed = math.floor(parsed)
	else
		for i = 1, #lineId do
			seed += string.byte(lineId, i) * i
		end
	end
	local start = seed % #COLORS
	for offset = 0, #COLORS - 1 do
		local slot = (start + offset) % #COLORS + 1
		if not slots[slot] then
			return slot
		end
	end
	return start + 1
end

local function removeLine(lineId: string)
	local ribbon = ribbons[lineId]
	if not ribbon then
		return
	end
	ribbons[lineId] = nil
	if slots[ribbon.slot] == lineId then
		slots[ribbon.slot] = nil
	end
	ribbon.folder:Destroy()
end

local function onRoute(lineId: any, points: any)
	if typeof(lineId) ~= "string" then
		return
	end
	local parent = root
	if typeof(points) ~= "table" or not parent then
		removeLine(lineId)
		return
	end
	local flat = points :: { number }
	local existing: Ribbon? = ribbons[lineId]
	if existing and sameFlat(existing.flat, flat) then
		return -- aynı güzergâh yeniden geldi (RequestSync)
	end
	local xs, zs = simplify(flat)
	if #xs < 2 then
		removeLine(lineId)
		return
	end
	local ribbon: Ribbon
	if existing then
		ribbon = existing
	else
		local slot = slotFor(lineId)
		slots[slot] = lineId
		-- alçak şerit biraz daha geniş: aynı yoldan geçen hatlar iç içe şeritler gibi görünür
		local scale = 1 + (#COLORS - slot) * LAYER_WIDEN
		ribbon = newRibbon(lineId, COLORS[slot], Enum.Material.SmoothPlastic, slot, scale)
		ribbons[lineId] = ribbon
	end
	ribbon.flat = flat
	build(ribbon, xs, zs)
	if ribbon.folder.Parent ~= parent then
		ribbon.folder.Parent = parent
	end
end

-- State'te artık olmayan hatların şeridini kaldırır
local function onState(state: Types.PlayerState)
	local alive: { [string]: boolean } = {}
	for _, line in state.lines do
		alive[line.id] = true
	end
	local gone: { string } = {}
	for lineId in ribbons do
		if not alive[lineId] then
			table.insert(gone, lineId)
		end
	end
	for _, lineId in gone do
		removeLine(lineId)
	end
end

-- Yakınlaşma belirgin değişince genişlik yeniden hesaplanır; kare başına en çok bir şerit boyutlanır
local function onHeartbeat()
	local distance = Camera.distance()
	if math.abs(distance - zoomApplied) > zoomApplied * ZOOM_CHANGE then
		zoomApplied = distance
		baseWidth = math.clamp(distance * WIDTH_RATIO, MIN_WIDTH, MAX_WIDTH)
	end
	local shown = preview
	if shown and shown.width ~= baseWidth * shown.scale then
		applyWidth(shown, baseWidth * shown.scale)
		return
	end
	for _, ribbon in ribbons do
		local width = baseWidth * ribbon.scale
		if ribbon.width ~= width then
			applyWidth(ribbon, width)
			return
		end
	end
end

--- Hat açılırken önizleme şeridi (altın): düz XZ dizisi; nil ya da boş dizi önizlemeyi kaldırır.
function LineRenderer.setPreview(points: { number }?)
	local parent = root
	local current = preview
	local xs: { number }, zs: { number } = {}, {}
	if points and parent then
		xs, zs = simplify(points)
	end
	if #xs < 2 or not parent then
		if current then
			current.folder.Parent = nil
		end
		return
	end
	-- önizleme bütün hatlardan yüksek (hep üstte görünür)
	local ribbon = current or newRibbon("Onizleme", Theme.Colors.gold, Enum.Material.Neon, PREVIEW_SLOT, PREVIEW_SCALE)
	preview = ribbon
	ribbon.width = baseWidth * ribbon.scale
	build(ribbon, xs, zs)
	if ribbon.folder.Parent ~= parent then
		ribbon.folder.Parent = parent
	end
end

--- Hattın haritadaki rengi (şeridi çizildiyse); arayüz aynı rengi kullanabilsin diye.
function LineRenderer.colorOf(lineId: string): Color3?
	local ribbon: Ribbon? = ribbons[lineId]
	return if ribbon then ribbon.color else nil
end

function LineRenderer.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	created.Parent = workspace
	root = created
end

function LineRenderer.start()
	storeConnection = Store.changed.connect(onState)
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
	table.insert(connections, Net.event("LineRoute").OnClientEvent:Connect(onRoute))
end

function LineRenderer.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local store = storeConnection
	if store then
		store.disconnect()
	end
	storeConnection = nil
	table.clear(ribbons)
	table.clear(slots)
	preview = nil
	local folder = root
	if folder then
		folder:Destroy()
	end
	root = nil
end

return LineRenderer
