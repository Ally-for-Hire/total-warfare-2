-- tw2_body_debug 1: over each Body near you, what it is doing and its sliders (Boredom: full is stagnant, empty on fire).
local DIST2 = 1500 * 1500
local BAR_W, BAR_H = 60, 4
local METERS = { { "TW2B", "Boredom", Color(230, 200, 60) } }
local BACK = Color(0, 0, 0, 160)
local UP = Vector(0, 0, 84)

local function Bar(x, y, frac, col, label)
	surface.SetDrawColor(BACK)
	surface.DrawRect(x, y, BAR_W, BAR_H)
	surface.SetDrawColor(col)
	surface.DrawRect(x, y, BAR_W * math.Clamp(frac, 0, 1), BAR_H)
	draw.SimpleText(label, "DefaultSmall", x - 4, y + BAR_H / 2, color_white, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
end

hook.Add("HUDPaint", "TW2_BodyDebug", function()
	if not TW2.CV.Debug or TW2.CV.Debug:GetInt() <= 0 then return end
	local eye = LocalPlayer():EyePos()
	for _, body in ipairs(ents.FindByClass("tw2_body")) do
		local head = body:GetPos() + UP
		if head:DistToSqr(eye) < DIST2 then
			local s = head:ToScreen()
			if s.visible then
				local x, y = s.x, s.y - 140
				draw.SimpleTextOutlined(body:GetNW2String("TW2State", ""), "DefaultSmall", x, y - 14, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black)
				draw.SimpleTextOutlined(("%s  %d hp"):format(body:GetNW2String("TW2Verb", ""), body:Health()), "DermaDefault", x, y, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black)
				y = y + 4
				for _, m in ipairs(METERS) do
					Bar(x - BAR_W / 2 + 20, y, body:GetNW2Float(m[1], 0), m[3], m[2])
					y = y + BAR_H + 6
				end
			end
		end
	end
end)
