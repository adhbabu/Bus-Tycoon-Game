--!strict
-- Işık saati: gün döngüsü yok; harita hep aynı düz, aydınlık öğle ışığında görünür. Lighting.ClockTime bu
-- istemcide Style.light.clockTime'da tutulur (sunucudan başka bir saat gelirse geri alınır); sokak lambaları
-- ("StreetLight") sönük, pencereler ("Window") gündüz renginde kalır. Pus, parlama, güneş huzmesi ya da alan
-- derinliği eklenmez. QA: setOverride(true) geçici bir akşam saati gösterir (lambalar yanar, pencereler sıcak
-- renge döner; parlama yok); false ya da nil sabit öğleye döndürür. Çok pencere varsa değişiklik birkaç kareye
-- bölünür; sonradan etiketlenen parçalar da izlenir.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Style = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Style"))

local DayNight = {}

type Original = { color: Color3, material: Enum.Material }

local LIGHT_TAG = "StreetLight"
local WINDOW_TAG = "Window"
local DAY_CLOCK = Style.light.clockTime
local EVENING_CLOCK = 20 -- QA: zorla akşam
local CHECK_INTERVAL = 1
local BATCH_SIZE = 250 -- kare başına en çok bu kadar örnek değişir
local WINDOW_COLOR = Color3.fromHex("FFD98A")

-- Pencerelerin gündüz hâli. Örnek anahtarlı zayıf tablo Roblox'ta canlı örneği de düşürebileceği için güçlü
-- tablo + kesin temizlik (etiket kalkınca / örnek silinince) kullanılır.
local originals: { [BasePart]: Original } = {}
local connections: { RBXScriptConnection } = {}
local applied: boolean? = nil -- son uygulanan durum (nil: henüz uygulanmadı)
local override: boolean? = nil -- QA: true = zorla akşam
local generation = 0

local function isNight(): boolean
	return override == true
end

-- Saati sabit tutar (QA akşamında akşam saati)
local function holdClock()
	local clock = if isNight() then EVENING_CLOCK else DAY_CLOCK
	if Lighting.ClockTime ~= clock then
		Lighting.ClockTime = clock
	end
end

local function setLight(instance: Instance, on: boolean)
	if instance:IsA("Light") then
		instance.Enabled = on
		return
	end
	-- etiket bir lamba modelinde/parçasında olabilir: içindeki ışıklar
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("Light") then
			descendant.Enabled = on
		end
	end
end

local function setWindow(instance: Instance, on: boolean)
	if not instance:IsA("BasePart") then
		return
	end
	local part = instance :: BasePart
	if on then
		if not originals[part] then
			originals[part] = { color = part.Color, material = part.Material }
		end
		part.Color = WINDOW_COLOR
		part.Material = Enum.Material.SmoothPlastic
	else
		local original = originals[part]
		if original then
			originals[part] = nil
			part.Color = original.color
			part.Material = original.material
		end
	end
end

-- Bütün etiketlilere uygula; büyük listeyi karelere böler. Arada yeni geçiş olursa eskisi bırakır.
local function applyAll(night: boolean)
	generation += 1
	local token = generation
	task.spawn(function()
		local count = 0
		local function step()
			count += 1
			if count >= BATCH_SIZE then
				count = 0
				task.wait()
			end
		end
		for _, light in CollectionService:GetTagged(LIGHT_TAG) do
			if token ~= generation then
				return
			end
			setLight(light, night)
			step()
		end
		for _, window in CollectionService:GetTagged(WINDOW_TAG) do
			if token ~= generation then
				return
			end
			setWindow(window, night)
			step()
		end
	end)
end

local function check()
	holdClock()
	local night = isNight()
	if night ~= applied then
		applied = night
		applyAll(night)
	end
end

--- QA: true = zorla akşam (geçici saat, yanan lambalar), false ya da nil = sabit öğle.
function DayNight.setOverride(value: boolean?)
	override = value
	check()
end

function DayNight.isNight(): boolean
	return applied == true
end

function DayNight.start()
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(LIGHT_TAG):Connect(function(instance: Instance)
			setLight(instance, applied == true)
		end)
	)
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(WINDOW_TAG):Connect(function(instance: Instance)
			if applied then
				setWindow(instance, true)
			end
		end)
	)
	table.insert(
		connections,
		CollectionService:GetInstanceRemovedSignal(WINDOW_TAG):Connect(function(instance: Instance)
			-- örnek gitti ya da etiketi kalktı: kaydı düşür (parça yaşıyorsa gündüz hâline dön)
			if not instance:IsA("BasePart") then
				return
			end
			local part = instance :: BasePart
			if not originals[part] then
				return
			end
			if part.Parent then
				setWindow(part, false)
			else
				originals[part] = nil
			end
		end)
	)
	-- sunucu saati değiştirirse (ör. eski gün döngüsü) bu istemcide hemen geri alınır
	table.insert(connections, Lighting:GetPropertyChangedSignal("ClockTime"):Connect(holdClock))

	check()
	local elapsed = 0
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			elapsed += dt
			if elapsed >= CHECK_INTERVAL then
				elapsed = 0
				check()
			end
		end)
	)
end

function DayNight.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	generation += 1
	-- pencereleri gündüz hâline döndür
	for part, original in originals do
		part.Color = original.color
		part.Material = original.material
	end
	table.clear(originals)
	applied = nil
end

return DayNight
