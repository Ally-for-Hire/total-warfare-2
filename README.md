# Total Warfare 2

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Lua](https://img.shields.io/badge/Lua-LuaJIT-2C2D72?logo=lua&logoColor=white)
![Garry's Mod](https://img.shields.io/badge/Garry's%20Mod-addon-1194F0)

**Autonomous characters for Garry's Mod that learn how to stay alive, with no scripted behaviours.**

Most game AI is a list of rules: *if shot, take cover*. The characters here, called **Bodies**, have no such rules. Each
one has senses, needs and 15 basic actions such as *run to*, *push* and *speak*. It estimates what every action is worth
to it at that moment, does the best one, and learns from the result. Fleeing, hiding and keeping company come out of
those values.

The project is written from scratch in Lua, and needs no other addon.

## Highlights

- **Decisions by value, not by rule.** Five needs (survive, socialize, explore, tinker, rest) compete for attention, and
  every option is scored against them. Turning costs time, and a rival option must beat the Body's own measured
  judging error, so it commits to a plan without being locked in.
- **Learning during play.** Each Body learns from its own experience what each action brings in each situation. A wound
  teaches it at once, and fear fades again while it stays unharmed.
- **Limited perception.** A Body knows only what it can see, hear or remember. It has a view cone, a head that turns
  within limits, and eyes that look where the least is known.
- **A model of other minds.** It infers what others want from the moves they make, and predicts the next one. When
  something hurts it in a way it cannot explain, it widens its belief of what that thing can see.
- **Pathfinding that avoids being seen.** A\* over the navigation mesh prices exposure to enemies, dangerous drops and
  places where Bodies have got stuck before. Recovery moves are picked by Thompson sampling on their measured cost.
- **Testable without the game.** The decision core is pure math with no engine calls, so its test suite runs in plain
  LuaJIT.

## How it works

```mermaid
flowchart LR
    World([Game world]) --> Senses[Senses and memory]
    Senses --> Mind[Mind<br/>weighs the needs]
    Mind -->|priorities| Body[Body<br/>scores every option]
    Senses --> Body
    Body -->|chosen action| Legs[Legs<br/>route and move]
    Legs --> World
    World --> Judge[Judge<br/>rates what changed]
    Judge -->|lesson| Mind
```

- The **Mind** thinks slowly, every two seconds by default, and decides what matters now. A wound wakes it at once.
- The **Body** acts on that thought in between, choosing the action that serves those priorities best.
- The **Judge** stands apart from both. It measures the net change each step made to the world and to other Bodies, and
  that rating is what the Mind learns from.

The full design is described in [docs/design.md](docs/design.md).

## Getting started

1. Clone the repository into your Garry's Mod addons folder:

   ```sh
   cd GarrysMod/garrysmod/addons
   git clone https://github.com/Ally-for-Hire/total-warfare-2.git
   ```

2. Restart Garry's Mod and load a map that has a navigation mesh. To build one, run `nav_generate` in the console with
   `sv_cheats 1`.
3. Open the spawn menu and choose **NPCs → Total Warfare 2 → Body**.

Spawn a small group and give them a minute to settle. Then set `tw2_body_debug 1` to see what each one is doing and how
bored it is. All settings are listed in [docs/configuration.md](docs/configuration.md).

## Project structure

| Path | Purpose |
| --- | --- |
| `lua/tw2/sv_core.lua` | Decision core: needs, scoring, learning and danger. Pure math, no engine calls |
| `lua/tw2/sv_judge.lua` | Senses, and the measurements each step is rated by |
| `lua/tw2/sv_act.lua` | Perception, the available actions and how they are carried out |
| `lua/tw2/sv_legs.lua` | Pathfinding, steering and recovery when stuck |
| `lua/tw2/sv_others.lua` | Inferring and predicting what other beings want. Pure Lua |
| `lua/tw2/sv_factions.lua` | How the game's own NPCs treat a Body, by the model it wears |
| `lua/entities/tw2_body.lua` | The Body entity |
| `dev/` | Test suite and headless in-engine experiments ([details](dev/README.md)) |

## Tests

With [LuaJIT](https://luajit.org/) installed, run this from the repository root:

```sh
luajit dev/test_core.lua
```

The suite covers the decision core. It includes simulated lives that check, for example, that a Body learns to heed a
warning, and that a shared sense of danger makes it learn faster.

## Status

This is an experimental project in active development. Bodies survive, explore and socialize, but do not use weapons yet.
Many weights are hand-picked starting points, and are marked as guesses in the code.

## License

Released under the [MIT License](LICENSE).
