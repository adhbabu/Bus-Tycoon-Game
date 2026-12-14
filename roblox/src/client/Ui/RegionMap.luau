--!strict
-- Küçük dünya kartı: beş bölgenin dünya haritasındaki yeri (Shared/RegionSketch: sınırlar ve en kalabalık şehirler).
-- Deniz mavisi zeminde her bölge yuvarlak köşeli bir levha, üstünde şehirleri küçük noktalar. Levhanın hâli boyanır:
-- "open" açık bölge (yeşil), "locked" kilitli (gri), "focus" gösterilen bölge (mercan). Bölge seçim kartı (CityScreen)
-- ve rebirth paneli kullanır; şehir sunucularında bölge verisi olmadığından bu özetle çizilir. Kart bir kez kurulur
-- (bölge başına bir levha + en çok DOTS nokta), sonra yalnız renkleri değişir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cities = require(Shared:WaitForChild("Cities"))
local RegionSketch = require(Shared:WaitForChild("RegionSketch"))
local Style = require(Shared:WaitForChild("Style"))

local Components = require(script.Parent.Components)
local Theme = require(script.Parent.Theme)

export type State = "open" | "locked" | "focus"
export type Map = {
	frame: Frame,
	paint: (states: { [string]: State }) -> (),
}

local DOTS = 8 -- bölge başına çizilen şehir
local PAD = 0.06 -- kenar payı (kartın oranı)
local MIN_BOX = 5 -- levhanın en küçük kenarı (piksel)
local DOT = 2

local FILL: { [State]: Color3 } = {
	open = Theme.Colors.moneyLight,
	locked = Style.world.locked,
	focus = Theme.Colors.accent:Lerp(Theme.Colors.white, 0.55),
}
local INK: { [State]: Color3 } = {
	open = Theme.Colors.money,
	locked = Theme.Colors.textSoft,
	focus = Theme.Colors.accent,
}

-- Bütün bölgelerin kapladığı alan (stud)
local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
for _, region in Cities.REGIONS do
	local sketch = RegionSketch[region.id]
	if sketch then
		minX, minZ = math.min(minX, sketch.minX), math.min(minZ, sketch.minZ)
		maxX, maxZ = math.max(maxX, sketch.maxX), math.max(maxZ, sketch.maxZ)
	end
end

local RegionMap = {}

--- Bölgenin şehir sayısı (seçim kartının alt satırı).
function RegionMap.cities(id: string): number
	local sketch = RegionSketch[id]
	return if sketch then sketch.cities else 0
end

--- width × height piksellik kart kurar; paint ile bölgelerin hâli boyanır (verilmeyen bölge "locked").
function RegionMap.new(name: string, width: number, height: number): Map
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Style.worldUi.sea
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromOffset(width, height)
	frame.ClipsDescendants = true
	Components.corner(frame, UDim.new(0, 6))

	local spanX, spanZ = maxX - minX, maxZ - minZ
	local usableW, usableH = width * (1 - PAD * 2), height * (1 - PAD * 2)
	local scale = math.min(usableW / spanX, usableH / spanZ)
	local offsetX = (width - spanX * scale) / 2
	local offsetY = (height - spanZ * scale) / 2
	local function at(x: number, z: number): (number, number)
		return offsetX + (x - minX) * scale, offsetY + (z - minZ) * scale
	end

	local boxes: { [string]: Frame } = {}
	local dots: { [string]: { Frame } } = {}
	for _, region in Cities.REGIONS do
		local sketch = RegionSketch[region.id]
		if sketch then
			local x0, y0 = at(sketch.minX, sketch.minZ)
			local x1, y1 = at(sketch.maxX, sketch.maxZ)
			local w, h = math.max(x1 - x0, MIN_BOX), math.max(y1 - y0, MIN_BOX)
			local box = Instance.new("Frame")
			box.Name = region.id
			box.BorderSizePixel = 0
			box.Position = UDim2.fromOffset(math.floor((x0 + x1 - w) / 2), math.floor((y0 + y1 - h) / 2))
			box.Size = UDim2.fromOffset(math.ceil(w), math.ceil(h))
			Components.corner(box, UDim.new(0, 3))
			box.Parent = frame
			boxes[region.id] = box
			local list: { Frame } = {}
			for index = 1, math.min(DOTS, #sketch.dots // 2) do
				local px, py = at(sketch.dots[index * 2 - 1], sketch.dots[index * 2])
				local dot = Instance.new("Frame")
				dot.Name = "Sehir"
				dot.BorderSizePixel = 0
				dot.AnchorPoint = Vector2.new(0.5, 0.5)
				dot.Position = UDim2.fromOffset(math.floor(px), math.floor(py))
				dot.Size = UDim2.fromOffset(DOT, DOT)
				dot.ZIndex = 2
				dot.Parent = frame
				table.insert(list, dot)
			end
			dots[region.id] = list
		end
	end

	local function paint(states: { [string]: State })
		for id, box in boxes do
			local state: State = states[id] or "locked"
			box.BackgroundColor3 = FILL[state]
			box:SetAttribute("Durum", state) -- denemeler okur
			for _, dot in dots[id] do
				dot.BackgroundColor3 = INK[state]
			end
		end
	end
	paint({})
	return { frame = frame, paint = paint }
end

return RegionMap
