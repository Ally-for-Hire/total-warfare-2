-- Legs: how a Body gets where it means to go. The rest of the Body only says where (a place) and how (walk or run);
-- the legs find the way and keep at it.
--   Routes read the world: navmesh A* where a stretch in sight of a place an enemy might be looking from costs more
--   (Act.Threats), a climb that needs a jump costs a little more, every stretch costs the time the legs have lost on it
--   before (Legs.Links: ladders and climbs too high to jump are tried and learned this way), and a drop that would
--   hurt costs as much as being seen by its share of the life the Body has left (Core.DropShare): only a drop that
--   would kill is no way.
--   A route is kept until its goal moves a fair share of the way to it, it breaks, or ROUTE_S passes. A new plan is
--   then weighed against the route it has (Better): each by what the rest of it costs, the old one also by the way from
--   its end to the new goal, the new one also by the ground lost braking onto it. It takes the cheaper.
--   A watchdog checks progress once each PROGRESS_S and chooses a move for the next stretch: press on, plan again,
--   jump and step aside, back off, or make for a neighbouring area. Each move is priced by what it has cost after
--   checks alike (moving, or stuck: hardly moving or circling a goal without closing on it), as seconds lost (Legs.Unstick),
--   and the one drawn cheapest is taken (Core.Cheapest), so the legs use what has got them moving before.
--   With no navmesh it goes straight, and stops short only of a drop that would kill.
TW2 = TW2 or {}
local Legs = TW2.Legs or {}
TW2.Legs = Legs

-- ROUTE_S: longest a route is kept; GOAL_MOVED / GOAL_SHARE: how far its goal may move before it is planned again (at
-- least GOAL_MOVED, and GOAL_SHARE of the way to it); COST_STEP: how far apart a route is sampled to price it; EXPOSE_W: how much
-- more a stretch costs per share of the threats that can see it; CLIMB_W: extra share for a climb that needs a jump;
-- PROGRESS_S / PROGRESS_MIN: moving less than PROGRESS_MIN in PROGRESS_S while meaning to go is no progress; ORBIT_N:
-- this many checks in a row without closing on a goal is circling it; RECOVER_S: how long each watchdog move lasts;
-- AHEAD: how much of the price of the move chosen next counts toward the price of a move (a move that leaves the
-- legs stuck again is dear). All guesses.
local ROUTE_S, GOAL_MOVED, GOAL_SHARE, COST_STEP, EXPOSE_W, CLIMB_W = 3, 100, 0.35, 100, 4, 0.5
local PROGRESS_S, PROGRESS_MIN, ORBIT_N, CLOSE_R = 1.5, 24, 3, 80
local RECOVER_S = { 0, 0, 0.7, 1, 1.5 }
local AHEAD = 0.5
local SIGHT_LIFT = Vector(0, 0, 40)
local GRAVITY = GetConVar("sv_gravity")
local THREATS_MAX = 3
-- What each stretch of ground has cost the legs: seconds lost on it beyond what its length takes (Core.StretchLost),
-- by link between two navmesh areas (or one area to itself), learned at each watchdog check. A stretch crossed keeps
-- LINK_KEEP of what it had, a guess. Shared: the ground is the same for every Body.
local LINK_KEEP = 0.5
Legs.Links = Legs.Links or {}
local function LinkKey(from, to) return from:GetID() * 65536 + to:GetID() end
local function LinkLost(from, to) return Legs.Links[LinkKey(from, to)] or 0 end

--- The watchdog's moves (press on, plan again, jump aside, back off, elsewhere) and what each has cost, in seconds lost,
--- by state at the check (1 moving, 2 stuck): Legs.Unstick[Legs.MOVES[state][move]] (Core.Cost). Shared: every Body
--- has the same legs.
Legs.MOVE_NAMES = { "press-on", "plan", "jump-aside", "back-off", "elsewhere" }
Legs.MOVES = { {}, {} }
for s = 1, 2 do
	for k = 1, #Legs.MOVE_NAMES do Legs.MOVES[s][k] = (s == 1 and "Moving" or "Stuck") .. k end
end
Legs.Unstick = Legs.Unstick or {}
--- How many times each watchdog move was taken, by state, how many routes were planned and how many of them turned a
--- running Body back (Flips: new routes it took that cost over a quarter second of braking), and the real server time
--- the legs have spent, since the map started.
Legs.Uses = Legs.Uses or { { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 } }
Legs.Spent = Legs.Spent or 0
Legs.Plans, Legs.Flips = Legs.Plans or 0, Legs.Flips or 0
Legs.NewPlans, Legs.NewFlips = Legs.NewPlans or 0, Legs.NewFlips or 0 -- the same, counting only plans for a new held move
-- What a new move costs the legs, measured: the seconds lost in a step that began with one (time not covered at the pace
-- asked, less the braking already known to be needed), against a step that kept its move. Shared: every Body has the
-- same legs.
Legs.Loss = Legs.Loss or { Switch = 0, SwitchN = 0, Keep = 0, KeepN = 0 }
function Legs.Lost(switched, lost)
	TW2.Core.Average(Legs.Loss, switched and "Switch" or "Keep", lost)
end
function Legs.SwitchLoss()
	local l = Legs.Loss
	if l.SwitchN == 0 or l.KeepN == 0 then return 0 end
	return math.max(0, l.Switch - l.Keep)
end

-- Whether a place an enemy might be looking from can see into a navmesh area, shared by every Body for a second: many
-- routes are planned over the same areas.
local SightMemo, SightAt = {}, -1
local SightOut = {}
local Sight = { mask = MASK_SOLID_BRUSHONLY, output = SightOut }
local function Sees(eye, area)
	local now = math.floor(CurTime())
	if now ~= SightAt then SightMemo, SightAt = {}, now end
	local k = area:GetID() .. ":" .. math.floor(eye.x / 64) .. ":" .. math.floor(eye.y / 64) .. ":" .. math.floor(eye.z / 64)
	local v = SightMemo[k]
	if v == nil then
		Sight.start, Sight.endpos = eye, area:GetCenter() + SIGHT_LIFT
		util.TraceLine(Sight)
		v = SightOut.Fraction >= 0.99
		SightMemo[k] = v
	end
	return v
end

-- The share of the threats (weighted) that can see into area, 0..1.
local function Exposure(area, threats)
	local seen, total = 0, 0
	for _, t in ipairs(threats) do
		total = total + t.W
		if Sees(t.Pos, area) then seen = seen + t.W end
	end
	return total > 0 and seen / total or 0
end

-- The strongest few places it believes an enemy might be looking from, or nil.
local function Threats(me)
	local all = TW2.Act.Threats(me)
	if #all == 0 then return nil end
	local list = {}
	for i, g in ipairs(all) do list[i] = { Pos = g.Pos, W = math.max(g.W or 0, 1e-3) } end
	table.sort(list, function(a, b) return a.W > b.W end)
	for i = #list, THREATS_MAX + 1, -1 do list[i] = nil end
	return list
end

-- The cost of each step of a route (PathFollower:Compute's generator).
local function Cost(me, threats)
	local loco = me.loco
	local step, g, hp = loco:GetStepHeight(), GRAVITY:GetFloat(), me.HP or 100
	local speed = math.max(me.Speed or 1, 1)
	return function(area, from, _, _, length)
		if not IsValid(from) then return 0 end
		local dist = length > 0 and length or (area:GetCenter() - from:GetCenter()):Length()
		local dz = from:ComputeAdjacentConnectionHeightChange(area)
		if dz >= step then dist = dist * (1 + CLIMB_W) end
		-- A drop that hurts weighs as being seen does, by the share of its life it would cost.
		local harm = TW2.Core.DropShare(dz, g, hp)
		if harm >= 1 then return -1 end
		if threats then harm = harm + Exposure(area, threats) end
		dist = dist * (1 + EXPOSE_W * harm)
		return from:GetCostSoFar() + dist + speed * (LinkLost(from, area) + LinkLost(area, area))
	end
end

-- What the rest of a route costs from distance `from` along it: its length, each stretch by how many of the threats
-- can see into it, and the time the legs have lost on each stretch before (as in Cost), sampled every COST_STEP.
local function RouteCost(path, from, threats, speed)
	local len = path:GetLength()
	local cost, d, prev = 0, from, nil
	while d < len do
		local step = math.min(COST_STEP, len - d)
		local area = navmesh.GetNavArea(path:GetPositionOnPath(d + step / 2), 80)
		cost = cost + step * (1 + ((threats and IsValid(area)) and EXPOSE_W * Exposure(area, threats) or 0))
		if IsValid(area) and area ~= prev then
			cost = cost + speed * (LinkLost(area, area) + (prev and LinkLost(prev, area) or 0))
			prev = area
		end
		d = d + step
	end
	return cost
end

-- The ground lost braking onto a route: the part of the Body's velocity that does not carry it along the route's first
-- stretch, braked away at its acceleration, times its speed.
local function Braking(me, path)
	local vel = me:GetVelocity()
	vel.z = 0
	local ahead = path:GetPositionOnPath(math.min(COST_STEP, path:GetLength())) - me:GetPos()
	ahead.z = 0
	if ahead:LengthSqr() < 1 then return 0 end
	ahead:Normalize()
	local lost = (vel - ahead * math.max(0, vel:Dot(ahead))):Length() / math.max(me.loco:GetAcceleration(), 1)
	return lost * me.Speed
end

-- Plans a route to pos, and keeps whichever is cheaper: the new one, or the route it has followed on to pos.
local function Plan(me, pos, now)
	local p = Path("Follow")
	p:SetMinLookAheadDistance(200)
	p:SetGoalTolerance(30)
	local threats = Threats(me)
	p:Compute(me, pos, Cost(me, threats))
	Legs.Plans = Legs.Plans + 1
	local fresh = me.RoutedLegs ~= me.Legs
	me.RoutedLegs = me.Legs
	if fresh then Legs.NewPlans = Legs.NewPlans + 1 end
	local old = me.Route
	if not p:IsValid() then
		if old and old.Path and old.Path:IsValid() then return old end
		me.Route = { Goal = pos, At = now }
		return me.Route
	end
	local brake = Braking(me, p)
	if old and old.Path and old.Path:IsValid() then
		local speed = math.max(me.Speed or 1, 1)
		local keep = RouteCost(old.Path, old.Path:GetCursorPosition(), threats, speed) + old.Goal:Distance(pos)
		if keep <= RouteCost(p, 0, threats, speed) + brake then
			old.At = now
			return old
		end
	end
	if brake > 0.25 * me.Speed then
		Legs.Flips = Legs.Flips + 1
		if fresh then Legs.NewFlips = Legs.NewFlips + 1 end
	end
	me.Route = { Goal = pos, At = now, Path = p }
	return me.Route
end

-- The most open of eight flat directions from pos, scored by how clear it is and how well it lines up with want (a flat
-- unit vector or nil). Returns the direction and how far it is clear.
local DIRS = {}
for i = 1, 8 do
	local a = (i - 1) * math.pi / 4
	DIRS[i] = Vector(math.cos(a), math.sin(a), 0)
end
local function Open(pos, want, len)
	local best, bestD, bestLen = -math.huge, nil, 0
	for _, d in ipairs(DIRS) do
		local l = TW2.Act.Clear(pos, d, len)
		local s = l + (want and d:Dot(want) * len * 0.5 or 0)
		if s > best then best, bestD, bestLen = s, d, l end
	end
	return bestD, bestLen
end

-- Starts watchdog move number stage (Legs.MOVE_NAMES) while going toward goal. Pressing on changes nothing.
local function Recover(me, goal, stage, now)
	if stage == 1 then return end
	local loco, pos = me.loco, me:GetPos()
	loco:ClearStuck()
	-- A fresh plan is due, still weighed against the route it has (Plan), so a new start does not turn it back for free.
	if me.Route then me.Route.At = -math.huge end
	local to = goal - pos
	to.z = 0
	to = to:LengthSqr() > 1 and to:GetNormalized() or nil
	local target
	if stage == 3 then
		-- Jump and step aside: the most open way that does not turn its back on the goal.
		if loco:IsOnGround() then loco:Jump() end
		local side = to and Vector(-to.y, to.x, 0) or nil
		local d, l = Open(pos, side, 120)
		if d and to and d:Dot(to) < -0.3 then d, l = Open(pos, to, 120) end
		if d and l > 24 then target = pos + d * (l - 13) end
	elseif stage == 4 then
		-- Back off: the most open way away from the goal.
		local d, l = Open(pos, to and -to or nil, 200)
		if d and l > 24 then target = pos + d * (l - 13) end
	elseif stage == 5 then
		-- Somewhere else to start from: the centre of a neighbouring navmesh area.
		local area = navmesh.IsLoaded() and navmesh.GetNearestNavArea(pos) or nil
		local near = IsValid(area) and area:GetAdjacentAreas() or {}
		if #near > 0 then target = near[math.random(#near)]:GetCenter() end
	end
	me.Recovering = target and { Pos = target, Until = now + RECOVER_S[stage] } or nil
end

-- The watchdog: once each PROGRESS_S while going toward goal, did it get anywhere?
local function Watch(me, goal, now)
	local w, pos = me.Watched, me:GetPos()
	local d = math.sqrt((pos.x - goal.x) ^ 2 + (pos.y - goal.y) ^ 2)
	if not w then
		me.Watched = { At = now, Pos = pos, Dist = d, Goal = goal, Orbit = 0 }
		return
	end
	if now - w.At < PROGRESS_S then return end
	local moved = pos:Distance(w.Pos)
	local progressed = moved >= PROGRESS_MIN and not me.loco:IsStuck()
	local pace = math.max(me.Speed * (me.Cond and me.Cond.Pace or 1), 1)
	-- What the stretch it is on cost it (Legs.Links): from the area it stands in to the next one on its route.
	local route = me.Route
	if navmesh.IsLoaded() and route and route.Path and route.Path:IsValid() then
		local here = navmesh.GetNavArea(pos, 80)
		local ahead = navmesh.GetNavArea(route.Path:GetPositionOnPath(route.Path:GetCursorPosition() + PROGRESS_MIN * 2), 80)
		if IsValid(here) then
			local to = IsValid(ahead) and ahead or here
			local k = LinkKey(here, to)
			local lost = now - w.At - moved / pace
			local had = Legs.Links[k]
			local v = TW2.Core.StretchLost(had, lost, progressed, LINK_KEEP)
			Legs.Links[k] = v > 0.01 and v or nil
		end
	end
	-- Circling counts only toward a goal that stays put (a way's goal moves on as the Body does).
	if w.Goal:DistToSqr(goal) < GOAL_MOVED * GOAL_MOVED and d > CLOSE_R and w.Dist - d < PROGRESS_MIN * 0.5 then
		w.Orbit = w.Orbit + 1
	else
		w.Orbit = 0
	end
	-- The move for the next stretch, and the price of the last one: the seconds this stretch lost getting where it means
	-- to go (time passed less how much nearer it got at the pace asked; ground covered stands in when the goal moved,
	-- as a way's goal or a being does), plus AHEAD of the price of the move it led to. Ground covered away from the goal
	-- is lost time.
	local moving = progressed and w.Orbit < ORBIT_N
	local state = moving and 1 or 2
	local pick = TW2.Core.Cheapest(Legs.Unstick, Legs.MOVES[state], math.random)
	if w.Chose then
		local gain = w.Goal:DistToSqr(goal) < GOAL_MOVED * GOAL_MOVED and w.Dist - d or moved
		local lost = math.max(0, now - w.At - math.max(0, gain) / pace)
		local next = Legs.MOVES[state][pick]
		TW2.Core.Cost(Legs.Unstick, w.Chose, lost + AHEAD * (Legs.Unstick[next] or 0))
	end
	w.Chose = Legs.MOVES[state][pick]
	Legs.Uses[state][pick] = Legs.Uses[state][pick] + 1
	if not moving and pick ~= 1 then w.Orbit = 0 end
	Recover(me, goal, pick, now)
	w.At, w.Pos, w.Dist, w.Goal = now, pos, d, goal
end

-- Straight toward pos, stopping short only of a drop that would kill (Core.DropShare).
local DropOut = {}
local Drop = { mask = MASK_SOLID, output = DropOut }
local function Straight(me, pos)
	local loco, from = me.loco, me:GetPos()
	local to = pos - from
	to.z = 0
	if to:LengthSqr() < 1 then return end
	to:Normalize()
	Drop.start = from + to * 40 + Vector(0, 0, 20)
	local safe = TW2.Core.FallHeight(GRAVITY:GetFloat())
	Drop.endpos = Drop.start - Vector(0, 0, safe + 20)
	Drop.filter = me
	util.TraceLine(Drop)
	if not DropOut.Hit and TW2.Core.DropShare(-safe - 21, GRAVITY:GetFloat(), me.HP or 100) >= 1 then return end
	loco:Approach(pos, 1)
end

--- One tick of going toward pos, walking or running.
function Legs.Steer(me, pos, run)
	local clock = SysTime()
	me.Speed = run and me.RunSpeed or me.WalkSpeed
	local loco = me.loco
	loco:SetDesiredSpeed(me.Speed * me.Cond.Pace)
	me:Animate(run and ACT_RUN or ACT_WALK)
	local now = CurTime()
	Watch(me, pos, now)
	local rec = me.Recovering
	if rec then
		if now < rec.Until and me:GetPos():DistToSqr(rec.Pos) > 20 * 20 then
			Straight(me, rec.Pos)
			Legs.Spent = Legs.Spent + SysTime() - clock
			return
		end
		me.Recovering = nil
	end
	local r = me.Route
	local moved = GOAL_MOVED
	if r then moved = math.max(GOAL_MOVED, GOAL_SHARE * me:GetPos():Distance(r.Goal)) end
	if navmesh.IsLoaded() and (not r or not r.Path or not r.Path:IsValid() or now - r.At > ROUTE_S
		or r.Goal:DistToSqr(pos) > moved * moved) then
		r = Plan(me, pos, now)
	end
	if r and r.Path and r.Path:IsValid() then
		-- The path follower also turns the body toward its path; the facing belongs to the eyes (Act.Eyes), so it is
		-- put back. The ground moves the body in world space, so it goes as fast whichever way it faces.
		local facing = me:GetAngles()
		r.Path:Update(me)
		me:SetAngles(facing)
	else
		Straight(me, pos)
	end
	Legs.Spent = Legs.Spent + SysTime() - clock
end

--- Stops going anywhere.
function Legs.Halt(me)
	me.Route, me.Watched, me.Recovering = nil, nil, nil
end
