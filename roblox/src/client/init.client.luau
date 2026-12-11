--!strict
-- Otobüs İmparatoru — istemci giriş noktası (karakter yok; kuş bakışı harita). Denetleyiciler (Controllers) iki
-- aşamada açılır: init() sırayla (durum deposu, kamera, harita katmanları, arayüz kökü), sonra start() (döngüler,
-- uzak olay dinleyicileri). Bir aşaması olmayan denetleyici o aşamada atlanır. Sunucudan ilk tam durum RequestSync
-- ile istenir (geç katılan da her şeyi görsün).

local Net = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Net"))

-- Bağımlılık sırası: önce depo, sonra harita görünümü (zemin yedeği → kamera → seçici → hatlar → başka oyuncuların
-- hatları → duraklar → araçlar → efektler → kutlamalar → yaşayan şehir → gün döngüsü), en son bildirimler, sesler
-- ve bunların hepsini kullanan arayüz
local ORDER = {
	"Store",
	"Backdrop",
	"Camera",
	"MapPicker",
	"LineRenderer",
	"OtherLines",
	"StopVisuals",
	"BusRenderer",
	"Effects",
	"Celebrate",
	"CityLife",
	"DayNight",
	"Notifications",
	"SoundController",
	"Hud",
}

type Loaded = {
	name: string,
	controller: any,
}

local Controllers = script:WaitForChild("Controllers")

local function traceback(err: any): string
	return debug.traceback(tostring(err), 2)
end

-- Tek bir denetleyicinin hatası ötekileri durdurmasın: yakala, hatayı ayrı iş parçacığında yeniden fırlat
-- (çıktıda ve otomatik denemede görünür kalır), sıradakiyle devam et
local function guarded(label: string, callback: () -> ())
	local function run(): any
		callback()
		return nil
	end
	local ok, message = xpcall(run, traceback)
	if not ok then
		local text = `[Client] {label}: {message}`
		task.spawn(function()
			error(text, 0)
		end)
	end
end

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

local loaded: { Loaded } = {}
for _, name in names do
	local module = Controllers:FindFirstChild(name)
	if module and module:IsA("ModuleScript") then
		guarded(`{name} yüklenemedi`, function()
			local controller = (require :: any)(module)
			if typeof(controller) == "table" then
				table.insert(loaded, { name = name, controller = controller })
			end
		end)
	end
end

for _, entry in loaded do
	if typeof(entry.controller.init) == "function" then
		guarded(`{entry.name}.init`, entry.controller.init)
	end
end

for _, entry in loaded do
	if typeof(entry.controller.start) == "function" then
		task.spawn(entry.controller.start)
	end
end

Net.event("RequestSync"):FireServer()
