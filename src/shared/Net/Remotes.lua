--!strict
-- Danh bạ Remote của place Night
-- args: kiểu của từng tham số client gửi lên, theo typeof().
-- perSecond: số gói tối đa mỗi giây cho mỗi người chơi; 0 nghĩa là client không được gửi.

export type RemoteKind = "RemoteEvent" | "UnreliableRemoteEvent"

export type RemoteSpec = {
	kind: RemoteKind,
	args: { string },
	perSecond: number,
}

local Remotes: { [string]: RemoteSpec } = {
	-- client → server
	Interact = { kind = "RemoteEvent", args = { "string", "string" }, perSecond = 10 },   -- targetId, "Begin" | "Cancel"
	MinigameResult = { kind = "RemoteEvent", args = { "string", "string" }, perSecond = 4 }, -- targetId, "Done" | "Fail"
	Sprint = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 10 },
	Crouch = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 10 },
	Flashlight = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 10 },
	Look = { kind = "UnreliableRemoteEvent", args = { "Vector3" }, perSecond = 12 },   -- khoảng 10 lần/giây
	UseItem = { kind = "RemoteEvent", args = { "number" }, perSecond = 4 },             -- ô 1 hoặc 2
	DropItem = { kind = "RemoteEvent", args = { "number" }, perSecond = 4 },            -- ô 1 hoặc 2
	SelectItem = { kind = "RemoteEvent", args = { "number" }, perSecond = 10 },         -- ô đang chọn 1 / 2, 0 = bỏ chọn: đồ hiện ở tay phải
	ClaimTask = { kind = "RemoteEvent", args = { "string" }, perSecond = 4 },          -- mã task chọn trên bảng giao ca
	MapOpen = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 8 },           -- đang giữ M xem sơ đồ: server cho đi chậm
	HideCheck = { kind = "RemoteEvent", args = { "number", "string" }, perSecond = 4 },  -- canh vạch khi núp tủ: mã lượt, "Done" | "Fail"
	BallAction = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 4 },         -- đang cầm bóng rổ: true = ném, false = thả
	-- src/shared/Net/Remotes.lua — thêm 1 dòng vào nhóm "client → server" (ví dụ ngay dưới dòng MapOpen).
	-- Đã dán bản cũ (args = {}) thì sửa thành dòng này:
	QuickJoin = { kind = "RemoteEvent", args = { "number", "number" }, perSecond = 1 }, -- lobby: đêm, số người (0 = nhanh nhất)
	PickRole = { kind = "RemoteEvent", args = { "string" }, perSecond = 6 },   -- lobby: chọn nhân vật trong phòng (mã role)
	RoomAction = { kind = "RemoteEvent", args = { "string" }, perSecond = 6 }, -- lobby: "Ready" | "Unready" | "Start" | "Leave"
	ShopBuy = { kind = "RemoteEvent", args = { "string" }, perSecond = 4 },    -- lobby: mua 1 món bỏ vào túi mang theo (Tiến)
	ShopReturn = { kind = "RemoteEvent", args = { "string" }, perSecond = 4 }, -- lobby: trả 1 món trong túi mang theo, hoàn đủ tiền
	-- hai chiều: client gửi lên, server phát lại cho cả nhóm
	Ping = { kind = "RemoteEvent", args = { "string", "Vector3" }, perSecond = 2 },     -- loại, vị trí

	-- server → client: client không được gửi
	Fx = { kind = "RemoteEvent", args = {}, perSecond = 0 },        -- loại, tham số
	Announce = { kind = "RemoteEvent", args = {}, perSecond = 0 },  -- khóa chữ, tham số
	OpenTaskBoard = { kind = "RemoteEvent", args = {}, perSecond = 0 }, -- giữ E xong ở bảng giao ca: mở UI chọn việc
	LobbyNotice = { kind = "RemoteEvent", args = {}, perSecond = 0 }, -- lobby: câu thông báo ngắn (chưa mở đêm, xe đủ người...)
}

return table.freeze(Remotes)