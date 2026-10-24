--!strict
-- Services/Core/DebugService (cụm K1 Nền tảng)
-- Sổ lệnh debug dùng chung, chỉ dành cho người làm game.
--
-- 1. Đăng ký lệnh (trong Start của service mình):
--      Services.DebugService.Register("clock", function(p, minutes)
--          NightClock.Advance(tonumber(minutes) or 0) -- tham số luôn là chuỗi
--      end)
--    Tên phân biệt hoa thường, không chứa khoảng trắng; trùng tên sẽ báo lỗi.
--
-- 2. Dùng trong game: gõ vào chat "/debug <lệnh> <tham số...>"
--      /debug help        -- liệt kê mọi lệnh
--      /debug clock 300
--    Kết quả in ra Output của Studio (lọc "[Debug]"), hoặc F9 → tab Server.
--    Chỉ chạy trong Studio hoặc với UserId có trong Config.Dev.Admins.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)

local DebugService = {}

-- Hàm của một lệnh: người gõ, rồi các tham số. Tham số gõ từ chat luôn là chuỗi.
type CommandFn = (p: Player, ...string) -> ()

-- Chữ đầu tiên gõ vào chat để gọi lệnh debug. Dùng tiền tố chung để không đụng
-- các lệnh có sẵn của Roblox như /help, /team, /mute.
local CHAT_ALIAS = "/debug"

-- Cuốn sổ: tên lệnh -> hàm. Tên phân biệt hoa thường.
local commands: { [string]: CommandFn } = {}

-- Được dùng lệnh debug khi đang chạy trong Studio, hoặc UserId có trong Config.Dev.Admins
local function isAllowed(p: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	return table.find(Config.Dev.Admins, p.UserId) ~= nil
end

-- Chạy một lệnh trong sổ. Hàm nội bộ, cụm khác không gọi; chỉ phần chat bên dưới dùng.
local function run(p: Player, name: string, args: { string })
	if not isAllowed(p) then
		warn(`[Debug] {p.Name} không có quyền dùng lệnh debug`)
		return
	end

	local fn = commands[name]
	if fn == nil then
		warn(`[Debug] Không có lệnh "{name}". Gõ {CHAT_ALIAS} help để xem danh sách`)
		return
	end

	-- pcall: lệnh có lỗi thì chỉ báo lỗi, không làm hỏng server.
	-- Bọc trong một hàm không tham số để bộ kiểm tra kiểu (--!strict) hiểu đúng.
	local ok, err = pcall(function()
		fn(p, table.unpack(args))
	end)
	if ok then
		print(`[Debug] {p.Name} đã chạy: {name} {table.concat(args, " ")}`)
	else
		warn(`[Debug] Lệnh "{name}" bị lỗi: {err}`)
	end
end

-- Nhận tin nhắn "/debug <lệnh> <tham số...>" từ chat
local function onChatCommand(source: TextSource, text: string)
	local p = Players:GetPlayerByUserId(source.UserId)
	if p == nil then
		return
	end

	-- Tách theo khoảng trắng: words[1] là "/debug", words[2] là tên lệnh, phần còn lại là tham số
	local words: { string } = {}
	for word in string.gmatch(text, "%S+") do
		table.insert(words, word)
	end

	local name = words[2]
	if name == nil then
		warn(`[Debug] Thiếu tên lệnh. Gõ {CHAT_ALIAS} help để xem danh sách`)
		return
	end

	run(p, name, { table.unpack(words, 3) })
end

-- Lệnh có sẵn: in tên mọi lệnh đã đăng ký, sắp theo chữ cái
local function help(_p: Player)
	local names: { string } = {}
	for name in commands do
		table.insert(names, name)
	end
	table.sort(names)
	print(`[Debug] Có {#names} lệnh: {table.concat(names, ", ")}`)
end

function DebugService.Init(_services)
	DebugService.Register("help", help)
end

function DebugService.Start()
	-- TextChatCommand: Roblox tự bắt tin nhắn có chữ đầu là CHAT_ALIAS,
	-- không gửi tin đó lên khung chat chung, rồi gọi Triggered trên server.
	local chatCommand = Instance.new("TextChatCommand")
	chatCommand.Name = "DebugCommand"
	chatCommand.PrimaryAlias = CHAT_ALIAS
	chatCommand.Triggered:Connect(onChatCommand)
	chatCommand.Parent = TextChatService
end

-- API công khai (docs/contracts.md)

-- Đăng ký một lệnh, ví dụ Register("clock", function(p, minutes) ... end)
-- Tên trùng với lệnh đã có thì báo lỗi ngay, để người đăng ký sau đổi tên.
function DebugService.Register(name: string, fn: CommandFn)
	if string.find(name, "%s") or name == "" then
		error(`[Debug] Tên lệnh "{name}" không được rỗng hay chứa khoảng trắng`, 2)
	end
	if commands[name] ~= nil then
		error(`[Debug] Lệnh "{name}" đã được đăng ký`, 2)
	end
	commands[name] = fn
end

return DebugService
