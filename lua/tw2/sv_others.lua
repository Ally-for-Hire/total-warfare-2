-- Other minds. A Body understands anything that appears to think by matching itself onto it: it describes what the
-- other could have done in its own terms (motive features of each move the other had), finds which of its own
-- motives would explain the moves the other actually made (Observe / Infer), predicts what the other does next
-- (Predict), and judges its own options by how well the other would then do (Prospects): it helps those whose goals
-- align with its own, counters those whose goals oppose them, and does some of both while it cannot tell, until the
-- evidence passes a threshold. Pure Lua: no GMod API, so dev/test_core.lua runs it under LuaJIT.
local Core = TW2.Core
local Others = {}
Core.Others = Others

local exp, max, min, sqrt = math.exp, math.max, math.min, math.sqrt

-- What could explain a move, in the Body's own terms. For each move the other had: how much it brought the other
-- nearer the Body (-1..1), nearer the strongest threat the Body knows of, nearer company (the nearest other being),
-- and whether it was holding still.
Others.MOTIVES = { "near_me", "near_threat", "near_company", "still" }
local NM = #Others.MOTIVES

-- Default limits; each Body may carry its own (Body.Limits): History is the most observations kept per other, Adjust
-- the fewest seconds between two adjustments of what it believes about that other.
Others.LIMITS = { History = 20, Adjust = 2 }
local RATE, STEPS, PRIOR = 0.5, 8, 0.05 -- inference: step size, steps per adjustment, pull toward no motive
local GAZE_TAU = 5 -- observations over which "keeps me in view" averages
Others.GRAY = 0.3 -- alignment within this of 0 is gray: help and counter in proportion; beyond it, one or the other

function Others.New()
	local w = {}
	for i = 1, NM do w[i] = 0 end
	return { W = w, Gaze = 0, Hist = {}, Adjusted = -math.huge, Seen = 0 }
end

-- Probabilities of each move (moves[i] = motive features) under motive weights w.
local function Softmax(w, moves)
	local s, best = {}, -math.huge
	for i, f in ipairs(moves) do
		local u = 0
		for k = 1, NM do u = u + w[k] * (f[k] or 0) end
		s[i] = u
		if u > best then best = u end
	end
	local total = 0
	for i = 1, #s do s[i] = exp(s[i] - best) total = total + s[i] end
	for i = 1, #s do s[i] = s[i] / total end
	return s
end

--- Fits the motives that best explain the remembered choices (each { Moves, Chose }): the weights under which the
--- moves actually made are the likeliest, pulled a little toward no motive at all.
function Others.Infer(model)
	local w, hist = model.W, model.Hist
	if #hist == 0 then return end
	for _ = 1, STEPS do
		local grad = {}
		for k = 1, NM do grad[k] = -PRIOR * w[k] end
		for _, h in ipairs(hist) do
			local p = Softmax(w, h.Moves)
			local chosen = h.Moves[h.Chose]
			for k = 1, NM do
				local expect = 0
				for i, f in ipairs(h.Moves) do expect = expect + p[i] * (f[k] or 0) end
				grad[k] = grad[k] + ((chosen[k] or 0) - expect) / #hist
			end
		end
		for k = 1, NM do w[k] = w[k] + RATE * grad[k] end
	end
end

--- One observation of the other: the moves it had (motive features each), the one it made, and how much it held the
--- Body in its gaze (0..1). History is capped at limits.History; what the Body believes is adjusted at most once
--- every limits.Adjust seconds. Returns true when it adjusted.
function Others.Observe(model, moves, chose, gaze, now, limits)
	limits = limits or Others.LIMITS
	local hist = model.Hist
	hist[#hist + 1] = { Moves = moves, Chose = chose }
	while #hist > limits.History do table.remove(hist, 1) end
	model.Gaze = model.Gaze + ((gaze or 0) - model.Gaze) / GAZE_TAU
	model.Seen = model.Seen + 1
	if now - model.Adjusted < limits.Adjust then return false end
	model.Adjusted = now
	Others.Infer(model)
	return true
end

--- What the other is expected to do next: probabilities over moves.
function Others.Predict(model, moves) return Softmax(model.W, moves) end

--- How well the other would do at what it seems to want if the Body stood where nearness (0 far .. 1 close) and
--- visible (0..1, can the other see that place) say: what it wants of the Body is to be near it (or away) and to keep
--- it in view.
function Others.Prospects(model, nearness, visible)
	return model.W[1] * nearness + model.Gaze * 2 * visible
end

--- How far the other's goals align with the Body's (-1 opposed .. 1 aligned): what the Body has come to feel about it
--- (bond, -1..1), less how much it seems to want the Body near and in view, scaled by what it appears able to do to
--- the Body (capability: about 0.2 unarmed, 1 armed, more for a gun).
function Others.Alignment(model, bond, capability)
	local want = max(0, model.W[1]) + model.Gaze * 2
	return max(-1, min(1, (bond or 0) - capability * want))
end

--- Shares of helping and countering: in the gray band both in proportion, beyond it one or the other.
function Others.Stance(align, gray)
	gray = gray or Others.GRAY
	if align >= gray then return 1, 0 end
	if align <= -gray then return 0, 1 end
	local help = (align + gray) / (2 * gray)
	return help, 1 - help
end

--- What one of the Body's options is worth socially: for each other it models ({ Model, Align, Capability, Now =
--- {nearness, visible}, Then = {nearness, visible} for this option, Crowd = how much this option takes the place the
--- other is predicted to go, 0..1 }), helping raises the other's prospects and leaves it its place; countering lowers
--- them, weighted by what the other appears able to do.
function Others.Value(entries)
	local v = 0
	for _, e in ipairs(entries) do
		local help, counter = Others.Stance(e.Align)
		local before = Others.Prospects(e.Model, e.Now[1], e.Now[2])
		local after = Others.Prospects(e.Model, e.Then[1], e.Then[2])
		local delta = after - before
		v = v + help * (delta - (e.Crowd or 0)) - counter * e.Capability * delta
	end
	return v
end

-- Motive features of a move of the other from at to dest (positions as {x, y, z}), relative to the Body (me), the
-- strongest threat the Body knows of (threat, may be nil) and the other's nearest company (company, may be nil).
local function Toward(at, dest, target)
	if not target then return 0 end
	local mx, my = dest.x - at.x, dest.y - at.y
	local tx, ty = target.x - at.x, target.y - at.y
	local ml, tl = sqrt(mx * mx + my * my), sqrt(tx * tx + ty * ty)
	if ml < 1e-6 or tl < 1e-6 then return 0 end
	return (mx * tx + my * ty) / (ml * tl)
end
function Others.Motives(at, dest, still, me, threat, company)
	if still then return { 0, 0, 0, 1 } end
	return { Toward(at, dest, me), Toward(at, dest, threat), Toward(at, dest, company), 0 }
end

--- The moves the Body sees another could have made from at in one step of length step: hold still, toward or away
--- from the Body, the threat and its company, and sideways to the Body. Returns positions (nil for still) and their
--- motive features.
function Others.Moves(at, step, me, threat, company)
	local dests, feats = { false }, { Others.Motives(at, at, true) }
	local function Add(dx, dy)
		local l = sqrt(dx * dx + dy * dy)
		if l < 1e-6 then return end
		local d = { x = at.x + dx / l * step, y = at.y + dy / l * step, z = at.z }
		dests[#dests + 1] = d
		feats[#feats + 1] = Others.Motives(at, d, false, me, threat, company)
	end
	for _, t in ipairs({ me, threat, company }) do
		if t then
			Add(t.x - at.x, t.y - at.y)
			Add(at.x - t.x, at.y - t.y)
		end
	end
	if me then
		Add(-(me.y - at.y), me.x - at.x)
		Add(me.y - at.y, -(me.x - at.x))
	end
	return dests, feats
end

--- Which of the moves best matches a displacement (dx, dy) over the last look; holding still below `still` units.
function Others.Match(at, dests, dx, dy, still)
	if sqrt(dx * dx + dy * dy) < still then return 1 end
	local best, bi = -math.huge, 1
	for i, d in ipairs(dests) do
		if d then
			local c = Toward(at, d, { x = at.x + dx, y = at.y + dy })
			if c > best then best, bi = c, i end
		end
	end
	return bi
end

return Others
