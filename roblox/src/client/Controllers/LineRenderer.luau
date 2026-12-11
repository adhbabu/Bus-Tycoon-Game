--!strict
-- Hat çizici: oyuncunun kendi hatlarını haritada kalın, parlayan neon şerit olarak çizer (workspace.ClientLines; yalnız
-- bu istemcide). Kendi şeridinin altında hattın renginin koyu tonunda biraz daha geniş bir kılıf ("Kilif",
-- "KilifDirsek") durur: neon şerit yapıların ve yolların ışıkları arasında da keskin okunur. Güzergâh sunucudan LineRoute(lineId, points | nil) ile gelir: düz XZ dizisi, yol ortası. Aynı hat
-- yeniden gelirse (RequestSync) şerit yerinde kalır; nil gelirse ya da hat State'ten düşerse silinir.
-- Şerit: çizgi boyunca yassı ince parçalar. Çizgi önce sadeleştirilir, sonra ~10°'den keskin her köşe kısa bir
-- daire yayıyla yuvarlanır (yarıçap ≈ 1,5 × en, komşu parçaların yarısını aşmaz): hatlar ulaşım haritasındaki gibi
-- yumuşak kıvrılır. Yay parçaları ve yumuşak dönemeçler gönyeyle birleşir (iki parça dış kenarları buluşacak
-- kadar uzatılır; boşluk da köşe çıkıntısı da kalmaz). Uçlarda ve yayı sığmayan keskin köşelerde aynı genişlikte
-- yassı yuvarlak disk (silindir) durur.
-- Hat başına en çok MAX_PARTS parça (başka oyuncunun hattında OTHER_MAX_PARTS): sadeleştirme, köşeler en kaba yay
-- örneklemesiyle yuvarlansa da sınıra sığacak kadar yapılır. Yaylar önce ince örneklenir; sığmazsa kabalaştırılır,
-- en kaba hâli de sığmazsa (eşit aralıklı yedek çizgide) önce en keskin köşeler yuvarlanır.
-- Demet (LineBundle): aynı yol parçasından geçen hatlar ulaşım haritasındaki gibi yan yana paralel bantlar olur;
-- demet yolun ortasında kalır, bir hat çifti birlikte geçtiği bütün bölümde aynı yanda durur (sıra ayrıldıkları
-- yöne göredir, eşitlikte kimlik sırasına), ayrılan hat yerine yumuşakça kayar. Bant aralığı şerit eni ×
-- LANE_SPACING (arada kıl payı boşluk). Ham güzergâh şeritte saklanır, kaydırma ondan hesaplanır; sadeleştirme ve
-- köşe yuvarlama kaydırılmış noktalarda yapılır (kıvrımlar düzgün kalır).
-- Güzergâh gelince, değişince ya da gidince demet bir sonraki karede bir kez yeniden hesaplanır: yeni güzergâh hemen
-- kurulur, demetteki yeri değişen öbür şeritler kare başına birer birer.
-- Genişlik kamera uzaklığıyla orantılıdır (Style.LINE_WIDTH_*; ekranda hep aşağı yukarı aynı kalınlık).
-- Yakınlaşma ~%15 değişince kare başına bir şerit yeniden kurulur (yay yarıçapı da enle değişir; demetteki şeridin
-- aralığı da değiştiğinden noktaları yeniden kaydırılıp sadeleştirilir, demette olmayanınki olduğu gibi kalır).
-- Renk: Style.lineColorFor(hat kimliği) (harita, otobüs ve arayüz aynı rengi gösterir), malzeme Neon (gece parlar). Hatlar kavşaklarda kesişir
-- (demet değişirken de bir iki kare üst üste binebilir): titremesin diye her şerit ayrı kalınlıktadır (hepsi yola
-- oturur, üst yüzleri farklı yüksekliktedir); sıradan yükseklikten başka bir şey türetilmez.
-- setPreview: hat açılırken açık lavanta (Style.map.glow), yarı saydam ve biraz daha ince önizleme şeridi (demete
-- girmez; parlamaz, kılıfı yok).
-- setOther: başka oyuncuların hatları (Controllers/OtherLines verir; anahtar "<UserId>:<hat>", kendi hat kimlikleriyle
-- çakışmaz). Bunlar açıkça ikincildir: kendi şeridin Style.LINE_OTHER_SCALE'i kadar ince, rengi Style.mute ile
-- soluk ve koyu, düz malzeme (parlamaz), kılıfsız; hepsi kendi en alçak şeridinden incedir, üst yüzleri hep kendi hatlarının altında kalır
-- (workspace.ClientLines.Diger). Kendi hatlarıyla demetlenmez, yalnız kendi aralarında demet olur. Hat başına parça
-- sınırı daha düşüktür; yeni gelenler kare başına birkaç tane kurulur.
-- snap: araç çizici otobüsleri hatlarının şeridine oturtmak için en yakın şerit noktasını sorar (başka oyuncunun
-- aracı için o oyuncunun soluk şeridi).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Net = require(Shared:WaitForChild("Net"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))
local LineBundle = require(Shared:WaitForChild("Util"):WaitForChild("LineBundle"))

local Camera = require(script.Parent.Camera)
local Store = require(script.Parent.Store)

local Signal = require(script.Parent.Parent.Ui.Signal)

local LineRenderer = {}

type Ribbon = {
	folder: Folder,
	segments: { Part }, -- i. parça: i. noktadan (i + 1). noktaya
	joints: { Part }, -- diskler: k. disk discs[k]. noktada
	casings: { Part }, -- kılıf parçaları (yalnız kendi hatlarında; segments ile aynı sırada)
	casingJoints: { Part }, -- kılıf diskleri (joints ile aynı sırada)
	cased: boolean, -- kendi hattı: neon şerit + koyu kılıf
	casingColor: Color3,
	casingThickness: number,
	baseXs: { number }, -- sadeleştirilmiş çizgi (köşeler yuvarlanmadan önce)
	baseZs: { number },
	xs: { number }, -- şerit noktaları (köşeler yuvarlanmış)
	zs: { number },
	miters: { number }, -- nokta başına gönye payı (genişliğin katı); diskli noktada 0
	discs: { number }, -- disk konan noktaların sırası
	flat: { number }, -- sunucudan gelen ham dizi (aynısı gelirse yeniden kurulmaz)
	path: LineBundle.Path, -- ham güzergâhın demet hesabına hazırlanmış hâli (önizlemede boş)
	lanes: { number }, -- parça başına demetteki şerit (aralık birimi; hepsi 0: demette değil)
	spacing: number, -- baseXs kaydırılırken kullanılan bant aralığı (0: kaydırılmadı)
	pending: boolean, -- güzergâh yeni geldi: demet hesaplanınca hemen kurulur
	restacked: boolean, -- demetteki yeri değişti: sırası gelince yeniden kurulur
	reach: number, -- araç izdüşümü: şeritten bu kadar yakın araç hattın üstünde sayılır (LineRenderer.snap)
	color: Color3,
	transparency: number,
	thickness: number,
	y: number, -- şeridin orta yüksekliği
	scale: number, -- genişlik çarpanı
	width: number, -- uygulanan genişlik (stud)
	slot: number, -- yükseklik sırası (yalnız kalınlığı belirler; başka oyuncunun hattında 0)
	other: boolean, -- başka oyuncunun hattı (ClientLines.Diger altında)
	base: Color3, -- verilen renk (başka oyuncunun hattında soluklaştırılmadan önceki)
	maxParts: number, -- parça + disk üst sınırı
}

-- Yuvarlanacak köşe: yay yarıçapı ve kaç parçayla örnekleneceği
type Fillet = {
	index: number,
	bend: number,
	radius: number,
	pieces: number,
}

local FOLDER_NAME = "ClientLines"
local MAX_PARTS = 150 -- hat başına parça + disk üst sınırı
local ROUND_ANGLE = math.rad(10) -- bundan keskin köşeler yayla yuvarlanır
local SHARP_ANGLE = math.rad(22) -- yayı sığmayan köşe bundan keskinse disk konur; yumuşağı gönyeyle birleşir
local FILLET_RADIUS = 1.5 -- yay yarıçapı = şerit eni × bu
local FILLET_MIN = 0.5 -- yarıçap enin bu katına sığmıyorsa yay yerine disk (disk de o kadar yuvarlar)
local FILLET_STEPS = { math.rad(12), math.rad(18), math.rad(24), math.rad(30) } -- yay parçası başına dönüş
local MIN_SPACING = 1.5 -- birbirine bundan yakın noktalar birleştirilir (stud)
local MIN_GAP = 0.01 -- yuvarlanmış çizgide üst üste düşen noktalar (stud)
local TOLERANCE = 0.3 -- sadeleştirmede çizgiden en çok sapma (stud); parça sınırı aşılırsa büyütülür
local TOLERANCE_GROWTH = 1.3
local MAX_PASSES = 24 -- tolerans en çok 0,3 × 1,3²³ ≈ 125 stud'a çıkar
local BOTTOM_Y = City.ROAD_Y + 0.06 -- şeritlerin tabanı: yol yüzeyinin hemen üstü
local THICKNESS = 0.12 -- en alçak şeridin kalınlığı
local LAYER_STEP = 0.025 -- yükseklik sırası başına ek kalınlık (üst yüzler çakışmasın)
local JOINT_LIFT = 0.004 -- diskler şerit parçalarının kıl payı üstünde
local SLOT_COUNT = #Style.lines -- bir oyuncunun en çok hat sayısı kadar sıra
local PREVIEW_SLOT = SLOT_COUNT + 2 -- önizleme bütün hatlardan yüksek (hep üstte görünür)
local PREVIEW_SCALE = 0.8 -- önizleme gerçek hattan biraz ince
local PREVIEW_TRANSPARENCY = 0.35
-- Başka oyuncuların şeritleri: kalınlık 0,02 … 0,055 (OTHER_LAYERS katman; diskleri +0,004, en çok 0,059); kendi
-- hatlarının en ince kılıfı 0,064: üst yüzleri hep kendi kılıflarının ve şeritlerinin altında kalır, hiçbir yüz kendi
-- hattınınkiyle aynı yükseklikte değildir (kesişmede titreme olmaz)
local OTHER_THICKNESS = 0.02
local OTHER_LAYER_STEP = 0.005
local OTHER_LAYERS = 8
local OTHER_MAX_PARTS = 90 -- ince şeritte daha az parça yeter
local OTHER_BUILDS = 3 -- yeni gelen başka oyuncu şeridi: kare başına en çok bu kadar kurulur
local OTHER_FOLDER = "Diger"
local ZOOM_CHANGE = 0.15
local LANE_SPACING = 1.08 -- demette yan yana bantların aralığı = şerit eni × bu (arada kıl payı boşluk)
local SNAP_WINDOW = 24 -- araç izdüşümü: önce önceki parçanın iki yanında bu kadar parçaya bakılır
local SNAP_MARGIN = 6 -- erişim payı: sunucu aracı yol ortasının sağından ve köşeleri yuvarlatarak sürer
local MATERIAL = Enum.Material.SmoothPlastic -- başka oyuncuların şeritleri ve önizleme
local NEON = Enum.Material.Neon -- kendi hatları
local CASING_SCALE = 1.45 -- kılıfın eni = şerit eni × bu
local CASING_SHADE = 0.72 -- kılıf rengi: hattın rengi gece zeminine doğru bu kadar
-- Kılıf kalınlığı: 0,064 + sıra × 0,004 (en çok 0,112): bütün kendi şeritlerinin (en alçağı 0,12) altında kalır.
-- Kılıf diskleri yarım JOINT_LIFT yukarıda: bir sonraki sıranın kılıf parçasıyla aynı yüksekliğe düşmez
local CASING_THICKNESS = 0.064
local CASING_STEP = 0.004
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- silindiri dik çevirir (ekseni yerel X)

local root: Folder? = nil
local ribbons: { [string]: Ribbon } = {}
local slots: { [number]: string } = {} -- yükseklik sırası → hat kimliği
local others: { [string]: Ribbon } = {} -- başka oyuncuların hatları ("<UserId>:<hat>")
local otherRoot: Folder? = nil
local othersStacked = true -- başka oyuncuların demeti güncel mi
local preview: Ribbon? = nil
local connections: { RBXScriptConnection } = {}
local storeConnection: Signal.Connection? = nil
local zoomApplied = 0 -- genişliğin hesaplandığı kamera uzaklığı
local baseWidth = Style.LINE_WIDTH_MIN
local stacked = true -- demet güncel mi (güzergâh gelince ya da gidince false)
local geometryVersion = 0 -- her şerit kuruluşunda artar (araç çizici şeride oturtmayı yeniler)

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

-- i. noktadaki dönüş açısı (radyan, 0..π); uçlarda 0
local function bendAt(xs: { number }, zs: { number }, i: number): number
	if i <= 1 or i >= #xs then
		return 0
	end
	local ax, az = xs[i] - xs[i - 1], zs[i] - zs[i - 1]
	local bx, bz = xs[i + 1] - xs[i], zs[i + 1] - zs[i]
	return math.abs(math.atan2(ax * bz - az * bx, ax * bx + az * bz))
end

-- Bir köşenin yayı kaç parçayla örneklenir (step: parça başına en çok dönüş)
local function piecesFor(bend: number, step: number): number
	return math.max(math.ceil(bend / step - 1e-6), 1)
end

-- Bütün köşeler en kaba örneklemeyle yuvarlanırsa şeridin parça sayısı (üst sınır: yayı sığmayan köşeye konan
-- disk tek parçadır, yay en az bir)
local function roundedCount(xs: { number }, zs: { number }): number
	local count = #xs
	local coarse = FILLET_STEPS[#FILLET_STEPS]
	local parts = count + 1 -- (count − 1) parça ve iki uç diski
	for i = 2, count - 1 do
		local bend = bendAt(xs, zs, i)
		if bend > ROUND_ANGLE then
			parts += piecesFor(bend, coarse)
		end
	end
	return parts
end

-- Düz XZ dizisini çizginin ana noktalarına indirger: bozuk ve üst üste noktalar atılır, sonra köşeler
-- yuvarlansa da parça sınırına (maxParts) sığana kadar tolerans büyütülerek sadeleştirilir. İkiden az nokta kalırsa
-- boş döner.
local function simplify(flat: { number }, maxParts: number): ({ number }, { number })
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
	for _ = 1, MAX_PASSES do
		local keep = reduce(xs, zs, tolerance)
		local keptXs: { number } = {}
		local keptZs: { number } = {}
		for i = 1, #xs do
			if keep[i] then
				table.insert(keptXs, xs[i])
				table.insert(keptZs, zs[i])
			end
		end
		if roundedCount(keptXs, keptZs) <= maxParts then
			return keptXs, keptZs
		end
		tolerance *= TOLERANCE_GROWTH
	end

	-- hâlâ sığmadıysa (çok kıvrımlı, çok uzun çizgi): eşit aralıklı seyreltme; yaylar sığdığı kadar konur
	local sparseXs: { number } = {}
	local sparseZs: { number } = {}
	local last = #xs
	local previous = 0
	local segments = maxParts // 2 - 1 -- eşit aralıklı yedek çizginin parça sayısı
	for k = 0, segments do
		local index = 1 + math.round((last - 1) * k / segments)
		if index ~= previous then
			previous = index
			table.insert(sparseXs, xs[index])
			table.insert(sparseZs, zs[index])
		end
	end
	return sparseXs, sparseZs
end

-- Köşeleri yuvarlanmış şerit noktaları (width: şerit eni, maxParts: parça sınırı). ROUND_ANGLE'dan keskin her köşe,
-- iki komşu parçaya teğet bir daire yayıyla değiştirilir. Üçüncü dönüş: disk konacak noktalar (uçlar, yayı sığmayan
-- keskin köşeler).
local function rounded(
	xs: { number },
	zs: { number },
	width: number,
	maxParts: number
): ({ number }, { number }, { boolean })
	local count = #xs
	local bends: { number } = table.create(count, 0)
	local candidates: { Fillet } = {}
	local sharp = 0 -- yaysız kalırsa disk isteyen köşe
	for i = 2, count - 1 do
		local bend = bendAt(xs, zs, i)
		bends[i] = bend
		if bend > SHARP_ANGLE then
			sharp += 1
		end
		if bend > ROUND_ANGLE then
			local before = math.sqrt((xs[i] - xs[i - 1]) ^ 2 + (zs[i] - zs[i - 1]) ^ 2)
			local after = math.sqrt((xs[i + 1] - xs[i]) ^ 2 + (zs[i + 1] - zs[i]) ^ 2)
			-- teğet noktaları komşu parçaların yarısını geçmez (yanındaki köşenin yayıyla çakışmasın)
			local reach = math.min(before, after) / 2
			local radius = math.min(width * FILLET_RADIUS, reach / math.tan(bend / 2))
			if radius >= width * FILLET_MIN then
				table.insert(candidates, { index = i, bend = bend, radius = radius, pieces = 1 })
			end
		end
	end

	-- hepsinin sığdığı en ince örnekleme; hiçbiri sığmazsa en kabasıyla önce en keskin köşeler
	local plain = count - 1 + 2 + sharp -- yaysız şeridin parça sayısı
	local fitted = false
	for _, step in FILLET_STEPS do
		local parts = plain
		for _, fillet in candidates do
			fillet.pieces = piecesFor(fillet.bend, step)
			parts += fillet.pieces - (if fillet.bend > SHARP_ANGLE then 1 else 0)
		end
		if parts <= maxParts then
			fitted = true
			break
		end
	end
	local chosen: { [number]: Fillet } = {}
	if fitted then
		for _, fillet in candidates do
			chosen[fillet.index] = fillet
		end
	else
		table.sort(candidates, function(a: Fillet, b: Fillet): boolean
			return a.bend > b.bend
		end)
		local parts = plain
		for _, fillet in candidates do
			local extra = fillet.pieces - (if fillet.bend > SHARP_ANGLE then 1 else 0)
			if parts + extra <= maxParts then
				parts += extra
				chosen[fillet.index] = fillet
			end
		end
	end

	local outXs: { number } = {}
	local outZs: { number } = {}
	local discAt: { boolean } = {}
	local function emit(x: number, z: number, disc: boolean)
		local last = #outXs
		if last > 0 then
			local dx, dz = x - outXs[last], z - outZs[last]
			if dx * dx + dz * dz < MIN_GAP * MIN_GAP then
				if disc then
					outXs[last], outZs[last], discAt[last] = x, z, true
				end
				return
			end
		end
		table.insert(outXs, x)
		table.insert(outZs, z)
		table.insert(discAt, disc)
	end
	for i = 1, count do
		local fillet = chosen[i]
		if fillet then
			local ax, az = xs[i] - xs[i - 1], zs[i] - zs[i - 1]
			local bx, bz = xs[i + 1] - xs[i], zs[i + 1] - zs[i]
			local la = math.sqrt(ax * ax + az * az)
			ax, az = ax / la, az / la
			local side = if ax * bz - az * bx > 0 then 1 else -1 -- dönüş yönü
			local radius, bend = fillet.radius, fillet.bend
			local tangent = radius * math.tan(bend / 2)
			-- yay gelen parçaya T noktasında teğet; merkez T'den dönüş yönüne dik, yarıçap kadar içeride
			local tx, tz = xs[i] - ax * tangent, zs[i] - az * tangent
			local cx, cz = tx - side * az * radius, tz + side * ax * radius
			local vx, vz = tx - cx, tz - cz
			for j = 0, fillet.pieces do
				local angle = side * bend * j / fillet.pieces
				local c, s = math.cos(angle), math.sin(angle)
				emit(cx + vx * c - vz * s, cz + vx * s + vz * c, false)
			end
		else
			emit(xs[i], zs[i], i == 1 or i == count or bends[i] > SHARP_ANGLE)
		end
	end
	return outXs, outZs, discAt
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
	part.Material = if ribbon.cased then NEON else MATERIAL
	part.Color = ribbon.color
	part.Transparency = ribbon.transparency
	return part
end

-- Kılıf parçası: koyu, düz, şeridin altında
local function makeCasing(ribbon: Ribbon, name: string, disc: boolean): Part
	local part = makePart(ribbon, name, disc)
	part.Material = MATERIAL
	part.Color = ribbon.casingColor
	return part
end

-- Listeyi istenen sayıya getirir: fazlası silinir, eksiği kurulur (yeniler henüz ebeveynsiz)
local function fit(
	ribbon: Ribbon,
	list: { Part },
	wanted: number,
	name: string,
	disc: boolean,
	maker: ((Ribbon, string, boolean) -> Part)?
)
	while #list > wanted do
		local extra = table.remove(list)
		if extra then
			extra:Destroy()
		end
	end
	local make: (Ribbon, string, boolean) -> Part = if maker then maker else makePart
	while #list < wanted do
		table.insert(list, make(ribbon, name, disc))
	end
end

-- Parçaları geçerli genişliğe göre yerleştirir. Disksiz dönemeçte iki parça, dış kenarları buluşacak kadar
-- uzatılır (gönye payı = genişlik × tan(açı / 2) / 2): boşluk da köşe çıkıntısı da kalmaz.
local function layout(ribbon: Ribbon)
	local xs, zs, miters = ribbon.xs, ribbon.zs, ribbon.miters
	local width, thickness, y = ribbon.width, ribbon.thickness, ribbon.y
	for i, part in ribbon.segments do
		local ax, az, bx, bz = xs[i], zs[i], xs[i + 1], zs[i + 1]
		local dx, dz = bx - ax, bz - az
		local length = math.max(math.sqrt(dx * dx + dz * dz), 1e-3)
		local ux, uz = dx / length, dz / length
		local before, after = miters[i] * width, miters[i + 1] * width
		local slide = (after - before) / 2 -- uzatma iki uçta eşit değilse orta nokta kayar
		local mx, mz = (ax + bx) / 2 + ux * slide, (az + bz) / 2 + uz * slide
		part.Size = Vector3.new(width, thickness, length + before + after)
		-- parçanın Z ekseni çizgi boyunca: ön (ux, 0, uz)
		part.CFrame = CFrame.new(mx, y, mz, -uz, 0, -ux, 0, 1, 0, ux, 0, -uz)
	end
	local discs = ribbon.discs
	for k, part in ribbon.joints do
		local i = discs[k]
		part.Size = Vector3.new(thickness, width, width)
		part.CFrame = CFrame.new(xs[i], y + JOINT_LIFT, zs[i]) * UPRIGHT
	end
	if not ribbon.cased then
		return
	end
	-- kılıf: aynı çizgi, daha geniş (gönye payı da enle büyür), daha ince ve en altta
	local casingWidth = width * CASING_SCALE
	local casingThickness = ribbon.casingThickness
	local casingY = BOTTOM_Y + casingThickness / 2
	for i, part in ribbon.casings do
		local ax, az, bx, bz = xs[i], zs[i], xs[i + 1], zs[i + 1]
		local dx, dz = bx - ax, bz - az
		local length = math.max(math.sqrt(dx * dx + dz * dz), 1e-3)
		local ux, uz = dx / length, dz / length
		local before, after = miters[i] * casingWidth, miters[i + 1] * casingWidth
		local slide = (after - before) / 2
		local mx, mz = (ax + bx) / 2 + ux * slide, (az + bz) / 2 + uz * slide
		part.Size = Vector3.new(casingWidth, casingThickness, length + before + after)
		part.CFrame = CFrame.new(mx, casingY, mz, -uz, 0, -ux, 0, 1, 0, ux, 0, -uz)
	end
	for k, part in ribbon.casingJoints do
		local i = discs[k]
		part.Size = Vector3.new(casingThickness, casingWidth, casingWidth)
		part.CFrame = CFrame.new(xs[i], casingY + JOINT_LIFT / 2, zs[i]) * UPRIGHT
	end
end

-- Şeridi ana noktalarından ve geçerli genişlikten kurar (var olan parçalar yeniden kullanılır)
local function build(ribbon: Ribbon)
	local xs, zs, discAt = rounded(ribbon.baseXs, ribbon.baseZs, ribbon.width, ribbon.maxParts)
	local count = #xs
	local miters: { number } = table.create(count, 0)
	local discs: { number } = {}
	for i = 1, count do
		if discAt[i] then
			table.insert(discs, i)
		else
			miters[i] = math.tan(bendAt(xs, zs, i) / 2) / 2
		end
	end
	ribbon.xs, ribbon.zs, ribbon.miters, ribbon.discs = xs, zs, miters, discs
	geometryVersion += 1
	local segments, joints = ribbon.segments, ribbon.joints
	fit(ribbon, segments, math.max(count - 1, 0), "Serit", false)
	fit(ribbon, joints, #discs, "Dirsek", true)
	if ribbon.cased then
		fit(ribbon, ribbon.casings, math.max(count - 1, 0), "Kilif", false, makeCasing)
		fit(ribbon, ribbon.casingJoints, #discs, "KilifDirsek", true, makeCasing)
	end
	layout(ribbon)
	local folder = ribbon.folder
	for _, list in { segments, joints, ribbon.casings, ribbon.casingJoints } do
		for _, part in list do
			if part.Parent ~= folder then
				part.Parent = folder
			end
		end
	end
end

-- (x, z)'ye en yakın şerit parçası first..last arasında: parça sırası, izdüşüm noktası, uzaklık karesi
local function nearestOn(
	xs: { number },
	zs: { number },
	x: number,
	z: number,
	first: number,
	last: number
): (number, number, number, number)
	local best, bestX, bestZ, bestSquared = 0, x, z, math.huge
	for i = first, last do
		local x0, z0 = xs[i], zs[i]
		local dx, dz = xs[i + 1] - x0, zs[i + 1] - z0
		local lengthSquared = dx * dx + dz * dz
		local t = 0
		if lengthSquared > 1e-9 then
			t = math.clamp(((x - x0) * dx + (z - z0) * dz) / lengthSquared, 0, 1)
		end
		local px, pz = x0 + dx * t, z0 + dz * t
		local ex, ez = x - px, z - pz
		local squared = ex * ex + ez * ez
		if squared < bestSquared then
			best, bestX, bestZ, bestSquared = i, px, pz, squared
		end
	end
	return best, bestX, bestZ, bestSquared
end

-- Yeni şerit (henüz noktasız). slot: kendi hattının yükseklik sırası (kalınlık ondan); other: başka oyuncunun hattı
-- (kalınlık layer'dan, renk soluk, ince, az parçalı)
local function newRibbon(
	name: string,
	color: Color3,
	transparency: number,
	slot: number,
	scale: number,
	other: boolean?,
	layer: number?
): Ribbon
	local folder = Instance.new("Folder")
	folder.Name = name
	local thickness = THICKNESS + slot * LAYER_STEP
	if other then
		thickness = OTHER_THICKNESS + (layer or 0) * OTHER_LAYER_STEP
	end
	local cased = not other and slot <= SLOT_COUNT -- kendi hattı (önizleme ve başka oyuncular kılıfsız)
	return {
		folder = folder,
		segments = {},
		joints = {},
		casings = {},
		casingJoints = {},
		cased = cased,
		casingColor = color:Lerp(Style.map.land, CASING_SHADE),
		casingThickness = CASING_THICKNESS + math.max(slot, 0) * CASING_STEP,
		baseXs = {},
		baseZs = {},
		xs = {},
		zs = {},
		miters = {},
		discs = {},
		flat = {},
		path = LineBundle.path({}),
		lanes = {},
		spacing = 0,
		pending = false,
		restacked = false,
		reach = 0,
		color = if other then Style.mute(color) else color,
		transparency = transparency,
		thickness = thickness,
		y = BOTTOM_Y + thickness / 2,
		scale = scale,
		width = baseWidth * scale,
		slot = if other then 0 else slot,
		other = other == true,
		base = color,
		maxParts = if other then OTHER_MAX_PARTS else MAX_PARTS,
	}
end

-- Hattın yükseklik sırası: kimliğindeki sayıya göre (aynı hat hep aynı sırada); doluysa sıradaki boş sıra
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
	local start = seed % SLOT_COUNT
	for offset = 0, SLOT_COUNT - 1 do
		local slot = (start + offset) % SLOT_COUNT + 1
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
	stacked = false -- demetteki komşuları ortaya kayar
end

-- Kimlikteki sayı ("h12" → 12; sayısız kimlik en sona)
local function lineNumber(lineId: string): number
	local digits = string.match(lineId, "%d+")
	local parsed = if digits then tonumber(digits) else nil
	return parsed or math.huge
end

-- Demetteki öncelik (her istemcide ve her hesapta aynı): kimlikteki sayı, sonra kimlik
local function lineBefore(a: string, b: string): boolean
	local numberA, numberB = lineNumber(a), lineNumber(b)
	if numberA ~= numberB then
		return numberA < numberB
	end
	return a < b
end

-- İki şerit dizisi aynı kaydırmayı mı verir (hiç kaydırmayanlar uzunluktan bağımsız aynıdır)
local function sameLanes(a: { number }, b: { number }): boolean
	if not LineBundle.shifted(a) and not LineBundle.shifted(b) then
		return true
	end
	return sameFlat(a, b)
end

-- Başka oyuncuların demetindeki öncelik: anahtar sırası (her hesapta aynı)
local function keyBefore(a: string, b: string): boolean
	return a < b
end

-- Bir şerit grubunun demetini yeniden hesaplar (hangi hat hangi yol parçasında kaçıncı bantta). Kendi hatları ve
-- başka oyuncuların hatları ayrı demettir (birbirine karışmaz). Yeri değişen şeritler işaretlenir.
local function restack(group: { [string]: Ribbon }, before: (string, string) -> boolean)
	local ids: { string } = {}
	for lineId in group do
		table.insert(ids, lineId)
	end
	table.sort(ids, before)
	local paths: { LineBundle.Path } = {}
	for i, lineId in ids do
		paths[i] = group[lineId].path
	end
	local lanes = LineBundle.lanes(paths)
	for i, lineId in ids do
		local ribbon = group[lineId]
		if not sameLanes(ribbon.lanes, lanes[i]) then
			ribbon.restacked = true
		end
		ribbon.lanes = lanes[i]
	end
end

-- Hat şeridini geçerli genişlikle kurar. Demetteyse noktalar bant aralığı kadar kaydırılır; kaydırma değiştiyse
-- (yeni güzergâh, demette yer ya da en değişti) kaydırılmış çizgi yeniden sadeleştirilir.
local function refresh(ribbon: Ribbon)
	local width = baseWidth * ribbon.scale
	local spacing = if LineBundle.shifted(ribbon.lanes) then width * LANE_SPACING else 0
	if ribbon.pending or ribbon.restacked or spacing ~= ribbon.spacing then
		local flat = if spacing > 0 then LineBundle.offset(ribbon.path, ribbon.lanes, spacing) else ribbon.flat
		ribbon.baseXs, ribbon.baseZs = simplify(flat, ribbon.maxParts)
		ribbon.spacing = spacing
	end
	ribbon.pending, ribbon.restacked = false, false
	ribbon.width = width
	local widest = 0
	if spacing > 0 then
		for _, lane in ribbon.lanes do
			widest = math.max(widest, math.abs(lane))
		end
	end
	ribbon.reach = widest * spacing + width / 2 + SNAP_MARGIN
	build(ribbon)
	local parent = if ribbon.other then otherRoot else root
	if parent and ribbon.folder.Parent ~= parent then
		ribbon.folder.Parent = parent
	end
end

local function onRoute(lineId: any, points: any)
	if typeof(lineId) ~= "string" then
		return
	end
	if typeof(points) ~= "table" or not root then
		removeLine(lineId)
		return
	end
	local flat = points :: { number }
	local existing: Ribbon? = ribbons[lineId]
	if existing and sameFlat(existing.flat, flat) then
		return -- aynı güzergâh yeniden geldi (RequestSync)
	end
	if #simplify(flat, MAX_PARTS) < 2 then
		removeLine(lineId)
		return
	end
	local ribbon: Ribbon
	if existing then
		ribbon = existing
	else
		local slot = slotFor(lineId)
		slots[slot] = lineId
		ribbon = newRibbon(lineId, Style.lineColorFor(lineId), 0, slot, 1)
		ribbons[lineId] = ribbon
	end
	ribbon.flat = flat
	ribbon.path = LineBundle.path(flat)
	ribbon.pending = true
	stacked = false -- şerit bir sonraki karede, demet hesaplanınca kurulur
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

-- Önizleme şeridini yeni genişlikte yeniden kurar (yay yarıçapı enle değişir)
local function applyWidth(ribbon: Ribbon, width: number)
	ribbon.width = width
	if #ribbon.baseXs >= 2 then
		build(ribbon)
	end
end

-- Başka oyuncunun hattının şeridini kaldırır
local function removeOther(key: string)
	local ribbon = others[key]
	if not ribbon then
		return
	end
	others[key] = nil
	ribbon.folder:Destroy()
	othersStacked = false
end

-- Başka oyuncunun hattının kalınlık katmanı: anahtardan (aynı hat hep aynı katmanda)
local function layerFor(key: string): number
	local seed = 0
	for i = 1, #key do
		seed += string.byte(key, i) * i
	end
	return seed % OTHER_LAYERS
end

-- Yakınlaşma belirgin değişince genişlik yeniden hesaplanır. Güzergâh gelip gittiyse demet bir kez yeniden
-- hesaplanır ve yeni gelen kendi güzergâhları hemen kurulur (başka oyuncularınkiler kare başına OTHER_BUILDS tane);
-- genişliği ya da demetteki yeri değişen şeritlerden kare başına en çok biri yeniden kurulur, önce kendi hatları.
local function onHeartbeat()
	local distance = Camera.distance()
	if math.abs(distance - zoomApplied) > zoomApplied * ZOOM_CHANGE then
		zoomApplied = distance
		baseWidth = math.clamp(distance * Style.LINE_WIDTH_PER_STUD, Style.LINE_WIDTH_MIN, Style.LINE_WIDTH_MAX)
	end
	if not stacked then
		stacked = true
		restack(ribbons, lineBefore)
		for _, ribbon in ribbons do
			if ribbon.pending then
				refresh(ribbon)
			end
		end
	end
	if not othersStacked then
		othersStacked = true
		restack(others, keyBefore)
	end
	local builds = OTHER_BUILDS
	for _, ribbon in others do
		if builds <= 0 then
			break
		end
		if ribbon.pending then
			builds -= 1
			refresh(ribbon)
		end
	end
	local shown = preview
	if shown and shown.width ~= baseWidth * shown.scale then
		applyWidth(shown, baseWidth * shown.scale)
		return
	end
	for _, ribbon in ribbons do
		if ribbon.restacked or ribbon.width ~= baseWidth * ribbon.scale then
			refresh(ribbon)
			return
		end
	end
	if builds < OTHER_BUILDS then
		return -- bu karede başka oyuncu şeridi kuruldu
	end
	for _, ribbon in others do
		if not ribbon.pending and (ribbon.restacked or ribbon.width ~= baseWidth * ribbon.scale) then
			refresh(ribbon)
			return
		end
	end
end

--- Hat açılırken önizleme şeridi (koyu, yarı saydam): düz XZ dizisi; nil ya da boş dizi önizlemeyi kaldırır.
function LineRenderer.setPreview(points: { number }?)
	local parent = root
	local current = preview
	local xs: { number }, zs: { number } = {}, {}
	if points and parent then
		xs, zs = simplify(points, MAX_PARTS)
	end
	if #xs < 2 or not parent then
		if current then
			current.folder.Parent = nil
		end
		return
	end
	local ribbon = current or newRibbon("Onizleme", Style.map.glow, PREVIEW_TRANSPARENCY, PREVIEW_SLOT, PREVIEW_SCALE)
	preview = ribbon
	ribbon.width = baseWidth * ribbon.scale
	ribbon.baseXs, ribbon.baseZs = xs, zs
	build(ribbon)
	if ribbon.folder.Parent ~= parent then
		ribbon.folder.Parent = parent
	end
end

--- Başka oyuncunun hattı: key "<UserId>:<hat>", flat düz XZ dizisi (yol ortası), color hattın kendi rengi (şerit
--- onun soluk tonuyla çizilir). flat nil ya da ikiden az noktalıysa şerit kalkar. Aynı güzergâh ve renk yeniden
--- gelirse şerit yerinde kalır; şerit sonraki karelerde (kare başına birkaç tane) kurulur.
function LineRenderer.setOther(key: string, flat: { number }?, color: Color3?)
	if not flat or not otherRoot then
		removeOther(key)
		return
	end
	local base = color or Style.lineColorFor(key)
	local existing: Ribbon? = others[key]
	if existing and existing.base == base and sameFlat(existing.flat, flat) then
		return
	end
	if #simplify(flat, OTHER_MAX_PARTS) < 2 then
		removeOther(key)
		return
	end
	local ribbon: Ribbon
	if existing then
		ribbon = existing
		if existing.base ~= base then
			ribbon.base = base
			ribbon.color = Style.mute(base)
			for _, part in ribbon.segments do
				part.Color = ribbon.color
			end
			for _, part in ribbon.joints do
				part.Color = ribbon.color
			end
		end
	else
		ribbon = newRibbon(key, base, 0, 0, Style.LINE_OTHER_SCALE, true, layerFor(key))
		others[key] = ribbon
	end
	ribbon.flat = flat
	ribbon.path = LineBundle.path(flat)
	ribbon.pending = true
	othersStacked = false
end

--- Çizilen başka oyuncu hatlarının sayısı.
function LineRenderer.otherCount(): number
	local count = 0
	for _ in others do
		count += 1
	end
	return count
end

--- Hattın çizilen şeridinde (x, z)'ye en yakın nokta (araçlar hatlarının şeridinin üstünden gitsin diye). lineId:
--- kendi hattının kimliği ya da başka oyuncunun hattının anahtarı ("<UserId>:<hat>"). Dönüş: bulundu mu, şeritteki
--- nokta (x, z), o parçanın birim yönü (x, z), parça sırası (bir sonraki aramaya ipucu), uzaklık ve erişim (demet
--- kaydırması + yarım en + pay: bundan yakın araç hattın üstünde sayılır). Şerit yoksa (çizilmeyen başka oyuncu
--- hattı, henüz kurulmamış güzergâh) bulunamadı döner. hint: önceki aramanın parçası (0: yok); önce onun çevresine
--- bakılır, orada erişimden uzak kalırsa bütün şeride.
function LineRenderer.snap(
	lineId: string,
	x: number,
	z: number,
	hint: number
): (boolean, number, number, number, number, number, number, number)
	local ribbon = ribbons[lineId] or others[lineId]
	if not ribbon or ribbon.pending then
		return false, x, z, 0, 0, 0, math.huge, 0
	end
	local xs, zs = ribbon.xs, ribbon.zs
	local last = math.min(#xs, #zs) - 1
	if last < 1 then
		return false, x, z, 0, 0, 0, math.huge, 0
	end
	local reach = ribbon.reach
	local seg, px, pz, squared = 0, x, z, math.huge
	if hint >= 1 and hint <= last then
		local first, final = math.max(hint - SNAP_WINDOW, 1), math.min(hint + SNAP_WINDOW, last)
		seg, px, pz, squared = nearestOn(xs, zs, x, z, first, final)
	end
	if squared > reach * reach then
		seg, px, pz, squared = nearestOn(xs, zs, x, z, 1, last)
	end
	if seg < 1 then
		return false, x, z, 0, 0, 0, math.huge, 0
	end
	local dx, dz = xs[seg + 1] - xs[seg], zs[seg + 1] - zs[seg]
	local length = math.sqrt(dx * dx + dz * dz)
	if length > 1e-6 then
		dx, dz = dx / length, dz / length
	else
		dx, dz = 0, 0
	end
	return true, px, pz, dx, dz, seg, math.sqrt(squared), reach
end

--- Şerit geometrisinin sürümü: herhangi bir şerit yeniden kurulunca değişir.
function LineRenderer.version(): number
	return geometryVersion
end

--- Hattın haritadaki rengi (Style.lineColorFor ile aynı); arayüz aynı rengi kullanabilsin diye.
function LineRenderer.colorOf(lineId: string): Color3?
	local ribbon: Ribbon? = ribbons[lineId]
	return if ribbon then ribbon.color else Style.lineColorFor(lineId)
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
	local other = Instance.new("Folder")
	other.Name = OTHER_FOLDER
	other.Parent = created
	otherRoot = other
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
	table.clear(others)
	stacked = true
	othersStacked = true
	preview = nil
	local folder = root
	if folder then
		folder:Destroy()
	end
	root = nil
	otherRoot = nil
end

return LineRenderer
