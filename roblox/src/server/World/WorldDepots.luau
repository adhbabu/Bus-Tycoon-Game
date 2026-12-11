--!strict
-- Dünya haritasının garajları (yalnız dünya sunucusu; City.DEPOTS = RegionLoader.DEPOT_SITES, büyük şehirlerin
-- yanında 16 arsa). Şehirdeki ayrıntılı garaj yerine sade bir avlu: tek levha (sahibin rengi) ve kuş bakışı okunan
-- tabela (sahibin adı). Park yerleri koçlara göre geniş: 7 sütun × 4 sıra (7 × 36 stud), ön sıra yola en yakın.
-- Systems/World'ün garaj sözleşmesini (build, parkingSlots, setOwner, setLevel, markPainted) uygular.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)
local Parts = require(script.Parent.Parts)

local WorldDepots = {}

local EMPTY_SIGN = "BOŞ GARAJ · FREE GARAGE"
local COLUMNS = 7
local ROWS = 4
local SLOT_COUNT = 25
local COLUMN_PITCH = 7 -- koç eni 3,6 × 1,4
local ROW_PITCH = 36 -- en uzun koç 24 × 1,4
local FRONT_U = 0 -- ön sıra arsa merkezinde (kapı Systems/BusSim GATE_DISTANCE = 23 stud önde)
local PAD_TOP = 0.22
local SIGN_SIZE = Vector2.new(48, 12)

type Sign = { pad: BasePart, label: TextLabel }

local signs: { [number]: Sign } = {}
local owners: { [number]: { name: string?, color: Color3? } } = {}

-- Arsanın yerel çerçevesi: merkez arsada, LookVector yola bakar
local function frameOf(index: number): CFrame?
	local depot = City.depot(index)
	if not depot then
		return nil
	end
	local position = Vector3.new(depot.plotX, City.ROAD_Y, depot.plotZ)
	return CFrame.lookAt(position, position + Vector3.new(depot.dirX, 0, depot.dirZ))
end

local function slotCenter(column: number, row: number): (number, number)
	local u = FRONT_U - row * ROW_PITCH
	local v = (column - (COLUMNS - 1) / 2) * COLUMN_PITCH
	return u, v
end

local function apply(index: number)
	local sign = signs[index]
	if not sign then
		return
	end
	local owner = owners[index]
	local name = if owner then owner.name else nil
	if name and name ~= "" then
		sign.label.Text = name
		sign.pad.Color = (if owner then owner.color else nil) or Style.world.urban
	else
		sign.label.Text = EMPTY_SIGN
		sign.pad.Color = Style.world.urban
	end
end

--- 25 park yeri: ön sıradan başlar, sıra içinde ortadaki sütunlar önce. Konum otobüsün taban ortası.
function WorldDepots.parkingSlots(index: number): { CFrame }
	local slots: { CFrame } = {}
	local frame = frameOf(index)
	if not frame then
		return slots
	end
	local order = { 3, 2, 4, 1, 5, 0, 6 }
	for row = 0, ROWS - 1 do
		for _, column in order do
			if #slots < SLOT_COUNT then
				local u, v = slotCenter(column, row)
				-- yerel −Z ileri (LookVector): u ileri uzaklık
				table.insert(slots, frame * CFrame.new(v, 0, -u))
			end
		end
	end
	return slots
end

function WorldDepots.setOwner(index: number, ownerName: string?, color: Color3?)
	owners[index] = { name = ownerName, color = color }
	apply(index)
end

function WorldDepots.setLevel(index: number, level: number)
	local sign = signs[index]
	if sign then
		sign.pad:SetAttribute("Level", level)
	end
end

function WorldDepots.markPainted() end

--- Garaj avlularını `parent` altına kurar (Depots klasörü).
function WorldDepots.build(parent: Instance)
	local folder = Parts.folder(parent, "Depots")
	local depthU = ROWS * ROW_PITCH
	local widthV = COLUMNS * COLUMN_PITCH + 4
	local middleU = FRONT_U + ROW_PITCH / 2 - depthU / 2
	for _, depot in City.DEPOTS do
		local frame = frameOf(depot.index)
		if not frame then
			continue
		end
		local model = Instance.new("Model")
		model.Name = `Depot{depot.index}`
		model:SetAttribute("DepotIndex", depot.index)
		model:SetAttribute("DepotName", depot.name)
		local padFrame = frame * CFrame.new(0, PAD_TOP - City.ROAD_Y - 0.1, -middleU)
		local pad = Parts.part(model, "Yard", Vector3.new(widthV, 0.2, depthU), padFrame, Style.world.urban)
		local gui = Instance.new("BillboardGui")
		gui.Name = "OwnerSign"
		gui.Size = UDim2.fromScale(SIGN_SIZE.X, SIGN_SIZE.Y)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
		gui.LightInfluence = 0
		gui.MaxDistance = 2500
		local label = Instance.new("TextLabel")
		label.Name = "OwnerLabel"
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.BuilderSansExtraBold
		label.TextScaled = true
		label.TextColor3 = Style.world.regionEdge
		label.Text = EMPTY_SIGN
		label.Parent = gui
		gui.Adornee = pad
		gui.Parent = pad
		model.PrimaryPart = pad
		model.Parent = folder
		signs[depot.index] = { pad = pad, label = label }
		apply(depot.index)
	end
end

return WorldDepots
