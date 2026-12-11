--!strict
-- Dünya kurucusunun parça yardımcıları (yollar, köprüler ve süs kurucuları ortak kullanır). Her parça sabit
-- (Anchored) ve süstür: çarpışma, sorgu, dokunma ve gölge kapalı; gölge isteyen Parts.shadow ile açar.
-- Parçalar hazır kalıptan kopyalanır: on binlerce parça hızlı kurulur.

local Parts = {}

local SLICE = 0.05 -- saniye: bu kadar kesintisiz hesaptan sonra bir kare beklenir (bkz. Parts.pacer)

local lastYield = os.clock()

local function prepare(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
end

local blockTemplate = Instance.new("Part")
prepare(blockTemplate)

local wedgeTemplate = Instance.new("WedgePart")
prepare(wedgeTemplate)

-- Kopyanın değişen özellikleri; Parent en son verilir.
local function place(
	part: BasePart,
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
)
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	if material then
		part.Material = material
	end
	part.Parent = parent
end

--- Dikdörtgen parça (varsayılan malzeme SmoothPlastic).
function Parts.part(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local part = blockTemplate:Clone() :: Part
	place(part, parent, name, size, cframe, color, material)
	return part
end

--- Biçimli parça (küre, silindir…). Silindirin ekseni cframe'in yerel X'idir.
function Parts.shaped(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	shape: Enum.PartType,
	material: Enum.Material?
): Part
	local part = blockTemplate:Clone() :: Part
	part.Shape = shape
	place(part, parent, name, size, cframe, color, material)
	return part
end

--- Kama: eğik yüz yerel −Z'ye (öne) iner, yüksek kenar arkada (+Z).
function Parts.wedge(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): WedgePart
	local part = wedgeTemplate:Clone() :: WedgePart
	place(part, parent, name, size, cframe, color, material)
	return part
end

--- Parçaya gölge düşürtür (yüksek, siluet veren parçalar için) ve parçayı döndürür.
function Parts.shadow(part: BasePart): BasePart
	part.CastShadow = true
	return part
end

--- Parçanın bir yüzüne yazı (SurfaceGui + TextLabel). Etiketi döndürür.
function Parts.sign(part: BasePart, face: Enum.NormalId, text: string, color: Color3, labelName: string?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Sign" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Name = labelName or "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.92, 0.8)
	label.Position = UDim2.fromScale(0.04, 0.1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = part
	return label
end

--- Tohumlu, tekrarlanabilir rastgele sayı üreteci: her çağrı [0, 1) aralığında bir sayı verir.
function Parts.rng(seed: number): () -> number
	local state = math.floor(seed) % 4294967296
	local function step(): number
		state = (state * 1664525 + 1013904223) % 4294967296
		return bit32.bxor(state, bit32.rshift(state, 16)) / 4294967296
	end
	-- ilk değerler tohuma fazla benzer: atlanır
	for _ = 1, 3 do
		step()
	end
	return step
end

--- Uzun kurulumlar için soluk aldırıcı: dönen işlev kurulan her öğe için bir kez çağrılır. Her `every` çağrıda
--- saate bakar; son beklemeden beri SLICE saniye hesap yapılmışsa task.wait() ile bir kare bekler. Böylece kurulum
--- betik zaman aşımına uğramaz, sunucu da kurulum boyunca donmaz.
function Parts.pacer(every: number): () -> ()
	local interval = math.max(1, math.floor(every))
	local calls = 0
	return function()
		calls += 1
		if calls >= interval then
			calls = 0
			if os.clock() - lastYield >= SLICE then
				task.wait()
				lastYield = os.clock()
			end
		end
	end
end

--- "#RRGGBB" → Color3.
function Parts.hex(text: string): Color3
	return Color3.fromHex(text)
end

--- Adlı klasör (Parent hemen verilir: içi sonradan dolar).
function Parts.folder(parent: Instance, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

return Parts
