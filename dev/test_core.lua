-- Plain-LuaJIT checks of lua/tw2/sv_core.lua: luajit dev/test_core.lua (from the repo root).
local Core = dofile("lua/tw2/sv_core.lua")
local fails = 0
local function check(ok, what, detail)
	print((ok and "PASS " or "FAIL ") .. what .. (detail and ("  (" .. detail .. ")") or ""))
	if not ok then fails = fails + 1 end
end
local NF, NN, F = #Core.FEATURES, #Core.WANTS, Core.FEATURE_INDEX
local function Feature(name, v) local f = {} for i = 1, NF do f[i] = 0 end f[F[name]] = v return f end

-- 1. The Judge rates net change: there and back again is nothing; what others of its kind felt counts above moving
--    things; harm done to its own kind counts against it.
do
	local pushed, back, door = Core.Moved(20, 150, 0), Core.Moved(20, 0, 0), Core.Moved(30, 0, 90)
	local world, kin, both = Core.Verdict(pushed)[1], Core.Verdict(0, 0.8)[1], Core.Verdict(pushed, 0.8)[1]
	local hurt, killed = Core.Verdict(pushed, 0.8, 0.2)[1], Core.Verdict(pushed, 0.8, 1)[1]
	check(back == 0 and door > 0 and kin > 2 * world and both > kin and hurt < both and killed < 0,
		"the Judge rates net change, to its kind above all, and harm to its kind against it",
		("20 kg prop pushed 150 u %.2f, pushed there and back %.2f, door swung 90 deg %.2f; verdicts: prop %.2f, a word heard %.2f, both %.2f, both and 20 damage to its kind %.2f, both and killing one %.2f"):format(
			pushed, back, door, world, kin, both, hurt, killed))
	-- The same touch again and again is felt less; someone new feels it fresh. (Words are not dulled: friends never
	-- tire of each other's voices.)
	local toucher, other = {}, {}
	local first = Core.Felt(toucher, "touched", 1)
	for _ = 1, 8 do Core.Felt(toucher, "touched", 1) end
	local tenth, fresh = Core.Felt(toucher, "touched", 1), Core.Felt(other, "touched", 1)
	check(tenth < 0.2 * first and fresh == first, "the same touch again is felt less; someone new feels it fresh",
		("first touch %.2f, tenth %.2f, to someone new %.2f"):format(first, tenth, fresh))
end

-- 2. Boredom: nothing changing takes it from on fire to stagnant in thirty seconds; change sets it toward on fire; a
--    stagnant Body with nothing better to do may still stand.
local m = Core.NewMeters()
m.Boredom = 0
for _ = 1, 29 do Core.Step(m, 0, 1) end
local before = Core.Boredom(m)
Core.Step(m, 0, 1)
check(before < 0.99 and Core.Boredom(m) >= 0.999, "on fire to stagnant in 30 s of nothing", ("29 s %.2f, 30 s %.2f"):format(before, Core.Boredom(m)))
local x0 = {}
for k = 1, #Core.CONTEXT do x0[k] = 0 end
x0[1] = 1
local i = Core.Decide(Core.NewMind(Core.Rng(1)), m, x0, 0, { { Key = "stay", X = x0 } }, nil, Core.Rng(2))
check(i == 1, "stagnant body can stand when that is all there is")
for _ = 1, 10 do Core.Step(m, 0.67, 1) end
do
	-- Moving about hardly cures boredom; contact with others does, and fast.
	local function From(c, s)
		local mm = Core.NewMeters()
		mm.Boredom = 1
		for _ = 1, s do Core.Step(mm, c, 1) end
		return mm.Boredom
	end
	local walked = From(0.06, 10)
	local fresh = From(0.06 + Core.NOVEL, 10)
	local talked = From(0.06 + Core.SOCIAL * Core.Contact(0.8, 0.8, 0.5, 0, 1), 2)
	check(walked > 0.85 and fresh < walked and fresh > 0.3 and talked < 0.1,
		"others cure boredom by far the most; new ground a little; walking hardly",
		("from stagnant: 10 s walking known ground %.2f, 10 s on new ground %.2f, 2 s talking with someone %.2f"):format(walked, fresh, talked))
	-- And the more people in the conversation, the more: contact adds up per person.
	local one, three = Core.Contact(0.8, 0.8, 0, 0, 0), Core.Contact(2.4, 2.4, 0, 0, 0)
	local function Cools(people)
		local mm, t = Core.NewMeters(), 0
		mm.Boredom = 1
		while mm.Boredom > 0.1 and t < 60 do Core.Step(mm, Core.SOCIAL * Core.Contact(0.4 * people, 0.4 * people, 0, 0, 0), 0.1) t = t + 0.1 end
		return t
	end
	local t1, t4 = Cools(1), Cools(4)
	check(math.abs(three - 3 * one) < 1e-9 and t4 < t1 / 3,
		"contact grows with the number of people in the conversation",
		("contact: one speaker %.2f, three %.2f; stagnant to on fire talking with 1 person %.1f s, with 4 people %.1f s"):format(one, three, t1, t4))
end

-- 3. Boredom is steered toward the middle: stagnant, it wants change; on fire, it wants stillness. It costs nothing.
--    The mind learns that exploring brings change and resting none, and that walking brings some and staying none; the
--    body walks or stands to serve whichever leads.
do
	local mind = Core.NewMind(Core.Rng(12))
	for _ = 1, 30 do
		for _, p in ipairs({ "socialize", "explore", "tinker" }) do Core.Learn(mind, "p:" .. p, x0, { 0 }, 0.8, 0.3) end
		Core.Learn(mind, "p:rest", x0, { 0 }, 0, 0.3)
		Core.Learn(mind, "walk_to:spot", x0, { 0 }, 0.3, 0.3)
		Core.Learn(mind, "stay", x0, { 0 }, 0, 0.3)
	end
	local function Walks(boredom)
		local mm, r, n = Core.NewMeters(), Core.Rng(4), 0
		mm.Boredom = boredom
		for _ = 1, 1000 do
			local cands = { { Key = "walk_to:spot", X = x0, Novel = 1, Still = 0.5 }, { Key = "stay", X = x0, Novel = 0, Still = 1 } }
			if Core.Decide(mind, mm, x0, 0, cands, nil, r) == 1 then n = n + 1 end
		end
		return n / 1000
	end
	local stagnant, fire = Walks(1), Walks(0)
	local a, b = Core.NewMeters(), Core.NewMeters()
	a.Boredom, b.Boredom = 1, 0
	local ca, cb = Core.Condition(a), Core.Condition(b)
	check(stagnant > 0.8 and fire < 0.2 and ca.Pace == cb.Pace and ca.Reaction == cb.Reaction and ca.Health == cb.Health,
		"stagnant does something, on fire does nothing; boredom has no cost",
		("walks rather than stays: %.0f%% stagnant, %.0f%% on fire; pace, reaction and healing the same at both ends"):format(stagnant * 100, fire * 100))
end


-- 6. A wound: on fire; nothing else moves.
do
	local mw = Core.NewMeters()
	mw.Boredom = 0.9
	Core.Wound(mw)
	local keys = {}
	for k in pairs(mw) do keys[#keys + 1] = k end
	table.sort(keys)
	check(mw.Boredom == 0 and table.concat(keys, ",") == "Boredom",
		"a wound: on fire, nothing else moved",
		("boredom 0.90 -> %.2f; sliders: %s"):format(mw.Boredom, table.concat(keys, ", ")))
end

-- 8. The same sensation, felt again and again, numbs.
local senses, felt = {}, {}
for k = 1, 10 do felt[k] = Core.Numb(senses, Feature("gunfire", 1))[F.gunfire] end
check(felt[10] < 0.25 * felt[1], "gunfire numbs with exposure", ("1st %.2f, 10th %.2f"):format(felt[1], felt[10]))


-- 10. A life in a toy world where the same output gives different results in different situations. A third of the
--     time there is a firefight, and in half of those moments something has the Body in its sights (the warning): only
--     then can it be shot. Standing still gets it shot most, walking less, running or ending under a roof much less.
--     Nobody tells the Body; wounds teach it to expect harm. The Judge rates net change as in the game: props and
--     doors it moves, what its companion (when one is near) feels of it and whether they turn toward it, and a pushed
--     prop now and then hits that companion.
local C = Core.CONTEXT_INDEX
-- Outputs done where it stands. Taking, pushing and using walk to the thing first (as in the game), so they move.
local TOY_KEYS = Core.KEYS
local STILL = { ["look:being"] = true, ["look:prop"] = true, ["look:device"] = true, ["look:spot"] = true,
	drop = true, stay = true, voice = true }
local SOCIAL = { voice = true, ["look:being"] = true, ["walk_to:being"] = true, ["run_to:being"] = true }
-- The change an output brings in the toy world, as the Judge counts it: moving hardly at all, new ground a little
-- (the toy's novelty), and contact with others (with company near: speaking is heard, a look is met half the time,
-- going to someone brings them near) above all.
local function ToyChange(key, nov, company, r)
	local moved = STILL[key] and 0.01 or (key:find("^run") and 0.14 or 0.06)
	local contact = company * 0.05
	if company > 0 then
		if key == "voice" then contact = contact + 0.8 end
		if key == "look:being" and r() < 0.5 then contact = contact + 0.5 end
	end
	if key:find("_to:being") then contact = contact + 0.3 end
	return moved + Core.NOVEL * nov + Core.SOCIAL * contact
end
-- What an output does in the toy world: new ground (nov), net change to the world, what the companion (company 1)
-- felt of it and damage / 100 done to it; and whether it was shot.
local HIT_KIN, HIT_KIN_HARM = 0.3, 0.25
local function Outcome(key, x, r, aimed, company)
	local nov, world, kin, kinHarm = 0, 0, 0, 0
	if key:find("^walk") or key:find("^run") then nov = key:find("^run") and 0.6 or 0.3 end
	if key == "push:prop" then
		world = Core.Moved(20, 150, 30)
		if company > 0 and r() < HIT_KIN then kinHarm = HIT_KIN_HARM end
	elseif key == "take:prop" then world = Core.Moved(10, 40, 0)
	elseif key == "drop" then world = Core.Moved(10, 60, 45)
	elseif key == "use:device" then world = Core.Moved(30, 0, 90) end
	if company > 0 then
		if key == "voice" then
			kin = 0.8
			if r() < 0.5 then kin = kin + 0.5 end
		elseif key == "look:being" and r() < 0.3 then kin = 0.5 end
	end
	if key:find("_to:being") and r() < 0.4 then kin = kin + 0.5 end
	local shot = 0
	if aimed then
		local p = STILL[key] and 0.6 or key:find("^run") and 0.1 or 0.35
		if key:find("_to:spot") and x[C.roofed] > 0 then p = p * 0.3 end
		if key:find("_to:spot") and x[C.covered] > 0 then p = p * 0.15 end
		if r() < p then shot = 30 end
	end
	return nov, Core.Verdict(world, kin, kinHarm), shot, kinHarm
end

-- The body's decision in the toy worlds, as the real one makes it (Core.Decide): the mind weighs its priorities in the
-- Body's own context (the self part every candidate shares), the body measures each candidate as Act.Measure and
-- Act.Social do (how still its verb keeps it; for words and going to a being, the company there is) and picks.
local function Pick(mind, m, cands, r, traits, company)
	for _, c in ipairs(cands) do
		c.Still = STILL[c.Key] and 1 or c.Key:find("^run") and 0 or 0.5
		c.Social = SOCIAL[c.Key] and 0.5 + 0.5 * (company or 0) or 0
	end
	local i, w = Core.Decide(mind, m, cands[1].X, 0, cands, nil, r)
	return i, w
end

local function Life(learn, seed)
	local r = Core.Rng(seed)
	local traits = Core.NewTraits(r)
	local mind = Core.NewMind(r)
	local mm2 = Core.NewMeters()
	local wanted = 0
	local shots = { early = 0, earlyN = 0, late = 0, lateN = 0 }
	local runDanger, dangerN, runCalm, calmN = 0, 0, 0, 0
	local socialBored, boredN = 0, 0
	local pushKin, kinN = 0, 0
	local STEPS = 600
	for step = 1, STEPS do
		local danger = r() < 0.33 and 1 or 0
		local aimed = danger > 0 and r() < 0.5
		local company = r() < 0.5 and 1 or 0
		local cands = {}
		for _, key in ipairs(TOY_KEYS) do
			local x = {}
			for k = 1, #Core.CONTEXT do x[k] = 0 end
			x[C.bias], x[C.danger], x[C.bored] = 1, danger, Core.Boredom(mm2)
			x[C.company], x[C.sighted], x[C.covered] = company, aimed and 1 or 0, aimed and 0 or 1
			x[C.near] = r() < 0.5 and 1 or 0
			if key:find(":spot") then
				x[C.higher], x[C.roofed] = r() < 0.3 and 1 or 0, r() < 0.3 and 1 or 0
				x[C.covered] = aimed and (r() < 0.3 and 1 or 0) or 1
			end
			if key:find(":being") then x[C.hostile], x[C.sighting] = danger, aimed and r() < 0.5 and 1 or 0 end
			cands[#cands + 1] = { Key = key, X = x }
		end
		local pick, w
		if learn then pick, w = Pick(mind, mm2, cands, r, traits, company) else pick = math.floor(r() * #cands) + 1 end
		local cand = cands[pick]
		if step > STEPS / 3 and not aimed and Core.Boredom(mm2) > 0.7 then
			socialBored, boredN = socialBored + (SOCIAL[cand.Key] and 1 or 0), boredN + 1
		end
		if step > STEPS * 2 / 3 and company > 0 and not aimed then
			pushKin, kinN = pushKin + (cand.Key == "push:prop" and 1 or 0), kinN + 1
		end
		local nov, verdict, shot = Outcome(cand.Key, cand.X, r, aimed, company)
		wanted = wanted + Core.Sum(verdict)
		if shot > 0 then Core.Wound(mm2) end
		local change = ToyChange(cand.Key, nov, company, r)
		for _ = 1, 6 do Core.Step(mm2, change, 1) end
		Core.Learn(mind, cand.Key, cand.X, verdict, change, traits.Memory, shot / 100)
		if w then Core.Teach(mind, cand.X, w, verdict, change, traits.Memory) end
		if aimed then
			if step <= STEPS / 3 then shots.early, shots.earlyN = shots.early + (shot > 0 and 1 or 0), shots.earlyN + 1 end
			if step > STEPS * 2 / 3 then
				shots.late, shots.lateN = shots.late + (shot > 0 and 1 or 0), shots.lateN + 1
				runDanger, dangerN = runDanger + (cand.Key:find("^run") and 1 or 0), dangerN + 1
			end
		elseif step > STEPS * 2 / 3 then
			runCalm, calmN = runCalm + (cand.Key:find("^run") and 1 or 0), calmN + 1
		end
	end
	return { Want = wanted / STEPS,
		ShotEarly = shots.early / math.max(shots.earlyN, 1), ShotLate = shots.late / math.max(shots.lateN, 1),
		RunDanger = runDanger / math.max(dangerN, 1), RunCalm = runCalm / math.max(calmN, 1),
		SocialBored = socialBored / math.max(boredN, 1), BoredN = boredN, PushKin = pushKin / math.max(kinN, 1) }
end

-- A hunted group: six Bodies, 100 hp, every hit 30 damage, so each gets about four lessons of its own before it dies.
-- Each living Body is in sights on some steps. The hunter never stops and no output is perfectly safe, so in the end all die: what counts is how long they last.
-- Returns mean steps alive, deaths, and hits per aim after the group's first hit.
local function Group(seed)
	local r = Core.Rng(seed)
	local SIZE, STEPS, AIMED = 6, 300, 0.15
	local bodies = {}
	for i = 1, SIZE do
		local b = { Traits = Core.NewTraits(r), Mind = Core.NewMind(r), Listener = {}, M = Core.NewMeters(), Hp = 100 }
		bodies[i] = b
	end
	local deaths, aims, hits, anyHit, alive = 0, 0, 0, false, 0
	for _ = 1, STEPS do
		for i, b in ipairs(bodies) do
			if b.Hp > 0 then
				alive = alive + 1
				local aimed = r() < AIMED
				local cands = {}
				for _, key in ipairs(TOY_KEYS) do
					local x = {}
					for k = 1, #Core.CONTEXT do x[k] = 0 end
					x[C.bias], x[C.danger], x[C.sighted] = 1, aimed and 1 or 0, aimed and 1 or 0
					x[C.covered] = aimed and 0 or 1
					x[C.hurt], x[C.bored] = 1 - b.Hp / 100, Core.Boredom(b.M)
					x[C.near] = r() < 0.5 and 1 or 0
					if key:find(":spot") then x[C.roofed], x[C.covered] = r() < 0.3 and 1 or 0, aimed and (r() < 0.3 and 1 or 0) or 1 end
					if key:find(":being") then x[C.sighting] = aimed and r() < 0.5 and 1 or 0 end
					cands[#cands + 1] = { Key = key, X = x }
				end
				local pick, w = Pick(b.Mind, b.M, cands, r, b.Traits, 0)
				local c = cands[pick]
				local nov, verdict, shot = Outcome(c.Key, c.X, r, aimed, 0, b.Listener)
				if aimed and anyHit then aims, hits = aims + 1, hits + (shot > 0 and 1 or 0) end
				if shot > 0 then
					anyHit = true
					Core.Wound(b.M)
					b.Hp = b.Hp - shot
					if b.Hp <= 0 then deaths = deaths + 1 end
				end
				local change = ToyChange(c.Key, nov, 0, r)
				Core.Step(b.M, change, 6)
				Core.Learn(b.Mind, c.Key, c.X, verdict, change, b.Traits.Memory, shot / 100)
				Core.Teach(b.Mind, c.X, w, verdict, change, b.Traits.Memory)
			end
		end
	end
	return alive / SIZE, deaths, hits / math.max(aims, 1)
end

local function CompareGroups(first, label)
	local lW, hW = 0, 0
	for s = first, first + 19 do
		local l, _, h = Group(s)
		lW, hW = lW + l / 20, hW + h / 20
	end
	local keep, lV, hV = Core.DANGER_SHARE, 0, 0
	Core.DANGER_SHARE = 0
	for s = first, first + 19 do
		local l, _, h = Group(s)
		lV, hV = lV + l / 20, hV + h / 20
	end
	Core.DANGER_SHARE = keep
	check(lW > lV and hW < hV, "a shared sense of danger makes fear learn faster (" .. label .. ")",
		("steps alive: shared %.0f, per verb only %.0f; hit per aim: %.0f%% vs %.0f%%"):format(lW, lV, hW * 100, hV * 100))
end

local function Compare(first, label)
	local L, R, N, A, H = {}, {}, {}, {}, {}
	for s = first, first + 19 do
		local keepSocial = Core.SOCIAL
		Core.SOCIAL = 0
		for k, v in pairs(Life(true, s)) do A[k] = (A[k] or 0) + v / 20 end
		Core.SOCIAL = keepSocial
		for k, v in pairs(Life(true, s)) do L[k] = (L[k] or 0) + v / 20 end
		for k, v in pairs(Life(false, s + 1000)) do R[k] = (R[k] or 0) + v / 20 end
		local keep = Core.LIFE_W
		Core.LIFE_W = 0
		for k, v in pairs(Life(true, s)) do N[k] = (N[k] or 0) + v / 20 end
		Core.LIFE_W = keep
		local keepHarm = Core.KIN_HARM
		Core.KIN_HARM = 0
		for k, v in pairs(Life(true, s)) do H[k] = (H[k] or 0) + v / 20 end
		Core.KIN_HARM = keepHarm
	end
	check(L.ShotLate < N.ShotLate, "putting life first is what keeps it alive (" .. label .. ")",
		("shot while aimed at, last third: life first %.0f%%, life not first %.0f%%"):format(L.ShotLate * 100, N.ShotLate * 100))
	check(L.Want > R.Want, "learning body gathers more Want than random (" .. label .. ")",
		("Want per step %.3f vs %.3f"):format(L.Want, R.Want))
	check(L.ShotLate < L.ShotEarly and L.ShotLate < R.ShotLate, "staying alive emerges: it learns to heed the warning (" .. label .. ")",
		("shot while aimed at: first third %.0f%%, last third %.0f%%; random %.0f%%"):format(L.ShotEarly * 100, L.ShotLate * 100, R.ShotLate * 100))
	-- Near its kind it rarely pushes props at all; whether that is learned from harm to kin or from others mattering
	-- more there shows when both rates are above the floor.
	check(L.PushKin < 0.05, "it rarely pushes props near its own kind (" .. label .. ")",
		("pushing props with a companion near, last third: %.1f%% (harm to kin counts), %.1f%% (it does not)"):format(L.PushKin * 100, H.PushKin * 100))
	check(L.SocialBored > 3 * R.SocialBored, "bored, it seeks others (" .. label .. ")",
		("social outputs when stagnant and calm: %.0f%%, random %.0f%%; with contact not curing boredom %.0f%% (the Judge pays for it too); stagnant steps per life %.0f vs %.0f"):format(
			L.SocialBored * 100, R.SocialBored * 100, A.SocialBored * 100, L.BoredN, A.BoredN))
end
do
	-- Being looked at is a smooth expectation, not a rule: 1 dead ahead, about a third at the Body's cone angle, next
	-- to nothing side-on or behind; a Body that expects wider gazes reads more at the same angle.
	local from, dir = { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }
	local function At(deg) return { x = 500 * math.cos(math.rad(deg)), y = 500 * math.sin(math.rad(deg)), z = 0 } end
	local ahead, atCone, side, behind = Core.InView(from, dir, At(0), 25), Core.InView(from, dir, At(25), 25),
		Core.InView(from, dir, At(90), 25), Core.InView(from, dir, At(180), 25)
	local narrow, wide = Core.InView(from, dir, At(20), 15), Core.InView(from, dir, At(20), 35)
	check(math.abs(ahead - 1) < 1e-9 and math.abs(atCone - math.exp(-1)) < 1e-9 and side < 1e-5 and behind < 1e-9 and wide > narrow,
		"being looked at is a smooth expectation of a gaze",
		("cone 25: ahead %.2f, at 25 deg %.2f, side-on %.1e, behind %.1e; at 20 deg: cone 15 reads %.2f, cone 35 reads %.2f"):format(ahead, atCone, side, behind, narrow, wide))
end

do
	-- A Body reads what another could turn to see through its own head limits: a watcher whose body faces 90 degrees
	-- away can still bring it into view, one with its back turned cannot, and a Body that expects wider necks expects
	-- more exposure.
	local from, me = { x = 0, y = 0, z = 0 }, { x = 500, y = 0, z = 0 }
	local own = { Cone = 45, Yaw = 80, Pitch = 60 }
	local side = Core.Exposed(from, { x = 0, y = 1, z = 0 }, me, own)
	local back = Core.Exposed(from, { x = -1, y = 0, z = 0 }, me, own)
	local wider = Core.Exposed(from, { x = -1, y = 0, z = 0 }, me, { Cone = 45, Yaw = 120, Pitch = 60 })
	check(side > 0.9 and back < 0.05 and wider > back, "a Body sees its own head limits on others",
		("watcher's body 90 deg away %.2f, back turned %.3f, back turned to a Body expecting 120 deg necks %.2f"):format(side, back, wider))
end

do
	-- A wound learned as it lands raises the harm expected of that output there; the act's own lesson afterwards
	-- (harm nil) leaves it alone, and an act that brought none (harm 0) lowers it.
	local mind = Core.NewMind(Core.Rng(5))
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[C.bias], x[C.sighted] = 1, 1
	local zero = { 0 }
	Core.Hurt(mind, "stay", x, 0.3)
	local _, _, afterHurt = Core.Predict(mind, "stay", x)
	Core.Learn(mind, "stay", x, zero, 0, 0.3, nil)
	local _, _, afterLesson = Core.Predict(mind, "stay", x)
	Core.Learn(mind, "stay", x, zero, 0, 0.3, 0)
	local _, _, afterSafe = Core.Predict(mind, "stay", x)
	local _, _, elsewhere = Core.Predict(mind, "look:spot", x)
	check(afterHurt > 0.15 and afterLesson == afterHurt and afterSafe < afterHurt and elsewhere > 0,
		"a wound teaches as it lands; danger is shared",
		("stay in sights: %.2f after the wound, %.2f after the act's lesson, %.2f after a safe one; look in sights %.2f"):format(afterHurt, afterLesson, afterSafe, elsewhere))
end
Compare(1, "tuning seeds")
Compare(101, "fresh seeds")
CompareGroups(1, "tuning seeds")
CompareGroups(101, "fresh seeds")


-- 12. Only wounds kill: it heals, and nothing else takes health.
do
	local c = Core.Condition(Core.NewMeters())
	local h = Core.Health(20, 100, c.Health, 60)
	check(c.Health > 0 and h > 20 and Core.Health(99.9, 100, c.Health, 60) == 100,
		"only wounds kill; it heals up to full",
		("heals %+.1f hp/s; 20 hp after a minute: %.0f"):format(c.Health, h))
end

-- 12b. An injury stays with the body: hurt, it is slower and slower to react until it heals, and the same graze teaches
--      more the less life it has left.
do
	local m = Core.NewMeters()
	local whole, half, low = Core.Condition(m, 1), Core.Condition(m, 0.5), Core.Condition(m, 0.1)
	local graze, late, kill = Core.WoundShare(3, 100), Core.WoundShare(3, 20), Core.WoundShare(30, 20)
	local minutes = 30 / Core.HEAL / 60
	check(whole.Pace == 1 and half.Pace < whole.Pace and low.Pace < half.Pace and low.Reaction > half.Reaction
		and half.Reaction > whole.Reaction and math.abs(late - 5 * graze) < 1e-9 and kill == 1 and minutes >= 5,
		"an injury slows it until it heals, and a wound costs the share of the life it had left",
		("pace whole %.2f, half health %.2f, a tenth %.2f; reaction %.2f, %.2f, %.2f s; a 3 hp graze at 100 hp %.2f, at 20 hp %.2f, 30 dmg at 20 hp %.2f; 30 hp heals in %.0f min"):format(
			whole.Pace, half.Pace, low.Pace, whole.Reaction, half.Reaction, low.Reaction, graze, late, kill, minutes))
end

-- 12c. A hostile in sight is a wound to come: an armed one weighs as a quarter of a full life lost, a gun more, bare hands
--      little, and the same hostile more the less life the body has left; seen, it raises urgency before any harm.
do
	local armed, gun, bare, hurt = Core.Foreseen(1, 100), Core.Foreseen(3, 100), Core.Foreseen(0.2, 100), Core.Foreseen(1, 25)
	local calm, seen = Core.Urgency(1, 0), Core.Urgency(1, armed)
	check(math.abs(armed - 0.25) < 1e-9 and math.abs(gun - 0.75) < 1e-9 and bare < 0.1 and hurt == 1 and seen > 2 * calm,
		"a hostile in sight is a wound to come, larger as it is better armed and as the body has less life left",
		("armed %.2f, gun %.2f, bare hands %.2f, armed at 25 hp %.2f; urgency unharmed %.0f, an armed hostile in sight %.0f"):format(
			armed, gun, bare, hurt, calm, seen))
end

-- Health on top ------------------------------------------------------------------------------------------------------
do
	local x = {}
	for i = 1, #Core.CONTEXT do x[i] = 0 end
	x[1] = 1
	-- Staying alive comes first: in danger survival leads the mind, and the body then keeps out of what brings harm, however
	-- much else it would bring. With nothing to fear, survival hardly weighs.
	local mind = Core.NewMind(Core.Rng(5))
	mind.W["walk_to:spot"][1][1] = 0.4 -- walking there would be rated well (tinker)
	mind.W["walk_to:spot"][#Core.WANTS + 2][1] = 0.05 -- and bring five points of harm
	local m = Core.NewMeters()
	local calm = Core.Priorities(mind, m, x, 0)
	local hunted = Core.Priorities(mind, m, x, 2)
	local r, n = Core.Rng(9), 0
	for _ = 1, 1000 do
		local cands = { { Key = "walk_to:spot", X = x, Still = 0.5 }, { Key = "stay", X = x, Still = 1 } }
		if Core.Decide(mind, m, x, 2, cands, nil, r) == 1 then n = n + 1 end
	end
	local top = 1
	for k = 2, #hunted do if hunted[k] > hunted[top] then top = k end end
	check(top == 1 and hunted[1] > 0.9 and calm[1] < 0.3 and n == 0, "staying alive comes first: danger puts survival on top, and nothing buys harm",
		("survival weighs %.2f calm, %.2f in danger (urgency x danger 2); the harmful walk chosen %d of 1000 in danger"):format(calm[1], hunted[1], n))

end

do
	-- What it already does is kept while it serves as well as anything else, since turning onto anything else costs the
	-- time to brake (a right angle at a run: 210 / 400 s), and left when something serves clearly better.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local mind, m = Core.NewMind(Core.Rng(8)), Core.NewMeters()
	local function Kept(escape, danger)
		local r, n = Core.Rng(3), 0
		for _ = 1, 1000 do
			local cands = { { Key = "run:way", X = x, Escape = 0.2, Turn = 0 }, { Key = "run:way", X = x, Escape = escape, Turn = 210 / 400 } }
			if Core.Decide(mind, m, x, danger, cands, 1, r) == 1 then n = n + 1 end
		end
		return n / 1000
	end
	local same, better = Kept(0.2, 0), Kept(0.1, 2)
	-- A word leaves the legs running: in danger, whether it says the word or not, it keeps running.
	Core.Hurt(mind, "run:way", x, 0.2)
	local r, kept = Core.Rng(5), 0
	for _ = 1, 1000 do
		local run = { Key = "run:way", X = x, Escape = 0.2, Held = true }
		local cands = { run, { Key = "voice", X = x, Legs = run } }
		local i = Core.Decide(mind, m, x, 2, cands, 1, r)
		if i == 1 or cands[i].Legs == run then kept = kept + 1 end
	end
	check(same > 0.95 and better < 0.05 and kept == 1000, "it keeps what it does while it serves, and leaves it for what serves clearly better",
		("two equal ways, calm: keeps its own %.0f%%; another way half as dangerous: keeps its own %.0f%%; a word while running in danger: keeps running %d of 1000"):format(
			same * 100, better * 100, kept))
end
do
	-- Ground is priced by what it has cost: a stretch that cannot be crossed grows dearer every try, one crossed fades.
	local wall, cleared = nil, 6
	for _ = 1, 4 do wall = Core.StretchLost(wall, 1.5, false, 0.5) end
	for _ = 1, 3 do cleared = Core.StretchLost(cleared, 0, true, 0.5) end
	local slow = Core.StretchLost(nil, 0.4, true, 0.5)
	check(wall == 6 and cleared == 0.75 and slow == 0.4, "ground costs what it has cost the legs",
		("a wall tried 4 times: %.2f s; a blocked stretch crossed 3 times: %.2f s; a slow crossing: %.2f s"):format(wall, cleared, slow))
end
do
	-- Switching is weighed, never refused: a new move costs the seconds the legs lose getting under way (Switch), and
	-- another's gain counts only as far as the body can tell it from its own judging error (sure).
	local w = { 0, 1, 0, 0, 0 }
	local function Held(a, b, switch, sure)
		local r, n = Core.Rng(11), 0
		local scores = { { 0, a, 0, 0, 0, Turn = 0 }, { 0, b, 0, 0, 0, Turn = 0, Switch = switch },
			{ 0, 0, 0, 0, 0, Turn = 0, Switch = switch } }
		for _ = 1, 1000 do
			if Core.Fit(scores, w, 1, r, sure) == 1 then n = n + 1 end
		end
		return n / 1000
	end
	local free, costly, unsure = Held(0.5, 0.55, 0, 1), Held(0.5, 0.55, 0.3, 1), Held(0.5, 0.55, 0.3, 0.3)
	local clear = Held(0, 1, 0.3, 0.3)
	local sure = Core.Sure({ Noise = 0.02, Spread = 0.1 })
	check(free < 0.3 and costly > free and unsure > costly and unsure > 0.8 and clear < 0.1 and math.abs(sure - 0.9) < 1e-9,
		"it switches when the gain clears what switching costs and its own judging error",
		("a twin a little better: keeps its own %.0f%% free, %.0f%% when a switch costs 0.3 s, %.0f%% when also unsure (0.3); one clearly better, costly and unsure: keeps its own %.0f%%; sure %.2f from noise 0.02, spread 0.1"):format(
			free * 100, costly * 100, unsure * 100, clear * 100, sure))
end
do
	-- The best of many uncertain grades is high by luck: among fourteen rivals graded about as well as what it holds,
	-- the luckiest leads it by its judging error alone and no longer pulls it off its course every step (at a measured
	-- error of 0.05 the lucky lead and the allowance about cancel, so what it holds ties with them); a rival clearly
	-- better still wins. Without a measured error nothing changes.
	local w = { 0, 1, 0, 0, 0 }
	local function Kept(held, rivals, noise)
		local scores = { { 0, held, 0, 0, 0 } }
		for _, v in ipairs(rivals) do scores[#scores + 1] = { 0, v, 0, 0, 0 } end
		local r, n = Core.Rng(17), 0
		for _ = 1, 1000 do
			if Core.Fit(scores, w, 1, r, 1, noise) == 1 then n = n + 1 end
		end
		return n / 1000
	end
	local alike, better = {}, {}
	for i = 1, 14 do
		alike[i] = 0.9 + 0.1 * (i - 1) / 13
		better[i] = 0.1 * (i - 1) / 13
	end
	better[14] = 1
	local blind, aware = Kept(0.95, alike, nil), Kept(0.95, alike, 0.05)
	local outclassed = Kept(0.05, better, 0.05)
	check(blind < 0.2 and aware > 0.4 and aware > blind + 0.3 and outclassed < 0.1,
		"a rival's lead counts only beyond the luck of the best of many uncertain grades",
		("rivals about as good: keeps its own %.0f%% blind to its error, %.0f%% knowing it (noise 0.05); one clearly better: keeps its own %.0f%%"):format(
			blind * 100, aware * 100, outclassed * 100))
end
do
	-- The eyes are their own: they go where looking tells the most not yet known, and move on once it is known.
	local first = Core.Glance({ { W = 1.5, Age = 10 }, { W = 0.2, Age = 10 }, { W = 1, Age = 0.25 } })
	local next1 = Core.Glance({ { W = 1.5, Age = 0.25 }, { W = 0.2, Age = 10 }, { W = 1, Age = 3 } })
	local next2 = Core.Glance({ { W = 1.5, Age = 0.25 }, { W = 0.2, Age = 10 }, { W = 1, Age = 0 } })
	local looks = 0
	for _, k in ipairs(Core.KEYS) do if k:find("^look") then looks = looks + 1 end end
	check(first == 1 and next1 == 3 and next2 == 2 and looks == 0,
		"the eyes look where the most is unknown, and the mind has no say in it",
		("unseen threat first (%d), then the way ahead (%d), then around (%d); look outputs in the mind: %d of %d"):format(first, next1, next2, looks, #Core.KEYS))
end

do
	-- Running from danger: away from everything that threatens it at once, the nearer and the more it hurt the more.
	local x1, y1 = Core.Away(0, 0, { { 100, 0, 1 } })
	local x2, y2 = Core.Away(0, 0, { { 200, 0, 3 }, { 0, 800, 0.7 } })
	local x3, y3 = Core.Away(0, 0, { { 300, 0, 1 }, { 0, 300, 1 }, { 0, -300, 1 } })
	local x4 = Core.Away(0, 0, { { 300, 0, 1 }, { -300, 0, 1 } })
	local tilt = math.deg(math.atan2(-y2, -x2))
	check(math.abs(x1 + 1) < 1e-9 and x2 < -0.99 and tilt > 0 and tilt < 5 and math.abs(x3 + 1) < 1e-9 and x4 == nil
		and Core.HarmVerb("run_from:danger") == Core.HarmVerb("run:way"),
		"running from danger heads away from every threat at once, the nearest and most harmful most",
		("one east: (%.2f, %.2f); a harmer near east and gunfire far north: west, %.1f deg south; east, north and south: (%.2f, %.2f); two opposite: %s"):format(
			x1, y1, tilt, x3, y3, tostring(x4)))
end

do
	-- Escape always weighs heavily, more as health runs low, more again right after a big hit.
	local calm, low, hit = Core.Urgency(1, 0), Core.Urgency(0.25, 0), Core.Urgency(1, 0.3)
	check(calm == 20 and low > calm and hit > calm and Core.Urgency(0.25, 0.3) > low,
		"escape weighs heavily, and more as health runs low or falls fast",
		("urgency: full health %.0f, a quarter left %.0f, just lost 30 hp %.0f, both %.0f"):format(calm, low, hit, Core.Urgency(0.25, 0.3)))
end

do
	-- Escape by sightlines. A wall runs north-south at x = 100 from y = 0 to y = 400; the Body stands at (0, 0) in the
	-- open, shot from the west: the round came in along +x.
	local function Cross(a, b, c, d)
		local function O(p, q, r) return (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) end
		return (O(a, b, c) * O(a, b, d) < 0) and (O(c, d, a) * O(c, d, b) < 0)
	end
	local wa, wb = { x = 100, y = 0 }, { x = 100, y = 400 }
	local function Los(a, b) return not Cross(a, b, wa, wb) end
	local me = { x = 0, y = 0, z = 0 }
	local guesses = {}
	for _, g in ipairs(Core.ShotGuesses(me, { x = -1, y = 0, z = 0 }, 2000)) do guesses[#guesses + 1] = { Pos = g, W = 0.25 } end
	local now = Core.Exposure(guesses, me, Los)
	local behind = { x = 150, y = 60, z = 0 } -- a short step past the end of the wall, out of the shooter's line
	local open = { x = 600, y = -300, z = 0 } -- a long run across the open, past the wall's southern end
	local eBehind, eOpen = now - Core.Exposure(guesses, behind, Los), now - Core.Exposure(guesses, open, Los)
	local function Far(p)
		local d = 0
		for _, g in ipairs(guesses) do d = d + math.sqrt((p.x - g.Pos.x) ^ 2 + (p.y - g.Pos.y) ^ 2) - math.sqrt((me.x - g.Pos.x) ^ 2 + (me.y - g.Pos.y) ^ 2) end
		return d
	end
	check(math.abs(now - (1 - math.exp(-1))) < 1e-9 and eBehind > eOpen and Far(open) > Far(behind),
		"exposure reads sightlines, not distance",
		("exposed now %.2f; a short step behind the wall cuts it by %.2f, a long run across the open by %.2f (distance alone would prefer the run: %+.0f vs %+.0f units)"):format(
			now, eBehind, eOpen, Far(open) / #guesses, Far(behind) / #guesses))
end


do
	-- Danger is found, not given: the Judge feels exposure as harm; nothing tells the mind that cover is good. A fresh
	-- mind under threat picks between an open spot and a covered one, again and again, and learns from what it felt.
	local function Run(judged, seed)
		local r = Core.Rng(seed)
		local mind, m = Core.NewMind(Core.Rng(seed + 1)), Core.NewMeters()
		local CI, DI = nil, nil
		for k, name in ipairs(Core.CONTEXT) do
			if name == "covered" then CI = k elseif name == "danger" then DI = k end
		end
		local function X(covered)
			local x = {}
			for k = 1, #Core.CONTEXT do x[k] = 0 end
			x[1], x[DI], x[CI] = 1, 1, covered
			return x
		end
		local cands = { { Key = "walk_to:spot", X = X(0) }, { Key = "walk_to:spot", X = X(1) } }
		local none = { 0 }
		for _ = 1, 60 do
			local i = Core.Decide(mind, m, cands[1].X, 0, cands, nil, r)
			local harm = judged and Core.Endangered(1 - cands[i].X[CI], 0) or 0
			Core.Learn(mind, "walk_to:spot", cands[i].X, none, 0.3, 0.3, harm, 1)
		end
		local n = 0
		for _ = 1, 1000 do if Core.Decide(mind, m, cands[1].X, 0, cands, nil, r) == 2 then n = n + 1 end end
		return n / 1000
	end
	-- A frightened mind gives survival nearly all its attention and stops trying what it has not tried, so a seed that
	-- was hurt before it ever tried cover can stay in the open: most seeds learn it, not all.
	local learned, unjudged, took, each = 0, 0, 0, {}
	for seed = 1, 5 do
		local l = Run(true, seed * 17)
		learned, unjudged = learned + l / 5, unjudged + Run(false, seed * 17) / 5
		if l >= 0.9 then took = took + 1 end
		each[#each + 1] = ("%.0f%%"):format(l * 100)
	end
	local alone, pack = Core.Endangered(1, 0), Core.Endangered(1, 3)
	check(took >= 4 and unjudged > 0.3 and unjudged < 0.7 and math.abs(pack - alone) < 1e-12,
		"danger is found, not given: it learns cover from what the Judge felt; others near do not make a shot less dangerous",
		("after 60 tries it takes the covered spot %.0f%% of the time (by seed %s; no danger judged: %.0f%%); felt danger in the open alone %.2f, with 3 near %.2f"):format(
			learned * 100, table.concat(each, " "), unjudged * 100, alone, pack))
end

do
	-- A walk the Judge rates well and a run it rates little; once there is danger (the run leaves it
	-- sooner), survival leads and the run wins; with nothing to escape, the change does.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local mind, m = Core.NewMind(Core.Rng(3)), Core.NewMeters()
	local none = { 0 }
	for _ = 1, 60 do
		Core.Learn(mind, "run:way", x, { 0.1 }, 0.1, 0.3, 0, 1)
		Core.Learn(mind, "walk_to:spot", x, { 0.6 }, 0.6, 0.3, 0, 1)
		Core.Learn(mind, "p:tinker", x, { 0.5 }, 0.5, 0.3)
	end
	local u = Core.Urgency(1, 0)
	local function Share(escape)
		local r, n = Core.Rng(5), 0
		for _ = 1, 1000 do
			local cands = { { Key = "walk_to:spot", X = x, Escape = escape and 0.25 or 0 }, { Key = "run:way", X = x, Escape = escape and 0.17 or 0 } }
			if Core.Decide(mind, m, x, escape and u * 0.3 or 0, cands, nil, r) == 2 then n = n + 1 end
		end
		return n / 1000
	end
	local free, fleeing = Share(false), Share(true)
	check(free < 0.5 and fleeing >= 0.99,
		"in danger survival outweighs everything else; with nothing to escape, other priorities rule",
		("picks the run %.0f%% with nothing to escape, %.0f%% with escape weighed (urgency %.0f)"):format(free * 100, fleeing * 100, u))
end

-- Other minds (lua/tw2/sv_others.lua) ---------------------------------------------------------------------------------
TW2 = TW2 or {}
TW2.Core = Core
local Others = dofile("lua/tw2/sv_others.lua")
do
	-- A simulated other with true motives chooses among the moves it has; the Body watches and infers.
	local function Run(truth, n, limits, seed)
		local r = Core.Rng(seed)
		local model, hits, tries, adjusts = Others.New(), 0, 0, 0
		local me, threat = { x = 0, y = 0, z = 0 }, { x = 1500, y = 400, z = 0 }
		local at = { x = 700, y = -300, z = 0 }
		for t = 1, n do
			local company = { x = at.x + r(-400, 400), y = at.y + r(-400, 400), z = 0 }
			local dests, moves = Others.Moves(at, 100, me, threat, company)
			local truthP = Others.Predict({ W = truth }, moves)
			local roll, chose = r(), #moves
			for i, p in ipairs(truthP) do roll = roll - p if roll <= 0 then chose = i break end end
			if t > n / 2 then
				local p, best, bi = Others.Predict(model, moves), -1, 1
				for i, v in ipairs(p) do if v > best then best, bi = v, i end end
				tries, hits = tries + 1, hits + (bi == chose and 1 or 0)
			end
			if Others.Observe(model, moves, chose, 0, t * 0.5, limits) then adjusts = adjusts + 1 end
			assert(#model.Hist <= (limits or Others.LIMITS).History)
			if dests[chose] then at = { x = dests[chose].x, y = dests[chose].y, z = 0 } end
			if math.abs(at.x) > 3000 or math.abs(at.y) > 3000 then at = { x = 700, y = -300, z = 0 } end
		end
		return model, hits / math.max(tries, 1), adjusts
	end
	local hunter, hunterAcc = Run({ 2.5, 0, 0, -1 }, 120, { History = 20, Adjust = 1 }, 11)
	local fleer, fleerAcc = Run({ 0, -2.5, 0.5, -1 }, 120, { History = 20, Adjust = 1 }, 12)
	local chance = 1 / 9
	check(hunter.W[1] > 0.5 and fleer.W[2] < -0.5 and hunterAcc > 2 * chance and fleerAcc > 2 * chance,
		"a Body reads others' motives by matching itself onto them",
		("hunter: wants me near %.2f, next move predicted %.0f%%; fleer: wants the threat near %.2f, predicted %.0f%%; chance about %.0f%%"):format(
			hunter.W[1], hunterAcc * 100, fleer.W[2], fleerAcc * 100, chance * 100))

	local _, _, adjusts = Run({ 2.5, 0, 0, -1 }, 40, { History = 5, Adjust = 4 }, 13)
	check(adjusts <= 6, "history and adjustment limits hold",
		("40 looks every 0.5 s with history 5 and adjust every 4 s: %d adjustments (at most 6), history never above 5"):format(adjusts))

	local accShort, accLong = 0, 0
	for s = 1, 10 do
		local _, a = Run({ 2.5, 0, 0, -1 }, 120, { History = 2, Adjust = 1 }, 100 + s)
		local _, b = Run({ 2.5, 0, 0, -1 }, 120, { History = 30, Adjust = 1 }, 100 + s)
		accShort, accLong = accShort + a / 10, accLong + b / 10
	end
	check(accLong > accShort, "a longer history predicts better",
		("next move predicted: history 2 %.0f%%, history 30 %.0f%%"):format(accShort * 100, accLong * 100))

	-- Three unarmed allies and one armed hunter. The hunter has been seen approaching and watching the Body; the allies
	-- moving toward company. Options: A hidden from the hunter and free, B hidden but where an ally is headed, C open
	-- to the hunter.
	local h = Others.New()
	h.W, h.Gaze = { 2, 0, 0, -1 }, 0.8
	local ally = Others.New()
	ally.W, ally.Gaze = { 0.3, -1, 1, 0 }, 0.1
	local function Entry(m, align, cap, thenNear, thenVis, crowd)
		return { Model = m, Align = align, Capability = cap, Now = { 0.6, 1 }, Then = { thenNear, thenVis }, Crowd = crowd }
	end
	local hAlign = Others.Alignment(h, 0, 1)
	local aAlign = Others.Alignment(ally, 0.6, 0.2)
	local function Option(hidden, crowd)
		local list = { Entry(h, hAlign, 1, 0.4, hidden and 0 or 1, 0) }
		for i = 1, 3 do list[#list + 1] = Entry(ally, aAlign, 0.2, 0.4, 1, i == 1 and crowd or 0) end
		return Others.Value(list)
	end
	local A, B, C = Option(true, 0), Option(true, 1), Option(false, 0)
	check(hAlign <= -Others.GRAY and aAlign >= Others.GRAY and A > B and B > C,
		"armed hunter and unarmed allies: evade the hunter and leave allies their cover",
		("alignment: hunter %.2f, ally %.2f; worth: hidden and free %.2f, hidden but an ally's place %.2f, open to the hunter %.2f"):format(hAlign, aAlign, A, B, C))
	local help, counter = Others.Stance(0)
	check(help == 0.5 and counter == 0.5 and select(1, Others.Stance(0.31)) == 1,
		"gray means some of both, until the threshold", ("alignment 0: help %.1f, counter %.1f; past 0.3: help only"):format(help, counter))
end

-- Belief -----------------------------------------------------------------------------------------------------------------
do
	-- It believes others see as it does, until they do what that cannot explain; then the belief grows by exactly what
	-- would have allowed it, and the same thing again is no surprise.
	local own = { Cone = 45, Yaw = 80, Pitch = 60, Turn = 240 }
	local O, behind = { x = 0, y = 0, z = 0 }, { x = -500, y = 0, z = 0 }
	local ahead, back = { x = 1, y = 0, z = 0 }, { x = -1, y = 0, z = 0 }
	-- A tank last seen facing away turns onto a Body behind it and fires.
	local tank = Core.Believe(own)
	local before = Core.Exposed(O, ahead, behind, tank)
	local grew = Core.Surprise(tank, O, back, ahead, behind)
	local again = Core.Surprise(tank, O, back, ahead, behind)
	local after = Core.Exposed(O, ahead, behind, tank)
	check(grew == "reach" and again == nil and tank.Yaw == 180 and after > 0.9 and before < 0.01,
		"a tank that turns onto it faster than believed: its believed reach grows, and the same again is no surprise",
		("reach %d -> %d degrees; exposed behind it %.3f -> %.2f; second time: %s"):format(own.Yaw, tank.Yaw, before, after, tostring(again)))
	-- A gun facing away hits a Body behind it without turning: it must see behind.
	local gun = Core.Believe(own)
	local cone = Core.Surprise(gun, O, ahead, ahead, behind)
	local seen = Core.InView(O, ahead, behind, gun.Cone)
	check(cone == "cone" and seen >= 0.3 and Core.Surprise(gun, O, ahead, ahead, behind) == nil,
		"a gun that hits what it was not facing: its believed cone grows until that was in view",
		("cone %d -> %.0f degrees; behind it now %.2f in view"):format(own.Cone, gun.Cone, seen))
	-- Control: a strike on what it was already looking at changes nothing, and its own sensors never change.
	local plain = Core.Believe(own)
	local none = Core.Surprise(plain, O, ahead, ahead, { x = 500, y = 0, z = 0 })
	check(none == nil and plain.Cone == own.Cone and plain.Yaw == own.Yaw and own.Yaw == 80 and own.Cone == 45,
		"a strike it could explain changes nothing; its own sensors stay its own", ("plain: %s; own cone %d, reach %d"):format(tostring(none), own.Cone, own.Yaw))
end

-- Safety: never found, but never cornered ----------------------------------------------------------------------------------



do
	-- A corner with one way out and an open place with all eight: hidden is safer than seen, and ways out do not make a
	-- clear shot less dangerous (getting away is priced by Core.EscapeCost); with no enemy known there is no danger at all.
	local ro, rc = Core.Routes({ 400, 400, 400, 400, 400, 400, 400, 400 }, 400), Core.Routes({ 400, 400, 0, 0, 0, 0, 0, 0 }, 400)
	local hiddenOpen, hiddenCorner = Core.Endangered(0, 0, ro), Core.Endangered(0, 0, rc)
	local seenOpen, seenCorner = Core.Endangered(1, 0, ro), Core.Endangered(1, 0, rc)
	local nobody = Core.Endangered(1, 0, 0, false)
	local packed = Core.Endangered(1, 3, ro)
	check(ro == 1 and rc == 0.25 and math.abs(hiddenOpen - hiddenCorner) < 1e-12 and hiddenCorner < seenOpen
		and math.abs(seenOpen - seenCorner) < 1e-12 and math.abs(packed - seenOpen) < 1e-12 and nobody == 0,
		"hidden is safer than seen; neither ways out nor company make a clear shot less dangerous",
		("danger a second: hidden open %.3f, hidden corner %.3f, seen open %.3f, seen corner %.3f; no enemy %.0f"):format(
			hiddenOpen, hiddenCorner, seenOpen, seenCorner, nobody))
end

-- Escape is worth what it saves -------------------------------------------------------------------------------------------
do
	-- Standing in danger 0.1 a second, with a place at 0.02 600 units down a way: staying costs the most, walking there
	-- less, running there least. Nothing is ruled out: the run is simply worth the most.
	local stay = Core.EscapeCost(0.1, 0.1, 0, 3)
	local walk, run = Core.EscapeCost(0.1, 0.02, 600 / 90, 3), Core.EscapeCost(0.1, 0.02, 600 / 210, 3)
	local mind = Core.NewMind(Core.Rng(9))
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local cands = { { Key = "stay", X = x, Escape = stay, Still = 1 }, { Key = "voice", X = x, Escape = stay, Still = 1 },
		{ Key = "walk:way", X = x, Escape = walk, Still = 0.5 }, { Key = "run:way", X = x, Escape = run, Still = 0 } }
	local r, n = Core.Rng(4), 0
	for _ = 1, 1000 do if Core.Decide(mind, Core.NewMeters(), x, Core.Urgency(1, 0.3) * stay, cands, nil, r) == 4 then n = n + 1 end end
	check(math.abs(stay - 0.3) < 1e-9 and math.abs(walk - 0.246) < 1e-3 and math.abs(run - 0.1743) < 1e-3 and n >= 990,
		"a wounded Body runs because running is worth the most, not because it is told to",
		("over 3 s: stay %.3f, walk %.3f, run %.3f; the run chosen %d of 1000 times"):format(stay, walk, run, n))
end

do
	-- With nowhere safer to reach, a moving target is still harder to hit: running beats walking beats standing, and
	-- cover reached in 2 s beats running in the open.
	local here = Core.Endangered(1, 0, 1)
	local stay = Core.EscapeCost(here, here, 0, 3)
	local run = Core.EscapeCost(Core.Dodged(here, 1), Core.Dodged(here, 1), 0.5, 3)
	local walk = Core.EscapeCost(Core.Dodged(here, 0.43), Core.Dodged(here, 0.43), 0.5, 3)
	local cover = Core.EscapeCost(Core.Dodged(here, 1), Core.Endangered(0, 0, 1), 2, 3)
	check(run < walk and walk < stay and cover < run,
		"running is the best alternative to no alternative, and cover beats it",
		("over 3 s: stay %.3f, walk %.3f, run %.3f, run to cover %.3f"):format(stay, walk, run, cover))
end

do
	-- Turning costs time that serves nothing else: a slightly better place behind it loses to carrying on, while the
	-- same place with no turn to make wins.
	local function Pick(turnBack)
		local scores = {
			{ 0, 0.0, 0, 0, 0, Turn = 0 }, { 0, 0.95, 0, 0, 0, Turn = 0 },
			{ 0, 1.0, 0, 0, 0, Turn = turnBack }, { 0, 0.5, 0, 0, 0, Turn = 0.7 },
		}
		local r, n = Core.Rng(5), 0
		for _ = 1, 1000 do
			if Core.Fit(scores, { 0, 1, 0, 0, 0 }, nil, r) == 3 then n = n + 1 end
		end
		return n
	end
	local back, still = Pick(1.05), Pick(0)
	check(back < 50 and still > 700, "turning back costs the time it takes",
		("the better place behind it chosen %d of 1000; with no turn to make %d of 1000"):format(back, still))
end

do
	-- The mind's map of the ways out is read at any heading between the ones it judged.
	local map = {}
	for h = 1, Core.HEADINGS do map[h] = h end
	local at0, at11, at360, wrap = Core.MapAt(map, 0), Core.MapAt(map, 11.25), Core.MapAt(map, 360), Core.MapAt(map, 348.75)
	check(at0 == 1 and math.abs(at11 - 1.5) < 1e-9 and at360 == 1 and math.abs(wrap - 8.5) < 1e-9,
		"the map of the ways out reads between headings and wraps round",
		("at 0 %.2f, 11.25 %.2f, 360 %.2f, 348.75 %.2f"):format(at0, at11, at360, wrap))
end

do
	-- Between two thoughts the body acts on the mind's last priorities, whatever it would weigh now: told to
	-- socialize, it takes what serves company even where a fresh thought would put survival first.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local mind, m = Core.NewMind(Core.Rng(4)), Core.NewMeters()
	local r, n = Core.Rng(2), 0
	for _ = 1, 1000 do
		local cands = { { Key = "stay", X = x, Escape = 0, Social = 0 }, { Key = "voice", X = x, Escape = 0.3, Social = 1 } }
		if Core.Decide(mind, m, x, 5, cands, nil, r, nil, { 0, 1, 0, 0, 0 }) == 2 then n = n + 1 end
	end
	local fresh = Core.Priorities(mind, m, x, 5)
	check(n == 1000 and fresh[1] > 0.9, "between thoughts the body acts on the mind's last priorities",
		("told to socialize: the word chosen %d of 1000 (a fresh thought would give survival %.2f)"):format(n, fresh[1]))
end

do
	-- Surviving: one option far worse than the rest does not flatten them. Costs 0.05, 0.11 and 0.9, the 0.11 one held:
	-- the one half as dangerous is taken.
	local scores = { { -0.05, 0, 0, 0, 0 }, { -0.11, 0, 0, 0, 0 }, { -0.9, 0, 0, 0, 0 } }
	local rng, safest = Core.Rng(5), 0
	for _ = 1, 1000 do
		if Core.Fit(scores, { 1, 0, 0, 0, 0 }, 2, rng) == 1 then safest = safest + 1 end
	end
	check(safest >= 900, "a far worse option does not hide how much safer the safest is",
		("safest taken %d/1000 over the held one twice as dangerous"):format(safest))
end

do
	-- Calm, on fire (boredom 0), nothing appealing: it still gives survival nothing, for there is nothing to survive.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local m = Core.NewMeters()
	m.Boredom = 0
	local mind = Core.NewMind(Core.Rng(9))
	for _, p in ipairs({ "socialize", "explore", "tinker", "rest" }) do
		for _ = 1, 20 do Core.Learn(mind, "p:" .. p, x, { -0.2 }, 0.5, 0.3) end
	end
	local w, v = Core.Priorities(mind, m, x, 0)
	check(w[1] == 0 and v[2] < 0 and v[3] < 0, "with nothing to survive, survival is never chosen by default",
		("calm with nothing appealing (socialize %.2f, explore %.2f): survival's share %.2f"):format(v[2], v[3], w[1]))
end

do
	-- Nothing makes it lean on survival but what pursuing the rest has cost: a fresh mind in danger still splits its
	-- attention; after eight steps there in which wounds came whatever else it held, the rest is not worth it there.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1], x[Core.CONTEXT_INDEX.danger] = 1, 1
	local m = Core.NewMeters()
	local fresh, taught = Core.NewMind(Core.Rng(8)), Core.NewMind(Core.Rng(8))
	local curve = {}
	for step = 1, 8 do
		local w = Core.Priorities(taught, m, x, 2)
		curve[#curve + 1] = ("%.2f"):format(w[1])
		Core.Teach(taught, x, w, { 0 }, 0.3, 0.3, 1, 0.2)
	end
	local wf = Core.Priorities(fresh, m, x, 2)
	local wt, vt = Core.Priorities(taught, m, x, 2)
	check(wt[1] >= 0.99 and wt[1] > wf[1], "it leans on survival because the rest has cost it, not because it is told to",
		("survival's share in danger, step by wounded step: %s, then %.3f (fresh %.2f; socializing worth %.2f, exploring %.2f there)"):format(
			table.concat(curve, " "), wt[1], wf[1], vt[2], vt[3]))
end

do
	-- Fear is its own and fades: five wounds make survival weigh heavily even when calm; ten steps that end unharmed
	-- bring it back to where an untouched mind has it.
	local mind, fresh = Core.NewMind(Core.Rng(3)), Core.NewMind(Core.Rng(3))
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local m = Core.NewMeters()
	for _ = 1, 5 do Core.Hurt(mind, "run:way", x, 0.3) end
	local scared = Core.Priorities(mind, m, x, 0)[1]
	for _ = 1, 10 do Core.Learn(mind, "walk:way", x, { 0 }, 0, 0.3, 0) end
	local calm, untouched = Core.Priorities(mind, m, x, 0)[1], Core.Priorities(fresh, m, x, 0)[1]
	check(scared > 0.5 and math.abs(calm - untouched) < 0.05, "fear fades while it stays unharmed",
		("survival weighs %.2f calm after five wounds, %.2f after ten unharmed steps (untouched %.2f)"):format(scared, calm, untouched))
end

do
	-- Seen from 2600 units, where it fills a sliver of the view: being out of sight is still far better than in it.
	local seen = Core.Endangered(Core.SeenAt(2600) * Core.SeenCost(2600, 2600), 0, 0.5)
	local hidden = Core.Endangered(0, 0, 0.5)
	local close = Core.Endangered(Core.SeenAt(80) * Core.SeenCost(80, 80), 0, 0.5)
	check(seen > 2 * hidden and close > seen, "being seen at all is worth hiding from, and being big on screen more",
		("danger a second: in sight 2600 u off %.3f, out of sight %.3f, in sight 80 u off %.3f"):format(seen, hidden, close))
end

do
	-- A shot lands as surely as the Body fills the shooter's view: filling a tenth of it is all but certain, and it
	-- fades with the square of the distance.
	local half = math.sqrt(Core.BODY_AREA / (Core.VIEW_K * 0.1))
	local h, c1, c3, c9 = Core.CrossSection(half), Core.CrossSection(100), Core.CrossSection(300), Core.CrossSection(900)
	check(h >= 0.99 and c1 > c3 and c3 > c9 and Core.HitAt(900, 900) == c9 and Core.HitAt(1800, 900) < c9 / 4 + 1e-12,
		"a shot lands as surely as the Body fills the shooter's view",
		("a tenth of the view at %.0f units: %.3f; at 100 %.3f, 300 %.3f, 900 %.4f; past its reach x%.2f"):format(
			half, h, c1, c3, c9, Core.HitAt(1800, 900) / Core.CrossSection(1800)))
end


do
	-- Just wounded with most ways open: found all the same, so it counts as seen whatever cover it thinks it has.
	local found = Core.Endangered(1, 0, 0.8) * 3
	local thought = Core.Endangered(0.5, 0, 0.8) * 3
	check(math.abs(found - 0.9) < 1e-9 and found > thought,
		"a wound means it has been found",
		("staying 3 s found %.3f, as half covered as it thinks %.3f"):format(found, thought))
end

do
	-- Running on down its way costs less than turning back the way it came to reach the same safety.
	local here, there = Core.Endangered(1, 0, 0.8), 0.02
	local keep = Core.EscapeCost(here, there, 600 / 210, 3)
	local back = Core.EscapeCost(here, there, 420 / 400 + 600 / 210, 3)
	check(math.abs(keep - 0.460) < 1e-3 and math.abs(back - 0.578) < 1e-3 and back > keep,
		"turning back costs the time to turn",
		("over 3 s: keep going %.3f, turn back %.3f"):format(keep, back))
end

do
	-- In the open, 300 units from a gun: getting 600 units farther is worth running for.
	local here = Core.Endangered(1, 0, 1)
	local at900 = Core.SeenAt(900) * Core.HitAt(900, 300)
	local away = Core.Endangered(at900, 0, 1)
	local stay = Core.EscapeCost(here, here, 0, 3)
	local run = Core.EscapeCost(here, away, 210 / 400 + 600 / 210, 3)
	local seen = Core.Exposure({ { Pos = 0, W = 1 } }, 0, function() return at900 end)
	check(math.abs(stay - 0.900) < 1e-3 and math.abs(run - 0.582) < 1e-3 and stay > run and math.abs(seen - (1 - math.exp(-at900))) < 1e-9 and Core.SeenAt(900) > 0.99,
		"in the open, getting farther from the gun is worth running for",
		("hit at 300 %.2f, at 900 %.2f; stay %.3f, run away %.3f"):format(Core.HitAt(300, 300), Core.HitAt(900, 300), stay, run))
	-- Across a map, 10000 units off: the same run gains far less. A measure, not a pass.
	local farHere = Core.Endangered(1, 0, 1)
	local farAway = Core.Endangered(Core.SeenAt(10600) * Core.HitAt(10600, 10000), 0, 1)
	local farRun = Core.EscapeCost(farHere, farAway, 210 / 400 + 600 / 210, 3)
	print(("  measure: shooter 10000 off, stay %.3f, run 600 away %.3f (margin %.3f)"):format(
		Core.EscapeCost(farHere, farHere, 0, 3), farRun, Core.EscapeCost(farHere, farHere, 0, 3) - farRun))
end

do
	-- Shot while running: the wound teaches about going there, not about running. Walking and running to the same place
	-- then expect the same harm, and the run gets there sooner, so it is always the better way out.
	local mind = Core.NewMind(Core.Rng(11))
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1], x[Core.CONTEXT_INDEX.danger] = 1, 1
	for _ = 1, 5 do Core.Hurt(mind, "run:way", x, 0.3) end
	local _, _, hr = Core.Predict(mind, "run:way", x)
	local _, _, hw = Core.Predict(mind, "walk:way", x)
	local here, there = Core.Endangered(1, 0, 0.5), Core.Endangered(0.3, 0, 0.5)
	local cands = { { Key = "walk:way", X = x, Escape = Core.EscapeCost(here, there, 630 / 90, 3), Still = 0.5 },
		{ Key = "run:way", X = x, Escape = Core.EscapeCost(here, there, 630 / 210, 3), Still = 0 } }
	local r, n = Core.Rng(6), 0
	for _ = 1, 1000 do if Core.Decide(mind, Core.NewMeters(), x, Core.Urgency(1, 0.3) * here * 3, cands, nil, r) == 2 then n = n + 1 end end
	check(hr > 0 and math.abs(hr - hw) < 1e-9 and n == 1000 and Core.HarmVerb("walk_to:spot") == Core.HarmVerb("run_to:spot"),
		"pace teaches no harm of its own, so running is always the better way out",
		("after 5 wounds while running: harm expected running %.3f, walking %.3f; the run chosen %d of 1000"):format(hr, hw, n))
end

-- What has hurt it weighs more ------------------------------------------------------------------------------------------
do
	-- Five watchers around it, one of them the one that hurt it in each of its last two steps (remembered at 1 and 0.5):
	-- hiding from that one is now worth more than hiding from any bystander; with no harm remembered they tie. Seen by
	-- the other four either way, it is unseen by all of them exp(-sum of their weights).
	local function Watchers(harm)
		local g = {}
		for i = 1, 5 do g[i] = { Pos = i, W = 1.5 * (1 + (i == 1 and harm or 0)) } end
		return g
	end
	local function HiddenFrom(k) return function(pos) return pos ~= k end end
	local tie = { 1 - Core.Exposure(Watchers(0), 0, HiddenFrom(1)), 1 - Core.Exposure(Watchers(0), 0, HiddenFrom(2)) }
	local hurt = { 1 - Core.Exposure(Watchers(1.5), 0, HiddenFrom(1)), 1 - Core.Exposure(Watchers(1.5), 0, HiddenFrom(2)) }
	check(math.abs(tie[1] - tie[2]) < 1e-9 and hurt[1] > hurt[2] and math.abs(hurt[1] - math.exp(-6)) < 1e-9 and math.abs(hurt[2] - math.exp(-8.25)) < 1e-9,
		"cover from the one that hurt it is worth more than cover from a bystander",
		("no harm: hidden from it %.3f, from a bystander %.3f; hurt twice: %.3f vs %.3f"):format(tie[1], tie[2], hurt[1], hurt[2]))
end

do
	-- Eyes that cannot see a place never make it safer, and one pair that does is enough: a hostile in full view (weight
	-- 1.5) among ten guesses that cannot see the place leaves it as exposed as the hostile alone.
	local alone = Core.Exposure({ { Pos = 1, W = 1.5 } }, 0, function(from) return from == 1 end)
	local crowd = { { Pos = 1, W = 1.5 } }
	for i = 2, 11 do crowd[i] = { Pos = i, W = 0.7 } end
	local among = Core.Exposure(crowd, 0, function(from) return from == 1 end)
	local two = Core.Exposure({ { Pos = 1, W = 1.5 }, { Pos = 2, W = 1.5 } }, 0, function() return true end)
	check(math.abs(among - alone) < 1e-9 and alone > 0.75 and two > alone,
		"eyes that cannot see a place never make it safer, and one pair that does is enough",
		("one hostile in view: exposed %.2f alone, %.2f among ten guesses that cannot see; two in view %.2f"):format(alone, among, two))
end

-- One memory --------------------------------------------------------------------------------------------------------------
do
	-- Memory is streams by kind, each its last EVENTS entries. A wound counts in full while remembered; once its step
	-- ends, each step with no wound adds a quiet entry, so it is gone after EVENTS quiet steps; newer wounds push it out
	-- sooner. Touches dull
	-- within the steps remembered.
	local steps, LIMIT, Y = {}, 10, Core.EVENTS
	Core.Push(steps, { Key = "stay" }, LIMIT)
	Core.Remember(steps, "harm", { Ent = "hunter" }, "hunter")
	Core.Remember(steps, "harm", { Ent = "hunter", From = 1 }, "hunter")
	local once = #Core.Recall(steps, "harm")
	local weight = Core.Recall(steps, "harm")[1][2]
	local kept = {}
	for k = 1, Y + 1 do
		Core.Push(steps, { Key = "voice" }, LIMIT)
		kept[#kept + 1] = #Core.Recall(steps, "harm")
	end
	Core.Push(steps, { Key = "stay" }, LIMIT)
	Core.Remember(steps, "harm", { Ent = "a" }, "a")
	for k = 1, Y do Core.Remember(steps, "harm", { Ent = k }, k) end
	local newest = Core.Recall(steps, "harm")
	local pushed = true
	for _, r in ipairs(newest) do if r[1].Ent == "a" then pushed = false end end
	check(once == 1 and weight == 1 and kept[Y] == 1 and kept[Y + 1] == 0 and #newest == Y and pushed,
		"memory is streams by kind: quiet steps and newer events of its kind push the old out",
		("same harmer twice in a step kept once, weight %.0f; remembered as its step ends, then after each quiet step: %s; %d newer wounds push out the first: %s"):format(
			weight, table.concat(kept, " "), Y, tostring(pushed)))
	local touched = {}
	local first = Core.Felt(Core.Habit(touched), "touched", 1, select(2, Core.Habit(touched)))
	local again
	for _ = 1, 4 do again = Core.Felt(Core.Habit(touched), "touched", 1, select(2, Core.Habit(touched))) end
	for _ = 1, LIMIT do Core.Push(touched, {}, LIMIT) end
	local later = Core.Felt(Core.Habit(touched), "touched", 1, select(2, Core.Habit(touched)))
	check(again < 0.3 * first and later == first, "touches dull within the steps remembered, and feel fresh once those are gone",
		("first %.2f, fifth in one step %.2f, after %d new steps %.2f"):format(first, again, LIMIT, later))
end

do
	-- Cover before contact: with no enemy known, the enemies it expects unseen are past where its sight ends.
	local function End(x, y, d) return { Pos = { x = x, y = y, z = 64 }, d = d } end
	local function Ring(far)
		local ends = {}
		for k = 1, 8 do ends[k] = End(k, 0, k <= far and 2000 or 40) end
		return ends
	end
	local function Open() return 1 end
	-- Judged from where it stands, each place with its own ring: open ground (8 far ends), a nook (2), a dead end (0).
	local open = Core.Exposure(Core.Unseen(Ring(8), 0.5, 256), nil, Open)
	local nook = Core.Exposure(Core.Unseen(Ring(2), 0.5, 256), nil, Open)
	local shut = Core.Exposure(Core.Unseen(Ring(0), 0.5, 256), nil, Open)
	local warier = Core.Exposure(Core.Unseen(Ring(8), 1, 256), nil, Open)
	local unwary = Core.Exposure(Core.Unseen(Ring(8), 0, 256), nil, Open)
	-- From one place, a spot hidden from all but one far end beats open ground.
	local ring = Core.Unseen(Ring(8), 0.5, 256)
	local walled = Core.Exposure(ring, nil, function(from) return from.x == 1 and 1 or 0 end)
	check(nook < 0.5 * open and shut == 0 and warier > open and unwary == 0 and walled < 0.25 * open,
		"before contact, where it stands is as watched as it has far sightlines, as far as it is wary",
		("open %.3f, nook %.3f, dead end %.3f; warier open %.3f, unwary %.3f; a spot seen by one end of eight %.3f"):format(
			open, nook, shut, warier, unwary, walled))
end

do
	-- The legs' watchdog moves are priced by what they cost, never laid down in order: each is tried, the uncertain ones
	-- more, until the one that has lost the least time is known and taken.
	local r = Core.Rng(5)
	local truth = { 1.5, 1.2, 0.4, 0.9, 0.45 }
	local t, fields, late, rival = {}, { "a", "b", "c", "d", "e" }, 0, 0
	for step = 1, 400 do
		local k = Core.Cheapest(t, fields, r)
		Core.Cost(t, fields[k], truth[k] + r(-0.3, 0.3))
		if step > 300 then
			if k == 3 then late = late + 1 elseif k == 5 then rival = rival + 1 end
		end
	end
	local tried = true
	for _, f in ipairs(fields) do tried = tried and (t[f .. "N"] or 0) >= 2 end
	check(tried and late > 90 and t.eN > t.bN, "the legs take the move that has cost the least, trying a close rival longest",
		("each tried twice: %s; last 100 checks: cheapest %d, the rival 0.05 s dearer %d, the rest %d; learned %.2f s (n %d) and %.2f s (n %d); a move 0.8 s dearer tried %d times"):format(
			tostring(tried), late, rival, 100 - late - rival, t.c, t.cN, t.e, t.eN, t.bN))
end

do
	-- Cover is a sightline blocker: being seen costs in every need, not only in survival.
	local r = Core.Rng(7)
	local w = { 0, 1, 0, 0, 0 } -- calm: only socializing weighs
	local function Opt(social, seen) return { 0, social, 0, 0, 0, Seen = seen } end
	local function Share(a, b, n)
		local first = 0
		for _ = 1, n do if Core.Fit({ a, b }, w, nil, r) == 1 then first = first + 1 end end
		return first / n
	end
	local tieHidden = Share(Opt(0.5, 0.1), Opt(0.5, 0.4), 4000)
	local tieBlind = Share(Opt(0.5, 0), Opt(0.5, 0), 4000)
	local needWins = Share(Opt(1, 0.4), Opt(0, 0.1), 4000)
	check(tieHidden > 0.75 and math.abs(tieBlind - 0.5) < 0.05 and needWins > 0.75,
		"calm, the same company in a hidden place beats it in the open, and a clearly better choice still beats a little exposure",
		("hidden picked %.2f of ties (%.2f with sight unpriced); far better company in the open picked %.2f"):format(
			tieHidden, tieBlind, needWins))
end

do
	-- A fall hurts as a player's does: nothing up to the safe fall speed, 10 hp past it, however far. The legs weigh a
	-- drop by the share of the life it would cost, so the same drop is cheap to a healthy Body and deadly to a dying one.
	local h = Core.FallHeight(600)
	local soft, hard = Core.FallWound(500), Core.FallWound(900)
	local short, healthy, dying = Core.DropShare(-100, 600, 100), Core.DropShare(-300, 600, 100), Core.DropShare(-300, 600, 10)
	check(math.abs(h - 231) < 1 and soft == 0 and hard == 10 and short == 0 and math.abs(healthy - 0.1) < 1e-9 and dying >= 1,
		"a fall costs what a player's does, weighed against the life left",
		("unhurt up to %.0f u; landing at 500 u/s: %d hp, at 900: %d hp; a 100 u drop costs %.2f of its life, a 300 u drop %.2f when healthy, %.2f at 10 hp"):format(
			h, soft, hard, short, healthy, dying))
end

do
	-- Wanting nothing is no need at all: minds that know what their needs bring want nothing on fire and company when
	-- stagnant. A body that wants nothing keeps on, slips out of sight where that is worth what a switch costs, and leaves
	-- off what is worth less than nothing. Hurt until nothing is worth it, quiet time makes it forget, and it wants again.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local brings, m = { 0.6, 0.35, 0.3, 0.05 }, Core.NewMeters()
	local content, stagnant, back = 0, 0, 0
	local function Held(mind)
		local sum = 0
		for _, v in ipairs((Core.Priorities(mind, m, x, 0))) do sum = sum + v end
		return sum
	end
	for seed = 1, 200 do
		local mind = Core.NewMind(Core.Rng(seed))
		for k = 1, 4 do
			for _ = 1, 15 do Core.Learn(mind, "p:" .. Core.PRIORITIES[k + 1], x, { 0 }, brings[k], 0.3, 0) end
		end
		m.Boredom = 0
		content = content + (Core.Leading(Core.Priorities(mind, m, x, 0)) == "content" and 1 or 0)
		m.Boredom = 1
		stagnant = stagnant + Core.Priorities(mind, m, x, 0)[2] / 200
		for _ = 1, 6 do Core.Teach(mind, x, { 0, 0.25, 0.25, 0.25, 0.25 }, { 0 }, 0.3, 0.3, 1, 0.5) end
		local hurt = Held(mind)
		for _ = 1, 40 do Core.Teach(mind, x, Core.Priorities(mind, m, x, 0), { 0 }, 0.3, 0.3, 1, 0) end
		if hurt == 0 and Held(mind) > 0.5 then back = back + 1 end
	end
	local none = { 0, 0, 0, 0, 0 }
	local r, kept, hid, settled = Core.Rng(3), 0, 0, 0
	for _ = 1, 1000 do
		local same = { 0, 0, 0, 0, 0, Switch = 0.5, Seen = 0.5 }
		if Core.Fit({ { 0, 0, 0, 0, 0, Seen = 0.5 }, same, same }, none, 1, r) == 1 then kept = kept + 1 end
		if Core.Fit({ { 0, 0, 0, 0, 0, Seen = 0.9 }, { 0, 0, 0, 0, 0, Switch = 0.5, Seen = 0 } }, none, 1, r) == 2 then hid = hid + 1 end
		if Core.Fit({ { 0, 0, 0, 0, 0, Worth = -0.6 }, { 0, 0, 0, 0, 0, Worth = 0, Switch = 0.5 } }, none, 1, r) == 2 then settled = settled + 1 end
	end
	check(content == 200 and stagnant > 0.5 and back == 200 and kept > 900 and hid > 900 and settled > 900,
		"wanting nothing is no need at all, and quiet time brings wants back",
		("content on fire %d of 200, company's share when stagnant %.2f, wants again after being hurt out of them %d of 200; wanting nothing: keeps on %d of 1000, takes cover when in plain view %d, leaves off what is worth less than nothing %d"):format(
			content, stagnant, back, kept, hid, settled))
end

do
	-- Fear goes when what it feared has gone. An injury makes a threat matter more and is no threat itself; a lesson that
	-- has all but faded holds next to none of its attention, though nothing else pulls (on fire); a real danger holds it all.
	local x = {}
	for k = 1, #Core.CONTEXT do x[k] = 0 end
	x[1] = 1
	local m = Core.NewMeters()
	m.Boredom = 0
	local fresh, faded, hunted, label = 0, 0, 0, 0
	for seed = 1, 200 do
		local mind = Core.NewMind(Core.Rng(seed))
		for k = 2, #Core.PRIORITIES do mind.W["p:" .. Core.PRIORITIES[k]][2][1] = 0.3 end
		Core.Hurt(mind, "run:way", x, 0.1)
		fresh = fresh + Core.Priorities(mind, m, x, 0)[1] / 200
		for _ = 1, 120 do Core.Learn(mind, "run:way", x, { 0 }, 0.2, 0.3, 0, 0.125) end
		local w = Core.Priorities(mind, m, x, 0)
		faded, label = faded + w[1] / 200, label + (Core.Leading(w) == "content" and 1 or 0)
		hunted = hunted + Core.Priorities(mind, m, x, Core.Urgency(0.5, 0, 1) * 0.06 * 3)[1] / 200
	end
	check(Core.Urgency(0.3, 0, 0) == 0 and Core.Urgency(0.3, 0, 1) > Core.Urgency(1, 0, 1) and fresh > 0.4 and faded < 0.05
			and label == 200 and hunted > 0.99,
		"fear fades with what it feared: an injury is no threat, and a faint lesson holds little attention",
		("escape weighs %.0f at 30 hp with nothing threatening, %.0f threatened (%.0f unhurt); survival holds %.2f just after a wound, %.3f after 120 quiet steps (content %d of 200), %.2f in danger"):format(
			Core.Urgency(0.3, 0, 0), Core.Urgency(0.3, 0, 1), Core.Urgency(1, 0, 1), fresh, faded, label, hunted))
end

do
	-- A hurt Body is more cautious, with no alarm: the worse it is hurt, the more often it takes the less seen of two
	-- places over better company, evenly more as its health falls. What it wants still counts, and where both places are
	-- as seen the injury changes nothing. Holding all its attention, survival counts the injury itself, once.
	local r = Core.Rng(11)
	local function Hides(w, hurt, seen)
		local open, dark, n = { 0, 1, 0, 0, 0, Seen = seen }, { -0.5, 0, 0, 0, 0, Seen = 0.1 }, 0
		for _ = 1, 4000 do if Core.Fit({ open, dark }, w, nil, r, 1, nil, hurt) == 2 then n = n + 1 end end
		return n / 4000
	end
	local calm, share, rising = { 0, 0.5, 0, 0, 0 }, {}, true
	for k = 0, 4 do share[k] = Hides(calm, k / 5, 0.4) end
	for k = 1, 4 do rising = rising and share[k] >= share[k - 1] end
	local same, sameHurt = Hides(calm, 0, 0.1), Hides(calm, 0.8, 0.1)
	local flee, fleeHurt = Hides({ 1, 0, 0, 0, 0 }, 0, 0.4), Hides({ 1, 0, 0, 0, 0 }, 0.8, 0.4)
	check(rising and share[0] < 0.25 and share[4] > 0.75 and math.abs(same - sameHurt) < 0.03
			and math.abs(flee - fleeHurt) < 0.03,
		"the worse it is hurt the more cover is worth to it, by value and with no alarm",
		("takes the hidden place over company in the open: %.2f unhurt, %.2f, %.2f, %.2f, %.2f at 20 hp; both as hidden %.2f and %.2f; all survival %.2f and %.2f"):format(
			share[0], share[1], share[2], share[3], share[4], same, sameHurt, flee, fleeHurt))
end

print(fails == 0 and "ALL PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
