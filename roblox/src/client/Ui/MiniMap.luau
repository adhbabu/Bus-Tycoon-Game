--!strict
-- Mini harita: CityLayout'tan kuşbakışı şehir (yollar, adalar, sahil, garajlar, duraklar). Duraklara dokunulur;
-- seçili iki durak arasındaki yol çizilir. Kuzey (-Z) yukarıda. Kare çerçeve, ölçek tabanlı.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityLayout = require(Shared:WaitForChild("CityLayout"))
local RoadGraph = require(Shared:WaitForChild("Util"):WaitForChild("RoadGraph"))

local Components = require(script.Parent.Components)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local MiniMap = {}

export type MiniMap = {
	frame: Frame,
	setSelection: (a: string?, b: string?) -> (),
	setRoute: (points: { RoadGraph.Point }?) -> (),
	setGarage: (index: number) -> (),
}

type StopDot = {
	button: TextButton,
	dot: Frame,
	letter: TextLabel,
	stroke: UIStroke,
}

-- Haritanın kapsadığı yarı genişlik: çevre yolu + garaj arsaları + biraz pay
local EXTENT = CityLayout.HALF + CityLayout.ROAD / 2 + CityLayout.GARAGE_GAP + CityLayout.GARAGE_SIZE + 14
local SPAN = EXTENT * 2
local ROUTE_THICKNESS = 5
local BLOCK_COLOR = Color3.fromHex("EFE4CC")
local PARK_COLOR = Color3.fromHex("A8D08D")
local PLAZA_COLOR = Color3.fromHex("F6EBD3")

local function sx(x: number): number
	return (x + EXTENT) / SPAN
end

local function sz(z: number): number
	return (z + EXTENT) / SPAN
end

local function rect(name: string, x0: number, z0: number, x1: number, z1: number, color: Color3, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Position = UDim2.fromScale(sx(math.min(x0, x1)), sz(math.min(z0, z1)))
	frame.Size = UDim2.fromScale(math.abs(x1 - x0) / SPAN, math.abs(z1 - z0) / SPAN)
	frame.ZIndex = z
	return frame
end

--- onTap: duraklara dokununca çağrılır (durak kimliğiyle).
function MiniMap.new(onTap: (stopId: string) -> ()): MiniMap
	local frame = Instance.new("Frame")
	frame.Name = "MiniHarita"
	frame.BackgroundColor3 = Theme.Colors.mapGround
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ClipsDescendants = true
	Components.aspect(frame, 1)
	Components.corner(frame, Theme.RADIUS_SMALL)
	Components.stroke(frame)

	local half = CityLayout.HALF
	local road = CityLayout.ROAD

	-- sahil ve deniz (güney, +Z)
	local sandTop = half + road / 2
	rect("Kumsal", -EXTENT, sandTop, EXTENT, CityLayout.SHORE_Z, Theme.Colors.mapSand, 1).Parent = frame
	rect("Deniz", -EXTENT, CityLayout.SHORE_Z, EXTENT, EXTENT, Theme.Colors.mapSea, 1).Parent = frame

	-- adalar (yapı adaları; park ve meydan farklı renk)
	local special: { [string]: Color3 } = {}
	for _, landmark in CityLayout.LANDMARKS do
		local key = `{landmark.block[1]},{landmark.block[2]}`
		special[key] = if landmark.kind == "park" then PARK_COLOR else PLAZA_COLOR
	end
	local blockHalf = CityLayout.BLOCK / 2
	for bi = 0, CityLayout.GRID - 1 do
		for bj = 0, CityLayout.GRID - 1 do
			local cx, cz = CityLayout.blockCenter(bi, bj)
			local color = special[`{bi},{bj}`] or BLOCK_COLOR
			rect("Ada", cx - blockHalf, cz - blockHalf, cx + blockHalf, cz + blockHalf, color, 2).Parent = frame
		end
	end

	-- yollar
	for i = 0, CityLayout.GRID do
		local line = CityLayout.roadLine(i)
		local edge = half + road / 2
		rect("YolD", line - road / 2, -edge, line + road / 2, edge, Theme.Colors.mapRoad, 3).Parent = frame
		rect("YolY", -edge, line - road / 2, edge, line + road / 2, Theme.Colors.mapRoad, 3).Parent = frame
	end

	-- garajlar: kapıdan arsaya bağlantı yolu ve arsa
	local garagePlots: { [number]: Frame } = {}
	for _, garage in CityLayout.GARAGES do
		local gx, gz = CityLayout.garageGate(garage)
		local px, pz = CityLayout.garagePlot(garage)
		local w = road / 2
		local x0 = math.min(gx, px) - (if garage.outX == 0 then w / 2 else 0)
		local x1 = math.max(gx, px) + (if garage.outX == 0 then w / 2 else 0)
		local z0 = math.min(gz, pz) - (if garage.outZ == 0 then w / 2 else 0)
		local z1 = math.max(gz, pz) + (if garage.outZ == 0 then w / 2 else 0)
		rect("GarajYolu", x0, z0, x1, z1, Theme.Colors.mapRoad, 3).Parent = frame
		local size = CityLayout.GARAGE_SIZE / 2
		local plot = rect("Garaj", px - size, pz - size, px + size, pz + size, Theme.Colors.mapGarage, 4)
		Components.corner(plot, UDim.new(0.15, 0))
		local tag = Components.scaledLabel(tostring(garage.index), Theme.Fonts.title, 8, 16)
		tag.TextXAlignment = Enum.TextXAlignment.Center
		tag.Size = UDim2.fromScale(1, 1)
		tag.ZIndex = 5
		tag.Parent = plot
		plot.Parent = frame
		garagePlots[garage.index] = plot
	end

	-- hat çizgisi parçaları (havuz)
	local routeSegments: { Frame } = {}

	-- duraklar
	local dots: { [string]: StopDot } = {}
	for _, stop in CityLayout.STOPS do
		local x, z = CityLayout.stopPoint(stop)
		local button = Instance.new("TextButton")
		button.Name = stop.id
		button.AutoButtonColor = false
		button.Text = ""
		button.BackgroundTransparency = 1
		button.AnchorPoint = Vector2.new(0.5, 0.5)
		button.Position = UDim2.fromScale(sx(x), sz(z))
		button.Size = UDim2.fromOffset(34, 34)
		button.ZIndex = 8

		local dot = Instance.new("Frame")
		dot.Name = "Nokta"
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromOffset(18, 18)
		dot.BackgroundColor3 = Theme.Colors.mapStop
		dot.BorderSizePixel = 0
		dot.ZIndex = 8
		Components.corner(dot, UDim.new(1, 0))
		local stroke = Components.stroke(dot, 2)
		local letter = Components.label("", Theme.Fonts.title, 12, Theme.Colors.text)
		letter.TextXAlignment = Enum.TextXAlignment.Center
		letter.Size = UDim2.fromScale(1, 1)
		letter.ZIndex = 9
		letter.Parent = dot
		dot.Parent = button

		local name = Components.label(stop.name, Theme.Fonts.bold, 11, Theme.Colors.text)
		name.TextXAlignment = Enum.TextXAlignment.Center
		name.TextTruncate = Enum.TextTruncate.None
		name.TextStrokeColor3 = Theme.Colors.paper
		name.TextStrokeTransparency = 0.2
		name.AnchorPoint = Vector2.new(0.5, 0)
		name.Position = UDim2.new(0.5, 0, 1, -6)
		name.Size = UDim2.fromOffset(90, 13)
		name.ZIndex = 9
		name.Parent = button

		button.Activated:Connect(function()
			onTap(stop.id)
		end)
		button.Parent = frame
		dots[stop.id] = { button = button, dot = dot, letter = letter, stroke = stroke }
	end

	-- kendi garajın: altın renk + "Garajın" yazısı
	local ownMarker = Components.label(Text.Lines.yourGarage, Theme.Fonts.title, 11, Theme.Colors.text)
	ownMarker.BackgroundTransparency = 0
	ownMarker.BackgroundColor3 = Theme.Colors.gold
	ownMarker.TextXAlignment = Enum.TextXAlignment.Center
	ownMarker.AnchorPoint = Vector2.new(0.5, 0.5)
	ownMarker.Size = UDim2.fromOffset(0, 16)
	ownMarker.AutomaticSize = Enum.AutomaticSize.X
	ownMarker.ZIndex = 10
	ownMarker.Visible = false
	Components.corner(ownMarker, UDim.new(1, 0))
	local markerPadding = Instance.new("UIPadding")
	markerPadding.PaddingLeft = UDim.new(0, 5)
	markerPadding.PaddingRight = UDim.new(0, 5)
	markerPadding.Parent = ownMarker
	ownMarker.Parent = frame

	local function setSelection(a: string?, b: string?)
		for id, entry in dots do
			if id == a then
				entry.dot.BackgroundColor3 = Theme.Colors.gold
				entry.dot.Size = UDim2.fromOffset(24, 24)
				entry.letter.Text = "A"
			elseif id == b then
				entry.dot.BackgroundColor3 = Theme.Colors.money
				entry.dot.Size = UDim2.fromOffset(24, 24)
				entry.letter.Text = "B"
			else
				entry.dot.BackgroundColor3 = Theme.Colors.mapStop
				entry.dot.Size = UDim2.fromOffset(18, 18)
				entry.letter.Text = ""
			end
		end
	end

	local function setRoute(points: { RoadGraph.Point }?)
		local count = 0
		if points then
			for i = 2, #points do
				local p, q = points[i - 1], points[i]
				local dx, dz = q.x - p.x, q.z - p.z
				local length = math.sqrt(dx * dx + dz * dz)
				if length > 1e-3 then
					count += 1
					local existing: Frame? = routeSegments[count]
					local segment: Frame
					if existing then
						segment = existing
					else
						local created = Instance.new("Frame")
						created.Name = "Hat"
						created.BackgroundColor3 = Theme.Colors.mapRoute
						created.BorderSizePixel = 0
						created.AnchorPoint = Vector2.new(0.5, 0.5)
						created.ZIndex = 6
						created.Parent = frame
						routeSegments[count] = created
						segment = created
					end
					segment.Position = UDim2.fromScale(sx((p.x + q.x) / 2), sz((p.z + q.z) / 2))
					-- harita kare: uzunluk genişliğe göre ölçeklenir, döndürülünce de doğru kalır
					segment.Size = UDim2.new(length / SPAN, ROUTE_THICKNESS, 0, ROUTE_THICKNESS)
					segment.Rotation = math.deg(math.atan2(dz, dx))
					segment.Visible = true
				end
			end
		end
		for i = count + 1, #routeSegments do
			routeSegments[i].Visible = false
		end
	end

	local function setGarage(index: number)
		for garageIndex, plot in garagePlots do
			plot.BackgroundColor3 = if garageIndex == index then Theme.Colors.gold else Theme.Colors.mapGarage
		end
		local own = CityLayout.GARAGES[index]
		if own then
			local px, pz = CityLayout.garagePlot(own)
			ownMarker.Position = UDim2.fromScale(sx(px), sz(pz))
			ownMarker.Visible = true
		else
			ownMarker.Visible = false
		end
	end

	return {
		frame = frame,
		setSelection = setSelection,
		setRoute = setRoute,
		setGarage = setGarage,
	}
end

return MiniMap
