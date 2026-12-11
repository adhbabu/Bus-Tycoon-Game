--!strict
-- Hedefler paneli: üstte günlük ödül kartı (yedi günlük seri şeridi ve "Ödülü al"), altında Config.GOALS satırları.
-- Her satırda hedefin adı, ilerleme çubuğu, "değer/hedef" ve düğme: tamamlandıysa "Al · +ödül" (koyu), sürüyorsa
-- soluk "+ödül", alındıysa yeşil "Alındı ✓". Ödülü bekleyenler en üstte, alınanlar en altta durur (Goals.sorted).
-- İlerlemeyi ve tamamlanmayı sunucu hesaplar (PlayerState.goals); istemci yalnız ister (ClaimGoal, ClaimDaily).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local DailyReward = require(Shared:WaitForChild("Util"):WaitForChild("DailyReward"))
local Format = require(Shared:WaitForChild("Util"):WaitForChild("Format"))
local Goals = require(Shared:WaitForChild("Util"):WaitForChild("Goals"))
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
local FIRST_ROW = 10 -- satırların LayoutOrder başlangıcı (üstte kart ve bölüm yazısı)

local rows: { [string]: Row } = {}
local daily: DailyCard? = nil
local section: TextLabel? = nil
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

local function build(content: Frame)
	local scroll = Components.scroll(8)
	daily = makeDaily(scroll)

	local label = Components.label("", Theme.Fonts.bold, 14, Theme.Colors.textSoft)
	label.Name = "Bolum"
	label.Size = UDim2.new(1, -16, 0, 26)
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	label.LayoutOrder = 2
	label.Parent = scroll
	section = label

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
	local fill = row.bar.instance:FindFirstChild("Fill")
	if fill and fill:IsA("Frame") then
		local shape = fill :: Frame
		shape.BackgroundColor3 = if info.status == "active" then Theme.Colors.info else Theme.Colors.money
	end
end

local function refresh(state: Types.PlayerState?)
	if not state then
		return
	end
	refreshDaily(state.daily)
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
