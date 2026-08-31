# Getting started

## 1. Toolchain

Install [Rokit](https://github.com/rojo-rbx/rokit), then from `blackout/`:

```bash
rokit install
```

That pins Rojo 7.4.4, StyLua, Selene and luau-lsp (see `rokit.toml`). If you'd
rather not use Rokit, install Rojo 7.4+ any way you like — nothing else is
required to build.

## 2. Build and play

```bash
rojo build default.project.json --output BLACKOUT.rbxl
```

Open `BLACKOUT.rbxl` in Studio and press Play. The city generates in about a
second and you spawn in the Rosewood market.

For live-syncing while you work:

```bash
rojo serve
```

then connect from the Rojo plugin in Studio.

## 3. Persistence

Without DataStore access the game runs fine but nothing saves. `DataService`
detects this at boot and prints:

```
[S][DataService] DataStores unavailable — running with in-memory saves.
```

To persist in Studio: **Game Settings → Security → Enable Studio Access to API
Services**. In a published place it works with no configuration.

## 4. First things to try

| Do this | To see |
|---|---|
| Search a few houses, then walk to Rosewood Overpass and hold E | the extraction loop |
| Wait for the sirens, then stay outside | night, and the presence meter climbing |
| Turn your flashlight on and sprint around at night | the Stalker finding you |
| Press `M` | the drawn map, and districts going dark |
| Press `J` | the jobs board |
| Press `Tab` next to an open container | the bag ⇄ container screen |
| Sit in an abandoned car | hotwiring, repair kits and fuel |

To reach a Total Blackout without waiting three in-game days, set
`Debug.FastCycle = true` in `src/shared/Config/Game.luau` — it runs the clock
at 20× so the whole cycle takes about a minute.

## 5. Configuration you will want to do before publishing

### Products (Robux)

`src/shared/Config/Products.luau` ships every product with `assetId = 0`.
Create the passes and developer products on the Creator Dashboard and paste the
ids in. `MonetizationService` logs a warning at boot listing everything still
unconfigured:

```
[S][MonetizationService] 7 product(s) have no assetId yet and cannot be purchased: ...
```

Purchases of unconfigured products are refused cleanly rather than erroring.

**A product with `affectsGameplay = true` will crash the server at load, by
design.** If you need to sell something that changes gameplay, that is a design
conversation, not a config change.

### Audio

`src/client/Controllers/AudioController.luau` has two tables — `SOUNDS` and
`AMBIENCE` — with every id set to `0`. Upload your audio, paste the ids in.
Anything left at `0` is skipped silently, so the game is fully playable with no
audio at all.

The cues that matter most, in order: `siren`, `blackout`, `gunshot_distant`,
`footsteps`, `breath`, `stalker_scream`.

### World seed

Servers generate a random layout. To pin one (for a private server, a video, or
a bug repro) set the `WorldSeed` attribute on `Workspace` before the server
starts; `WorldService` reads it and writes the seed back as an attribute either
way, so you can always recover the layout you just played.

## 6. Checks

```bash
./tools/check.sh          # compiles every .luau file; no Studio needed
./tools/smoketest.sh      # 109 assertions over the config and pure logic
stylua src/               # format
selene src/               # lint
```

`smoketest.sh` generates a Luau bundle from `src/shared` with the handful of
Roblox globals stubbed (`tools/smoketest.py`) and runs
`tools/smoketest_cases.luau` against it. Add assertions there when you add a
system with logic worth pinning down — config cross-references, economy maths
and save migrations are all cheap to test and expensive to get wrong.

`.github/workflows/blackout-ci.yml` runs the compile check and a full Rojo
build on every push, and uploads the built place as an artifact.

## 7. Tuning

Almost everything you'd want to change during a balance pass is in
`src/shared/Config/Game.luau`. See [BALANCE.md](BALANCE.md) for what each
number does and which way to move it.

Config is deep-frozen at load, so if you find yourself wanting to mutate it at
runtime, that's a signal the value belongs in service state instead.

## 8. Scaling to 30–40 players

The defaults target 36. If you change `Server.TargetPlayers`, the things that
scale with it are:

- **NPC budgets** — `Districts.npcBudget`, capped globally at 70 agents
- **Vehicles** — `Vehicle.MaxActivePerServer` (24), the main physics cost
- **The Black Box** — `Server.MinPlayersForBlackBox` (12); below that it does
  not spawn, because a Black Box on an empty server is not an event
- **Hideout plots** — the generator builds `TargetPlayers + 4` doors

Streaming is on with a 1024-stud radius, which is what makes a city this size
viable on lower-end devices.
