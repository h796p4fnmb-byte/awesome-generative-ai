# Roadmap

An honest account of what is built, what is partial, and what is deliberately
not there yet.

## Built and working

| System | Notes |
|---|---|
| Day / dusk / night / dawn / blackout clock | Drives every other system via one signal |
| Procedural city, 5 districts | Buildings with interiors, roads, props, underground tunnels, the facility |
| Loot | Lazy-rolled shared containers, rarity ceilings per district, dawn restock, blackout caches |
| Extraction | Value-scaled timing, server-wide alerts, cancel on damage, hideout exits |
| Combat | Server-authoritative raycasts, armour, falloff, headshots, durability |
| Death, drops and duffels | 60% bag / 50% cash, lootable bag with a timer |
| Downed and revive | Only when a crewmate is on the server; trauma kit revives |
| Presence | One detection number shared by NPCs and the Stalker |
| NPC factions | Budgeted per district per phase, sight/hearing, loot drops, reputation |
| The Stalker | Four-mode behaviour, cues, retreat, never killable |
| Vehicles | 8 constraint chassis built in code, fuel, hotwiring, repair, lootable boots |
| Hideouts | 10 tiers, instanced interiors rebuilt on upgrade, stash, doors in the world |
| Crews | Cross-server persistence, roster, bank, territory claims, dawn payouts |
| Missions | Daily roll plus story, progress driven by existing signals, auto turn-in |
| Vendors | Four factions, reputation-gated stock, day-only, sell margin |
| Reputation | Per faction, with rivalry ripple and daily decay |
| Global investigation | Cross-server clue counter, 6 chapters, MessagingService broadcast, unlocks the blast door |
| The Black Box | Spawn, holder tracking, server-wide broadcasts, extraction payout |
| Progression | 6 tracks, 22 perks, spendable points, XP curve to level 60 |
| Monetisation | Cosmetic catalogue, receipts, entitlements, no-pay-to-win assertion |
| Anti-cheat | Rate limits, speed and teleport sanity, decaying flags |
| Client | 13 controllers: HUD, notifications, prompts, inventory, map, menus, combat, atmosphere, audio, vehicles, death |

## Partial — the data exists, the system doesn't

**Crafting.** Hideout tiers declare a `craftTier` and the `Fabricator` perk
reduces "craft cost", but there are no recipes and no bench UI. The intended
shape: recipes in `Config/Crafting.luau` keyed by tier, consuming the materials
already in the loot tables (scrap, wire, circuit boards, optics, facility
alloy), with the bench prompt already generated in every tier-2+ hideout.

**Cosmetics are not worn.** They are catalogued, purchasable, owned and
equipped in the profile, and the store UI works — but nothing applies them to a
character, weapon, vehicle or extraction. Wiring `cosmeticsEquipped` into
character appearance and the extraction effect is the next step, and is why
`extractionFx` exists as a slot.

**Hideout decoration.** `HideoutState.decorations` is persisted and the decor
cosmetics exist; there is no placement mode. The route is reserved.

**Insurance.** `Death.InsuranceRefundRatio` and the `Insured` perk are defined;
nothing charges for or pays out insurance yet.

**Leaderboards.** Profile stats are all tracked (`extractions`,
`bestExtraction`, `blackBoxes`, `distanceDriven`…) but nothing surfaces them.

## Not started

- **Emotes and map pings** — routes reserved in `Remotes.luau`, no handlers
- **Season pass tracks** — the product exists; the tier ladder does not
- **Crew banners rendered on territory** — banner data is persisted, not drawn
- **NPC recruitment** — hiring NPCs to guard a hideout or a crew warehouse
- **Player-to-player trading** — currently done by dropping bags, which is
  arguably better, but a proper trade window would cut scamming
- **Escape the city** — `Economy.EscapeTheCityCost` ($5,000,000) is the
  intended win condition; there is no ending sequence yet
- **Audio** — every id is `0`; see [GETTING_STARTED.md](GETTING_STARTED.md)
- **Animations** — NPCs use R6 rigs built in code with no animation tracks

## Known limitations

- **No custom character models.** NPCs and the Stalker are procedural R6 rigs.
  They move and fight correctly but do not animate.
- **Vehicle handling is functional, not polished.** The constraint chassis
  drives; it has not been tuned per-chassis for feel.
- **Building interiors are simplified.** Four floors plus a roof on tall
  towers, with a ramp rather than modelled stairs — a deliberate trade so a
  city this size fits in the part budget.
- **The map does not show players.** That is a design choice, not an omission.
- **Territory is per server**, by design; only crew membership is global.

## If you only do three more things

1. **Wire cosmetics to characters and extraction effects.** The monetisation
   model is built and honest, but nobody can see what they bought.
2. **Add crafting.** Every material in the loot tables currently sells and
   nothing else, which wastes the Industrial district's identity.
3. **Build the escape ending.** The whole economy points at $5,000,000 and
   currently arrives nowhere.
