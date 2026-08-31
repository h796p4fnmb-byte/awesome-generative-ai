# BLACKOUT — design

> The important part isn't the graphics. It's the stories players create
> themselves. You want players leaving the game saying: *"bro, listen to what
> just happened."*

Everything below is in service of that sentence. A system earns its place in
BLACKOUT if it produces a story a player wants to retell, and gets cut if it
doesn't.

---

## 1. The core tension

Every session is one question asked over and over at rising stakes:

**Is what I'm carrying worth what I'd have to survive to keep it?**

That question needs three things to be true, and the whole game is built to
keep them true:

1. **Loot must be losable.** If you keep everything you find, there is no
   decision. Hence extraction.
2. **The player must be able to see the danger coming.** If death is random,
   the answer is always "run". Hence the phase clock, the sirens, and the
   presence meter.
3. **Other players must be the most interesting threat.** NPCs are texture. The
   thing that makes a story is a person choosing to rob you, or choosing not to.

## 2. The loop

```
     ┌──────────── DAY 15:00 ─────────────┐
     │  loot · trade · jobs · upgrade      │
     └──────────────┬─────────────────────┘
                    │  sirens
          ┌─── DUSK 1:00 ────┐
          │  go back, or don't
          └─────┬────────────┘
                │
      ┌──── NIGHT 8:00 ─────┐        every 3rd night instead:
      │  no grid in 3 of 5  │        ┌── BLACKOUT 20:00 ────────┐
      │  districts          │        │ no safe zone             │
      │  the Stalker hunts  │        │ no respawns              │
      └──────┬──────────────┘        │ THE BLACK BOX spawns     │
             │                       └──────────┬───────────────┘
       ┌── DAWN 0:45 ──┐                        │
       │ power back    │◀───────────────────────┘
       │ loot restocks │
       │ crews paid    │
       └───────────────┘
```

Fifteen minutes is deliberate. It's long enough to plan a run across two
districts and short enough that a player who joins at dusk only waits eight
minutes for a fresh day.

## 3. Extraction

The feature the game is built around.

- **Time scales with value.** `8s + 0.35s per $10,000`, capped at 45s. A bag
  worth $250,000 takes about 17 seconds of standing still on a lit pad.
- **It's loud.** Extracting generates more presence than a flashlight — 90/sec
  — which is what brings NPC patrols and the Stalker to the pad.
- **It's public.** Above $75,000 the whole server gets a banner naming the
  district and the exit. That is not a punishment; it is the content. Thirty
  players now know where the money is.
- **One bullet cancels it.** No damage soak, no partial credit.
- **Your own hideout is always an exit**, at half the time. That is the reward
  for having built one, and the reason the hideout tier ladder matters.

Success moves the bag into the stash — the only genuinely safe storage in the
game — and the loose cash into the bank.

## 4. Death

The design has to make dying survivable as a habit and painful as an event.

| Lost | Kept |
|---|---|
| 60% of the items in your bag | Everything in your stash |
| 50% of un-banked cash | Everything in the bank |
| The run | Hideout and every tier you bought |
| | Character level, XP and perks |
| | Your equipped weapon |

The dropped items become a duffel bag at your feet with a five minute timer,
lootable by anyone. That is what converts a kill into a story: the killer has
to decide whether to stay and loot in the open, and you have to decide whether
to come back for it.

## 5. Presence: one rule for the whole night

Every threat in the game navigates by the same number.

| Action | Presence per second |
|---|---|
| Flashlight on | 26 |
| Sprinting | 13 |
| Walking | 3 |
| Crouching | 0.5 |
| Firing (unsuppressed) | 65 per shot |
| Firing (suppressed) | 18 per shot |
| Vehicle engine | 45 |
| Forcing a lock | 40 |
| **Extracting** | **90** |
| Decay | −9 |

At night everything is multiplied by 1.35 — sound carries with the grid down.

This is why the game teaches itself. A player who dies to the Stalker with
their flashlight on and their sprint held learns one lesson that also applies
to Delta patrols, to Vance Security, and to being seen by another crew.

## 6. The city

Five districts, each with a different reason to be there and a different reason
to leave.

**Rosewood Suburbs** — the safe zone, the market, and the hideout row. Loot is
poor and mostly consumable. This is where a new player learns the loop without
being farmed by a level 40.

**Kestrel Industrial** — scrap, wire, circuit boards, repair kits, jerry cans.
Everything you need to keep a vehicle alive. The Kestrel Militia charge for
passage, which makes reputation a real decision here first.

**The Core** — high-rise offices. The best per-container value in the game and
the only reliable source of Prototype Chips outside the facility. Vance
Security patrols by day; at night the drones die with the grid and the towers
go completely black.

**Checkpoint Delta** — walled, keycard-gated, hostile by default. Military
weapons, plate carriers and night vision. You need a keycard from somewhere
else in the city to get in, which makes it a destination rather than a route.

**The Undercity** — tunnels linking every district, reachable by four ramped
access shafts. Always dark, so night changes nothing down here. It is the safe
way to move something valuable across the map and the dangerous way to find out
what happened.

## 7. The thing in the dark

The Stalker is not a boss. It is a mood with a hitbox.

It runs through four modes, and **most players only ever see the first two**:

- **Watching** — it exists, somewhere near the loudest player, unseen.
- **Stalking** — it holds at 90 studs, circling, and sends cues: footsteps you
  can't place, breathing, a scrape. If your flashlight is on it flickers.
  Nothing has happened. Nothing is going to happen. That is the point.
- **Committed** — presence stayed high and you're inside 45 studs. It screams,
  the fog closes, and it moves at 26 studs/sec.
- **Retreating** — hurt below 15%, it leaves for four minutes.

It cannot be killed, ever. Driving it off is worth 1,200 XP and a story.

## 8. The Black Box

The server-wide event, and the clearest example of design-for-retelling.

Ninety seconds into a Total Blackout, if there are at least 12 players, one
Black Box spawns — in the facility if the global investigation has reached
chapter 4, otherwise deep in Downtown or the Undercity. Every player is told.

- It weighs **18 kg**. Carrying it means dropping most of your bag.
- Whoever picks it up is **named to the entire server**, with their district.
- Their position is re-broadcast every 20 seconds.
- If they die it drops where they fell, and everyone is told that too.
- Extracting it pays **$1,500,000** and unlocks a weapon skin nobody else on
  the server got that night.

Thirty players, one object, twenty minutes, no safe zone. The game does not
need to script the firefight.

## 9. Crews

Six players, persistent across servers, sharing a bank and a banner.

Territory is the part that generates conflict: a crew claims a district by
holding it for 45 seconds with nobody from a rival crew present, and every
claim is announced server-wide the moment it starts. Held districts pay
$18,000 at dawn, split between online members. The Suburbs cannot be claimed —
the market stays neutral.

## 10. Hideouts

Ten tiers, from a mattress to an underground compound. The interior is
instanced (nobody can grief yours) but the *door* is in the world, on a row in
the safe zone, where everyone can see who goes in and out.

| Tier | Cost | What it unlocks |
|---|---|---|
| 1 Squat | — | 40 stash slots, a bed |
| 2 Workshop | $25,000 | Crafting tier 1, 60 slots |
| 3 Watched | $70,000 | Cameras, one garage bay |
| 4 Armoury | $150,000 | Weapon racks, crafting tier 2 |
| 5 Sublevel | $300,000 | Hidden vault — survives a raid |
| 6 Powered | $520,000 | Your own generator: light during a blackout |
| 7 Motor Pool | $800,000 | Four bays, half-price repairs |
| 8 Listening Post | $1,200,000 | See extraction alerts and Black Box spawns first |
| 9 Field Hospital | $1,800,000 | Full heal on arrival, crew respawn |
| 10 The Compound | $3,000,000 | Private tunnel: extract straight from the Undercity |

The ladder is a record of every run that came home.

## 11. Vehicles

Eight chassis, built from Roblox constraints at runtime. Abandoned cars spawn
**broken and dry** — a working vehicle is something you made, not something you
found.

Fuel is the entire design. Every tank is finite, jerry cans weigh 16 kg, and a
muscle car burns 1.6× the base rate. Eventually every player has the intended
thought: *do I burn my last twenty litres getting out tonight, or save it for
tomorrow?*

Boots are lootable by anyone, so a parked car full of loot is an invitation.

## 12. Progression

Six parallel tracks, deliberately not one line:

- **Character** — stamina, carry weight, quietness, health, healing speed
- **Equipment** — loot rolls, lockpicking, durability, battery life
- **Hideout** — stash slots, crafting cost, security rating
- **Reputation** — vendor prices, mission rewards, faction detection
- **Crew** — crewmate XP, extraction speed, territory income
- **Wealth** — extraction speed, insurance, fuel burn, alert threshold

**Character level never grants combat power.** A level 40 player and a level 3
player have the same health and do the same damage with the same gun. Level
gates *access* — mission tiers and perk points — and nothing else, because a
level-40 one-shotting a new player would destroy the extraction fantasy the
game is built on.

## 13. The secret

Nobody knows why the blackout happened. Clues found in loot advance a
**cross-server** counter; when enough players worldwide have found enough, the
next chapter unlocks permanently for everyone and the map changes.

1. **Grid Down** — fourteen substations faulted in the same second.
2. **The Contractor** — they were all serviced by a company that existed for
   eleven days.
3. **Sublevel 3** — the plans show two basement levels. The lift has three
   buttons.
4. **Containment** — every door down there is specified to *fail open* on power
   loss. Somebody wrote that on purpose.
5. **Subject Zero** — 41 staff, 40 evacuated, one listed as "remains on site,
   indefinite".
6. **It Is Still Recording** — the Black Box is not a flight recorder.

Chapter 4 is what unbolts the blast door under the city. Chapter 6 is the
ending: escape the city with the Black Box.

## 14. Monetisation

Cosmetics and convenience. Never power.

Sold: outfits, weapon skins, vehicle skins, **extraction effects** (the flex
everyone else on the server sees), emotes, crew banners, hideout decorations, a
season pass, and BLACKOUT+ (private servers, monthly drops, +25% XP).

Not sold, and structurally prevented: damage, loot quality, carry weight,
extraction speed, stash slots. `Config/Products.luau` asserts
`affectsGameplay == false` on every purchasable entry at load time and errors
the server if one is added, so this is enforced by the code and not by memory.

The XP boost is a deliberate line: it changes pacing, never a fight.

## 15. Why this works

The design produces stories because it puts **valuable things in public places
and tells everyone**. An extraction alert isn't a notification, it's a summons.
A Black Box spawn isn't loot, it's a server-wide subject. A crew claiming a
warehouse isn't a menu action, it's a declaration with a 45-second timer on it.

> "I found a military keycard." — "Where?" — "Industrial." — "Let's go."

They drive across the city. They find the bunker. They open the door. And then
the sirens start.
