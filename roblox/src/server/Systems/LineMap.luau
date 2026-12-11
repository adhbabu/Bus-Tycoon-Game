--!strict
-- Ortak harita: her oyuncunun hatları (sahip UserId, hat kimliği, renk sırası, güzergâh düğümleri) öbür oyunculara
-- LineMap uzak olayıyla gider; istemci başkalarının hatlarını ince ve soluk çizer (Controllers/OtherLines).
--
-- Kaynak sahibine giden son State'tir (State.sent): hat açma, kapama, sıfırlama (ileride düzenleme ve rebirth) hep
-- oradan görünür, sistemlerin her biri ayrıca haber vermez. Sahip kirli işaretlenir; TICK'te bir son yayımlanan
-- hâliyle karşılaştırılır ve yalnız farklar (yeni ya da değişen hat, kalkan hat) izleyicilerin kuyruğuna girer.
-- İzleyici: RequestSync yollamış oyuncu (State.syncRequested). Eşitlemede başka herkesin bütün hatları "tam liste"
-- olarak kuyruğa girer. Oyuncu çıkınca izleyicilere boş tam liste gider (bütün hatları kalkar). Kimse kendi
-- hattını buradan almaz: kendi hatları LineRoute ile gelir.
--
-- Yük küçük ve sınırlı: güzergâh düğüm numarasıdır (2 bayt); bir düğümün konumu her izleyiciye yalnız bir kez gider
-- (izleyici başına bilinen düğümler tutulur). İzleyici başına TICK'te en çok BYTES_PER_TICK bayt yollanır (en az
-- bir sahip kaydı); artanı sıradaki tike kalır. Tekrar tekrar RequestSync kuyruğu büyütmez: yeni tam liste eski
-- kayıtların yerine geçer.
-- Kayıt (DataStore) değişmez: burası yalnız oturumluk görünümdür.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Style = require(ReplicatedStorage.Shared.Style)
local Types = require(ReplicatedStorage.Shared.Types)
local LineMapCodec = require(ReplicatedStorage.Shared.Util.LineMapCodec)
local Network = require(script.Parent.Parent.Lib.Network)
local State = require(script.Parent.State)

-- Yayımlanmış bir hat: imza (duraklar ve renk) değişmedikçe güzergâhı yeniden hesaplanmaz
type Published = {
	signature: string,
	route: LineMapCodec.Route,
}

type Viewer = {
	known: { [number]: boolean }, -- konumu bu istemciye yollanmış düğümler
	queue: { LineMapCodec.Owner }, -- yollanacak sahip kayıtları (sırayla)
}

local TICK = 0.25 -- sn
local BYTES_PER_TICK = 8000 -- izleyici başına tik bütçesi (≈ 32 KB/sn, yalnız kuyruk birikmişken)

local LineMap = {}

local mapEvent: RemoteEvent
local published: { [Player]: { [string]: Published } } = {} -- sahip → hat kimliği → yayımlanan
local latest: { [Player]: { Types.LineInfo } } = {} -- sahibin son State'teki hatları
local dirty: { [Player]: boolean } = {}
local viewers: { [Player]: Viewer } = {}

local function present(player: Player): boolean
	return player.Parent == Players
end

-- Sahibin güncel hatlarını yayımlananla karşılaştırır: değişenler ve kalkanlar (yoksa nil)
local function diff(owner: Player): LineMapCodec.Owner?
	local lines: { Types.LineInfo } = latest[owner] or {}
	local before: { [string]: Published } = published[owner] or {}
	local after: { [string]: Published } = {}
	local routes: { LineMapCodec.Route } = {}
	for _, line in lines do
		local color = Style.lineColorIndex(line.id)
		local signature = `{line.a}>{line.b}#{color}`
		local previous = before[line.id]
		if previous and previous.signature == signature then
			after[line.id] = previous
		else
			local nodes = Network.lineNodes(line.a, line.b)
			if nodes and #nodes >= 2 then
				local route: LineMapCodec.Route = { id = line.id, color = color, nodes = nodes }
				after[line.id] = { signature = signature, route = route }
				table.insert(routes, route)
			end
		end
	end
	for lineId, previous in before do
		if not after[lineId] then
			table.insert(routes, { id = lineId, color = previous.route.color, nodes = {} })
		end
	end
	published[owner] = after
	if #routes == 0 then
		return nil
	end
	return { owner = owner.UserId, full = false, routes = routes }
end

local function enqueue(record: LineMapCodec.Owner, except: Player)
	for viewer, state in viewers do
		if viewer ~= except then
			table.insert(state.queue, record)
		end
	end
end

-- Kuyruğun başından bütçe kadar kaydı tek iletide yollar (en az bir kayıt). Konumu bu istemcinin henüz bilmediği
-- düğümler iletiye eklenir ve bilinir sayılır.
local function flushViewer(viewer: Player, state: Viewer)
	local queue, known = state.queue, state.known
	local owners: { LineMapCodec.Owner } = {}
	local positions: { number } = {}
	local bytes = LineMapCodec.HEADER_SIZE
	while #queue > 0 do
		local record = queue[1]
		local fresh = 0
		for _, route in record.routes do
			for _, node in route.nodes do
				if not known[node] then
					fresh += 1
				end
			end
		end
		local size = LineMapCodec.ownerSize(record) + fresh * LineMapCodec.POSITION_SIZE
		if #owners > 0 and bytes + size > BYTES_PER_TICK then
			break
		end
		table.remove(queue, 1)
		bytes += size
		table.insert(owners, record)
		for _, route in record.routes do
			for _, node in route.nodes do
				if not known[node] then
					local x, z = Network.nodePosition(node)
					if x and z then
						known[node] = true
						table.insert(positions, node)
						table.insert(positions, x)
						table.insert(positions, z)
					end
				end
			end
		end
	end
	if #owners > 0 then
		mapEvent:FireClient(viewer, LineMapCodec.encode({ positions = positions, owners = owners }))
	end
end

local function step()
	-- kirli sahiplerin farkları bütün izleyicilere (sahibin kendisi hariç)
	if next(dirty) then
		local owners: { Player } = {}
		for owner in dirty do
			table.insert(owners, owner)
		end
		table.clear(dirty)
		for _, owner in owners do
			if present(owner) and latest[owner] then
				local record = diff(owner)
				if record then
					enqueue(record, owner)
				end
			end
		end
	end
	local gone: { Player } = {}
	for viewer, state in viewers do
		if not present(viewer) then
			table.insert(gone, viewer)
		elseif #state.queue > 0 then
			flushViewer(viewer, state)
		end
	end
	for _, viewer in gone do
		viewers[viewer] = nil
	end
end

-- Sahibe durum gitti: hatları değişmiş olabilir
local function onStateSent(player: Player, state: Types.PlayerState)
	if not present(player) then
		return
	end
	latest[player] = state.lines
	dirty[player] = true
end

-- İzleyici eşitlendi: başka herkesin bütün hatları (tam liste). Önceki kuyruktan yalnız çıkan oyuncuların boş tam
-- listeleri kalır (yeni tam liste onları kapsamaz); gerisini yeni tam liste kapsar, kuyruk büyümez.
local function onSyncRequested(player: Player)
	if not present(player) then
		return
	end
	local state = viewers[player]
	if state then
		local kept: { LineMapCodec.Owner } = {}
		for _, record in state.queue do
			if record.full and #record.routes == 0 then
				table.insert(kept, record)
			end
		end
		state.queue = kept
	else
		state = { known = {}, queue = {} }
		viewers[player] = state
	end
	-- hatsız sahipler de boş tam listeyle girer: kuyruktan atılan kaldırma kayıtlarını onlar kapsar
	for owner, lines in published do
		if owner ~= player and present(owner) then
			local routes: { LineMapCodec.Route } = {}
			for _, entry in lines do
				table.insert(routes, entry.route)
			end
			table.sort(routes, function(a: LineMapCodec.Route, b: LineMapCodec.Route): boolean
				return a.id < b.id
			end)
			table.insert(state.queue, { owner = owner.UserId, full = true, routes = routes })
		end
	end
end

-- Oyuncu çıktı: izleyici olarak bırakılır; sahip olarak hatları herkesten kalkar
local function onRemoving(player: Player)
	viewers[player] = nil
	dirty[player] = nil
	latest[player] = nil
	local had = published[player]
	published[player] = nil
	if had and next(had) then
		enqueue({ owner = player.UserId, full = true, routes = {} }, player)
	end
end

function LineMap.init()
	mapEvent = Net.event("LineMap")
	State.sent.connect(onStateSent)
	State.syncRequested.connect(onSyncRequested)
	Players.PlayerRemoving:Connect(onRemoving)
end

function LineMap.start()
	while true do
		task.wait(TICK)
		step()
	end
end

return LineMap
