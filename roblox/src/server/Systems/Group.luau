--!strict
-- Roblox grubu bonusu: Config.GROUP_ID ayarlıysa sunucu oyuncunun grupta olup olmadığını girişte ve istek üzerine
-- (CheckGroup, "Katıl"dan sonra) sorar; üyeye sefer gelirinde +GROUP_BONUS (Util/Growth.groupMultiplier; BusSim ve
-- State okur). Üyeliği yalnız sunucu belirler: istemci yalnız yeniden sormayı ister (Guard hız sınırı + oyuncu başına
-- GROUP_RECHECK_SECONDS bekleme; bekleme içindeki istek yok sayılmaz, bekleme bitince bir kez sorulur). GROUP_ID 0
-- iken hiçbir sorgu yapılmaz, bonus 1.
-- Sorgu: GroupService:GetGroupsAsync (güncel liste; sunucudaki üyelik sorguları önbellekli olabilir: oyun içinde katılan
-- görünmezdi); o başarısızsa Player:IsInGroupAsync. İkisi de başarısızsa üyelik değişmez.

local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Strings = require(ReplicatedStorage.Shared.Strings)
local Growth = require(ReplicatedStorage.Shared.Util.Growth)
local Guard = require(script.Parent.Parent.Lib.Guard)
local Notify = require(script.Parent.Parent.Lib.Notify)
local Signal = require(script.Parent.Parent.Lib.Signal)

local RULES: Growth.Rules = Config :: any

local Group = {}

--- Oyuncunun grup durumu değişti ya da yeniden soruldu (State yeni durum yollar).
Group.changed = Signal.new() :: Signal.Signal<Player>

local members: { [Player]: boolean } = {}
local lastCheck: { [Player]: number } = {} -- os.clock() (yeniden sorma beklemesi)
local busy: { [Player]: boolean } = {}
local pending: { [Player]: boolean } = {} -- bekleme bitince sorulacak (art arda istekler tek sorguya iner)

-- (sorgu başarılı mı, üye mi)
local function query(player: Player, groupId: number): (boolean, boolean)
	local ok, groups = pcall(function(): any
		return GroupService:GetGroupsAsync(player.UserId)
	end)
	if ok and typeof(groups) == "table" then
		for _, group in groups do
			if typeof(group) == "table" and group.Id == groupId then
				return true, true
			end
		end
		return true, false
	end
	local okMember, member = pcall(function(): boolean
		return player:IsInGroupAsync(groupId)
	end)
	if okMember then
		return true, member == true
	end
	warn(`[Group] {player.UserId}: grup sorgusu başarısız: {groups}`)
	return false, false
end

-- Sorar ve kaydeder; announce ise ("Katıl"dan sonra) sonucu oyuncuya bildirir, girişteki sorgu sessizdir. Başarısız
-- sorgu üyeliği değiştirmez.
local function check(player: Player, announce: boolean)
	local groupId = RULES.GROUP_ID
	if not Growth.groupEnabled(RULES) or busy[player] then
		return
	end
	busy[player] = true
	lastCheck[player] = os.clock()
	local ok, member = query(player, groupId)
	busy[player] = nil
	if player.Parent ~= Players then
		return
	end
	if ok then
		members[player] = member
	end
	if announce then
		local texts = Strings.of(player)
		if not ok then
			Notify.send(player, texts.GroupCheckFailed, "error")
		elseif member then
			local percent = math.floor(RULES.GROUP_BONUS * 100 + 0.5)
			Notify.send(player, Strings.fill(texts.GroupBonusOn, { p = percent }), "success")
		else
			Notify.send(player, texts.GroupNotMember, "info")
		end
	end
	Group.changed.fire(player)
end

--- Oyuncu grupta mı (grup kapalıysa hep false)?
function Group.member(player: Player): boolean
	return Growth.groupEnabled(RULES) and members[player] == true
end

--- Sefer gelirinin grup çarpanı (üye: 1 + GROUP_BONUS, değilse 1).
function Group.multiplier(player: Player): number
	return Growth.groupMultiplier(RULES, Group.member(player))
end

--- Durumdaki grup bilgisi.
function Group.info(player: Player): { id: number, member: boolean, bonus: number }
	local enabled = Growth.groupEnabled(RULES)
	return {
		id = if enabled then RULES.GROUP_ID else 0,
		member = Group.member(player),
		bonus = if enabled then RULES.GROUP_BONUS else 0,
	}
end

local function onCheckGroup(player: Player)
	if not Growth.groupEnabled(RULES) or pending[player] then
		return
	end
	local last = lastCheck[player]
	local remaining = if last then Config.GROUP_RECHECK_SECONDS - (os.clock() - last) else 0
	if busy[player] or remaining > 0 then
		-- bekleme sürüyor (ör. "Katıl"a ikinci kez basıldı): bitince bir kez sor
		pending[player] = true
		task.delay(math.max(remaining, 1), function()
			pending[player] = nil
			if player.Parent == Players then
				onCheckGroup(player)
			end
		end)
		return
	end
	check(player, true)
end

function Group.init()
	Guard.listen("CheckGroup", 0.2, 2, function(player: Player)
		task.spawn(onCheckGroup, player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		members[player] = nil
		lastCheck[player] = nil
		busy[player] = nil
		pending[player] = nil
	end)
end

function Group.start()
	Players.PlayerAdded:Connect(function(player: Player)
		check(player, false)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(check, player, false)
	end
end

return Group
