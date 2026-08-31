# Balance

Every number here lives in `src/shared/Config/`. This is what each one does and
which way to push it.

## The clock — `Game.Cycle`

| Value | Default | Effect of raising it |
|---|---|---|
| `DayDuration` | 900 s | More time to prepare; fewer night cycles per session |
| `DuskDuration` | 60 s | A longer, less panicked run back to the safe zone |
| `NightDuration` | 480 s | Night becomes the main phase rather than an event |
| `BlackoutEveryDays` | 3 | Rarer, so it stays special; lower it and it's routine |
| `BlackoutDuration` | 1200 s | Twenty minutes is already at the edge of tolerable |

If new players are bouncing, the first lever is `DayDuration` up and
`NightDuration` down. If the game feels sleepy, do the opposite.

## Carrying — `Game.Inventory`

| Value | Default | Notes |
|---|---|---|
| `BagSlots` | 24 | Slot pressure matters less than weight; raise carefully |
| `BaseCarryWeight` | 30 kg | The single most powerful number in the economy |
| `CarryWeightPerLevel` | 0.6 | +36 kg at level 60 — deliberately generous late |
| `OverweightSpeedPenalty` | 0.45 | Fraction of speed lost at full load |

Weight is what makes loot a decision. A gold bar is 12.4 kg and $42,000; the
Black Box is 18 kg. If players stop leaving things behind, lower
`BaseCarryWeight` before you touch item values.

## Presence — `Game.Presence`

The night's difficulty dial. Everything is per second except gunshots.

| Value | Default |
|---|---|
| `Flashlight` | 26 |
| `Sprint` | 13 |
| `Gunshot` / `SuppressedGunshot` | 65 / 18 |
| `VehicleEngine` | 45 |
| `ExtractionBeacon` | 90 |
| `DecayPerSecond` | −9 |
| `NightMultiplier` | 1.35 |

Raise `DecayPerSecond` to make stealth more forgiving. Raise `Flashlight` to
make light a harder choice. `Stalker.MinPresenceToHunt` (35) is the threshold
below which the Stalker ignores you entirely — it is the difficulty knob that
players can actually feel.

## Extraction — `Game.Extraction`

| Value | Default | Notes |
|---|---|---|
| `BaseTime` | 8 s | The floor for a nearly empty bag |
| `SecondsPerTenThousand` | 0.35 | $250k ≈ 17 s |
| `MaxTime` | 45 s | The cap that stops a Black Box run being unwinnable |
| `AlertValueThreshold` | $75,000 | **The drama dial.** Lower = more ambushes |
| `CooldownAfterUse` | 90 s | Per player per pad; forces route variety |

`AlertValueThreshold` is the number to move if the server feels quiet. Lowering
it to $40,000 roughly doubles how often players are told where to go and fight.

## Death — `Game.Death`

| Value | Default | Notes |
|---|---|---|
| `BagDropRatio` | 0.6 | Raise for harsher; 1.0 makes deaths feel unrecoverable |
| `CashDropRatio` | 0.5 | |
| `DuffelLifetime` | 300 s | How long a body is worth returning to |
| `KeepEquippedWeapon` | true | Turning this off changes the game's whole tone |

## Combat — `Game.Combat`

Short time-to-kill is intentional. An AR-15 does 29 a shot at 620 rpm — roughly
1.2 seconds to kill an unarmoured player. Plate carriers cut 42% and cost 8 kg.

`HeadshotMultiplier` 2.2 · `LimbMultiplier` 0.8 · `HitValidationSlack` 12 studs.

## Economy anchors

| Anchor | Value |
|---|---|
| Starting cash | $250 |
| Vendor margin | 55% of item value |
| Prototype Chip | $250,000 |
| Black Box extraction | $1,500,000 |
| Hideout tier 2 | $25,000 |
| Hideout tier 10 | $3,000,000 |
| Escape the city | $5,000,000 |
| Territory, per district per dawn | $18,000 |

The full ladder is designed so tier 2 lands within a session or two, tier 5 is
a week of play, and tier 10 is a genuine long-term goal.

## Loot

`LootTables.RarityCeiling` is the guard rail: a Suburbs container physically
cannot produce a Prototype Chip regardless of the roll. District `lootQuality`
(0.7 → 2.3) scales how often an over-ceiling roll survives.

`Districts.nightMultiplier` (1.15 → 1.6) is what pays players for staying out
past the siren; a Total Blackout multiplies it by a further 1.5.

## NPCs

`Districts.npcBudget` is per district per phase, and the global cap is 70
agents (`NPCService.MAX_AGENTS`). Agents spawn at most four at a time, every
six seconds, and never within 140 studs of a player.

If server performance suffers, lower the blackout budgets first — that's the
peak, at 118 across the city.

## Progression — `Config/Progression.luau`

XP per level is `180L + 26L²`, so level 2 costs 206 and level 60 costs 104,400.
Perk points are 1 per level plus 2 every 5th level: 71 by level 60, against 82
points of perks available. **You cannot buy everything**, which is the point.

No perk grants raw damage. The strongest are `Light Feet` (−48% presence at
rank 4) and `Pack Mule` (+15 kg), both of which change how you play rather than
how hard you hit.
