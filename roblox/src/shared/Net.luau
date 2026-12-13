--!strict
-- Uzak olaylara tek kapı. Sunucu Net.setup() ile hepsini kurar; iki taraf da Net.event(ad) ile alır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(script.Parent.Remotes)

local FOLDER_NAME = "Remotes"

local Net = {}

local cache: { [string]: RemoteEvent } = {}

--- Yalnız sunucu, açılışta bir kez: bütün olayları kurar.
function Net.setup()
	assert(RunService:IsServer(), "Net.setup yalnız sunucuda çağrılır")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	assert(folder, "Remotes klasörü kurulamadı")
	for _, name in Remotes do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

--- Adı verilen olay. İstemcide sunucu kurana kadar bekler.
function Net.event(name: Remotes.Name): RemoteEvent
	local cached = cache[name]
	if cached then
		return cached
	end
	local folder = if RunService:IsServer()
		then ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		else ReplicatedStorage:WaitForChild(FOLDER_NAME)
	assert(folder, "Net.setup çağrılmadı")
	local remote = if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name)
	assert(remote and remote:IsA("RemoteEvent"), `Uzak olay yok: {name}`)
	local event = remote :: RemoteEvent
	cache[name] = event
	return event
end

return Net
