--!strict
-- Başka oyuncuların hatları: sunucudan LineMap ile gelen ortak harita kayıtlarını (Util/LineMapCodec) tutar ve
-- LineRenderer'a ince, soluk şerit olarak çizdirir (LineRenderer.setOther). Kendi hatları burada değil, LineRoute
-- ile gelir; sunucu bu oyuncuya kendi kaydını yollamaz, gelse de atlanır.
-- Yol ağı düğümlerinin konumu ilk geldiğinde saklanır; güzergâh düğüm numaralarından kurulur. İletideki "tam liste"
-- kaydında olmayan hatlar kalkar (ilk eşitleme; oyuncu çıkınca boş tam liste gelir).
-- Anahtar "<UserId>:<hat kimliği>" (araç anahtarıyla aynı biçim): kendi hat kimlikleriyle çakışmaz.
-- Sınır: en çok MAX_DRAWN hat çizilir. Fazlası varsa kameranın baktığı noktaya en yakın olanlar (eşitlikte en yeni)
-- seçilir (LineMapCodec.pick). Seçim kayıtlar değişince hemen, kamera RESELECT_DISTANCE kadar kayınca da en çok
-- RESELECT_INTERVAL'de bir yeniden yapılır.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Style = require(Shared:WaitForChild("Style"))
local LineMapCodec = require(Shared:WaitForChild("Util"):WaitForChild("LineMapCodec"))

local Camera = require(script.Parent.Camera)
local LineRenderer = require(script.Parent.LineRenderer)

local OtherLines = {}

type Record = {
	key: string,
	owner: number,
	id: string,
	color: number, -- renk sırası (Style.lineColor)
	flat: { number }, -- güzergâh, düz XZ dizisi (yol ortası)
	minX: number, -- sınır kutusu (çizim sınırı seçimi için)
	minZ: number,
	maxX: number,
	maxZ: number,
	order: number, -- geliş sırası (büyük: daha yeni)
}

local MAX_DRAWN = 60 -- en çok bu kadar başka oyuncu hattı çizilir
local RESELECT_INTERVAL = 1 -- sn: sınır aşılmışken kamera kayması en çok bu aralıkla denetlenir
local RESELECT_DISTANCE = 250 -- stud: kamera bu kadar kayınca seçim yenilenir

local nodeX: { [number]: number } = {}
local nodeZ: { [number]: number } = {}
local records: { [string]: Record } = {}
local byOwner: { [number]: { [string]: boolean } } = {}
local drawn: { [string]: Record } = {} -- çizilen anahtar → çizildiği kayıt
local recordCount = 0
local counter = 0
local changed = false
local nextCheck = 0
local pickedX, pickedZ = 0, 0
local connections: { RBXScriptConnection } = {}

local function remove(key: string)
	local record = records[key]
	if not record then
		return
	end
	records[key] = nil
	recordCount -= 1
	local keys = byOwner[record.owner]
	if keys then
		keys[key] = nil
		if not next(keys) then
			byOwner[record.owner] = nil
		end
	end
	changed = true
end

local function sameFlat(a: { number }, b: { number }): boolean
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local function upsert(owner: number, id: string, color: number, flat: { number })
	local key = LineMapCodec.key(owner, id)
	local existing = records[key]
	if existing and existing.color == color and sameFlat(existing.flat, flat) then
		return -- aynısı yeniden geldi (yeniden eşitleme): sırası da korunur
	end
	local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
	for i = 1, #flat, 2 do
		local x, z = flat[i], flat[i + 1]
		minX, maxX = math.min(minX, x), math.max(maxX, x)
		minZ, maxZ = math.min(minZ, z), math.max(maxZ, z)
	end
	if not records[key] then
		recordCount += 1
	end
	counter += 1
	records[key] = {
		key = key,
		owner = owner,
		id = id,
		color = color,
		flat = flat,
		minX = minX,
		minZ = minZ,
		maxX = maxX,
		maxZ = maxZ,
		order = counter,
	}
	local keys = byOwner[owner]
	if not keys then
		keys = {}
		byOwner[owner] = keys
	end
	keys[key] = true
	changed = true
end

local function onMessage(raw: any)
	local message = LineMapCodec.decode(raw)
	if not message then
		return
	end
	local positions = message.positions
	for i = 1, #positions, 3 do
		local node = positions[i]
		nodeX[node], nodeZ[node] = positions[i + 1], positions[i + 2]
	end
	local own = Players.LocalPlayer.UserId
	for _, entry in message.owners do
		local owner = entry.owner
		if owner == own then
			continue -- kendi hatları LineRoute ile gelir
		end
		local listed: { [string]: boolean } = {}
		for _, route in entry.routes do
			local key = LineMapCodec.key(owner, route.id)
			listed[key] = true
			local flat = if #route.nodes > 0 then LineMapCodec.flat(route.nodes, nodeX, nodeZ) else nil
			if flat then
				upsert(owner, route.id, route.color, flat)
			else
				remove(key) -- hat kalktı (ya da güzergâhı kurulamadı)
			end
		end
		local keys = byOwner[owner]
		if entry.full and keys then
			local stale: { string } = {}
			for key in keys do
				if not listed[key] then
					table.insert(stale, key)
				end
			end
			for _, key in stale do
				remove(key)
			end
		end
	end
end

-- Çizilecek hatları seçer ve LineRenderer'a bildirir (kalkanlar silinir, yeni ya da değişenler çizilir)
local function apply()
	changed = false
	local fx, fz = Camera.focus()
	pickedX, pickedZ = fx, fz
	local candidates: { LineMapCodec.Candidate } = {}
	for key, record in records do
		table.insert(candidates, {
			key = key,
			minX = record.minX,
			minZ = record.minZ,
			maxX = record.maxX,
			maxZ = record.maxZ,
			order = record.order,
		})
	end
	local keep: { [string]: boolean } = {}
	for _, key in LineMapCodec.pick(candidates, fx, fz, MAX_DRAWN) do
		keep[key] = true
	end
	local dropped: { string } = {}
	for key in drawn do
		if not keep[key] then
			table.insert(dropped, key)
		end
	end
	for _, key in dropped do
		drawn[key] = nil
		LineRenderer.setOther(key, nil)
	end
	for key in keep do
		local record = records[key]
		if record and drawn[key] ~= record then
			drawn[key] = record
			LineRenderer.setOther(key, record.flat, Style.lineColor(record.color))
		end
	end
end

local function onHeartbeat()
	if changed then
		apply()
		return
	end
	if recordCount <= MAX_DRAWN then
		return
	end
	local now = os.clock()
	if now < nextCheck then
		return
	end
	nextCheck = now + RESELECT_INTERVAL
	local fx, fz = Camera.focus()
	local dx, dz = fx - pickedX, fz - pickedZ
	if dx * dx + dz * dz >= RESELECT_DISTANCE * RESELECT_DISTANCE then
		apply()
	end
end

--- Bilinen başka oyuncu hattı sayısı (çizilenlerden fazla olabilir: MAX_DRAWN).
function OtherLines.count(): number
	return recordCount
end

--- Başka oyuncunun hattı biliniyor mu (anahtar "<UserId>:<hat>").
function OtherLines.has(key: string): boolean
	return records[key] ~= nil
end

function OtherLines.start()
	table.insert(connections, Net.event("LineMap").OnClientEvent:Connect(onMessage))
	table.insert(connections, RunService.Heartbeat:Connect(onHeartbeat))
end

function OtherLines.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for key in drawn do
		LineRenderer.setOther(key, nil)
	end
	table.clear(drawn)
	table.clear(records)
	table.clear(byOwner)
	table.clear(nodeX)
	table.clear(nodeZ)
	recordCount = 0
	changed = false
end

return OtherLines
