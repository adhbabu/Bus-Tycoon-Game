--!strict
-- Işık: sade harita görünümü için düz, aydınlık ve tarafsız ışık. Renkler Shared.Style'daki gibi görünsün diye
-- ortam ışığı yüksek, gölgeler yumuşak ve soluk; pus, parlama, güneş huzmesi ve renk oyunu yok (sahnenin asıl
-- renkleri hatlardır). Saat sabit öğle (gün döngüsü yok). Tekrar çağrılırsa eski efektleri kaldırır.
-- İki ışık var: şehir sunucuları Style.light (binalı şehir), dünya sunucusu Style.worldLight (düz atlas haritası çok
-- daha az ışıkla: neden ve hesap Style.worldLight'ın üstünde).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local Style = require(ReplicatedStorage.Shared.Style)

local Atmosphere = {}

local OLD_EFFECTS = { "CozyAtmosphere", "CozyColor", "CozyBloom", "CozySunRays", "MapColor" }

export type Profile = typeof(Style.light)

--- Bu sunucunun ışığı: dünya haritasında Style.worldLight, şehirde Style.light.
function Atmosphere.profile(): Profile
	return if City.IS_WORLD then Style.worldLight else Style.light
end

--- Verilen ışığı kurar.
function Atmosphere.applyProfile(light: Profile)
	Lighting.ClockTime = light.clockTime
	Lighting.GeographicLatitude = 30
	Lighting.Ambient = light.ambient
	Lighting.OutdoorAmbient = light.outdoorAmbient
	Lighting.Brightness = light.brightness
	Lighting.ColorShift_Top = Color3.new(0, 0, 0)
	Lighting.ColorShift_Bottom = Color3.new(0, 0, 0)
	Lighting.EnvironmentDiffuseScale = 0
	Lighting.EnvironmentSpecularScale = 0
	Lighting.ExposureCompensation = 0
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

	-- hafif kontrast: düz renkler soluk görünmesin
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "MapColor"
	color.Contrast = 0.04
	color.Saturation = 0.05
	color.Parent = Lighting
end

--- Bu sunucunun ışığını kurar (Atmosphere.profile()).
function Atmosphere.apply()
	Atmosphere.applyProfile(Atmosphere.profile())
end

return Atmosphere
