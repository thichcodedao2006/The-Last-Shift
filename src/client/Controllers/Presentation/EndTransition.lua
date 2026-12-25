--!strict
-- Controllers/Presentation/EndTransition (cụm K7 Trình bày) · màn thắng/thua và tổng kết đêm (Nam 16/12, Trường 20/12)
-- NightState.Phase sang "Ended" thì mờ dần vào khung đen của màn loading (PlayerGui.LoadingScreen do
-- ReplicatedFirst/LoadingScreen dựng) rồi hiện:
--   - Tiêu đề theo NightState.Result ("Won" / "Lost") và một dòng theo NightState.ResultReason
--     (BossWin, BossLost, SafeHome, NotHome, Escaped, NoneAtGate, AllDead, Empty).
--   - Bảng tổng kết (GDD 9.3) đọc từ NightState.Summary (JSON, Services/Night/NightSummary ghi): cả nhóm, cúp điện,
--     điểm danh, từng người, lương (Player.LastPay do PayrollService ghi), dòng "ca sau" và mã ván để chụp màn hình.
-- Thanh loading ẩn. Server chờ NightProgress RESULT_SECONDS giây rồi mới đưa về lobby.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local EndTransition = {}

local LOOK = {
	DelaySeconds = 1.5, -- chờ chút sau khi hết đêm rồi mới tối màn
	FadeSeconds = 1.2,
	TitleSize = 48,
	SubSize = 22,
	TextSize = 18,
	HeadSize = 16,
	RowHeight = 26,
	Width = 900,
	TitleColor = Color3.fromRGB(235, 225, 200),
	TextColor = Color3.fromRGB(215, 208, 190),
	DimColor = Color3.fromRGB(150, 145, 132),
	WonColor = Color3.fromRGB(150, 220, 150),
	LostColor = Color3.fromRGB(230, 120, 110),
	TitleFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	Won = "SHIFT SURVIVED",
	Lost = "SHIFT FAILED",
}

-- Một dòng dưới tiêu đề theo ResultReason; lý do không có ở đây thì bỏ trống
local REASON_TEXT: { [string]: string } = {
	BossWin = "Squad 9 is dismissed. Bonus pay earned.",
	BossLost = "By morning, no one was left in the trench.",
	SafeHome = "Everyone made it to a safe house.",
	NotHome = "Nobody reached a safe house before dawn.",
	Escaped = "You made it out at dawn.",
	NoneAtGate = "Nobody was at the gate at dawn.",
	AllDead = "Everyone lost their mind.",
	Empty = "Everyone left the shift.",
}

-- Dòng "ca sau" theo đêm và kết quả
local function nextShiftText(night: number, won: boolean): string
	if not won then
		return `Next: try Night {night} again`
	elseif night >= 2 then
		return "That was the last shift. Thanks for playing!"
	end
	return `Next shift: Night {night + 1} is now open`
end

local shownOnce = false

local function hhmm(minute: number): string
	return string.format("%02d:%02d", minute // 60, math.floor(minute % 60))
end

local function mmss(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function yesNo(value: any): string
	return if value then "yes" else "no"
end

local function newLabel(name: string, text: string, size: number, color: Color3, height: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.FontFace = LOOK.TitleFont
	label.TextSize = size
	label.TextColor3 = color
	label.Text = text
	label.TextWrapped = true
	label.Size = UDim2.new(1, 0, 0, height)
	label.TextTransparency = 1
	return label
end

-- Hàng bảng: các cột chia theo tỉ lệ widths
local function newRow(order: number, cells: { string }, widths: { number }, color: Color3, size: number): Frame
	local row = Instance.new("Frame")
	row.Name = `Row{order}`
	row.LayoutOrder = order
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, LOOK.RowHeight)
	local x = 0
	for i, text in cells do
		local cell = newLabel(`C{i}`, text, size, color, LOOK.RowHeight)
		cell.TextWrapped = false
		cell.TextTruncate = Enum.TextTruncate.AtEnd
		cell.TextXAlignment = if i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		cell.Position = UDim2.fromScale(x, 0)
		cell.Size = UDim2.fromScale(widths[i], 1)
		cell.Parent = row
		x += widths[i]
	end
	return row
end

local function decode(raw: any): { [string]: any }?
	if type(raw) ~= "string" then
		return nil
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok and type(data) == "table" then data else nil
end

local function teamLines(s: { [string]: any }): { string }
	local lines: { string } = {}
	table.insert(
		lines,
		`Ended at {hhmm(s.clock or 0)} · played {mmss(s.seconds or 0)} · {s.players or 0} player{if s.players == 1 then "" else "s"}`
	)
	local lock = if s.locked then `yes ({mmss(s.lockSeconds or 0)})` else "no"
	table.insert(lines, `Tasks {s.tasksDone or 0}/{s.tasksTotal or 0} · 5:00 lock: {lock} · alarm: {yesNo(s.alarm)}`)
	local power = s.power
	if type(power) == "table" then
		local how = if power.fixSeconds then `fixed after {mmss(power.fixSeconds)}`
			elseif power.dead then "never fixed, dark until dawn"
			else "not fixed"
		table.insert(lines, `Power cut at {hhmm(power.minute or 0)} · station {power.station or "?"} · {how}`)
	end
	local roll = s.rollCall
	if type(roll) == "table" then
		local missed = roll.missed or 0
		table.insert(lines, if missed == 0 then "Roll call: everyone made it" else `Roll call: {missed} missed`)
	end
	return lines
end

-- Lương từng người: Attribute LastPay do PayrollService ghi (có thể tới sau Summary)
local function payOf(userId: number): string
	local p = Players:GetPlayerByUserId(userId)
	local pay = p and p:GetAttribute("LastPay")
	return if type(pay) == "number" then `+{pay}` else "-"
end

-- Dòng lương ngắn của mình: "Pay: 7 tasks x $40 = $280 + $100 bonus = $380" (PayrollService ghi LastPay*)
local function payBreakdown(): string?
	local me = Players.LocalPlayer
	local total = me:GetAttribute("LastPay")
	if type(total) ~= "number" then
		return nil
	end
	local count = tonumber(me:GetAttribute("LastPayTaskCount")) or 0
	local taskPay = tonumber(me:GetAttribute("LastPayTasks")) or 0
	local bonus = tonumber(me:GetAttribute("LastPayBonus")) or 0
	local per = if count > 0 then math.floor(taskPay / count + 0.5) else 0
	local text = `Pay: {count} tasks x ${per} = ${taskPay}`
	if bonus > 0 then
		text ..= ` + ${bonus} bonus`
	end
	return `{text} = ${total}`
end

local function buildSummary(frame: Instance, s: { [string]: any }, top: number): { TextLabel }
	local old = frame:FindFirstChild("Summary")
	if old then
		old:Destroy()
	end
	local labels: { TextLabel } = {}
	local box = Instance.new("Frame")
	box.Name = "Summary"
	box.AnchorPoint = Vector2.new(0.5, 0)
	box.Position = UDim2.new(0.5, 0, 0, top)
	box.Size = UDim2.new(0, LOOK.Width, 1, -top - 20)
	box.BackgroundTransparency = 1
	-- Màn hẹp (điện thoại): thu nhỏ cả bảng cho vừa bề ngang
	local scale = Instance.new("UIScale")
	local width = if frame:IsA("GuiObject") then frame.AbsoluteSize.X else LOOK.Width
	scale.Scale = math.clamp((width - 40) / LOOK.Width, 0.5, 1)
	scale.Parent = box
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = box

	local order = 0
	local function line(text: string, color: Color3, size: number)
		order += 1
		local label = newLabel(`Line{order}`, text, size, color, LOOK.RowHeight)
		label.LayoutOrder = order
		label.Parent = box
		table.insert(labels, label)
	end
	local function gap()
		order += 1
		local spacer = Instance.new("Frame")
		spacer.Name = `Gap{order}`
		spacer.LayoutOrder = order
		spacer.BackgroundTransparency = 1
		spacer.Size = UDim2.new(1, 0, 0, 10)
		spacer.Parent = box
	end

	for _, text in teamLines(s) do
		line(text, LOOK.TextColor, LOOK.TextSize)
	end
	gap()

	local widths = { 0.24, 0.12, 0.09, 0.09, 0.09, 0.09, 0.09, 0.09, 0.1 }
	local head = { "Player", "Role", "Tasks", "Helped", "Chased", "Caught", "Revived", "Sanity", "Pay" }
	order += 1
	local headRow = newRow(order, head, widths, LOOK.DimColor, LOOK.HeadSize)
	headRow.Parent = box
	for _, cell in headRow:GetChildren() do
		if cell:IsA("TextLabel") then
			table.insert(labels, cell)
		end
	end
	local list = s.list
	if type(list) == "table" then
		for _, entry in list do
			if type(entry) ~= "table" then
				continue
			end
			local name = tostring(entry.name or "?")
			if entry.missedRollCall then
				name ..= " *"
			end
			local cells = {
				name,
				tostring(entry.role or ""),
				tostring(entry.tasks or 0),
				tostring(entry.helped or 0),
				tostring(entry.chased or 0),
				tostring(entry.caught or 0),
				tostring(entry.revives or 0),
				if entry.sanity ~= nil then tostring(entry.sanity) else "-",
				payOf(tonumber(entry.userId) or 0),
			}
			order += 1
			local color = if entry.survived or s.won then LOOK.TextColor else LOOK.DimColor
			local row = newRow(order, cells, widths, color, LOOK.TextSize)
			row.Parent = box
			for _, cell in row:GetChildren() do
				if cell:IsA("TextLabel") then
					table.insert(labels, cell)
				end
			end
		end
	end
	if s.rollCall then
		line("* missed the roll call", LOOK.DimColor, LOOK.HeadSize)
	end
	gap()
	local payText = payBreakdown()
	if payText then
		line(payText, LOOK.WonColor, LOOK.SubSize)
		gap()
	end
	line(nextShiftText(tonumber(s.night) or 1, s.won == true), LOOK.TitleColor, LOOK.SubSize)
	local server = if type(s.server) == "string" and s.server ~= "" then ` · server {s.server}` else ""
	line(`Shift {s.night or "?"} · {s.date or ""}{server}`, LOOK.DimColor, LOOK.HeadSize)

	box.Parent = frame
	return labels
end

local function fadeIn(labels: { TextLabel })
	local info = TweenInfo.new(LOOK.FadeSeconds)
	for _, label in labels do
		TweenService:Create(label, info, { TextTransparency = 0 }):Play()
	end
end

local function show(nightState: Instance)
	if shownOnce then
		return
	end
	shownOnce = true
	task.wait(LOOK.DelaySeconds)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:WaitForChild("LoadingScreen", 10)
	if gui == nil or not gui:IsA("ScreenGui") then
		warn("[EndTransition] Không thấy PlayerGui.LoadingScreen (ReplicatedFirst/LoadingScreen)")
		return
	end
	local frame = gui:FindFirstChild("Frame")
	if frame == nil or not frame:IsA("ImageLabel") then
		return
	end
	local bar = frame:FindFirstChild("Bar")
	if bar and bar:IsA("GuiObject") then
		bar.Visible = false
	end
	local status = frame:FindFirstChild("Status")
	if status and status:IsA("GuiObject") then
		status.Visible = false
	end

	local won = nightState:GetAttribute("Result") == "Won"
	local reason = nightState:GetAttribute("ResultReason")
	local title = frame:FindFirstChild("Result")
	if title then
		title:Destroy()
	end
	local resultLabel = newLabel("Result", if won then LOOK.Won else LOOK.Lost, LOOK.TitleSize, LOOK.TitleColor, LOOK.TitleSize + 10)
	resultLabel.AnchorPoint = Vector2.new(0.5, 0)
	resultLabel.Position = UDim2.new(0.5, 0, 0, 60)
	resultLabel.Size = UDim2.new(1, -40, 0, LOOK.TitleSize + 10)
	resultLabel.Parent = frame

	local subLabel = newLabel(
		"ResultReason",
		if type(reason) == "string" then REASON_TEXT[reason] or "" else "",
		LOOK.SubSize,
		if won then LOOK.WonColor else LOOK.LostColor,
		LOOK.SubSize + 10
	)
	subLabel.AnchorPoint = Vector2.new(0.5, 0)
	subLabel.Position = UDim2.new(0.5, 0, 0, 60 + LOOK.TitleSize + 14)
	subLabel.Size = UDim2.new(1, -40, 0, LOOK.SubSize + 10)
	subLabel.Parent = frame

	frame.BackgroundTransparency = 1
	frame.ImageTransparency = 1
	gui.Enabled = true
	local info = TweenInfo.new(LOOK.FadeSeconds)
	TweenService:Create(frame, info, { BackgroundTransparency = 0, ImageTransparency = 0 }):Play()
	fadeIn({ resultLabel, subLabel })

	-- Bảng tổng kết: Summary có thể tới sau Phase một chút
	local top = 60 + LOOK.TitleSize + LOOK.SubSize + 50
	local rendered = false
	local function render()
		local data = decode(nightState:GetAttribute("Summary"))
		if data == nil then
			return
		end
		local labels = buildSummary(frame, data, top)
		if rendered then
			for _, label in labels do
				label.TextTransparency = 0 -- vẽ lại (lương tới sau): hiện ngay, không mờ dần lại
			end
		else
			rendered = true
			fadeIn(labels)
		end
	end
	nightState:GetAttributeChangedSignal("Summary"):Connect(render)
	render()
	-- Lương ghi sau Summary: vẽ lại khi LastPay của ai đó đổi
	for _, p in Players:GetPlayers() do
		p:GetAttributeChangedSignal("LastPay"):Connect(render)
	end
end

function EndTransition.Start()
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	local function check()
		if nightState:GetAttribute("Phase") == "Ended" then
			task.spawn(show, nightState)
		end
	end
	nightState:GetAttributeChangedSignal("Phase"):Connect(check)
	check()
end

return EndTransition
