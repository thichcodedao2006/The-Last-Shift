--!strict
-- Controllers/Presentation/MinigameUI/Util (cụm K7 Trình bày, phía client)
-- Dùng lại bộ hàm và kiểu chung của HUD (plainFrame, corner, tween, approach, Context…) để hai giao diện đồng bộ.
local HudUtil = require(script.Parent.Parent.HUD.Util)

export type Context = HudUtil.Context
export type ScaledItem = HudUtil.ScaledItem
export type Segment = HudUtil.Segment

return HudUtil
