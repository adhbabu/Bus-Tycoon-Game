--!strict
-- Kutlamalar (yalnız bu istemcide; düzey: SoundController.effects, bütçeler Util/Fx). Sunucunun onayladığı durumun
-- farkından (önceki State ile; ilk durumda kutlama yok):
--   * konfeti + ışıltı: yeni otobüs, yeni hat, garaj büyütme, durak yükseltme, yeni tamamlanan hedef, günlük ödül
--   * havai fişek (+ konfeti): rebirth, yeni açılan bölge
-- Hepsi ekran uzayındadır (kendi ScreenGui'si, Hud'un ve uçan paraların üstünde, bildirimlerin altında): kamera
-- yakınlığından bağımsız, her ekranda aynı boyda ve ucuz. Konfeti: renkli şeritler ekranın ortasından yukarı saçılır,
-- dönerek düşer ve söner (≤ 2,3 sn; tam 36, az 12 parça). Işıltı: altın ve beyaz dört köşeli parıltılar (çapraz iki
-- ince çubuk; yazı tipine bağlı değil) büyüyüp söner. Havai
-- fişek: ekranın alt kenarından yükselen kıvılcım, tepede 16 renkli noktaya patlar (tam 3, az 1 patlama; ≤ 2,5 sn).
-- Ses: eylemin kendi sesi ve fanfarı SoundController'da; burada ışıltıya ince, tiz bir "dinn" ve havai fişeğe
-- patlama sesleri (var olan efektler farklı perdede: Sounds.luau'daki parçalar). Bütün parçalar havuzdan gelir; kare
-- başına Lua işi yok (hepsi tween). "Kapalı" düzeyde kutlama yok.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fx = require(Shared:WaitForChild("Util"):WaitForChild("Fx"))
local Goals = require(Shared:WaitForChild("Util"):WaitForChild("Goals"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local SoundController = require(script.Parent.SoundController)
local Store = require(script.Parent.Store)
local Components = require(script.Parent.Parent.Ui.Components)

local Celebrate = {}

export type Kind = "confetti" | "fireworks"

type Piece = {
	frame: Frame,
	busy: boolean,
	token: number,
}

type Star = {
	frame: Frame,
	bars: { Frame }, -- çapraz iki ince ışık çubuğu (dört köşeli parıltı)
	scale: UIScale,
	busy: boolean,
	token: number,
}

local SCREEN_NAME = "KutlamaEkrani"
local CONFETTI_POOL = Fx.BUDGETS.full.confetti
local STAR_POOL = 10
local DOT_COUNT = 16 -- havai fişek patlamasının noktası
local BURST_POOL = Fx.BUDGETS.full.bursts
local CONFETTI_TIME = 2.3
local STAR_TIME = 0.9
local ROCKET_TIME = 0.45
local POP_TIME = 0.9
local BURST_GAP = 0.45 -- havai fişek patlamaları arası
local MIN_GAP = 0.4 -- iki kutlama arası en az (aynı anda gelen farklar tek kutlama)

local COLORS: { Color3 } = {
	Style.neon.pink,
	Style.neon.cyan,
	Style.neon.warm,
	Style.neon.violet,
	Style.lines[4],
	Style.lines[6],
	Style.lines[1],
	Style.neon.white,
}

local screen: ScreenGui? = nil
local confetti: { Piece } = {}
local stars: { Star } = {}
local dots: { Piece } = {} -- havai fişek noktaları ve kıvılcımları
local storeConnection: { disconnect: () -> () }? = nil
local lastState: Types.PlayerState? = nil
local lastAt = -math.huge
local counter = 0
local random = Random.new()

local function newPiece(list: { Piece }, name: string, size: Vector2, round: boolean): Piece?
	local parent = screen
	if not parent then
		return nil
	end
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = UDim2.fromOffset(size.X, size.Y)
	frame.BorderSizePixel = 0
	frame.Visible = false
	if round then
		Components.corner(frame, UDim.new(1, 0))
	end
	frame.Parent = parent
	local piece: Piece = { frame = frame, busy = false, token = 0 }
	table.insert(list, piece)
	return piece
end

local function take(list: { Piece }, limit: number, name: string, size: Vector2, round: boolean): Piece?
	for _, piece in list do
		if not piece.busy then
			return piece
		end
	end
	if #list >= limit then
		return nil
	end
	return newPiece(list, name, size, round)
end

-- Parçayı `time` sn sonra (başka bir kutlama almadıysa) gizler
local function release(piece: Piece, token: number, time: number)
	task.delay(time, function()
		if piece.token == token then
			piece.frame.Visible = false
			piece.busy = false
		end
	end)
end

local function claim(piece: Piece): number
	counter += 1
	piece.busy = true
	piece.token = counter
	return counter
end

local function color(): Color3
	return COLORS[random:NextInteger(1, #COLORS)]
end

-- Konfeti: ekranın üst ortasından yukarı ve yanlara saçılır, dönerek düşer, söner
local function throwConfetti(count: number)
	for _ = 1, count do
		local piece = take(confetti, CONFETTI_POOL, "Konfeti", Vector2.new(8, 14), false)
		if not piece then
			break
		end
		local token = claim(piece)
		local frame = piece.frame
		local startX = random:NextNumber(0.3, 0.7)
		local peakX = startX + random:NextNumber(-0.25, 0.25)
		local peakY = random:NextNumber(0.08, 0.3)
		local endX = peakX + random:NextNumber(-0.08, 0.08)
		local endY = random:NextNumber(0.85, 1.08)
		local rise = random:NextNumber(0.3, 0.45)
		local fall = CONFETTI_TIME - rise - random:NextNumber(0, 0.3)
		frame.BackgroundColor3 = color()
		frame.BackgroundTransparency = 0
		frame.Position = UDim2.fromScale(startX, 0.42)
		frame.Rotation = random:NextNumber(0, 360)
		frame.Size = UDim2.fromOffset(random:NextInteger(6, 10), random:NextInteger(11, 16))
		frame.Visible = true
		TweenService:Create(
			frame,
			TweenInfo.new(rise, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.fromScale(peakX, peakY) }
		):Play()
		TweenService:Create(
			frame,
			TweenInfo.new(fall, Enum.EasingStyle.Sine, Enum.EasingDirection.In, 0, false, rise),
			{ Position = UDim2.fromScale(endX, endY), Rotation = frame.Rotation + random:NextNumber(-540, 540) }
		):Play()
		TweenService:Create(
			frame,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, rise + fall - 0.45),
			{ BackgroundTransparency = 1 }
		):Play()
		release(piece, token, rise + fall)
	end
end

local function takeStar(): Star?
	for _, star in stars do
		if not star.busy then
			return star
		end
	end
	local parent = screen
	if not parent or #stars >= STAR_POOL then
		return nil
	end
	local frame = Instance.new("Frame")
	frame.Name = "Isilti"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = UDim2.fromOffset(30, 30)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = false
	local bars: { Frame } = {}
	for index, size in { UDim2.new(0, 4, 1, 0), UDim2.new(1, 0, 0, 4) } do
		local bar = Instance.new("Frame")
		bar.Name = `Isin{index}`
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.Size = size
		bar.BorderSizePixel = 0
		Components.corner(bar, UDim.new(1, 0))
		bar.Parent = frame
		table.insert(bars, bar)
	end
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	frame.Parent = parent
	local star: Star = { frame = frame, bars = bars, scale = scale, busy = false, token = 0 }
	table.insert(stars, star)
	return star
end

-- Işıltı: altın ve beyaz yıldızlar ekranın ortasına yakın yerlerde büyüyüp söner
local function sparkle(count: number)
	for index = 1, count do
		local star = takeStar()
		if not star then
			break
		end
		local active = star
		counter += 1
		local token = counter
		active.busy = true
		active.token = token
		local frame, scale = active.frame, active.scale
		local tint = if index % 3 == 0 then Style.neon.white else Style.neon.gold
		for _, bar in active.bars do
			bar.BackgroundColor3 = tint
			bar.BackgroundTransparency = 0
		end
		frame.Position = UDim2.fromScale(random:NextNumber(0.25, 0.75), random:NextNumber(0.2, 0.55))
		frame.Rotation = random:NextNumber(-15, 15) + (if index % 2 == 0 then 45 else 0)
		frame.Visible = true
		scale.Scale = 0.2
		local delay = (index - 1) * 0.06
		TweenService:Create(
			scale,
			TweenInfo.new(STAR_TIME * 0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, delay),
			{ Scale = random:NextNumber(1, 1.5) }
		):Play()
		local fade = TweenInfo.new(
			STAR_TIME * 0.5,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.In,
			0,
			false,
			delay + STAR_TIME * 0.45
		)
		for _, bar in active.bars do
			TweenService:Create(bar, fade, { BackgroundTransparency = 1 }):Play()
		end
		task.delay(delay + STAR_TIME, function()
			if active.token == token then
				frame.Visible = false
				active.busy = false
			end
		end)
	end
end

-- Tek havai fişek: alttan yükselen kıvılcım, tepede renkli noktalara patlama
local function firework(delay: number)
	local rocket = take(dots, BURST_POOL * (DOT_COUNT + 1), "Kivilcim", Vector2.new(6, 18), true)
	if not rocket then
		return
	end
	local x = random:NextNumber(0.18, 0.82)
	local y = random:NextNumber(0.15, 0.42)
	local tint = color()
	local token = claim(rocket)
	local trail = rocket.frame
	trail.BackgroundColor3 = Style.neon.white
	trail.BackgroundTransparency = 1
	trail.Size = UDim2.fromOffset(6, 18)
	trail.Position = UDim2.fromScale(x + random:NextNumber(-0.04, 0.04), 1.02)
	trail.Rotation = 0
	trail.Visible = true
	TweenService
		:Create(trail, TweenInfo.new(0.01, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, delay), {
			BackgroundTransparency = 0,
		})
		:Play()
	TweenService:Create(
		trail,
		TweenInfo.new(ROCKET_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, delay),
		{ Position = UDim2.fromScale(x, y) }
	):Play()
	release(rocket, token, delay + ROCKET_TIME)
	task.delay(delay, function()
		SoundController.play("tap", 0.6, 0.9) -- kalkış
	end)
	task.delay(delay + ROCKET_TIME, function()
		SoundController.play("cash", random:NextNumber(1.55, 1.8), 0.8) -- patlama çıtırtısı
	end)
	local step = math.pi * 2 / DOT_COUNT
	for index = 1, DOT_COUNT do
		local piece = take(dots, BURST_POOL * (DOT_COUNT + 1), "Kivilcim", Vector2.new(9, 9), true)
		if not piece then
			break
		end
		local dotToken = claim(piece)
		local frame = piece.frame
		local angle = step * index + random:NextNumber(-0.15, 0.15)
		local reach = random:NextNumber(90, 135)
		frame.BackgroundColor3 = if index % 4 == 0 then Style.neon.white else tint
		frame.BackgroundTransparency = 1
		frame.Size = UDim2.fromOffset(9, 9)
		frame.Rotation = 0
		frame.Position = UDim2.fromScale(x, y)
		frame.Visible = true
		local start = delay + ROCKET_TIME
		TweenService
			:Create(frame, TweenInfo.new(0.01, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, start), {
				BackgroundTransparency = 0,
			})
			:Play()
		TweenService
			:Create(frame, TweenInfo.new(POP_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, start), {
				Position = UDim2.new(x, math.cos(angle) * reach, y, math.sin(angle) * reach + 24),
				Size = UDim2.fromOffset(4, 4),
			})
			:Play()
		TweenService:Create(
			frame,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, start + POP_TIME - 0.4),
			{ BackgroundTransparency = 1 }
		):Play()
		release(piece, dotToken, start + POP_TIME)
	end
end

--- Kutlar: "confetti" (konfeti + ışıltı) ya da "fireworks" (havai fişek + konfeti). Efektler kapalıysa hiçbir şey.
function Celebrate.play(kind: Kind)
	local budget = Fx.budget(SoundController.effects())
	if budget.confetti <= 0 or not screen then
		return
	end
	local now = os.clock()
	if now - lastAt < MIN_GAP then
		return
	end
	lastAt = now
	if kind == "fireworks" then
		for index = 1, budget.bursts do
			firework((index - 1) * BURST_GAP)
		end
		throwConfetti(math.floor(budget.confetti / 2))
		task.delay(0.2, function()
			SoundController.play("fanfare")
		end)
		return
	end
	throwConfetti(budget.confetti)
	sparkle(math.max(3, math.floor(budget.confetti / 6)))
	task.delay(0.15, function()
		SoundController.play("cash", 1.5, 0.55) -- ışıltının ince "dinn"i
	end)
end

local function levelSum(levels: { [string]: number }): number
	local total = 0
	for _, level in levels do
		total += level
	end
	return total
end

--- Önceki ve yeni durumun farkından kutlamanın türü (yoksa nil). Saf: deneme de çağırır.
function Celebrate.kindFor(previous: Types.PlayerState, state: Types.PlayerState): Kind?
	if state.rebirth.count > previous.rebirth.count or #state.rebirth.regions > #previous.rebirth.regions then
		return "fireworks"
	end
	if #state.buses > #previous.buses or #state.lines > #previous.lines then
		return "confetti"
	end
	local sameGarage = state.garageIndex > 0 and state.garageIndex == previous.garageIndex
	if sameGarage and state.garageLevel > previous.garageLevel then
		return "confetti"
	end
	if levelSum(state.stopLevels) > levelSum(previous.stopLevels) then
		return "confetti"
	end
	if #Goals.newlyDone(previous.goals, state.goals) > 0 then
		return "confetti"
	end
	local dailyClaimed = previous.daily.claimable
		and not state.daily.claimable
		and previous.daily.today == state.daily.today
	if dailyClaimed then
		return "confetti"
	end
	return nil
end

local function onState(state: Types.PlayerState)
	local previous = lastState
	lastState = state
	if not previous then
		return
	end
	local kind: Kind? = Celebrate.kindFor(previous, state)
	if kind then
		Celebrate.play(kind)
	end
end

--- Deneme için: görünen (meşgul) konfeti, ışıltı ve havai fişek parçası; havuzdaki toplam örnek.
function Celebrate.stats(): (number, number, number, number)
	local function busy(list: { Piece }): number
		local count = 0
		for _, piece in list do
			if piece.busy then
				count += 1
			end
		end
		return count
	end
	local shining = 0
	for _, star in stars do
		if star.busy then
			shining += 1
		end
	end
	return busy(confetti), shining, busy(dots), #confetti + #stars + #dots
end

function Celebrate.init()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild(SCREEN_NAME)
	if old then
		old:Destroy()
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = SCREEN_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30 -- Hud (10) ve uçan paraların (20) üstünde, bildirimlerin (50) altında
	gui.Parent = playerGui
	screen = gui
end

function Celebrate.start()
	storeConnection = Store.changed.connect(onState)
	lastState = Store.get()
end

function Celebrate.destroy()
	local connection = storeConnection
	if connection then
		connection.disconnect()
	end
	storeConnection = nil
	lastState = nil
	lastAt = -math.huge
	table.clear(confetti)
	table.clear(stars)
	table.clear(dots)
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen = nil
end

return Celebrate
