--!strict
-- Karakter doğuşu (CharacterAutoLoads kapalı): garaj verilince oyuncu kendi garajında doğar; ölünce 3 sn sonra
-- yeniden. Garaj yoksa (ya da bir şey ters giderse) şehir meydanında doğar.

local Players = game:GetService("Players")

local WorldApi = require(script.Parent.Parent.Lib.WorldApi)
local Garages = require(script.Parent.Garages)

local RESPAWN_DELAY = 3
local FALLBACK_DELAY = 20 -- bu sürede garaj gelmezse meydanda doğ
local LIFT = Vector3.new(0, 3, 0)

local Spawning = {}

local spawning: { [Player]: boolean } = {}
local connections: { [Player]: { RBXScriptConnection } } = {}

local function targetCFrame(player: Player): CFrame
	local index = Garages.indexOf(player)
	if index then
		return WorldApi.garageSpawnCFrame(index) + LIFT
	end
	return WorldApi.spawnCFrame() + LIFT
end

local function place(player: Player, character: Model)
	local ok, err = pcall(function()
		character:PivotTo(targetCFrame(player))
	end)
	if not ok then
		warn(`[Spawning] {player.Name} yerleştirilemedi: {err}`)
	end
end

local function spawnCharacter(player: Player)
	if player.Parent ~= Players or spawning[player] then
		return
	end
	spawning[player] = true
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	spawning[player] = nil
	if not ok then
		warn(`[Spawning] {player.Name} doğurulamadı: {err}`)
		return
	end
	local character = player.Character
	if character and player.Parent == Players then
		place(player, character)
	end
end

local function isAlive(character: Model?): boolean
	if not character or not character.Parent then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end
	return humanoid.Health > 0
end

local function onCharacterAdded(player: Player, character: Model)
	local found = character:WaitForChild("Humanoid", 10)
	if not found or not found:IsA("Humanoid") then
		return
	end
	local humanoid = found :: Humanoid
	humanoid.Died:Once(function()
		task.delay(RESPAWN_DELAY, function()
			if player.Parent == Players and player.Character == character then
				spawnCharacter(player)
			end
		end)
	end)
end

local function onPlayerAdded(player: Player)
	if connections[player] then
		return
	end
	connections[player] = {
		player.CharacterAdded:Connect(function(character: Model)
			onCharacterAdded(player, character)
		end),
	}
	-- profil/garaj gecikirse (ya da garaj yoksa) yine de doğsun
	task.delay(FALLBACK_DELAY, function()
		if player.Parent == Players and not player.Character and not spawning[player] then
			spawnCharacter(player)
		end
	end)
end

local function onGarageAssigned(player: Player, _index: number)
	local character = player.Character
	if character and isAlive(character) then
		place(player, character)
	else
		spawnCharacter(player)
	end
end

function Spawning.init()
	Garages.assigned.connect(onGarageAssigned)
	Players.PlayerRemoving:Connect(function(player: Player)
		local list = connections[player]
		if list then
			for _, connection in list do
				connection:Disconnect()
			end
		end
		connections[player] = nil
		spawning[player] = nil
	end)
end

function Spawning.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return Spawning
