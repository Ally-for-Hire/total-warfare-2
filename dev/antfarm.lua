-- Ant farm: a headless scenario probe (never shipped). Copied into a test server's addons as
-- lua/autorun/server/tw2_probe.lua. Spawns a pack of Bodies, leaves them alone, hunts them with a patrolling bot player
-- that shoots only what is on its screen, then takes the hunter away. Every SAMPLE seconds it records, per Body: whether
-- it is on the hunter's screen and how much of it it fills, whether the hunter has a line to it at all, its distance,
-- its nearest packmate, its survival weight, urgency and gait. Writes data/tw2_antfarm.txt.
-- Speed: start the server at tickrate 66 x S; the game is slowed by S again, so each tick is the usual 1/66 s.
-- NPC mode (data/tw2_farm_mode.txt reads "npc"): the hunters are armed HL2 NPCs that patrol the navmesh instead of the
-- bot (the bot stays, out of the world: HL2 NPCs only fight while a player is on the server), and the Bodies wear
-- rebel and Combine models in turn. Whether an NPC hunts a Body is left to the game and the addon; every row is also
-- split by the model a Body wears.
if not SERVER then return end

local MODE = string.Trim(file.Read("tw2_farm_mode.txt", "DATA") or "bot")
local SQUAD = { { "npc_combine_s", "weapon_smg1" }, { "npc_combine_s", "weapon_ar2" }, { "npc_metropolice", "weapon_pistol" } }
local WEAR = { rebel = { "models/humans/group03/male_02.mdl", "models/humans/group03/female_01.mdl", "models/humans/group03/male_07.mdl" },
	combine = { "models/police.mdl", "models/combine_soldier.mdl", "models/combine_super_soldier.mdl" } }
local npcs = {}
local dead = setmetatable({}, { __mode = "k" }) -- each death counted once (a kill raises both hooks below)
local woundsOf = setmetatable({}, { __mode = "k" }) -- wounds each Body has taken in the hunt so far
local function Label(b)
	local m = string.lower(b:GetModel() or "")
	if m:find("group03", 1, true) then return "rebel" end
	if m:find("combine", 1, true) or m:find("police", 1, true) then return "combine" end
	return "citizen"
end

local BODIES, SETTLE, CALM, HUNT, AFTER = 6, 10, 60, 240, 120
local SAMPLE = 0.5
local FOV_COS = math.cos(math.rad(50)) -- half of a 100 degree view
local AIM_HOLD, COOLDOWN, BURST, DAMAGE, SPREAD = 1.0, 1.0, 3, 8, 0.02
local WALK, SWEEP, SWEEP_S, PATROL_R = 150, 60, 6, 1800
local BODY_AREA, VIEW_K = 32 * 72, 3 -- matches Core.CrossSection's guess, for the screen share reported

local phase, origin, hunter = "settle", nil, nil
local stats, notes, woundAt = {}, {}, {}
local function P(name)
	stats[name] = stats[name] or { N = 0, Seen = 0, Share = 0, ShareMax = 0, Big = 0, Los = 0, Dist = 0, Kin = 0, KinN = 0,
		Survive = 0, Urgency = 0, Gait = {}, Wounds = 0, Deaths = 0, Shots = 0, Hits = 0, Break = 0, BreakN = 0, Why = {}, Empty = 0, Bored = 0, Going = 0, Stalled = 0, StallWhy = {},
		Hated = 0, Q = { 0, 0, 0, 0 } }
	return stats[name]
end
local function Note(s) notes[#notes + 1] = ("[%s %4.0f s] %s"):format(phase, CurTime(), s) end
-- Rows a Body's sample counts in: its phase, and in the hunt also the model it wears.
local function Rows(b)
	local rows = { P(phase) }
	if phase == "hunt" and IsValid(b) then
		rows[2] = P("hunt " .. Label(b))
		local w = woundsOf[b] or 0
		rows[3] = P("hunt " .. (w == 0 and "wounds 0" or w <= 2 and "wounds 1-2" or "wounds 3+"))
	end
	if IsValid(b) and b.FarmSwapped then rows[#rows + 1] = P("swapped " .. phase) end
	return rows
end

-- The watchers: the bot hunter, or in NPC mode every living NPC of the squad.
local function Watchers()
	if MODE ~= "npc" then return IsValid(hunter) and { hunter } or {} end
	local out = {}
	for _, n in ipairs(npcs) do
		if IsValid(n) and n:Health() > 0 then out[#out + 1] = n end
	end
	return out
end
local function Aim(w) return w:IsPlayer() and w:GetAimVector() or w:EyeAngles():Forward() end
-- What a watcher sees: in its view cone and nothing in between.
local function LosFrom(w, b)
	local tr = util.TraceLine({ start = w:EyePos(), endpos = b:WorldSpaceCenter(), filter = w, mask = MASK_SHOT })
	return tr.Entity == b
end
local function OnScreenOf(w, b)
	local to = b:WorldSpaceCenter() - w:EyePos()
	local d = to:Length()
	if d < 1 or Aim(w):Dot(to / d) < FOV_COS then return false end
	return LosFrom(w, b)
end
local function Los(b)
	for _, w in ipairs(Watchers()) do if LosFrom(w, b) then return true end end
	return false
end
local function OnScreen(b)
	for _, w in ipairs(Watchers()) do if OnScreenOf(w, b) then return true end end
	return false
end
local function Share(b, w)
	w = w or hunter
	local d = math.max(b:WorldSpaceCenter():Distance(w:EyePos()), 1)
	return BODY_AREA / (VIEW_K * d * d)
end
-- The largest share of any watcher's screen it fills now, and whether a watcher that hates it has it on screen.
local function Exposure(b)
	local best, hated = 0, false
	for _, w in ipairs(Watchers()) do
		if OnScreenOf(w, b) then
			best = math.max(best, Share(b, w))
			if w:IsNPC() and w:Disposition(b) == D_HT then hated = true end
		end
	end
	return best, hated
end

-- The hunter walks between points on the navmesh, sweeping its gaze, and turns onto what it sees.
local goal, target, since, lastShot = nil, nil, 0, -1e9
local function NewGoal()
	local areas = navmesh.Find(origin, PATROL_R, 200, 200)
	if #areas == 0 then return origin end
	return areas[math.random(#areas)]:GetRandomPoint()
end
local patrolAt = 0
local function Patrol()
	if CurTime() < patrolAt then return end
	patrolAt = CurTime() + 8
	for _, n in ipairs(Watchers()) do
		if not IsValid(n:GetEnemy()) then
			n:SetLastPosition(NewGoal())
			n:SetSchedule(SCHED_FORCED_GO_RUN)
		end
	end
end
local function Hunt(dt)
	if phase ~= "hunt" then return end
	if MODE == "npc" then Patrol() return end
	if not IsValid(hunter) then return end
	local pos = hunter:GetPos()
	goal = goal or NewGoal()
	local to = goal - pos
	to.z = 0
	if to:Length() < 40 then goal = NewGoal() return end
	local step = to:GetNormalized() * math.min(WALK * dt, to:Length())
	local tr = util.TraceHull({ start = pos + Vector(0, 0, 20), endpos = pos + step + Vector(0, 0, 20),
		mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 52), filter = hunter, mask = MASK_PLAYERSOLID })
	if tr.Hit then goal = NewGoal() return end
	local ground = util.TraceLine({ start = pos + step + Vector(0, 0, 60), endpos = pos + step - Vector(0, 0, 200), mask = MASK_PLAYERSOLID, filter = hunter })
	hunter:SetPos(ground.Hit and ground.HitPos or pos + step)
	-- Pick what fills the most of its view, among what is on it; keep it while it stays there.
	if not (IsValid(target) and OnScreen(target)) then
		target, since = nil, CurTime()
		local best = 0
		for _, b in ipairs(ents.FindByClass("tw2_body")) do
			if OnScreen(b) and Share(b) > best then target, best = b, Share(b) end
		end
	end
	local look
	if IsValid(target) then
		look = (target:WorldSpaceCenter() - hunter:EyePos()):Angle()
		if CurTime() - since >= AIM_HOLD and CurTime() - lastShot >= COOLDOWN then
			lastShot = CurTime()
			local dir = (target:WorldSpaceCenter() - hunter:EyePos()):GetNormalized()
			local hp, victim, ph = target:Health(), target, phase
			P(ph).Shots = P(ph).Shots + 1
			hunter:FireBullets({ Src = hunter:EyePos(), Dir = dir, Spread = Vector(SPREAD, SPREAD, 0), Num = BURST,
				Damage = DAMAGE, Attacker = hunter, Inflictor = hunter, Tracer = 1 })
			timer.Simple(0.2, function()
				if not IsValid(victim) or victim:Health() < hp then P(ph).Hits = P(ph).Hits + 1 end
			end)
		end
	else
		look = to:Angle()
		look.y = look.y + SWEEP * math.sin(CurTime() * 2 * math.pi / SWEEP_S)
		look.p = 5
	end
	hunter:SetEyeAngles(look)
end

-- Each Body's longest run of samples with its legs' watchdog reading it stuck, and where that run was. Every Body also
-- keeps its last TRAP_KEEP samples; the first time a stuck run reaches TRAP_DUMP samples they are written out, and its
-- samples keep being written until the run ends (TrapLog, at most TRAP_LINES lines).
local Traps, TrapLog = {}, {}
local TRAP_KEEP, TRAP_DUMP, TRAP_LINES = 40, 6, 600
local function TrapLine(b, w)
	local r, nxt = b.Route, "none"
	if r and r.Path and r.Path:IsValid() then
		local seg = r.Path:GetCurrentGoal()
		nxt = seg and ("%.0f %.0f %.0f"):format(seg.pos.x, seg.pos.y, seg.pos.z) or "end"
	end
	local p, l = b:GetPos(), b.Legs
	local g = l and (l.Goal or l.Pos)
	return ("%.1f pos %.0f %.0f %.0f ground %s speed %.0f stuck %s rec %s legs %s goal %s renew %s next %s move %s orbit %s"):format(CurTime(),
		p.x, p.y, p.z, tostring(b:IsOnGround()), b:GetVelocity():Length2D(), tostring(b.loco:IsStuck()), tostring(b.Recovering ~= nil),
		l and l.Key or "none", g and ("%.0f %.0f %.0f"):format(g.x, g.y, g.z) or "-",
		l and l.GoalAt and ("%.1f"):format(l.GoalAt) or "-", nxt, w and tostring(w.Chose) or "-", w and tostring(w.Orbit) or "-")
end
local function TrapSample(b)
	local w = b.Watched
	local t = Traps[b] or { Run = 0, Best = 0, Ring = {} }
	Traps[b] = t
	local line = TrapLine(b, w)
	t.Ring[#t.Ring + 1] = line
	if #t.Ring > TRAP_KEEP then table.remove(t.Ring, 1) end
	if t.Dumping and #TrapLog < TRAP_LINES then TrapLog[#TrapLog + 1] = "  " .. tostring(b) .. " " .. line end
	-- A goal well above or below a Body standing on the ground: logged, at most 20 samples a Body.
	local l = b.Legs
	local g = l and (l.Goal or l.Pos)
	if g and b:IsOnGround() and math.abs(g.z - b:GetPos().z) > 60 and (t.Off or 0) < 20 and #TrapLog < TRAP_LINES then
		t.Off = (t.Off or 0) + 1
		TrapLog[#TrapLog + 1] = "  " .. tostring(b) .. " goal off level: " .. line
	end
	if w and w.Chose and w.Chose:find("^Stuck") then
		if t.Run == 0 then t.From = b:GetPos() end
		t.Run = t.Run + 1
		if t.Run == TRAP_DUMP and not t.Dumped and #TrapLog < TRAP_LINES then
			t.Dumped, t.Dumping = true, true
			TrapLog[#TrapLog + 1] = "  " .. tostring(b) .. " stuck " .. TRAP_DUMP .. " samples; the samples before:"
			for _, l in ipairs(t.Ring) do TrapLog[#TrapLog + 1] = "  " .. tostring(b) .. " " .. l end
		end
		if t.Run > t.Best then
			t.Best, t.At, t.Pos = t.Run, t.From, b:GetPos()
			t.Gait = b.Legs and b.Legs.Key or "none"
			t.Speed = b:GetVelocity():Length2D()
			t.Goal = w.Goal
			t.Stuck = b.loco:IsStuck()
		end
	else
		t.Run = 0
		t.Dumping = false
	end
end

local function Sample()
	if phase == "settle" or phase == "done" then return end
	local bodies = ents.FindByClass("tw2_body")
	for _, b in ipairs(bodies) do
	TrapSample(b)
	for _, st in ipairs(Rows(b)) do
		st.N = st.N + 1
		local rec = b.Rec or b.PrevRec
		local w = rec and rec.Priority
		st.Survive = st.Survive + (w and w[1] or 0)
		st.Urgency = st.Urgency + (b.Urgency or 0)
		-- Competence: meaning to move (walking or running) but standing still.
		if b.Moving then
			st.Going = st.Going + 1
			if b:GetVelocity():Length2D() < 20 then
				st.Stalled = st.Stalled + 1
				-- Why: what the legs had at that moment.
				local r, why = b.Route, "mid-route"
				if b.Recovering then why = "recovering"
				elseif not r or not r.Path or not r.Path:IsValid() then why = "no route"
				elseif r.Path:GetCursorPosition() >= r.Path:GetLength() - 40 then why = "route end"
				elseif not b:IsOnGround() then why = "airborne" end
				local key = (b.Legs and b.Legs.Key:match("^[%a_]+") or "none") .. "/" .. why
				st.StallWhy[key] = (st.StallWhy[key] or 0) + 1
			end
		end
		local gait = b.Legs and b.Legs.Key:match("^[%a_]+") or "stay"
		st.Gait[gait] = (st.Gait[gait] or 0) + 1
		if w then
			local why = TW2.Core.Leading(w)
			st.Why[why] = (st.Why[why] or 0) + 1
			-- How often the mind held no need at its last thought, and how bored it was.
			if #(b.Needs or {}) == 0 then st.Empty = st.Empty + 1 end
			st.Bored = st.Bored + b.Meters.Boredom
		end
		local near = math.huge
		for _, o in ipairs(bodies) do
			if o ~= b then near = math.min(near, o:GetPos():Distance(b:GetPos())) end
		end
		if near < math.huge then st.Kin, st.KinN = st.Kin + near, st.KinN + 1 end
		local watchers = Watchers()
		if #watchers > 0 and phase == "hunt" then
			local near = math.huge
			for _, w in ipairs(watchers) do near = math.min(near, b:GetPos():Distance(w:GetPos())) end
			st.Dist = st.Dist + near
			local los = Los(b)
			if los then st.Los = st.Los + 1 end
			local s, hated = Exposure(b)
			if s > 0 then
				st.Seen, st.Share, st.ShareMax = st.Seen + 1, st.Share + s, math.max(st.ShareMax, s)
				if s >= 0.01 then st.Big = st.Big + 1 end
			end
			if hated then st.Hated = st.Hated + 1 end
			-- After a wound: how long until the hunter has no line to it.
			local at = woundAt[b]
			if at and not los then st.Break, st.BreakN = st.Break + (CurTime() - at), st.BreakN + 1 end
		end
	end
	if phase == "hunt" and woundAt[b] and not Los(b) then woundAt[b] = nil end
	end
end

local function Report()
	local out = { ("TW2 ant farm (%s hunters): %d Bodies, calm %d s, hunt %d s, after %d s; hunter view 100 deg, aim %.1f s, %d x %d dmg; speed x%.1f"):format(
		MODE, BODIES, CALM, HUNT, AFTER, AIM_HOLD, BURST, DAMAGE, 1 / (66 * engine.TickInterval())) }
	local names = { "calm", "hunt" }
	for _, label in ipairs({ "rebel", "combine", "citizen", "wounds 0", "wounds 1-2", "wounds 3+" }) do
		if stats["hunt " .. label] then names[#names + 1] = "hunt " .. label end
	end
	names[#names + 1] = "after"
	for _, name in ipairs(names) do
		local st = P(name)
		local n = math.max(st.N, 1)
		local gait, why = {}, {}
		for k, v in pairs(st.Gait) do gait[#gait + 1] = ("%s %.0f%%"):format(k, 100 * v / n) end
		for k, v in pairs(st.Why) do why[#why + 1] = ("%s %.0f%%"):format(k, 100 * v / n) end
		table.sort(gait) table.sort(why)
		out[#out + 1] = ("%s: samples %d; survive %.2f, urgency %.1f; nearest packmate %.0f u; top priority: %s; gait: %s"):format(
			name, st.N, st.Survive / n, st.Urgency / n, st.Kin / math.max(st.KinN, 1), table.concat(why, ", "), table.concat(gait, ", "))
		out[#out + 1] = ("  queue empty in %.1f%% of samples; boredom %.2f"):format(100 * st.Empty / n, st.Bored / n)
		if name:find("^hunt") then
			out[#out + 1] = ("  on the hunter's screen %.1f%% of samples (share when on it: mean %.4f, max %.4f; >= 1%% of the screen %.1f%%); hunter has a line to it %.1f%%; distance %.0f u"):format(
				100 * st.Seen / n, st.Share / math.max(st.Seen, 1), st.ShareMax, 100 * st.Big / n, 100 * st.Los / n, st.Dist / n)
			out[#out + 1] = ("  shots %d, hits %d; wounds %d (by quarter of the hunt %d %d %d %d), deaths %d; on the screen of a watcher that hates it %.1f%%; after a wound, line broken in %.1f s (n %d)"):format(
				st.Shots, st.Hits, st.Wounds, st.Q[1], st.Q[2], st.Q[3], st.Q[4], st.Deaths, 100 * st.Hated / n, st.Break / math.max(st.BreakN, 1), st.BreakN)
		else
			out[#out + 1] = ("  wounds %d, deaths %d"):format(st.Wounds, st.Deaths)
		end
	end
	local legRows = { "calm", "hunt", "after" }
	for _, name in ipairs({ "swapped calm", "swapped hunt", "swapped after" }) do
		if stats[name] then legRows[#legRows + 1] = name end
	end
	for _, name in ipairs(legRows) do
		local st = P(name)
		local why = {}
		for k, v in pairs(st.StallWhy) do why[#why + 1] = { k, v } end
		table.sort(why, function(a, b) return a[2] > b[2] end)
		for i, w in ipairs(why) do why[i] = w[1] .. " " .. w[2] end
		out[#out + 1] = ("legs %s: meaning to move %d samples, standing still in %.1f%% of them (%s)"):format(name, st.Going,
			100 * st.Stalled / math.max(st.Going, 1), table.concat(why, ", "))
	end
	local legs = TW2.Legs
	if legs then
		out[#out + 1] = ("legs: legs server time %.3f ms per Body per game second; plans %d, of them setting off backwards %d; for a new held move: plans %d, backwards %d"):format(
			1000 * legs.Spent / math.max(BODIES * CurTime(), 1), legs.Plans or 0, legs.Flips or 0, legs.NewPlans or 0, legs.NewFlips or 0)
		for s, label in ipairs({ "moving", "stuck" }) do
			local parts = {}
			for k, name in ipairs(legs.MOVE_NAMES) do
				local f = legs.MOVES[s][k]
				parts[k] = ("%s %d (%.2f s, n %d)"):format(name, legs.Uses[s][k], legs.Unstick[f] or 0, legs.Unstick[f .. "N"] or 0)
			end
			out[#out + 1] = ("watchdog when %s: %s"):format(label, table.concat(parts, ", "))
		end
		local l, sure, n = legs.Loss, 0, 0
		for b in pairs(TW2.Bodies) do
			if IsValid(b) and b.Judging then sure, n = sure + TW2.Core.Sure(b.Judging), n + 1 end
		end
		local nl, sum, worst = 0, 0, 0
		for _, v in pairs(legs.Links or {}) do nl, sum, worst = nl + 1, sum + v, math.max(worst, v) end
		out[#out + 1] = ("ground: %d stretches cost the legs time, %.1f s in all, the worst %.1f s; hard landings %d"):format(nl, sum, worst, TW2.FallWounds or 0)
		local links = {}
		for k, v in pairs(legs.Links or {}) do links[#links + 1] = { k, v } end
		table.sort(links, function(a, b) return a[2] > b[2] end)
		for i = 1, math.min(3, #links) do
			local k, v = links[i][1], links[i][2]
			local fa, ta = navmesh.GetNavAreaByID(math.floor(k / 65536)), navmesh.GetNavAreaByID(k % 65536)
			if IsValid(fa) and IsValid(ta) then
				out[#out + 1] = ("  dear stretch %.1f s: area %d (%s, %.0fx%.0f, attr %d) to %d (%s, %.0fx%.0f, attr %d), height change %.0f"):format(
					v, fa:GetID(), tostring(fa:GetCenter()), fa:GetSizeX(), fa:GetSizeY(), fa:GetAttributes(), ta:GetID(),
					tostring(ta:GetCenter()), ta:GetSizeX(), ta:GetSizeY(), ta:GetAttributes(),
					fa == ta and 0 or fa:ComputeAdjacentConnectionHeightChange(ta))
			end
		end
		if #TrapLog > 0 then
			out[#out + 1] = "trap log:"
			for _, l in ipairs(TrapLog) do out[#out + 1] = l end
		end
		for b, t in pairs(Traps) do
			if t.Best >= 5 then
				out[#out + 1] = ("  stuck run %s: %d samples from %s to %s, legs %s, speed %.0f, engine stuck %s, goal %s"):format(
					tostring(b), t.Best, tostring(t.At), tostring(t.Pos), t.Gait, t.Speed, tostring(t.Stuck), tostring(t.Goal))
			end
		end
		out[#out + 1] = ("switching: a new move costs the legs %.2f s (lost %.2f s a step after one, n %d; %.2f s keeping, n %d); bodies sure of their grades %.2f on average (n %d)"):format(
			legs.SwitchLoss(), l.Switch, l.SwitchN, l.Keep, l.KeepN, sure / math.max(n, 1), n)
	end
	out[#out + 1] = "timeline:"
	for _, s in ipairs(notes) do out[#out + 1] = "  " .. s end
	file.Write("tw2_antfarm.txt", table.concat(out, "\n"))
	print("[TW2Farm] done")
end

local huntAt = 0
hook.Add("EntityTakeDamage", "TW2Farm", function(ent, dmg)
	if ent:GetClass() ~= "tw2_body" or dmg:GetDamage() <= 0 then return end
	local q = math.Clamp(math.floor((CurTime() - huntAt) / (HUNT / 4)) + 1, 1, 4)
	local rows = Rows(ent)
	if phase == "hunt" then woundsOf[ent] = (woundsOf[ent] or 0) + 1 end
	for _, st in ipairs(rows) do
		st.Wounds = st.Wounds + 1
		if phase == "hunt" then st.Q[q] = st.Q[q] + 1 end
	end
	if not woundAt[ent] then woundAt[ent] = CurTime() end
	timer.Simple(0, function()
		if IsValid(ent) then Note(("Body %s hit, %d hp, %s"):format(ent.BodyId or "?", ent:Health(), ent.Doing or "?")) end
	end)
end)
hook.Add("EntityRemoved", "TW2Farm", function(ent)
	if ent:GetClass() == "tw2_body" and phase ~= "done" and (ent:Health() <= 0) and not dead[ent] then
		dead[ent] = true
		for _, st in ipairs(Rows(ent)) do st.Deaths = st.Deaths + 1 end
		Note(("Body %s died"):format(ent.BodyId or "?"))
	end
end)
hook.Add("OnNPCKilled", "TW2Farm", function(npc)
	if npc:GetClass() == "tw2_body" and not dead[npc] then
		dead[npc] = true
		for _, st in ipairs(Rows(npc)) do st.Deaths = st.Deaths + 1 end
		Note(("Body %s killed"):format(npc.BodyId or "?"))
	end
end)

-- NPC shots, counted once per volley.
hook.Add("EntityFireBullets", "TW2Farm", function(ent)
	if MODE == "npc" and phase == "hunt" and table.HasValue(npcs, ent) then P(phase).Shots = P(phase).Shots + 1 end
end)

hook.Add("InitPostEntity", "TW2Farm", function()
	game.SetTimeScale(1 / (66 * engine.TickInterval()))
	print(("[TW2Farm] tick %.4f s, time scale %.2f"):format(engine.TickInterval(), game.GetTimeScale()))
	timer.Simple(2, function()
		local spawn = ents.FindByClass("info_player_start")[1]
		origin = spawn and spawn:GetPos() or Vector(0, 0, 0)
		for i = 1, BODIES do
			local b = ents.Create("tw2_body")
			local a = i / BODIES * 2 * math.pi
			b:SetPos(origin + Vector(math.cos(a) * 120, math.sin(a) * 120, 10))
			if MODE == "npc" then
				local wear = WEAR[i % 2 == 1 and "rebel" or "combine"]
				b:SetModel(wear[math.ceil(i / 2) % #wear + 1])
			end
			b:Spawn()
		end
		hunter = player.CreateNextBot("Hunter")
		if IsValid(hunter) then
			hunter:StripWeapons()
			hunter:GodEnable()
			hunter:SetPos(origin + Vector(0, 0, -10000)) -- out of the world until the hunt
		else
			Note("could not create a bot player")
		end
		timer.Create("TW2FarmSample", SAMPLE, 0, Sample)
		local last = CurTime()
		hook.Add("Think", "TW2FarmHunt", function()
			local now = CurTime()
			Hunt(now - last)
			last = now
		end)
		local at = SETTLE
		timer.Simple(at, function()
			phase = "calm"
			local all = ents.FindByClass("tw2_body")
			local b = MODE == "npc" and all[#all]
			if IsValid(b) then
				b:SetModel(WEAR.rebel[1])
				b.FarmSwapped = true
				Note(("calm begins; Body %s now wears %s"):format(b.BodyId or "?", WEAR.rebel[1]))
			else
				Note("calm begins")
			end
		end)
		at = at + CALM
		timer.Simple(at, function()
			phase = "hunt"
			local far = navmesh.Find(origin, PATROL_R, 200, 200)
			huntAt = CurTime()
			if MODE == "npc" then
				for k, kind in ipairs(SQUAD) do
					local n = ents.Create(kind[1])
					n:SetPos(#far > 0 and far[(k * 7) % #far + 1]:GetCenter() + Vector(0, 0, 10) or origin + Vector(900, k * 60, 10))
					n:SetKeyValue("additionalequipment", kind[2])
					n:Spawn()
					n:Activate()
					npcs[#npcs + 1] = n
				end
				Note(("hunt begins: %d NPCs"):format(#npcs))
				-- Who hates whom, once the NPCs have settled in (relationships may be set a tick after a spawn).
				timer.Simple(1, function()
					local hates = {}
					for _, body in ipairs(ents.FindByClass("tw2_body")) do
						local h = 0
						for _, n in ipairs(npcs) do if IsValid(n) and n:Disposition(body) == D_HT then h = h + 1 end end
						hates[#hates + 1] = ("Body %s (%s) hated by %d of %d"):format(body.BodyId or "?", Label(body), h, #npcs)
					end
					Note(table.concat(hates, "; "))
					local armed = {}
					for _, n in ipairs(npcs) do
						if IsValid(n) then
							armed[#armed + 1] = ("%s proficiency %d look %s"):format(n:GetClass(), n:GetCurrentWeaponProficiency(),
								n.GetMaxLookDistance and ("%.0f"):format(n:GetMaxLookDistance()) or "?")
						end
					end
					Note(table.concat(armed, "; "))
					-- What each Body knows of them a little later: threats it places on a hostile NPC, and its urgency.
					timer.Simple(20, function()
						local know = {}
						for _, body in ipairs(ents.FindByClass("tw2_body")) do
							local on, hostile = 0, 0
							for _, g in ipairs(TW2.Act.Threats(body)) do
								if IsValid(g.Ent) and g.Ent:IsNPC() then on = on + 1 end
							end
							for _, n in ipairs(npcs) do if IsValid(n) and TW2.Judge.Hostile(body, n) then hostile = hostile + 1 end end
							know[#know + 1] = ("Body %s (%s): hostile NPCs %d, threats on NPCs %d, urgency %.1f, wounds %d"):format(body.BodyId or "?",
								Label(body), hostile, on, body.Urgency or 0, woundsOf[body] or 0)
						end
						Note(table.concat(know, "; "))
					end)
				end)
			else
				hunter:SetPos(#far > 0 and far[math.random(#far)]:GetCenter() or origin + Vector(900, 0, 0))
				Note(("hunt begins: hunter %.0f u from the pack"):format(hunter:GetPos():Distance(origin)))
			end
		end)
		for k = 1, 3 do
			timer.Simple(at + HUNT * k / 4, function()
				local alive = #ents.FindByClass("tw2_body")
				Note(("%d alive; %s"):format(alive, phase))
			end)
		end
		at = at + HUNT
		timer.Simple(at, function()
			phase = "after"
			hunter:SetPos(origin + Vector(0, 0, -10000))
			for _, n in ipairs(npcs) do if IsValid(n) then n:Remove() end end
			npcs = {}
			local hp = {}
			for _, b in ipairs(ents.FindByClass("tw2_body")) do hp[#hp + 1] = ("%s %.1f"):format(b.BodyId or "?", b.HP or b:Health()) end
			Note("health at the hunt's end: " .. table.concat(hp, ", "))
			Note(("hunt ends: %d alive"):format(#ents.FindByClass("tw2_body")))
		end)
		-- Health kits: one at the feet of every hurt Body near the end, and its health before and after.
		timer.Simple(at + AFTER - 8, function()
			local hp = {}
			for _, b in ipairs(ents.FindByClass("tw2_body")) do
				hp[#hp + 1] = ("%s %.1f"):format(b.BodyId or "?", b.HP or b:Health())
				if (b.HP or b:Health()) < b:GetMaxHealth() then
					local kit = ents.Create("item_healthkit")
					kit:SetPos(b:GetPos() + Vector(0, 0, 8))
					kit:Spawn()
				end
			end
			Note("health before kits: " .. table.concat(hp, ", "))
			timer.Simple(3, function()
				local after = {}
				for _, b in ipairs(ents.FindByClass("tw2_body")) do after[#after + 1] = ("%s %.1f"):format(b.BodyId or "?", b.HP or b:Health()) end
				Note(("health 3 s after kits: %s; kits left lying %d"):format(table.concat(after, ", "), #ents.FindByClass("item_healthkit")))
			end)
		end)
		at = at + AFTER
		timer.Simple(at, function()
			Report()
			phase = "done"
		end)
	end)
end)
