# Development tools

Nothing in this folder ships with the addon.

## Unit tests

`test_core.lua` checks the pure Lua modules (`sv_core.lua` and `sv_others.lua`) without the game. Run it from the
repository root:

```sh
luajit dev/test_core.lua
```

## In-engine experiments

These scripts run on a dedicated test server and write their results to `garrysmod/data/`. To use one, copy it into the
server's `lua/autorun/server/` folder.

| Script | What it measures |
| --- | --- |
| `antfarm.lua` | A group of Bodies left alone, then hunted, then left alone again: wounds, deaths, visibility, movement and distances. Writes `tw2_antfarm.txt`. |
| `probe_contact.lua` | Runs beside `antfarm.lua`: how calm Bodies live, and how well hidden they are when the hunt begins. |
| `probe_deathchain.lua` | Runs beside `antfarm.lua`: the last 10 seconds before each death, comparing real cover with what the Body believed. |
| `probe_bodies.lua` | An older hunt with a hidden turret and a Combine soldier. It predates the current needs queue. |

By default `antfarm.lua` hunts with a patrolling bot player. If `data/tw2_farm_mode.txt` contains `npc`, three armed
Combine NPCs hunt instead, and the Bodies alternate between rebel and Combine models.
