--!strict
-- Dünyadaki istemleri (ProximityPrompt) panellere bağlar: "GalleryPrompt" → galeri; "GaragePrompt" → kendi
-- garajınsa garaj paneli, değilse kısa bildirim. Etiket istemin kendisinde ya da ebeveyninde olabilir.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Ui = script.Parent.Parent.Ui
local Router = require(Ui.Router)
local Text = require(Ui.Text)

local Notifications = require(script.Parent.Notifications)
local Store = require(script.Parent.Store)

local Prompts = {}

local GALLERY_TAG = "GalleryPrompt"
local GARAGE_TAG = "GaragePrompt"

local connections: { RBXScriptConnection } = {}

-- İstemin ya da ebeveyninin etiketi var mı? Varsa etiketli örneği döndürür.
local function tagged(prompt: ProximityPrompt, tag: string): Instance?
	if CollectionService:HasTag(prompt, tag) then
		return prompt
	end
	local parent = prompt.Parent
	if parent and CollectionService:HasTag(parent, tag) then
		return parent
	end
	return nil
end

local function garageAttribute(instance: Instance?): number?
	if not instance then
		return nil
	end
	local value = instance:GetAttribute("GarageIndex")
	return if typeof(value) == "number" then value else nil
end

-- GarageIndex özniteliği etiketli örnekte, istemde ya da istemin ebeveyninde olabilir
local function garageIndexOf(prompt: ProximityPrompt, holder: Instance): number?
	return garageAttribute(holder) or garageAttribute(prompt) or garageAttribute(prompt.Parent)
end

local function onTriggered(prompt: ProximityPrompt, player: Player)
	if player ~= Players.LocalPlayer then
		return
	end
	if tagged(prompt, GALLERY_TAG) then
		Router.open("gallery")
		return
	end
	local garage = tagged(prompt, GARAGE_TAG)
	if not garage then
		return
	end
	local state = Store.get()
	if not state or state.garageIndex <= 0 then
		Notifications.show(Text.NoGarageYet, "info")
		return
	end
	if garageIndexOf(prompt, garage) == state.garageIndex then
		Router.open("garage")
	else
		Notifications.show(Text.NotYourGarage, "info")
	end
end

-- İstem metnini oyuncunun dilinde yeniden yazar (sunucu iki dilli yazar; istemcideki değişiklik yalnız bu oyuncuya)
local function localize(instance: Instance, tag: string)
	local prompt: ProximityPrompt? = if instance:IsA("ProximityPrompt")
		then instance
		else instance:FindFirstChildWhichIsA("ProximityPrompt")
	if not prompt then
		return
	end
	if tag == GALLERY_TAG then
		prompt.ActionText = Text.Prompts.gallery
		prompt.ObjectText = Text.Prompts.galleryObject
	else
		prompt.ActionText = Text.Prompts.garage
	end
end

local function watchTag(tag: string)
	for _, instance in CollectionService:GetTagged(tag) do
		localize(instance, tag)
	end
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance: Instance)
			localize(instance, tag)
		end)
	)
end

function Prompts.start()
	table.insert(connections, ProximityPromptService.PromptTriggered:Connect(onTriggered))
	watchTag(GALLERY_TAG)
	watchTag(GARAGE_TAG)
end

function Prompts.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
end

return Prompts
