# Configuration

All settings are console variables or commands, entered in the server console.

| Command | Effect |
| --- | --- |
| `tw2_body_debug 1` | Over each Body near you: output, health, condition words (stagnant; SEEN nn% when it expects to be looked at), Boredom bar. `tw2_body_debug 2` also prints every verdict and every step to the server console: the mind's five weights, urgency, the body's choice and the three options that served best. |
| `tw2_mind_history N` | Observations each Body keeps of every other being (default 20). |
| `tw2_mind_adjust S` | Fewest seconds between two changes of what a Body believes about another (default 2). |
| `tw2_think_min S` | Fewest seconds between two steps of thought (default 0.5; a slow reaction makes it longer). |
| `tw2_step_memory N` | How many of its own past steps, and why it took them, a Body remembers (default 10). |
| `tw2_mind_s S` | Seconds between two thoughts of the mind (its priorities and its map of the ways out); the body acts on the last thought in between, and a wound wakes the mind at once (default 2). |
| `tw2_faction SIDE` | The side a new Body wears the model of: `citizen`, `rebel` or `combine` (default empty: a side at random). The model sets how base NPCs treat it (see [Factions](design.md#factions)). |
| `tw2_heal R` | Hp a second a Body heals on its own (default 0: only health kits heal). |
| `tw2_npc_damage X` | Damage NPCs deal to a Body, as a multiple of the game's own (default 8: an HL2 NPC round, about 3, becomes about 24; 1 is the game's own). |
| `tw2_npc_proficiency N` | Weapon proficiency given to an NPC when it is first told to hate a Body (0 poor to 4 perfect; default 4; -1 is the game's own). |
| `tw2_npc_sight U` | How far an NPC that hates a Body looks, in units (default 6000; 0 is the game's own). |
| `tw2_player_hostile 0/1` | Whether players are hostile to Bodies (default 1; NPCs are hostile by their own relationships). |
| `tw2_events N` | How many past events of each kind (wounds, watchers, sounds, danger) a Body decides with; a quiet step counts as one (default 3). |
| `tw2_judge_reveal` | Prints what the Judge counts and its weights (admin). |
