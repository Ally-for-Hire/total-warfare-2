-- What a Body perceives and what it can do. Perceive lists what it can see right now (beings, props and devices in its
-- line of sight, spots it can see around it) and offers every output that can be aimed at each, with the context it would be
-- chosen in (Core.CONTEXT), plus what it is holding now. Outputs are held, like keys: Start switches one on in its
-- channel (legs: going to or from something, taking, pushing, using; gaze: looking) and it stays on until the Body
-- switches it off or replaces it ("stay" lets go of the legs); voice and drop happen once. Drive carries out whatever
-- is held, every tick. Nothing here says what an output is for: that is the Judge's verdict and the Body's learning.
local Core, Judge = TW2.Core, TW2.Judge
local Act = TW2.Act or {}
TW2.Act = Act

local C = Core.CONTEXT_INDEX
local SEE_BEINGS, SEE_PROPS, BEINGS, PROPS, SPOTS = 1500, 800, 5, 4, 6
local NEAR, STEP, MOVING, CARRY_MASS, PUSH_MASS = 300, 48, 50, 35, 400
local EYE = Vector(0, 0, 64)
local Out = {}
local Tr = { mask = MASK_SOLID, output = Out }

local ON_BEING = { "walk_to", "run_to" }
local ON_PROP = { "walk_to", "run_to", "take", "push" }
local ON_SPOT = { "walk_to", "run_to" }
local ON_WAY = { "walk", "run" }
local ON_DEVICE = { "use" }
-- Things in the map a being can work by hand: doors and buttons.
local DEVICES = { prop_door_rotating = true, func_door = true, func_door_rotating = true, func_button = true,
	func_rot_button = true }
local DEVICES_SEEN = 3

local function Clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- Ways ---------------------------------------------------------------------------------------------------------------

-- A way is any heading (degrees), held for as long as it is held. WAYS headings are offered each step, evenly spread
-- and turned by a fresh random amount, so every heading comes up. A place's ways out are measured along WAYS fixed
-- directions (WAY_DIRS). ROUTE_LEN: how far a way must stay clear to count as a way out in full (Core.Routes); WAY_LEN:
-- how far ahead steering looks down a way; WAY_S: how far ahead in time a way is judged (where its legs get it);
-- WAY_MIN: shorter than this is no way at all. All guesses.
local WAYS, ROUTE_LEN, WAY_LEN, WAY_S, WAY_MIN = 8, 400, 600, 3, 64
local ESCAPE_S = WAY_S -- how far ahead getting out of danger is judged (Act.Escape)
local WAY_DIRS = {}
for i = 1, WAYS do
	local a = (i - 1) * 2 * math.pi / WAYS
	WAY_DIRS[i] = Vector(math.cos(a), math.sin(a), 0)
end
local function Turn(d, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	return Vector(d.x * c - d.y * s, d.x * s + d.y * c, 0)
end

-- A Body-sized box, lifted over what it can step on; beings do not block it (they move).
local HullOut = {}
local Hull = { mins = Vector(-13, -13, 18), maxs = Vector(13, 13, 64), mask = MASK_SOLID, output = HullOut,
	filter = function(e) return not (e:IsPlayer() or e:IsNPC() or e:IsNextBot()) end }

--- How far a Body could keep going from pos along the flat direction dir before something stops it, up to len.
function Act.Clear(pos, dir, len)
	Hull.start, Hull.endpos = pos, pos + dir * len
	util.TraceHull(Hull)
	if HullOut.StartSolid then return 0 end
	return HullOut.Fraction * len
end

--- How many ways out pos has (Core.Routes), 0..1. Places are remembered for the moment they were measured in, so
--- every Body asking about the same place this tick shares one measure.
local RouteMemo, RouteMemoAt = {}, -1
function Act.Routes(pos)
	local now = CurTime()
	if now ~= RouteMemoAt then RouteMemo, RouteMemoAt = {}, now end
	local k = math.floor(pos.x / 16) .. ":" .. math.floor(pos.y / 16) .. ":" .. math.floor(pos.z / 16)
	local v = RouteMemo[k]
	if v then return v end
	local lengths = {}
	for i, d in ipairs(WAY_DIRS) do lengths[i] = Act.Clear(pos, d, ROUTE_LEN) end
	v = Core.Routes(lengths, ROUTE_LEN)
	RouteMemo[k] = v
	return v
end

--- Where to steer to keep going along dir from pos: down the most open of the headings near it, the straighter the
--- better. nil when every way near it is shut.
local FAN = { 0, 30, -30, 60, -60, 90, -90 }
local function Ahead(pos, dir)
	local best, goal = 0, nil
	for _, deg in ipairs(FAN) do
		local d = Turn(dir, deg)
		local len = Act.Clear(pos, d, WAY_LEN)
		local score = len * math.cos(math.rad(deg))
		if len >= WAY_MIN and score > best then best, goal = score, pos + d * (len - 16) end
	end
	return goal
end

-- A being's own frame turns with it (its yaw): a place beside it stays beside it as it turns.
local function Beside(ent, offset) return ent:GetPos() + Turn(offset, ent:GetAngles().y) end
local WITH_R = 70 -- how far beside a being it walks with it (a guess)

-- A standable point under p: a floor the Body's own hull fits standing on (not a slab under a low ceiling), over the
-- navmesh its legs route on (within NAV_BELOW of it), when the map has one. nil when there is none.
local NAV_BELOW = 32
local function Ground(p)
	Tr.start, Tr.endpos, Tr.filter = p + Vector(0, 0, 60), p - Vector(0, 0, 400), nil
	util.TraceLine(Tr)
	if not (Out.Hit and not Out.StartSolid and Out.HitNormal.z > 0.7) then return end
	local at = Out.HitPos
	Hull.start, Hull.endpos = at, at
	util.TraceHull(Hull)
	if HullOut.StartSolid or HullOut.Hit then return end
	if navmesh.IsLoaded() and not navmesh.GetNavArea(at + Vector(0, 0, 16), NAV_BELOW + 16) then return end
	return at
end

local Sees = Judge.Sees
local CHEST = Vector(0, 0, 50)
local SIGHTED_S = 2 -- s a reading of being looked at is trusted before it is stale
local WATCHERS = 3 -- strongest gazes weighed for cover
local CLEAR = 0.05 -- how clear in its own gaze a thing must be for the Body to see it at all
local HEARD_SPOTS = 3 -- the newest heard places offered as somewhere to look or go

-- Whether the Body sees ent: clear enough in its own gaze, and nothing in between.
local function InSight(me, ent)
	return Judge.Clarity(me, ent:WorldSpaceCenter()) >= CLEAR and Sees(me, ent)
end

-- Where an enemy might be looking from, from what the Body knows: the eyes of what it sees looking at it (certain),
-- the line each round that hit it came in on (the shooter is somewhere on it: Core.ShotGuesses), and the places it heard
-- gunfire from. All but the gazes it sees now are what it remembers (Core.Recall), weighed by how recent the step it
-- lived them in. { Pos, W, Ent }, at most GUESSES.
local GUESSES, SEEN_W, HEARD_W = 12, 1.5, 0.7
local function Guesses(me, now)
	local out = {}
	-- What watches it is a threat when it is hostile (Judge.Hostile, a known fact), or for the wounds it still remembers
	-- taking from it; more for each such wound. A gaze that is neither is not. What it remembers counts in full until its
	-- step leaves the queue (Core.Recall).
	local harmed = {}
	for _, r in ipairs(Core.Recall(me.Steps, "harm")) do
		local e = r[1].Ent
		if IsValid(e) then harmed[e] = (harmed[e] or 0) + 1 end
	end
	local hostile = {}
	local function Threat(e)
		if hostile[e] == nil then hostile[e] = Judge.Hostile(me, e) end
		return harmed[e] or hostile[e]
	end
	local function W(e) return SEEN_W * math.max(1, harmed[e] or 0) end
	for e, r in pairs(me.SightedBy or {}) do
		if IsValid(e) and not Judge.Kin(e) and Threat(e) and r >= 0.1 and now - (me.SightedAt or -1e9) < SIGHTED_S then
			out[#out + 1] = { Pos = Judge.Facing(e), W = W(e), Ent = e }
		end
	end
	local seen = {}
	for _, r in ipairs(Core.Recall(me.Steps, "harm")) do
		local h = r[1]
		if IsValid(h.Ent) and not seen[h.Ent] and not (me.SightedBy or {})[h.Ent] and InSight(me, h.Ent) then
			seen[h.Ent] = true
			out[#out + 1] = { Pos = Judge.Facing(h.Ent), W = W(h.Ent), Ent = h.Ent }
		end
		if h.From then
			local list = Core.ShotGuesses(h.From, h.Back, h.Reach)
			for _, g in ipairs(list) do out[#out + 1] = { Pos = Vector(g.x, g.y, g.z), W = 1 / #list } end
		end
	end
	-- What hurt it and was seen watching it, and is not seen now, is still out there where it was last seen, for as
	-- long as it remembers seeing it (Core.Recall).
	local known = {}
	for _, g in ipairs(out) do
		if g.Ent then known[g.Ent] = true end
	end
	-- A hostile it can see is a threat wherever it looks.
	for e in pairs(me.Models or {}) do
		if IsValid(e) and not known[e] and not seen[e] and hostile[e] ~= false and Judge.Hostile(me, e) and InSight(me, e) then
			known[e] = true
			out[#out + 1] = { Pos = Judge.Facing(e), W = W(e), Ent = e }
		end
	end
	for _, kind in ipairs({ "sighted", "hostile" }) do
		for _, r in ipairs(Core.Recall(me.Steps, kind)) do
			local e = r[1].Ent
			if IsValid(e) and not known[e] and Threat(e) then
				known[e] = true
				out[#out + 1] = { Pos = r[1].Pos, W = W(e), Ent = e }
			end
		end
	end
	for _, r in ipairs(Core.Recall(me.Steps, "heard")) do
		if r[1].Kind == "gunfire" or r[1].Kind == "nearmiss" then out[#out + 1] = { Pos = r[1].Pos + EYE, W = HEARD_W } end
	end
	for i = #out, GUESSES + 1, -1 do out[i] = nil end
	-- How far each can reach: at least as far as it is from the Body now, and as far as it has been seen to strike.
	-- Whether it is hostile (Judge.Hostile): one that wants to harm the Body turns to look for it (Seen).
	local pos = me:GetPos() + CHEST
	for _, g in ipairs(out) do
		local m = g.Ent and me.Models and me.Models[g.Ent]
		g.Range = math.max(g.Pos:Distance(pos), m and m.Range or 0)
		if g.Ent then g.Hostile = Judge.Hostile(me, g.Ent) end
	end
	return out
end

-- Walls and props block a line of sight; beings do not (they are not cover), nor does the guessed watcher itself.
local LosMe, LosSkip
local function LosPass(e) return e ~= LosMe and e ~= LosSkip and not (e:IsPlayer() or e:IsNPC() or e:IsNextBot()) end
local function Los(from, p, g)
	LosSkip = g.Ent
	Tr.start, Tr.endpos, Tr.filter = from, p + CHEST, LosPass
	util.TraceLine(Tr)
	return not Out.Hit
end

-- How unseen it expects to be standing at spot: the share of the places an enemy might be looking from (Guesses)
-- that would not see it there: blocked by a wall or prop, or, for what it can see, outside its expected view.
local GuessAt, GuessList
local function Guessed(me, now)
	if GuessAt ~= now or GuessList.Me ~= me then GuessAt, GuessList = now, Guesses(me, now) GuessList.Me = me end
	return GuessList
end
-- A watcher sees only what it could bring into view by turning as far as it is believed to; a hostile wants to find
-- the Body and turns as far as it takes, so only walls and distance hide it from one.
local function Seen(from, p, g)
	if g.Ent and not g.Hostile then
		local _, r = Judge.InView(LosMe, g.Ent, p)
		if r < 0.1 then return 0 end
	end
	if not Los(from, p, g) then return 0 end
	local d = from:Distance(p + CHEST)
	return Core.SeenAt(d) * Core.SeenCost(d, g.Range or d)
end
-- How seen a place is by the enemies it has not met (Traits.Wary): an unseen enemy could be anywhere, so it is how far
-- sightlines run from the place itself along UNSEEN_DIRS headings (Core.Unseen), each far one holding its share, seen
-- from that far as any watcher sees (Core.SeenAt, Core.SeenCost). Walls are what cut sightlines short. The world's
-- walls stand still, so a place's sightlines are kept SIGHT_S and shared by every Body. SIGHT_S is a guess.
local UNSEEN_DIRS, UNSEEN_NEAR, SIGHT_S = 8, 256, 5
local SightMemo, SightMemoAt = {}, -1e9
local function Sightlines(spot)
	local now = CurTime()
	if now - SightMemoAt > SIGHT_S then SightMemo, SightMemoAt = {}, now end
	local k = math.floor(spot.x / 32) .. ":" .. math.floor(spot.y / 32) .. ":" .. math.floor(spot.z / 32)
	local ends = SightMemo[k]
	if ends then return ends end
	ends = {}
	local eye = spot + EYE
	for i = 1, UNSEEN_DIRS do
		local a = math.rad(i * 360 / UNSEEN_DIRS)
		local d = Vector(math.cos(a), math.sin(a), 0)
		Tr.start, Tr.endpos, Tr.filter = eye, eye + d * Core.SEEN_RANGE, Hull.filter
		util.TraceLine(Tr)
		local len = Out.Fraction * Core.SEEN_RANGE
		ends[i] = { Pos = eye + d * len, d = len }
	end
	SightMemo[k] = ends
	return ends
end
local function UnseenAt(me, spot)
	local wary = me.Traits and me.Traits.Wary
	if not wary or wary <= 0 then return 0 end
	local seen = 0
	for _, g in ipairs(Core.Unseen(Sightlines(spot), wary, UNSEEN_NEAR)) do
		seen = seen + g.W * Core.SeenAt(g.D) * Core.SeenCost(g.D, g.D)
	end
	return seen
end
-- How covered a place is: unseen by every place an enemy might be looking from (Guesses) and by the enemies it has not
-- met (UnseenAt), each pair of eyes on its own (Core.Exposure).
local function Covered(me, spot)
	local guesses = Guessed(me, CurTime())
	local unseen = UnseenAt(me, spot)
	if #guesses == 0 and unseen <= 0 then return 1 end
	LosMe = me
	return Clamp((1 - Core.Exposure(guesses, spot, Seen)) * math.exp(-unseen), 0, 1)
end

--- Every place it believes an enemy might be looking from now ({ Pos, W, Ent, Range }, Guesses).
function Act.Threats(me) return Guessed(me, CurTime()) end

--- How exposed the Body is where it stands now, to every place an enemy might be looking from (0 when it knows of none),
--- and whether it knows of any. Enemies it has not met make it less covered, but are no alarm.
function Act.Exposure(me)
	return 1 - Covered(me, me:GetPos()), #Guessed(me, CurTime()) > 0
end

-- What it sees of something it could aim at.
local function Aspect(me, pos, x, vel)
	local d = pos - me:GetPos()
	x[C.near] = d:LengthSqr() < NEAR * NEAR and 1 or 0
	x[C.higher] = d.z > STEP and 1 or 0
	x[C.lower] = d.z < -STEP and 1 or 0
	x[C.moving] = vel and vel:LengthSqr() > MOVING * MOVING and 1 or 0
end

local function Base(own)
	local x = {}
	for i = 1, #own do x[i] = own[i] end
	return x
end

local function Offer(out, own, aim, target, pos, outputs, fill)
	for _, output in ipairs(outputs) do
		local key = output .. ":" .. aim
		local x = Base(own)
		fill(x)
		out[#out + 1] = { Key = key, X = x, Target = target, Pos = pos }
	end
end

-- The Body's own part of the context: its state, and where it stands. Also returns what threatens it.
local function Own(me, pos, now)
	local m = me.Meters
	local own = {}
	for i = 1, #Core.CONTEXT do own[i] = 0 end
	own[C.bias] = 1
	local danger = 0
	for _, r in ipairs(Core.Recall(me.Steps, "danger")) do danger = math.max(danger, r[1].V * r[2]) end
	own[C.danger] = Clamp(danger, 0, 1)
	local fresh = now - (me.SightedAt or -1e9) < SIGHTED_S
	own[C.sighted] = fresh and me.Sighted or 0
	own[C.exposed] = fresh and me.Exposed or 0
	own[C.hurt] = 1 - me:Health() / me:GetMaxHealth()
	own[C.bored] = Core.Boredom(m)
	own[C.company] = Clamp((me.Company or 0) / 3, 0, 1)
	own[C.sheltered] = Judge.Overhead(pos) == "roof" and 1 or 0
	own[C.covered] = Covered(me, pos)
	own[C.holding] = IsValid(me.Held) and 1 or 0
	own[C.routes] = Act.Routes(pos)
	return own
end

-- Context entries that describe the Body itself; the rest describe the target of an output. A spot's covered is the
-- spot's, any other output's is where the Body stands.
local SELF = { C.bias, C.danger, C.sighted, C.exposed, C.hurt, C.bored, C.company, C.sheltered, C.holding }

--- The context an output chosen earlier (c) is in now: the target as it was, the Body as it is this moment.
function Act.Now(me, c)
	local own = Own(me, me:GetPos(), CurTime())
	local x = {}
	for i = 1, #Core.CONTEXT do x[i] = c.X and c.X[i] or 0 end
	for _, i in ipairs(SELF) do x[i] = own[i] end
	if c.Pos and (c.Key:find(":spot", 1, true) or c.Way) then
		-- The place's cover and ways out as they are now, from where the eyes are now.
		x[C.covered], x[C.routes] = Covered(me, c.Pos), Act.Routes(c.Pos)
	else
		x[C.covered], x[C.routes] = own[C.covered], own[C.routes]
	end
	if IsValid(c.Target) then
		Aspect(me, c.Target:GetPos(), x, c.Target:GetVelocity())
		if c.Key:find(":being", 1, true) then x[C.sighting] = (me.SightedBy or {})[c.Target] or 0 end
	elseif c.Pos then
		Aspect(me, c.Pos, x)
	end
	return x
end

--- What it holds now, as it stands this moment ({ legs = ... }; legs let go is "stay"). An output whose target is gone is
--- not held.
function Act.Held(me)
	local out = {}
	local legs = me.Legs
	if legs and (not legs.Target or IsValid(legs.Target)) then
		out.legs = { Key = legs.Key, Target = legs.Target, Pos = legs.Pos, X = legs.X, Held = true,
			Way = legs.Way, Dir = legs.Dir, Offset = legs.Offset }
	elseif not legs then
		out.legs = { Key = "stay", Held = true }
	end
	for _, c in pairs(out) do c.X = Act.Now(me, c) end
	return out
end

-- Marks what it already holds in the list (the same output on the same target): when it switches, it switches to
-- something else.
local function Same(a, b)
	if a.Key == "run_from:danger" then return b.Key == a.Key end
	return a.Key == b.Key and a.Target == b.Target and a.Way == b.Way and (a.Target ~= nil or a.Way ~= nil or a.Pos == b.Pos)
end
local function OfferHeld(me, out)
	for _, c in ipairs(out) do
		if (me.Legs and Same(c, me.Legs)) or (not me.Legs and c.Key == "stay") then c.Held = true end
	end
end

-- Offers the way along heading (degrees) from pos, for each of outputs, if it is a way at all: seen as one place, as
-- far as running would get it in WAY_S (or as far as it is clear), walking or running; walking only gets there later.
local function OfferWay(out, me, own, pos, heading, outputs)
	local a = math.rad(heading)
	local d = Vector(math.cos(a), math.sin(a), 0)
	local len = Act.Clear(pos, d, me.RunSpeed * WAY_S)
	if len < WAY_MIN then return end
	local p = pos + d * (len - 16)
	local at = Ground(p) or p
	local roofed, covered, routes = Judge.Overhead(at) == "roof" and 1 or 0, Covered(me, at), Act.Routes(at)
	local first = #out + 1
	Offer(out, own, "way", nil, at, outputs, function(x)
		Aspect(me, at, x)
		x[C.roofed], x[C.covered], x[C.routes] = roofed, covered, routes
	end)
	for k = first, #out do out[k].Way, out[k].Dir = heading, d end
end

-- Which way is away from danger now (a flat unit vector). With the mind's map of the ways out: the heading on it that
-- is open from where the Body stands now and costs least over the next ESCAPE_S: its danger on the map once on it, and
-- the danger of the way it runs now for as long as braking onto it takes (Core.EscapeCost). The body keeps to the
-- mind's direction and finds its own way round what blocks it. Without one: away from every place an enemy might be looking from (Guesses), the nearer
-- and the more it has hurt, the more (Core.Away). nil when it knows of none.
local function AwayDir(me)
	local pos = me:GetPos()
	local map = me.Directive and me.Directive.Map
	if map then
		local vel = me:GetVelocity()
		vel.z = 0
		local accel = math.max(me.loco:GetAcceleration(), 1)
		local now = vel:LengthSqr() > 1 and Core.MapAt(map, math.deg(math.atan2(vel.y, vel.x))) or 0
		local best, bestDir
		for h = 1, #map do
			local a = math.rad((h - 1) * 360 / #map)
			local d = Vector(math.cos(a), math.sin(a), 0)
			local brake = (vel - d * math.max(0, vel:Dot(d))):Length() / accel
			local cost = Core.EscapeCost(now, map[h], brake, ESCAPE_S)
			if (not best or cost < best) and Act.Clear(pos, d, WAY_MIN * 2) >= WAY_MIN * 2 then best, bestDir = cost, d end
		end
		if bestDir then return bestDir end
	end
	local threats = {}
	for _, g in ipairs(Guessed(me, CurTime())) do threats[#threats + 1] = { g.Pos.x, g.Pos.y, g.W } end
	local x, y = Core.Away(pos.x, pos.y, threats)
	if x then return Vector(x, y, 0) end
end

-- Offers running from danger, seen as the place it would be once it had run a way off: down the most open heading
-- near the way away (FAN).
local function OfferAway(out, me, own, pos)
	local away = AwayDir(me)
	if not away then return end
	local heading = math.deg(math.atan2(away.y, away.x))
	for _, deg in ipairs(FAN) do
		local first = #out + 1
		OfferWay(out, me, own, pos, heading + deg, { "run_from" })
		if out[first] then
			out[first].Key = "run_from:danger"
			return
		end
	end
end

--- Everything the Body could do now, as candidates { Key, X, Target, Pos }.
function Act.Perceive(me)
	local pos, now = me:GetPos(), CurTime()
	local own = Own(me, pos, now)
	local out = {}

	-- Beings: the strongest gazes on it first (a gun counts: it is something that looks), then the nearest living ones
	-- it can see. Every one carries how much it is expected to be looking at the Body.
	local gazes = me.SightedBy or {}
	local seen = {}
	for e, r in pairs(gazes) do
		if IsValid(e) then seen[#seen + 1] = { e, r } end
	end
	table.sort(seen, function(a, b) return a[2] > b[2] end)
	for i = 1, #seen do seen[i] = seen[i][1] end
	local first = math.min(#seen, WATCHERS)
	for i = #seen, first + 1, -1 do seen[i] = nil end
	local near, taken = {}, {}
	for _, e in ipairs(seen) do taken[e] = true end
	for _, e in ipairs(ents.FindInSphere(pos, SEE_BEINGS)) do
		if e ~= me and Judge.Living(e) and not taken[e] then near[#near + 1] = e end
	end
	table.sort(near, function(a, b) return a:GetPos():DistToSqr(pos) < b:GetPos():DistToSqr(pos) end)
	for _, e in ipairs(near) do seen[#seen + 1] = e end
	local n = 0
	for k, e in ipairs(seen) do
		if n >= BEINGS + first then break end
		if k <= first or InSight(me, e) then
			n = n + 1
			local bond = me.Bonds[e] or 0
			Offer(out, own, "being", e, nil, ON_BEING, function(x)
				Aspect(me, e:GetPos(), x, e:GetVelocity())
				x[C.hostile], x[C.kin] = Judge.Hostile(me, e) and 1 or 0, Clamp(bond, 0, 1)
				x[C.sighting] = gazes[e] or 0
			end)
			-- Going to a being is going beside it, on the side it is on now, in the being's own frame: it moves with it.
			local rel = pos - e:GetPos()
			rel.z = 0
			rel = rel:LengthSqr() > 1 and rel:GetNormalized() * WITH_R or Vector(WITH_R, 0, 0)
			local offset = Turn(rel, -e:GetAngles().y)
			for k2 = #out, 1, -1 do
				if out[k2].Target ~= e then break end
				out[k2].Offset = offset
			end
		end
	end

	local props = {}
	for _, e in ipairs(ents.FindInSphere(pos, SEE_PROPS)) do
		if Judge.LooseProp(e, PUSH_MASS) and not IsValid(e.TW2Holder) then props[#props + 1] = e end
	end
	table.sort(props, function(a, b) return a:GetPos():DistToSqr(pos) < b:GetPos():DistToSqr(pos) end)
	n = 0
	local holding = IsValid(me.Held)
	for _, e in ipairs(props) do
		if n >= PROPS then break end
		if InSight(me, e) then
			n = n + 1
			local light = e:GetPhysicsObject():GetMass() <= CARRY_MASS
			local outputs = {}
			for _, o in ipairs(ON_PROP) do
				if o ~= "take" or (light and not holding) then outputs[#outputs + 1] = o end
			end
			Offer(out, own, "prop", e, nil, outputs, function(x) Aspect(me, e:GetPos(), x, e:GetVelocity()) end)
		end
	end

	n = 0
	for _, e in ipairs(ents.FindInSphere(pos, SEE_PROPS)) do
		if n >= DEVICES_SEEN then break end
		if DEVICES[e:GetClass()] and InSight(me, e) then
			n = n + 1
			Offer(out, own, "device", e, nil, ON_DEVICE, function(x) Aspect(me, e:WorldSpaceCenter(), x) end)
		end
	end

	-- Spots: places it can see now, around where its head points.
	local eye = pos + EYE
	local headYaw = me:GetAngles().y + (me.HeadYaw or 0)
	local cone = me.Sensors.Cone
	for _ = 1, SPOTS do
		local a, d = math.rad(headYaw + math.Rand(-1.5, 1.5) * cone), math.Rand(200, 1200)
		local dir = Vector(math.cos(a), math.sin(a), math.Rand(-0.3, 0.3))
		dir:Normalize()
		Tr.start, Tr.endpos, Tr.filter = eye, eye + dir * d, me
		util.TraceLine(Tr)
		local spot = Ground(Out.HitPos - dir * 24)
		if spot and Judge.Clarity(me, spot + EYE) < CLEAR then spot = nil end
		if spot then
			local roofed, covered, routes = Judge.Overhead(spot) == "roof" and 1 or 0, Covered(me, spot), Act.Routes(spot)
			Offer(out, own, "spot", nil, spot, ON_SPOT, function(x)
				Aspect(me, spot, x)
				x[C.roofed], x[C.covered], x[C.routes] = roofed, covered, routes
			end)
		end
	end

	-- Places it remembers hearing something come from: it knows where they are without seeing them.
	for k, r in ipairs(Core.Recall(me.Steps, "heard")) do
		local h = r[1]
		if k <= HEARD_SPOTS then
			local spot = Ground(h.Pos)
			if spot then
				local roofed, covered, routes = Judge.Overhead(spot) == "roof" and 1 or 0, Covered(me, spot), Act.Routes(spot)
				Offer(out, own, "spot", nil, spot, ON_SPOT, function(x)
					Aspect(me, spot, x)
					x[C.roofed], x[C.covered], x[C.routes], x[C.heard] = roofed, covered, routes, 1
				end)
			end
		end
	end

	-- Ways: every direction it could set off in, seen as the place it would be once it had gone a way down it.
	local turn = math.Rand(0, 360 / WAYS)
	for i = 1, WAYS do OfferWay(out, me, own, pos, turn + (i - 1) * 360 / WAYS, ON_WAY) end
	-- The way it is going is always one of them, exactly as it is.
	local legs = me.Legs
	if legs and legs.Way and legs.Key ~= "run_from:danger" then OfferWay(out, me, own, pos, legs.Way, { legs.Output or legs.Key:match("^(%a+)") }) end

	for _, key in ipairs({ "stay", "voice" }) do out[#out + 1] = { Key = key, X = Base(own) } end
	if holding then out[#out + 1] = { Key = "drop", X = Base(own) } end
	OfferAway(out, me, own, pos)
	OfferHeld(me, out)
	Act.Social(me, out)
	Act.Escape(me, out)
	Act.Momentum(me, out)
	return out
end

-- Where something aimed at is now (a being or prop moves); for a being it walks with, the place beside it.
local function Where(c)
	if c.Target then
		if not IsValid(c.Target) then return nil end
		if c.Offset then return Beside(c.Target, c.Offset) end
		return c.Target:GetPos()
	end
	return c.Pos
end

-- Where an option would leave the Body: a place it goes to, how far down a way it looked, or where it stands.
local function After(me, c)
	local pos = me:GetPos()
	if c.Way then return c.Pos or pos end
	if c.Key:find("_to:", 1, true) then return Where(c) or pos end
	return pos
end

--- What getting out of danger each option is worth: c.Escape, the danger it expects to stand in over the next ESCAPE_S
--- seconds (Core.EscapeCost) times how much escape weighs now (Core.Urgency: always heavily, more as health runs low or
--- falls fast), so getting out outweighs the harm it has learned to expect of an output. It also sets me.Danger, what
--- staying put would cost, weighed the same: what survival is worth to the mind. The danger is the Judge's own (Core.Endangered) where it stands now and where the option leaves it,
--- reached as fast as its legs carry it there: the time to turn what it is doing now onto the new heading (its velocity
--- changed at its acceleration, so turning back costs most), then the way there. A wound means it has been found: where
--- it stands it is found while any wound is remembered (Core.Recall), however covered it thinks it is. A place is judged where the option says how covered and open it is (a spot, a way); anything else leaves it
--- where it is. Wounded with no enemy known, it is taken to be seen from everywhere: only the ways out tell places apart.
--- With no enemy known, no wound remembered and no injury carried there is nothing to escape, and escape weighs nothing.
--- How urgent it is scales with how surely it believes something threatens it: the summed weight of its guesses (at
--- most 1), its newest wound as remembered, so a faint memory far off barely moves it, or the injury it still carries
--- (the share of its health it lacks): the memory of a wound fades over unharmed steps, the wound itself only as it
--- heals. Each remembered wound counts by the share of the life it took (Core.WoundShare), and each hostile in sight by
--- the wound it is expected to give (Core.Foreseen), before it has given any, for as long as it remembers seeing it.
--- ESCAPE_S is a guess.
local ARRIVED = 40 -- as close as a precision move gets to a spot
local PACK_R = 250 -- how near others of its kind share a danger with it (as the Judge counts company)
function Act.Escape(me, cands)
	local pos = me:GetPos()
	local exposure, known = Act.Exposure(me)
	-- Others of its kind near where each option leaves it (passed to Core.Endangered, which no longer lowers danger for them).
	local kin = {}
	for b in pairs(TW2.Bodies) do
		if b ~= me and IsValid(b) then kin[#kin + 1] = b:GetPos() end
	end
	local function Pack(p)
		local n = 0
		for _, k in ipairs(kin) do
			if (k - p):Length2DSqr() < PACK_R * PACK_R then n = n + 1 end
		end
		return n
	end
	local company = Pack(pos)
	local function Danger(seen, routes, at) return Core.Endangered(known and seen or 1, Pack(at), routes, true) end
	local own = Own(me, pos, CurTime())
	local wounded, loss = 0, 0
	for _, r in ipairs(Core.Recall(me.Steps, "harm")) do
		wounded = 1
		loss = loss + (r[1].Share or (r[1].Damage or 0) / 100) * r[2]
	end
	local health = me:Health() / me:GetMaxHealth()
	local injury = 1 - math.max(0, math.min(1, health))
	-- A hostile is a wound to come: what it can do, it wants to (Core.Foreseen). One it sees is remembered where it was,
	-- and counts for as long as it is remembered (Core.Recall), out of sight or not.
	local foreseen = 0
	if me.Steps then
		for e in pairs(me.Models or {}) do
			if IsValid(e) and Judge.Hostile(me, e) and InSight(me, e) then
				Core.Remember(me.Steps, "hostile", { Ent = e, Pos = e:GetPos() }, e)
			end
		end
		local counted = {}
		for _, r in ipairs(Core.Recall(me.Steps, "hostile")) do
			local e = r[1].Ent
			if IsValid(e) and not counted[e] and Judge.Hostile(me, e) then
				counted[e] = true
				foreseen = foreseen + Core.Foreseen(Judge.Capability(e), me:Health()) * r[2]
			end
		end
	end
	loss = loss + foreseen
	if not known and wounded <= 0 and injury <= 0 and foreseen <= 0 then
		for _, c in ipairs(cands) do c.Escape = 0 end
		me.Urgency, me.Danger = 0, 0
		return
	end
	local belief = 0
	for _, g in ipairs(Guessed(me, CurTime())) do belief = belief + g.W end
	local urgency = Core.Urgency(health, loss) * math.min(1, math.max(belief, wounded, injury, foreseen))
	me.Urgency = urgency
	local here = Core.Endangered(math.max(known and exposure or 1, wounded), company, own[C.routes], true)
	me.Danger = urgency * Core.EscapeCost(here, here, 0, ESCAPE_S)
	local pace = me.Cond and me.Cond.Pace or 1
	local vel = me:GetVelocity()
	vel.z = 0
	local accel = math.max(me.loco:GetAcceleration(), 1)
	local placed = {} -- a target's place, measured once for every option that goes to it
	local map = me.Directive and me.Directive.Map
	for _, c in ipairs(cands) do
		local there, t, now = here, 0, here
		local at, seen, routes
		if c.Pos and (c.Way or c.Key:find(":spot", 1, true)) then
			at, seen, routes = c.Pos, 1 - c.X[C.covered], c.X[C.routes]
		elseif c.Target then
			-- Going to a being or a thing: judged where it is now (beside it, for a being it walks with).
			at = Where(c)
			if at then
				local key = c.Target:EntIndex() .. (c.Offset and "b" or "")
				local p = placed[key]
				if not p then
					p = { 1 - Covered(me, at), Act.Routes(at) }
					placed[key] = p
				end
				seen, routes = p[1], p[2]
			end
		end
		if at then
			local speed = (c.Key:find("^run") and me.RunSpeed or me.WalkSpeed) * pace
			local to = at - pos
			to.z = 0
			local dist = to:Length()
			-- Somewhere it already stands is where it stands: as found as it is here.
			if dist > ARRIVED then
				local turn = (to * (speed / dist) - vel):Length() / accel
				there, t = Danger(seen, routes, at), turn + dist / math.max(speed, 1)
			end
			-- On the way it is as deadly as the mind last judged running that heading (its map, Act.EscapeMap: what sees
			-- the way, how boxed in it gets); with no map yet, as deadly as where it stands. On the move it is harder to
			-- hit (Core.Dodged): on the way, and all the time down a way that never ends.
			local along = here
			if map and dist > ARRIVED then along = Core.MapAt(map, math.deg(math.atan2(to.y, to.x))) end
			now = Core.Dodged(along, speed / math.max(me.RunSpeed, 1))
			if c.Way then there = Core.Dodged(there, speed / math.max(me.RunSpeed, 1)) end
		end
		c.Escape = urgency * Core.EscapeCost(now, there, t, ESCAPE_S)
	end
end

--- The mind's knowledge of escape: how dangerous running each of Core.HEADINGS headings from here would be, as a map the
--- body steers by until the mind thinks again. For each heading: how seen it expects to be along the way (cover from
--- every place an enemy might be looking from, at MAP_SAMPLES points down as far as it would run in ESCAPE_S or as far as
--- the way is clear), how many ways out there are where it ends, and how many of its kind are along it
--- (Core.Endangered). Headings it reported being seen or hurt on since the mind last thought (report: per heading, steps
--- moving that way, and how many of them seen or wounded) count up to REPORT_W more. nil when it knows of no enemy
--- and remembers no wound. MAP_SAMPLES and REPORT_W are guesses.
local MAP_SAMPLES, REPORT_W = 4, 1
function Act.EscapeMap(me, report)
	local guesses = Guessed(me, CurTime())
	local known = #guesses > 0
	if not known and #Core.Recall(me.Steps, "harm") == 0 then return nil end
	local pos = me:GetPos()
	local kin = {}
	for b in pairs(TW2.Bodies) do
		if b ~= me and IsValid(b) then kin[#kin + 1] = b:GetPos() end
	end
	local map = {}
	for h = 1, Core.HEADINGS do
		local a = math.rad((h - 1) * 360 / Core.HEADINGS)
		local d = Vector(math.cos(a), math.sin(a), 0)
		local len = math.max(Act.Clear(pos, d, me.RunSpeed * ESCAPE_S), 1)
		local seen = 0
		for s = 1, MAP_SAMPLES do
			local p = pos + d * (len * s / MAP_SAMPLES)
			seen = seen + (known and 1 - Covered(me, Ground(p) or p) or 1)
		end
		local mid, n = pos + d * (len / 2), 0
		for _, k in ipairs(kin) do
			if (k - mid):Length2DSqr() < PACK_R * PACK_R then n = n + 1 end
		end
		local v = Core.Endangered(seen / MAP_SAMPLES, n, Act.Routes(pos + d * len), true)
		local moved = report and report.N[h] or 0
		if moved > 0 then v = v * (1 + REPORT_W * math.min(1, (report.Seen[h] or 0) / moved)) end
		map[h] = v
	end
	return map
end

local SOCIAL_W, MODELED, SEEN_MIN, NEAR_R = 2, 3, 3, 1500
local CROWD_R = 150

--- Social worth of every option (c.Social): for the beings it has watched long enough, most weighty first, how each
--- option would change their prospects (Core.Others.Value): help those whose goals align, counter those whose do not.
function Act.Social(me, cands)
	local Others = Core.Others
	local list = {}
	for e, m in pairs(me.Models or {}) do
		if IsValid(e) and m.Seen >= SEEN_MIN and m.At and m.At:DistToSqr(me:GetPos()) < 2 * NEAR_R * 2 * NEAR_R then
			list[#list + 1] = { e, m, math.abs(m.Align or 0) * (m.Capability or 0.2) }
		end
	end
	if #list == 0 then return end
	table.sort(list, function(a, b) return a[3] > b[3] end)
	for i = #list, MODELED + 1, -1 do list[i] = nil end
	local pos = me:GetPos()
	-- What each is expected to do next: the place it is likeliest to go.
	for _, l in ipairs(list) do
		local e, m = l[1], l[2]
		local at = e:GetPos()
		local dests, moves = Others.Moves({ x = at.x, y = at.y, z = at.z }, 100, { x = pos.x, y = pos.y, z = pos.z })
		local p, best, bi = Others.Predict(m, moves), -1, 1
		for i, v in ipairs(p) do if v > best then best, bi = v, i end end
		l.Next = dests[bi] and Vector(dests[bi].x, dests[bi].y, at.z) or at
		l.Eye = e:EyePos()
	end
	local function Near(p, e) return math.max(0, 1 - p:Distance(e:GetPos()) / NEAR_R) end
	local function Visible(p, l)
		Tr.start, Tr.endpos, Tr.filter = l.Eye, p + CHEST, { me, l[1] }
		util.TraceLine(Tr)
		return Out.Hit and 0 or 1
	end
	local now = {}
	for i, l in ipairs(list) do now[i] = { Near(pos, l[1]), Visible(pos, l) } end
	local cache = {}
	for _, c in ipairs(cands) do
		local p = After(me, c)
		local key = math.floor(p.x / 16) .. ":" .. math.floor(p.y / 16)
		local v = cache[key]
		if not v then
			local entries = {}
			for i, l in ipairs(list) do
				entries[i] = { Model = l[2], Align = l[2].Align or 0, Capability = l[2].Capability or 0.2, Now = now[i],
					Then = { Near(p, l[1]), Visible(p, l) }, Crowd = math.max(0, 1 - p:Distance(l.Next) / CROWD_R) }
			end
			v = SOCIAL_W * Others.Value(entries)
			cache[key] = v
		end
		c.Social = v
	end
end


--- The Body's own context now: what the mind weighs its priorities in.
function Act.Context(me) return Own(me, me:GetPos(), CurTime()) end

--- What the body measures of each option beyond its danger and company: how new the place it leaves it is (c.Novel:
--- the Judge's own count of how often it has been there), how still it keeps (c.Still: 1 standing, none running,
--- walking between) and how seen it would be where it leaves it (c.Seen: 1 less its cover, from every place an enemy
--- might be looking from, met or unseen). A word or a drop leaves the legs as they are: it is judged with what the legs already do
--- (options[held], c.Legs).
local function Still(me, c)
	if c.Key == "stay" then return 1 end
	if c.Key:find("^run") then return 0 end
	return 1 - me.WalkSpeed / math.max(me.RunSpeed, 1)
end
function Act.Measure(me, options, held)
	local visits = me.Visits or {}
	for _, c in ipairs(options) do
		c.Novel = 1 / (1 + (visits[Judge.CellKey(After(me, c))] or 0) / 5)
		c.Still = Still(me, c)
		c.Seen = 1 - (c.X and c.X[C.covered] or 1)
	end
	local legs = held and options[held]
	if not legs then return end
	for _, c in ipairs(options) do
		if Core.Channel(c.Key) == "once" then c.Legs = legs end
	end
end

local MOVE = {
	walk_to = { to = true }, run_to = { to = true, run = true }, walk = { way = true }, run = { way = true, run = true },
	run_from = { way = true, run = true, away = true },
	take = { to = true, reach = 50 }, push = { to = true, reach = 60 }, use = { to = true, reach = 80 },
}
local REPATH_S, REACHED = 1, 60 -- a way is looked down again each REPATH_S, or once it is within REACHED of where it steered
local AWAY_S = 0.5 -- running from danger chooses its way again this often (a guess)

--- How long each option that sets the legs going would lose getting under way from how the Body moves now (c.Turn,
--- seconds): the time to cancel the part of its velocity that does not already carry it the new way, at its
--- acceleration. Carrying on, speeding up or starting from rest lose nothing; turning aside or back at a run loses the
--- time to brake. Options that set no legs going lose none.
function Act.Momentum(me, cands)
	local pos, vel = me:GetPos(), me:GetVelocity()
	vel.z = 0
	local accel = math.max(me.loco:GetAcceleration(), 1)
	local switch = TW2.Legs and TW2.Legs.SwitchLoss() or 0
	for _, c in ipairs(cands) do
		local how = MOVE[c.Key:match("^([%a_]+)")]
		local dir
		if how and how.way then
			dir = c.Dir
		elseif how then
			local at = Where(c)
			if at then
				dir = at - pos
				dir.z = 0
				dir = dir:LengthSqr() > 1 and dir:GetNormalized() or nil
			end
		end
		c.Turn = dir and (vel - dir * math.max(0, vel:Dot(dir))):Length() / accel or 0
		c.Switch = (how and not c.Held) and switch or 0
	end
end

--- Switches output c on (in its channel, replacing what was there) or does it once (voice, drop).
function Act.Start(me, c)
	local output = c.Key:match("^([%a_]+)")
	c.Output = output
	-- Another Body that sees this one turn toward it has been changed by it.
	if IsValid(c.Target) and TW2.Bodies[c.Target] then Judge.Reacted(c.Target, me) end
	if output == "voice" then me:Say() me:Gesture("wave") return end
	if output == "drop" then me:Drop() return end
	if output == "stay" then
		me.Legs = nil
		me:Halt()
		return
	end
	me.Legs, me.Route = c, nil
end

local function Push(me, prop)
	if not Judge.LooseProp(prop, PUSH_MASS) then return end
	me:Gesture("push")
	Judge.Mark(me, prop)
	local phys = prop:GetPhysicsObject()
	local dir = prop:GetPos() - me:GetPos()
	dir.z = 0
	dir:Normalize()
	dir.z = 0.3
	phys:ApplyForceCenter(dir * phys:GetMass() * 450)
end

--- Works a door or button by hand, as a being standing at it would.
local function Use(me, ent)
	if not IsValid(ent) then return end
	me:Gesture("push")
	Judge.Mark(me, ent)
	ent:Use(me, me, USE_TOGGLE, 1)
end

--- One tick of whatever it holds: legs toward, away from, or onto what they aim at; the gaze onto its target. An
--- output whose target is gone lets go.
function Act.Drive(me)
	local legs = me.Legs
	local how = legs and MOVE[legs.Output or legs.Key:match("^([%a_]+)")]
	if how then
		local p = how.way and me:GetPos() or Where(legs)
		if how.way then
			local now = CurTime()
			if not legs.Goal or now >= legs.GoalAt or p:DistToSqr(legs.Goal) < REACHED * REACHED then
				-- Running from danger: away from wherever the danger is now, whatever has moved.
				if how.away then
					local d = AwayDir(me)
					if d then legs.Dir, legs.Way = d, math.deg(math.atan2(d.y, d.x)) end
				end
				legs.Goal, legs.GoalAt = Ahead(p, legs.Dir), now + (how.away and AWAY_S or REPATH_S)
				if how.away and legs.Goal then legs.Pos = legs.Goal end
			end
			if legs.Goal then
				me:Steer(legs.Goal, how.run)
			else
				if TW2.CV.Debug:GetInt() >= 1 then print(("[TW2] %s: every heading near way %.0f is shut"):format(tostring(me), legs.Way or 0)) end
				me.Legs = nil
				me:Halt()
			end
		elseif not p then
			me.Legs = nil
			me:Halt()
		elseif how.to then
			local reach = how.reach or (legs.Offset and 30 or legs.Target and 70 or 40)
			if me:GetPos():DistToSqr(p) > reach * reach then
				me:Steer(p, how.run)
			else
				me:Halt()
				if legs.Output == "take" then
					me:Grab(legs.Target)
					me.Legs = nil
				elseif legs.Output == "push" then
					Push(me, legs.Target)
					me.Legs = nil
				elseif legs.Output == "use" then
					Use(me, legs.Target)
					me.Legs = nil
				end
			end
		end
	elseif me.Moving then
		me:Halt()
	end
	Act.Eyes(me)
end

-- The eyes ------------------------------------------------------------------------------------------------------------
-- The eyes are their own: they want only to know as much as can be known. Every EYES_S they turn to what looking at
-- would tell the Body the most it does not know (Core.Glance), from: every place an enemy might be looking from
-- (Guesses, weighed as there), the beings it knows of, the places it heard gunfire or a near miss come from, where its
-- legs are taking it, and AROUND directions all about it. Whatever is clear in its gaze (KNOWN) is known again from that
-- moment. The weights are guesses.
local EYES_S, KNOWN, AROUND, AROUND_R = 0.25, 0.5, 8, 300
local BEING_W, AHEAD_W, AROUND_W = 0.5, 1, 0.2
local LIFT = Vector(0, 0, 40)
local function Cell(p) return ("%d %d %d"):format(math.floor(p.x / 128), math.floor(p.y / 128), math.floor(p.z / 128)) end
function Act.Eyes(me)
	local now = CurTime()
	if now >= (me.EyesAt or 0) then
		me.EyesAt = now + EYES_S
		local seen = me.Seen or {}
		me.Seen = seen
		local pos, items = me:GetPos(), {}
		local function Add(key, p, w, target) items[#items + 1] = { Key = key, Pos = p, W = w, Target = target } end
		for _, g in ipairs(Guessed(me, now)) do Add(g.Ent or Cell(g.Pos), g.Pos, g.W, g.Ent) end
		for e in pairs(me.Models or {}) do
			if IsValid(e) and e ~= me then Add(e, e:WorldSpaceCenter(), BEING_W, e) end
		end
		for _, r in ipairs(Core.Recall(me.Steps, "heard")) do
			local h = r[1]
			if h.Kind == "gunfire" or h.Kind == "nearmiss" then Add(Cell(h.Pos), h.Pos + LIFT, HEARD_W * r[2]) end
		end
		local legs = me.Legs
		local ahead = legs and (legs.Goal or Where(legs))
		if ahead then Add("ahead", ahead + LIFT, AHEAD_W) end
		for i = 1, AROUND do
			local a = math.rad(i * 360 / AROUND)
			Add("around" .. i, pos + Vector(math.cos(a), math.sin(a), 0) * AROUND_R + LIFT * 1.5, AROUND_W)
		end
		for _, it in ipairs(items) do
			if Judge.Clarity(me, it.Pos) >= KNOWN then seen[it.Key] = now end
			it.Age = now - (seen[it.Key] or now - Core.FORGET_S)
		end
		for k, t in pairs(seen) do
			if now - t > Core.FORGET_S then seen[k] = nil end
		end
		local i = Core.Glance(items)
		me.Gaze = i and { Target = items[i].Target, Pos = items[i].Pos } or nil
	end
	local gaze = me.Gaze
	local p = gaze and (IsValid(gaze.Target) and gaze.Target:WorldSpaceCenter() or (not gaze.Target and gaze.Pos))
	if p then
		me.Looking = true
		-- The body turns too when the head is not enough, moving or not: a glance it cannot finish would hold the
		-- eyes on a place they never reach (Core.Glance keeps choosing what is least known). Facing costs it no
		-- speed: it runs any way at all while it looks.
		me:Aim(p)
	else
		me.Gaze, me.Looking = nil, false
		-- Nothing to look at: the body faces the way it is going (the legs never turn it).
		local v = me:GetVelocity()
		v.z = 0
		if v:LengthSqr() > 400 then me.loco:FaceTowards(me:GetPos() + v) end
	end
end
