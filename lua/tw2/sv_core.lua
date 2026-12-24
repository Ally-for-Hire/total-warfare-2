-- Pure math for Bodies, with no GMod API so it runs under plain LuaJIT (dev/test_core.lua):
--   the Judge's verdict (the net change a Body made to the world and to others of its kind); wounds; habituation (the
--   same sensation again is felt less);
--   change from the status quo and the slider (Boredom);
--   a Body's traits, and its mind: what it expects each output to do in the situation it sees, learned from verdicts.
TW2 = TW2 or {}
local Core = TW2.Core or {} -- a reload updates the same table, so everything holding it sees the new code
TW2.Core = Core

local min, max, sqrt, exp, floor, abs = math.min, math.max, math.sqrt, math.exp, math.floor, math.abs

-- What the Judge rates a step by: one Want, the net change the Body made in it (Core.Verdict).
Core.WANTS = { "Want" }
-- What the world does to a Body, felt whenever it happens: warnings and contact, never wanted in themselves.
Core.SENSES = { "hurt", "sighted", "gunfire", "nearmiss", "blast", "violence", "death", "voice", "touched", "lit", "rush" }
Core.FEATURES = Core.SENSES
Core.FEATURE_INDEX = {}
for i, name in ipairs(Core.FEATURES) do Core.FEATURE_INDEX[name] = i end

-- What a Body can do: a minimal set of outputs, each aimed at something it sees (a being, a prop, a device such as a
-- door or button, or a spot) or at nothing. No output has a purpose; what it is good for is learned. Key = output .. ":" .. what it is aimed at.
Core.KEYS = {}
-- Legs move in two ways. Precision: to a thing, a spot, or a spot beside a being that moves with it ("walk_to").
-- Speed: off in a direction, finding its own way to keep going that way ("walk:way").
for _, pace in ipairs({ "walk", "run" }) do
	for _, aim in ipairs({ "being", "prop", "spot" }) do Core.KEYS[#Core.KEYS + 1] = pace .. "_to:" .. aim end
	Core.KEYS[#Core.KEYS + 1] = pace .. ":way"
end
-- Running from danger is a speed move whose way the legs keep choosing: away from everything that threatens it now.
-- Where it looks is not the mind's to choose: the eyes look for themselves (Core.Glance).
for _, k in ipairs({ "run_from:danger", "take:prop", "push:prop", "use:device", "drop", "stay", "voice" }) do
	Core.KEYS[#Core.KEYS + 1] = k
end
-- What a Body knows when it chooses, each 0..1: its own state, what is around it, and what it sees of the thing an
-- output would be aimed at. Its expectations are learned over these, so one output means different things in
-- different situations.
Core.CONTEXT = { "bias", "danger", "sighted", "hurt", "bored", "company", "sheltered", "holding", "exposed", "near", "higher", "lower", "roofed", "covered", "heard", "moving", "sighting", "hostile", "kin", "routes" }
Core.CONTEXT_INDEX = {}
for i, name in ipairs(Core.CONTEXT) do Core.CONTEXT_INDEX[name] = i end

-- Boredom, one slider from on fire (0: everything changing) to stagnant (1: nothing changing): the change the Judge
-- sees in the whole system. Nothing changing, it rises to stagnant in BOREDOM_S; change pulls it toward on fire (FIRE
-- change per second is fully on fire) within about COOL_S, faster the more change there is. It has no cost of its
-- own: it is how alive the moment is, and the mind steers it toward the middle (BORED_W): when stagnant it wants
-- change, when on fire it wants stillness. What counts as change (Core.Change, Core.Contact): other beings above all
-- (SOCIAL), new ground a little (NOVEL), moving about hardly at all.
Core.BOREDOM_S = 30
local FIRE, COOL_S = 0.6, 5
Core.SOCIAL, Core.NOVEL = 3, 0.3
local WANT_W, BORED_W, TEMP = 2, 1, 0.05
local SENSE_K = 1 -- a sensation felt h times in the steps it remembers is felt 1 / (1 + K h) as much
-- The Judge (Core.Verdict): the net change a Body made in one step, to the world (props and devices it moved, Core.Moved)
-- and to others of its kind (what they felt of it, KIN times the world's weight), less KIN_HARM per damage / 100 it did
-- to its own kind; times GAIN, at most CAP either way. All guesses.
Core.KIN, Core.KIN_HARM = 3, 10
local VERDICT_GAIN, VERDICT_CAP = 0.25, 1
-- Life first: the harm an output is expected to bring (damage / 100) weighs this much against everything else, more
-- the more hurt the Body already is. Fear is learned in one go: an act that brought harm moves its expectation at
-- least FEAR of the way at once; one that brought none unlearns it at the ordinary rate.
Core.LIFE_W = 8
-- The mind chooses what matters now, never how: how much each of PRIORITIES weighs this step (Core.Priorities).
-- Staying alive comes first: survival is worth the danger it stands in times how much escape weighs (Core.Urgency),
-- plus the harm it has learned to expect in situations like this (LIFE_W per damage / 100). Every other priority is
-- worth the net change the Judge has rated it bringing in situations like this, Boredom pulling toward change when
-- stagnant and away from it when on fire. The needs it holds are a
-- queue (Core.Priorities): each stays until its pull is spent or one far stronger takes its place ahead of it (OVERTAKE),
-- and the body's attention is shared among them, the front most. OVERTAKE is a guess. The body then does what serves them
-- best (Core.Decide); what it already does keeps the edge of costing nothing to turn onto or get under way on, and of
-- being compared by grades the body knows to be uncertain (Core.Sure). FIT_T is a guess.
Core.PRIORITIES = { "survive", "socialize", "explore", "tinker", "rest" }
Core.OVERTAKE = 1.5
local FIT_T = 0.05
local FEAR = 0.8
-- Danger is also learned as a whole: a share of every harm lesson goes to one row common to all outputs, so one wound
-- in the open under fire makes everything there look dangerous, an output never tried is no longer assumed safe, and
-- what kept it unhurt (cover, say) stands out. RELIEF: getting through a moment in sights unhurt is learned at least
-- this fast.
-- A wound lands where the Body is, not on what it is doing: by default all of every harm lesson goes to that common row
-- (DANGER_SHARE 1), and none blames the output held when it landed.
Core.DANGER_SHARE = 1
Core.RELIEF = 0.4
-- A Body holds its outputs and thinks in short steps; each step is judged as if what it held were kept up for ACT_S
-- seconds (about one old-style act), and teaches only its share of that (span = step length / ACT_S, at most 1), so
-- the pace of learning per second does not depend on how often it thinks.
Core.ACT_S = 4
-- Thinking costs: a Body's next step waits at least the server time its last step took (all it thought through) divided
-- by BUDGET, so it never spends more than BUDGET of a second of server time per second on thought. A guess. The real time
-- a step took is charged as that many game seconds, so a Body thinks alike at any game speed.
Core.BUDGET = 0.01


-- Park-Miller: the same seed gives the same stream on any machine, apart from math.random.
function Core.Rng(seed)
	local s = floor(abs(seed)) % 2147483646 + 1
	return function(a, b)
		s = (s * 16807) % 2147483647
		local r = (s - 1) / 2147483646
		if a == nil then return r end
		return a + (b - a) * r
	end
end

-- The Judge -----------------------------------------------------------------------------------------------------------

--- How much moving one thing counts as world change: its mass (kg) and how far it ended up from where it was (net
--- distance, u, and net turn, degrees). A 30 kg thing moved 300 u, or turned 180 degrees, is 1; at most 1 each. Guesses.
function Core.Moved(mass, dist, turn)
	return min(1, sqrt(max(mass or 0, 1) / 30) * ((dist or 0) / 300 + (turn or 0) / 180))
end

--- What a being feels of something (kind, magnitude v): dulled by how much of it it remembers feeling (recalled,
--- Core.Habit), and counted into the step it is living (into; recalled itself when nil).
function Core.Felt(recalled, kind, v, into)
	local i = Core.FEATURE_INDEX[kind]
	local h = recalled[i] or 0
	into = into or recalled
	into[i] = (into[i] or 0) + abs(v)
	return v / (1 + SENSE_K * h)
end

--- The verdict on one step: world, the net change it made to the world; kin, what others of its kind felt of it;
--- kinHarm, damage / 100 it did to them.
function Core.Verdict(world, kin, kinHarm)
	local v = VERDICT_GAIN * ((world or 0) + Core.KIN * (kin or 0) - Core.KIN_HARM * (kinHarm or 0))
	return { max(-VERDICT_CAP, min(VERDICT_CAP, v)) }
end


-- Memory --------------------------------------------------------------------------------------------------------------

-- A Body's memory is a log in streams, one per kind of event (steps.Streams: who hurt it and the line the round came
-- in on, what watched it, what it heard, the danger it felt), each its last EVENTS entries, newest first. A step in
-- which nothing of a kind happened adds a quiet entry to that stream, so what it lived through is forgotten after
-- EVENTS quiet steps, or sooner when newer events of its kind push it out. What it remembers counts in full. Its own
-- steps (what it chose and why; Felt: how much of each sensation) are kept apart, the last tw2_step_memory, and
-- weighed by RECALL ^ age where they teach. Nothing is forgotten on a clock.
Core.RECALL, Core.EVENTS = 0.5, 3

--- A new step, newest first; past limit the oldest go. Every stream with nothing new in the step that ends gets a quiet
--- entry.
function Core.Push(steps, step, limit)
	local streams, touched = steps.Streams or {}, steps.Touched or {}
	for kind, list in pairs(streams) do
		if not touched[kind] then
			table.insert(list, 1, { Quiet = true })
			for k = #list, Core.EVENTS + 1, -1 do list[k] = nil end
		end
	end
	steps.Streams, steps.Touched, steps.Serial = streams, {}, (steps.Serial or 0) + 1
	table.insert(steps, 1, step)
	for k = #steps, limit + 1, -1 do steps[k] = nil end
end

local function Newest(steps)
	if not steps[1] then steps[1] = {} end
	return steps[1]
end

--- Logs entry in the stream of its kind. With a key, a newer entry of the same kind and key in the same step replaces
--- the older one.
function Core.Remember(steps, kind, entry, key)
	steps.Streams, steps.Touched = steps.Streams or {}, steps.Touched or {}
	local list = steps.Streams[kind] or {}
	steps.Streams[kind], steps.Touched[kind] = list, true
	entry.Key, entry.Step = key, steps.Serial or 0
	if key ~= nil then
		for i, e in ipairs(list) do
			if e.Key == key and e.Step == entry.Step then
				list[i] = entry
				return
			end
		end
	end
	table.insert(list, 1, entry)
	for k = #list, Core.EVENTS + 1, -1 do list[k] = nil end
end

--- Everything of kind it remembers, newest first: { entry, weight }, the weight 1.
function Core.Recall(steps, kind)
	local out = {}
	for _, e in ipairs(steps.Streams and steps.Streams[kind] or {}) do
		if not e.Quiet then out[#out + 1] = { e, 1 } end
	end
	return out
end

--- How much of each sensation it remembers feeling, and the step's own count to add to.
function Core.Habit(steps)
	local h = {}
	for age, st in ipairs(steps) do
		if st.Felt then
			local w = Core.RECALL ^ (age - 1)
			for i, v in pairs(st.Felt) do h[i] = (h[i] or 0) + v * w end
		end
	end
	local st = Newest(steps)
	st.Felt = st.Felt or {}
	return h, st.Felt
end

--- What a sensation is still felt as: each feature dulled by how much of it it remembers feeling, and counted into the
--- step it is living.
function Core.Numb(steps, f)
	local recalled, into = Core.Habit(steps)
	local out = {}
	for i = 1, #Core.FEATURES do
		local v = f[i] or 0
		if v ~= 0 then
			local h = recalled[i] or 0
			out[i] = v / (1 + SENSE_K * h)
			into[i] = (into[i] or 0) + abs(v)
		else
			out[i] = 0
		end
	end
	return out
end

-- Wounds --------------------------------------------------------------------------------------------------------------

--- A wound, however small: on fire. What it costs the body is the health it took (Core.Condition); what it does about
--- it is in its values (Core.Urgency).
function Core.Wound(m)
	m.Boredom = 0
end

--- What a wound is worth: the share of the life it had left that the wound took (damage / health before it), so the same
--- graze costs more the less life is left, and a killing blow costs everything.
function Core.WoundShare(damage, hpBefore) return max(0, min(1, damage / max(hpBefore, 1))) end

-- Status quo and meters -----------------------------------------------------------------------------------------------

--- Change from status quo a to b: { x, y, z, yaw, company, holding, posture, events }, about 0..1.5. Moving about
--- counts for very little (walking, about 0.06 a second); someone arriving or leaving, and things happening, count more.
function Core.Change(a, b)
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local c = sqrt(dx * dx + dy * dy) / 1500 + abs(dz) / 600
	c = c + abs((b.yaw - a.yaw + 180) % 360 - 180) / 1200
	c = c + abs(b.company - a.company) * 0.3
	if b.holding ~= a.holding then c = c + 0.1 end
	if b.posture ~= a.posture then c = c + 0.1 end
	c = c + (b.events or 0) * 0.4
	return min(c, 1.5)
end

--- Contact with other beings in one sample, growing with how many take part: heard, the voices it heard (each 0..1,
--- added up); heardBy, how well each one its own voice reached heard it (added up); mutual, a gaze it meets (it looks
--- at a being that is looking at it, 0..1); touched, a touch from one (0..1); and a little for company near (count).
local COMPANY_CONTACT, COMPANY_MAX = 0.05, 0.1
function Core.Contact(heard, heardBy, mutual, touched, company)
	return max(0, heard or 0) + max(0, heardBy or 0) + min(1, mutual or 0) + min(1, touched or 0)
		+ min(COMPANY_MAX, COMPANY_CONTACT * (company or 0))
end

function Core.NewMeters() return { Boredom = 0.5 } end

-- The Judge's sense of danger, felt every moment while an enemy is known (known false: nothing to be found by): the
-- chance of being found, times what being found costs (EXPOSED_HARM, as damage / 100 a second). Found: seen from the
-- places an enemy might be looking from (exposure), or found anyway, since searchers move (SEARCH). Ways out and others
-- nearby do not make a clear shot less dangerous: getting away is priced by the time it takes (Core.EscapeCost) and the
-- route the legs take, and company and routes stay in the Body's context for whatever it learns of them. Both are
-- still accepted, so callers need not change. EXPOSED_HARM and SEARCH are guesses.
Core.EXPOSED_HARM, Core.SEARCH = 0.3, 0.2
function Core.Endangered(exposure, company, routes, known)
	if known == false then return 0 end
	local found = exposure + (1 - exposure) * Core.SEARCH
	return Core.EXPOSED_HARM * found
end

--- The danger it would stand in over the next `horizon` seconds by doing something: from `here` (danger per second
--- where it stands) toward `there` (where the doing leaves it), reached in t seconds (0: at once; staying put has
--- there == here). Fading in as it goes, so a fast way out costs less than a slow one to the same place.
function Core.EscapeCost(here, there, t, horizon)
	if t <= 0 then return there * horizon end
	if t >= horizon then return horizon * here + (there - here) * horizon * horizon / (2 * t) end
	return horizon * here + (there - here) * (horizon - t / 2)
end

--- How surely something at distance d is seen: half at SEEN_RANGE (eyes reach far). And how surely what sees it there
--- can hurt it: whether it reaches (in full within the reach it is believed to have, at least as far as it is from
--- the Body now, since it is reaching the Body from there; fading beyond), times the share of its view the Body fills
--- there (Core.CrossSection). Nearer is deadlier, farther fades, and getting out past what a gun has shown it can
--- reach helps more still.
Core.SEEN_RANGE = 40000
function Core.SeenAt(d) return 1 / (1 + (d / Core.SEEN_RANGE) ^ 2) end
--- How surely a shot lands on a Body at distance d: from the share of the shooter's view it fills (BODY_AREA, the
--- Body's front in square units, over VIEW_K d^2, a 90 degree 4:3 view), filling a tenth of it all but certain (CROSS_K:
--- 0.99 at a tenth), so every bit of the view it fills is worth giving up. All three are guesses.
Core.BODY_AREA, Core.VIEW_K, Core.CROSS_K = 32 * 72, 3, 46.1
function Core.CrossSection(d) return 1 - exp(-Core.CROSS_K * Core.BODY_AREA / (Core.VIEW_K * max(d, 1) ^ 2)) end
function Core.HitAt(d, reach)
	return (d <= reach and 1 or (reach / d) ^ 2) * Core.CrossSection(d)
end

--- How exposed it is to what sees it from distance d, with the reach it is believed to have: being seen at all costs
--- SEEN_COST (what sees it can aim, close in, bring others), and filling more of its view costs up to the rest
--- (Core.CrossSection); out past the reach it fades as a hit does. SEEN_COST is a guess.
Core.SEEN_COST = 0.5
function Core.SeenCost(d, reach)
	return (d <= reach and 1 or (reach / d) ^ 2) * (Core.SEEN_COST + (1 - Core.SEEN_COST) * Core.CrossSection(d))
end

--- The danger it stands in while moving at a share of its full running speed: a moving target is harder to hit, by
--- DODGE at a full run. With nowhere safer to reach, running is still better than standing. DODGE is a guess.
Core.DODGE = 0.3
function Core.Dodged(danger, speed) return danger * (1 - Core.DODGE * max(0, min(1, speed))) end

--- How much getting out of danger weighs against everything else: ESCAPE_W always, more as health runs low (h, its
--- share of full health, LOW_W more at none) and more for damage taken lately (loss, as damage / 100 weighed by how
--- recently it is remembered, FAST_W more each). All three are guesses. threat (0..1, default 1): how surely something
--- threatens it now. With no threat there is nothing to get out of, however hurt it is: an injury makes a danger matter
--- more, and is not one itself.
Core.ESCAPE_W, Core.LOW_W, Core.FAST_W = 20, 4, 8
function Core.Urgency(h, loss, threat)
	return Core.ESCAPE_W * (1 + Core.LOW_W * (1 - max(0, min(1, h))) + Core.FAST_W * max(0, loss or 0))
		* max(0, min(1, threat or 1))
end

--- The wound a hostile in sight is expected to give: it wants to harm the Body, so how much it could is what it likely
--- will. capability is what it appears able to do (Judge.Capability: 1 armed, more for a gun), HOSTILE_HP the health an
--- armed being is expected to take, and the result the share of the life the Body has left (hp), as a wound counts
--- (Core.WoundShare): the less life left, the more a hostile threatens. It adds to loss in Core.Urgency as a wound just
--- taken would. HOSTILE_HP is a guess.
Core.HOSTILE_HP = 25
function Core.Foreseen(capability, hp)
	return max(0, min(1, (capability or 0) * Core.HOSTILE_HP / max(hp or 0, 1)))
end

--- The mind's map of the ways out: one value for each of HEADINGS headings, evenly spread from 0 degrees (east). The value
--- at any heading, between two of them, is read off the line between the two nearest.
Core.HEADINGS = 16
function Core.MapAt(values, heading)
	local n = #values
	local f = (heading % 360) / 360 * n
	local i = floor(f)
	local a, b = values[i % n + 1], values[(i + 1) % n + 1]
	return a + (b - a) * (f - i)
end

--- Where the eyes go: the place looking at would tell it the most it does not know, each { W, Age }: how much it
--- matters (W) times how long since it was last seen clearly (Age, s), up to FORGET_S, by when it is as good as
--- unknown. The index of the best, or nil. FORGET_S is a guess.
Core.FORGET_S = 10
function Core.Glance(items)
	local best, pick = 0, nil
	for i, it in ipairs(items) do
		local v = it.W * min(it.Age, Core.FORGET_S)
		if v > best then best, pick = v, i end
	end
	return pick
end

--- Which way is away from everything threatening it, from the Body at px, py: the directions from each threat
--- { x, y, w } to it, each weighed by how much it threatens (w) over how far it is (at least AWAY_NEAR), summed. A
--- unit x, y, or nil when there are none or they cancel out. AWAY_NEAR is a guess.
local AWAY_NEAR = 100
function Core.Away(px, py, threats)
	local ax, ay = 0, 0
	for _, t in ipairs(threats) do
		local dx, dy = px - t[1], py - t[2]
		local d = math.sqrt(dx * dx + dy * dy)
		if d > 1 then
			local w = t[3] / max(d, AWAY_NEAR)
			ax, ay = ax + dx / d * w, ay + dy / d * w
		end
	end
	local l = math.sqrt(ax * ax + ay * ay)
	if l < 1e-9 then return nil end
	return ax / l, ay / l
end

--- How many ways out a place has: lengths[i] is how far a Body could keep going from it in each of the directions
--- around it; each counts in full once it reaches full. 0 a dead end, 1 open all round.
function Core.Routes(lengths, full)
	if #lengths == 0 then return 0 end
	local s = 0
	for _, l in ipairs(lengths) do s = s + min(1, l / full) end
	return s / #lengths
end

--- Advances the sliders by dt seconds in which the Judge saw change c (per second).
function Core.Step(m, c, dt)
	m.Boredom = m.Boredom or 0.5 -- sliders made before Boredom existed
	local target = 1 - min(1, max(0, c) / FIRE)
	if target > m.Boredom then
		m.Boredom = min(target, m.Boredom + dt / Core.BOREDOM_S)
	else
		m.Boredom = m.Boredom + (target - m.Boredom) * min(1, dt * max(1, c / FIRE) / COOL_S)
	end
end

function Core.Boredom(m) return m.Boredom end

-- An injury stays with the body: it heals HEAL hp/s, and while hurt it moves slower (pace PACE_LOW of full at no health
-- left) and reacts slower (reaction from REACT_S whole to REACT_LOW at no health left), in proportion to the health it
-- lacks. All guesses.
local HEAL, PACE_LOW, REACT_S, REACT_LOW = 0.05, 0.4, 0.25, 1
Core.HEAL = HEAL

-- Falls hurt a Body as they hurt a player by default: landing faster than FALL_SAFE (u/s, the engine's safe fall speed)
-- costs FALL_HP, however far it fell.
Core.FALL_SAFE, Core.FALL_HP = 526.5, 10

--- How far a Body can drop without being hurt, under gravity g (u/s^2).
function Core.FallHeight(g) return Core.FALL_SAFE * Core.FALL_SAFE / (2 * max(g, 1)) end

--- The health a landing at speed (u/s, downward) costs.
function Core.FallWound(speed) return speed > Core.FALL_SAFE and Core.FALL_HP or 0 end

--- The share of the life it has left (hp) that a drop of dz (u, negative is down) would cost under gravity g: 0 for a
--- drop it can take unhurt, 1 or more for one that would kill it.
function Core.DropShare(dz, g, hp)
	if dz >= -Core.FallHeight(g) then return 0 end
	return Core.FALL_HP / max(hp, 1e-9)
end

--- What the sliders and its injuries do to the Body now (h: its share of full health, default 1; heal: hp/s it heals on
--- its own, default HEAL): nothing but what is shown. Returns { Pace, Reaction (s), Temperature, Explore, Learn,
--- Health (hp/s), States = { word = 0..1 } }.
function Core.Condition(m, h, heal)
	local hurt = 1 - max(0, min(1, h or 1))
	local states = { stagnant = max(0, 2 * m.Boredom - 1) }
	if hurt > 0 then states.hurt = hurt end
	return { Pace = 1 - (1 - PACE_LOW) * hurt, Reaction = REACT_S + (REACT_LOW - REACT_S) * hurt, Temperature = TEMP,
		Explore = 1, Learn = 1, Health = heal or HEAL, States = states }
end

--- New health after dt s at rate (hp/s), up to max.
function Core.Health(hp, maxHp, rate, dt) return min(maxHp, hp + rate * dt) end

-- The Body's own mind -------------------------------------------------------------------------------------------------

--- Who this Body is: how fast it learns, and how many enemies it expects are out there unseen
--- (Wary, Core.Unseen) before it has met any.
function Core.NewTraits(rng)
	return { Memory = rng(0.15, 0.45), Wary = rng(0.25, 1) }
end

--- A Body's sensors, which are all it knows of seeing, its own and anything else's:
---   Cone  - how wide its gaze reaches: degrees off the facing at which a thing is a third as clear as dead ahead.
---   Yaw, Pitch - how far its head turns from its body (degrees each way).
---   Turn  - how fast its head turns (degrees per second).
--- The values are assumptions, not measurements.
function Core.NewSensors(rng)
	return { Cone = rng(35, 55), Yaw = 80, Pitch = 60, Turn = rng(180, 300) }
end

local function YawPitch(x, y, z)
	return math.deg(math.atan2(y, x)), math.deg(math.atan2(z, math.sqrt(x * x + y * y)))
end

--- How much a Body expects to be in the view of something whose base (body, or anything it cannot see past, such as a
--- gun) faces along base, if it turned its gaze as far as the Body's own sensors could turn (sensors.Yaw, .Pitch): the
--- angle left over beyond those limits, read through the Body's own cone.
function Core.Exposed(from, base, at, sensors)
	local by, bp = YawPitch(base.x, base.y, base.z)
	local ty, tp = YawPitch(at.x - from.x, at.y - from.y, at.z - from.z)
	local dy = math.abs((ty - by + 180) % 360 - 180)
	local dp = math.abs(tp - bp)
	local ry, rp = math.max(0, dy - sensors.Yaw), math.max(0, dp - sensors.Pitch)
	return math.exp(-(ry * ry + rp * rp) / (sensors.Cone * sensors.Cone))
end

--- How much a Body expects to be in the view of something facing along dir from `from`, when it stands at `at`: 1 dead
--- ahead, falling away smoothly with the angle off that facing; cone is the Body's expectation of a gaze's width
--- (degrees). Vectors are { x, y, z } tables or anything with .x .y .z.
function Core.InView(from, dir, at, cone)
	local rx, ry, rz = at.x - from.x, at.y - from.y, at.z - from.z
	local len = math.sqrt(rx * rx + ry * ry + rz * rz)
	local dl = math.sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
	if len < 1e-6 or dl < 1e-6 then return 0 end
	local c = (rx * dir.x + ry * dir.y + rz * dir.z) / (len * dl)
	local angle = math.deg(math.acos(math.max(-1, math.min(1, c))))
	return math.exp(-(angle / cone) ^ 2)
end

-- Belief ---------------------------------------------------------------------------------------------------------------

-- A Body knows seeing only as its own sensors do it, so it first believes anything else sees as it does: its own
-- sensors, copied (Core.Believe). When something strikes in a way that belief cannot explain, the belief grows by what
-- would have allowed it (Core.Surprise), and from then on that thing is judged by what it is believed to be able to do.
-- STRUCK_SEEN: how much in a gaze a struck thing must have been for the strike to be explained. A guess.
local STRUCK_SEEN = 0.3

function Core.Believe(sensors)
	return { Cone = sensors.Cone, Yaw = sensors.Yaw, Pitch = sensors.Pitch, Turn = sensors.Turn }
end

-- Yaw and pitch (degrees, unsigned) from facing dir at `from` to the point at.
local function Off(dir, from, at)
	local by, bp = YawPitch(dir.x, dir.y, dir.z)
	local ty, tp = YawPitch(at.x - from.x, at.y - from.y, at.z - from.z)
	return abs((ty - by + 180) % 360 - 180), abs(tp - bp)
end

--- Something at `from`, facing along dir, struck a thing at `at`; base is the way its body (or a gun, the barrel) faced
--- when last seen, nil if never seen. If belief cannot explain the strike, it grows by what would have allowed it:
---   facing the thing as it struck: it turned onto it farther than believed, so its reach (Yaw, Pitch) grows to the
---   angle between base and the thing;
---   not facing it: it struck what it was not looking at, so its cone grows until the thing was in its gaze.
--- Returns what grew ("reach" or "cone"), or nil when the belief explained it.
function Core.Surprise(belief, from, dir, base, at)
	if Core.InView(from, dir, at, belief.Cone) >= STRUCK_SEEN then
		if not base or Core.Exposed(from, base, at, belief) >= STRUCK_SEEN then return nil end
		local dy, dp = Off(base, from, at)
		belief.Yaw, belief.Pitch = max(belief.Yaw, min(180, dy)), max(belief.Pitch, min(90, dp))
		return "reach"
	end
	local rx, ry, rz = at.x - from.x, at.y - from.y, at.z - from.z
	local len, dl = sqrt(rx * rx + ry * ry + rz * rz), sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
	if len < 1e-6 or dl < 1e-6 then return nil end
	local angle = math.deg(math.acos(max(-1, min(1, (rx * dir.x + ry * dir.y + rz * dir.z) / (len * dl)))))
	belief.Cone = max(belief.Cone, min(180, angle / sqrt(-math.log(STRUCK_SEEN)) + 1e-6))
	return "cone"
end

--- A fresh mind: for every output, a guess at the Want it brings, the change it brings and the harm it brings,
--- as weights over the context. Every Body's guesses are small and wrong in their own way; it expects no harm from
--- anything until something has hurt it.
local CHANGE, HARM = #Core.WANTS + 1, #Core.WANTS + 2
local OUT = HARM -- predicted Want, then change and harm
local SIGHTED = Core.CONTEXT_INDEX.sighted
-- Harm is learned per verb ("look" whatever it looks at) when HARM_BY is "verb": a wound while looking at a spot also
-- teaches about looking at a being, and the context still tells situations apart. "key" learns it per output. Pace is
-- not a verb: walking and running somewhere share what they teach of harm, since a wound lands where it is, not on
-- how fast it moves.
Core.HARM_BY = "verb"
function Core.HarmVerb(key)
	if Core.HARM_BY ~= "verb" or key:sub(1, 2) == "p:" then return key end
	local verb = key:match("^[%a_]+")
	verb = verb:gsub("^walk", "go"):gsub("^run", "go")
	return verb == "go_from" and "go" or verb
end
function Core.NewMind(rng)
	local mind = { W = {}, Count = {}, Danger = {} }
	for i = 1, #Core.CONTEXT do mind.Danger[i] = 0 end
	local shared = {}
	for _, key in ipairs(Core.KEYS) do
		local rows = {}
		for o = 1, OUT do
			local row = {}
			for i = 1, #Core.CONTEXT do row[i] = rng(-0.03, 0.03) end
			if o == HARM then
				for i = 1, #row do row[i] = 0 end
				local verb = Core.HarmVerb(key)
				shared[verb] = shared[verb] or row
				row = shared[verb]
			else
				row[1] = o == CHANGE and rng(0, 0.4) or rng(-0.1, 0.1)
			end
			rows[o] = row
		end
		mind.W[key], mind.Count[key] = rows, 0
	end
	for _, p in ipairs(Core.PRIORITIES) do
		local rows = {}
		for o = 1, OUT do
			local row = {}
			for i = 1, #Core.CONTEXT do row[i] = o == HARM and 0 or rng(-0.03, 0.03) end
			if o == CHANGE then row[1] = rng(0, 0.4) elseif o ~= HARM then row[1] = rng(-0.1, 0.1) end
			rows[o] = row
		end
		mind.W["p:" .. p], mind.Count["p:" .. p] = rows, 0
	end
	return mind
end

--- What the mind expects output key to do in context x: its Want (as a verdict), change and harm (damage / 100, >= 0).
function Core.Predict(mind, key, x)
	local rows, out = mind.W[key], {}
	if not rows then -- an output added after this mind was made
		rows = {}
		mind.W[key], mind.Count[key] = rows, mind.Count[key] or 0
	end
	for o = 1, OUT do
		local row, s = rows[o], 0
		if not row then -- a mind made before this row existed
			row = {}
			for i = 1, #Core.CONTEXT do row[i] = 0 end
			rows[o] = row
		end
		for i = 1, #x do s = s + (row[i] or 0) * x[i] end
		out[o] = s
	end
	local harm = out[HARM]
	if Core.DANGER_SHARE > 0 then
		local d = mind.Danger
		for i = 1, #x do harm = harm + (d[i] or 0) * x[i] end
	end
	local change = out[CHANGE]
	out[CHANGE], out[HARM] = nil, nil
	return out, change, max(0, harm)
end


--- Which channel output key holds: "once" (voice, drop: done once, never held) or "legs".
function Core.Channel(key)
	if key == "voice" or key == "drop" then return "once" end
	return "legs"
end




-- Where an enemy might be looking from. The Body only uses what it knows: the eyes of what it sees looking at it, the
-- places it heard gunfire from, and the line a round that hit it came in on, back to the first thing that would have
-- stopped the shot (reach): the shooter is somewhere on it, at SHOT_AT shares of that reach.
Core.SHOT_AT = { 0.15, 0.35, 0.6, 0.9 }
function Core.ShotGuesses(from, back, reach)
	local out = {}
	for _, f in ipairs(Core.SHOT_AT) do
		local d = reach * f
		out[#out + 1] = { x = from.x + back.x * d, y = from.y + back.y * d, z = from.z + back.z * d }
	end
	return out
end

--- How exposed point p is: how surely at least one of the guessed eyes ({ Pos, W }) sees it there. Each guess is a
--- place eyes may be, W how many are expected there, and los(from, p, guess) how surely eyes there see p (true 1,
--- false or nil 0). Unseen by all of them: exp(-sum of W x seen). One pair of eyes that sees it is enough; a guess
--- that cannot see p never makes it safer. 0 when there are no guesses.
function Core.Exposure(guesses, p, los)
	local seen = 0
	for _, g in ipairs(guesses) do
		local v = los(g.Pos, p, g)
		if v == true then v = 1 elseif not v then v = 0 end
		seen = seen + g.W * v
	end
	return 1 - math.exp(-seen)
end

--- Where an enemy it has not seen might be looking from: past where its own sight ends, since anything nearer it would
--- see. ends: where sight from a place stops along each heading ({ Pos, d }, d how far off), evenly spread. The `wary`
--- enemies it expects unseen (Core.NewTraits) are as likely along any heading, so each end holds wary / #ends of them;
--- an end nearer than near hides none and is left out. A place with few far ends is truly less watched.
--- { Pos, W, D = d }; none when it expects none.
function Core.Unseen(ends, wary, near)
	local out = {}
	if not wary or wary <= 0 then return out end
	for _, e in ipairs(ends) do
		if e.d >= near then out[#out + 1] = { Pos = e.Pos, W = wary / #ends, D = e.d } end
	end
	return out
end


--- What pursuing key (a need or an output) is worth in context x: the net change the Judge has rated it bringing,
--- Boredom's pull toward change (stagnant) or away from it (on fire), less the harm it is expected to bring.
function Core.Worth(mind, key, x, boredom)
	local verdict, change, harm = Core.Predict(mind, key, x)
	return WANT_W * Core.Sum(verdict) + BORED_W * (2 * boredom - 1) * change - Core.LIFE_W * max(0, harm)
end

--- The name of what holds most of its attention w: a priority, or "content" for the attention none of them holds.
function Core.Leading(w)
	local top, name = 1, "content"
	for k = 1, #w do top = top - w[k] end
	for k = 1, #w do
		if w[k] > top then top, name = w[k], Core.PRIORITIES[k] end
	end
	return name
end

--- What the mind chooses: how much each priority weighs now (Core.PRIORITIES; weights summing to at most 1, all 0 when
--- nothing is worth wanting), from x (the Body's own context) and danger (the danger it stands in times how much escape
--- weighs, Act.Escape). Returns the weights and what each priority was worth.
function Core.Priorities(mind, m, x, danger, queue)
	local feared = 0
	for i = 1, #x do feared = feared + (mind.Danger[i] or 0) * x[i] end
	-- Every need is offered fairly, at what it has learned to bring in situations like this: the others the Judge's
	-- verdict and the change, less the harm pursuing them brought (LIFE_W, as for survival). In danger they are worth
	-- little once they have cost it, and it leans on survival because that is the better deal.
	local v = { (danger or 0) + Core.LIFE_W * max(0, feared) }
	for k = 2, #Core.PRIORITIES do
		v[k] = Core.Worth(mind, "p:" .. Core.PRIORITIES[k], x, m.Boredom)
	end
	-- The needs it holds (queue: priority indices, front first). A need whose pull is spent is satisfied and leaves; a new
	-- one joins at the back, the strongest first; one OVERTAKE times stronger than the need ahead of it takes its place.
	queue = queue or {}
	for i = #queue, 1, -1 do
		if v[queue[i]] <= 0 then table.remove(queue, i) end
	end
	local held, joining = {}, {}
	for _, k in ipairs(queue) do held[k] = true end
	for k = 1, #v do
		if v[k] > 0 and not held[k] then joining[#joining + 1] = k end
	end
	table.sort(joining, function(a, b) return v[a] > v[b] end)
	for _, k in ipairs(joining) do queue[#queue + 1] = k end
	for i = 2, #queue do
		local j = i
		while j > 1 and v[queue[j]] > Core.OVERTAKE * v[queue[j - 1]] do
			queue[j], queue[j - 1] = queue[j - 1], queue[j]
			j = j - 1
		end
	end
	-- Its attention is one whole, shared among all it holds: each need by its pull, halved for each place back. Holding
	-- many leaves little for each. Pulls worth less than that whole in all take only what they are worth, and the rest
	-- is idle (Core.Fit): a faint fear with no rival stays faint, and fades as it is forgotten.
	local w, total = {}, 0
	for k = 1, #v do w[k] = 0 end
	for place, k in ipairs(queue) do
		w[k] = v[k] * 0.5 ^ (place - 1)
		total = total + w[k]
	end
	-- Holding nothing, it wants nothing: every weight is 0, and the body goes by what each act is worth in itself and
	-- costs (Core.Fit).
	for k = 1, #w do w[k] = w[k] / max(1, total) end
	return w, v, queue
end

--- How well candidate c serves each priority, as the body measures it: survive, less the harm it expects of the output
--- (learned) and the danger it would leave it in, weighed by how much escape weighs (c.Escape); socialize, what it does
--- for its company (c.Social); explore, how new the place it leaves it is (c.Novel); tinker, the net change it expects to make to the world and its
--- kind, harm to its kind against it (the Judge's verdict, learned); rest, how still it keeps (c.Still). A word or a
--- drop leaves the legs doing what they do (c.Legs): its survival, newness, stillness and how seen it is are theirs.
function Core.Scores(mind, c)
	local verdict, _, harm = Core.Predict(mind, c.Key, c.X)
	local legs = c.Legs or c
	if c.Legs then _, _, harm = Core.Predict(mind, legs.Key, legs.X) end
	local s = { -(harm + (legs.Escape or 0)), c.Social or 0, legs.Novel or 0, Core.Sum(verdict), legs.Still or 0 }
	s.Turn, s.Switch, s.Seen = legs.Turn or 0, legs.Switch or 0, legs.Seen or 0
	return s
end

--- What the body does: every candidate's fit to each priority (Core.Scores) is spread to 0..1 across the candidates (a
--- priority they all serve alike tells them apart not at all), weighed by the priority's weight (w), and summed. Turning
--- takes time (scores.Turn, seconds to brake from how the Body moves now onto how the candidate moves, Act.Momentum),
--- and time spent turning serves nothing else: a candidate loses LAG share of the weight on every priority but
--- survival, LAG = Turn / (LAG_S + Turn). Survival counts turning in its own cost already (Act.Escape). A new move also
--- costs the seconds the legs are measured to lose getting under way on one (scores.Switch, Legs.SwitchLoss), the same
--- share of every priority. The grades are estimates: against the one it already does (held, an index), another's
--- difference counts only as far as the body can tell it from its own judging error (sure, Core.Sure, default 1), and
--- only beyond the lead the luckiest of the other candidates would show by that error alone: the best of many uncertain
--- grades is high by luck (noise, the mean squared change of a grade from one step to the next, Core.Sure; none, no
--- such allowance). The cost of switching is known and counts in full, and so does being seen (Seen, 0..1: 1 less the
--- cover where the option leaves it): cover blocks sightlines whatever it is doing, so every need pays for being seen,
--- as it pays for turning, with no lesson and no alarm. It costs a hurt Body more, as a threat does (hurt, the share of
--- full health it lacks, default 0; LOW_W more at no health left): the less life it has left, the less it can pay for
--- being found. That more falls on the attention survival does not hold: survival counts the injury in its own cost
--- already (Core.Urgency). Attention that no need holds weighs each option by what it is
--- worth in itself (scores.Worth, Core.Worth). Softmax at FIT_T. Returns the index, the totals
--- and the grades as read.
--- Survival (the first score, negated cost) is measured from the safest option, against how far the middle option is
--- from it: the safest 1, the middle 0, worse down to -1. A path far deadlier than the rest then does not flatten them,
--- and danger every option shares cancels out. With no spread below the middle, the whole spread is used.
Core.LAG_S = 2 -- a guess
function Core.Fit(scores, w, held, rng, sure, noise, hurt)
	local n = #scores
	if n == 0 then return nil, {}, {} end
	sure = sure or 1
	-- What acting costs is charged to its whole attention, wanted for something or not. The attention no need holds
	-- (idle) weighs each option by what it is worth in itself (scores.Worth, Core.Worth).
	local total, cost, idle = {}, {}, 1
	for k = 1, #w do idle = idle - w[k] end
	idle = max(0, idle)
	local care = 1 + (1 - w[1]) * Core.LOW_W * max(0, min(1, hurt or 0))
	for i = 1, n do
		local turn, switch = scores[i].Turn or 0, scores[i].Switch or 0
		total[i] = -(1 - w[1]) * turn / (Core.LAG_S + turn)
		cost[i] = switch / (Core.LAG_S + switch) + care * (scores[i].Seen or 0) - idle * (scores[i].Worth or 0)
	end
	for k = 1, #w do
		if w[k] > 0 then
			local lo, hi = math.huge, -math.huge
			for i = 1, n do
				lo, hi = min(lo, scores[i][k]), max(hi, scores[i][k])
			end
			if hi - lo > 1e-9 then
				if k == 1 then
					local sorted = {}
					for i = 1, n do sorted[i] = scores[i][k] end
					table.sort(sorted, function(a, b) return a > b end)
					local scale = hi - sorted[math.ceil(n / 2)]
					if scale <= 1e-9 then scale = hi - lo end
					for i = 1, n do total[i] = total[i] + w[k] * max(-1, 1 - (hi - scores[i][k]) / scale) end
				else
					for i = 1, n do total[i] = total[i] + w[k] * (scores[i][k] - lo) / (hi - lo) end
				end
			end
		end
	end
	-- The luckiest of n - 1 rivals, each differing from the held one by an error of variance noise, leads it by about
	-- sqrt(noise * 2 ln(n - 1)) with nothing real behind it.
	local luck = (held and noise and n > 2) and math.sqrt(noise * 2 * math.log(n - 1)) or 0
	local read, base = {}, held and total[held]
	for i = 1, n do
		read[i] = total[i]
		if base then total[i] = base + sure * (total[i] - base) end
		if base and i ~= held then total[i] = total[i] - luck end
		total[i] = total[i] - cost[i]
	end
	local best = -math.huge
	for i = 1, n do best = max(best, total[i]) end
	local weights, sum = {}, 0
	for i = 1, n do
		weights[i] = exp((total[i] - best) / FIT_T)
		sum = sum + weights[i]
	end
	local roll = rng() * sum
	for i = 1, n do
		roll = roll - weights[i]
		if roll <= 0 then return i, total, read end
	end
	return n, total, read
end

--- How sure the body is of the difference between two of its grades, 0..1: the share of the spread between its options
--- that is real rather than its own judging error. j: { Noise, the mean squared change of one option's grade from one
--- step to the next with nothing else changed (twice its error); Spread, the mean variance of the grades across the
--- options of a step (the real spread plus its error) }. Fully sure until it has measured both.
function Core.Sure(j)
	if not j or not j.Noise or not j.Spread or j.Spread <= 1e-9 then return 1 end
	return max(0, min(1, 1 - j.Noise / (2 * j.Spread)))
end

--- What a stretch of ground has cost the legs, in seconds beyond what its length takes, after one more look at it:
--- lost, the seconds just lost there (time passed less ground covered at the pace asked). With no progress it keeps all
--- it had: a stretch that cannot be crossed grows dearer every time it is tried. With progress it keeps keep (0..1) of
--- it: one that is crossed after all fades.
function Core.StretchLost(had, lost, progressed, keep)
	return (progressed and keep * (had or 0) or (had or 0)) + max(0, lost)
end

--- Running mean: adds value to t[field], counting samples in t[field .. "N"].
function Core.Average(t, field, value)
	local n = (t[field .. "N"] or 0) + 1
	t[field .. "N"] = n
	t[field] = (t[field] or 0) + (value - (t[field] or 0)) / n
end

--- What an option has cost: adds value to its running mean (t[field]) and mean square (t[field .. "Sq"]).
function Core.Cost(t, field, value)
	Core.Average(t, field, value)
	Core.Average(t, field .. "Sq", value * value)
end

--- A guess at what an option will cost, drawn from what it has cost (Core.Cost): its mean plus a normal draw of the
--- error of that mean. An option tried fewer than twice has no measured spread and is drawn below every measured one,
--- in random order, so it gets tried.
function Core.Draw(t, field, rng)
	local n = t[field .. "N"] or 0
	if n < 2 then return -1e9 - rng() end
	local m = t[field]
	local sd = math.sqrt(max(0, (t[field .. "Sq"] or 0) - m * m) * n / (n - 1))
	local z = math.sqrt(-2 * math.log(max(rng(), 1e-12))) * math.cos(2 * math.pi * rng())
	return m + z * sd / math.sqrt(n)
end

--- The index of the option drawn cheapest (Core.Draw) among fields.
function Core.Cheapest(t, fields, rng)
	local best, bestI = math.huge, 1
	for i, f in ipairs(fields) do
		local v = Core.Draw(t, f, rng)
		if v < best then best, bestI = v, i end
	end
	return bestI
end

--- One decision: the mind weighs the priorities, the body picks the candidate that serves them best. x: the Body's own
--- context; held: the index of what its legs already do; sure: how sure it is of its grades (Core.Sure); noise: its
--- judging error as measured; hurt: the share of full health it lacks (Core.Fit). Returns the index, the weights, the totals, the grades as read.
function Core.Decide(mind, m, x, danger, cands, held, rng, queue, given, sure, noise, hurt)
	local w = given or Core.Priorities(mind, m, x, danger, queue)
	local scores = {}
	for i, c in ipairs(cands) do
		scores[i] = Core.Scores(mind, c)
		-- A word or a drop comes on top of what the legs go on doing.
		scores[i].Worth = Core.Worth(mind, c.Key, c.X, m.Boredom) + (c.Legs and Core.Worth(mind, c.Legs.Key, c.Legs.X, m.Boredom) or 0)
	end
	local i, total, read = Core.Fit(scores, w, held, rng, sure, noise, hurt)
	return i, w, total, read
end

-- Moves the harm expected of key in context x by rate x err: DANGER_SHARE of it through the row common to all outputs,
-- the rest through key's own (its verb's) row.
local function HarmStep(mind, key, x, err, rate)
	local norm = 0
	for i = 1, #x do norm = norm + x[i] * x[i] end
	local share = key:sub(1, 2) == "p:" and 0 or Core.DANGER_SHARE -- a need learns the harm pursuing it brought on its own
	local own, common = mind.W[key][HARM], mind.Danger
	local k = rate * err / norm
	for i = 1, #x do
		own[i] = (own[i] or 0) + (1 - share) * k * x[i]
		common[i] = (common[i] or 0) + share * k * x[i]
	end
end

--- After the verdict: each priority learns what putting it first brought in context x, by as much as it was put first
--- (w). Survival learns nothing here: what it is worth is the danger itself.
function Core.Teach(mind, x, w, verdict, change, rate, span, harm)
	for k, p in ipairs(Core.PRIORITIES) do
		local share = (span or 1) * w[k]
		if k > 1 and share > 1e-3 then Core.Learn(mind, "p:" .. p, x, verdict, change, rate, harm or 0, share) end
	end
	-- Attention given to no need rests on all of them alike: a quiet moment teaches each that no harm came.
	local idle = 1
	for k = 1, #w do idle = idle - w[k] end
	if idle > 1e-3 and (harm or 0) <= 0 then
		for k = 2, #Core.PRIORITIES do
			local key = "p:" .. Core.PRIORITIES[k]
			local _, _, expected = Core.Predict(mind, key, x)
			HarmStep(mind, key, x, -expected, (rate or 0.3) * (span or 1) * idle)
		end
	end
end

--- After the verdict: the expectation for key in context x moves toward what happened. harm is the damage taken
--- during the act / 100; nil when its wounds were already learned as they landed (Core.Hurt), and it then leaves harm
--- alone. span (0..1, default 1) is how much of one act's worth of experience this was.
function Core.Learn(mind, key, x, verdict, change, rate, harm, span)
	span = span or 1
	mind.Count[key] = mind.Count[key] + span
	local a = max(rate or 0.3, 1 / max(mind.Count[key], 1)) * span
	local norm = 0
	for i = 1, #x do norm = norm + x[i] * x[i] end
	local predicted, predictedChange, predictedHarm = Core.Predict(mind, key, x)
	local rows = mind.W[key]
	for o = 1, CHANGE do
		local err = o == CHANGE and (change - predictedChange) or (verdict[o] - predicted[o])
		local row, k = rows[o], a * err / norm
		for i = 1, #x do row[i] = (row[i] or 0) + k * x[i] end
	end
	if harm == nil then return end
	local rateHarm = a
	if harm > 0 then rateHarm = max(a, FEAR * span)
	else rateHarm = max(a, Core.RELIEF * (x[SIGHTED] or 0) * span) end
	HarmStep(mind, key, x, harm - predictedHarm, rateHarm)
end

--- A wound as it lands: output key, in the situation the Body is in at that moment (x), brings harm (damage / 100).
function Core.Hurt(mind, key, x, harm)
	if not mind.W[key] or harm <= 0 then return end
	local _, _, predicted = Core.Predict(mind, key, x)
	HarmStep(mind, key, x, harm - predicted, FEAR)
end

function Core.Sum(verdict)
	local s = 0
	for n = 1, #verdict do s = s + verdict[n] end
	return s
end

return Core
