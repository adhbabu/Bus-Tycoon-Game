--!strict
-- Işık: kalıcı neon gece (Shared.Style.light). Koyu mavi ortam ışığı (harita kararmaz, okunur kalır), soluk ay ışığı,
-- yıldızlı gökyüzü (Roblox'un yerleşik gökyüzü dokuları; yeni varlık yok), açık mor pus. Parlama (BloomEffect) eşiği
-- yüksek: yalnız Neon parçalar (hatlar, pencere şeritleri, tabelalar) parlar. Renk düzeltmesi doygunluğu ve
-- karşıtlığı artırır, hafif soğuk ton verir. İstemci (Controllers/DayNight) saati tutar ve pusu kamera uzaklığına göre
-- inceltir. Tekrar çağrılırsa eski efektleri kaldırıp yeniden kurar.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Style = require(ReplicatedStorage.Shared.Style)

local Atmosphere = {}

Atmosphere.BLOOM = "NeonBloom"
Atmosphere.COLOR = "NeonColor"
Atmosphere.HAZE = "NeonHaze"
Atmosphere.SKY = "NightSky"

local OLD_EFFECTS = { "CozyAtmosphere", "CozyColor", "CozyBloom", "CozySunRays", "MapColor" }

function Atmosphere.apply()
	local light = Style.light
	Lighting.ClockTime = light.clockTime
	Lighting.GeographicLatitude = light.latitude
	Lighting.Ambient = light.ambient
	Lighting.OutdoorAmbient = light.outdoorAmbient
	Lighting.Brightness = light.brightness
	Lighting.ColorShift_Top = Color3.new(0, 0, 0)
	Lighting.ColorShift_Bottom = Color3.new(0, 0, 0)
	Lighting.EnvironmentDiffuseScale = 0.2
	Lighting.EnvironmentSpecularScale = 0.2
	Lighting.ExposureCompensation = light.exposure
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = light.shadowSoftness
	Lighting.FogStart = 100000
	Lighting.FogEnd = 100000

	for _, child in Lighting:GetChildren() do
		if
			child:IsA("Atmosphere")
			or child:IsA("Sky")
			or child:IsA("PostEffect")
			or table.find(OLD_EFFECTS, child.Name)
		then
			child:Destroy()
		end
	end

	-- yıldızlı gece gökyüzü: dokular yerleşik varsayılan (yalnız yıldız sayısı ve ay)
	local sky = Instance.new("Sky")
	sky.Name = Atmosphere.SKY
	sky.StarCount = light.stars
	sky.CelestialBodiesShown = true
	sky.MoonAngularSize = 14
	sky.Parent = Lighting

	-- açık mor gece pusu (yoğunluğu istemci kamera uzaklığına göre değiştirir)
	local haze = Instance.new("Atmosphere")
	haze.Name = Atmosphere.HAZE
	haze.Density = light.hazeStart
	haze.Offset = 0
	haze.Color = light.hazeColor
	haze.Decay = light.hazeDecay
	haze.Glare = 0
	haze.Haze = light.hazeHaze
	haze.Parent = Lighting

	-- neon parlaması: eşik yüksek, yalnız Neon malzeme parlar
	local bloom = Instance.new("BloomEffect")
	bloom.Name = Atmosphere.BLOOM
	bloom.Intensity = light.bloomIntensity
	bloom.Size = light.bloomSize
	bloom.Threshold = light.bloomThreshold
	bloom.Parent = Lighting

	-- canlı renk: doygunluk, karşıtlık, hafif soğuk ton
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = Atmosphere.COLOR
	color.Saturation = light.saturation
	color.Contrast = light.contrast
	color.Brightness = 0.05 -- karşıtlık koyu lacivert zemini siyaha ezmesin
	color.TintColor = light.tint
	color.Parent = Lighting
end

return Atmosphere
