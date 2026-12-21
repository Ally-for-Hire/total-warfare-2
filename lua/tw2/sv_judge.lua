-- The Judge: rates each step a Body takes by the net change it made, in Garry's Mod, to the world and to others of its
-- kind (Core.Verdict). World: every prop or device it touched (pushed, carried, dropped, used) is marked, and at the end
-- of the step counts for how far it now is, by mass, from where it was at the start (Core.Moved): there and back again
-- is nothing. Kin: what other Bodies felt of it (its voice, as each heard it, dulled by how often they heard it; its
-- touch) and every time another Body changed what it does to aim at it. Harm it did to its own kind counts against it.
--   Senses: gunfire, rounds passing close, blasts, violence, deaths, voices, being touched, a light in its face,
--   something rushing at it, and wounds. Felt any time, read once a second (Sample): they are warnings and change, never
--   wanted in themselves.
-- The Body is told only verdicts, the change it saw, and how alarming the moment was.
local Core = TW2.Core
local Judge = TW2.Judge or {}
TW2.Judge = Judge
TW2.Bodies = TW2.Bodies or {} -- [body] = true, kept by tw2_body.lua

local F = Core.FEATURE_INDEX
local CELL, COMPANY_R, NEAR_R = 256, 250, 400
local ROOF_H, SKY_H, WATCH_R, WATCH_DOT, LIGHT_R, LIGHT_DOT = 400, 6000, 2000, 0.95, 1200, 0.97
-- A thing it touched stays marked as its doing for MARK_S after the touch (a push lands later); a device's mass, when it
-- has no physics, is taken as DEVICE_KG. KIN_AIMED: what one other Body turning its doing toward it counts as. Guesses.
local MARK_S, DEVICE_KG, KIN_AIMED = 3, 30, 0.5
local RUSH_SPEED = 350
local HEAR_GUN, MISS_R, HEAR_BLAST, SEE_VIOLENCE, SEE_DEATH, HEAR_VOICE = 2500, 120, 2000, 1200, 1500, 800
-- How alarming each sense is: alarms mark danger and keep the body in control; every sense is also weighed by the
-- Want. Senses this alarming or more interrupt what the Body is doing (after its reaction time).
local ALARM = { hurt = 1, sighted = 0.6, nearmiss = 0.8, blast = 0.9, gunfire = 0.4, death = 0.7, violence = 0.5, rush = 0.5, lit = 0.2 }
local STARTLE = 0.35
local Out = {}
local Tr = { mask = MASK_SOLID, output = Out }

local function Living(e) return IsValid(e) and (e:IsPlayer() or e:IsNPC() or e:IsNextBot()) and e:Health() > 0 end
Judge.Living = Living
-- Bodies are all friends: another Body is never a threat, its gaze never an enemy's eyes, its rush never an alarm.
local function Kin(e) return TW2.Bodies[e] == true end
Judge.Kin = Kin

--- Whether e is hostile to me, as a fact the Body is given, not learned: never its kind; an NPC when its own
--- relationship to me is hate (D_HT, set from the model the Body wears, sv_factions.lua); a player by
--- tw2_player_hostile; anything else never.
function Judge.Hostile(me, e)
	if not IsValid(e) or e == me or Kin(e) then return false end
	if e:IsNPC() then return e:Disposition(me) == D_HT end
	if e:IsPlayer() then return TW2.CV.PlayerHostile:GetBool() end
	return false
end

--- Loose physics props: not frozen, not part of a contraption.
function Judge.LooseProp(e, maxMass)
	if not IsValid(e) or e:GetClass() ~= "prop_physics" or IsValid(e:GetParent()) then return false end
	local phys = e:GetPhysicsObject()
	if not IsValid(phys) or not phys:IsMotionEnabled() or phys:GetMass() > maxMass then return false end
	return not constraint.HasConstraints(e)
end

function Judge.CellKey(p) return math.floor(p.x / CELL) .. "," .. math.floor(p.y / CELL) .. "," .. math.floor(p.z / CELL) end
local CellKey = Judge.CellKey

-- What is overhead: "roof", "sky" or nil.
local function Overhead(pos)
	Tr.start, Tr.endpos, Tr.filter = pos + Vector(0, 0, 70), pos + Vector(0, 0, SKY_H), nil
	util.TraceLine(Tr)
	if Out.HitSky then return "sky" end
	if Out.Hit and Out.Fraction * SKY_H < ROOF_H then return "roof" end
end
Judge.Overhead = Overhead

-- Players looking at the Body, and one shining a flashlight in its face.
local function Eyes(pos)
	local head, watched, lit = pos + Vector(0, 0, 60), false, nil
	for _, ply in ipairs(player.GetAll()) do
		local eye = ply:EyePos()
		local d2 = eye:DistToSqr(head)
		if d2 < WATCH_R * WATCH_R then
			local to = head - eye
			to:Normalize()
			local dot = to:Dot(ply:GetAimVector())
			if dot > WATCH_DOT then watched = true end
			if dot > LIGHT_DOT and d2 < LIGHT_R * LIGHT_R and ply:FlashlightIsOn() then lit = ply end
		end
	end
	return watched, lit
end

-- Senses ----------------------------------------------------------------------------------------------------------------

--- The world does something to a Body: kind is one of Core.SENSES, magnitude 0..1, source the entity it came from.
--- Felt at the next Sample (the strongest of each kind that second); an alarming one also makes it re-decide.
-- Senses that come by ear leave the place they came from in mind: somewhere it can look toward, or go to or from.
local AUDIBLE = { gunfire = true, nearmiss = true, blast = true, voice = true, violence = true, death = true, hurt = true }

function Judge.Sense(me, kind, magnitude, source)
	if magnitude <= 0 or not IsValid(me) then return end
	-- Its own wound tells it only the direction the round came from (tw2_body OnInjured), not where the shooter is.
	if AUDIBLE[kind] and kind ~= "hurt" and IsValid(source) and source ~= me and me.Steps then
		Core.Remember(me.Steps, "heard", { Pos = source:GetPos(), Kind = kind }, source)
	end
	me.Pending = me.Pending or {}
	local p = me.Pending[kind]
	if not p or magnitude > p.Mag then me.Pending[kind] = { Mag = math.min(magnitude, 1), Source = source } end
	if (ALARM[kind] or 0) * magnitude >= STARTLE and me.Event then me:Event() end
end

local function Around(pos, r, fn)
	local r2 = r * r
	for body in pairs(TW2.Bodies) do
		if IsValid(body) then
			local d2 = body:GetPos():DistToSqr(pos)
			if d2 < r2 then fn(body, math.sqrt(d2)) end
		else
			TW2.Bodies[body] = nil
		end
	end
end


hook.Add("EntityFireBullets", "TW2_Senses", function(ent, data)
	if next(TW2.Bodies) == nil or not data.Src or not data.Dir then return end
	local who = IsValid(data.Attacker) and data.Attacker or ent
	local src, dir = data.Src, data.Dir:GetNormalized()
	Around(src, HEAR_GUN, function(body, d)
		if body == who or body == ent then return end
		Judge.Sense(body, "gunfire", 1 - d / HEAR_GUN, who)
		local rel = body:GetPos() + Vector(0, 0, 50) - src
		local along = rel:Dot(dir)
		if along > 0 then
			local miss = (rel - dir * along):Length()
			if miss < MISS_R then Judge.Sense(body, "nearmiss", 1 - miss / MISS_R, who) end
		end
	end)
end)

-- What a Body did to another: whose doing damage is (the Body itself, or a thing it moved lately), and the Body it
-- landed on. Harm to its own kind counts against it in the step it is in.
local function Doer(dmg)
	local a = dmg:GetAttacker()
	if IsValid(a) and TW2.Bodies[a] then return a end
	for _, e in ipairs({ dmg:GetInflictor(), a }) do
		if IsValid(e) and IsValid(e.TW2Mover) and CurTime() - (e.TW2MovedAt or -1e9) < MARK_S then return e.TW2Mover end
	end
end

hook.Add("EntityTakeDamage", "TW2_Senses", function(target, dmg)
	if next(TW2.Bodies) == nil then return end
	if TW2.Bodies[target] then
		local by = Doer(dmg)
		if by and by ~= target and by.Rec then by.Rec.KinHarm = (by.Rec.KinHarm or 0) + dmg:GetDamage() / 100 end
	end
	local attacker = dmg:GetAttacker()
	-- The one struck, and every Body that saw it struck, measure the strike against what they believe of the striker.
	local striker = Judge.Striker(dmg)
	if striker and Living(target) then
		local at = target:WorldSpaceCenter()
		if TW2.Bodies[target] then Judge.Surprise(target, striker, at) end
		Around(target:GetPos(), SEE_VIOLENCE, function(body)
			if body ~= target and body ~= striker and Judge.Sees(body, target) then Judge.Surprise(body, striker, at) end
		end)
	end
	if dmg:IsDamageType(DMG_BLAST) then
		local pos = dmg:GetDamagePosition()
		if pos:IsZero() then pos = target:GetPos() end
		Around(pos, HEAR_BLAST, function(body, d) Judge.Sense(body, "blast", 1 - d / HEAR_BLAST, attacker) end)
	end
	if Living(target) then
		Around(target:GetPos(), SEE_VIOLENCE, function(body, d)
			if body ~= target and body ~= attacker then
				Judge.Sense(body, "violence", 1 - d / SEE_VIOLENCE, attacker)
			end
		end)
	end
end)

local function Died(victim, attacker)
	if next(TW2.Bodies) == nil or not IsValid(victim) then return end
	Around(victim:GetPos(), SEE_DEATH, function(body, d)
		if body ~= victim then
			Judge.Sense(body, "death", 1 - d / SEE_DEATH, attacker)
		end
	end)
end
hook.Add("OnNPCKilled", "TW2_Senses", function(victim, attacker) Died(victim, attacker) end)
hook.Add("PlayerDeath", "TW2_Senses", function(victim, _, attacker) Died(victim, attacker) end)

--- A Body spoke: the others near hear it, each as loud as it reaches them, every time (friends never tire of each
--- other). What they felt of it is change it made to its kind (spoken: a word, not a cry of pain).
function Judge.Voice(me, spoken)
	Around(me:GetPos(), HEAR_VOICE, function(body, d)
		if body ~= me then
			local felt = 1 - d / HEAR_VOICE
			Judge.Sense(body, "voice", felt, me)
			body.JudgeHeard = (body.JudgeHeard or 0) + felt
			me.JudgeHeardBy = (me.JudgeHeardBy or 0) + felt
			if spoken and me.Rec then me.Rec.Kin = me.Rec.Kin + felt end
		end
	end)
end

--- A being touched a Body: if it was another Body, what this one felt of it is change made to its kind.
function Judge.Touched(me, by)
	local recalled, into = Core.Habit(me.Steps)
	local felt = Core.Felt(recalled, "touched", 1, into)
	Judge.Sense(me, "touched", felt, by)
	if IsValid(by) and TW2.Bodies[by] and by.Rec then by.Rec.Kin = by.Rec.Kin + felt end
end

--- Another Body turned what it does toward this one (went to it, away from it, looked at it): change made to its kind.
function Judge.Reacted(to, by)
	if IsValid(to) and to ~= by and TW2.Bodies[to] and to.Rec then to.Rec.Kin = to.Rec.Kin + KIN_AIMED end
end

--- A Body touched a thing (pushed, carried, dropped, used it): it is marked as its doing, from where it was before the
--- touch if it is not marked yet in this step.
function Judge.Mark(me, ent)
	local rec = me.Rec
	if not rec or not IsValid(ent) then return end
	ent.TW2Mover, ent.TW2MovedAt = me, CurTime()
	if rec.Marks[ent] then return end
	local phys = ent:GetPhysicsObject()
	rec.Marks[ent] = { Pos = ent:GetPos(), Ang = ent:GetAngles(), Kg = IsValid(phys) and phys:GetMass() or DEVICE_KG }
end

-- Being looked at. A Body knows seeing only as its own sensors do it (Core.NewSensors), so it reads every gaze it can
-- see as if it were its own: the same cone, the same head limits. Each thing gets the capability it shows: beings look
-- along their eyes and their body is the base their head turns from; guns look along their barrels (acf_gun from its
-- muzzle attachment along its forward axis, ACF-3 acf_gun/init.lua; anything a mod lists in TW2.Judge.Guns along its
-- forward axis), and the barrel is all they show, so it is their base too. Nothing says which gazes matter: that is
-- learned. The gazes are gathered once a second for all Bodies.
local VIEW_RANGE = 5000
local KEEP = 0.02 -- readings below this are dropped from the list (they are noise, not a judgement)
local CHEST = Vector(0, 0, 50)
Judge.Guns = Judge.Guns or setmetatable({}, { __mode = "k" }) -- [ent] = true
local Gazes = {}
local function Gather()
	Gazes = {}
	if next(TW2.Bodies) == nil then return end
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then Gazes[#Gazes + 1] = ply end
	end
	for _, npc in ipairs(ents.FindByClass("npc_*")) do
		if Judge.Living(npc) then Gazes[#Gazes + 1] = npc end
	end
	for body in pairs(TW2.Bodies) do
		if IsValid(body) then Gazes[#Gazes + 1] = body end
	end
	for _, gun in ipairs(ents.FindByClass("acf_gun")) do Gazes[#Gazes + 1] = gun end
	for gun in pairs(Judge.Guns) do
		if IsValid(gun) then Gazes[#Gazes + 1] = gun end
	end
end
timer.Create("TW2_Gazes", 1, 0, Gather)

local HEAD = Vector(0, 0, 64)
--- Where ent looks from and along, and the base its gaze turns from: for a Body its head on its body; for other beings
--- their eyes on their body; for guns the barrel, which is also all the base they show.
function Judge.Facing(ent)
	if ent.Sensors then
		local a = ent:GetAngles()
		local base = Angle(0, a.y, 0)
		return ent:GetPos() + HEAD, Angle(ent.HeadPitch or 0, a.y + (ent.HeadYaw or 0), 0):Forward(), base:Forward()
	end
	if ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() then
		return ent:EyePos(), ent:EyeAngles():Forward(), Angle(0, ent:GetAngles().y, 0):Forward()
	end
	local dir = ent:GetForward()
	return ent.Muzzle and ent:LocalToWorld(ent.Muzzle) or ent:WorldSpaceCenter(), dir, dir
end

--- What me believes ent can see with: the sensors me first gave it (its own, Core.Believe), grown by every surprise
--- (Judge.Surprise); its own sensors for anything it has no belief about yet.
function Judge.Belief(me, ent)
	local m = me.Models and me.Models[ent]
	return m and m.Sensors or me.Sensors
end

--- How much me expects to be in ent's gaze if it stood at pos, and how much in what ent could bring into view by
--- turning as far as me believes it can.
function Judge.InView(me, ent, pos)
	local from, dir, base = Judge.Facing(ent)
	local at = pos + CHEST
	local b = Judge.Belief(me, ent)
	return Core.InView(from, dir, at, b.Cone), Core.Exposed(from, base, at, b)
end

--- How clearly me sees a point now, through its own gaze (0 behind it).
function Judge.Clarity(me, point)
	local from, dir = Judge.Facing(me)
	return Core.InView(from, dir, point, me.Sensors.Cone)
end

local EYE = Vector(0, 0, 64)
--- Whether the Body can see ent (or something right by it: a gun on a hull is seen by its hull).
function Judge.Sees(me, ent)
	local target = ent:WorldSpaceCenter()
	Tr.start, Tr.endpos, Tr.filter = me:GetPos() + EYE, target, me
	util.TraceLine(Tr)
	return not Out.Hit or Out.Entity == ent or Out.HitPos:DistToSqr(target) < 100 * 100
end

-- How much it expects to be looked at now, from the gazes it can see itself: me.SightedBy = { [ent] = reading },
-- me.Sighted the strongest, me.Exposed the strongest reading of what they could turn to see. What it feels (the
-- sense "sighted") is how much that expectation rose since the last look: a gaze turning onto it. A gaze on it that is
-- not its kind's is remembered in the step it lives (Core.Remember): where it was when last seen.
local SIGHTED_MIN = 0.1 -- how much it must expect to be looked at to remember the gaze
local function Sights(me, pos)
	local best, most, now, before = 0, 0, {}, me.SightedBy or {}
	local rise, riseBy = 0, nil
	for _, e in ipairs(Gazes) do
		if IsValid(e) and e ~= me and e:GetPos():DistToSqr(pos) < VIEW_RANGE * VIEW_RANGE
			and Judge.Clarity(me, e:WorldSpaceCenter()) >= KEEP then
			local r, x = Judge.InView(me, e, pos)
			if (r >= KEEP or x >= KEEP) and Judge.Sees(me, e) then
				now[e] = r -- kept for every gaze: meeting a friend's eyes is contact
				if not Kin(e) then
					if r >= SIGHTED_MIN and me.Steps then Core.Remember(me.Steps, "sighted", { Ent = e, Pos = (Judge.Facing(e)) }, e) end
					if r > best then best = r end
					if x > most then most = x end
					local up = r - (before[e] or 0)
					if up > rise then rise, riseBy = up, e end
				end
			end
		end
	end
	me.SightedBy, me.Sighted, me.Exposed, me.SightedAt = now, best, most, CurTime()
	if rise > 0 then Judge.Sense(me, "sighted", rise, riseBy) end
end

-- Other minds: every second the Body watches each being it can see, notes the move it made from where it was last
-- seen and how much it kept the Body in view, and updates what it believes moves that being (Core.Others).
local MIND_R, STILL_U, COMPANY_FOR = 2000, 30, 800

--- Whoever last hurt it that it still remembers, or nil.
function Judge.Harmer(me)
	for _, r in ipairs(Core.Recall(me.Steps or {}, "harm")) do
		if IsValid(r[1].Ent) then return r[1].Ent, r[2] end
	end
end

--- What does the looking and striking when dmg lands: a gun that fired it, else whoever did it.
local function Striker(dmg)
	local a, i = dmg:GetAttacker(), dmg:GetInflictor()
	if IsValid(i) and i ~= a and (Judge.Guns[i] or i:GetClass() == "acf_gun") then return i end
	if IsValid(a) then return a end
	if IsValid(i) then return i end
end
Judge.Striker = Striker

--- me saw (or felt) striker strike a thing at `at`. If what me believes of striker cannot explain it, the belief grows
--- by what would have allowed it (Core.Surprise). Friends are never in question.
function Judge.Surprise(me, striker, at)
	if not IsValid(striker) or striker == me or Kin(striker) then return end
	me.Models = me.Models or setmetatable({}, { __mode = "k" })
	local m = me.Models[striker] or Core.Others.New()
	me.Models[striker] = m
	m.Sensors = m.Sensors or Core.Believe(me.Sensors)
	local from, dir = Judge.Facing(striker)
	-- It has shown it can reach this far.
	m.Range = math.max(m.Range or 0, from:Distance(at))
	local grew = Core.Surprise(m.Sensors, from, dir, m.Base, at)
	if grew and TW2.CV.Debug:GetInt() >= 1 then
		print(("[TW2] %s did what it should not have been able to: believed %s now cone %.0f, reach %.0f"):format(
			tostring(striker), grew, m.Sensors.Cone, m.Sensors.Yaw))
	end
	return grew
end

--- What ent appears able to do to a Body: a held weapon makes a being armed; a gun is more than that.
function Judge.Capability(ent)
	if ent:GetClass() == "acf_gun" or Judge.Guns[ent] then return 3 end
	local w = ent.GetActiveWeapon and ent:GetActiveWeapon()
	if IsValid(w) then return 1 end
	return 0.2
end

local function V(p) return { x = p.x, y = p.y, z = p.z } end

local function Minds(me, pos)
	local Others = Core.Others
	me.Models = me.Models or setmetatable({}, { __mode = "k" })
	local limits = me.Limits or { History = TW2.CV.MindHistory:GetInt(), Adjust = TW2.CV.MindAdjust:GetFloat() }
	local now = CurTime()
	local seen = {}
	for _, e in ipairs(ents.FindInSphere(pos, MIND_R)) do
		if e ~= me and Judge.Living(e) and Judge.Clarity(me, e:WorldSpaceCenter()) >= KEEP and Judge.Sees(me, e) then
			seen[#seen + 1] = e
		end
	end
	-- The strongest threat it knows of: whatever last hurt it, else the being it believes most opposed to it.
	local threat = Judge.Harmer(me)
	if not threat then
		local worst = 0
		for e, m in pairs(me.Models) do
			if IsValid(e) and not Kin(e) and (m.Align or 0) < worst then worst, threat = m.Align, e end
		end
	end
	for _, e in ipairs(seen) do
		local m = me.Models[e] or Others.New()
		me.Models[e] = m
		local at = e:GetPos()
		if m.At then
			local company, cd = nil, COMPANY_FOR * COMPANY_FOR
			for _, o in ipairs(seen) do
				local d = o:GetPos():DistToSqr(m.At)
				if o ~= e and d < cd then company, cd = o, d end
			end
			local from = m.At
			local step = math.max(STILL_U * 2, (at - from):Length2D())
			local dests, moves = Others.Moves(V(from), step, V(pos), threat and threat ~= e and V(threat:GetPos()) or nil,
				company and V(company:GetPos()) or nil)
			local chose = Others.Match(V(from), dests, at.x - from.x, at.y - from.y, STILL_U)
			Others.Observe(m, moves, chose, (me.SightedBy or {})[e] or 0, now, limits)
		end
		m.At, m.Capability = at, Judge.Capability(e)
		local bond = me.Bonds and me.Bonds[e] or 0
		-- A friend is always aligned: it is helped, never countered. Whether anything else is hostile is known
		-- (Judge.Hostile): a hostile is fully opposed; anything else may be helped, never countered.
		if Kin(e) then
			m.Align = math.max(Others.GRAY, bond)
		elseif Judge.Hostile(me, e) then
			m.Align = -1
		else
			m.Align = math.max(0, Others.Alignment(m, bond, m.Capability))
		end
		-- What it believes it sees with, and the way it last faced: what a surprise is measured against.
		m.Sensors = m.Sensors or Core.Believe(me.Sensors)
		local _, _, base = Judge.Facing(e)
		m.Base = base
	end
end

-- Acts and moments -------------------------------------------------------------------------------------------------------

local function Status(me, company)
	local p = me:GetPos()
	return { x = p.x, y = p.y, z = p.z, yaw = me:GetAngles().y, company = company,
		holding = IsValid(me.Held), posture = 0, events = 0 }
end

--- Starts judging a step (last: the step before it). What it carries, and things it touched lately that may still be
--- moving (a push lands late), are marked from where they are now.
function Judge.Open(me, key, last)
	local rec = { Key = key, At = CurTime(), Samples = 0, ChangeSum = 0, Marks = {}, Kin = 0, KinHarm = 0 }
	me.Rec = rec
	if IsValid(me.Held) then Judge.Mark(me, me.Held) end
	if last and last.Marks then
		for ent in pairs(last.Marks) do
			if IsValid(ent) and ent.TW2Mover == me and CurTime() - (ent.TW2MovedAt or -1e9) < MARK_S then
				local phys = ent:GetPhysicsObject()
				rec.Marks[ent] = { Pos = ent:GetPos(), Ang = ent:GetAngles(), Kg = IsValid(phys) and phys:GetMass() or DEVICE_KG }
			end
		end
	end
	return rec
end

--- One look at the Body, dt s after the last. Returns the change per second it saw, the company it is in, and when
--- something was felt: how alarming it was, the senses ({ kind = { Mag, Source } }) and the danger in them.
function Judge.Sample(me, dt)
	local pos = me:GetPos()
	local company = 0
	for _, e in ipairs(ents.FindInSphere(pos, NEAR_R)) do
		if e ~= me and (Living(e) or e:IsVehicle()) then
			local rel = pos - e:GetPos()
			if not e:IsVehicle() and rel:LengthSqr() < COMPANY_R * COMPANY_R then company = company + 1 end
			local vel = e:GetVelocity()
			local speed = vel:Length()
			if not Kin(e) and speed > RUSH_SPEED and vel:Dot(rel) > 0.7 * speed * rel:Length() then Judge.Sense(me, "rush", math.min(speed / 800, 1), e) end
		end
	end
	Sights(me, pos)
	Minds(me, pos)
	local _, lit = Eyes(pos)
	if lit then Judge.Sense(me, "lit", 1, lit) end

	local now = Status(me, company)
	local felt = me.Pending
	me.Pending = nil
	-- Contact with other beings is change above all else (Core.SOCIAL): a voice heard, its own voice heard, a gaze met,
	-- a touch, company. Anything else that happens to it is change too.
	local touched = 0
	if felt then
		for kind, p in pairs(felt) do
			-- Voices are counted per speaker (JudgeHeard), not here.
			if kind == "touched" then touched = IsValid(p.Source) and Living(p.Source) and p.Mag or 0
			elseif kind ~= "voice" then now.events = now.events + p.Mag * 2 end
		end
	end
	local gaze, mutual = me.Gaze, 0
	if gaze and IsValid(gaze.Target) and Living(gaze.Target) then mutual = (me.SightedBy or {})[gaze.Target] or 0 end
	local contact = Core.Contact(me.JudgeHeard, me.JudgeHeardBy, mutual, touched, company)
	me.JudgeHeard, me.JudgeHeardBy = 0, 0
	-- New ground is change a little (Core.NOVEL), less each time the same place is seen again.
	me.Visits = me.Visits or {}
	local key = CellKey(pos)
	local newness = 1 / (1 + (me.Visits[key] or 0) / 5)
	me.Visits[key] = (me.Visits[key] or 0) + 1
	local was = me.StatusQuo or now
	me.StatusQuo = now
	local rec = me.Rec
	local moved = math.min(Core.Change(was, now) / math.max(dt, 0.1), 1.5)
	local change = moved + Core.NOVEL * newness + Core.SOCIAL * contact
	me.LastChange = change
	if rec then
		rec.Samples = rec.Samples + 1
		rec.ChangeSum = rec.ChangeSum + change
	end
	if not felt then return change, company end
	local f = {}
	for i = 1, #Core.FEATURES do f[i] = 0 end
	-- A wound's own effects are the body's (Core.Wound): the Judge leaves it out of alarm. It still counts as danger, the
	-- moment the Body learns harm in. Voices and touches are counted as contact, not here.
	for kind, p in pairs(felt) do
		if kind ~= "hurt" and kind ~= "voice" and kind ~= "touched" then f[F[kind]] = p.Mag end
	end
	local numb = Core.Numb(me.Steps, f) -- the same sensation again is felt less
	local alarm, danger = 0, 0
	for kind, p in pairs(felt) do
		if kind == "hurt" then
			danger = danger + (ALARM.hurt or 0) * p.Mag
		else
			local a = (ALARM[kind] or 0) * numb[F[kind]]
			alarm, danger = alarm + a, danger + a
		end
	end
	return change, company, alarm, felt, danger
end

--- Ends a step: the net change it made (Core.Verdict), the mean change it saw, and span (step length / ACT_S, at
--- most 1). A thing it marked that is gone now (broken) counts as moved all the way.
function Judge.Settle(me, rec)
	local dur = math.max(CurTime() - rec.At, 0.1)
	local world = 0
	for ent, m in pairs(rec.Marks) do
		if IsValid(ent) then
			local a, b = m.Ang, ent:GetAngles()
			local turn = math.abs(math.AngleDifference(a.p, b.p)) + math.abs(math.AngleDifference(a.y, b.y)) + math.abs(math.AngleDifference(a.r, b.r))
			world = world + Core.Moved(m.Kg, ent:GetPos():Distance(m.Pos), turn)
		else
			world = world + 1
		end
	end
	local change = rec.Samples > 0 and rec.ChangeSum / rec.Samples or (me.LastChange or 0)
	return Core.Verdict(world, rec.Kin, rec.KinHarm), change, math.min(1, dur / Core.ACT_S), world
end

--- What the Judge counts, for the curious.
concommand.Add("tw2_judge_reveal", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	local say = IsValid(ply) and function(s) ply:PrintMessage(HUD_PRINTCONSOLE, s) end or print
	say(("[TW2] Judge: net change made in a step = world (props and devices moved, by mass and net distance) + %g x kin (what other Bodies felt of it, and how they turned toward it) - %g x damage / 100 done to its kind"):format(Core.KIN, Core.KIN_HARM))
end, nil, "Prints what the Judge counts (admin)")
