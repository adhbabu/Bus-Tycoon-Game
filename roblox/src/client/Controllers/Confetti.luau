--!strict
-- Büyük anlarda kısa konfeti (yalnız bu istemcide): yalnız rebirth yapılınca ve yeni bölge açılınca
-- (Util/Confetti.fires: sunucunun onayladığı durumun öncekiyle farkı; ilk durumda yok). Başka hiçbir eylem konfeti
-- atmaz. Ekran uzayındadır (kendi ScreenGui'si: Hud'un üstünde, bildirimlerin altında): Confetti.COUNT küçük renkli
-- şerit (hat renkleri) ekranın ortasından yukarı saçılır, dönerek düşer ve söner (en çok Confetti.DURATION sn).
-- Parçalar havuzdan gelir (en çok COUNT örnek); kare başına Lua işi yok (hepsi tween). Ses eklenmez.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("Confetti"))
local Style = require(Shared:WaitForChild("Style"))
local Types = require(Shared:WaitForChild("Types"))

local Store = require(script.Parent.Store)

local Confetti = {}

type Piece = {
	frame: Frame,
	busy: boolean,
	token: number,
}

local SCREEN_NAME = "KonfetiEkrani"
local FADE = 0.4 -- ömrün sonundaki sönme (sn)

local screen: ScreenGui? = nil
local pieces: { Piece } = {}
local storeConnection: { disconnect: () -> () }? = nil
local lastProgress: Rules.Progress? = nil
local lastAt = -math.huge
local bursts = 0
local counter = 0
local random = Random.new()

local function take(): Piece?
	for _, piece in pieces do
		if not piece.busy then
			return piece
		end
	end
	local parent = screen
	if not parent or #pieces >= Rules.COUNT then
		return nil
	end
	local frame = Instance.new("Frame")
	frame.Name = "Konfeti"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = parent
	local piece: Piece = { frame = frame, busy = false, token = 0 }
	table.insert(pieces, piece)
	return piece
end

-- Konfeti: ekranın ortasından yukarı ve yanlara saçılır, dönerek düşer, söner
local function burst()
	for _ = 1, Rules.COUNT do
		local piece = take()
		if not piece then
			break
		end
		counter += 1
		local token = counter
		piece.busy = true
		piece.token = token
		local frame = piece.frame
		local startX = random:NextNumber(0.35, 0.65)
		local peakX = startX + random:NextNumber(-0.22, 0.22)
		local peakY = random:NextNumber(0.1, 0.3)
		local endX = peakX + random:NextNumber(-0.06, 0.06)
		local endY = random:NextNumber(0.8, 1.05)
		local rise = random:NextNumber(0.3, 0.42)
		local life = Rules.DURATION - random:NextNumber(0, 0.3)
		local fall = life - rise
		frame.BackgroundColor3 = Style.lines[random:NextInteger(1, #Style.lines)]
		frame.BackgroundTransparency = 0
		frame.Position = UDim2.fromScale(startX, 0.45)
		frame.Rotation = random:NextNumber(0, 360)
		frame.Size = UDim2.fromOffset(random:NextInteger(6, 9), random:NextInteger(10, 14))
		frame.Visible = true
		TweenService:Create(
			frame,
			TweenInfo.new(rise, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.fromScale(peakX, peakY) }
		):Play()
		TweenService:Create(
			frame,
			TweenInfo.new(fall, Enum.EasingStyle.Sine, Enum.EasingDirection.In, 0, false, rise),
			{ Position = UDim2.fromScale(endX, endY), Rotation = frame.Rotation + random:NextNumber(-360, 360) }
		):Play()
		TweenService:Create(
			frame,
			TweenInfo.new(FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, life - FADE),
			{ BackgroundTransparency = 1 }
		):Play()
		task.delay(life, function()
			if piece.token == token then
				frame.Visible = false
				piece.busy = false
			end
		end)
	end
end

local function progressOf(state: Types.PlayerState): Rules.Progress
	return { rebirths = state.rebirth.count, regions = #state.rebirth.regions }
end

local function onState(state: Types.PlayerState)
	local previous = lastProgress
	local now = progressOf(state)
	lastProgress = now
	if not Rules.fires(previous, now) then
		return
	end
	local clock = os.clock()
	if clock - lastAt < Rules.MIN_GAP then
		return
	end
	lastAt = clock
	bursts += 1
	burst()
end

--- Deneme için: (görünen parça, havuzdaki parça, atılan patlama).
function Confetti.stats(): (number, number, number)
	local shown = 0
	for _, piece in pieces do
		if piece.busy then
			shown += 1
		end
	end
	return shown, #pieces, bursts
end

function Confetti.init()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild(SCREEN_NAME)
	if old then
		old:Destroy()
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = SCREEN_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30 -- Hud'un (10) üstünde, bildirimlerin (50) altında
	gui.Parent = playerGui
	screen = gui
end

function Confetti.start()
	storeConnection = Store.changed.connect(onState)
	local state = Store.get()
	lastProgress = if state then progressOf(state) else nil
end

function Confetti.destroy()
	local connection = storeConnection
	if connection then
		connection.disconnect()
	end
	storeConnection = nil
	lastProgress = nil
	lastAt = -math.huge
	table.clear(pieces)
	local gui = screen
	if gui then
		gui:Destroy()
	end
	screen = nil
end

return Confetti
