--!strict
-- Sıcak, yumuşak ışık (kuş bakışı görünüm için): aydınlık gölgeler, sıcak güneş tonu, çok hafif pus, biraz
-- doygunluk, ince parlama ve güneş huzmesi. ClockTime'a dokunmaz (gün döngüsü sistemi yürütür); Technology
-- proje dosyasında Future. Tekrar çağrılırsa eski efektleri değiştirir.

local Lighting = game:GetService("Lighting")

local Atmosphere = {}

local EFFECTS = { "CozyAtmosphere", "CozyColor", "CozyBloom", "CozySunRays" }

function Atmosphere.apply()
	Lighting.Ambient = Color3.fromRGB(122, 106, 96)
	Lighting.OutdoorAmbient = Color3.fromRGB(162, 146, 130)
	Lighting.Brightness = 2.4
	Lighting.ColorShift_Top = Color3.fromRGB(72, 48, 22)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.ExposureCompensation = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25

	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") or table.find(EFFECTS, child.Name) then
			child:Destroy()
		end
	end

	-- pus hafif: kamera 1600 studa kadar uzaklaşır, şehir soluk görünmemeli; yalnız ufuk yumuşar
	local haze = Instance.new("Atmosphere")
	haze.Name = "CozyAtmosphere"
	haze.Density = 0.14
	haze.Offset = 0.2
	haze.Color = Color3.fromRGB(246, 226, 198)
	haze.Decay = Color3.fromRGB(198, 154, 124)
	haze.Glare = 0.08
	haze.Haze = 0.9
	haze.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "CozyColor"
	color.Brightness = 0.02
	color.Contrast = 0.08
	color.Saturation = 0.15
	color.TintColor = Color3.fromRGB(255, 246, 234)
	color.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "CozyBloom"
	bloom.Intensity = 0.35
	bloom.Size = 20
	bloom.Threshold = 1.6
	bloom.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Name = "CozySunRays"
	rays.Intensity = 0.04
	rays.Spread = 0.6
	rays.Parent = Lighting
end

return Atmosphere
