--!strict
-- Işık saati: kalıcı neon gece. Lighting.ClockTime bu istemcide Style.light.clockTime'da tutulur (sunucudan başka bir
-- saat gelirse geri alınır); sokak lambaları ("StreetLight") yanar, pencereler ("Window") neon parlar: zaten neon olan
-- pencere kendi rengini korur, ötekiler sıcak sarıya döner. Pus (Atmosphere) kamera uzaklaştıkça incelir
-- (Style.light.hazeNear → hazeFar): yakında derinlik, en uzak görünümde de net harita. QA (yönetici paneli):
-- setOverride(false) daha aydınlık bir alacakaranlık gösterir (aynı neon palet, Style.lightDay; lambalar söner,
-- pencereler gündüz rengine döner); true ya da nil kalıcı geceye döndürür. Çok pencere varsa değişiklik birkaç kareye
-- bölünür; sonradan etiketlenen parçalar da izlenir.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))

local Camera = require(script.Parent.Camera)

local DayNight = {}

type Original = { color: Color3, material: Enum.Material }

local LIGHT_TAG = "StreetLight"
local WINDOW_TAG = "Window"
local NIGHT = Style.light
local DAY = Style.lightDay -- QA: aydınlık alacakaranlık
local CHECK_INTERVAL = 1
local BATCH_SIZE = 250 -- kare başına en çok bu kadar örnek değişir
local WINDOW_COLOR = Style.neon.warm
local HAZE_STEP = 0.004 -- pus yoğunluğu bundan az değişirse yazılmaz
local DISTANCE_MIN = if City.IS_WORLD then Style.WORLD_CAMERA_DISTANCE_MIN else Style.CAMERA_DISTANCE_MIN
local DISTANCE_MAX = if City.IS_WORLD then Style.WORLD_CAMERA_DISTANCE_MAX else Style.CAMERA_DISTANCE_MAX

-- Pencerelerin gündüz hâli. Örnek anahtarlı zayıf tablo Roblox'ta canlı örneği de düşürebileceği için güçlü
-- tablo + kesin temizlik (etiket kalkınca / örnek silinince) kullanılır.
local originals: { [BasePart]: Original } = {}
local connections: { RBXScriptConnection } = {}
local applied: boolean? = nil -- son uygulanan durum (nil: henüz uygulanmadı)
local override: boolean? = nil -- QA: false = aydınlık alacakaranlık (nil, true: gece)
local generation = 0
local hazeApplied = -1

local function isNight(): boolean
	return override ~= false
end

-- Saati sabit tutar (QA alacakaranlığında onun saati)
local function holdClock()
	local clock = if isNight() then NIGHT.clockTime else DAY.clockTime
	if Lighting.ClockTime ~= clock then
		Lighting.ClockTime = clock
	end
end

-- Ortam ışığı ve parlama: gece ya da QA alacakaranlığı (yalnız bu istemcide)
local function applyProfile(ambient: Color3, outdoor: Color3, brightness: number, bloomIntensity: number)
	Lighting.Ambient = ambient
	Lighting.OutdoorAmbient = outdoor
	Lighting.Brightness = brightness
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloom then
		bloom.Intensity = bloomIntensity
	end
end

local function applyLighting(night: boolean)
	if night then
		applyProfile(NIGHT.ambient, NIGHT.outdoorAmbient, NIGHT.brightness, NIGHT.bloomIntensity)
	else
		applyProfile(DAY.ambient, DAY.outdoorAmbient, DAY.brightness, DAY.bloomIntensity)
	end
end

-- Pus kamera uzaklaştıkça incelir (karekök eğrisi: yakınlaşırken çabuk koyulaşır)
local function updateHaze()
	local haze = Lighting:FindFirstChildOfClass("Atmosphere")
	if not haze then
		return
	end
	local t = math.clamp((Camera.distance() - DISTANCE_MIN) / (DISTANCE_MAX - DISTANCE_MIN), 0, 1)
	local density = NIGHT.hazeNear + (NIGHT.hazeFar - NIGHT.hazeNear) * math.sqrt(t)
	if math.abs(density - hazeApplied) >= HAZE_STEP or haze.Density ~= hazeApplied then
		hazeApplied = density
		haze.Density = density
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
		-- zaten neon olan pencere kendi rengiyle yanar; ötekiler sıcak sarı neon
		if originals[part].material ~= Enum.Material.Neon then
			part.Color = WINDOW_COLOR
		end
		part.Material = Enum.Material.Neon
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
		applyLighting(night)
		applyAll(night)
	end
end

--- QA: false = aydınlık alacakaranlık (lambalar söner), true ya da nil = kalıcı neon gece.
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
	-- sunucu saati değiştirirse bu istemcide hemen geri alınır
	table.insert(connections, Lighting:GetPropertyChangedSignal("ClockTime"):Connect(holdClock))

	check()
	local elapsed = 0
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			updateHaze()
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
	hazeApplied = -1
end

return DayNight
