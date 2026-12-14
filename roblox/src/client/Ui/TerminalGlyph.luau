--!strict
-- Terminal simgesi (otobüs terminali piktogramı): saçak, iki direk, altında yandan küçük otobüs (pencere şeridi ve iki
-- teker) ve zemin çizgisi. Ui/Components simgeleriyle aynı yapı: kare tuval, "Ink" parçalar simgenin, "Cut" parçalar
-- zeminin rengini alır; Components.paintGlyph ile yeniden boyanır. Haritadaki terminal işaretleri
-- (Controllers/TerminalMarkers) ve Terminalim paneli (Ui/TerminalPanel) kullanır.

local Components = require(script.Parent.Components)
local Theme = require(script.Parent.Theme)

local TerminalGlyph = {}

local INK = "Ink"
local CUT = "Cut"
local CIRCLE = UDim.new(1, 0)
local SOFT = UDim.new(0.2, 0)
local SHARP = UDim.new(0, 1)

local function piece(parent: Frame, role: string, x: number, y: number, w: number, h: number, radius: UDim): Frame
	local part = Instance.new("Frame")
	part.Name = role
	part.BorderSizePixel = 0
	part.Position = UDim2.fromScale(x, y)
	part.Size = UDim2.fromScale(w, h)
	part.ZIndex = if role == CUT then 3 else 2
	Components.corner(part, radius)
	part.Parent = parent
	return part
end

--- Ebeveynini dolduran kare simge (ortalanır). ink: çizgi rengi, cutout: zemin rengi.
function TerminalGlyph.new(ink: Color3?, cutout: Color3?): Frame
	local canvas = Instance.new("Frame")
	canvas.Name = "Simge"
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	canvas.Position = UDim2.fromScale(0.5, 0.5)
	canvas.Size = UDim2.fromScale(1, 1)
	Components.aspect(canvas, 1)

	piece(canvas, INK, 0.04, 0.1, 0.92, 0.13, SOFT) -- saçak
	piece(canvas, INK, 0.1, 0.2, 0.08, 0.64, SHARP) -- sol direk
	piece(canvas, INK, 0.82, 0.2, 0.08, 0.64, SHARP) -- sağ direk
	piece(canvas, INK, 0.25, 0.4, 0.5, 0.3, SOFT) -- otobüs gövdesi
	piece(canvas, CUT, 0.31, 0.46, 0.38, 0.1, SHARP) -- pencere şeridi
	for _, x in { 0.3, 0.56 } do
		local wheel = piece(canvas, INK, x, 0.63, 0.14, 0.14, CIRCLE)
		wheel.ZIndex = 4
		local rim = Instance.new("UIStroke")
		rim.Name = CUT
		rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		rim.Thickness = 1.5
		rim.Parent = wheel
	end
	piece(canvas, INK, 0.04, 0.84, 0.92, 0.06, SHARP) -- zemin çizgisi

	Components.paintGlyph(canvas, ink or Theme.Colors.text, cutout or Theme.Colors.cream)
	return canvas
end

return TerminalGlyph
