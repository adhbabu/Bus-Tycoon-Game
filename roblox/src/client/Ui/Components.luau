--!strict
-- Ortak arayüz parçaları: kart, yazı, düğme, kaydırmalı liste, ilerleme çubuğu, küçük animasyonlar.
-- Yardımcılar örneği ebeveynlemez: çağıran boyutu/konumu ayarlar, Parent'ı en son verir.

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Components = {}

export type ButtonStyle = "primary" | "secondary" | "danger" | "success" | "ghost"

export type Button = {
	instance: TextButton,
	setText: (text: string) -> (),
	setEnabled: (enabled: boolean) -> (),
	setStyle: (style: ButtonStyle) -> (),
	isEnabled: () -> boolean,
}

export type Progress = {
	instance: Frame,
	set: (fraction: number) -> (),
}

local CLICK_COOLDOWN = 0.25 -- aynı düğmeye art arda dokunma koruması (sn)

-- Örnek başına çalışan tween: yenisi başlarken eskisi iptal edilir (zayıf tablo: örnek silinince düşer)
local activeTweens: { [Instance]: Tween } = setmetatable({}, { __mode = "k" }) :: any

--- Önceki tween'i iptal edip yenisini oynatır.
function Components.tween(instance: Instance, info: TweenInfo, goals: { [string]: any }): Tween
	local previous = activeTweens[instance]
	if previous then
		previous:Cancel()
	end
	local tween = TweenService:Create(instance, info, goals)
	activeTweens[instance] = tween
	tween:Play()
	return tween
end

function Components.corner(parent: GuiObject, radius: UDim?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or Theme.RADIUS
	corner.Parent = parent
	return corner
end

function Components.stroke(parent: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border -- yazıya değil çerçeveye
	stroke.Thickness = thickness or Theme.STROKE
	stroke.Color = color or Theme.Colors.ink
	stroke.Parent = parent
	return stroke
end

function Components.padding(parent: GuiObject, pixels: number): UIPadding
	local padding = Instance.new("UIPadding")
	local value = UDim.new(0, pixels)
	padding.PaddingTop = value
	padding.PaddingBottom = value
	padding.PaddingLeft = value
	padding.PaddingRight = value
	padding.Parent = parent
	return padding
end

function Components.listLayout(parent: GuiObject, direction: Enum.FillDirection, gap: number): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, gap)
	layout.Parent = parent
	return layout
end

function Components.textLimit(label: TextLabel | TextButton, minSize: number, maxSize: number): UITextSizeConstraint
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	return constraint
end

function Components.aspect(parent: GuiObject, ratio: number): UIAspectRatioConstraint
	local constraint = Instance.new("UIAspectRatioConstraint")
	constraint.AspectRatio = ratio
	constraint.Parent = parent
	return constraint
end

--- Krem kart: köşeli, mürekkep çerçeveli.
function Components.card(name: string, color: Color3?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color or Theme.Colors.cream
	frame.BorderSizePixel = 0
	Components.corner(frame)
	Components.stroke(frame)
	return frame
end

--- Saydam zeminli yazı. Boyutu çağıran verir.
function Components.label(text: string, font: Enum.Font, size: number, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Text = text
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color or Theme.Colors.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Size = UDim2.new(1, 0, 0, size + 6)
	return label
end

--- Ekrana göre ölçeklenen yazı (TextScaled + sınırlar).
function Components.scaledLabel(text: string, font: Enum.Font, minSize: number, maxSize: number): TextLabel
	local label = Components.label(text, font, maxSize)
	label.TextScaled = true
	label.TextTruncate = Enum.TextTruncate.None
	Components.textLimit(label, minSize, maxSize)
	return label
end

local STYLE_COLORS: { [string]: { background: Color3, text: Color3 } } = {
	primary = { background = Theme.Colors.gold, text = Theme.Colors.text },
	secondary = { background = Theme.Colors.paper, text = Theme.Colors.text },
	danger = { background = Theme.Colors.danger, text = Theme.Colors.white },
	success = { background = Theme.Colors.money, text = Theme.Colors.white },
	ghost = { background = Theme.Colors.creamDark, text = Theme.Colors.text },
}

--- Basınca küçülen, devre dışı kalabilen düğme. Yazı kutuya sığacak kadar küçülür (TextScaled).
function Components.button(text: string, style: ButtonStyle, onClick: () -> ()): Button
	local instance = Instance.new("TextButton")
	instance.Name = "Button"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.Text = text
	instance.Font = Theme.Fonts.bold
	instance.TextScaled = true
	instance.TextWrapped = true
	instance.Size = UDim2.fromOffset(120, 44)
	Components.corner(instance, Theme.RADIUS_SMALL)
	local stroke = Components.stroke(instance)
	Components.textLimit(instance, 10, 20)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.Parent = instance
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	local enabled = true
	local currentStyle: ButtonStyle = style
	local lastClick = 0

	local function paint()
		if enabled then
			local colors = STYLE_COLORS[currentStyle] or STYLE_COLORS.primary
			instance.BackgroundColor3 = colors.background
			instance.TextColor3 = colors.text
			stroke.Transparency = 0
		else
			instance.BackgroundColor3 = Theme.Colors.disabled
			instance.TextColor3 = Theme.Colors.disabledText
			stroke.Transparency = 0.5
		end
	end
	paint()

	instance.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if enabled and (kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch) then
			Components.tween(scale, Theme.Tween.fast, { Scale = 0.93 })
		end
	end)
	instance.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
	instance.Activated:Connect(function()
		if not enabled then
			return
		end
		local now = os.clock()
		if now - lastClick < CLICK_COOLDOWN then
			return
		end
		lastClick = now
		onClick()
	end)

	return {
		instance = instance,
		setText = function(value: string)
			if instance.Text ~= value then
				instance.Text = value
			end
		end,
		setEnabled = function(value: boolean)
			if enabled ~= value then
				enabled = value
				paint()
			end
		end,
		setStyle = function(value: ButtonStyle)
			if currentStyle ~= value then
				currentStyle = value
				paint()
			end
		end,
		isEnabled = function(): boolean
			return enabled
		end,
	}
end

--- Yuvarlak simge düğmesi (harita düğmeleri): basınca küçülür, art arda dokunulabilir. Boyutu çağıran verir.
function Components.roundButton(icon: string, onClick: () -> ()): TextButton
	local instance = Instance.new("TextButton")
	instance.Name = "RoundButton"
	instance.AutoButtonColor = false
	instance.BorderSizePixel = 0
	instance.BackgroundColor3 = Theme.Colors.cream
	instance.Text = icon
	instance.Font = Theme.Fonts.title
	instance.TextColor3 = Theme.Colors.text
	instance.TextScaled = true
	instance.Size = UDim2.fromOffset(46, 46)
	Components.corner(instance, UDim.new(1, 0))
	Components.stroke(instance)
	Components.textLimit(instance, 14, 30)
	Components.padding(instance, 8)
	local scale = Instance.new("UIScale")
	scale.Parent = instance

	instance.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			Components.tween(scale, Theme.Tween.fast, { Scale = 0.9 })
		end
	end)
	instance.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
	instance.Activated:Connect(function()
		onClick()
	end)
	return instance
end

--- Dikey kaydırmalı liste (içerik boyu kendiliğinden). Satırlar LayoutOrder ile sıralanır.
function Components.scroll(gap: number): (ScrollingFrame, UIListLayout)
	local frame = Instance.new("ScrollingFrame")
	frame.Name = "List"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.CanvasSize = UDim2.new()
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ScrollBarThickness = 6
	frame.ScrollBarImageColor3 = Theme.Colors.ink
	frame.ScrollBarImageTransparency = 0.4
	frame.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	local layout = Components.listLayout(frame, Enum.FillDirection.Vertical, gap)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 4)
	padding.Parent = frame
	return frame, layout
end

--- İnce ilerleme çubuğu (0..1).
function Components.progress(color: Color3): Progress
	local frame = Instance.new("Frame")
	frame.Name = "Progress"
	frame.BackgroundColor3 = Theme.Colors.creamDark
	frame.BorderSizePixel = 0
	frame.Size = UDim2.new(1, 0, 0, 14)
	Components.corner(frame, UDim.new(1, 0))
	Components.stroke(frame, 1.5)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	Components.corner(fill, UDim.new(1, 0))
	fill.Parent = frame
	return {
		instance = frame,
		set = function(fraction: number)
			local value = if fraction ~= fraction then 0 else math.clamp(fraction, 0, 1)
			Components.tween(fill, Theme.Tween.slide, { Size = UDim2.fromScale(value, 1) })
		end,
	}
end

--- Ödül hissi: kısa büyüyüp geri dönme.
function Components.pop(scale: UIScale, amount: number)
	local tween = Components.tween(scale, Theme.Tween.popOut, { Scale = amount })
	tween.Completed:Connect(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed then
			Components.tween(scale, Theme.Tween.popBack, { Scale = 1 })
		end
	end)
end

--- Boş durum kartı: ortada yazı ve isteğe bağlı düğme.
function Components.emptyState(message: string, buttonText: string?, onClick: (() -> ())?): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Empty"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	local layout = Components.listLayout(frame, Enum.FillDirection.Vertical, 12)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	local label = Components.label(message, Theme.Fonts.bold, 18, Theme.Colors.textSoft)
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Size = UDim2.new(0.9, 0, 0, 52)
	label.LayoutOrder = 1
	label.Parent = frame
	if buttonText and onClick then
		local button = Components.button(buttonText, "primary", onClick)
		button.instance.Size = UDim2.fromOffset(200, 48)
		button.instance.LayoutOrder = 2
		button.instance.Parent = frame
	end
	return frame
end

return Components
