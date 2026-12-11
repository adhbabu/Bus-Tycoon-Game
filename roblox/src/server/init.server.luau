--!strict
-- Otobüs İmparatoru — sunucu giriş noktası. İki aşamalı açılış: önce bütün sistemlerin init()'i (sırayla,
-- eşzamanlı: dünya kurulur, uzak olaylar açılır, bağımlılıklar bağlanır), sonra start()'ları (uzun döngüler).

local Net = require(game:GetService("ReplicatedStorage").Shared.Net)

Net.setup()

-- Sunucunun şehri, hiçbir sistem şehir verisini istemeden önce seçilir (ortak City.luau "CityId" niteliğini bekler)
require(script.Lib.CityBoot).run()

-- Sıra önemli olanlar önce; listede olmayan sistemler ada göre sonra gelir.
local ORDER = {
	"World",
	"PlayerData",
	"GamePasses",
	"Garages",
	"Passengers",
	"BusSim",
	"State",
	"Fleet",
	"Lines",
	"LineMap",
	"Leaderstats",
	"Travel",
	"Progress",
	"Cheats",
}

local Systems = script:WaitForChild("Systems")

local names: { string } = {}
for _, child in Systems:GetChildren() do
	if child:IsA("ModuleScript") and not table.find(ORDER, child.Name) then
		table.insert(names, child.Name)
	end
end
table.sort(names)
for i = #ORDER, 1, -1 do
	if Systems:FindFirstChild(ORDER[i]) then
		table.insert(names, 1, ORDER[i])
	end
end

local loaded: { { name: string, system: any } } = {}
for _, name in names do
	local module = Systems:FindFirstChild(name)
	if module and module:IsA("ModuleScript") then
		table.insert(loaded, { name = name, system = (require :: any)(module) })
	end
end

for _, entry in loaded do
	if typeof(entry.system.init) == "function" then
		entry.system.init()
	end
end

for _, entry in loaded do
	if typeof(entry.system.start) == "function" then
		task.spawn(entry.system.start)
	end
end

print(`[Otobüs İmparatoru] sunucu hazır ({#loaded} sistem)`)
