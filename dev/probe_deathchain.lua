-- Headless probe (never shipped): copy next to antfarm.lua in a test server's lua/autorun/server/. Writes
-- data/tw2_chain.txt: the last 10 s of every hated Body before it dies, against hated Bodies that live, sampled every
-- 0.25 s: time in a hostile's line, seeing it back, knowing of it, urgency, need and legs in charge, switches and
-- straightness, judging error, and while urgent whether cover was truly within reach, whether where it stands and where
-- it heads are truly hidden from every hostile, and what it believed. The destination belief is the cover recorded
-- when the held move was chosen (the body re-scores it each step), so it lags.
local Tr, Out = {}, {}
Tr.output, Tr.mask = Out, MASK_SHOT
local ring, alive, deaths, live = {}, {}, {}, { n = 0 }
local KEEP = 40
local CHEST = Vector(0, 0, 48)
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
local function Sample(b, npcs)
	local pos = b:GetPos()
	local j = b.Judging or {}
	local s = { sure = TW2.Core.Sure(j), noiseN = j.NoiseN or 0, spread = j.Spread or 0, noise = j.Noise or 0, mindAt = b.WakeMind and 1 or 0, x = pos.x, y = pos.y, hp = b:Health(), doing = b.Doing or "?", urg = b.Urgency or 0, lines = 0, sees = 0, near = 99999, knows = 0 }
	local v = b:GetVelocity(); v.z = 0
	s.speed = v:Length()
	s.stalled = (b.Legs ~= nil and s.speed < 20) and 1 or 0
	for _, n in ipairs(npcs) do
		if IsValid(n) and TW2.Judge.Hostile(b, n) then
			Tr.start, Tr.endpos, Tr.filter = n:EyePos(), b:WorldSpaceCenter(), { n, b }
			util.TraceLine(Tr)
			if not Out.Hit then
				s.lines = s.lines + 1
				s.near = math.min(s.near, n:GetPos():Distance(b:GetPos()))
				if TW2.Judge.Clarity(b, n:WorldSpaceCenter()) >= 0.05 then s.sees = s.sees + 1 end
			end
		end
	end
	local k = {}
	for _, r in ipairs(b.Steps and TW2.Core.Recall(b.Steps, "hostile") or {}) do if IsValid(r[1].Ent) then k[r[1].Ent] = true end end
	s.knows = table.Count(k)
	local CI = TW2.Core.CONTEXT_INDEX
	if (b.Urgency or 0) > 0 then
		s.urgent = 1
		local legs = b.Legs
		if legs and legs.Pos then
			s.dest = 1
			s.destHidden = Hidden(legs.Pos, npcs, b) and 1 or 0
			s.destBelief = legs.X and legs.X[CI.covered] or 0
			-- Why a believed-covered destination is truly seen: no guesses, the facing gate, or stale guesses.
			if s.destBelief >= 0.9 and s.destHidden == 0 then
				local g = TW2.Act.Threats(b)
				if #g == 0 then s.why = "noguess"
				else
					local seenNoGate = false
					for _, q in ipairs(g) do
						Tr.start, Tr.endpos, Tr.filter = q.Pos, legs.Pos + CHEST, { b, q.Ent }
						util.TraceLine(Tr)
						if not Out.Hit then seenNoGate = true break end
					end
					s.why = seenNoGate and "gate" or "stale"
				end
			end
		end
		s.hereHidden = Hidden(b:GetPos(), npcs, b) and 1 or 0
		local own = b.PrevRec and b.PrevRec.Own
		s.hereBelief = own and own[CI.covered] or 0
		local hid = 0
		for h = 0, 7 do
			local a = math.rad(h * 45)
			local d = Vector(math.cos(a), math.sin(a), 0)
			local len = TW2.Act.Clear(b:GetPos(), d, (b.RunSpeed or 210) * 3)
			if len > 64 and Hidden(b:GetPos() + d * (len - 16), npcs, b) then hid = hid + 1 end
		end
		s.reach = hid / 8
	end
	return s
end
local function Path(list, into)
	if #list < 2 then return end
	local len, sw = 0, 0
	for i = 2, #list do
		len = len + math.sqrt((list[i].x - list[i - 1].x) ^ 2 + (list[i].y - list[i - 1].y) ^ 2)
		if list[i].doing ~= list[i - 1].doing then sw = sw + 1 end
	end
	local net = math.sqrt((list[#list].x - list[1].x) ^ 2 + (list[#list].y - list[1].y) ^ 2)
	into.pn = (into.pn or 0) + 1
	into.straight = (into.straight or 0) + net / math.max(len, 1)
	into.sw = (into.sw or 0) + sw * 40 / #list
end
local function Sum(list, into)
	Path(list, into)
	for _, s in ipairs(list) do
		into.n = into.n + 1
		into.inline = (into.inline or 0) + (s.lines > 0 and 1 or 0)
		into.lines = (into.lines or 0) + s.lines
		into.sees = (into.sees or 0) + (s.lines > 0 and s.sees > 0 and 1 or 0)
		into.knows = (into.knows or 0) + (s.knows > 0 and 1 or 0)
		into.urg = (into.urg or 0) + s.urg
		if s.urgent then
			into.u = (into.u or 0) + 1
			into.reach = (into.reach or 0) + s.reach
			into.hH = (into.hH or 0) + s.hereHidden
			into.hB = (into.hB or 0) + s.hereBelief
			if s.hereHidden == 1 then into.hBh = (into.hBh or 0) + s.hereBelief; into.hBhN = (into.hBhN or 0) + 1
			else into.hBx = (into.hBx or 0) + s.hereBelief; into.hBxN = (into.hBxN or 0) + 1 end
			if s.why then into.why = into.why or {}; into.why[s.why] = (into.why[s.why] or 0) + 1 end
			if s.dest then
				into.d = (into.d or 0) + 1
				into.dH = (into.dH or 0) + s.destHidden
				into.dB = (into.dB or 0) + s.destBelief
			end
		end
		into.sure = (into.sure or 0) + s.sure
		into.noiseN = math.max(into.noiseN or 0, s.noiseN)
		into.noise = (into.noise or 0) + s.noise
		into.spread = (into.spread or 0) + s.spread
		into.speed = (into.speed or 0) + s.speed
		into.stalled = (into.stalled or 0) + s.stalled
		if s.lines > 0 then into.near = (into.near or 0) + s.near; into.nearN = (into.nearN or 0) + 1 end
		local p = s.doing:match("^([^:]+)") or "?"
		into.doing = into.doing or {}
		into.doing[p] = (into.doing[p] or 0) + 1
		local leg = s.doing:match(": (%S+)") or "?"
		leg = leg:match("^([%a]+)") or leg
		into.legs = into.legs or {}
		into.legs[leg] = (into.legs[leg] or 0) + 1
	end
end
local function Line(t)
	local n = math.max(t.n, 1)
	local function Top(m)
		local a = {}
		for k, c in pairs(m or {}) do a[#a + 1] = { k, c } end
		table.sort(a, function(x, y) return x[2] > y[2] end)
		local o = {}
		for i = 1, math.min(4, #a) do o[#o + 1] = ("%s %.0f%%"):format(a[i][1], 100 * a[i][2] / n) end
		return table.concat(o, ", ")
	end
	return ("urgent %d: cover truly within 3 s run on %.0f%% of headings; here truly hidden %.0f%% (belief covered %.2f: %.2f when hidden, %.2f when exposed); destination truly hidden %.0f%% of %d (belief %.2f); believed covered but seen, why: %s\n  sure %.2f (noise %.3g, spread %.3g, max NoiseN %d); switches/10s %.1f; straightness %.2f; samples %d; in a hostile's line %.0f%% (mean lines %.2f, nearest %.0f u); sees one back when in line %.0f%%; knows of a hostile %.0f%%; urgency %.1f; speed %.0f; stalled %.0f%%; needs: %s; legs: %s"):format(
		t.u or 0, 100 * (t.reach or 0) / math.max(t.u or 0, 1), 100 * (t.hH or 0) / math.max(t.u or 0, 1), (t.hB or 0) / math.max(t.u or 0, 1),
		(t.hBh or 0) / math.max(t.hBhN or 0, 1), (t.hBx or 0) / math.max(t.hBxN or 0, 1), 100 * (t.dH or 0) / math.max(t.d or 0, 1), t.d or 0, (t.dB or 0) / math.max(t.d or 0, 1), (function() local o = {} for k, v in pairs(t.why or {}) do o[#o + 1] = k .. " " .. v end return table.concat(o, ", ") end)(),
		(t.sure or 0) / n, (t.noise or 0) / n, (t.spread or 0) / n, t.noiseN or 0, (t.sw or 0) / math.max(t.pn or 0, 1), (t.straight or 0) / math.max(t.pn or 0, 1), t.n, 100 * (t.inline or 0) / n, (t.lines or 0) / n, (t.near or 0) / math.max(t.nearN or 0, 1),
		100 * (t.sees or 0) / math.max(t.inline or 0, 1), 100 * (t.knows or 0) / n, (t.urg or 0) / n, (t.speed or 0) / n,
		100 * (t.stalled or 0) / n, Top(t.doing), Top(t.legs))
end
timer.Create("TW2Chain", 0.25, 0, function()
	if not TW2 or not TW2.Judge or not TW2.Judge.Hostile then return end
	local npcs = ents.FindByClass("npc_*")
	if #npcs == 0 then return end
	for b in pairs(alive) do
		if not IsValid(b) or b:Health() <= 0 then
			local r = ring[b] or {}
			local first
			for i, s in ipairs(r) do if i > 1 and s.hp < r[i - 1].hp then first = first or i end end
			local hits = {}
			for i = 2, #r do if r[i].hp < r[i - 1].hp then hits[#hits + 1] = ("%.2fs:%d"):format((i - #r) * 0.25, r[i].hp) end end
			deaths[#deaths + 1] = { r = r, hits = table.concat(hits, " ") }
			alive[b], ring[b] = nil, nil
		end
	end
	for _, b in ipairs(ents.FindByClass("tw2_body")) do
		local hated = false
		for _, n in ipairs(npcs) do if IsValid(n) and TW2.Judge.Hostile(b, n) then hated = true break end end
		if hated and b:Health() > 0 then
			alive[b] = true
			local r = ring[b] or {}
			ring[b] = r
			r[#r + 1] = Sample(b, npcs)
			if #r > KEEP then
				local old = table.remove(r, 1)
				Sum({ old }, live)
				b.ChainWin = (b.ChainWin or 0) + 1
				if b.ChainWin % KEEP == 0 and r[1].urg > 0 then Path(r, live) end
			end
		end
	end
	local out = { "alive (older than 10 s before now or death): " .. Line(live) }
	local all = { n = 0 }
	for i, d in ipairs(deaths) do
		local one = { n = 0 }
		Sum(d.r, one)
		Sum(d.r, all)
		out[#out + 1] = ("death %d: %s\n  hp drops (s before death:hp): %s"):format(i, Line(one), d.hits)
		local t = {}
		for j, s in ipairs(d.r) do t[#t + 1] = ("%d/%d/%s"):format(s.lines, s.sees, (s.doing:match(": (%S+)") or "?"):sub(1, 10)) end
		out[#out + 1] = "  timeline lines/sees/legs: " .. table.concat(t, " ")
	end
	table.insert(out, 2, "all deaths, last 10 s: " .. Line(all))
	file.Write("tw2_chain.txt", table.concat(out, "\n"))
end)
