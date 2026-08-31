# BLACKOUT

**The city went dark. You didn't.**

A multiplayer survival-extraction game for Roblox. 30–40 players share a city
that loses power every night. During the day you loot, trade, take jobs and
build up a hideout. When the sirens go off you decide whether to walk back to
the safe zone or stay out for the better loot — and something out there hunts
by light and by sound.

You don't keep what you find. You have to **extract** it.

---

## What this repository is

A complete, runnable Roblox game written entirely in Luau and built with
[Rojo](https://rojo.space). There are no `.rbxm` assets and no pre-modelled
map: **the entire city is generated from source at server start**, so the whole
game is diffable, reviewable and tunable from text.

```
70 Luau modules   ·   20 server services   ·   13 client controllers
5 districts       ·   procedural city      ·   no binary assets
```

## Running it

```bash
# 1. install the toolchain (rokit.toml pins the versions)
rokit install

# 2. build a place file
rojo build default.project.json --output BLACKOUT.rbxl

# 3. open BLACKOUT.rbxl in Roblox Studio and press Play
#    (or: rojo serve, then connect from the Rojo Studio plugin)
```

Check every source file compiles, and run the logic tests, without opening
Studio:

```bash
./tools/check.sh       # compiles all 70 sources (fetches the Luau CLI on first run)
./tools/smoketest.sh   # loads the config layer under a Roblox stub, 109 assertions
```

The smoke test is the useful one: it runs `Config/init.luau`'s cross-reference
validation over every loot table, enemy, mission and district, then exercises
the inventory maths, the economy, the progression curves and the save
migrations. Both run in CI on every push.

The game is playable immediately with no configuration. Enable **Studio API
access** if you want progress to persist (without it, `DataService` falls back
to in-memory saves and says so in the output). See
[docs/GETTING_STARTED.md](docs/GETTING_STARTED.md) for publishing, product ids
and audio.

## The loop

| Phase | Length | What changes |
|---|---|---|
| **DAY** | 15 min | Grid up. Vendors open. Safe zone active. Loot, trade, take jobs, upgrade. |
| **DUSK** | 60 s | Sirens. `POWER FAILURE IN 60 SECONDS`. Go back, or don't. |
| **NIGHT** | 8 min | Downtown, Industrial and Military lose power. NPC budgets rise. The Stalker wakes. |
| **DAWN** | 45 s | Power restored. Containers restock. Territory pays out. |
| **BLACKOUT** | 20 min | Every third night. No safe zone, no respawns, no shops. The Black Box spawns. |

## The city

| District | Danger | Why you go |
|---|---|---|
| Rosewood Suburbs | ★ | Safe zone, market, hideout row. Houses and shops. Where you start. |
| Kestrel Industrial | ★★★ | Crafting materials, repair kits, fuel. Militia charge for passage. |
| The Core (Downtown) | ★★★★ | The best loot in the city, forty floors up. Corporate security. |
| Checkpoint Delta | ★★★★★ | Military weapons and NVGs. Walled, keycard-only, shoots on sight. |
| The Undercity | ★★★★ | Sewers and dead subway lines. The way under everything, and the mystery. |

## The systems

- **Extraction** — bags are secured at a pad or your own hideout. Time scales
  with what you're carrying; above $75,000 the whole server is told where you
  are standing. One bullet cancels it.
- **Presence** — light and noise are a single number the city navigates by.
  Flashlights, sprinting, gunshots and engines raise it; standing still in the
  dark lowers it. NPCs and the Stalker both read it, so the counterplay is one
  rule, learned once.
- **Death** — you drop 60% of your bag and half your loose cash where you fell,
  as a lootable duffel. Your stash, bank, hideout, level and equipped weapon
  are never at risk.
- **The Stalker** — one entity per server, active at night. It watches, then
  stalks, then commits. Most of what it does is footsteps you can't place and a
  flashlight that flickers. It can be driven off. It cannot be killed.
- **Crews** — up to six players, persistent across servers, sharing a bank and
  a banner. Territory is claimed per server and pays out at dawn, which is what
  makes another crew come for it.
- **Hideouts** — ten tiers from a mattress in a squat to an underground
  compound with its own tunnel. Instanced interiors, doors in the world.
- **Vehicles** — eight chassis built from constraints at runtime. Abandoned
  cars start broken and dry. Fuel is the whole argument.
- **The investigation** — clues found in loot feed a cross-server counter.
  Chapters unlock permanently, for everyone, and open parts of the map.
- **The Black Box** — one per Total Blackout, 18 kg, and everyone is told who
  has it and roughly where. Extracting it is the biggest payday in the game.

## Monetisation

Cosmetics, and nothing else. `Config/Products.luau` requires every purchasable
entry to declare `affectsGameplay = false` and **throws at load time** if one
doesn't, so the game refuses to boot rather than ship a pay-to-win product.

## Layout

```
blackout/
├── default.project.json     Rojo tree
├── tools/check.sh           compile every source file
├── docs/                    design, architecture, balance, setup, roadmap
└── src/
    ├── shared/              ReplicatedStorage.Blackout
    │   ├── Config/          all balance data (13 modules, validated at load)
    │   ├── Lib/             Net, Signal, Trove, Rng, Format, RateLimiter, Log
    │   └── Data/            save schema + migrations, pure inventory logic
    ├── server/              ServerScriptService.BlackoutServer
    │   ├── Services/        20 services, ordered by Priority
    │   └── World/           city generator, building kit, props, rigs, vehicles
    └── client/              StarterPlayerScripts.BlackoutClient
        ├── Controllers/     13 controllers
        └── UI/              theme + widget layer
```

## Documentation

- [docs/DESIGN.md](docs/DESIGN.md) — the game design, and the reasoning behind each system
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — how the code is organised and why
- [docs/GETTING_STARTED.md](docs/GETTING_STARTED.md) — setup, publishing, asset ids
- [docs/BALANCE.md](docs/BALANCE.md) — every number worth tuning, and what it does
- [docs/ROADMAP.md](docs/ROADMAP.md) — what is deliberately not built yet
