--!strict
-- "Yoğun saat" (istemci; sunucu Systems/RushHour): ReplicatedStorage'ın "RushStop" niteliği olayın durağını taşır
-- ("" = yok; geç katılan da görür). Durak değişince:
--   * kısa bir düğmeli bildirim: "Yoğun saat: <durak>!" ve "Göster" (paneli kapatır, kamerayı durağa götürür; hat
--     panelindeki "Göster" gibi). Ses menüsündeki "Yoğun saat" satırı kapalıysa (Profile.settings.rush), oyuncu kendi
--     şehrinde oynamıyorsa ya da rehber sürüyorsa bildirim çıkmaz.
--   * durağın üstünde ince, nabız gibi atan bir halka (rehber halkasıyla aynı biçim: vurgu renginde 2 piksel çizgi,
--     büyüyerek söner; ekranda hep aynı boy). Halka olay sürdükçe kalır, bildirim susturulsa da görünür.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Settings = require(Shared:WaitForChild("Util"):WaitForChild("Settings"))
local Style = require(Shared:WaitForChild("Style"))

local Ui = script.Parent.Parent.Ui
local Components = require(Ui.Components)
local Router = require(Ui.Router)
local Text = require(Ui.Text)
local Theme = require(Ui.Theme)

local Camera = require(script.Parent.Camera)
local Notifications = require(script.Parent.Notifications)
local SoundController = require(script.Parent.SoundController)
local Store = require(script.Parent.Store)

local RushHour = {}

local ATTRIBUTE = "RushStop" -- Systems/RushHour.ATTRIBUTE
local FOLDER = "ClientRush"
local RING = 44 -- halkanın en küçük çapı (piksel)
local PULSE_GROW = 26 -- halka bu kadar piksel büyüyerek söner
local PULSE_PERIOD = 1.4 -- bir atış (sn; rehber halkasıyla aynı)
local PULSE_START = 0.15 -- başlangıç saydamlığı
local STEADY = 0.45 -- yerinde duran ince halkanın saydamlığı
local RING_Y = City.ROAD_Y + 1.2 -- durak simgesinin hemen üstü
local FOCUS = if City.IS_WORLD then Style.WORLD_CAMERA_DISTANCE_MIN * 3 else 260 -- "Göster" kamera uzaklığı

local folder: Folder? = nil
local pulse: Frame? = nil
local pulseStroke: UIStroke? = nil
local shown = "" -- halkası görünen durak
local connections: { RBXScriptConnection } = {}

--- Süren yoğun saatin durağı (yoksa nil).
function RushHour.current(): string?
	local value = ReplicatedStorage:GetAttribute(ATTRIBUTE)
	if typeof(value) ~= "string" or value == "" or not City.stopById(value) then
		return nil
	end
	return value
end

local function clearRing()
	local holder = folder
	if holder then
		holder:ClearAllChildren()
	end
	pulse = nil
	pulseStroke = nil
	shown = ""
end

local function ringFrame(name: string, transparency: number, parent: Instance): (Frame, UIStroke)
	local ring = Instance.new("Frame")
	ring.Name = name
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(RING, RING)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	Components.corner(ring, UDim.new(1, 0))
	local stroke = Components.stroke(ring, 2, Theme.Colors.accent)
	stroke.Transparency = transparency
	ring.Parent = parent
	return ring, stroke
end

local function showRing(stopId: string)
	local holder = folder
	local stop = City.stopById(stopId)
	if not holder or not stop then
		return
	end
	clearRing()
	local anchor = Instance.new("Part")
	anchor.Name = "YogunSaat"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.CFrame = CFrame.new(stop.x, RING_Y, stop.z)
	anchor:SetAttribute("StopId", stopId)
	anchor.Parent = holder

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "YogunSaatHalkasi"
	billboard.Adornee = anchor
	billboard.Size = UDim2.fromOffset(RING + PULSE_GROW, RING + PULSE_GROW) -- piksel: ekranda hep aynı boy
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 20000
	billboard.ResetOnSpawn = false
	billboard.Parent = anchor
	ringFrame("Halka", STEADY, billboard)
	local ring, stroke = ringFrame("Nabiz", PULSE_START, billboard)
	pulse = ring
	pulseStroke = stroke
	shown = stopId
end

local function animate()
	local ring, stroke = pulse, pulseStroke
	if not ring or not stroke then
		return
	end
	local phase = (os.clock() % PULSE_PERIOD) / PULSE_PERIOD
	local size = RING + PULSE_GROW * phase
	ring.Size = UDim2.fromOffset(size, size)
	stroke.Transparency = PULSE_START + (1 - PULSE_START) * phase
end

--- "Göster": paneli kapatır, kamerayı durağa götürür.
function RushHour.show(stopId: string)
	local stop = City.stopById(stopId)
	if not stop then
		return
	end
	Router.close()
	Camera.focusOn(stop.x, stop.z, FOCUS)
end

-- Bildirim çıksın mı? (ayar açık, oyuncu kendi şehrinde oynuyor, rehber sürmüyor)
local function wantsToast(): boolean
	local state = Store.get()
	if not Store.playing(state) or not state or state.tutorial == "active" then
		return false
	end
	return Settings.get(SoundController.settings(), "rush")
end

local function onChanged()
	local stopId = RushHour.current()
	if not stopId then
		clearRing()
		return
	end
	if stopId == shown then
		return
	end
	showRing(stopId)
	if wantsToast() then
		local message = Text.fill(Text.Rush.toast, { stop = Store.stopName(stopId) })
		Notifications.action(message, Text.Rush.show, function()
			RushHour.show(stopId)
		end)
	end
end

function RushHour.init()
	local existing = workspace:FindFirstChild(FOLDER)
	if existing then
		existing:Destroy()
	end
	local holder = Instance.new("Folder")
	holder.Name = FOLDER
	holder.Parent = workspace
	folder = holder
end

function RushHour.start()
	table.insert(connections, ReplicatedStorage:GetAttributeChangedSignal(ATTRIBUTE):Connect(onChanged))
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function()
			if pulse then
				animate()
			end
		end)
	)
	-- oyuna olay sürerken girildiyse: halka hemen, bildirim yok (yeni bir olay değil)
	local stopId = RushHour.current()
	if stopId then
		showRing(stopId)
	end
end

function RushHour.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clearRing()
	local holder = folder
	if holder then
		holder:Destroy()
	end
	folder = nil
end

return RushHour
