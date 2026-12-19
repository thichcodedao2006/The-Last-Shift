--!strict
-- Tools/TranslateTaskText: dịch chữ tiếng Việt ghi trên map sang tiếng Anh (không phải code gameplay).
-- Vì sao: TaskService lấy Attribute ActionText của TaskNode thay cho Text tiếng Anh trong TaskDefs, nên chữ
-- tiếng Việt trên node hiện ra ở sổ giao ca, chữ [E] và mini game canh nhịp. Phong (tên phòng) cũng hiện ở sổ.
-- Làm gì (mọi vật trong Workspace có Attribute ActionText hoặc Phong chứa chữ tiếng Việt):
--   1. Khớp nguyên câu trong PHRASES (so không dấu, không phân biệt hoa thường): "Đóng cửa sổ" → "Close the window".
--   2. Khớp phần đầu câu, phần đuôi dịch theo WORDS: "Đóng cửa sổ 2" → "Close the window 2".
--   3. ActionText không khớp gì: lấy Text tiếng Anh của bước trong TaskDefs (theo MauTask + Step của node).
--   4. Vẫn còn chữ tiếng Việt: để nguyên, in ra để thêm vào PHRASES / WORDS rồi chạy lại.
--   Bản gốc cất ở Attribute <Tên>_VI (vd ActionText_VI) để trả lại được bất cứ lúc nào.
-- Cách dùng (Command Bar trong Studio, chế độ Edit, map đang mở):
--      require(game.ServerScriptService.Tools.TranslateTaskText)()                  -- chạy thử: chỉ in, không sửa
--      require(game.ServerScriptService.Tools.TranslateTaskText)({ apply = true })  -- dịch thật (Ctrl+Z hoàn tác)
--      require(game.ServerScriptService.Tools.TranslateTaskText)({ revert = true }) -- trả lại chữ gốc từ <Tên>_VI
-- Chạy lại bao nhiêu lần cũng được: chữ đã tiếng Anh thì bỏ qua. Nhớ lưu place sau khi dịch.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ATTRIBUTES = { "ActionText", "Phong" }
local BACKUP_SUFFIX = "_VI"

-- Câu đầy đủ (viết có dấu cho dễ đọc; so khớp bỏ dấu). Lấy từ Text cũ của TaskDefs trước khi đổi sang tiếng Anh
local PHRASES: { { string } } = {
	-- Đêm 1
	{ "Rút chìa xe", "Take the car key" },
	{ "Treo chìa lên móc", "Hang the key on its hook" },
	{ "Khoá vòi", "Shut off the tap" },
	{ "Vặn khoá vòi", "Shut off the tap" },
	{ "Đóng cửa sổ", "Close the window" },
	{ "Xoá bảng", "Wipe the board" },
	{ "Lau bảng", "Wipe the board" },
	{ "Tắt đèn pha", "Turn off the floodlights" },
	{ "Tắt đèn", "Turn off the lights" },
	{ "Mở hộp điện", "Open the fuse box" },
	{ "Mở tủ điện", "Open the fuse box" },
	{ "Kéo cầu dao", "Pull the breaker" },
	{ "Bẻ khoá cửa lớp", "Pick the classroom lock" },
	{ "Bẻ khoá cửa chính", "Pick the main door lock" },
	{ "Bẻ khoá cửa", "Pick the door lock" },
	{ "Thay bình chữa cháy", "Replace the extinguisher" },
	{ "Gom hồ sơ", "Collect the records" },
	{ "Lấy hồ sơ", "Collect the records" },
	{ "Xếp hồ sơ", "Shelve the records" },
	{ "Cất hồ sơ", "Shelve the records" },
	{ "Lấy chìa phòng máy", "Take the control room key" },
	{ "Mở phòng máy", "Open the control room" },
	{ "Tắt tủ loa", "Shut down the electrical cabinet" }, -- 19/12: tủ loa đổi thành tủ điện
	{ "Tắt tủ điện", "Shut down the electrical cabinet" },
	{ "Tắt loa", "Shut down the speakers" },
	{ "Thu micro", "Collect the microphones" },
	{ "Đóng và khoá cửa lớp", "Close and lock the classroom" },
	{ "Đóng và khoá cửa", "Close and lock the door" },
	{ "Khoá cửa chính", "Lock the main door" },
	{ "Khoá cửa", "Lock the door" },
	{ "Lấy chìa", "Take the key" },
	-- Đêm 2
	{ "Bật máy phát", "Start the generator" },
	{ "Dò sóng radio", "Tune the radio" },
	{ "Dò sóng", "Tune the radio" },
	{ "Phát lệnh gọi lính gác", "Call the guards" },
	{ "Ghi tin vào sổ trực", "Log it in the duty book" },
	{ "Mở cửa kho", "Pry open the storehouse door" },
	{ "Đếm thùng gian A", "Count crates in hall A" },
	{ "Đếm thùng gian B", "Count crates in hall B" },
	{ "Đếm thùng", "Count the crates" },
	{ "Xếp thùng TĐ9 lên kệ", "Shelve the Platoon 9 crates" },
	{ "Lấy chìa kho 30", "Take the storehouse 30 key" },
	{ "Soát sổ cấp phát", "Check the issue log" },
	{ "Kéo chuông báo động", "Pull the alarm bell" },
	{ "Tắt quạt", "Turn off the fans" },
	{ "Gấp chăn", "Fold the blankets" },
	{ "Bật lại cầu dao tầng 2", "Reset the floor 2 breaker" },
	{ "Đóng phòng TĐ9", "Close the Platoon 9 room" },
	{ "Đóng phòng trung đội 9", "Close the Platoon 9 room" },
	{ "Lau bia", "Wipe the target" },
	{ "Làm sạch bia", "Wipe the target" },
}

-- Từ lẻ cho phần đuôi câu và tên phòng (Phong). Cụm dài đứng trước cụm ngắn
local WORDS: { { string } } = {
	{ "nhà vệ sinh", "Restroom" },
	{ "hành lang", "Corridor" },
	{ "phòng máy", "Control room" },
	{ "cửa sổ", "Window" },
	{ "trung đội", "Platoon" },
	{ "tiểu đội", "Squad" },
	{ "cầu thang", "Stairs" },
	{ "sân khấu", "Stage" },
	{ "phòng", "Room" },
	{ "tầng", "Floor" },
	{ "lầu", "Floor" },
	{ "gian", "Hall" },
	{ "kho", "Storeroom" },
	{ "lớp", "Classroom" },
	{ "cửa", "Door" },
	{ "TĐ", "Platoon " },
	{ "và", "and" },
	{ "số", "No." },
}

type Options = { apply: boolean?, revert: boolean? }
type Change = { inst: Instance, attr: string, old: string, new: string, how: string }

-- Bỏ dấu tiếng Việt, chữ thường, gộp khoảng trắng: dùng để so khớp
local FOLD: { [string]: string } = {}
for base, chars in {
	a = "àáảãạăằắẳẵặâầấẩẫậÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ",
	e = "èéẻẽẹêềếểễệÈÉẺẼẸÊỀẾỂỄỆ",
	i = "ìíỉĩịÌÍỈĨỊ",
	o = "òóỏõọôồốổỗộơờớởỡợÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ",
	u = "ùúủũụưừứửữựÙÚỦŨỤƯỪỨỬỮỰ",
	y = "ỳýỷỹỵỲÝỶỸỴ",
	d = "đĐ",
} do
	for _, code in utf8.codes(chars) do
		FOLD[utf8.char(code)] = base
	end
end

local function fold(s: string): string
	local out = {}
	for _, code in utf8.codes(s) do
		local ch = utf8.char(code)
		table.insert(out, FOLD[ch] or string.lower(ch))
	end
	return (string.gsub(string.gsub(table.concat(out), "%s+", " "), "^%s*(.-)%s*$", "%1"))
end

local function isVietnamese(s: string): boolean
	if utf8.len(s) == nil then
		return false
	end
	for _, code in utf8.codes(s) do
		if FOLD[utf8.char(code)] then
			return true
		end
	end
	return false
end

-- Dịch từng từ trong phần đuôi / tên phòng; trả về chuỗi và còn sót chữ Việt không
local function translateWords(s: string): (string, boolean)
	local rest = s
	local folded = fold(s)
	local out = {}
	while #folded > 0 do
		local matched = false
		for _, pair in WORDS do
			local key = fold(pair[1])
			if string.sub(folded, 1, #key) == key then
				local after = string.sub(folded, #key + 1, #key + 1)
				-- cụm phải đứng trọn vẹn (sau nó là hết chuỗi, khoảng trắng, số hoặc dấu)
				if after == "" or not string.match(after, "%a") then
					table.insert(out, pair[2])
					folded = string.gsub(string.sub(folded, #key + 1), "^%s+", "")
					-- cắt phần tương ứng của chuỗi gốc theo số ký tự đã khớp
					local n = utf8.len(pair[1]) or #pair[1]
					local offset = utf8.offset(rest, n + 1) or (#rest + 1)
					rest = string.gsub(string.sub(rest, offset), "^%s+", "")
					matched = true
					break
				end
			end
		end
		if not matched then
			-- giữ nguyên một từ (số, mã phòng như P1, A, 201)
			local word = string.match(rest, "^%S+") or rest
			table.insert(out, word)
			rest = string.gsub(string.sub(rest, #word + 1), "^%s+", "")
			folded = fold(rest)
		end
	end
	local text = string.gsub(table.concat(out, " "), "Platoon  ", "Platoon ")
	return text, isVietnamese(text)
end

-- Text tiếng Anh của bước trong TaskDefs theo MauTask + Step của node
local function stepText(inst: Instance): string?
	local ok, tasks = pcall(function()
		return (require(ReplicatedStorage.Shared.Defs) :: any).Tasks
	end)
	local template = inst:GetAttribute("MauTask")
	local step = inst:GetAttribute("Step")
	if not ok or type(tasks) ~= "table" or typeof(template) ~= "string" or type(step) ~= "number" then
		return nil
	end
	local def = tasks[template]
	local s = def and def.Steps and def.Steps[step]
	return if s and type(s.Text) == "string" then s.Text else nil
end

local function translate(inst: Instance, attr: string, value: string): (string?, string)
	local folded = fold(value)
	if attr == "ActionText" then
		-- 1 + 2: câu dài nhất khớp nguyên câu hoặc phần đầu câu
		local best: { string }? = nil
		local bestKey = ""
		for _, pair in PHRASES do
			local key = fold(pair[1])
			local after = string.sub(folded, #key + 1, #key + 1)
			if string.sub(folded, 1, #key) == key and (after == "" or after == " ") and #key > #bestKey then
				best, bestKey = pair, key
			end
		end
		if best then
			if #bestKey == #folded then
				return best[2], "câu có sẵn"
			end
			local n = utf8.len(best[1]) or 0
			local tail = string.gsub(string.sub(value, (utf8.offset(value, n + 1) or (#value + 1))), "^%s+", "")
			local words, left = translateWords(tail)
			if not left then
				return `{best[2]} {words}`, "câu + đuôi"
			end
		end
		-- 3: lấy Text của bước trong TaskDefs
		local fallback = stepText(inst)
		if fallback then
			return fallback, "Text trong TaskDefs"
		end
		return nil, "chưa dịch được"
	end
	local words, left = translateWords(value)
	if left then
		return nil, "chưa dịch được"
	end
	return words, "theo từ"
end

local function shortPath(inst: Instance): string
	return (string.gsub(inst:GetFullName(), "^Workspace%.CaTrucCuoi%.", ""))
end

return function(options: Options?)
	local opts: Options = options or {}

	-- Trả lại bản gốc
	if opts.revert then
		local recording = ChangeHistoryService:TryBeginRecording("TranslateTaskText revert")
		local count = 0
		for _, inst in workspace:GetDescendants() do
			for _, attr in ATTRIBUTES do
				local backup = inst:GetAttribute(attr .. BACKUP_SUFFIX)
				if typeof(backup) == "string" then
					inst:SetAttribute(attr, backup)
					inst:SetAttribute(attr .. BACKUP_SUFFIX, nil)
					count += 1
				end
			end
		end
		if recording then
			ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
		end
		print(`[TranslateTaskText] Đã trả lại {count} chữ gốc tiếng Việt`)
		return
	end

	local changes: { Change } = {}
	local missing: { [string]: { string } } = {}
	for _, inst in workspace:GetDescendants() do
		for _, attr in ATTRIBUTES do
			local value = inst:GetAttribute(attr)
			if typeof(value) == "string" and isVietnamese(value) then
				local new, how = translate(inst, attr, value)
				if new then
					table.insert(changes, { inst = inst, attr = attr, old = value, new = new, how = how })
				else
					local key = `{attr}: "{value}"`
					missing[key] = missing[key] or {}
					table.insert(missing[key], shortPath(inst))
				end
			end
		end
	end

	-- In: gộp theo cặp chữ cũ → mới cho dễ đọc
	local groups: { [string]: { count: number, how: string, sample: string } } = {}
	local order = {}
	for _, c in changes do
		local key = `{c.attr}: "{c.old}"  →  "{c.new}"`
		if groups[key] == nil then
			groups[key] = { count = 0, how = c.how, sample = shortPath(c.inst) }
			table.insert(order, key)
		end
		groups[key].count += 1
	end
	table.sort(order)
	print(`[TranslateTaskText] {if opts.apply then "DỊCH THẬT" else "CHẠY THỬ (chưa sửa gì)"}: {#changes} chữ, {#order} kiểu khác nhau`)
	for _, key in order do
		local g = groups[key]
		print(`  {key}   ×{g.count} ({g.how}) vd {g.sample}`)
	end
	local missingKeys = {}
	for key in missing do
		table.insert(missingKeys, key)
	end
	table.sort(missingKeys)
	if #missingKeys > 0 then
		warn(`[TranslateTaskText] {#missingKeys} chữ chưa dịch được (thêm vào PHRASES / WORDS rồi chạy lại):`)
		for _, key in missingKeys do
			warn(`  {key}   ×{#missing[key]} vd {missing[key][1]}`)
		end
	end
	if not opts.apply then
		print("[TranslateTaskText] Xem kỹ danh sách rồi chạy lại với { apply = true }")
		return
	end

	local recording = ChangeHistoryService:TryBeginRecording("TranslateTaskText")
	for _, c in changes do
		if c.inst:GetAttribute(c.attr .. BACKUP_SUFFIX) == nil then
			c.inst:SetAttribute(c.attr .. BACKUP_SUFFIX, c.old)
		end
		c.inst:SetAttribute(c.attr, c.new)
	end
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	print(`[TranslateTaskText] Xong: dịch {#changes} chữ. Bản gốc ở <Tên>{BACKUP_SUFFIX}. Nhớ lưu place.`)
end
