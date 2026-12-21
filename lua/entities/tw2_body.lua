AddCSLuaFile()

-- A Body: a small self-learning creature. It holds a few outputs at once, like keys (legs going to or from something,
-- a gaze), and thinks in steps no closer together than its reaction time and tw2_think_min: each step it sees what is
-- around it (sv_act.lua), weighs every output it could switch on against keeping what it holds, by what its mind
-- expects in this situation (sv_core.lua), and makes at most one change. Each step is judged (sv_judge.lua) and teaches
-- it about everything it held through it. It remembers its last few steps and why it took them. It has no routines.
-- Its sliders are few: health above all, the danger it expects, the Want (the net change the Judge finds it made to
-- the world and to others of its kind), and Boredom, from on fire to stagnant. A wound hands the body control. It heals slowly; only wounds kill.
ENT.Base = "base_nextbot"
ENT.Type = "nextbot"
ENT.PrintName = "Body"
ENT.Category = "Total Warfare 2"
ENT.Spawnable = false -- spawned from the NPC tab (list below)
ENT.AutomaticFrameAdvance = true

list.Set("NPC", "tw2_body", { Name = "Body", Class = "tw2_body", Category = "Total Warfare 2" })

if CLIENT then return end

local Core, Judge, Act = TW2.Core, TW2.Judge, TW2.Act
local VOICE = {
	hi = { "hi01", "hi02" },
	question = { "question01", "question02", "question03", "question04", "question05", "question06", "question07", "question08", "question09" },
	answer = { "answer01", "answer02", "answer03", "answer04", "answer05", "answer07", "answer08", "answer09" },
	pain = { "pain01", "pain02", "pain03", "pain04", "pain05", "pain06", "pain07", "pain08", "pain09" },
}
local SPEAK = { "hi", "question", "answer" }
-- Gestures by kind: the first activity the model has is played.
local GESTURE = {
	wave = { "ACT_GMOD_GESTURE_WAVE", "ACT_SIGNAL_GROUP", "ACT_GMOD_GESTURE_BECON" },
	push = { "ACT_GMOD_GESTURE_ITEM_PLACE", "ACT_GMOD_GESTURE_ITEM_DROP", "ACT_MELEE_ATTACK_SWING_GESTURE" },
}
local SAMPLE, CARRY_MASS, RESTART_S, MAX_HP = 1, 35, 2, 100
-- Health kits: what each heals (the HL2 amounts), and how near its feet one must be to be picked up as it passes.
local KITS, KIT_R, KIT_S = { item_healthkit = 25, item_healthvial = 10 }, 40, 0.2
local Count = 0

local function Clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function ENT:Initialize()
	-- The model it wears: one set before Spawn is kept, else one of the side tw2_faction names (sv_factions.lua). A
	-- nextbot created without one reports models/error.mdl, which counts as none.
	local model = self:GetModel()
	if not model or model == "" or string.lower(model) == "models/error.mdl" or not util.IsValidModel(model) then
		model = TW2.Factions.Pick(TW2.CV.Faction:GetString())
		self:SetModel(model)
	end
	self:Fit()
	self:SetMaxHealth(MAX_HP)
	-- HL2 NPCs only look for players, NPCs and entities flagged as objects; without this they never notice a Body,
	-- even one they are told to hate. Whether they hate it is still up to their relationships.
	self:AddFlags(FL_OBJECT)
	TW2.Factions.Wear(self)
	self:SetHealth(MAX_HP)
	self.HP = MAX_HP
	self.loco:SetStepHeight(18)
	self.loco:SetJumpHeight(58)
	self.loco:SetDeathDropHeight(300)
	self.loco:SetAcceleration(400)
	self.loco:SetDeceleration(600)
	self.WalkSpeed, self.RunSpeed, self.Speed = 90, 210, 90
	local rng = Core.Rng(math.random(1, 2 ^ 30))
	self.Rng = rng
	self.Traits = Core.NewTraits(rng)
	self.Sensors = Core.NewSensors(rng)
	self.HeadYaw, self.HeadPitch = 0, 0
	self.HeadPose = self:LookupPoseParameter("head_yaw") or -1
	self.MovePose = self:LookupPoseParameter("move_yaw") or -1
	self.Mind = Core.NewMind(rng)
	self.Meters = Core.NewMeters()
	self.Cond = Core.Condition(self.Meters)
	self.Bonds = setmetatable({}, { __mode = "k" }) -- what it has come to feel about beings it has met
	self.Steps = {} -- its last few steps, newest first: what it chose, in what situation, and what it expected
	self.LastSample, self.SampleAt = CurTime(), CurTime() + math.Rand(0, SAMPLE)
	self.StepAt = CurTime() + math.Rand(0, 0.5)
	self:Shadow()
	Count = Count + 1
	self.BodyId = Count
	TW2.Bodies[self] = true
	self:Animate(ACT_IDLE)
end

-- A physics object that follows the Body. A nextbot is created without one, and weapons that look for one (ACF rounds)
-- otherwise pass through it.
function ENT:Shadow()
	self.Shadowed = true
	if IsValid(self:GetPhysicsObject()) then return end
	self:PhysicsInitShadow(false, false)
end

-- What follows from the model it wears: its voice, and its hull. A model set after Spawn brings its own collision
-- bounds, which reach below the feet; the hull is set again whenever the model changes.
local HULL_MIN, HULL_MAX = Vector(-13, -13, 0), Vector(13, 13, 72)
function ENT:Fit()
	self.FitModel = self:GetModel()
	local model = string.lower(self.FitModel or "")
	self.Female = string.find(model, "female", 1, true) ~= nil or string.find(model, "alyx", 1, true) ~= nil
		or string.find(model, "mossman", 1, true) ~= nil
	self:SetCollisionBounds(HULL_MIN, HULL_MAX)
end

-- The body's own clock: senses, sliders and health, whatever it is doing.
function ENT:Think()
	local now = CurTime()
	if now >= (self.KitAt or 0) then
		self.KitAt = now + KIT_S
		self:Kits()
	end
	if now < self.SampleAt then return end
	if self:GetModel() ~= self.FitModel then self:Fit() end
	local dt = now - self.LastSample
	self.LastSample, self.SampleAt = now, now + SAMPLE
	local change, company, alarm, felt, danger = Judge.Sample(self, dt)
	self.Company = company
	-- What the body tells the mind when it next thinks: each heading it moved on, and how often it was seen moving so.
	local vel = self:GetVelocity()
	if self.Feedback and vel:Length2DSqr() > 50 * 50 then
		local h = math.floor((math.deg(math.atan2(vel.y, vel.x)) % 360) / 360 * Core.HEADINGS + 0.5) % Core.HEADINGS + 1
		self.Feedback.N[h] = (self.Feedback.N[h] or 0) + 1
		if (self.Sighted or 0) >= 0.3 then self.Feedback.Seen[h] = (self.Feedback.Seen[h] or 0) + 1 end
	end
	local m = self.Meters
	Core.Step(m, change, dt)
	if felt then
		if (danger or 0) > 0 then Core.Remember(self.Steps, "danger", { V = math.min(danger, 1) }) end
		if TW2.CV.Debug:GetInt() >= 2 then self:Report("felt " .. table.concat(table.GetKeys(felt), "+"), { 0 }, alarm) end
	end
	-- Fractional health: the engine's value wins when it is lower (a wound), ours carries healing between whole points.
	-- What it lacks slows it down and slows its reactions until it heals (Core.Condition).
	self.HP = math.min(self.HP, self:Health())
	local cond = Core.Condition(m, self.HP / MAX_HP, TW2.CV.Heal:GetFloat())
	self.Cond = cond
	self.HP = Core.Health(self.HP, MAX_HP, cond.Health, dt)
	self:SetHealth(math.ceil(self.HP))
	if self.Moving then self.loco:SetDesiredSpeed(self.Speed * cond.Pace) end
	if TW2.CV.Debug:GetInt() > 0 then self:Publish() end
end

function ENT:BodyUpdate()
	if self.Moving then self:BodyMoveXY() else self:FrameAdvance() end
	-- It may run any way while it faces another: the run blends toward the way it is going, off the way it faces.
	if self.Moving and self.MovePose >= 0 then
		local v = self:GetVelocity()
		if v:Length2DSqr() > 100 then
			self:SetPoseParameter("move_yaw", math.AngleDifference(v:Angle().y, self:GetAngles().y))
		end
	end
	-- Not looking at anything: the head comes back over the body at its own speed.
	if not self.Looking and (self.HeadYaw ~= 0 or self.HeadPitch ~= 0) then
		local step = self.Sensors.Turn * FrameTime()
		self.HeadYaw = math.Approach(self.HeadYaw, 0, step)
		self.HeadPitch = math.Approach(self.HeadPitch, 0, step)
	end
	if self.HeadPose >= 0 then self:SetPoseParameter("head_yaw", self.HeadYaw) end
end

-- Turns the gaze toward pos for one tick: the head within its limits at its own speed, the body when the head is not
-- enough. Returns the angle still between gaze and pos.
function ENT:Aim(pos, headOnly)
	local s, a = self.Sensors, self:GetAngles()
	local to = (pos - (self:GetPos() + Vector(0, 0, 64))):Angle()
	local rel = math.AngleDifference(to.y, a.y)
	local step = s.Turn * FrameTime()
	self.HeadYaw = math.Approach(self.HeadYaw, math.Clamp(rel, -s.Yaw, s.Yaw), step)
	self.HeadPitch = math.Approach(self.HeadPitch, math.Clamp(math.NormalizeAngle(to.p), -s.Pitch, s.Pitch), step)
	if not headOnly and math.abs(rel) > s.Yaw then self.loco:FaceTowards(pos) end
	return math.abs(math.AngleDifference(to.y, a.y + self.HeadYaw)) + math.abs(math.NormalizeAngle(to.p) - self.HeadPitch)
end

-- Thinking and doing, every tick: a step when one is due, then whatever it holds. An error stops it for a moment and
-- lets go of everything, instead of leaving a statue.
function ENT:BehaveStart() end

function ENT:BehaveUpdate()
	local now = CurTime()
	if self.RestartAt and now < self.RestartAt then return end
	if not self.Shadowed then self:Shadow() end
	local ok, err = pcall(self.Tick, self, now)
	if not ok then
		ErrorNoHalt(tostring(self) .. " TW2 Body: " .. tostring(err) .. "\n")
		self.RestartAt, self.Rec, self.Legs, self.Gaze = now + RESTART_S, nil, nil, nil
		self:Drop()
		self:Halt()
		self:Animate(ACT_IDLE)
	end
end

function ENT:Tick(now)
	if not self.loco:IsOnGround() then self.FallSpeed = math.max(self.FallSpeed or 0, -self.loco:GetVelocity().z) end
	if now >= (self.StepAt or 0) then self:Step(now) end
	Act.Drive(self)
end

--- The time between two steps: never less than tw2_think_min, never less than its reaction time.
function ENT:Pause()
	return math.max(TW2.CV.ThinkMin:GetFloat(), self.Cond and self.Cond.Reaction or 0.5, (self.Spent or 0) / Core.BUDGET)
end

--- One step. The mind weighs what matters now (its priorities, staying alive first); the body weighs everything it could
--- do against them, what its legs already do included, and does what serves them best: it keeps going, or makes one
--- change. Every step judges the one that ends, and is remembered with what mattered most in it.
function ENT:Step(now)
	local clock = SysTime()
	-- What the step that ends cost the legs, if it moved (Legs.Lost).
	local from = self.StepFrom
	if from and now > from.At then
		local moved = (self:GetPos() - from.Pos):Length2D()
		TW2.Legs.Lost(from.Switched, math.max(0, now - from.At - moved / math.max(from.Speed, 1) - from.Brake))
	end
	self:EndStep()
	-- The new step is judged from here, so what it does as it switches (a word, a touch) counts in it.
	local rec = Judge.Open(self, nil, self.PrevRec)
	rec.Harm = 0
	local mind, m = self.Mind, self.Meters
	-- The mind thinks slowly (tw2_mind_s, or at once after a wound): its map of the ways out first, so the body weighs
	-- this step's options by it; its priorities once the body has measured the danger it stands in.
	local thinking = not self.Directive or now >= (self.MindAt or 0) or self.WakeMind
	if thinking then
		self.MindAt, self.WakeMind = now + TW2.CV.MindS:GetFloat(), nil
		self.Directive = { At = now, Map = Act.EscapeMap(self, self.Feedback), Feedback = self.Feedback }
		self.Feedback = { N = {}, Seen = {} }
	end
	-- The body: everything it could do now, what its legs already do among them (it may not come up again on its own:
	-- places are sampled anew).
	local options = Act.Perceive(self)
	local held
	for i, o in ipairs(options) do
		if o.Held and Core.Channel(o.Key) == "legs" then held = i end
	end
	local legs = Act.Held(self).legs
	if not held and legs then
		options[#options + 1] = legs
		held = #options
		Act.Escape(self, { legs })
		Act.Social(self, { legs })
	end
	Act.Measure(self, options, held)
	-- The mind: what matters now. The body: what serves it best.
	local own = Act.Context(self)
	Core.EVENTS = TW2.CV.Events:GetInt()
	self.Needs = self.Needs or {}
	if thinking then self.Directive.W = Core.Priorities(mind, m, own, self.Danger or 0, self.Traits, self.Needs) end
	local judging = self.Judging or {}
	self.Judging = judging
	local i, w, total, read = Core.Decide(mind, m, own, self.Danger or 0, options, held, self.Rng, self.Traits,
		self.Needs, self.Directive.W, Core.Sure(judging), judging.Noise)
	-- How well it judges (Core.Sure): how spread its grades are, and how much the grade of what it holds changed since
	-- the last step while its mind did not think again.
	if #read > 1 then
		local mean, var = 0, 0
		for _, v in ipairs(read) do mean = mean + v end
		mean = mean / #read
		for _, v in ipairs(read) do var = var + (v - mean) ^ 2 end
		Core.Average(judging, "Spread", var / #read)
		if held and judging.Last and judging.Directive == self.Directive then
			Core.Average(judging, "Noise", (read[held] - judging.Last) ^ 2)
		end
	end
	local nextHeld = (i and Core.Channel(options[i].Key) ~= "once") and i or held
	judging.Last, judging.Directive = nextHeld and read[nextHeld], self.Directive
	if TW2.CV.Debug:GetInt() >= 2 then self:Explain(w, options, total, i) end
	local c = i and options[i]
	local keep = c == nil or c.Held
	local once
	if not keep then
		Act.Start(self, c)
		if Core.Channel(c.Key) == "once" then once = c else legs = c end
	end
	local outputs = {}
	if legs and (legs.Key == "stay" or self.Legs) then outputs[#outputs + 1] = legs end
	if once then outputs[#outputs + 1] = once end
	local top = 1
	for k = 2, #w do if w[k] > w[top] then top = k end end
	rec.Own, rec.Priority = own, w
	-- Remember this step and why: kept or switched (and what tripped it), the choice and the situation it was made in.
	-- It is its one memory (Core.Push): what falls off the end is forgotten, with everything lived through in it.
	Core.Push(self.Steps, { At = now, Held = keep, Why = Core.PRIORITIES[top], Key = c and c.Key, X = c and c.X },
		TW2.CV.StepMemory:GetInt())
	rec.Key, rec.Outputs = self.Legs and self.Legs.Key or "stay", outputs
	self.Rec, self.Urgent = rec, nil
	self.Doing = Core.PRIORITIES[top] .. ": " .. (self.Legs and self.Legs.Key or "stay")
	self.StepFrom = nil
	if self.Legs then
		self.StepFrom = { At = now, Pos = self:GetPos(), Switched = not keep and once == nil,
			Brake = (not keep and once == nil and c.Turn) or 0,
			Speed = (self.Legs.Key:find("^run") and self.RunSpeed or self.WalkSpeed) * (self.Cond and self.Cond.Pace or 1) }
	end
	-- What this step cost the server: thinking waits for it (Pause).
	-- Real time spent, charged as game seconds of waiting: the same step costs the same at any game speed.
	self.Spent = SysTime() - clock
	self.LastStep, self.StepAt = now, now + self:Pause()
end

--- Judges the step that ends and learns from it: what the step did, what it felt, its wounds; for every output held
--- through it, in the situation it was held in.
function ENT:EndStep()
	local rec = self.Rec
	self.Rec, self.PrevRec = nil, rec
	if not rec or not rec.Outputs then return end
	local learned, change, span = Judge.Settle(self, rec)
	-- Wounds were learned as they landed (Wounded); a step that brought none teaches that none came, so fear fades while
	-- it stays unharmed.
	local harm = nil
	if rec.Harm <= 0 then harm = 0 end
	for _, o in ipairs(rec.Outputs) do
		if self.Mind.W[o.Key] then
			Core.Learn(self.Mind, o.Key, o.X, learned, change, self.Traits.Memory * self.Cond.Learn, harm, span)
			if o.Target and o.Key:find(":being", 1, true) then self:Bond(o.Target, Core.Sum(learned) * span) end
		end
	end
	-- Each need held learns what pursuing it brought, wounds included, by its share of the attention.
	if rec.Priority then
		Core.Teach(self.Mind, rec.Own, rec.Priority, learned, change, self.Traits.Memory * self.Cond.Learn, span,
			math.min(1, rec.Harm / 100))
	end
	if TW2.CV.Debug:GetInt() >= 2 then self:Report(self.Doing or "?", learned, change) end
end

--- Something startling happened: it thinks again one reaction time from now (never sooner than its pace allows).
--- What it holds goes on until it decides otherwise.
function ENT:Event()
	local now = CurTime()
	local at = math.max(now + (self.Cond and self.Cond.Reaction or 0.5), (self.LastStep or 0) + TW2.CV.ThinkMin:GetFloat())
	if at < (self.StepAt or math.huge) then
		self.StepAt, self.Urgent = at, true
	end
end

--- How it has come to feel about a being: drawn toward the worth of what happened around it. Toward another Body it
--- can only grow fond: they are all friends.
function ENT:Bond(ent, value)
	if not IsValid(ent) or ent == self or not (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot()) then return end
	local b = self.Bonds[ent] or 0
	local lo = Judge.Kin(ent) and math.max(b, 0) or -1
	self.Bonds[ent] = b + 0.3 * (Clamp(value * 3, lo, 1) - b)
end

-- Outputs, as the body carries them out (coroutine only) ----------------------------------------------------------

-- What the model plays is asked of the model, not remembered: the engine changes it too (a jump), and it must come
-- back to what the Body is doing.
function ENT:Animate(act)
	self.Moving = act == ACT_WALK or act == ACT_RUN
	self.WantAct = act
	if self:GetActivity() == act then return end
	self:StartActivity(act)
end

--- Back on its feet after a jump or a fall: back to what it was doing. A hard landing hurts as a player's does
--- (Core.FallWound), as harm it did itself: nobody is blamed and no shot line is remembered.
TW2.FallWounds = TW2.FallWounds or 0
function ENT:OnLandOnGround()
	local wound = Core.FallWound(self.FallSpeed or 0)
	self.FallSpeed = 0
	if wound > 0 then
		TW2.FallWounds = TW2.FallWounds + 1
		local d = DamageInfo()
		d:SetDamage(wound)
		d:SetDamageType(DMG_FALL)
		d:SetAttacker(self)
		d:SetInflictor(self)
		self:TakeDamageInfo(d)
	end
	local act = self.WantAct or ACT_IDLE
	if self:GetActivity() ~= act then self:StartActivity(act) end
end

--- One tick of going toward pos, walking or running (the legs, sv_legs.lua, find the way and keep at it).
function ENT:Steer(pos, run) TW2.Legs.Steer(self, pos, run) end

--- Stops going anywhere.
function ENT:Halt()
	TW2.Legs.Halt(self)
	if self.Moving then self:Animate(ACT_IDLE) end
end

--- A voice line: kind from VOICE, or (no kind) any spoken kind: a word to others, where a cry is not.
function ENT:Say(kind)
	local lines = VOICE[kind or SPEAK[math.random(#SPEAK)]]
	self:EmitSound(("vo/npc/%s/%s.wav"):format(self.Female and "female01" or "male01", lines[math.random(#lines)]), 75, math.random(95, 105))
	Judge.Voice(self, kind == nil)
end

function ENT:Gesture(kind)
	if not self.RestartGesture then return end
	for _, name in ipairs(GESTURE[kind]) do
		local act = _G[name]
		if act and (self:SelectWeightedSequence(act) or -1) >= 0 then self:RestartGesture(act) return end
	end
end

--- Picks up a loose light prop and carries it in front of the chest.
function ENT:Grab(prop)
	if IsValid(self.Held) or not IsValid(prop) or IsValid(prop.TW2Holder) or not Judge.LooseProp(prop, CARRY_MASS) then return false end
	prop:GetPhysicsObject():EnableMotion(false)
	prop.TW2Holder, prop.TW2Group = self, prop:GetCollisionGroup()
	prop:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	prop:SetParent(self)
	prop:SetLocalPos(Vector(22, 0, 40))
	prop:SetLocalAngles(Angle(0, 0, 0))
	self.Held = prop
	Judge.Mark(self, prop)
	self:Gesture("push")
	return true
end

function ENT:Drop()
	local prop = self.Held
	self.Held = nil
	if not IsValid(prop) then return end
	Judge.Mark(self, prop)
	local at = self:GetPos() + self:GetForward() * 30 + Vector(0, 0, 30)
	prop:SetParent(nil)
	prop:SetPos(at)
	prop:SetCollisionGroup(prop.TW2Group or COLLISION_GROUP_NONE)
	prop.TW2Holder, prop.TW2Group = nil, nil
	local phys = prop:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(true)
		phys:Wake()
	end
end

-- What the world does to it ----------------------------------------------------------------------------------------

-- A wound teaches as it lands: the Body learns that what it holds, in the situation it is in right now, brings harm,
-- and so does every other Body that can see it, more weakly. What it switched on in the steps it still remembers is
-- taught too, less the further back. harm: the share of the life it had left that the wound took (Core.WoundShare).
-- Called on injury and on death; a second call in the same tick (the killing blow may raise both) is ignored.
function ENT:Wounded(harm)
	local rec, now = self.Rec, CurTime()
	if not rec or not rec.Outputs or harm <= 0 or self.ShownAt == now then return end
	self.ShownAt = now
	local done = {}
	for _, o in ipairs(rec.Outputs) do
		if not done[o.Key] and self.Mind.W[o.Key] then
			done[o.Key] = true
			Core.Hurt(self.Mind, o.Key, Act.Now(self, o), harm)
		end
	end
	for age, st in ipairs(self.Steps or {}) do
		if st.Key and not st.Held and not done[st.Key] and self.Mind.W[st.Key] then
			done[st.Key] = true
			Core.Hurt(self.Mind, st.Key, st.X, harm * Core.RECALL ^ age)
		end
	end
end


local SHOT_REACH = 6000 -- farthest it supposes a shot can come from
function ENT:OnInjured(dmg)
	local damage, attacker = dmg:GetDamage(), dmg:GetAttacker()
	-- A wound wakes the mind; the heading it was moving on counts as one on which it was seen.
	if damage > 0 then
		self.WakeMind = true
		local vel = self:GetVelocity()
		if self.Feedback and vel:Length2DSqr() > 50 * 50 then
			local h = math.floor((math.deg(math.atan2(vel.y, vel.x)) % 360) / 360 * Core.HEADINGS + 0.5) % Core.HEADINGS + 1
			self.Feedback.N[h] = (self.Feedback.N[h] or 0) + 1
			self.Feedback.Seen[h] = (self.Feedback.Seen[h] or 0) + 1
		end
	end
	-- What the wound is worth is the share of the life it had left; its health falls at once, so the next wound in the
	-- same moment is weighed against what is left.
	local share = Core.WoundShare(damage, self.HP)
	self:Wounded(share)
	if damage > 0 then self.HP = math.max(0, self.HP - damage) end
	Core.Wound(self.Meters)
	-- Any wound at all sets it on fire (Core.Wound) and makes escape weigh more (Core.Urgency): think again as soon as
	-- its pace allows, without waiting out its reaction time. It remembers the wound in the step it is living: how bad,
	-- who did it (never a friend), and the line the round came in on, back to the first thing that would have stopped a
	-- shot.
	local inflictor = dmg:GetInflictor()
	local friend = Judge.Kin(attacker) or (IsValid(inflictor) and IsValid(inflictor.TW2Mover)) or (IsValid(attacker) and IsValid(attacker.TW2Mover))
	if damage > 0 then
		local harm = { Ent = not friend and IsValid(attacker) and attacker ~= self and attacker or nil, Damage = damage,
			Share = share }
		local dir = dmg:GetDamageForce()
		if dir:IsZero() and IsValid(attacker) then dir = self:GetPos() - attacker:GetPos() end
		if not dir:IsZero() then
			dir:Normalize()
			local from = self:GetPos() + Vector(0, 0, 50)
			local tr = util.TraceLine({ start = from, endpos = from - dir * SHOT_REACH, mask = MASK_SOLID_BRUSHONLY })
			harm.From, harm.Back, harm.Reach = from, -dir, math.max(tr.Fraction * SHOT_REACH, 50)
		end
		Core.Remember(self.Steps, "harm", harm, harm.Ent or "unseen")
		local at = math.max(CurTime(), (self.LastStep or 0) + TW2.CV.ThinkMin:GetFloat())
		if at < (self.StepAt or math.huge) then self.StepAt, self.Urgent = at, true end
	end
	if self.Rec then self.Rec.Harm = self.Rec.Harm + damage end
	Judge.Sense(self, "hurt", math.min(damage / 30, 1), attacker)
	-- A friend's doing (itself, or a thing it moved) still hurts, but a friend is never blamed.
	if not friend then self:Bond(attacker, -damage / 25) end
	if CurTime() >= (self.PainAt or 0) then
		self.PainAt = CurTime() + 1.5
		self:Say("pain")
	end
end

-- Healing: on its own only at tw2_heal (default none); otherwise from a health kit at its feet, picked up as it passes,
-- as a player's is: one it walks over, or one a player gives it by dropping or pushing it there. Taken only while hurt.
function ENT:Kits()
	if self.HP >= MAX_HP then return end
	for _, e in ipairs(ents.FindInSphere(self:GetPos() + Vector(0, 0, 20), KIT_R)) do
		local hp = KITS[e:GetClass()]
		if hp and not e.TW2Taken then
			e.TW2Taken = true
			self.HP = math.min(MAX_HP, self.HP + hp)
			self:SetHealth(math.ceil(self.HP))
			e:EmitSound("items/smallmedkit1.wav")
			e:Remove()
			if self.HP >= MAX_HP then return end
		end
	end
end

function ENT:OnContact(ent)
	if not (IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot())) or CurTime() < (self.ContactAt or 0) then return end
	self.ContactAt = CurTime() + 1
	Judge.Touched(self, ent)
end

function ENT:Use(activator)
	if not IsValid(activator) or CurTime() < (self.UsedAt or 0) then return end
	self.UsedAt = CurTime() + 1
	Judge.Touched(self, activator)
	self:Event()
end

function ENT:OnKilled(dmg)
	self:Wounded(Core.WoundShare(dmg:GetDamage(), self.HP))
	self:Drop()
	TW2.Bodies[self] = nil
	hook.Run("OnNPCKilled", self, dmg:GetAttacker(), dmg:GetInflictor())
	self:BecomeRagdoll(dmg)
	-- The engine removes a Body with a ragdoll a moment later; one whose model has no death ragdoll it leaves in place.
	-- Dead, it goes anyway.
	timer.Simple(0.5, function()
		if IsValid(self) and not self:IsMarkedForDeletion() then self:Remove() end
	end)
end

function ENT:OnRemove()
	self:Drop()
	TW2.Bodies[self] = nil
end

-- Debug (tw2_body_debug) --------------------------------------------------------------------------------------------

function ENT:Publish()
	local m = self.Meters
	self:SetNW2String("TW2Verb", self.Doing or "")
	self:SetNW2Float("TW2B", Core.Boredom(m))
	local words = {}
	for word, v in pairs(self.Cond.States) do
		if v >= 0.5 then words[#words + 1] = word end
	end
	table.sort(words)
	if (self.Sighted or 0) >= 0.3 then table.insert(words, 1, ("SEEN %d%%"):format(self.Sighted * 100)) end
	local pause = self:Pause()
	if pause > TW2.CV.ThinkMin:GetFloat() + 0.05 then words[#words + 1] = ("thinks %.1fs"):format(pause) end
	self:SetNW2String("TW2State", table.concat(words, " "))
end

--- What it weighed this step: the mind's priorities, the body's choice and the three options that served them best,
--- each with the heading it takes the Body (degrees), and the three strongest threats it believes in (heading,
--- distance, weight).
function ENT:Explain(w, options, total, chosen)
	local pos = self:GetPos()
	local function Heading(p)
		local d = p - pos
		return math.floor(math.deg(math.atan2(d.y, d.x)) % 360)
	end
	local pr = {}
	for _, k in ipairs(self.Needs or {}) do pr[#pr + 1] = ("%s %.2f"):format(Core.PRIORITIES[k], w[k]) end
	if #pr == 0 then pr[1] = "none" end
	local ranked = {}
	for k, o in ipairs(options) do ranked[k] = { o, total[k] or 0 } end
	table.sort(ranked, function(a, b) return a[2] > b[2] end)
	local function Name(o)
		local at = o.Way and math.floor(o.Way % 360) or (o.Pos and Heading(o.Pos)) or (IsValid(o.Target) and Heading(o.Target:GetPos()))
		return o.Key .. (at and ("@" .. at) or "") .. (o.Held and "*" or "")
	end
	local top = {}
	for n = 1, math.min(3, #ranked) do top[n] = ("%s %.2f"):format(Name(ranked[n][1]), ranked[n][2]) end
	local threats = {}
	for _, g in ipairs(Act.Threats(self)) do threats[#threats + 1] = g end
	table.sort(threats, function(a, b) return a.W > b.W end)
	local th = {}
	for n = 1, math.min(3, #threats) do
		local g = threats[n]
		th[n] = ("%d/%.0fu w%.2f%s"):format(Heading(g.Pos), g.Pos:Distance(pos), g.W, g.Ent and "" or " (guess)")
	end
	local costs = {}
	for _, o in ipairs(options) do costs[#costs + 1] = -Core.Scores(self.Mind, o)[1] end
	table.sort(costs)
	local mine = chosen and -Core.Scores(self.Mind, options[chosen])[1] or 0
	local d, mapped = self.Directive, "none"
	if d and d.Map then
		local best = 1
		for h = 2, #d.Map do if d.Map[h] < d.Map[best] then best = h end end
		mapped = ("best %d deg %.3f"):format((best - 1) * 360 / #d.Map, d.Map[best])
	end
	print(("[TW2] Body %d mind %.1fs ago (map %s); needs: %s; urgency %.0f; body chose %s; best %s; threats %s; danger chosen %.3f, least %.3f, median %.3f, most %.3f"):format(
		self.BodyId, d and CurTime() - d.At or 0, mapped, table.concat(pr, " "), self.Urgency or 0, chosen and Name(options[chosen]) or "-", table.concat(top, ", "),
		#th > 0 and table.concat(th, ", ") or "none", mine, costs[1] or 0, costs[math.ceil(#costs / 2)] or 0, costs[#costs] or 0))
end

function ENT:Report(what, verdict, extra)
	local parts = {}
	for n, v in ipairs(verdict) do
		if math.abs(v) >= 0.02 then parts[#parts + 1] = ("%s %+.2f"):format(Core.WANTS[n], v) end
	end
	local m = self.Meters
	print(("[TW2] Body %d %s (%.2f): boredom %.2f urgency %.0f hp %d -> %s"):format(self.BodyId, what,
		extra or 0, Core.Boredom(m), self.Urgency or 0, self:Health(), #parts > 0 and table.concat(parts, ", ") or "nothing"))
end
