TW2 = TW2 or {}
TW2.CV = TW2.CV or {}
TW2.CV.Debug = CreateConVar("tw2_body_debug", "0", { FCVAR_ARCHIVE, FCVAR_REPLICATED },
	"Bodies: 1 draws each Body's doing and sliders over its head; 2 also prints every verdict to the server console", 0, 2)
TW2.CV.MindHistory = CreateConVar("tw2_mind_history", "20", FCVAR_ARCHIVE,
	"Bodies: how many observations of each other being they keep to read its motives", 1, 200)
TW2.CV.MindAdjust = CreateConVar("tw2_mind_adjust", "2", FCVAR_ARCHIVE,
	"Bodies: the fewest seconds between two changes of what they believe about another being", 0, 60)
TW2.CV.ThinkMin = CreateConVar("tw2_think_min", "0.5", FCVAR_ARCHIVE,
	"Bodies: the fewest seconds between two steps of thought (a slow reaction makes it longer)", 0.1, 10)
TW2.CV.StepMemory = CreateConVar("tw2_step_memory", "10", FCVAR_ARCHIVE,
	"Bodies: how many of their own past steps, and why they took them, they remember", 1, 100)
TW2.CV.MindS = CreateConVar("tw2_mind_s", "2", FCVAR_ARCHIVE,
	"Bodies: seconds between two thoughts of the mind (its priorities and its map of the ways out); the body acts on the last thought in between, and a wound wakes the mind at once", 0.1, 60)
TW2.CV.Faction = CreateConVar("tw2_faction", "", FCVAR_ARCHIVE,
	"Bodies: the side a new Body wears the model of (citizen, rebel or combine; empty: a side at random). Its model sets how the base game's NPCs treat it (lua/tw2/sv_factions.lua)")
TW2.CV.Heal = CreateConVar("tw2_heal", "0", FCVAR_ARCHIVE,
	"Bodies: hp a second they heal on their own (0: only health kits heal them; 0.2 was the first default)", 0, 100)
TW2.CV.NPCDamage = CreateConVar("tw2_npc_damage", "8", FCVAR_ARCHIVE,
	"Bodies: damage NPCs deal to them, as a multiple of the game's own (1: the game's own)", 0, 100)
TW2.CV.NPCProficiency = CreateConVar("tw2_npc_proficiency", "4", FCVAR_ARCHIVE,
	"Bodies: weapon proficiency given to NPCs that hate a Body (0 poor .. 4 perfect; -1: the game's own)", -1, 4)
TW2.CV.NPCSight = CreateConVar("tw2_npc_sight", "6000", FCVAR_ARCHIVE,
	"Bodies: how far NPCs that hate a Body look, in units (0: the game's own)", 0, 32768)
TW2.CV.PlayerHostile = CreateConVar("tw2_player_hostile", "1", FCVAR_ARCHIVE,
	"Bodies: whether players are hostile to them (players have no relationships; NPCs are hostile by their own, sv_factions.lua)", 0, 1)
TW2.CV.Events = CreateConVar("tw2_events", "3", FCVAR_ARCHIVE,
	"Bodies: how many past events of each kind (wounds, watchers, sounds, danger) they decide with; a quiet step counts as one", 1, 50)
