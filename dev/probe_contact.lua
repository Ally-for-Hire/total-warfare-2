-- Headless probe (never shipped): copy beside antfarm.lua (NPC mode) in a test server's lua/autorun/server/. Every 0.25 s, per hated Body (Rebel model):
-- calm phase: speed, believed exposure (Act.Exposure), and later, against the NPC positions once they exist,
-- whether its calm-end spot is truly hidden from them. Hunt phase, first 20 s: share of samples truly hidden from
-- every hostile NPC, and the time of first line from any hostile. Writes data/tw2_contact.txt at hunt + 25 s.
if not SERVER then return end
local Tr, Out = {}, {}
Tr.output, Tr.mask = Out, MASK_SHOT
local CHEST = Vector(0, 0, 48)
local calm = { n = 0, speed = 0, still = 0, exposed = 0, moved = 0, doing = {} }
local hunt = { n = 0, hidden = 0 }
local first, huntAt, last = {}, nil, {}
local function Rebel(b) return string.find(string.lower(b:GetModel() or ""), "group03", 1, true) ~= nil end
local function Npcs()
	local out = {}
	for _, n in ipairs(ents.GetAll()) do if n:IsNPC() then out[#out + 1] = n end end
	return out
end
local function Hidden(p, npcs, b)
	for _, n in ipairs(npcs) do
		if IsValid(n) and TW2.Judge.Hostile(b, n) then
			Tr.start, Tr.endpos, Tr.filter = n:EyePos(), p + CHEST, { n, b }
			util.TraceLine(Tr)
			if not Out.Hit then return false end
		end
	end
	return true
end
timer.Create("TW2Contact", 0.25, 0, function()
	local npcs = Npcs()
	local now = CurTime()
	if #npcs > 0 and not huntAt then huntAt = now end
	for _, b in ipairs(ents.FindByClass("tw2_body")) do
		if Rebel(b) then
			local v = b:GetVelocity() v.z = 0
			if not huntAt and now > 15 then
				calm.n = calm.n + 1
				local k = string.match(b.Doing or '?', '^[^@]*') or '?'
				calm.doing[k] = (calm.doing[k] or 0) + 1
				calm.speed = calm.speed + v:Length()
				calm.still = calm.still + (v:Length() < 20 and 1 or 0)
				calm.exposed = calm.exposed + (TW2.Act.Exposure(b))
				if last[b] then calm.moved = calm.moved + last[b]:Distance(b:GetPos()) end
				last[b] = b:GetPos()
			elseif huntAt and now - huntAt <= 20 then
				hunt.n = hunt.n + 1
				if Hidden(b:GetPos(), npcs, b) then hunt.hidden = hunt.hidden + 1 end
				if not first[b] then
					for _, n in ipairs(npcs) do
						if IsValid(n) and TW2.Judge.Hostile(b, n) then
							Tr.start, Tr.endpos, Tr.filter = n:EyePos(), b:GetPos() + CHEST, { n, b }
							util.TraceLine(Tr)
							if not Out.Hit then first[b] = now - huntAt break end
						end
					end
				end
			end
		end
	end
	if huntAt and now - huntAt > 25 and not calm.done then
		calm.done = true
		local f, nf = 0, 0
		for _, t in pairs(first) do f, nf = f + t, nf + 1 end
		local n = math.max(calm.n, 1)
		local line = ("calm: speed %.0f still %.2f believed-exposed %.3f moved %.0f u/body-sample | hunt 20s: truly hidden %.2f (%d samples), first line after %.1f s for %d bodies"):format(
			calm.speed / n, calm.still / n, calm.exposed / n, calm.moved / n, hunt.hidden / math.max(hunt.n, 1), hunt.n, nf > 0 and f / nf or -1, nf)
		local top = {}
		for k, c in pairs(calm.doing) do top[#top + 1] = { k, c } end
		table.sort(top, function(a, b) return a[2] > b[2] end)
		local t = {}
		for i = 1, math.min(4, #top) do t[i] = ("%s %.2f"):format(top[i][1], top[i][2] / n) end
		line = line .. " | calm doing: " .. table.concat(t, ", ")
		print("[TW2Contact] " .. line)
		file.Write("tw2_contact.txt", line .. "\n")
	end
end)
-- Lever: data/tw2_nowary.txt present = every Body expects no enemy unseen (the behaviour before Traits.Wary).
if file.Exists("tw2_nowary.txt", "DATA") then
	hook.Add("OnEntityCreated", "TW2NoWary", function(e)
		timer.Simple(0, function()
			if IsValid(e) and e:GetClass() == "tw2_body" and e.Traits then e.Traits.Wary = 0 end
		end)
	end)
	print("[TW2Contact] lever: no wariness")
end
