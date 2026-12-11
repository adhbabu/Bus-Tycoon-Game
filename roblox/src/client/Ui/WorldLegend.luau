--!strict
-- Dünya haritasının küçük yol lejantı (Hud kurar, yalnız dünya sunucusunda; şirket hapının altında, sol üstte):
-- tek satırlık beyaz hap: kalın şerit "Otoyol", ince şerit "Ana yol", mavi şerit "Feribot", gri kare "Kilitli".
-- Renkler haritanınkiyle aynıdır (Style.world); beyaz şeritlerin ince gri kenarı var (beyaz hapta görünsün).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Style = require(Shared:WaitForChild("Style"))

local Components = require(script.Parent.Components)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local HEIGHT = 26
local SWATCH_WIDTH = 16

type Item = { name: string, text: string, color: Color3, width: number, height: number }

local WorldLegend = {}

--- Lejant hapını kurar (LayoutOrder'ı çağıran verir).
function WorldLegend.new(): Frame
	local pill = Components.pill("Lejant", HEIGHT, 5)
	pill.Active = true -- hapa dokunmak haritaya geçmesin
	local items: { Item } = {
		{ name = "Otoyol", text = Text.World.motorway, color = Style.world.motorway, width = SWATCH_WIDTH, height = 6 },
		{ name = "AnaYol", text = Text.World.major, color = Style.world.major, width = SWATCH_WIDTH, height = 3 },
		{ name = "Feribot", text = Text.World.ferry, color = Style.world.ferry, width = SWATCH_WIDTH, height = 3 },
		{ name = "Kilitli", text = Text.World.locked, color = Style.world.locked, width = 11, height = 11 },
	}
	for index, item in items do
		local swatch = Instance.new("Frame")
		swatch.Name = item.name
		swatch.BackgroundColor3 = item.color
		swatch.BorderSizePixel = 0
		swatch.Size = UDim2.fromOffset(item.width, item.height)
		swatch.LayoutOrder = index * 2 - 1
		Components.corner(swatch, UDim.new(0, 2))
		Components.stroke(swatch, 1, Style.world.regionEdge)
		swatch.Parent = pill
		local label = Components.inlineLabel(item.text, Theme.Fonts.bold, 12, Theme.Colors.textSoft)
		label.Name = `{item.name}Yazi`
		label.LayoutOrder = index * 2
		label.Parent = pill
	end
	return pill
end

return WorldLegend
