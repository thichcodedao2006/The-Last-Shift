--!strict
-- Shared/FlashlightLight: thông số hình ảnh của đèn pin (cụm K3 dùng, đặt ở Shared vì cả server lẫn client đọc).
-- Chùm sáng ghép từ 2 SpotLight của Roblox (SpotLight không cho chỉnh đường cong suy giảm theo góc):
--   Hotspot: góc hẹp, sáng mạnh -> tâm sáng nổi bật, có bóng đổ.
--   Spill:   góc rộng, sáng yếu -> vùng sáng phụ bao quanh, mép mềm, tắt bóng đổ cho nhẹ.
-- Cột "Roblox" = thuộc tính gốc của SpotLight/PointLight; "logic" = số do code dùng để điều khiển.
-- Sửa xong: Stop rồi Play lại. Thử nhanh: lúc Play, sửa SpotLight trong Workspace > Camera > LocalFlashlight
-- (đèn của mình, chế độ Client) rồi chép số về đây.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local deepFreeze = require(ReplicatedStorage.Shared.Util.DeepFreeze)

return deepFreeze({
	Color = Color3.fromRGB(250, 246, 239), -- Roblox: Color của mọi đèn. Thử: (255,250,240) trung tính, (255,235,200) ấm

	-- Chỉnh trong Studio với Lighting.LightingStyle = Realistic (Soft làm đèn nhoè thành mảng sáng).
	-- Tâm chùm nhận cả 2 đèn (1.5 + 2.2), vùng ngoài chỉ có Spill: tỉ lệ khoảng 60%, mép tự mờ dần.
	Hotspot = {
		Brightness = 1.8, -- Roblox (Hotspot Strength). Cao hơn ~2 là tâm cháy trắng khi cách tường ~10 stud
		Range = 45, -- Roblox, stud, tối đa 60 (suy giảm theo khoảng cách do Roblox tự tính)
		Angle = 35, -- Roblox, độ (góc mở cả nón). Guard nhạy sáng đọc góc này
	},
	Spill = {
		Brightness = 2.2, -- Roblox (Spill Strength): sáng hơn Hotspot nhưng trải rộng nên mỗi điểm nhận ít hơn
		Range = 30, -- Roblox, stud: ngắn hơn Hotspot để xa thì chỉ còn tâm sáng
		Angle = 60, -- Roblox, độ
	},
	-- Quầng sáng sát người (PointLight). 0 = không tạo (mặc định tắt để bớt nguồn sáng)
	Glow = { Brightness = 0, Range = 6 },

	-- Logic: vị trí nguồn sáng so với camera (client) hoặc tâm đầu (server). X phải, Y lên, Z âm là phía trước
	Offset = Vector3.new(0.5, -0.5, -1.1), -- đủ xa phía trước để không nằm trong đầu, tóc, mũ
	-- Logic: trên máy mình, nhân vật của mình không đổ bóng (nếu không, đầu và tóc che mất tâm sáng)
	HideOwnShadow = true,
	-- Logic: tốc độ bám hướng camera; càng lớn càng sát. 0 = không làm mượt (bám tức thì)
	Smoothing = 25,
	-- Logic: nguồn sáng lùi cách tường ít nhất bấy nhiêu stud (chống xuyên tường khi đứng sát)
	WallMargin = 0.35,
	-- Logic: chiếu sát vật cản thì giảm sáng để không cháy sáng
	NearDimDistance = 8, -- stud: bắt đầu giảm khi vật cản gần hơn
	NearDimMin = 0.3, -- còn lại tối thiểu 30% độ sáng khi dí sát

	-- Logic: mức chất lượng cho đèn của chính mình (client). Chọn ở Quality bên dưới.
	--   HotspotShadows: bật bóng đổ cho Hotspot (cần Lighting.Technology = Future hoặc ShadowMap)
	--   Spill: có tạo Spill không
	Tiers = {
		High = { HotspotShadows = true, Spill = true },
		Medium = { HotspotShadows = true, Spill = false },
		Low = { HotspotShadows = false, Spill = false },
	},
	Quality = "High",
	-- Logic: đèn của người khác (server tạo, mọi client thấy): rẻ hơn để đỡ tải khi đông người
	Remote = { HotspotShadows = false, Spill = true },
})
