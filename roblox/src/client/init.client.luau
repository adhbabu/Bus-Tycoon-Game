--!strict
-- Otobüs İmparatoru — istemci giriş noktası. Denetleyiciler (Controllers) iki aşamada açılır: init() sırayla
-- (arayüz kökü, durum deposu), sonra start() (döngüler, uzak olay dinleyicileri). Sunucudan ilk tam durum
-- RequestSync ile istenir (geç katılan da her şeyi görsün).

local Net = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Net"))

local ORDER = {
	"Store",
	"Notifications",
	"Camera",
	"MapPicker",
	"LineRenderer",
	"Hud",
	"BusRenderer",
	"StopVisuals",
	"Effects",
	"DayNight",
}

local Controllers = script:WaitForChild("Controllers")

local names: { string } = {}
for _, child in Controllers:GetChildren() do
	if child:IsA("ModuleScript") and not table.find(ORDER, child.Name) then
		table.insert(names, child.Name)
	end
end
table.sort(names)
for i = #ORDER, 1, -1 do
	if Controllers:FindFirstChild(ORDER[i]) then
		table.insert(names, 1, ORDER[i])
	end
end

local loaded: { any } = {}
for _, name in names do
	local module = Controllers:FindFirstChild(name)
	if module and module:IsA("ModuleScript") then
		table.insert(loaded, (require :: any)(module))
	end
end

for _, controller in loaded do
	if typeof(controller.init) == "function" then
		controller.init()
	end
end

for _, controller in loaded do
	if typeof(controller.start) == "function" then
		task.spawn(controller.start)
	end
end

Net.event("RequestSync"):FireServer()
