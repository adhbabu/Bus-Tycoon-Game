--!strict
-- Hedefler paneli: üstte günlük ödül kartı (yedi günlük seri şeridi ve "Ödülü al"), altında günlük görevler (bölüm
-- yazısı, varsa "dünden kalan" satırı, bugünün üç görevi ve bonus satırı), "Bu hafta" kartı (haftalık sıralamanın
-- ilk 10'u ve oyuncunun sırası), en altta Config.GOALS satırları (bölüm yazısının yanındaki düğmeyle gizlenebilir;
-- telefonda panel kısalır). Her satırda adı, ilerleme çubuğu, "değer/hedef" ve düğme: tamamlandıysa "Al · +ödül"
-- (koyu), sürüyorsa soluk "+ödül", alındıysa yeşil "Alındı ✓". Ödülü bekleyen hedefler en üstte, alınanlar en altta
-- durur (Goals.sorted). İlerlemeyi ve tamamlanmayı sunucu hesaplar (PlayerState.goals/quests/weekly); istemci yalnız
-- ister (ClaimGoal, ClaimDaily, ClaimQuest).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local DailyReward = require(Shared:WaitForChild("Util"):WaitForChild("DailyReward"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Goals = require(Shared:WaitForChild("Util"):WaitForChild("Goals"))
local Quests = require(Shared:WaitForChild("Util"):WaitForChild("Quests"))
local Types = require(Shared:WaitForChild("Types"))

local Components = require(script.Parent.Components)
local Rewards = require(script.Parent.Rewards)
local Router = require(script.Parent.Router)
local Text = require(script.Parent.Text)
local Theme = require(script.Parent.Theme)

local Store = require(script.Parent.Parent.Controllers.Store)

type Row = {
	goal: Config.Goal,
	frame: Frame,
	count: TextLabel,
	bar: Components.Progress,
	button: Components.Button,
	status: Types.GoalStatus,
}

-- Günlük görev satırı (görev, bonus ya da dünden kalan); hedef satırıyla aynı görünüm
type QuestRow = {
	frame: Frame,
	name: TextLabel,
	count: TextLabel,
	bar: Components.Progress,
	button: Components.Button,
	id: string, -- ClaimQuest'e giden kimlik ("" = satır boş)
	status: Types.QuestStatus,
}

type WeeklyLine = {
	frame: Frame,
	rank: TextLabel,
	name: TextLabel,
	amount: TextLabel,
}

type WeeklyCard = {
	frame: Frame,
	ends: TextLabel,
	lines: { WeeklyLine },
	empty: TextLabel,
	mine: TextLabel,
	note: TextLabel,
}

type DailyCard = {
	frame: Frame,
	streak: TextLabel,
	strip: Rewards.Strip,
	button: Components.Button,
}

local PAD = 12
local ROW_HEIGHT = 64
local BUTTON_WIDTH = 112
local BUTTON_HEIGHT = 44 -- dokunmaya rahat
local COUNT_WIDTH = 84
local STRIP_HEIGHT = 54
local TITLE_HEIGHT = 24
local DAILY_HEIGHT = PAD + TITLE_HEIGHT + 8 + STRIP_HEIGHT + 10 + BUTTON_HEIGHT + PAD
local SECTION_HEIGHT = 26
local TOGGLE_WIDTH = 96
local WEEK_LINE = 24 -- "Bu hafta" kartındaki bir sıra
local WEEK_EMPTY = 36
local WEEK_MINE = 20
local WEEK_NOTE = 18
-- LayoutOrder: 1 günlük kart, 2 görev bölümü, 3 dünden kalan, 4-6 görevler, 7 bonus, 8 "Bu hafta", 9 hedef bölümü
local QUESTS_ORDER = 2
local OWED_ORDER = 3
local QUEST_ORDER = 3 -- + görev sırası (1..3)
local BONUS_ORDER = 7
local WEEKLY_ORDER = 8
local GOALS_ORDER = 9
local FIRST_ROW = 10 -- hedef satırlarının LayoutOrder başlangıcı

local rows: { [string]: Row } = {}
local daily: DailyCard? = nil
local section: TextLabel? = nil
local questSection: TextLabel? = nil
local questRows: { QuestRow } = {}
local bonusRow: QuestRow? = nil
local owedRow: QuestRow? = nil
local weekly: WeeklyCard? = nil
local toggle: Components.Button? = nil
local collapsed = false -- hedef satırları gizli mi (oturum boyunca)
local claimable = false -- günlük ödül şu an alınabilir mi (düğme çift isteği göndermesin)

local function onClaimGoal(id: string)
	local row = rows[id]
	if row and row.status == "done" then
		Store.send("ClaimGoal", id)
	end
end

local function onClaimDaily()
	if claimable then
		Store.send("ClaimDaily")
	end
end

local function onClaimQuest(row: QuestRow)
	if row.id ~= "" and row.status == "done" then
		Store.send("ClaimQuest", row.id)
	end
end

local function sectionLabel(name: string, order: number, parent: Instance): TextLabel
	local label = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	label.Name = name
	label.Size = UDim2.new(1, -16, 0, SECTION_HEIGHT)
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	label.LayoutOrder = order
	label.Parent = parent
	return label
end

local function makeDaily(parent: ScrollingFrame): DailyCard
	local frame = Components.card("GunlukKart", Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, DAILY_HEIGHT)
	frame.LayoutOrder = 1

	local title = Components.label(Text.Daily.title, Theme.Fonts.title, 18, Theme.Colors.text)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD, PAD)
	title.Size = UDim2.new(0.6, -PAD, 0, TITLE_HEIGHT)
	title.Parent = frame

	local streak = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	streak.Name = "SeriYazi"
	streak.TextXAlignment = Enum.TextXAlignment.Right
	streak.AnchorPoint = Vector2.new(1, 0)
	streak.Position = UDim2.new(1, -PAD, 0, PAD)
	streak.Size = UDim2.new(0.4, -PAD, 0, TITLE_HEIGHT)
	streak.Parent = frame

	local strip = Rewards.strip(STRIP_HEIGHT)
	strip.frame.Position = UDim2.fromOffset(PAD, PAD + TITLE_HEIGHT + 8)
	strip.frame.Size = UDim2.new(1, -PAD * 2, 0, STRIP_HEIGHT)
	strip.frame.Parent = frame

	local button = Components.button(Text.Daily.title, "primary", onClaimDaily)
	button.instance.Name = "Al"
	button.instance.AnchorPoint = Vector2.new(0.5, 1)
	button.instance.Position = UDim2.new(0.5, 0, 1, -PAD)
	button.instance.Size = UDim2.new(1, -PAD * 2, 0, BUTTON_HEIGHT)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(360, BUTTON_HEIGHT) -- geniş ekranda düğme uzamasın
	limit.Parent = button.instance
	button.instance.Parent = frame

	frame.Parent = parent
	return { frame = frame, streak = streak, strip = strip, button = button }
end

local function makeRow(goal: Config.Goal, parent: ScrollingFrame): Row
	local frame = Components.card(`Hedef_{goal.id}`, Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)

	local name = Components.scaledLabel(Text.Goals.names[goal.id] or goal.id, Theme.Fonts.title, 11, 16)
	name.Name = "Ad"
	name.Position = UDim2.fromOffset(PAD, 10)
	name.Size = UDim2.new(1, -(PAD * 3 + BUTTON_WIDTH), 0, 22)
	name.Parent = frame

	local bar = Components.progress(Theme.Colors.info)
	bar.instance.Position = UDim2.fromOffset(PAD, 42)
	bar.instance.Size = UDim2.new(1, -(PAD * 3 + BUTTON_WIDTH + COUNT_WIDTH + 8), 0, 8)
	bar.instance.Parent = frame

	local count = Components.scaledLabel("", Theme.Fonts.bold, 9, 13)
	count.Name = "Sayi"
	count.TextColor3 = Theme.Colors.textSoft
	count.TextXAlignment = Enum.TextXAlignment.Right
	count.AnchorPoint = Vector2.new(1, 0.5)
	count.Position = UDim2.new(1, -(PAD * 2 + BUTTON_WIDTH), 0, 46)
	count.Size = UDim2.fromOffset(COUNT_WIDTH, 18)
	count.Parent = frame

	local button = Components.button("", "primary", function()
		onClaimGoal(goal.id)
	end)
	button.instance.Name = "Al"
	button.instance.AnchorPoint = Vector2.new(1, 0.5)
	button.instance.Position = UDim2.new(1, -PAD, 0.5, 0)
	button.instance.Size = UDim2.fromOffset(BUTTON_WIDTH, BUTTON_HEIGHT)
	button.instance.Parent = frame

	frame.Parent = parent
	local status: Types.GoalStatus = "active"
	return { goal = goal, frame = frame, count = count, bar = bar, button = button, status = status }
end

-- Günlük görev satırı: hedef satırıyla aynı ölçüler (ad, çubuk, sayı, "Al" düğmesi)
local function makeQuestRow(name: string, order: number, parent: ScrollingFrame): QuestRow
	local frame = Components.card(name, Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
	frame.LayoutOrder = order

	local title = Components.scaledLabel("", Theme.Fonts.title, 11, 16)
	title.Name = "Ad"
	title.Position = UDim2.fromOffset(PAD, 10)
	title.Size = UDim2.new(1, -(PAD * 3 + BUTTON_WIDTH), 0, 22)
	title.Parent = frame

	local bar = Components.progress(Theme.Colors.info)
	bar.instance.Position = UDim2.fromOffset(PAD, 42)
	bar.instance.Size = UDim2.new(1, -(PAD * 3 + BUTTON_WIDTH + COUNT_WIDTH + 8), 0, 8)
	bar.instance.Parent = frame

	local count = Components.scaledLabel("", Theme.Fonts.bold, 9, 13)
	count.Name = "Sayi"
	count.TextColor3 = Theme.Colors.textSoft
	count.TextXAlignment = Enum.TextXAlignment.Right
	count.AnchorPoint = Vector2.new(1, 0.5)
	count.Position = UDim2.new(1, -(PAD * 2 + BUTTON_WIDTH), 0, 46)
	count.Size = UDim2.fromOffset(COUNT_WIDTH, 18)
	count.Parent = frame

	local status: Types.QuestStatus = "active"
	local row: QuestRow
	local button = Components.button("", "primary", function()
		onClaimQuest(row)
	end)
	button.instance.Name = "Al"
	button.instance.AnchorPoint = Vector2.new(1, 0.5)
	button.instance.Position = UDim2.new(1, -PAD, 0.5, 0)
	button.instance.Size = UDim2.fromOffset(BUTTON_WIDTH, BUTTON_HEIGHT)
	button.instance.Parent = frame

	frame.Parent = parent
	row = { frame = frame, name = title, count = count, bar = bar, button = button, id = "", status = status }
	return row
end

local function makeWeekly(parent: ScrollingFrame): WeeklyCard
	local frame = Components.card("Haftalik", Theme.Colors.paper)
	frame.Size = UDim2.new(1, -8, 0, PAD * 2 + TITLE_HEIGHT)
	frame.LayoutOrder = WEEKLY_ORDER

	local title = Components.label(Text.Weekly.title, Theme.Fonts.title, 18, Theme.Colors.text)
	title.Name = "Baslik"
	title.Position = UDim2.fromOffset(PAD, PAD)
	title.Size = UDim2.new(0.5, -PAD, 0, TITLE_HEIGHT)
	title.Parent = frame

	local ends = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	ends.Name = "Bitis"
	ends.TextXAlignment = Enum.TextXAlignment.Right
	ends.AnchorPoint = Vector2.new(1, 0)
	ends.Position = UDim2.new(1, -PAD, 0, PAD)
	ends.Size = UDim2.new(0.5, -PAD, 0, TITLE_HEIGHT)
	ends.Parent = frame

	local lines: { WeeklyLine } = {}
	for index = 1, Config.WEEKLY.TOP do
		local line = Instance.new("Frame")
		line.Name = `Sira{index}`
		line.BackgroundTransparency = 1
		line.BorderSizePixel = 0
		line.Size = UDim2.new(1, -PAD * 2, 0, WEEK_LINE)
		line.Visible = false
		line.Parent = frame

		local rank = Components.label(`{index}.`, Theme.Fonts.bold, 14, Theme.Colors.textSoft)
		rank.Name = "No"
		rank.Size = UDim2.new(0, 28, 1, 0)
		rank.Parent = line

		local name = Components.label("", Theme.Fonts.body, 14, Theme.Colors.text)
		name.Name = "Ad"
		name.Position = UDim2.fromOffset(30, 0)
		name.Size = UDim2.new(1, -(30 + 96), 1, 0)
		name.Parent = line

		local amount = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.text)
		amount.Name = "Tutar"
		amount.TextXAlignment = Enum.TextXAlignment.Right
		amount.AnchorPoint = Vector2.new(1, 0)
		amount.Position = UDim2.fromScale(1, 0)
		amount.Size = UDim2.new(0, 94, 1, 0)
		amount.Parent = line

		table.insert(lines, { frame = line, rank = rank, name = name, amount = amount })
	end

	local empty = Components.label(Text.Weekly.empty, Theme.Fonts.body, 14, Theme.Colors.textSoft)
	empty.Name = "Bos"
	empty.TextWrapped = true
	empty.TextTruncate = Enum.TextTruncate.None
	empty.Size = UDim2.new(1, -PAD * 2, 0, WEEK_EMPTY)
	empty.Parent = frame

	local mine = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.text)
	mine.Name = "Benim"
	mine.Size = UDim2.new(1, -PAD * 2, 0, WEEK_MINE)
	mine.Parent = frame

	local note = Components.label(Text.Weekly.note, Theme.Fonts.body, 12, Theme.Colors.textSoft)
	note.Name = "Not"
	note.Size = UDim2.new(1, -PAD * 2, 0, WEEK_NOTE)
	note.Parent = frame

	frame.Parent = parent
	return { frame = frame, ends = ends, lines = lines, empty = empty, mine = mine, note = note }
end

local function applyCollapsed()
	for _, row in rows do
		row.frame.Visible = not collapsed
	end
	local button = toggle
	if button then
		button.setText(if collapsed then Text.Goals.show else Text.Goals.hide)
	end
end

local function build(content: Frame)
	local scroll = Components.scroll(8)
	daily = makeDaily(scroll)

	questSection = sectionLabel("Gorevler", QUESTS_ORDER, scroll)
	owedRow = makeQuestRow("GorevBorc", OWED_ORDER, scroll)
	for index = 1, Quests.COUNT do
		table.insert(questRows, makeQuestRow(`Gorev_{index}`, QUEST_ORDER + index, scroll))
	end
	bonusRow = makeQuestRow("GorevBonus", BONUS_ORDER, scroll)
	weekly = makeWeekly(scroll)

	-- hedef bölümü: solda "Tamamlanan" yazısı, sağda gizle/göster düğmesi (44 px)
	local header = Instance.new("Frame")
	header.Name = "HedefBaslik"
	header.BackgroundTransparency = 1
	header.BorderSizePixel = 0
	header.Size = UDim2.new(1, -8, 0, BUTTON_HEIGHT)
	header.LayoutOrder = GOALS_ORDER
	header.Parent = scroll
	local label = sectionLabel("Bolum", 0, header)
	label.Position = UDim2.fromOffset(8, 0)
	label.Size = UDim2.new(1, -(TOGGLE_WIDTH + 16), 1, -6)
	section = label
	local button = Components.button(Text.Goals.hide, "secondary", function()
		collapsed = not collapsed
		applyCollapsed()
	end)
	button.instance.Name = "Ac"
	button.instance.AnchorPoint = Vector2.new(1, 0)
	button.instance.Position = UDim2.fromScale(1, 0)
	button.instance.Size = UDim2.fromOffset(TOGGLE_WIDTH, BUTTON_HEIGHT)
	button.instance.Parent = header
	toggle = button

	for index, goal in Config.GOALS do
		local row = makeRow(goal, scroll)
		row.frame.LayoutOrder = FIRST_ROW + index
		rows[goal.id] = row
	end
	scroll.Parent = content
end

local function refreshDaily(info: Types.DailyInfo)
	local card = daily
	if not card then
		return
	end
	claimable = info.claimable
	-- seri: art arda alınan gün sayısı (bugün alınabiliyorsa dünkü seri)
	local streak = if info.claimable then info.day - 1 else info.day
	card.streak.Text = Text.fill(Text.Daily.streak, { day = streak })
	card.strip.set(info)
	if info.claimable then
		local amount = Format.money(info.amounts[info.day] or 0)
		card.button.setText(Text.fill(Text.Daily.claim, { amount = amount }))
		card.button.setStyle("primary")
		card.button.setEnabled(true)
	else
		card.button.setText(Text.fill(Text.Daily.claimed, { n = info.day % DailyReward.CYCLE + 1 }))
		card.button.setEnabled(false)
	end
end

local function paintFill(bar: Components.Progress, active: boolean)
	local fill = bar.instance:FindFirstChild("Fill")
	if fill and fill:IsA("Frame") then
		local shape = fill :: Frame
		shape.BackgroundColor3 = if active then Theme.Colors.info else Theme.Colors.money
	end
end

-- Görev düğmesi: tamamlandıysa "Al · +ödül", alındıysa yeşil "Alındı ✓", sürüyorsa soluk "+ödül"
local function paintQuestButton(row: QuestRow, status: Types.QuestStatus, reward: number)
	row.status = status
	local amount = Format.compact(reward)
	if status == "done" then
		row.button.setText(Text.fill(Text.Quests.claim, { amount = amount }))
		row.button.setStyle("primary")
		row.button.setEnabled(true)
	elseif status == "claimed" then
		row.button.setText(Text.Quests.claimed)
		row.button.setStyle("success")
		row.button.setEnabled(true)
	else
		row.button.setText(Text.fill(Text.Quests.reward, { amount = amount }))
		row.button.setEnabled(false)
	end
end

-- "5 sa 12 dk" (en az 1 dk)
local function hoursLeft(seconds: number): string
	local minutes = math.max(math.ceil(seconds / 60), 1)
	return Text.fill(Text.Quests.hours, { h = minutes // 60, m = minutes % 60 })
end

local function refreshQuests(info: Types.QuestsInfo)
	local label = questSection
	if label then
		local untilMidnight = (info.day + 1) * 86400 - os.time()
		label.Text = if info.day > 0
			then `{Text.Quests.title} · {Text.fill(Text.Quests.renews, { time = hoursLeft(untilMidnight) })}`
			else `{Text.Quests.title} · {Text.Quests.loading}`
	end
	local owed = owedRow
	if owed then
		owed.frame.Visible = info.owed > 0
		owed.id = Quests.OWED_ID
		owed.name.Text = Text.Quests.owed
		owed.count.Text = ""
		owed.bar.instance.Visible = false
		local owedStatus: Types.QuestStatus = if info.owed > 0 then "done" else "claimed"
		paintQuestButton(owed, owedStatus, info.owed)
	end
	local finished = 0
	for index, row in questRows do
		local quest = info.list[index]
		row.frame.Visible = quest ~= nil
		if quest then
			row.id = quest.id
			row.name.Text = Rewards.questName(quest)
			local money = quest.id == "earn"
			local function formatCount(value: number): string
				return if money then Format.compact(value) else Format.short(value)
			end
			row.count.Text = Text.fill(Text.Goals.progress, {
				value = formatCount(math.min(quest.progress, quest.target)),
				target = formatCount(quest.target),
			})
			row.bar.set(quest.progress / math.max(quest.target, 1))
			paintFill(row.bar, quest.status == "active")
			paintQuestButton(row, quest.status, quest.reward)
			if quest.status ~= "active" then
				finished += 1
			end
		else
			row.id = ""
		end
	end
	local bonus = bonusRow
	if bonus then
		local total = #info.list
		bonus.frame.Visible = total > 0
		bonus.id = Quests.BONUS_ID
		bonus.name.Text = Text.Quests.bonus
		bonus.count.Text = Text.fill(Text.Goals.progress, { value = finished, target = total })
		bonus.bar.set(finished / math.max(total, 1))
		paintFill(bonus.bar, info.bonusStatus == "active")
		paintQuestButton(bonus, info.bonusStatus, info.bonus)
	end
end

local function refreshWeekly(info: Types.WeeklyInfo)
	local card = weekly
	if not card then
		return
	end
	local left = math.max(info.endsAt - os.time(), 0)
	local days, hours = left // 86400, (left % 86400) // 3600
	card.ends.Text = Text.fill(Text.Weekly.ends, {
		time = if days > 0 then Text.fill(Text.Weekly.days, { d = days, h = hours }) else hoursLeft(left),
	})
	local y = PAD + TITLE_HEIGHT + 6
	for index, line in card.lines do
		local row = info.top[index]
		line.frame.Visible = row ~= nil
		if row then
			line.frame.Position = UDim2.fromOffset(PAD, y)
			local name = if row.name ~= "" then Text.fill(Text.Company, { name = row.name }) else Text.Weekly.unknown
			line.name.Text = name
			line.amount.Text = Format.compact(row.amount)
			local color = if row.me then Theme.Colors.money else Theme.Colors.text
			line.name.TextColor3 = color
			line.name.Font = if row.me then Theme.Fonts.bold else Theme.Fonts.body
			line.amount.TextColor3 = color
			y += WEEK_LINE
		end
	end
	card.empty.Visible = #info.top == 0
	if #info.top == 0 then
		card.empty.Position = UDim2.fromOffset(PAD, y)
		y += WEEK_EMPTY
	end
	y += 6
	card.mine.Position = UDim2.fromOffset(PAD, y)
	if info.mine <= 0 then
		card.mine.Text = Text.Weekly.none
	else
		local rank = if info.rank > 0 then tostring(info.rank) else Text.Weekly.over
		card.mine.Text = Text.fill(Text.Weekly.mine, { rank = rank, amount = Format.compact(info.mine) })
	end
	y += WEEK_MINE
	card.note.Position = UDim2.fromOffset(PAD, y)
	y += WEEK_NOTE
	card.frame.Size = UDim2.new(1, -8, 0, y + PAD)
end

local function refreshRow(row: Row, info: Types.GoalInfo, order: number)
	local goal = row.goal
	row.status = info.status
	row.frame.LayoutOrder = FIRST_ROW + order
	row.bar.set(info.progress / math.max(goal.target, 1))
	-- kazanç hedefi para sayar ("$12,5 B/$100 B"), ötekiler adet ("72/100")
	local money = goal.stat == "earned"
	local function formatCount(value: number): string
		return if money then Format.compact(value) else Format.short(value)
	end
	row.count.Text = Text.fill(Text.Goals.progress, {
		value = formatCount(math.min(info.progress, goal.target)),
		target = formatCount(goal.target),
	})
	local reward = Format.compact(goal.reward)
	if info.status == "done" then
		row.button.setText(Text.fill(Text.Goals.claim, { amount = reward }))
		row.button.setStyle("primary")
		row.button.setEnabled(true)
	elseif info.status == "claimed" then
		row.button.setText(Text.Goals.claimed)
		row.button.setStyle("success")
		row.button.setEnabled(true) -- yeşil görünsün; onClaimGoal alınmışsa hiçbir şey yapmaz
	else
		row.button.setText(Text.fill(Text.Goals.reward, { amount = reward }))
		row.button.setEnabled(false)
	end
	-- çubuğun dolgusu: süren hedef mavi, tamamlanan yeşil
	paintFill(row.bar, info.status == "active")
end

local function refresh(state: Types.PlayerState?)
	if not state then
		return
	end
	refreshDaily(state.daily)
	refreshQuests(state.quests)
	refreshWeekly(state.weekly)
	local done = 0
	for order, info in Goals.sorted(state.goals) do
		local row = rows[info.id]
		if row then
			refreshRow(row, info, order)
		end
		if info.status ~= "active" then
			done += 1
		end
	end
	local label = section
	if label then
		label.Text = Text.fill(Text.Goals.section, { done = done, total = #state.goals })
	end
end

local function onOpen(_arg: string?) end

local function onClose() end

local panel: Router.Panel = {
	id = "goals",
	title = Text.Goals.title,
	icon = Text.Icons.goals,
	build = build,
	refresh = refresh,
	onOpen = onOpen,
	onClose = onClose,
}

return panel
