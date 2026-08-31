# BLACKOUT — architecture

## Principles

1. **The server owns everything.** The client sends intent (a direction, a slot
   index, a button press) and draws what it is told. It never owns state.
2. **Balance data is separate from behaviour.** Every number lives in
   `shared/Config`, is validated at load, and is deep-frozen so a gameplay bug
   can crash but can never corrupt balance.
3. **Services don't require each other.** They register in a name registry and
   look each other up at `Start`, which keeps the dependency graph acyclic.
4. **The world is generated, not modelled.** No binary assets means the whole
   game is reviewable in a diff.

## Tree

Rojo maps three trees into the DataModel:

| Source | DataModel |
|---|---|
| `src/shared` | `ReplicatedStorage.Blackout` |
| `src/server` | `ServerScriptService.BlackoutServer` (a `Script`) |
| `src/client` | `StarterPlayerScripts.BlackoutClient` (a `LocalScript`) |

## Boot

Both entry points do the same thing: collect every module in their folder, sort
by `Priority`, call `Init()` on all of them, then `Start()` on all of them, then
drive anything with a `Step(dt)` from **one** connection.

`Init` may not call into another service. `Start` may. That single rule is what
makes the boot order safe.

```
 10  DataService          persistence must exist before anything reads it
 15  WorldService         the city must exist before anything is placed in it
 20  CycleService         the clock drives most other systems
 25  PlayerService        runtime state, characters, presence
 30  InventoryService     ─┐
 35  LootService           │
 40  ExtractionService     │ gameplay
 45  CombatService         │
 50  VehicleService        │
 55  HideoutService        │
 60  CrewService           │
 65  NPCService            │
 70  StalkerService        │
 75  MissionService        │
 80  ShopService           │
 85  ReputationService     │
 90  LoreService           │
 95  BlackBoxService      ─┘
100  MonetizationService
105  AntiCheatService     watches everything, so it starts last
```

A service that errors in `Init` or `Start` is logged and skipped; the server
still boots. A service that errors in `Step` is logged once per frame and the
rest keep running.

## Networking

One `RemoteEvent`, one `UnreliableRemoteEvent` and one `RemoteFunction` carry
every message, multiplexed on a route string from `Lib/Remotes.luau`.
`Lib/Net.luau` enforces, in one place:

- a **token-bucket budget per player per route** (default 15/s, burst 30);
  over-budget traffic is dropped before it reaches gameplay code and reported
  to `AntiCheatService`
- **pcall'd handlers**, so a malformed payload can't break the remote for
  everyone else
- **one handler per route** — a second registration warns loudly, which turns a
  duplicated route into a startup warning instead of a silent gameplay bug

Routes are constants, so a typo is a `nil` index at startup rather than a
message that goes nowhere. A test in the repo's CI-adjacent tooling
(`tools/check.sh` plus the checks in `Config/init.luau`) catches the rest.

**Interaction does not use a route.** Containers, vendors, doors, boots and
extraction pads all ride `ProximityPrompt.Triggered`, which the engine already
validates for proximity and line of sight, and every service re-checks distance
server-side on top of that.

`UnreliableRemoteEvent` is reserved for small, loss-tolerant payloads
(extraction ticks, stalker cues, ambient sound). Anything that could exceed
~900 bytes — the bag, the profile, a loot window — goes over the reliable
channel.

## Data

`DataService` is a session-locked profile store:

- the lock is taken **in the same `UpdateAsync` that reads the profile**, so two
  servers can never hold one profile
- a lock is stolen only after 90 seconds of staleness (the owning server
  crashed); a live lock kicks the joining player rather than forking their save
- writes refuse to overwrite a profile another server has since claimed
- autosave is jittered per player so 36 saves don't land in the same second
- `BindToClose` flushes everything with a 25-second budget
- with DataStores unavailable (Studio without API access) it falls back to
  in-memory saves and warns, so the game is still fully playable

`Data/Schema.luau` owns the shape and the **forward migrations**. Rules: add
fields, never rename in place; bump `CURRENT_VERSION` and write a step if a
field's meaning changes; never delete a migration.

### What is at risk and what isn't

| Lives in | Owner | Survives death |
|---|---|---|
| `bag` | `PlayerService` runtime state | no |
| `hideout.stash` | profile | yes |
| `bank` | profile | yes |
| `xp`, `perkRanks` | profile | yes |
| `loadout` | profile | yes |

`InventoryService` is the only thing that moves items between those, and it
refuses to move bag → stash anywhere except a hideout. `ExtractionService` is
the other route, and it is the whole game.

## Anti-cheat

The real defence is architectural: the client cannot grant itself an item,
decide it hit someone, or state its own balance. `AntiCheatService` covers only
what the server cannot make impossible:

- **speed and teleport sanity**, sampled once a second, exempting vehicles,
  spawn protection and legitimate hideout teleports
- **remote flooding**, reported by `Net`

Flags accumulate and decay at 0.35/s; a kick needs 14. One anomaly is a bad
connection, and kicking a legitimate player on 400 ms ping is worse than
tolerating a slightly fast one for ten seconds.

Shooting is the clearest example of the model: the client sends a **direction**
and nothing else. The server raycasts from the shooter's own head position and
checks fire rate, ammunition, range and armour itself. A client that lies can,
at worst, aim perfectly.

## The world

`World/CityGenerator.luau` builds everything at `Start` from a seed (random per
server, or pinned via a `WorldSeed` attribute for private servers) and returns
a **manifest** — a plain table of positions and ids. It owns no gameplay logic.

```
CityGenerator ─┬─ BuildingKit   shells, floors, ramps, windows, roofs
               ├─ Props         containers, lights, pads, vendors, doors, signs
               ├─ NpcKit        R6 rigs in code
               └─ VehicleKit    constraint chassis in code
```

Consumers read the manifest: `LootService` registers containers (contents are
rolled lazily on first open, so booting doesn't roll 900 loot tables),
`NPCService` spawns onto the spawn points, `VehicleService` uses the vehicle
nodes, `HideoutService` claims plots.

Two performance decisions worth knowing: tall Downtown towers only get
*interiors* for their lowest four floors and their roof, and district lights are
switched in slices across several frames rather than all in one.

## Client

13 controllers, same bootstrap contract. `State.luau` is the single replica of
everything the server has said; controllers read it and subscribe to its
signals rather than talking to each other.

| Controller | Owns |
|---|---|
| `HudController` | phase banner, district strip, vitals, bag readout, tracker |
| `NotificationController` | toasts, server-wide alerts, kill feed |
| `InteractController` | the custom ProximityPrompt UI |
| `MovementController` | sprint, crouch, flashlight |
| `CombatController` | fire/reload input, crosshair, hit marker, vignette |
| `AtmosphereController` | per-phase lighting, blackout look, Stalker cues |
| `AudioController` | sound cues and per-phase ambience |
| `ExtractionController` | the extraction panel |
| `InventoryController` | bag ⇄ container / stash |
| `MapController` | the drawn map |
| `MenuController` | jobs, crew, hideout, investigation, perks, store, trade |
| `VehicleController` | the dashboard |
| `DeathController` | the death and spectate screen |

`_G.BlackoutControllers` is the one deliberate exception to "controllers don't
talk to each other": it exists so the extraction panel can ask the audio
controller for a cue without either owning the other.

## Adding things

| To add | Edit |
|---|---|
| An item | `Config/Items.luau`, then a loot table entry |
| A weapon | `Config/Items.luau` + `Config/Weapons.luau` (validated to match) |
| An enemy | `Config/Enemies.luau` — district, phases, weight |
| A vehicle | `Config/Vehicles.luau` — it is built from the numbers |
| A district | `Config/Districts.luau` + a `LootTables.DistrictMix` entry |
| A hideout tier | `Config/Hideout.luau` — furniture placement is by feature name |
| A mission | `Config/Missions.luau` — progress is driven by existing signals |
| A clue | `Config/Clues.luau` — it rides existing loot tables |
| A service | drop a module in `server/Services` with a `Priority` |

`Config/init.luau` validates cross-references at load — unknown item ids in a
loot table, an enemy with a nonexistent faction, a mission rewarding an item
that doesn't exist — and **errors the server with a list** rather than failing
mid-raid.
