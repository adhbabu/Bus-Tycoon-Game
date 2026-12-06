--!strict
-- Gün döngüsü: Lighting.ClockTime, Config.DAY_SECONDS'te bir tam gün; saat 9:00'dan başlar. Yarım saniyede bir
-- güncellenir (özellik istemcilere kendiliğinden yansır).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local START_HOUR = 9
local STEP = 0.5

local DayCycle = {}

function DayCycle.start()
	local origin = os.clock()
	local daySeconds = math.max(Config.DAY_SECONDS, 1)
	Lighting.ClockTime = START_HOUR
	while true do
		task.wait(STEP)
		local elapsed = os.clock() - origin
		Lighting.ClockTime = (START_HOUR + elapsed / daySeconds * 24) % 24
	end
end

return DayCycle
