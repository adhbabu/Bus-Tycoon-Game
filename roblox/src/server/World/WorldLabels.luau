--!strict
-- Dünya haritasının yazıları (yalnız dünya sunucusu; Systems/World "Labels" aşaması, WorldMap'ten sonra kurar):
-- bölgelere ait ülkelerin adları ve deniz adlarının yeri, boyu ve açısı (Util/WorldPaint.countryLabels / seaLabels).
-- Sunucu yalnız yerleri hesaplar ve şehir klasörünün "MapLabels" niteliğine yazar (WorldPaint.encode); yazıları
-- oyuncunun dilinde istemci çizer (Controllers/MapLabels). Parça kurulmaz.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local City = require(ReplicatedStorage.Shared.City)
local WorldPaint = require(ReplicatedStorage.Shared.Util.WorldPaint)
local WorldMap = require(script.Parent.WorldMap)

local WorldLabels = {}

--- Yazıların yerini `parent`in (şehir klasörü) niteliğine yazar. Önce WorldMap kurulmuş olmalı.
function WorldLabels.build(parent: Instance)
	local painted = WorldMap.painted()
	assert(painted, "WorldLabels: önce WorldMap kurulmalı")
	local stops: { WorldPaint.Stop } = {}
	for _, stop in City.STOPS do
		table.insert(stops, { x = stop.x, z = stop.z, weight = stop.weight })
	end
	local labels = WorldPaint.countryLabels(painted.grid, painted.coarse, painted.paint, stops)
	local countries = #labels
	if painted.projection then
		for _, label in WorldPaint.seaLabels(painted.grid, painted.coarse, painted.projection, stops) do
			table.insert(labels, label)
		end
	end
	parent:SetAttribute(WorldPaint.ATTRIBUTE, WorldPaint.encode(labels))
	print(`[World] harita yazıları: {countries} ülke, {#labels - countries} deniz`)
end

return WorldLabels
