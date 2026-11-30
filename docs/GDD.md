# Ned the Reluctant Necromancer: Game Design Document

**Version:** 0.10 (main menu and pause menu; after Milestone 5: troop drops, boulders and logs, house thorns)
**Engine:** Godot 4.7 (Forward+, Jolt Physics)
**Platform:** PC (Steam)
**Team:** Solo developer + Claude Code

> **How to read this document**
> - Plain text is **decided**: it came straight from the designer.
> - Text marked **(Proposal)** is a suggestion that fills a gap. Accept, change or cut it.
> - **[TBD]** marks open questions. They're collected in [§17 Open Questions](#17-open-questions).
> - All numbers are **placeholder tuning values** unless stated otherwise. They're collected in [§18 Tuning Parameters](#18-tuning-parameters).

---

## Table of Contents

1. [Overview](#1-overview)
2. [Story & Setting](#2-story--setting)
3. [Core Loop](#3-core-loop)
4. [The Field](#4-the-field)
5. [Between-Waves Phase (The Season)](#5-between-waves-phase-the-season)
6. [Wave Phase](#6-wave-phase)
7. [Factions](#7-factions)
8. [Reputation](#8-reputation)
9. [Farming](#9-farming)
10. [Necromancy: Bones, Undead & Spells](#10-necromancy-bones-undead--spells)
11. [Buildings](#11-buildings)
12. [Resources & Economy](#12-resources--economy)
13. [Progression: Two Skill Trees](#13-progression-two-skill-trees)
14. [Run Structure, Victory & Defeat](#14-run-structure-victory--defeat)
15. [Controls, Camera & UI](#15-controls-camera--ui)
16. [Art, Audio & Tone](#16-art-audio--tone)
17. [Open Questions](#17-open-questions)
18. [Tuning Parameters](#18-tuning-parameters)
19. [Technical Architecture (Godot)](#19-technical-architecture-godot)
20. [Development Roadmap & MVP Scope](#20-development-roadmap--mvp-scope)

---

## 1. Overview

### 1.1 Elevator Pitch

Ned is a broke peasant who got swindled into buying a run-down farmhouse in the no man's land where four warring kingdoms meet. Their armies keep trampling his crops and knocking holes in his walls. Then Ned finds a dusty book of necromancy. He farms, collects the bones of the soldiers who die on his land, and raises an undead army to protect his home. Each time he dies, the Tome remembers what he learned.

### 1.2 Genre

Incremental / roguelite, combined with real-time **tower defense** and a turn-based **farming sim**.

### 1.3 Design Pillars

1. **Reluctant power.** Ned starts as a helpless farmer and ends as a feared necromancer (or a lich). The player should feel how far he's come. **Necromancy isn't optional:** farming on its own must not be enough to survive or make a profit. Like Ned, the player is *forced* into the dark arts.
2. **The battlefield is your farm.** Every wave threatens your crops and buildings, and every wave also leaves behind bones to harvest. Disaster and opportunity are the same event.
3. **Politics with consequences.** Every kill, sale, donation and visible skeleton changes how four factions see Ned and each other. Power attracts enemies.
4. **Numbers go up.** Each run makes the next one stronger, and automation slowly takes over the tedious work. That's the incremental part.
5. **Lighthearted with a dark edge.** It's a comedy about war, greed and grave-robbing, played straight enough to work as satire.

### 1.4 Target Experience

- **Session length:** **[TBD]** (Proposal: a single run lasts 30–90 minutes, and early runs end sooner.)
- **Total playtime to Lich victory:** **[TBD]** (Proposal: 10–20 hours.)

---

## 2. Story & Setting

### 2.1 Backstory (opening cutscene)

1. Ned can't afford to live in the Kingdom anymore.
2. A smooth-talking salesman sells him a "charming countryside estate". It turns out to be a crumbling house in the middle of a field between four warring nations.
3. Armies regularly fight in the field and damage the house.
4. At his wit's end, Ned opens a dusty tome he found in the house. It's a book of necromancy.
5. He starts collecting bones to build an undead army to protect his home. **Gameplay begins.**

### 2.2 Setting

- **The Field:** a square plot of contested land. Each of its four sides opens onto a different faction's territory.
- **North:** Humans. **East:** Elves. **South:** Orcs. **West:** Dwarves.

### 2.3 Narrative Hooks (Proposal)

- **The Tome** could be a character in its own right: a sarcastic, ancient voice that comments on Ned's progress. It's also the in-fiction reason upgrades survive between runs (§14.3).
- **Rumors** told in town (§5.4) can deliver small comic stories as well as useful wave information.
- **The salesman** could come back as a recurring gag, or even as the final villain. **[TBD]**

---

## 3. Core Loop

```mermaid
flowchart LR
    A[Between Waves<br/>Spend energy:<br/>till, sow, harvest,<br/>build, summon, town] --> B[Wave<br/>Factions fight in real time.<br/>Ned dodges, distracts,<br/>casts spells, commands undead]
    B --> C[Wave Resolution<br/>Crops grow one stage,<br/>bones left on tiles,<br/>strength & reputation update,<br/>season advances]
    C --> A
    B -- Ned dies or house destroyed --> D[Run Ends<br/>Earn Tome upgrades]
    D --> E[New Run<br/>Run tree resets,<br/>Tome upgrades kept]
    E --> A
```

### 3.1 Loop Layers

| Layer | Timescale | What the player does |
|---|---|---|
| **Moment-to-moment** | Seconds (wave) | Move Ned, pull troops' attention away from crops, cast spells, direct undead |
| **Season** | One between-wave phase | Plan how to spend limited energy across farming, building, summoning and town trips |
| **Year** | 4 seasons | Plan crops around the seasons; manage faction relations |
| **Run** | One life of Ned | Grow from farmer to necromancer; push toward a victory condition |
| **Meta** | Across runs | Spend Tome progress on permanent upgrades; unlock new content |

---

## 4. The Field

### 4.1 Layout

- A square grid that starts at **7×7** tiles.
- **Ned's house** takes up the **center tile** (3,3).
- There's an **ingress/egress** in the middle of each side: N (Humans), E (Elves), S (Orcs), W (Dwarves).
- The camera shows the whole field plus a bit of each ingress road.
- The field can be expanded through **prestige upgrades** (e.g. 7×7 → 9×9 → 11×11). The house stays in the center.

### 4.2 Tile States

| State | Description | Can transition to |
|---|---|---|
| **Wild** | Untouched grass/dirt | Tilled, Structure |
| **Tilled** | Ready to plant | Sown, Wild (trampled to 0 durability; Proposal: also after N seasons left unused) |
| **Sown (stage n)** | A crop growing at stage *n* | Mature, Wild (crop destroyed) |
| **Mature** | The crop is ready to harvest | Tilled (after harvest), Wild (crop destroyed) |
| **Structure** | Has a building on it | Wild (if destroyed or demolished) |
| **House** | The center tile, Ned's home | n/a |

**Durability:** tilled soil, crops and structures have HP. Troops wear them down (§6.5). Damaged tiles can be **repaired** (§5.5). At 0 HP, tilled soil or a crop reverts to **wild ground** and the crop is lost, so the tile has to be tilled again. Loot on the tile stays put.

### 4.3 Tile Contents

Any tile can also hold **loot** on top of its state:
- **Bones and body parts** from units that died on that tile (by race, e.g. 3× Orc Bones).
- **Goods** dropped by killed tradesmen.
- **(Proposal)** Souls or ectoplasm that linger for a short time after a death (see §10.5).

The **Harvest** action collects *everything* on a tile: the mature crop plus all loot.

### 4.4 Paths & Ingresses

Troops spawn at their faction's ingress and travel toward a target egress (§6.3). The field has no fixed roads, so units take the most direct route they can, going around structures (§6.4). Fields of crops don't block movement.

### 4.5 Boulders and Logs

The quiet corners are the safest place for crops, since troops rarely march through them. To stop Ned from simply hiding his crops there, every run starts with a **boulder on each corner** and a **fallen log on each tile beside a corner** (4 boulders and 8 logs on a 7×7 field).
- They act like buildings that are no use to Ned: they block the tile, units walk around them, and fighting nearby damages them (collateral, §6.4).
- **Ned can clear them** with the Repair action, which reads "Clear" on a boulder or log. Each go costs the usual energy and no materials, and deals a fixed amount of damage.
- When one breaks, it leaves its material on the tile (a log gives wood, a boulder stone) and the tile is free to till or build on. Harvest the tile to collect it.
- This pushes Ned to farm the riskier middle ground early on, and gives him a one-time supply of wood and stone.
- **(Proposal numbers)** Log: 70 HP, drops 2 wood (2 Clears). Boulder: 150 HP, drops 3 stone (4 Clears). A Clear deals 40 damage.

---

## 5. Between-Waves Phase (The Season)

Each between-waves phase represents **one season** of Ned's work.

### 5.1 Energy

- Ned starts each season with **30 energy**.
- Every action currently costs **10 energy**, so Ned gets **3 actions per season** at the start.
- Energy doesn't carry over to the next season. **[TBD]** (Proposal: it doesn't carry over at first, and a Tome or run upgrade can allow some carry-over later.)
- Ways to increase it:
  - **Prestige (Tome):** a higher energy maximum.
  - **Buildings:** some structures raise the maximum (e.g. a better bed in the house, a Well, a Cozy Hearth).
  - **Cost reductions:** upgrades that make specific actions cheaper (e.g. tilling costs 5).
  - **Automation:** undead laborers do actions for free every season (§10.4).

> **Design intent (decided):** 3 actions per season is very tight on purpose. It must **not** be possible to get by on farming alone and ignore necromancy. The player should feel like a down-on-his-luck farmer who's pushed into the necromantic arts just to survive or turn a profit. Undead laborers and necromantic upgrades are the main way out of the energy squeeze. When tuning, make sure a "pure farmer" strategy reliably fails within the first few years.

### 5.2 Actions

| Action | Cost | Effect |
|---|---|---|
| **Till** | 10 | Wild → Tilled |
| **Sow** | 10 | Plants one seed in a Tilled tile. The seed must match the current season (§9.2) |
| **Harvest** | 10 | Collects the mature crop plus all bones, body parts and goods on the tile |
| **Repair** | 10 | Restores a damaged field (tilled soil or crop) for free, or the house or a building for materials such as wood (§5.5). On a boulder or log it **clears** instead (§4.5) |
| **Build** | 10 | Places a structure on a tile (also costs materials, §11) |
| **Summon** | 10 | Raises one undead (costs souls, bones and parts, §10.3) |
| **Go to Town** | 10 | Visits **one** faction's town. Ned can do every town activity during the visit (§5.4) |
| **Send Raid** | 10 | Sends some of Ned's combat undead to attack one faction. The undead are **sacrificed**. The target faction **loses strength**, and Ned **loses reputation** with it (§7.4). Unlocked once Ned has a few combat undead **[TBD: exact unlock]** |
| **End Season** | Free | Starts the next wave |

**(Proposal)** Ned walks to the tile he acts on so the player can see it, but walking costs nothing during this phase.

### 5.3 Order of Operations at Season Start (Proposal)

1. Undead laborers do their automatic tasks (till, harvest, etc.).
2. Passive building effects apply.
3. The player gets control with full energy.

### 5.4 Town Visit

One trip (10 energy) lets Ned do all of the following in **one** faction's town:

- **Buy seeds.** Each faction sells different seeds (§9.3). Some only appear once the town is strong enough (see below).
- **Sell crops and goods.** Prices depend on reputation and on what that faction produces (Proposal: a faction pays less for goods it makes itself).
- **Buy supplies.** Each faction sells two common materials, and every common material is sold by two factions (§12.2). Each faction also sells one specialty material that only it makes, once it's strong enough and Ned's reputation with it is high enough.
- **Donate.** Giving resources or gold raises Ned's reputation with that faction **and increases the faction's strength**. Goods the town already produces give **less** reputation.
- **Listen for rumors.** Learn **which factions will send troops next wave**. (Proposal: upgrades let rumors also reveal troop counts, unit types, whether tradesmen are coming, and hostile intent toward Ned.)

**Restrictions:**
- Ned **can't visit** a town that's hostile to him (§8.2).
- Reputation changes prices (buy and sell) and which items are available.
- **Strength-gated goods:** some of a town's goods only become available once the faction reaches a certain **strength threshold**. This applies to items sold in the market and to goods carried by that faction's tradesmen (§7.2). A strong faction is a well-stocked market.

> **Donation trade-off:** donating improves reputation and the market, but the faction also gets more strength to spend on armies (§7.2). Donating to a Wary faction to win it back is a gamble: if it turns Hostile anyway, Ned has armed his own enemy. Donations also take sides in the war, since strengthening one faction means bigger armies against its rival. For the Diplomatic Victory, this is a tool: support your chosen ally.

**(Proposal)** The town is a menu or shop screen with a background illustration, not a walkable 3D area, to keep scope manageable.

### 5.5 Repairing

Waves wear down Ned's fields and batter his house. Between waves, Ned can patch things up.

**Decided:**
- Repairing is an action that costs **10 energy**, like every other action.
- **Repairing a field is free** apart from the energy. A "field" is a tile of tilled soil or a crop growing on one.
- **Field repair restores the tile to full durability.** It's the cheap way to save a battered crop: re-tilling and re-sowing a lost field costs 20 energy and a seed, and the crop's growth starts over.
- **Only damaged tiles can be repaired.** A field trampled to 0 has already reverted to wild ground, so it needs tilling instead.
- **Repairing the house costs materials.**
- **House repairs restore a fixed chunk of HP per action, not all of it.** One bad wave can take several seasons to fix, which keeps house damage meaningful. It also leaves room for upgrades that increase the amount repaired and decrease the material cost (below).
- **Other buildings (§11) repair the same way as the house,** each with its own repair materials. Dormant buildings that took upkeep damage (§10.5) are repaired this way too.

- **House repairs can use wood or thatch. Thatch repairs half as much per action.** Three factions sell one or the other (§12.2), so keeping the roof on never depends on a single faction, but wood is the better buy.

**Proposals:**
- **Each house repair uses 2 of the chosen material.** Wood restores 100 HP (20% of 500) and thatch restores 50 HP. The player picks the material when repairing.
- **Repairing other buildings costs roughly half their build materials per full repair.**
- **House upgrade tiers (§11.1) need sturdier materials to repair,** e.g. stone for a Farmhouse and metal for a Manor.

**Where materials come from:** every common material is sold by two factions that aren't rivals (§12.2). One hostile faction never cuts Ned off from anything. Losing **both** suppliers of a material would, so a feud with two neighboring factions is a real danger to the house. The house falling is a lose condition (§14.3), so this makes Ned's diplomacy matter for survival, not just profit. Materials can also be looted from tradesmen killed on the field, at a reputation cost.

**Upgrades and automation:**
- **Decided:** upgrades that **increase the HP restored** per house repair and **decrease the material cost**.
- **Decided:** **Bone Renovations** (§11.1), which slowly rebuild the house out of bones so it repairs itself after each wave at the cost of souls.
- (Proposal) **Almanac, Elbow Grease branch (§13.3):** cheaper repairs, or field repairs that also heal neighboring tiles.
- (Proposal) **Undead laborer, "Skeleton Carpenter" (§10.4):** repairs one damaged field or building each season. House repairs still use up materials.
- (Proposal) **Tome, Chapter I (§13.2):** more house HP.

---

## 6. Wave Phase

The wave runs in **real time**.

### 6.1 Wave Composition

- Usually **two factions** send troops in a wave.
- Each attacking faction **spends** part of its **strength** on troops (§7.2). How much it spends depends on how much it hates its opponent, and that sets how many troops it sends and which types.
- **Citizens** and **tradesmen** spawn too (§6.3).
- **Choosing which factions attack is randomized.** This is how worn-down rivals get to recover: while two bitter enemies sit out a few waves, or fight other factions they don't hate as much (and so spend less on), their strength grows back.
  - **(Proposal, built in Milestone 5)** Weighted random: weight = 1 + mutual hatred / 20, so bitter rivals clash more often but not every wave. Last wave's exact matchup is weighted ×0.4, and a faction that fought in each of the last 2 waves is weighted ×0.25 (a soft rest rather than a guaranteed one). Two factions both at peace with each other (§7.2) are never paired unless no other pair is left.
- **(Proposal)** A faction that's hostile to Ned (§8.2) can show up even when it isn't one of the two warring factions, sending a punitive force aimed only at Ned. **[TBD]**

### 6.2 Spawn Timing (Proposal)

Troops arrive in **groups** over the course of the wave rather than all at once. This gives the wave a rhythm and gives Ned chances to react. The size and spacing of the groups scale with strength.

### 6.3 Unit Behavior

| Unit type | Goal | Behavior |
|---|---|---|
| **Troops** | Reach the **enemy faction's egress** as directly as possible | Fight to the death with any enemy troops that come within **aggression range**. Walk around non-damaging structures and trample crops. If the faction is hostile to Ned, they also go after Ned, his undead and his structures. If killed: drops its bones plus **1 random pick**: a common material or a seed its town sells (never the specialty), or a purse of **1–3 gold** |
| **Tradesmen** | Reach one of the **other** egresses (not the enemy currently fighting) | Non-combatant. If killed: drops goods from its home town plus its bones (which goods depends on the home faction's strength, §5.4). If it gets through: **both** its home faction and the destination faction gain **strength** and **reputation with each other**. Both benefit from the goods and gold traded, and they like each other more for it |
| **Citizens** | Cross the field on errands, from their own road to another faction's road, and run from any fighting nearby (decided in Milestone 5) | Non-combatant. Killing them costs a lot of reputation. Drops bones; its soul is worth 2 |

**Example:** Dwarves (W) and Elves (E) attack. Dwarf troops head for the east egress and elf troops head for the west egress, so they meet in the middle and fight. An elven tradesman spawns and heads for the north (Human) or south (Orc) egress.

### 6.4 Pathing & Structures

- **Non-damaging structures** (e.g. a silo): troops **walk around** them, unless the troops are aggressive toward Ned.
- **Damaging structures** (e.g. bone turrets) **(Proposal)**: a structure that hurts a troop is treated as hostile, and that troop's group attacks it.
- **Aggressive troops** (§8.2) attack Ned's structures directly.
- **Collateral damage:** fighting units have hurtboxes and attack areas that can overlap nearby structures and damage them by accident.
- **Crops are not obstacles.** Troops walk straight through fields, damaging the crops as they go.

### 6.5 Crop & Field Damage

- Unharvested crops and bare tilled soil have **HP** (durability).
- They take damage **per second** while troops walk or stand on them. Each troop type has its own trample rate.
- They take extra damage from **combat** on the tile: every hit landed on a troop standing there churns up the ground.
- At 0 HP the tile reverts to **wild ground**, and any crop on it is lost (§4.2).
- Damaged fields can be **repaired** between waves (§5.5).

### 6.6 Ned During the Wave

- Ned is a unit on the field. He has **HP** and can **die**, which ends the run (§14).
- **Drawing attention:** Ned can lure troops toward himself and away from crops and buildings. **(Proposal)** He starts with a *Shout/Wave Arms* ability that pulls nearby troops toward him for a few seconds, which is risky.
- Early in the game, that's about all he can do. As he grows stronger he gets:
  - **Spells** (§10.5).
  - **Soul harvesting:** gathering souls from units that die near him (§10.5).
  - **Commands** for his undead (§10.6).
- **(Proposal)** Ned can go **inside the house** to hide. He can't be hurt there, but he can't act either, and the house might take damage while he's in it.

### 6.7 Wave End

The wave ends when **every troop has either died or left the map**. **(Proposal, Milestone 5)** Non-combatants don't hold it up: any tradesmen and citizens still on the field hurry the rest of the way unharmed, and a tradesman still makes his trade.

### 6.8 Wave Resolution (order of operations, Proposal)

1. **Bones** stay on the tiles where units died (§4.3). Souls collected during the wave are already in Ned's stock.
2. **Surviving crops grow** one stage (§9.1).
3. **Egress effects** apply:
   - A troop that left through a rival's egress **weakens** that rival (lowers its strength) and **changes reputation** between the two factions (§8.1).
   - A tradesman who got through **adds strength** to its home faction and the destination faction, and **raises their reputation with each other** (§8.4).
4. **Reputation changes** from Ned's actions during the wave are applied (kills, visible undead).
5. **Faction strength grows** by compounding (§7.2). The strength spent on this wave's troops is already gone.
6. **Bone Renovations repair the house**, paid in souls (§11.1).
7. **Faction destruction check:** any faction at 0 strength is destroyed (§7.3).
8. **The season advances** (Spring → Summer → Fall → Winter → Spring).
9. **Victory and defeat checks** run (§14).

---

## 7. Factions

### 7.1 Faction Overview

| | **Humans** | **Elves** | **Dwarves** | **Orcs** |
|---|---|---|---|---|
| **Direction** | North | East | West | South |
| **Main rival** | Orcs | Dwarves | Elves | Humans |
| **Common materials** | Metal, Wood | Wood, Thatch | Stone, Metal | Stone, Thatch |
| **Specialty material** (needs strength + reputation; names are proposals) | Human Cloth | Elvenwood | Dwarven Steel | Orcish Hide |
| **Disdain for undead** | (Proposal) Very high (church, paladins) | (Proposal) High (unnatural) | −1 rep per visible undead, **−2 per visible *dwarf* undead** (they honor their ancestors) | Lowest |
| **Personality (Proposal)** | Paperwork, taxes, nobles and paladins | Snobby, long-lived, ecological | Grudge-holding, industrious, love beer | Straightforward, value strength, oddly the most reasonable |
| **Special troops (Proposal)** | Mounted knights (drop **horse bones**) | Rangers, druids | Crossbowmen, ironclads | Wolf riders (drop **wolf bones**) |

### 7.2 Faction Strength (the war economy)

Strength works like a faction's **bank account for war**. It grows over time and gets spent on troops.

**Growth**
- Strength **grows by compounding** every wave (placeholder: **+10% per wave**).

**Spending**
- When a faction attacks, it **spends** part of its strength on troops. **Spent strength is gone.**
- **How much it spends depends on its reputation with its opponent:** the lower the reputation, the bigger the share of strength it spends.
  - **(Proposal)** Spend share = linear map from reputation → % of current strength, e.g. rep −100 → 50%, rep 0 → 10%, rep ≥ +50 → 0% (they don't bother fighting). All of these are placeholders.
- Each **troop type has a strength cost** (e.g. Militia 1, Footman 3, Knight 10). The faction buys troops with the spent amount.
  - **(Proposal)** Each troop type also has an **unlock threshold** (minimum total strength), so a weak faction can't field knights even if it's furious.
- **Result:** the size and quality of the battle come from **how strong** the factions are combined with **how much they hate each other**. A strong faction with a bitter rival sends huge, elite armies. A weak faction, or one that's indifferent, sends a few militia.

**Other changes to strength**
- **Drops** when enemy troops get out through that faction's egress (Proposal: by the escaping unit's strength cost).
- **Rises** when tradesmen arrive (both the origin and destination faction gain).
- **Rises** when Ned **donates** resources or gold to the faction's town (§5.4).
- **Drops** when Ned sends an undead raid against the faction (§7.4).

**Strength thresholds**
- Strength unlocks **troop types** (Proposal, above) and also **town goods**: some items are only sold in the market, or carried by tradesmen, once the faction passes a strength threshold (§5.4).
- **[TBD]** Do a faction's own troops that survive and get out through the enemy's egress give back any strength to their faction? Proposal: no. They're spent, and the damage they deal to the enemy is the payoff.

**Design intent (decided): factions should grow stronger as the game goes on**, so armies escalate over a run. Tradesmen (Milestone 5) now make average strength grow, but most factions still fall to the escape spiral (findings below). Next step is the designer's call.

> **Simulation findings** (`tests/sim_faction_economy.gd`: 300 runs × 80 waves of the real ledger rules, with a simplified battle model):
> - With today's numbers, strength falls ~5% per wave. The first faction falls around wave 8–9, and 3 of 4 have fallen by wave 40. The lone survivor then compounds without limit.
> - **Raising starting strength doesn't change the trend,** because growth and spending are both percentages of strength. Starting at 100 just means bigger early armies and the same decline.
> - The main driver is the **escape spiral**: a faction that loses a battle loses the troops it paid for, every escaping enemy drains more strength, and each escape deepens its hatred, so it spends even more next time.
> - Levers that helped in the simulation: escapes draining less strength, and factions spending less when they're weak. A soft cap on growth also helped, but it conflicts with the intent above.
> - **With tradesmen (Milestone 5):** strength now *rises* on average (60 at the start, ~77 by wave 10, ~97 by wave 20), and the first faction falls around wave 16 instead of 10. But 2–3 of 4 factions still fall by wave 40, because the escape spiral is still there, and a lone survivor still grows without limit. Escapes draining half the troop's cost pushed the first fall out to ~wave 30 in the simulation. Raising the trade gain from 6 to 8–10 speeds up growth but doesn't stop the falls.

**Emergent dynamics (worth noticing)**
- Hatred drains a faction. Two bitter rivals bleed each other dry, and factions at peace build up strength.
- **Random wave pairing (§6.1)** keeps this from spiraling. Rivals don't meet every wave, so they get time to recover while fighting less-hated opponents or sitting out.
- That makes Ned's diplomacy a strategy. Raising a faction's reputation with its rival calms the war but makes both of them strong. Encouraging hatred keeps them weak but means bigger battles on Ned's farm.

### 7.3 Faction Destruction

- **(Proposal)** A faction is **destroyed** when its strength falls below the cost of its cheapest troop, so it can no longer field an army. This can be reached because strength is **spent** (above) and also drained by escaping enemies and Ned's raids.
- Results of destruction **(Proposal)**:
  - Its ingress goes quiet, and its town becomes ruins that might be lootable. **[TBD]**
  - Its market is gone for the rest of the run.
  - Destroying factions is required for the **Diplomatic Victory** (§14.2).

### 7.4 Ned's Undead Raids

- Once Ned has a few combat undead, he can use the **Send Raid** action between waves (§5.2) to send them to attack a faction directly.
- The raiding undead are **sacrificed** and don't come back.
- The target faction **loses strength** (Proposal: based on the total power of the raiders) and Ned **loses reputation** with it.
- This is Ned's main tool for actively weakening factions, which matters most for the Diplomatic Victory.
- **[TBD]** Should a raid cause any risk or event on the field afterward, such as a retaliation wave?

### 7.5 Escalation

As Ned gets stronger, factions stop treating him as a bystander and start treating him as a threat. This is handled through reputation (§8). There are no scripted escalation events in the base design. **[TBD]** Maybe add scripted events at milestones (e.g. a faction "declares a crusade" once Ned controls 20 undead).

---

## 8. Reputation

### 8.1 Reputation Matrix

Each faction has a reputation value toward each of the **other three factions** and toward **Ned**:

```
            → Humans  Elves  Dwarves  Orcs  Ned
Humans         —       ·       ·       ·     ·
Elves          ·       —       ·       ·     ·
Dwarves        ·       ·       —       ·     ·
Orcs           ·       ·       ·       —     ·
```

**(Proposal) Scale:** −100 to +100.

**(Proposal) Starting values:**
- Humans ↔ Orcs: **−40**
- Elves ↔ Dwarves: **−40**
- Every other faction pair: **−10**
- Every faction → Ned: **0**

**[TBD]** Does reputation have to be symmetric (A→B equals B→A)? Proposal: no. Keeping the two directions separate allows grudges that only go one way.

### 8.2 Reputation Tiers (Proposal)

| Tier | Range | Effects on Ned |
|---|---|---|
| **Allied** | 75 to 100 | Best prices, exclusive goods, (Proposal) their troops might help defend Ned |
| **Friendly** | 25 to 74 | Better prices |
| **Neutral** | −24 to 24 | Normal prices |
| **Wary** | −49 to −25 | Worse prices, fewer items |
| **Hostile** | −100 to −50 | **Market closed.** Troops **attack Ned, his undead and his structures on purpose** |

### 8.3 What Changes Ned's Reputation

| Event | Effect |
|---|---|
| Killing a faction's **troop** | − (small) |
| Killing a faction's **tradesman** | − (large) |
| Killing a faction's **citizen** | − (large) |
| **Visible undead** during a wave where that faction is present | − per undead, scaled by that faction's disdain (§7.1) |
| ↳ **Dwarves specifically** | −1 per visible human/elf/orc undead, **−2 per visible dwarf undead** |
| **Undead raid** against the faction (§7.4) | − |
| **Donations** | + (less for goods that faction produces). Also raises the faction's **strength** |
| (Proposal) **Selling** to the faction | + (small) |
| (Proposal) Killing a faction's **rival's** troops | + (small) with that faction ("the enemy of my enemy") |

Undead stored in a **Crypt** (§11) **aren't visible** and don't count against reputation. This gives the player a trade-off between hiding undead and keeping them out defending.

**(Proposal)** Disdain values for the other factions, following the same per-undead pattern: Humans −2, Elves −2, Orcs −0.5 (rounded per wave). Each faction could get its own "own kin" multiplier like the Dwarves have. **[TBD]**

### 8.4 What Changes Faction-to-Faction Reputation

- A troop leaving through a rival's egress: the rival's reputation toward the attacker **drops**.
- A tradesman arriving: the two factions' reputations **with each other rise**, because both benefited from the trade (it also raises both factions' strength).
- **(Proposal)** Over time, values slowly drift back toward their starting values.

---

## 9. Farming

### 9.1 Growth Rules

- A tile has to be **tilled** before seeds can be sown.
- Every planted crop grows **one stage** at the end of each wave, **as long as it survived**.
- Different crops need different numbers of stages and sell for different amounts.
- Unharvested crops take damage from trampling and combat (§6.5).
- **[TBD]** Does a mature crop that isn't harvested go bad over time?

### 9.2 Seasons

- There are four seasons: **Spring → Summer → Fall → Winter**. One between-waves phase = one season.
- Each seed can only be planted in a **specific season**.
- **[TBD]** What happens to a crop when the season changes before it's mature? Proposal: crops keep growing across seasons, but some (e.g. tender summer crops) die when **Winter** arrives.

### 9.3 Crops (placeholder content)

| Crop | Plant in | Stages | Sell value | Sold by | Notes |
|---|---|---|---|---|---|
| Potato | Spring | 2 | Low | Humans | Starter crop, sturdy (high HP) |
| Carrot | Spring | 2 | Low | Humans | |
| Wheat | Summer | 3 | Medium | Humans | |
| Pumpkin | Fall | 3 | High | Humans | Fragile |
| (Proposal) Moonmelon | Summer | 4 | High | Elves | |
| (Proposal) Stonecap Mushroom | Winter | 2 | Medium | Dwarves | One of the few winter crops |
| (Proposal) Fire Pepper | Summer | 2 | Medium | Orcs | |
| (Proposal) Winter Kale | Winter | 2 | Low | **[TBD]** | |

### 9.4 Necromantic Reagents (unlocked later)

Basic crops are only for selling. Later, Ned gains the ability to grow **reagents** used for summoning and spells. **(Proposal) Examples:**
- **Grave Moss:** used in summoning recipes.
- **Bloodroot:** a mana or spell reagent.
- **Corpse Lily:** grows faster on tiles where bodies are buried. **(Proposal)** Bones left on a tile could act as fertilizer.

---

## 10. Necromancy: Bones, Undead & Spells

### 10.1 Bones & Body Parts

- When a unit dies, its **bones** (and other parts) are left on **that tile**.
- Each race drops its own resource: **Human bones, Elf bones, Dwarf bones, Orc bones**.
- Mounts and beasts drop their own bones too: **horse bones** (human cavalry), (Proposal) **wolf bones** (orc wolf riders).
- **(Proposal) Body parts** are a second resource, separate from bones, used for zombie-type undead: e.g. *Flesh*, *Skulls*, *Sinew*.
- Ned picks them up with the **Harvest** action (§5.2).
- **[TBD]** Do bones left on a tile decay over time? Do troops trampling them damage them?

### 10.2 Control Limit

- Ned can only control a limited number of undead at once (the **control limit**).
- Undead have **no upkeep** cost. Some necromantic *buildings* do (§11).
- The limit rises through the Tome, the run tree, and **(Proposal)** buildings such as the Ossuary or Ritual Circle.
- **(Proposal)** Each undead takes up a number of control points based on its power, so 1 zombie = 1 point and 1 skeletal knight = 3 points.

### 10.3 Summoning

- Summoning costs **10 energy** plus **souls** plus a **recipe** of bones and body parts.
- Undead **persist** between waves as long as they survive.

### 10.4 Undead Roster (Proposal)

**Combat undead**

| Undead | Recipe (placeholder) | Role |
|---|---|---|
| Shambling Zombie | 1 Soul + 3 Flesh + any 1 bones | Weak melee fighter that soaks damage |
| Skeleton Footman | 1 Soul + 3 Human bones | Balanced melee |
| Skeleton Archer | 1 Soul + 3 Elf bones | Ranged |
| Skeleton Shieldbearer | 1 Soul + 3 Dwarf bones | Tank, guards a tile (−2 rep per one the Dwarves see!) |
| Skeleton Brute | 1 Soul + 3 Orc bones | High-damage melee |
| Skeletal Knight | 2 Souls + 2 Human bones + 2 Horse bones | Fast cavalry |
| Bone Hound | 1 Soul + 2 Wolf bones | Fast skirmisher |

**Laborer undead (automation)**

| Undead | Effect each season |
|---|---|
| Zombie Tiller | Tills 1 tile |
| Skeleton Sower | Plants 1 seed from stock (**[TBD]** how does the player tell it which seed?) |
| Ghoul Gatherer | Harvests 1 tile (crop plus loot) |
| Bone Porter | Makes a town trip for selling only |
| Skeleton Carpenter | Repairs 1 damaged field or building (materials still required for buildings, §5.5) |

**[TBD]** Can laborers also fight during waves, or do they hide? Proposal: they're fragile and stay in the Crypt or house during waves unless the player orders otherwise.

### 10.5 Souls & Spells

**Souls (a currency)**
- When a unit dies **within a radius of Ned**, its **soul** is harvested and added to Ned's stock. Ned has a reason to stay near the fighting, which is dangerous.
- Later, Ned can build **soul-harvesting buildings** that collect souls from units dying within their own radius (§11.2). This is how soul income gets automated.
- **Uses:**
  - **Summoning undead:** every recipe needs souls (§10.4).
  - **Upkeep for necromantic buildings:** some buildings use up souls every season (§11.2).
- **Unpaid upkeep:** if Ned can't pay a building's soul upkeep, the building goes **dormant**. It has no effect until upkeep is paid again, and it **takes a small amount of damage every season it stays dormant**. If it's left dormant long enough, it falls apart.
  - **[TBD]** When several buildings need upkeep and there aren't enough souls: does the player choose which to pay, or is there an automatic priority order?
- **(Proposal)** Higher-value units (knights, elites) drop more souls. Citizens' souls could be worth more, which gives a dark incentive with a big reputation cost.

**Mana (the spell resource)**
- Spells cost **mana**. Souls stay a long-term currency that Ned saves up, and mana is a combat resource he uses up.
- The mana pool **refills completely at the start of each wave**.
- It **slowly regenerates** during the wave.
- **Tome upgrade:** each soul collected gives back a **small amount of mana**. This links soul harvesting to spellcasting and pushes Ned even closer to the fighting.
- **(Proposal)** Max mana and regeneration rate can be upgraded (Tome Chapter V).

**Spells built in Milestone 5:** Fear and Raise Corpse are known from the start; Wither, Bone Wall and Corpse Explosion are Tome pages (Chapter V). Soul Siphon was left out for now. The table below is the original list.

**Spells (Proposal, unlocked through the trees):**

| Spell | Effect |
|---|---|
| Raise Corpse | Instantly raises a fresh corpse as a temporary zombie for this wave only |
| Bone Wall | Temporary wall that changes troop paths |
| Fear | Nearby troops run away, which pulls them off crops |
| Corpse Explosion | Area damage from a corpse |
| Wither | Slows and damages enemies in an area |
| Soul Siphon | Heals Ned using nearby souls |

### 10.6 Commanding Undead

Ned starts with **no direct control**. Undead fight on their own near where they're placed. **(Proposal) Command unlocks, in order:**
1. **Guard tile:** assign an undead to defend a tile between waves.
2. **Follow Ned:** a squad follows Ned around.
3. **Rally point:** during a wave, click to send selected undead to a spot.
4. **Focus target:** order undead to attack a specific unit.
5. **Stance:** Aggressive / Defensive / Passive (passive undead avoid provoking neutral troops).

**[TBD]** Do neutral troops attack undead they come across? Proposal: troops fight undead only if the undead attack them first, unless that faction is Hostile to Ned.

---

## 11. Buildings

- Building costs **10 energy** plus **materials** bought from towns (wood, metal, stone, etc.).
- Each building takes up **one tile**. **[TBD]** Allow multi-tile buildings later?
- Buildings have **HP** and can be damaged by collateral or targeted attacks.
- Damaged buildings are **repaired** with the Repair action (10 energy) plus materials (§5.5).

### 11.1 The House

- Center tile. If it's **destroyed, the run is lost** (§14.3).
- The house does **not** heal on its own. It's repaired with the Repair action (10 energy) plus materials such as **wood or thatch** (§5.5). Bone Renovations (below) are the exception.

#### Bone Renovations (self-repairing house)

A series of upgrades that slowly replaces parts of the house with bones and other necromantic materials. Each renovation makes the house **repair some HP automatically after every wave, at the cost of souls**.

All of the following is decided. Only the numbers in the table are placeholders for tuning.

- The house gradually gets rebuilt out of bones as Ned buys renovations.
- Each renovation adds automatic repair at the end of each wave.
- Auto-repair costs **souls**.
- **The stages build on each other:**

| Stage | Visual change | Auto-repair per wave | Soul cost per wave |
|---|---|---|---|
| 1. Bone Beams | Rib bones brace the cracked walls | +15 HP | 1 |
| 2. Skull Shingles | The roof is patched with skulls | +25 HP | 2 |
| 3. Ossuary Walls | Whole walls are stacked bones and mortar | +40 HP | 3 |
| 4. Living Timbers | The bones knit themselves back together | +60 HP, and +max HP | 4 |

- **Each stage is built with the Build action** (10 energy) using bones (from §10.1), souls and a few common materials. Later stages are unlocked through the Tome.
- **Soul costs work like building upkeep (§10.5).** If Ned can't pay after a wave, that wave's auto-repair is skipped. Nothing breaks, unlike dormant buildings, since the house is too important to punish twice.
- **Thorns (designer's request, after Milestone 5).** The bones bite back: every time a troop strikes the house (a hostile raid), it takes damage. Each stage raises the thorns: **(P)** 2 / 3 / 4 / 6 damage per hit for stages 1 / 2 / 3 / 4. Splash damage from nearby fighting doesn't trigger them.
- **Auto-repair never costs more souls than needed.** A house at full health takes no souls.
- **The bonier the house, the more it bothers the neighbors.** Each stage could count as one visible undead for reputation purposes (§8.3), so a fully ossified house quietly costs reputation every wave. Orcs mind it least, and the Dwarves get extra upset if dwarf bones went into it.
- **Bone Renovations and the house tiers are separate tracks.** Tiers make the house bigger (HP, energy, storage); renovations make it self-repair. The final tier, **Dark Manor**, could require all four renovations.
- **The visual progression is a showcase for the Blender art:** a peasant's shack turning into a bone manor over a run tells Ned's story without words.
- **(Proposal)** Upgraded through house tiers (Shack → Cottage → Farmhouse → Manor → Dark Manor). Each tier adds HP, maximum energy and storage, and later tiers add necromantic features.

### 11.2 Building List (Proposal)

Rows marked **(D)** are decided. All others are proposals. **Built in Milestone 5:** Fence, Scarecrow, Bone Spike Trap, Spirit Lantern (the Soul Harvester), Ossuary, plus the Crypt from Milestone 3 and the four Bone Renovations (details in §20).

| Building | Damages troops? | Soul upkeep | Effect |
|---|---|---|---|
| Fence | No | — | Blocks movement and steers non-aggressive troops away from crops |
| Scarecrow | No | — | Pulls troops' attention away from nearby crops (a decoy) |
| Grain Silo | No | — | Stores crops. Raises sell value or protects stock **[TBD]** |
| Well | No | — | +max energy, or crops grow faster on neighboring tiles |
| **Crypt (D)** | No | (P) Yes | **Hides undead.** Undead inside aren't visible and don't hurt reputation |
| **Soul Harvester (D)** (P name: Spirit Lantern) | No | (P) Yes | **Collects souls** from units that die within its radius |
| Ossuary | No | (P) Yes | +control limit, bone storage |
| Ritual Circle | No | (P) Yes | Unlocks advanced summoning recipes |
| Bone Spike Trap | **Yes** | — | Damages troops that step on it |
| Bone Turret | **Yes** | (P) Yes | Ranged tower defense |
| Phylactery Altar | No | — | Required for the Lich ritual (§14.1) |

Any building that damages troops is treated as hostile by the troops it hurts (§6.4). Placing one is a trade-off between protection and provoking attacks.

Soul upkeep **(D: some necromantic buildings have it)** is paid every season. It keeps a steady demand for souls going, so Ned keeps needing the battles. **Unpaid buildings go dormant and take damage each season** they stay dormant (§10.5).

---

## 12. Resources & Economy

### 12.1 Resource List

| Category | Resources | Source | Main uses |
|---|---|---|---|
| **Gold** | Gold | Selling crops and goods, troop drops | Buying seeds and supplies, (Proposal) donations |
| **Crops** | Potato, Carrot, Wheat, etc. | Harvest | Sell, donate |
| **Reagents** | Grave Moss, Bloodroot, etc. | Harvest (later) | Summoning, spells |
| **Seeds** | One per crop | Towns, troop drops | Sowing |
| **Common materials** | Wood, Thatch, Stone, Metal | Towns (each sold by two factions, §12.2), tradesman and troop drops, boulders and logs (§4.5) | Buildings, repairs, upgrades |
| **Specialty materials** | (P) Human Cloth, Elvenwood, Dwarven Steel, Orcish Hide | One faction's town each, gated by strength and reputation; (P) tradesman drops | Advanced buildings and upgrades |
| **Bones** | Human, Elf, Dwarf, Orc, Horse, (P) Wolf | Harvested from tiles where units died | Summoning, upgrades |
| **Body parts** | (P) Flesh, Skulls, Sinew | Same as bones | Zombie-type summons |
| **Souls** | Souls | Units dying near Ned or near a Soul Harvester | Summoning, necromantic building upkeep |
| **Mana** | Mana | Refills each wave, slowly regenerates during it. (Tome) small amount per soul collected | Spells (§10.5) |
| **Meta currency** | **Soul Ink** | Earned during a run, banked when it ends | Tome upgrades (§13.2) |

### 12.2 Material Sources

Every common material is sold by **two factions**, and every faction sells **two** common materials:

| Material | Sold by | Typical uses |
|---|---|---|
| **Wood** | Elves, Humans | Walls, fences, house repairs |
| **Thatch** | Elves, Orcs | Roofs, house repairs, scarecrows |
| **Stone** | Orcs, Dwarves | Foundations, sturdier buildings, Farmhouse tier |
| **Metal** | Humans, Dwarves | Tools, traps, Manor tier |

**Why it's built this way:**
- **The two suppliers of a material are never rivals** (Humans–Orcs, Elves–Dwarves). So one hostile faction never cuts Ned off from any material, and early game doesn't hinge on a single faction.
- **The factions form a ring:** Elves → Humans → Dwarves → Orcs → Elves. Each faction shares one material with each of its two neighbors, and its rival sits opposite. Losing **both** neighbors that sell a material does cut it off, which gives a two-front feud real teeth.
- **Prices differ by supplier.** A town sells its own goods cheaper than other towns would (§5.4), so which supplier Ned uses still matters.

**Specialty materials:** each faction also makes one material nobody else sells. They're needed for advanced buildings and upgrades. Early game stays flexible, while late game still pulls Ned toward particular factions.
- **Decided:** a specialty material is only for sale once the faction is **strong enough** (a strength threshold, §7.2) **and** Ned's **reputation** with it is **high enough**. Ned has to keep a faction both prosperous and friendly to get its best goods.
- **(Proposal) The four specialties:** Human Cloth, Elvenwood, Dwarven Steel, Orcish Hide.
- **Decided:** "high reputation" means the **Friendly tier (≥ 25, §8.2)** to buy specialties at all, and **Allied** gets a better price.
- **Decided:** tradesmen carry specialties once the strength threshold is met, whatever Ned's reputation. Killing one is therefore a way to get a specialty without the reputation. It's costly, since killing tradesmen hurts reputation a lot (§8.3), but it's an option for a desperate necromancer.

### 12.3 Automation

Over time, many resources can be gathered automatically, mainly by undead laborers (§10.4) and buildings. Gradually turning manual actions into automatic ones is the core of the incremental feel.

---

## 13. Progression: Two Skill Trees

There are **two** progression systems. One is permanent and one resets each run.

### 13.1 Design Intent

| | **The Tome** (permanent) | **Ned's Almanac** (resets) |
|---|---|---|
| Survives death? | **Yes** | **No** |
| Theme | Necromantic knowledge written into the book | Ned's mortal know-how as a farmer, learned during this one life |
| Purpose | Long-term power, unlocks, new content | Choices within a run, a different build each time |
| Currency | **Soul Ink** | **Crops Ned grew** (plus some gold and materials) |

*His body forgets when he dies, but the book remembers.*

### 13.2 The Tome (prestige / meta progression)

- After a run ends, Ned spends meta currency on **permanent** upgrades.
- **Currency, "Soul Ink":** earned from waves survived, souls harvested, undead raised and full years survived during the run (rates in §18). Banked when the run ends, including a run the player gives up.
- **Pages form a web.** Each page lists the pages it grows from; owning any one of them makes it available. Pages are only written between lives (after death), but the Tome can be read during a run.
- **First 12 pages (Milestone 4):** I. Stubborn Heart (+25 Ned HP), Tireless Flesh (+10 energy). II. Wider Dominion (+1 control), Dense Marrow (+30% undead HP), Grave Goods (start with 2 souls). III. Black Soil (+25% crop HP), The Quickening (20% chance of an extra growth stage). IV. Soft Words (25% smaller undead reputation losses), Ear to the Ground (always know the next matchup). V. Deep Well (+15 mana), Soul Siphon (+5 mana per soul), Long Reach (+3 soul harvest radius). Costs 4–10 Soul Ink.
- **(Proposal) Chapter structure:** the Tome is split into chapters, each a branch of the tree:

| Chapter | Example upgrades |
|---|---|
| **I. The Mortal Coil** (Ned himself) | +max energy, +Ned HP, cheaper actions |
| **II. The Restless Dead** (undead) | +control limit, new undead recipes, stronger base stats |
| **III. The Black Soil** (farming) | Field expansion (7×7 → 9×9 …), reagent crops, faster growth |
| **IV. Whispers** (information and diplomacy) | Better rumors, smaller reputation losses, more donation value |
| **V. Incantations** (spells & souls) | New spells, +max mana, faster mana regen, **mana per soul collected**, Ned's soul harvest radius, Soul Harvester buildings |
| **VI. The Final Rite** (endgame) | Requirements for becoming a Lich (§14.1) |

### 13.3 Ned's Almanac (run tree)

Ned's practical, mortal skills, such as farming tricks, survival instincts and haggling. Everything in it is **lost on death**. It gives a clear split: the Almanac is about Ned the **farmer**, and the Tome is about Ned the **necromancer**. That split reflects the game's central tension of a peasant becoming something he never wanted to be.

- **Currency: crops Ned grew.** Pages are paid mostly with harvested crops (some add gold or materials), so every crop is a choice between selling it, donating it and learning from it. (Replaces the earlier Know-How proposal.)
- **A web of pages:** learning a page makes the pages connected to it available. Branches link to each other further out, so a run can wander between them. Pages can be learned between waves only and take effect immediately (more max energy or HP also tops up the current value; tougher crops toughen crops already planted).
- **(Proposal) Branches:**

| Branch | Focus | Example nodes |
|---|---|---|
| **Green Thumb** | Crops | Tougher crops (more HP), +sell value, chance of a bonus harvest |
| **Elbow Grease** | Energy & actions | +max energy, cheaper till/sow/harvest |
| **Silver Tongue** | Towns & reputation | Better prices, more reputation per donation, extra rumor detail |
| **Thick Skin** | Ned during waves | +HP, faster movement, better attention-drawing |

- **Balance guardrail:** following Pillar 1, Almanac upgrades should make farming *better*, but never well enough that the player can skip necromancy. The biggest economic gains should come from the Tome and from undead.
- **First 12 pages (Milestone 4):** Green Thumb: Deep Furrows (+20 soil durability), Sturdy Stalks (+25% crop HP), Bumper Crop (25% chance of an extra crop). Elbow Grease: Quick Hoe (till −5 energy), Seed Drill (sow −5), Second Wind (+10 energy). Silver Tongue: Haggler (−10% town prices), Market Gardener (+15% crop sale prices), Light Pack (town trips −5 energy). Thick Skin: Tough Hide (+25 HP), Fleet Foot (+20% walking speed), Loud Voice (bigger, faster Shout). Costs 2–4 crops each.

---

## 14. Run Structure, Victory & Defeat

### 14.1 Victory: Become a Lich (main victory)

Ned becomes immortal and is no longer reluctant.
- Expected to take **many runs**, since Tome progress builds up across them.
- **Requirements:**
  1. Unlock **Chapter VI: The Final Rite** in the Tome (across runs).
  2. During a run, collect **phylactery components**: one rare item tied to each faction, which pushes the player to manage all four relationships (or loot them from tradesmen).
  3. Build the **Phylactery Altar** and start the ritual.
  4. **Survive the Final Siege:** one last all-out wave where **all four factions attack Ned at once**.
- **Victory cutscene:** Ned, now a lich, peacefully tends his farm with no one left to bother him.
- **[TBD]** Which items are the phylactery components, and how is each one obtained?

### 14.2 Victory: Diplomatic Victory

Ned keeps a **high reputation** with **one** faction while **all three others are destroyed** (§7.3).
- **(Proposal)** Required reputation: **Allied** (≥ 75).
- This turns the faction war into a strategy. Ned lets his chosen ally's troops get through to weaken its rivals while he deals with the rest.
- **(Proposal) Ending:** Ned becomes the official (and reluctant) Royal Gravekeeper of the winning faction.

### 14.3 Defeat

The run is lost if:
- **Ned dies**, or
- **the house is destroyed**.

### 14.4 Run Reset (in-fiction explanation)

When the run ends, the Tome pulls Ned's soul back to the **first spring**. He wakes up in the crumbling house as the salesman's cart rattles away, again. He keeps his Tome upgrades and loses everything else: field, crops, undead, resources, souls, reputation, faction strength and the Almanac.

### 14.5 Run Start State (Proposal)

- A 7×7 field (or larger with Tome upgrades), the house in the center, and a few tiles already tilled.
- A little gold and a handful of starter seeds (potatoes).
- No undead, no spells.
- All reputations at their starting values (§8.1).
- The first wave is always a small fight between Humans and Orcs, which works as a tutorial.

---

## 15. Controls, Camera & UI

### 15.1 Camera

- Fixed **top-down** 3D camera with a slight angle so the 3D models read well. **(Proposal)** Orthographic or low-FOV perspective. **[TBD]**
- The whole field and the ingresses are always visible. When the field expands, the camera zooms out.

### 15.2 Controls (Proposal)

| Context | Input |
|---|---|
| **Wave:** move Ned | WASD |
| **Wave:** draw attention | Space |
| **Wave:** cast spell | 1–5 to select, left click to target |
| **Wave:** command undead | Left click/drag to select, right click to move or attack |
| **Wave:** pause / speed | Esc / Tab (1×, 2×) |
| **Between waves:** pick a tile | Left click → radial or context action menu |
| **Between waves:** end season | Button |

**[TBD]** Should spells be cast while the game is paused or slowed (active pause) to make them easier to use?

### 15.2b Main Menu and Pause Menu (designer's request)

- **Main menu** (the game opens on it): **New Game**, **Load Game**, **Quit**. A line under the buttons describes the save ("Saved Tome: 3 pages written · 12 Soul Ink · 4 lives lived").
- **What's saved:** only the Tome (Soul Ink, written pages, lives lived). A life in progress isn't saved (designer's choice). **Load Game** starts a fresh life with the saved Tome's pages; it's greyed out when there's no save. The save is first written when Ned dies for the first time or writes a Tome page.
- **New Game** with a save shows a warning first: it says what will be lost and offers "Erase and Start Over" or "Keep My Progress" (Esc also keeps it). Confirming erases the saved Tome. Without a save it starts straight away.
- **Pause menu:** Esc, with nothing selected and no spell being aimed, pauses the game and opens **Resume / Main Menu / Quit Game**. It notes that leaving loses the current life and that its Soul Ink isn't banked. Esc or Resume closes it and puts the game back as it was (a game paused with P stays paused).

### 15.3 Key HUD Elements

- **Between waves:** energy bar, season and year, resource panel, rumor panel (next wave's factions), faction reputation summary, undead count vs. control limit.
- **During waves:** Ned's HP, souls collected this wave, mana, house HP, spell bar, warnings on crop tiles under threat, how many enemies are left.
- **Reputation screen:** the full 4×5 matrix with trend arrows.
- **Seasonal action panel** (Till / Sow / Harvest / Repair): shown only between waves. Hidden during waves.

### 15.4 Tile Hover Popup

When the mouse hovers over a tile, a small popup next to the cursor shows that tile's status. This is the long-term replacement for reading tile info from the bottom panel.

**Decided:**
- **No popup for empty wild land.** A wild tile with nothing on it shows nothing.
- Otherwise the popup shows:
  - the tile's **name** (Tilled Soil, Growing Crop, Ripe Crop, Ned's House, or a building's name);
  - **health**, if the tile has any (tilled soil, crops, the house, buildings);
  - the **crop's name**, if one is planted;
  - **items on the tile**, such as bones and tradesman goods.
- A wild tile that has bones on it **does** get a popup, listing the items.
- **The popup works during waves too.** It's useful for checking how close a crop is to being trampled. During waves it shows status only, never actions.
- **It also shows growth progress** (e.g. "Potato, growing 1/2") and the crop's value when ripe.
- **The bottom panel shrinks to just the actions** for the selected tile once the popup exists.

**(Proposal)** Health shows as a small bar plus numbers, using the same colors as the HUD health bars.

---

## 16. Art, Audio & Tone

### 16.1 Art

- **3D models made in Blender.**
- **(Proposal) Style:** stylized and low-poly with chunky, toy-like proportions and bright colors. Undead are a sickly green-purple palette that stands out from the faction colors.
- **(Proposal) Faction color coding** for readability: Humans blue/gold, Elves green/silver, Dwarves red/bronze, Orcs ochre/brown.
- Every unit must be easy to recognize from the top-down camera. Silhouettes and color matter more than detail.

### 16.2 Audio (Proposal)

- Music that changes with the phase: calm folk music between waves, energetic battle music during waves.
- Comic sound effects (bones clattering, Ned's reluctant groans).

### 16.3 Tone

A comedy with dark satirical elements, lighthearted overall. Targets of the satire include war profiteering, real estate scams, bureaucracy, and how ridiculous centuries-long grudges are.

---

## 17. Open Questions

Grouped by how much they affect the rest of the design.

**Resolved in v0.2:** run tree theme (Ned's Almanac), what souls are for, the Crypt, the Dwarf reputation rule, Lich victory and its ending, the run reset, faction strength spending, undead raids, the energy design intent.

**Resolved in v0.3:** spells cost mana (refills each wave, slow regen, Tome mana-per-soul upgrade), tradesmen give both strength and reputation, unpaid upkeep → dormant + damage each season, random wave pairing allows recovery, donations add strength, strength-gated town goods.

**Resolved in v0.4 (Milestone 1 playtesting):** trample damage is per second; destroyed crops and fields revert to wild ground (no "ruined crop" state, no clearing action); bones never decay; repairing costs 10 energy, free for fields, materials for the house and buildings (§5.5); tile hover popup contents (§15.4).

**Resolved in v0.5:** field repair restores full durability; only damaged tiles can be repaired; the house repairs in fixed chunks, with upgrades for more HP and lower cost; buildings repair with their own materials; Bone Renovations (self-repair for souls); every common material is sold by two non-rival factions (§12.2); the popup works during waves, shows growth and value, and replaces the bottom panel's tile info.

**Resolved in v0.6:** all Bone Renovation rules (stages, skipped repair when souls run out, no souls spent at full health, a bony house costs reputation, separate from tiers, Dark Manor needs all four); each faction has a specialty material that needs both strength and high reputation; house repairs can use wood or thatch, with thatch repairing half as much.

**High impact**
1. Spend-share curve and strength growth (§7.2). Tradesmen now make strength grow on average, but factions still fall to the escape spiral. **Designer's call:** soften escapes (e.g. drain 50% of the troop's cost), raise the trade gain, or leave it.
2. Faction destruction threshold (§7.3).
3. (Resolved in Milestone 3: neutral troops only fight undead that attack them; hostile troops target undead.)
4. Can hostile factions send forces outside the normal two-faction pairing (§6.1)?
5. (Proposal built in Milestone 5: a soft rest, ×0.25 weight after 2 waves in a row, and ×0.4 for repeating last wave's matchup, §6.1.)

**Medium impact**
6. Which goods unlock at which strength thresholds, per faction (§5.4, §7.2)?
7. When does Send Raid unlock, and how much strength do raiders remove (§7.4)?
8. (Proposal built in Milestone 5: the oldest building is paid first.)
9. Phylactery components and how each one is obtained (§14.1).
10. (Resolved in Milestone 5: errands from their own road to another faction's road, fleeing from fighting, §6.3.)
11. (Proposal built in Milestone 5: only troops; civilians still on the field are waved through, §6.7.)
12. Crops and season changes, and whether unharvested crops go bad (§9.1–9.2).
13. (For now, by where they're posted: Tillers till and Ghoul Gatherers harvest the nearest tile to their post.)
14. Does unused energy carry over (§5.1)?
15. Is reputation symmetric (§8.1)?
16. Disdain values for Humans, Elves and Orcs (§8.3).
17. (Resolved in Milestone 4: the Almanac is a web of pages bought with crops, §13.3.)
18. House repair amounts (§5.5). Proposal: 2 material per repair; wood restores 100 HP, thatch 50 HP.
19. (Resolved: specialty materials need Friendly to buy, with an Allied discount; tradesmen carry them regardless of reputation.)

**Low impact / later**
20. Active pause for spells (§15.2)?
21. The salesman's role in the story (§2.3).
22. Multi-tile buildings (§11).
23. Ability to steer which egress survivors leave through (deliberately postponed).
24. Specialty materials: final names, strength thresholds, and what they're used for (§12.2).

---

## 18. Tuning Parameters

Every number here is a placeholder to tune in playtesting. In the implementation, they should all live in data files, not code (§19).

| Parameter | Starting value |
|---|---|
| Starting field size | 7×7 |
| Starting energy per season | 30 |
| Action cost (all) | 10 |
| Faction strength growth per wave | +10% compounding |
| Strength spend share vs. reputation | (P) rep −100 → 50%, rep 0 → 10%, rep ≥ +50 → 0% |
| Troop strength costs | (P) Militia 1, Footman 3, Knight 10 |
| Dwarf rep loss per visible undead | −1 (non-dwarf), −2 (dwarf) |
| Soul cost per summon | (P) 1–2 |
| Starting max mana | **[TBD]** |
| Mana regen during wave | Slow: **[TBD]** (P: ~1 per 3 sec) |
| Mana per soul (Tome upgrade) | 5 (Soul Siphon) |
| Soul Ink per wave / soul / undead raised / full year | 1 / 1 / 2 / 3 |
| Tome page cost | 4–10 Soul Ink |
| Almanac page cost | 2–4 harvested crops (some add gold) |
| Dormant building damage per season | Small: **[TBD]** (P: 10% max HP) |
| Strength gained per donation | **[TBD]** (P: proportional to gold value) |
| Factions per wave | 2 |
| Reputation range | −100 to +100 |
| Hostile threshold | −50 |
| Starting rival reputation (H↔O, E↔D) | −40 |
| Starting other-pair reputation | −10 |
| Starting reputation toward Ned | 0 |
| Starting control limit | **[TBD]** (P: 3) |
| Ned starting HP | 100 |
| House starting HP | 500 |
| Crop HP per type | Potato 60, Carrot 40, Wheat 30, Pumpkin 20, Moonmelon 30, Fire Pepper 30, Stonecap 50, Winter Kale 50 |
| Tilled soil durability | 40 |
| Trample damage per second | Human Militia 1.5, Orc Grunt 2.0 |
| Tile damage per hit landed | 1.5 |
| Collateral splash | 50% of the hit's damage, within 1.3 units |
| Repair cost | 10 energy. Fields: no materials, and the same energy as tilling (so Quick Hoe makes them cheaper too). House: (P) 2 wood or 2 thatch |
| House HP restored per repair | (P) Wood 100 (20% of max), thatch 50 (always half of wood). Upgradable |
| Field repair | Restores full durability |
| Bone Renovation auto-repair per wave | (P) +15 / +25 / +40 / +60 HP for 1 / 2 / 3 / 4 souls |
| Bone Renovation thorns | (P) 2 / 3 / 4 / 6 damage to a troop per strike on the house |
| Troop goods drop | 1 pick per fallen troop: a material or seed its town sells, or 1–3 gold (gold is as likely as any one item: 1 in 5 for the shipped factions) |
| Boulders and logs | (P) Boulder 150 HP → 3 stone, log 70 HP → 2 wood; a Clear deals 40 damage |
| Tradesmen | (P) 75% chance per fighting faction, a second at 90+ strength; +6 strength to each town and +4 reputation each way when one gets through |
| Citizens per wave | (P) 0–2 |
| Killing a tradesman / citizen (Ned's side) | (P) −15 / −12 reputation |
| Soul upkeep | (P) Spirit Lantern 1, Ossuary 1 per season; dormant buildings lose 10% max HP per season |
| Spell mana costs | (P) Fear 15, Raise Corpse 15, Bone Wall 20, Wither 20, Corpse Explosion 15 |

---

## 19. Technical Architecture (Godot)

**(Proposal)**: a starting point to plan implementation with Claude Code.

### 19.1 Principles

- **Data-driven.** Crops, units, undead, buildings, spells, factions and upgrade nodes are all custom `Resource` types (`.tres`), so content and tuning can change without touching code.
- **Separate simulation from presentation.** Game state (grid, reputation, strength) lives in plain GDScript classes, and scenes display it. This makes save/load and testing easier.
- **Separate run state from meta state** from the start. That split is what makes the prestige reset work.

### 19.2 Key Systems

| System | Notes |
|---|---|
| `GameState` (autoload) | The current run: field grid, resources, energy, season, undead roster, run tree |
| `MetaProgress` | Tome unlocks, Soul Ink, statistics. Held by the `GameState` autoload, saved to `user://tome.json`, survives resets |
| `EventBus` (autoload) | Signals such as `unit_died`, `wave_ended`, `reputation_changed` |
| `FactionManager` | Strength, the reputation matrix, wave composition, spawn budgets |
| `Field` / `Tile` | Grid logic, tile states, loot on tiles. 3D display through `GridMap` or tile scenes |
| `WaveDirector` | Spawning groups, tracking active units, detecting wave end, running the resolution steps (§6.8) |
| `Unit` base scene | Shared by troops, undead, citizens and Ned. Uses a state machine (Move, Engage, Attack, Flee, Dead) |
| Navigation | `NavigationRegion3D` + `NavigationAgent3D`. Rebake when structures change (cheap on a small grid). Crops don't block navigation |
| Combat | Hitboxes and hurtboxes using `Area3D`, which also handles accidental structure damage |
| `SaveSystem` | Run save + meta save in `user://` |

### 19.3 Content Resource Types

`CropData`, `UnitData`, `UndeadRecipe`, `BuildingData`, `SpellData`, `FactionData`, `UpgradeNode` (shared by both trees), `TownInventory`.

---

## 20. Development Roadmap & MVP Scope

Use grey-box art (primitive shapes, flat colors) until the core loop is fun. Do the Blender art after that.

### Milestone 0: Field & Season (prototype) ✅ Done (2026-11-28)
- 7×7 grid, house, Ned moves around.
- Till / Sow / Harvest with energy, ending the season, season cycle, crop growth.

### Milestone 1: The Wave ✅ Done (2026-11-28)

Decisions made while building it (all tunable in `data/`):
- Troops ignore Ned for now (reputation arrives in Milestone 2), but hits splash onto anything within 1.3 units, so Ned standing in a fight gets hurt. Splash also damages the house and the crop under the target.
- Trample damage is per second spent on a worked tile (Militia 1.5/s, Orc Grunts 2/s), plus 1.5 per hit landed on a tile. Crop HP was doubled after playtesting (potato 60, carrot 40, ...).
- Tilled soil has its own durability (40). When tilled soil or a crop reaches 0, the tile reverts to **wild ground** and the crop is lost; it must be tilled again. (Replaces the earlier "ruined crop" state.) Bones on the tile stay put.
- Troops chasing an enemy on the far side of the house pathfind around it instead of pushing into the wall.
- Ned heals fully between waves; the house does not. It needs repairs (§5.5, planned for Milestone 2).
- Bones never decay. Harvest collects bones from any tile, even one with a growing crop, without disturbing the crop.
- Each wave picks a side of the house that most troops go around (75%), so the armies meet head-on and different fields get trampled from wave to wave.
- Speed controls: Tab cycles 1×/2×/3×, P pauses.
- Game over shows a restart screen. The Tome reset loop comes in Milestone 4.
- Two factions (Humans vs Orcs) spawn, path to the opposite egress, and fight.
- Trampling damages crops, bones drop on tiles, wave end detection.
- Ned can take damage; the house can take damage; lose condition.

### Milestone 2: Town & Reputation ✅ Done (2026-11-28)

Decisions made while building it (all tunable in `data/game_config.tres` and the faction/unit/item files):
- **All four factions field troops now** (pulled forward from Milestone 5): Elf Wardens (fast, fragile) and Dwarf Axemen (slow, tough) join Human Militia and Orc Grunts. Troop strength costs: Militia 2, Warden 2, Grunt 3, Axeman 3.
- **Tradesmen and citizens stay in Milestone 5.** To stop faction-to-faction reputation from only ever going down, grudges drift 5% back toward their starting values after each wave (§8.4).
- **Wave pairing:** weight = 1 + (mutual hatred / 20), so starting rivals (-40) are twice as likely as other pairs (-10). The first wave is always Humans vs Orcs.
- **Spending:** share = 10% at 0 reputation, rising to 50% at -100, falling to 0% at +50. A faction that wants to fight always sends at least one troop. Capped at 15 per side.
- **Escapes:** each troop that leaves through a faction's road costs that faction its strength cost and 2 reputation toward the attacker.
- **Destruction:** a faction falls when its strength drops below one troop's cost. Its road is labelled "RUINS" and its market closes.
- **Prices by standing:** buy ×0.8 Allied, ×0.9 Friendly, ×1.0 Neutral, ×1.25 Wary. Sell ×1.2 / ×1.1 / ×1.0 / ×0.85. A town pays 60% for crops it grows itself.
- **Donations:** +1 reputation per 5 gold of value (half for goods the town makes), +0.5 strength per gold, and the town's rival loses half the reputation gained. Towns refuse bones.
- **Selling:** +1 reputation per 20 gold earned.
- **Hostile behavior:** Hostile troops (red plume) target Ned when he's within aggression range and raid the house for 5 seconds before marching on. Bypasses the usual collateral-only damage.
- **Repairs:** fields restore fully for 10 energy; the house takes 2 wood (+100 HP) or 2 thatch (+50 HP). Ned repairs the house from its front door.
- **UI pass:** the HUD is now `scenes/ui/hud.tscn` with a shared `ui/theme.tres`. New scenes: tile hover popup, town screen (town picker + Buy / Sell / Donate / Rumors tabs), factions panel (F).
- **Starting gold** raised from 0 to 15.
- **Walkable area:** units may only walk on the field and the four roads. Troops always march onto the field before heading for a neighbouring faction's road; before this fix, they cut across the open ground at the corners.

Original scope:
- Town screen: buy, sell, donate, rumors.
- Faction strength: compounding growth, spending based on reputation, troop costs, egress effects.
- Ned's reputation + Hostile behavior.
- **Repair action (§5.5):** free field repairs, and house repairs paid in wood. Wood comes from the Elven market, so this lands alongside the towns.
- **UI pass:**
  - Move the HUD from code into editable Godot scenes.
  - Add the **tile hover popup** (§15.4).
  - Add the town and reputation screens.

### Milestone 3: Necromancy ✅ Done (2026-11-28)

Decisions made while building it (all tunable in `data/`):
- **Undead roster:** Skeleton Footman (1 soul + 3 human bones), Skeleton Brute (1 soul + 3 orc bones), Skeleton Shieldbearer (1 soul + 3 dwarf bones, a tank), and the Zombie Tiller laborer (1 soul + 2 bones of any race, using the biggest pile first). Body parts (flesh) aren't in yet, so the zombie uses bones. Elf bones have no recipe yet (the archer needs ranged combat).
- **Control limit 3,** each undead costs 1. Summoning costs 10 energy and happens on the selected tile, which becomes the undead's **post**.
- **Posts:** combat undead attack any troop within their guard radius (4–5 units) of their post, chase up to 1.6× that far, then return. Re-posting is free but only between waves (Undead panel, U).
- **Neutral troops only fight undead that attack them;** hostile troops target undead on purpose (resolves an open question in §10.6).
- **Undead heal fully between waves.** A destroyed undead is gone for good and drops 1 bone of its race.
- **Laborers shelter in the house during waves.** The Zombie Tiller tills the nearest wild tile to its post at the start of each season (resolves "how do laborers get instructions" for now: by where they're posted).
- **Reputation:** factions in a wave lose reputation for each visible combat undead when the wave starts (Humans/Elves -2, Orcs -0.5, Dwarves -1 or -2 per undead dwarf). This can tip them into hostility that same wave. Each troop killed by an undead costs 2 more with its faction. Laborers and Crypt-hidden undead aren't seen.
- **Souls:** 1 per troop that dies within 6 units of Ned (a purple wisp flies to him).
- **Mana:** 30, refills at wave start, regenerates 0.33/s.
- **Ned's abilities:** **Shout** (Space, 10 s cooldown) makes troops within 8 units turn on Ned for 4 s. **Fear** (Q, 15 mana) makes troops within 5 units of the cursor flee for 3 s.
- **Buildings (first pass):** Build action (10 energy + materials). **Crypt:** 4 stone + 2 wood, 200 HP, hides 3 undead. Buildings block paths, take collateral damage, collapse to wild ground at 0 HP (Crypt occupants stumble out), and repair fully for half their build materials. Soul upkeep for necromantic buildings isn't in yet.
- **UI:** Sow, Repair (house), Build and Summon open a choice menu; the old dropdown is gone. Keys 1–6 for the six actions. A Souls/Undead line and a Mana bar (waves only) in the status panel. The hover popup shows buildings and posted undead.

Original scope:
- Summoning 2–3 undead types, control limit, persistence between waves.
- First laborer (Zombie Tiller).
- Soul harvesting around Ned, souls as a summoning cost.
- Ned's attention ability + one spell.
- Crypt (hiding undead) + visible-undead reputation penalties.

### Milestone 4: The Run Loop ✅ Done (2026-11-29)

Decisions made while building it (all tunable in `data/`):
- **One page type for both trees** (`UpgradeNode`, in `data/tome/` and `data/almanac/`). A page's effects add to settings in the run's own copy of `GameConfig`, so a new upgrade usually needs no new code. New settings for upgrades: crop HP and sale multipliers, bonus harvest and growth chances, buy price multiplier, undead HP and disdain multipliers, mana per soul, starting souls, Ned's speed, and "rumors known at season start".
- **Soul Ink:** 1 per wave survived, 1 per soul harvested, 2 per undead raised, 3 per full year. The run-over screen shows the breakdown.
- **Run end flow:** Game Over → Open the Tome → write pages → Wake Up (a new run in the first spring, with the Tome's pages applied). The opening banner counts Ned's lives.
- **Giving up:** "Let the Tome take me" in the Tome (K), between waves only, with a confirmation click. It still pays Soul Ink.
- **Saving:** only the Tome is saved (`user://tome.json`). A run in progress is lost on quit. Debug runs (any command-line flag) use a throwaway `user://debug_tome.json` so they never touch the real save.
- **The Almanac (L)** opens between waves only. The Tome can be read during a season but not during a wave.
- Ned's Almanac currency is crops, not Know-How (see §13.3).

Original scope:
- Run end → Soul Ink → Tome screen with about 10 nodes → reset.
- First version of Ned's Almanac.
- **This is the first point where the whole loop can be played. Playtest heavily here.**

### Milestone 5: Vertical Slice ✅ Done (2026-11-29)

Decided with the designer at the start:
- **Citizens** cross the field on errands and run from fighting (§6.3).
- **Buildings:** Fence, Scarecrow, Bone Spike Trap, Spirit Lantern, Ossuary, and the Bone Renovations.
- **Spells:** Raise Corpse, Bone Wall, Wither and Corpse Explosion join Fear.
- **No art pass this milestone** (the designer chose to skip it for now); everything stays grey-box.

Decisions made while building it (all tunable in `data/`; proposals until the designer reviews them):
- **Tradesmen (Proposal numbers):** each fighting faction has a 75% chance to send one tradesman (a second at 90+ strength) to a third faction's road, friendlier towns more often. If he gets through, both towns gain 6 strength and like each other 4 more. Killed, he drops 2 of his town's common materials (plus its specialty once the town has 90 strength, whatever Ned's reputation), his bones and his soul.
- **Citizens:** 0–2 per wave, from any living faction to another faction's road. Their souls are worth 2. Nobody targets civilians on purpose, but stray blows (collateral splash) and Ned's area spells hit them.
- **Who's to blame:** killing a tradesman costs 15 reputation and a citizen 12, but only if Ned's side did it (his undead, spells or traps). Troops killed by Ned's spells or traps now cost the same small reputation as undead kills.
- **Unlocks:** a Tome page's id doubles as an unlock. Buildings, undead and spells name the page that teaches them (`unlock_id`). Known from the start: Fear, Raise Corpse, the Skeleton Archer, Fence, Scarecrow, Bone Spike Trap, Crypt, and the first two Bone Renovations. **Eight new Tome pages (20 in total):** I. Ossuary Walls, Living Timbers (renovations 3–4); II. Ossuary Plans, Ghoulish Help (Ghoul Gatherer); V. Lantern of Souls, Withering Word, Bone Mason, Grave Gas (Corpse Explosion).
- **Undead:** Skeleton Archer (1 soul + 3 elf bones, shoots from 6 units away: elf bones finally have a use), Ghoul Gatherer (laborer: harvests the nearest ripe crop, or else a pile of loot, every season), and the Risen Corpse (only from the spell).
- **Buildings:**
  - Fence: 2 wood. It blocks the tile.
  - Scarecrow: 2 thatch + 1 wood. Marching troops passing within 5 units stop to thrash it for 3 seconds.
  - Bone Spike Trap: 2 metal + 3 bones. Troops walk over it. It deals 8 damage per second, wears down as it works, and turns the troops it hurts hostile to Ned for the rest of the wave (§6.4).
  - Spirit Lantern: 2 metal + 1 wood + 1 soul. It harvests souls within 6 units. Upkeep 1 soul.
  - Ossuary: 3 stone + 6 bones. +2 control. Upkeep 1 soul.
- **Upkeep:** paid at the start of each season, oldest building first. An unpaid building goes dormant (no effect, a "dormant" label) and loses 10% max HP per season until paid; at 0 it falls apart.
- **Bone Renovations:** built on the house with the Build action. Stage costs:
  - Stage 1: 4 bones + 1 wood + 1 soul.
  - Stage 2: 6 bones + 2 thatch + 1 soul.
  - Stage 3: 10 bones + 2 stone + 2 souls.
  - Stage 4: 12 bones + 2 wood + 3 souls, and +100 max house HP.

  The repair amounts are the table's (§11.1). Each stage counts as one visible undead (of the bones used) when armies arrive.
- **Spells:**
  - **How to cast:** during a wave the number keys 1–5 cast at the cursor. Clicking a spell button aims it; the next left-click casts, and right-click or Esc cancels. Q still casts Fear.
  - **Raise Corpse:** a fresh corpse within 3 units gets up as a temporary zombie for the rest of the wave, then falls back into its bones.
  - **Bone Wall:** blocks one tile for 12 seconds and protects what's on it.
  - **Wither:** a 3.5-unit patch for 6 seconds, 4 damage per second, half speed.
  - **Corpse Explosion:** 25 damage within 3 units of a corpse. Wither and Corpse Explosion hurt everyone living in the area, civilians included.
- **Road safety:** nothing that blocks movement (buildings, Bone Walls) may stand where a road meets the field, or cut the roads off from each other. Before this, a Crypt on a road tile could trap an army forever.
- **Smarter pairing:** see §6.1. Peaceful pairs no longer produce empty waves.
- **Faction strength:** tradesmen make strength grow, but factions still fall to the escape spiral (simulation results in §7.2). Not changed; the designer's call.
- **UI:** a spell bar replaces the action bar during waves. On the house, the Build menu shows the Bone Renovations, and locked items name the Tome page that teaches them. The tile popup explains dormant buildings, renovations and Bone Walls. With six columns, the Tome's page buttons narrow to fit.

Original scope:
- All 4 factions, tradesmen and citizens.
- About 6 crops, about 6 undead, about 6 buildings, about 4 spells.
- Faction-to-faction reputation and smarter wave pairing.
- First art pass for one faction plus Ned. (Skipped for now at the designer's request.)

### After Milestone 5: playtest changes ✅ Done (2026-11-29)

Asked for by the designer after playtesting:
- **Troops drop goods.** Basic materials were too slow and expensive to come by, so every fallen troop now drops 1 of its town's goods next to its bones: a common material or a seed that town sells (§6.3).
- **Boulders and logs.** Hiding crops in the corners was too easy, so each corner starts with a boulder and the tiles beside it with logs (§4.5). Designer's choice: Ned can clear them himself as well as fighting breaking them.

Decisions made while building it (proposals until the designer reviews them):
- **Troop drops:** each item is picked evenly from everything the town sells except its specialty (two materials and two seeds for each shipped faction). Seeds lying on a tile go into Ned's seed bag when he harvests it. Risen Corpses and civilians don't drop goods (tradesmen keep their own goods, §6.3). The number is `troop_goods_drop` in the config.
- **Clearing** uses the Repair action and key (4), relabelled "Clear" on an obstacle: 10 energy, no materials, 40 damage. Numbers: log 70 HP and 2 wood, boulder 150 HP and 3 stone. A broken obstacle's goods land on its tile like any loot.
- **Ned works blocked tiles from beside them.** Before this, Ned couldn't walk onto a Fence, Crypt or other blocking building, so repairing one from the game didn't work at all (only the tests did it directly). Now he walks to the nearest open tile next to it, diagonals included. That matters for a corner boulder, whose two side tiles are both logs.
- The end-of-wave summary says how many bones and goods the fallen left, and the harvest message names what was picked up ("2 orc bones, 1 wood, 1 carrot seeds").
- Obstacles come from the config (`corner_obstacle`, `corner_side_obstacle`; empty = none), so a bigger field later still gets them on its corners.

Second round of requests:
- **Field repairs follow the tilling cost.** Repairing a field (tilled soil or a crop) now costs the same energy as tilling, so Quick Hoe (−5 till cost) makes field repairs 5 cheaper too. House and building repairs, and clearing boulders and logs, keep the normal repair cost.
- **House thorns.** Each Bone Renovation stage gives the house thorns: a troop that strikes it takes 2 / 3 / 4 / 6 damage per hit (§11.1). A raid lasts 5 seconds at about 1 hit a second, so a fully renovated house deals about 30 damage to each raider, enough to kill a militiaman. Only direct strikes count, not splash from fights nearby. A troop killed by thorns counts as killed by Ned, like his traps: a small reputation loss, and its soul can be harvested. The tile popup and the renovation descriptions show the thorns. Setting: `thorns_damage` on each renovation's `.tres`.
- **Troops can drop gold.** A purse of 1–3 gold joins the random pick, as likely as any one material or seed (1 in 5 for the shipped factions, which sell 2 materials and 2 seeds). It lies on the tile like other loot and goes into Ned's purse when he harvests it. Settings: `troop_gold_min`, `troop_gold_max` (0 = off). The end-of-wave summary lists gold separately.
- **The Build menu always opens where something could go:** on open ground (wild or empty tilled soil) and on the house. Buildings Ned can't afford yet are listed greyed out with their costs, so the player can plan. The button is still off on crops, buildings, tiles with undead posted on them, and during waves.

### Main Menu ✅ Done (2026-11-29)

- A main menu (New Game / Load Game / Quit), a warning before New Game erases a save, and an Esc pause menu (Resume / Main Menu / Quit Game). Details in §15.2b.
- Designer's choices: Load restores the Tome only (no saving of a life in progress), and the way back to the menu is the Esc pause menu.
- **(Proposal)** wording: the warning lists what will be lost; its buttons are "Erase and Start Over" and "Keep My Progress".
- Debug runs (smoke test, demos) skip the menu and go straight to the field, using their own throwaway save as before.

### Later
- Diplomatic victory, faction destruction.
- Lich victory and the Final Siege.
- Field expansion, reagents, the full Tome.
- Opening cutscene, endings, audio, Steam integration (achievements, cloud saves).
