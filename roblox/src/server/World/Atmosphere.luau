--!strict
-- Sıcak, yumuşak ışık: ortam renkleri, hafif pus, biraz sıcaklık ve doygunluk, ince parlama ve güneş huzmesi.
-- ClockTime'a dokunmaz (gün döngüsü sistemi yürütür). Tekrar çağrılırsa eski efektleri değiştirir.

local Lighting = game:GetService("Lighting")

local Atmosphere = {}

local EFFECTS = { "CozyColor", "CozyBloom", "CozySunRays" }

function Atmosphere.apply()
	Lighting.Ambient = Color3.fromRGB(118, 102, 92)
	Lighting.OutdoorAmbient = Color3.fromRGB(156, 140, 124)
	Lighting.Brightness = 2.2
	Lighting.EnvironmentDiffuseScale = 0.55
	Lighting.EnvironmentSpecularScale = 0.35
	Lighting.ColorShift_Top = Color3.fromRGB(70, 46, 22)
	Lighting.ShadowSoftness = 0.3

	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") or table.find(EFFECTS, child.Name) then
			child:Destroy()
		end
	end

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Name = "CozyAtmosphere"
	atmosphere.Density = 0.3
	atmosphere.Offset = 0.12
	atmosphere.Color = Color3.fromRGB(246, 224, 196)
	atmosphere.Decay = Color3.fromRGB(196, 150, 120)
	atmosphere.Glare = 0.15
	atmosphere.Haze = 1.4
	atmosphere.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "CozyColor"
	color.Brightness = 0.02
	color.Contrast = 0.06
	color.Saturation = 0.12
	color.TintColor = Color3.fromRGB(255, 246, 234)
	color.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "CozyBloom"
	bloom.Intensity = 0.4
	bloom.Size = 22
	bloom.Threshold = 1.4
	bloom.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Name = "CozySunRays"
	rays.Intensity = 0.05
	rays.Spread = 0.55
	rays.Parent = Lighting
end

return Atmosphere
