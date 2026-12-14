--!strict
-- Deneyim bildirimleri izni (istemci; sunucu Systems/Reminders). Sunucu yalnız bildirimler açıkken
-- (Config.NOTIFY.templateId dolu) ve oyuncunun ilk "sen yokken" kazancından sonra bir kez NotifyOptIn gönderir;
-- burada kısa bir beklemeden sonra Roblox'un kendi izin penceresi istenir (ExperienceNotificationService). Pencereyi
-- ve metnini Roblox gösterir; oyuncu "hayır" derse bir daha sorulmaz (sunucu Profile.notifyAsked). Hata ya da
-- desteklenmeyen cihaz sessizce geçilir.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

local NotifyOptIn = {}

local DELAY = 1.5 -- sn: kazanç kartı kapanırken pencere hemen üstüne açılmasın

local connection: RBXScriptConnection? = nil
local busy = false

--- İzin penceresini ister (Roblox izin veriyorsa). Pencere istendiyse true.
function NotifyOptIn.prompt(): boolean
	local okService, service = pcall(function(): any
		return (game :: any):GetService("ExperienceNotificationService")
	end)
	if not okService or not service then
		return false
	end
	local okCan, can = pcall(function(): any
		return service:CanPromptOptInAsync()
	end)
	if not okCan or can ~= true then
		return false
	end
	local okPrompt = pcall(function()
		service:PromptOptIn()
	end)
	return okPrompt
end

local function onOptIn()
	if busy then
		return
	end
	busy = true
	task.delay(DELAY, function()
		NotifyOptIn.prompt()
		busy = false
	end)
end

function NotifyOptIn.start()
	connection = Net.event("NotifyOptIn").OnClientEvent:Connect(onOptIn)
end

function NotifyOptIn.destroy()
	local current = connection
	if current then
		current:Disconnect()
	end
	connection = nil
	busy = false
end

return NotifyOptIn
