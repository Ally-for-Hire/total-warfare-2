-- Factions: what the model a Body wears makes it in the eyes of the base game's NPCs. All of it is data: which models
-- belong to which side (MODELS), which NPC classes belong to which side (CLASSES, read from the NPC's own Classify, so
-- an addon NPC that uses the HL2 classes counts too), and how an NPC of one side treats a Body of another (TREATS). The
-- game does the rest: an NPC told to hate a Body hunts it, one told to like it holds its fire and fights beside it.
-- Nothing here tells a Body what to think of an NPC; that it learns from what the NPC does (Judge.Surprise, Others).
-- A Body's side follows its model: change the model and the NPCs change their minds within a second.
local Factions = TW2.Factions or {}
TW2.Factions = Factions

-- Fragments of a model path, lower case, and the side a model containing one belongs to; the first match wins. Covers
-- the NPC models and their models/player/ counterparts. A model matching none belongs to no side and is left to the
-- game's own relationships.
Factions.MODELS = {
	{ "group03m/", "rebel" }, { "group03/", "rebel" }, { "alyx", "rebel" }, { "barney", "rebel" }, { "monk", "rebel" },
	{ "/eli.mdl", "rebel" }, { "kleiner", "rebel" }, { "mossman", "rebel" }, { "odessa", "rebel" }, { "magnusson", "rebel" },
	{ "police", "combine" }, { "combine", "combine" }, { "breen", "combine" },
	{ "group01/", "citizen" }, { "group02/", "citizen" },
	{ "zombie", "creature" }, { "corpse", "creature" },
}

-- NPC classes (names of the CLASS_ globals, so one missing from the game is skipped) and the side they are on.
Factions.CLASSES = {
	combine = { "CLASS_COMBINE", "CLASS_METROPOLICE", "CLASS_MANHACK", "CLASS_SCANNER", "CLASS_COMBINE_HUNTER",
		"CLASS_COMBINE_GUNSHIP", "CLASS_STALKER", "CLASS_PROTOSNIPER", "CLASS_MILITARY" },
	rebel = { "CLASS_CITIZEN_REBEL", "CLASS_PLAYER_ALLY", "CLASS_PLAYER_ALLY_VITAL", "CLASS_VORTIGAUNT",
		"CLASS_HACKED_ROLLERMINE" },
	citizen = { "CLASS_CITIZEN_PASSIVE" },
	creature = { "CLASS_ZOMBIE", "CLASS_HEADCRAB", "CLASS_ANTLION", "CLASS_BARNACLE", "CLASS_ALIEN_MONSTER",
		"CLASS_ALIEN_PREDATOR", "CLASS_ALIEN_MILITARY" },
}

-- How an NPC of a side (rows) treats a Body of a side (columns), after the HL2 defaults between the same classes. A
-- pair not listed is left to the game.
Factions.TREATS = {
	combine = { combine = "D_LI", rebel = "D_HT", citizen = "D_NU" },
	rebel = { combine = "D_HT", rebel = "D_LI", citizen = "D_LI" },
	citizen = { combine = "D_FR", rebel = "D_LI", citizen = "D_LI", creature = "D_FR" },
	creature = { combine = "D_HT", rebel = "D_HT", citizen = "D_HT", creature = "D_LI" },
}
Factions.PRIORITY = 50

-- What a Body may wear when it is given a side (tw2_faction), and the sides a Body picks from when none is given.
Factions.WEAR = { citizen = {}, rebel = {},
	combine = { "models/police.mdl", "models/combine_soldier.mdl", "models/combine_soldier_prisonguard.mdl",
		"models/combine_super_soldier.mdl" } }
for i = 1, 9 do
	table.insert(Factions.WEAR.citizen, ("models/humans/group01/male_0%d.mdl"):format(i))
	table.insert(Factions.WEAR.rebel, ("models/humans/group03/male_0%d.mdl"):format(i))
end
for _, i in ipairs({ 1, 2, 3, 4, 6, 7 }) do
	table.insert(Factions.WEAR.citizen, ("models/humans/group01/female_0%d.mdl"):format(i))
	table.insert(Factions.WEAR.rebel, ("models/humans/group03/female_0%d.mdl"):format(i))
end
Factions.MIX = { "citizen", "rebel", "combine" }

--- The side a model belongs to, or nil.
function Factions.Of(model)
	model = string.lower(model or "")
	for _, m in ipairs(Factions.MODELS) do
		if string.find(model, m[1], 1, true) then return m[2] end
	end
end

local BySide -- [CLASS_ value] = side, built on first use (the CLASS_ globals exist only in the game)
--- The side an NPC is on, by its own class, or nil.
function Factions.OfNPC(npc)
	if not BySide then
		BySide = {}
		for side, names in pairs(Factions.CLASSES) do
			for _, name in ipairs(names) do
				if _G[name] then BySide[_G[name]] = side end
			end
		end
	end
	return BySide[npc:Classify()]
end

--- A model for a new Body: one of side's, or (no side, or one with nothing to wear) of a side picked at random.
function Factions.Pick(side)
	local wear = Factions.WEAR[side]
	if not wear or #wear == 0 then wear = Factions.WEAR[Factions.MIX[math.random(#Factions.MIX)]] end
	return wear[math.random(#wear)]
end

--- Tells npc how to treat body, from the sides of both. A Body whose side was once told to the NPCs and now has none
--- (or a pair the table leaves out) goes back to neutral.
function Factions.Relate(npc, body)
	if not (IsValid(npc) and npc:IsNPC() and IsValid(body)) or npc == body then return end
	local row = Factions.TREATS[Factions.OfNPC(npc) or ""]
	local d = row and body.Faction and _G[row[body.Faction] or ""]
	if d then
		npc:AddEntityRelationship(body, d, Factions.PRIORITY)
		if d == D_HT then Factions.Arm(npc) end
	elseif body.FactionTold then
		npc:AddEntityRelationship(body, D_NU, 0)
	end
end

-- How dangerous an NPC that hates a Body is, all in the world: its weapon proficiency (tw2_npc_proficiency) and how far
-- it looks (tw2_npc_sight), set when it is first told to hate one; and the damage every NPC deals to a Body
-- (tw2_npc_damage). Each setting's neutral value (-1, 0, 1) leaves the game's own. Nothing here touches a Body's mind:
-- what it learns of an NPC is what the NPC does to it.
function Factions.Arm(npc)
	if npc.TW2Armed then return end
	npc.TW2Armed = true
	local skill = TW2.CV.NPCProficiency:GetInt()
	if skill >= 0 then npc:SetCurrentWeaponProficiency(skill) end
	local sight = TW2.CV.NPCSight:GetFloat()
	if sight > 0 and npc.SetMaxLookDistance then npc:SetMaxLookDistance(sight) end
end

hook.Add("EntityTakeDamage", "TW2Factions", function(ent, dmg)
	if not TW2.Bodies or not TW2.Bodies[ent] then return end
	local attacker = dmg:GetAttacker()
	if IsValid(attacker) and attacker:IsNPC() then dmg:ScaleDamage(TW2.CV.NPCDamage:GetFloat()) end
end)

local function NPCs()
	local out = {}
	for _, e in ipairs(ents.GetAll()) do
		if e:IsNPC() then out[#out + 1] = e end
	end
	return out
end

--- Reads body's side from the model it wears now and tells every NPC. Does nothing while the model is unchanged.
function Factions.Wear(body)
	local model = body:GetModel()
	if body.FactionModel == model then return end
	body.FactionModel, body.Faction = model, Factions.Of(model)
	for _, npc in ipairs(NPCs()) do Factions.Relate(npc, body) end
	if body.Faction then body.FactionTold = true end
end

-- A new NPC learns every Body's side once it has spawned (its class is set by then).
hook.Add("OnEntityCreated", "TW2Factions", function(ent)
	timer.Simple(0, function()
		if not (IsValid(ent) and ent:IsNPC()) then return end
		for body in pairs(TW2.Bodies or {}) do Factions.Relate(ent, body) end
	end)
end)

-- A model changed by anything (a tool, another addon) is noticed within a second. A reload of this file tells every
-- NPC again.
for body in pairs(TW2.Bodies or {}) do
	if IsValid(body) then body.FactionModel = nil end
end
timer.Create("TW2Factions", 1, 0, function()
	for body in pairs(TW2.Bodies or {}) do
		if IsValid(body) then Factions.Wear(body) end
	end
end)
