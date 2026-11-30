# Ned the Reluctant Necromancer

An incremental / tower-defense / farming-sim game in Godot 4.7, PC (Steam), comedy tone. Ned farms a
7×7 field that sits where four warring factions' roads meet (North Humans, East Elves, South Orcs,
West Dwarves). Seasons alternate with real-time waves in which two factions march across the field and
fight. Ned grows crops, trades with the towns, raises undead from the bones left behind, and resets
through a prestige loop (the Tome). The team is the designer (solo) plus Claude Code.

## Read first

- **`docs/GDD.md` is the source of truth** for design. Read the relevant sections before you build anything.
  - Unmarked text = the designer's decision. **(Proposal)** = Claude's suggestion, not yet approved.
    **[TBD]** = an open question (collected in §17).
  - §18 lists the tuning parameters. §19 is the architecture. **§20 is the roadmap and milestone status.**
    Each finished milestone lists the decisions made while building it.
- Don't silently change decided design. If something seems wrong, raise it with the designer.

## Current status (keep this section up to date)

- **Done:** Milestones 0 (field & season), 1 (the wave), 2 (town & reputation), 3 (necromancy),
  4 (the run loop: Soul Ink, the Tome, Ned's Almanac, reset, giving up), 5 (vertical slice:
  tradesmen and citizens, 5 new buildings plus Bone Renovations, Skeleton Archer and Ghoul Gatherer,
  4 new spells and a spell bar, Tome-page unlocks, smarter wave pairing). Details are in GDD §20.
  Milestone 5's art pass was skipped at the designer's request (still grey-box).
  After playtesting: fallen troops drop 1 of their town's goods (material, seed or 1-3 gold), and each
  corner starts with a boulder with logs beside it, which Ned can Clear (GDD §4.5, §20). Field
  repairs cost the same as tilling, and the Build menu opens even when nothing is affordable. Bone Renovations give
  the house thorns (damage back to troops that strike it).
- **Next:** playtest feedback on Milestone 5, then the "Later" list in GDD §20 (diplomatic victory
  and faction destruction, Lich victory, field expansion, reagents...). Ask the designer what's next.
- **Waiting on the designer:** faction strength balance. The designer wants factions to *grow
  stronger* over a run. Tradesmen now make average strength rise, but 2-3 of 4 factions still fall
  by wave 40 to the escape spiral. Options: escapes drain 50% of the troop's cost, a bigger trade
  gain, or leave it. Findings in GDD §7.2; tuning tool `tests/sim_faction_economy.gd`.
- **Known gaps and tuning notes:**
  - No body parts (flesh) yet.
  - No Send Raid action yet, no hostile punitive forces outside the pairing (GDD §6.1, §7.4).
  - Hostile troops targeting Ned is harsh: an idle Ned dies quickly.
  - Undead look small on screen.

## Working with the designer

- The designer reviews each milestone, playtests it, and then gives feedback or says "move on to the
  next milestone." Work one milestone at a time.
- **Never commit or push.** The designer commits and pushes to GitHub themselves.
- Ask before making design decisions that aren't in the GDD. When you have to choose a sensible
  default to keep moving, record it as a decision in the milestone's section of §20. Mark it
  (Proposal) if the designer hasn't seen it yet.
- When a milestone is finished:
  1. Run the unit tests and the smoke test, and check screenshots.
  2. Mark the milestone ✅ in GDD §20 and list its decisions.
  3. Bump the GDD version line.
  4. Update "Current status" above.
  5. Give a plain-language summary: what was added, the test results, and things worth knowing.
- Explain things in plain language. The designer is learning as they go.

## Layout

```
Ned The Reluctant Necromancer/          ← workspace root (git repo), run commands from here
├── CLAUDE.md, .gitignore
├── docs/GDD.md
├── Godot_v4.7.2-stable_win64_console.exe   (git-ignored; use the console build for CLI runs)
└── ned-the-reluctant-necromancer/          ← the Godot project (res://)
    ├── project.godot        main scene res://scenes/main_menu.tscn (the game is main.tscn), autoload GameState, layout designed at 1280×720,
    │                        window opens maximized at 1920×1080 (stretch scales the UI up 1.5×)
    ├── data/                .tres content: crops, units (troops, tradesmen, citizens), undead,
    │                        factions, items, buildings (incl. Bone Renovations and the
    │                        boulder/log obstacles), spells,
    │                        tome/ and almanac/ (skill-web pages), game_config.tres
    ├── scripts/core/        pure logic, no nodes (RunState, FieldModel, TileModel, FieldNav,
    │                        FactionLedger, Market, Items, UndeadRecord, Seasons, MetaProgress)
    ├── scripts/data/        Resource classes (CropData, UnitData, UndeadData, FactionData, ItemData,
    │                        BuildingData, SpellData, UpgradeNode, GameConfig, ResourceDirectory)
    ├── scripts/field/       field and tile visuals
    ├── scripts/units/       FieldUnit base, Undead, UnitVisual (grey-box bodies and animations)
    ├── scripts/wave/        Troop, Civilian (tradesmen/citizens), WaveDirector (spawning, targeting,
    │                        combat, routing, traps, scarecrows, lanterns, spells)
    ├── scripts/ned/         Ned (player character)
    ├── scripts/ui/          HUD and panel scripts; scenes are in scenes/ui/, theme in ui/theme.tres
    ├── scripts/main.gd      wires everything together, handles input, debug flags and the smoke test
    └── tests/               test_run_state.gd (unit tests), sim_faction_economy.gd (tuning tool)
```

## Architecture rules

- **Data-driven.** Content and tuning values live in `.tres` files under `data/`, not in code. Each
  data type has a static `load_all()` built on `ResourceDirectory.load_all`. New tuning values go in
  `GameConfig` (`data/game_config.tres`), in the right `@export_group`.
- **Simulation is separate from presentation.** `RunState` (in `scripts/core/`) owns all game state
  and rules. It changes state through `check_action` and `perform_action`, and emits signals
  (`tile_changed`, `energy_changed`, `undead_changed`, ...). Views listen to those signals. Core
  classes have no nodes, so they can be tested headless.
- **The `GameState` autoload** holds the current `RunState` (`GameState.run`) and the Tome
  (`GameState.meta`, a `MetaProgress`, saved as JSON to `user://tome.json`). Each new run gets its
  own copy of `GameConfig` with the Tome's pages applied; Almanac pages change that copy during the
  run. Never modify the loaded `game_config.tres` resource itself.
- **Upgrades are data.** A Tome or Almanac page (`UpgradeNode`) lists `effects`: GameConfig property
  names and amounts to add. To add an upgrade, add a GameConfig setting (if none fits), make sure the
  game reads it from `run.config`, and add a `.tres` page. `requires` means "available once ANY of
  these is owned".
- **Unlocks are page ids.** Applying a page adds its id to `config.unlocks`. A building, undead or
  spell with `unlock_id` = that page id becomes available (`RunState.is_unlocked`). Empty = known
  from the start.
- **Spells** are `SpellData` (numbers in `data/spells/`); what each one does is coded by id in
  `WaveDirector.cast_spell`. RunState checks and pays (`check_spell`, `cast_spell`).
- **Obstacles** (boulder, fallen log) are `BuildingData` with `obstacle = true`: placed at run start
  from `corner_obstacle`/`corner_side_obstacle`, never in the Build menu, cleared with the Repair
  action, and they drop `clear_drops` when they break. Ned works any blocking tile from beside it.
- **Loot can hold seeds:** a loot key that's a crop id is a seed; harvesting it fills `run.seeds`.
  Show loot names with `RunState.loot_name`.
- **Road safety:** anything that blocks movement may not stand on a road mouth or cut the roads off
  from each other (`FieldModel.roads_stay_connected`), or troops get stuck and the wave never ends.
- **Main menu:** the game starts on `scenes/main_menu.tscn` (`scripts/ui/main_menu.gd`). Only the Tome is
  saved: New Game calls `GameState.new_game()` (wipes it), Load calls `GameState.load_game()`. Any
  command-line user arg skips the menu except `--menu`, `--menu-warning`, `--menu-test`.
- **Debug runs never touch the real save:** any command-line user arg (`-- --smoke-test`, demos)
  makes GameState use a wiped `user://debug_tome.json`.
- **Process modes:** Main and the HUD use `PROCESS_MODE_ALWAYS`. The field, Ned and WaveDirector are
  pausable.
- **UI** is built in `.tscn` scenes using `%UniqueName` references and the shared `ui/theme.tres`.
  Choice menus use PopupMenu.
- **Navigation** is `FieldNav`, not Godot's NavigationServer:
  - AStarGrid2D over the tiles, then string-pulled.
  - Units may only walk on the field and the four road strips.
  - `TILE_SIZE` is 4 world units.
  - Call `sync_tile` when a tile's blocking state changes.

## GDScript conventions and gotchas

- Use typed GDScript everywhere.
- `var x := <Variant expression>` (a dictionary lookup, `max()`, an untyped array element) fails to
  infer a type. Write the type out: `var cost: int = d[k]`.
- `a == b as T` is a precedence error. Cast into a typed local first.
- An untyped `[]` can't be assigned to a typed array variable. Declare the typed array, then append.
- In format strings, a literal percent sign is written `%%`.
- Never assign a coroutine's result when you don't need it (it's a parse error).

## Commands (run from the workspace root, always with a timeout)

```bash
GODOT=./Godot_v4.7.2-stable_win64_console.exe
P=ned-the-reluctant-necromancer

# Re-import after adding new resources or scripts (registers class_names)
timeout 120 $GODOT --headless --path $P --import

# Unit tests: must end with "ALL TESTS PASSED" (871 checks after the post-M5 changes)
timeout 120 $GODOT --headless --path $P --script res://tests/test_run_state.gd

# Smoke test: drives the real scene through farming, clearing a log and a boulder, a town trip,
# waves, necromancy, the new
# buildings, a Bone Renovation, traps, scarecrows, lanterns, every spell, tradesmen and citizens,
# the Almanac, death, writing in the Tome, waking up in a second life (the scene reloads), giving up.
# Must print "SMOKE TEST PASSED" with no SCRIPT ERROR lines. Run it a few times (waves are random).
timeout 180 $GODOT --headless --path $P -- --smoke-test

# Main menu test: New/Load/Quit, the New Game warning, wiping and loading the Tome.
# Must print "MENU TEST PASSED" (uses the debug save, never the real one).
timeout 60 $GODOT --headless --path $P -- --menu-test

# Screenshots (not headless). Save them to the session scratchpad, using forward slashes.
timeout 60 $GODOT --path $P -- --demo-state --screenshot=C:/path/shot.png
#   other setups: --demo-town --demo-picker --demo-factions --demo-necro
#                 --demo-almanac --demo-runover --demo-tome
#                 --demo-slice (every M5 building, a renovated house, new undead, all spells)
#   --demo-spells (with --wave-screenshot) casts spells mid-wave; --zoom=0.45 zooms the camera in;
#   --build-menu=x,y selects a tile, opens Build and prints the menu (popups don't show in shots)
#   --hover=x,y shows the tile popup; --wave-screenshot=path --wave-frames=600 captures mid-wave
#   --pause-menu opens the Esc pause menu; --menu / --menu-warning show the main menu / its warning

# Faction economy tuning simulation
timeout 120 $GODOT --headless --path $P --script res://tests/sim_faction_economy.gd
```

- Add unit tests for new core logic in `tests/test_run_state.gd`, and extend the smoke test in
  `main.gd` for new scene-level features.
- The test runner fails loudly (`_must_exist`) when a core class fails to compile. Don't weaken that.
- When you fix a bug, make sure the test can catch it: temporarily revert the fix and confirm the
  test fails.
- For anything visual, take a screenshot and look at it before reporting it as done.

## Controls (for reference when testing)

| Input | Action |
|---|---|
| Left click / Esc | Select a tile / clear the selection (Esc with nothing to clear: pause menu) |
| Right click | Walk to a tile |
| WASD / arrows | Move Ned |
| 1–6 | Till / Sow / Harvest / Repair (Clear on a boulder or log) / Build / Summon (between waves) |
| 1–5 (wave) | Cast spells at the cursor; or click a spell button, then the field (right-click/Esc cancels) |
| Enter | End the season |
| T | Town |
| U | Undead panel |
| L | Ned's Almanac (between waves) |
| K | The Tome (read during a season; "Let the Tome take me" gives up the run) |
| F | Factions panel |
| Space | Shout |
| Q | Fear (at the cursor) |
| Build on the house | Bone Renovations |
| P | Pause |
| Tab | Cycle speed 1×/2×/3× |
