--!strict
-- Hedeflerin saf kuralları (Roblox'suz; CI testleri de okur). Hedef listesi Config.GOALS'tadır (parametreyle verilir):
-- her hedef bir sayaca (stat) bakar, sayaç hedefe (target) varınca hedef kendiliğinden tamamlanır. Tamamlanma
-- kalıcıdır (sonra araç satılsa ya da hat kapansa da geri alınmaz); ödülü oyuncu ister ve yalnız bir kez verilir.
-- Kayıtta hedef başına durum: yok = sürüyor, "done" = tamamlandı (ödül bekliyor), "claimed" = ödül alındı.
-- Hedefler ömür boyudur: ileride rebirth parayı, araçları ve hatları sıfırlasa da korunur (ödül iki kez alınmasın).
--
-- Sayaçlar (stat):
--   buses       filodaki araç sayısı             lines       açık hat sayısı
--   garage      garaj seviyesi                   lineBuses   tek bir hatta çalışan en çok araç
--   passengers  ömür boyu taşınan yolcu          earned      ömür boyu seferlerden kazanılan (TL)

export type Status = "active" | "done" | "claimed"

export type Def = {
	id: string,
	stat: string,
	target: number,
	reward: number,
}

export type Stats = {
	buses: number,
	lines: number,
	garage: number,
	lineBuses: number,
	passengers: number,
	earned: number,
}

-- İstemciye giden hedef satırı (Types.GoalInfo ile aynı biçim)
export type Info = {
	id: string,
	progress: number, -- sayacın değeri, hedefe kırpılmış (tamamlanmışsa hedefin kendisi)
	status: Status,
}

-- Kayıttaki durumlar: yalnız "done" ve "claimed" yazılır
export type Saved = { [string]: Status }

local Goals = {}

Goals.MAX_ID_LENGTH = 24 -- hedef kimliğinin en uzun boyu (sunucunun Guard.MAX_ID_LENGTH'i ile aynı)
Goals.MAX_UNKNOWN = 32 -- kayıtta korunan, bu sürümün bilmediği hedef durumu en çok bu kadar

--- Tek bir hatta çalışan en çok araç: hatta atanmış her aracın hat kimliği (garajdakiler listede yok).
function Goals.busiest(lineIds: { string }): number
	local perLine: { [string]: number } = {}
	local most = 0
	for _, id in lineIds do
		local n = (perLine[id] or 0) + 1
		perLine[id] = n
		most = math.max(most, n)
	end
	return most
end

-- Sayacın ham değeri (bilinmeyen sayaç: 0)
local function statValue(stat: string, stats: Stats): number
	if stat == "buses" then
		return stats.buses
	elseif stat == "lines" then
		return stats.lines
	elseif stat == "garage" then
		return stats.garage
	elseif stat == "lineBuses" then
		return stats.lineBuses
	elseif stat == "passengers" then
		return stats.passengers
	elseif stat == "earned" then
		return stats.earned
	end
	return 0
end

--- Hedefin baktığı sayacın değeri (bilinmeyen sayaç ya da bozuk değer: 0).
function Goals.value(def: Def, stats: Stats): number
	local value = statValue(def.stat, stats)
	if value ~= value or value == math.huge or value < 0 then
		return 0
	end
	return value
end

--- Kimliği verilen hedef (yoksa nil).
function Goals.find(defs: { Def }, id: string): Def?
	for _, def in defs do
		if def.id == id then
			return def
		end
	end
	return nil
end

--- Sayacı hedefe yeni varan hedeflerin kimlikleri (kayıtta durumu olanlar atlanır; liste sırasıyla).
function Goals.evaluate(defs: { Def }, stats: Stats, saved: Saved): { string }
	local reached: { string } = {}
	for _, def in defs do
		if saved[def.id] == nil and Goals.value(def, stats) >= def.target then
			table.insert(reached, def.id)
		end
	end
	return reached
end

--- İstemciye giden hedef listesi (Config sırasıyla): ilerleme ve durum.
function Goals.view(defs: { Def }, stats: Stats, saved: Saved): { Info }
	local list: { Info } = table.create(#defs)
	for _, def in defs do
		local stored = saved[def.id]
		local status: Status = "active"
		if stored == "done" then
			status = "done"
		elseif stored == "claimed" then
			status = "claimed"
		end
		local progress = if status == "active"
			then math.clamp(math.floor(Goals.value(def, stats)), 0, def.target)
			else def.target
		table.insert(list, { id = def.id, progress = progress, status = status })
	end
	return list
end

--- Ödülü alınabilecek hedef: tamamlanmış ("done") ve ödülü alınmamışsa tanımı, değilse nil.
function Goals.claimable(defs: { Def }, saved: Saved, id: string): Def?
	if saved[id] ~= "done" then
		return nil
	end
	return Goals.find(defs, id)
end

--- Kayıttan gelen durumlar: geçerli durumlar ("done", "claimed") kalır. Bu sunucunun bilmediği hedefler de (kimlik
--- biçimindeyse, en çok MAX_UNKNOWN tane) korunur: güncelleme sırasında eski sürümle açık kalan bir sunucu, yeni
--- sürümün eklediği hedefin "claimed" durumunu kayıttan silerse oyuncu yeni sunucuda o ödülü ikinci kez alırdı.
--- Bilinmeyen hedef listede görünmez ve alınamaz (Goals.view / Goals.claimable yalnız tanımlara bakar).
function Goals.sanitize(defs: { Def }, raw: any): Saved
	local saved: Saved = {}
	if typeof(raw) ~= "table" then
		return saved
	end
	local known: { [string]: boolean } = {}
	for _, def in defs do
		known[def.id] = true
		local value = raw[def.id]
		if value == "done" then
			saved[def.id] = "done"
		elseif value == "claimed" then
			saved[def.id] = "claimed"
		end
	end
	local kept = 0
	for id, value in raw do
		if kept >= Goals.MAX_UNKNOWN then
			break
		end
		if
			typeof(id) == "string"
			and not known[id]
			and #id <= Goals.MAX_ID_LENGTH
			and string.match(id, "^[%w_]+$") ~= nil
			and (value == "done" or value == "claimed")
		then
			kept += 1
			if value == "done" then
				saved[id] = "done"
			else
				saved[id] = "claimed"
			end
		end
	end
	return saved
end

--- Ödülü bekleyen (tamamlanmış, alınmamış) hedef sayısı.
function Goals.pending(goals: { Info }): number
	local n = 0
	for _, goal in goals do
		if goal.status == "done" then
			n += 1
		end
	end
	return n
end

--- Önceki listede sürerken şimdi tamamlanmış hedefler (bildirim için). Önceki liste yoksa (ilk durum) boş.
function Goals.newlyDone(previous: { Info }?, current: { Info }): { string }
	local result: { string } = {}
	if not previous then
		return result
	end
	local before: { [string]: Status } = {}
	for _, goal in previous do
		before[goal.id] = goal.status
	end
	for _, goal in current do
		if goal.status == "done" and before[goal.id] == "active" then
			table.insert(result, goal.id)
		end
	end
	return result
end

--- Gösterim sırası: önce ödülü bekleyenler, sonra sürenler, en sonda ödülü alınanlar (her grupta liste sırası).
function Goals.sorted(goals: { Info }): { Info }
	local rank: { [string]: number } = { done = 1, active = 2, claimed = 3 }
	local indexed: { { goal: Info, index: number } } = table.create(#goals)
	for index, goal in goals do
		table.insert(indexed, { goal = goal, index = index })
	end
	table.sort(indexed, function(a, b): boolean
		local ra, rb = rank[a.goal.status] or 2, rank[b.goal.status] or 2
		if ra ~= rb then
			return ra < rb
		end
		return a.index < b.index
	end)
	local result: { Info } = table.create(#goals)
	for _, entry in indexed do
		table.insert(result, entry.goal)
	end
	return result
end

return Goals
