-- Headless probe: copied into a test server's addons as lua/autorun/server/tw2_probe.lua (never shipped).
-- Spawns Bodies and loose props near the player start, then hunts them with one kind of hunter per phase:
--   turret  - a hidden prop listed in TW2.Judge.Guns turns onto a Body it can see, holds AIM_HOLD s, fires a burst.
--   soldier - an npc_combine_s told to hate the Bodies; logs whether it lives, sees them, hates them, and targets them.
--             First half with the Bodies' FL_OBJECT flag removed, second half with it, to tell whether NPCs need it.
--   player  - a bot player with an SMG, steered like a person: turn onto a visible Body, hold AIM_HOLD s, fire.
-- The bot player is on the server, unarmed and godmoded, from the start: HL2 NPCs barely think with no player around.
-- Writes data/tw2_probe.txt: per phase, "sighted" senses by source kind, hits per aim, what Bodies chose in sights, lessons
-- by watching, deaths, and the cost per tick.
if not SERVER then return end
local BODIES, PROPS = 10, 8
local CALM, TURRET, SOLDIER, PLAYER = 60, 60, 0, 300
local AIM_HOLD, BURST, DAMAGE = 1.5, 3, 8
local PROP_MODELS = { "models/props_junk/watermelon01.mdl", "models/props_junk/cardboard_box004a.mdl",
	"models/props_c17/oildrum001.mdl", "models/props_junk/wood_crate001a.mdl" }
local IN_SIGHTS = 0.5 -- a reading counted as "in sights" by this probe (the Bodies never see this line)
-- Outputs done where it stands (take, push and use walk to their target first).
local STILL = { look = true, drop = true, stay = true, voice = true }
local ORDER = { "calm", "turret", "player, 1st third", "player, 2nd third", "player, 3rd third" }

local cost, ticks, startTick, phase = 0, 0, 0, "calm"
local stats, notes = {}, {}
local function Phase(name)
	stats[name] = stats[name] or { Acts = 0, Still = 0, Sighted = 0, SightedStill = 0, SightedKeys = {}, Aims = 0, Hits = 0,
		Deaths = 0, Felt = {}, Covered = 0, CoverOffered = 0, SightedCovered = 0, Wounds = 0, WoundsInSights = 0, Startles = 0, Steps = 0, Kept = 0, Away = 0, Why = {},
		PauseMax = 0, Strikes = 0, Cones = 0, Reaches = 0, Ruled = 0, RuledRun = 0, RuledRoutes = 0, RuledSeen = 0, Moves = {} }
	return stats[name]
end
local function Note(s) notes[#notes + 1] = ("[%s %.0f s] %s"):format(phase, CurTime(), s) end
local function Wrap(t, name)
	local f = t[name]
	t[name] = function(...)
		local s = SysTime()
		local a, b = f(...)
		cost = cost + (SysTime() - s)
		return a, b
	end
end
local origin, gun, soldier, hunter
local aim = { Target = nil, Since = 0, Fired = false }

local function Visible(from, b, skip)
	local tr = util.TraceLine({ start = from, endpos = b:WorldSpaceCenter(), filter = skip, mask = MASK_SHOT })
	return tr.Entity == b
end
local function PickVisible(from, skip)
	local seen = {}
	for _, b in ipairs(ents.FindByClass("tw2_body")) do if Visible(from, b, skip) then seen[#seen + 1] = b end end
	return seen[math.random(math.max(#seen, 1))]
end
-- Shared aim, hold, fire cycle; returns the direction to aim along, and whether to fire now.
local function Cycle(from, skip)
	local now, t = CurTime(), aim.Target
	if not IsValid(t) or (aim.Fired and now - aim.Since > AIM_HOLD + 2) or not Visible(from, t, skip) then
		aim.Target, aim.Since, aim.Fired = PickVisible(from, skip), now, false
		t = aim.Target
		if IsValid(t) then Phase(phase).Aims = Phase(phase).Aims + 1 end
	end
	if not IsValid(t) then return end
	local fire = not aim.Fired and now - aim.Since >= AIM_HOLD
	if fire then
		aim.Fired = true
		local hp, victim, ph = t:Health(), t, phase
		timer.Simple(0.3, function()
			if not IsValid(victim) or victim:Health() < hp then Phase(ph).Hits = Phase(ph).Hits + 1 end
		end)
	end
	return (t:WorldSpaceCenter() - from):GetNormalized(), fire
end

local function Turret()
	if phase ~= "turret" or not IsValid(gun) then return end
	local src = gun:GetPos()
	local dir, fire = Cycle(src, gun)
	if not dir then return end
	gun:SetAngles(dir:Angle())
	if fire then
		gun:FireBullets({ Src = src, Dir = dir, Spread = Vector(0.03, 0.03, 0), Num = BURST, Damage = DAMAGE, Attacker = gun, Tracer = 1 })
	end
end

-- The bot player: aim and trigger come from the usercmd, as they would from a person.
local wantAngles, fireUntil = nil, 0
hook.Add("StartCommand", "TW2Probe", function(ply, cmd)
	if ply ~= hunter then return end
	cmd:ClearMovement()
	cmd:ClearButtons()
	if not phase:find("^player") or not wantAngles then return end
	cmd:SetViewAngles(wantAngles)
	if CurTime() < fireUntil then cmd:SetButtons(IN_ATTACK) end
end)
local function Player()
	if not phase:find("^player") or not IsValid(hunter) or not hunter:Alive() then return end
	local from = hunter:EyePos()
	local dir, fire = Cycle(from, hunter)
	if not dir then wantAngles = nil return end
	wantAngles = dir:Angle()
	hunter:SetEyeAngles(wantAngles)
	if fire then fireUntil = CurTime() + 0.3 end
end

local function Soldier()
	if not phase:find("^soldier") or not IsValid(soldier) then return end
	local bodies = ents.FindByClass("tw2_body")
	local seen, hated, near = 0, 0, nil
	for _, b in ipairs(bodies) do
		soldier:AddEntityRelationship(b, D_HT, 99)
		if soldier:Disposition(b) == D_HT then hated = hated + 1 end
		if soldier:Visible(b) then
			seen = seen + 1
			if not near or b:GetPos():DistToSqr(soldier:GetPos()) < near:GetPos():DistToSqr(soldier:GetPos()) then near = b end
		end
	end
	local e = soldier:GetEnemy()
	if IsValid(e) and e:GetClass() == "tw2_body" then Phase(phase).Aims = Phase(phase).Aims + 1 end
	if math.floor(CurTime()) % 10 == 0 then
		Note(("soldier hp %d, hates %d/%d, sees %d, enemy %s, schedule %s"):format(soldier:Health(), hated, #bodies, seen,
			IsValid(e) and e:GetClass() or "none", tostring(soldier:GetCurrentSchedule())))
	end
end

local function Snapshot()
	local rows = {}
	for _, b in ipairs(ents.FindByClass("tw2_body")) do
		local m = b.Meters
		local hm = IsValid(hunter) and b.Models and b.Models[hunter]
		local peers, n = 0, 0
		for e, mm in pairs(b.Models or {}) do
			if IsValid(e) and e:GetClass() == "tw2_body" then peers, n = peers + (mm.Align or 0), n + 1 end
		end
		rows[#rows + 1] = ("  Body %d: hp %d, boredom %.2f, urgency %.0f; hunter %s; other Bodies: %d modeled, mean alignment %.2f; %s"):format(
			b.BodyId, b:Health(), m.Boredom or 0, b.Urgency or 0,
			hm and ("alignment %.2f, wants me near %.2f, gaze %.2f, seen %d"):format(hm.Align or 0, hm.W[1], hm.Gaze, hm.Seen) or "not modeled",
			n, n > 0 and peers / n or 0, b:GetNW2String("TW2State", ""))
	end
	if IsValid(hunter) then
		local sum, n = 0, 0
		for _, b in ipairs(ents.FindByClass("tw2_body")) do sum, n = sum + b:GetPos():Distance(hunter:GetPos()), n + 1 end
		rows[#rows + 1] = ("  mean distance from the hunter %.0f"):format(n > 0 and sum / n or 0)
	end
	Phase(phase).Snap = table.concat(rows, "\n")
end

local function Begin(name)
	Snapshot()
	phase = name
	aim.Target = nil
	Note(("phase starts, %d Bodies alive"):format(#ents.FindByClass("tw2_body")))
end

-- Game speed: data/tw2_probe_speed.txt holds a multiplier S (default 1). Start the server at tickrate 66 x S: the game
-- is slowed by S again (game.SetTimeScale), so every tick is the usual 1/66 s of game time and the run is the same as
-- at x1, only S times sooner, as far as the server keeps up. (host_timescale does not speed up a dedicated server.)
-- The speed comes from the tickrate itself; the file only says what was asked, for the report.
local SPEED = math.max(tonumber(file.Read("tw2_probe_speed.txt", "DATA") or "") or 1, 0.1)
local realStart
hook.Add("InitPostEntity", "TW2Probe", function()
	game.SetTimeScale(1 / (66 * engine.TickInterval()))
	print(("[TW2Probe] speed x%g: tick %.4f s, time scale %.2f"):format(SPEED, engine.TickInterval(), game.GetTimeScale()))
	realStart = SysTime()
	timer.Simple(5, function()
		local t = scripted_ents.GetStored("tw2_body").t
		local event = t.Event
		t.Event = function(me, ...)
			if not me.Urgent then Phase(phase).Startles = Phase(phase).Startles + 1 end
			return event(me, ...)
		end
		Wrap(t, "Think")
		Wrap(t, "BehaveUpdate")
		local C = TW2.Core.CONTEXT_INDEX
		local step = t.Step
		t.Step = function(me, now)
			step(me, now)
			local st = Phase(phase)
			st.Steps = st.Steps + 1
			local last = me.Steps[1]
			if last and last.Held then st.Kept = st.Kept + 1 end
			if last and last.Why then st.Why[last.Why] = (st.Why[last.Why] or 0) + 1 end
			if me.Legs and me.Legs.Way then st.Away = st.Away + 1 end
			local mv = me.Legs and (me.Legs.Way and "speed" or "precision") or "still"
			st.Moves[mv] = (st.Moves[mv] or 0) + 1
			-- Where it stands while a wound is remembered: how open, how seen, and whether it runs.
			if #TW2.Core.Recall(me.Steps, "harm") > 0 then
				st.Ruled = st.Ruled + 1
				if me.Legs and me.Legs.Key:find("^run") then st.RuledRun = st.RuledRun + 1 end
				st.RuledRoutes = st.RuledRoutes + TW2.Act.Routes(me:GetPos())
				st.RuledSeen = st.RuledSeen + TW2.Act.Exposure(me)
			end
		end
		local run = TW2.Act.Start
		TW2.Act.Start = function(me, c)
			local st = Phase(phase)
			local still = STILL[c.Key:match("^(%a+)")]
			st.Acts = st.Acts + 1
			if still then st.Still = st.Still + 1 end
			if c.X[C.sighted] >= IN_SIGHTS then
				st.Sighted = st.Sighted + 1
				if c.X[C.covered] >= 0.5 and c.Key:find(":spot") then st.Covered = st.Covered + 1 end
				if still then st.SightedStill = st.SightedStill + 1 end
				local k = c.Key:gsub(":.*", "") .. (c.X[C.sighting] >= IN_SIGHTS and "@aimer" or "")
				st.SightedKeys[k] = (st.SightedKeys[k] or 0) + 1
			end
			return run(me, c)
		end
		local hurt = TW2.Core.Hurt
		TW2.Core.Hurt = function(mind, key, x, harm)
			local st = Phase(phase)
			st.Wounds = st.Wounds + 1
			if x[C.sighted] >= IN_SIGHTS then st.WoundsInSights = st.WoundsInSights + 1 end
			return hurt(mind, key, x, harm)
		end
		local pause = t.Pause
		t.Pause = function(me)
			local p = pause(me)
			local st = Phase(phase)
			st.PauseMax = math.max(st.PauseMax, p)
			return p
		end
		-- Beliefs: every strike measured against what a Body believes of the striker, and what grew.
		local surprise = TW2.Core.Surprise
		TW2.Core.Surprise = function(...)
			local grew = surprise(...)
			local st = Phase(phase)
			st.Strikes = st.Strikes + 1
			if grew == "cone" then st.Cones = st.Cones + 1 elseif grew == "reach" then st.Reaches = st.Reaches + 1 end
			return grew
		end
		local perceive = TW2.Act.Perceive
		TW2.Act.Perceive = function(me)
			local cands = perceive(me)
			local first = cands[#cands]
			if first and first.X[C.sighted] >= IN_SIGHTS and first.X[C.covered] >= 0.5 then Phase(phase).SightedCovered = Phase(phase).SightedCovered + 1 end
			for _, c in ipairs(cands) do
				if c.X[C.sighted] >= IN_SIGHTS and c.X[C.covered] >= 0.5 and c.Key:find(":spot") then Phase(phase).CoverOffered = Phase(phase).CoverOffered + 1 break end
			end
			return cands
		end
		local sense = TW2.Judge.Sense
		TW2.Judge.Sense = function(me, kind, mag, source)
			if kind == "sighted" then
				local by = IsValid(source) and (source:IsPlayer() and "player" or source:GetClass()) or "?"
				local felt = Phase(phase).Felt
				felt[by] = (felt[by] or 0) + 1
			end
			return sense(me, kind, mag, source)
		end
		hook.Add("OnNPCKilled", "TW2Probe", function(v) if v:GetClass() == "tw2_body" then Phase(phase).Deaths = Phase(phase).Deaths + 1 end end)
		local sp = ents.FindByClass("info_player_start")[1]
		origin = sp and sp:GetPos() or Vector(0, 0, 0)
		print("[TW2Probe] origin", origin, "navmesh", navmesh.IsLoaded())
		for i = 1, PROPS do
			local p = ents.Create("prop_physics")
			p:SetModel(PROP_MODELS[(i - 1) % #PROP_MODELS + 1])
			p:SetPos(origin + Vector(math.random(-400, 400), math.random(-400, 400), 40))
			p:Spawn()
		end
		for i = 1, BODIES do
			local b = ents.Create("tw2_body")
			b:SetPos(origin + Vector((i - 1) % 5 * 70 - 140, 150 + math.floor((i - 1) / 5) * 70, 10))
			b:Spawn()
		end
		timer.Simple(1, function()
			local phys, acf = 0, {}
			for _, b in ipairs(ents.FindByClass("tw2_body")) do
				if IsValid(b:GetPhysicsObject()) then phys = phys + 1 end
				local kind = ACF and ACF.Check and tostring(ACF.Check(b)) or "no ACF"
				acf[kind] = (acf[kind] or 0) + 1
			end
			local parts = {}
			for k, n in pairs(acf) do parts[#parts + 1] = k .. " " .. n end
			Note(("physics objects %d of %d; ACF.Check: %s"):format(phys, #ents.FindByClass("tw2_body"), table.concat(parts, ", ")))
		end)
		gun = ents.Create("prop_physics")
		gun:SetModel("models/props_junk/popcan01a.mdl")
		gun:SetPos(origin + Vector(0, -300, 120))
		gun:Spawn()
		gun:SetNoDraw(true)
		gun:SetCollisionGroup(COLLISION_GROUP_WORLD)
		gun:GetPhysicsObject():EnableMotion(false)
		hunter = player.CreateNextBot("Hunter")
		if IsValid(hunter) then
			hunter:SetPos(origin + Vector(0, -300, 10))
			hunter:StripWeapons()
			hunter:GodEnable()
		else
			Note("could not create a bot player")
		end
		timer.Create("TW2ProbeHunt", 0.1, 0, function() Turret() Player() end)
		timer.Create("TW2ProbeSoldier", 1, 0, Soldier)
		startTick = engine.TickCount()
	end)
	local at = 5 + CALM
	timer.Simple(at, function()
		Begin("turret")
		TW2.Judge.Guns[gun] = true
	end)
	at = at + TURRET
	timer.Simple(at, function()
		TW2.Judge.Guns[gun] = nil
		gun:Remove()
		if SOLDIER <= 0 then return end
		Begin("soldier, flag off")
		for _, b in ipairs(ents.FindByClass("tw2_body")) do b:RemoveFlags(FL_OBJECT) end
		soldier = ents.Create("npc_combine_s")
		soldier:SetPos(origin + Vector(-400, -400, 10))
		soldier:SetKeyValue("additionalequipment", "weapon_smg1")
		soldier:Spawn()
		if IsValid(hunter) then soldier:AddEntityRelationship(hunter, D_LI, 99) end
	end)
	if SOLDIER > 0 then timer.Simple(at + SOLDIER / 2, function()
		Begin("soldier, flag on")
		for _, b in ipairs(ents.FindByClass("tw2_body")) do b:AddFlags(FL_OBJECT) end
	end) end
	at = at + SOLDIER
	timer.Simple(at, function()
		if IsValid(soldier) then soldier:Remove() end
		Begin("player, 1st third")
		if not IsValid(hunter) then return end
		hunter:Give("weapon_smg1")
		hunter:GiveAmmo(999, "SMG1", true)
		hunter:SelectWeapon("weapon_smg1")
		Note(("bot player %s with %s"):format(hunter:Nick(), IsValid(hunter:GetActiveWeapon()) and hunter:GetActiveWeapon():GetClass() or "no weapon"))
	end)
	timer.Simple(at + PLAYER / 3, function() Begin("player, 2nd third") end)
	timer.Simple(at + PLAYER * 2 / 3, function() Begin("player, 3rd third") end)
	at = at + PLAYER
	timer.Simple(at, function()
		Snapshot()
		ticks = engine.TickCount() - startTick
		local real = SysTime() - realStart
		local out = { ("speed x%g asked; %.0f s game in %.0f s real (x%.1f achieved)"):format(SPEED, CurTime(), real, CurTime() / math.max(real, 1e-3)),
			("bodies %d; calm %d s, turret %d s, soldier %d s, player %d s; aim %.1f s then fire; %d ticks"):format(
			BODIES, CALM, TURRET, SOLDIER, PLAYER, AIM_HOLD, ticks) }
		for _, name in ipairs(ORDER) do
			local st = Phase(name)
			local keys, felt = {}, {}
			for k, n in pairs(st.SightedKeys) do keys[#keys + 1] = { k, n } end
			table.sort(keys, function(a, b) return a[2] > b[2] end)
			local top = {}
			for i = 1, math.min(6, #keys) do top[i] = keys[i][1] .. "x" .. keys[i][2] end
			for k, n in pairs(st.Felt) do felt[#felt + 1] = k .. " " .. n end
			local why = {}
			for k, n in pairs(st.Why) do why[#why + 1] = k .. " " .. n end
			out[#out + 1] = ("%s: %d steps, %.0f%% kept what was held (switched because: %s), %.0f%% with legs set off down a way (legs: speed %d, precision %d, still %d); while a wound was remembered (%d steps, running in %d) it stood with %.2f ways out, %.2f seen;"):format(
				name, st.Steps, 100 * st.Kept / math.max(st.Steps, 1), table.concat(why, ", "), 100 * st.Away / math.max(st.Steps, 1),
				st.Moves.speed or 0, st.Moves.precision or 0, st.Moves.still or 0, st.Ruled, st.RuledRun, st.RuledRoutes / math.max(st.Ruled, 1), st.RuledSeen / math.max(st.Ruled, 1))
			out[#out + 1] = ("  %s: %d switches; standing-still %.0f%% overall, %.0f%% of %d chosen in sights; aims %d, hits %d (%.0f%%); deaths %d; wounds learned %d (%d in sights); covered spot chosen %d of %d times in sights (offered in %d choices; in sights yet itself covered %d); startles %d; sighted felt from: %s"):format(
				name, st.Acts, 100 * st.Still / math.max(st.Acts, 1), 100 * st.SightedStill / math.max(st.Sighted, 1), st.Sighted,
				st.Aims, st.Hits, 100 * st.Hits / math.max(st.Aims, 1), st.Deaths, st.Wounds, st.WoundsInSights, st.Covered, st.Sighted, st.CoverOffered, st.SightedCovered, st.Startles, #felt > 0 and table.concat(felt, ", ") or "nothing")
			out[#out + 1] = "  chosen in sights: " .. table.concat(top, ", ")
		out[#out + 1] = ("  beliefs: %d strikes measured, %d grew a cone, %d grew a reach; longest wait between steps %.2f s"):format(
			st.Strikes, st.Cones, st.Reaches, st.PauseMax)
			out[#out + 1] = st.Snap or ""
		end
		-- What the Bodies came to believe of each striker: the widest cone and reach any of them holds.
		local held = {}
		for _, b in ipairs(ents.FindByClass("tw2_body")) do
			for e, m in pairs(b.Models or {}) do
				if IsValid(e) and m.Sensors and not TW2.Bodies[e] then
					local k = e:GetClass()
					local h = held[k] or { Cone = 0, Yaw = 0, N = 0 }
					h.Cone, h.Yaw, h.N = math.max(h.Cone, m.Sensors.Cone), math.max(h.Yaw, m.Sensors.Yaw), h.N + 1
					held[k] = h
				end
			end
		end
		local beliefs = {}
		for k, h in pairs(held) do beliefs[#beliefs + 1] = ("%s: cone up to %.0f, reach up to %.0f (%d beliefs)"):format(k, h.Cone, h.Yaw, h.N) end
		out[#out + 1] = "believed of others: " .. (#beliefs > 0 and table.concat(beliefs, "; ") or "nothing")
		local alive = #ents.FindByClass("tw2_body")
		out[#out + 1] = ("alive %d; cost: %.1f us per living body per tick"):format(alive, cost / math.max(ticks, 1) / math.max(alive, 1) * 1e6)
		out[#out + 1] = "notes:\n" .. table.concat(notes, "\n")
		file.Write("tw2_probe.txt", table.concat(out, "\n"))
		print("[TW2Probe] DONE\n" .. table.concat(out, "\n"))
	end)
end)
