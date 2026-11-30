class_name GameConfig
extends Resource
## Starting values and tuning numbers for a run (GDD §18). Edit res://data/game_config.tres, not code.

@export_group("Field")
@export var field_size: int = 7
## Tiles that start the run already tilled.
@export var starting_tilled: Array[Vector2i] = []
@export var ned_start_tile: Vector2i = Vector2i(3, 4)
## Durability of freshly tilled soil. Troops wear it down; at 0 it reverts to wild ground.
@export var tilled_soil_hp: float = 40.0
## Obstacles the run starts with (building ids, GDD §4.5): one on each corner, and one on each tile
## beside a corner. Empty = none. They block the tile until fighting or Ned breaks them.
@export var corner_obstacle: StringName = &"boulder"
@export var corner_side_obstacle: StringName = &"fallen_log"
## Damage one Clear action (the Repair key on an obstacle) does to a boulder or log.
@export var obstacle_clear_damage: float = 40.0

@export_group("Farming")
## Crop HP is the crop's own max_hp times this (upgrades raise it).
@export var crop_hp_multiplier: float = 1.0
## Towns pay this much more for crops (1.0 = normal).
@export var crop_sell_multiplier: float = 1.0
## Chance a harvest yields one extra crop.
@export var bonus_harvest_chance: float = 0.0
## Chance a growing crop grows an extra stage after a wave.
@export var bonus_growth_chance: float = 0.0

@export_group("Energy")
@export var max_energy: int = 30
@export var till_cost: int = 10
@export var sow_cost: int = 10
@export var harvest_cost: int = 10
@export var repair_cost: int = 10
@export var town_cost: int = 10
@export var build_cost: int = 10
@export var summon_cost: int = 10

@export_group("Necromancy")
## Total control cost of undead Ned can command at once (GDD §10.2).
@export var control_limit: int = 3
## Troops dying within this distance of Ned give him their soul (GDD §10.5).
@export var soul_harvest_radius: float = 6.0
@export var max_mana: float = 30.0
## Mana refills at the start of each wave and slowly regenerates during it.
@export var mana_regen_per_second: float = 0.33
## Reputation lost with a faction each time Ned's undead kill one of its troops (GDD §8.3).
@export var undead_kill_reputation_penalty: float = 2.0
## Scales every reputation loss caused by undead (seen at wave start, or killing troops).
@export var undead_disdain_multiplier: float = 1.0
## Undead max HP is their type's max_hp times this.
@export var undead_hp_multiplier: float = 1.0
## Mana Ned gains for each soul he harvests (GDD §10.5, a Tome upgrade).
@export var mana_per_soul: float = 0.0
@export var starting_souls: int = 0

@export_group("Buildings")
## A building whose soul upkeep goes unpaid goes dormant and loses this share of its max HP
## every season it stays dormant (GDD §10.5).
@export var dormant_damage_fraction: float = 0.1

@export_group("Unlocks")
## Ids of the Tome and Almanac pages in force this run. Buildings, undead and spells whose
## `unlock_id` names one of them become available (an empty unlock_id is known from the start).
@export var unlocks: Array[StringName] = []

@export_group("Ned's Abilities")
## Shout (Space): nearby troops turn on Ned for a few seconds (GDD §6.6).
@export var shout_radius: float = 8.0
@export var shout_seconds: float = 4.0
@export var shout_cooldown: float = 10.0

@export_group("Starting Inventory")
@export var starting_gold: int = 15
## Crop id -> number of seeds.
@export var starting_seeds: Dictionary[StringName, int] = {}

@export_group("Health")
@export var ned_max_hp: float = 100.0
@export var house_max_hp: float = 500.0
## Ned's walking speed is his scene's walk_speed times this.
@export var ned_speed_multiplier: float = 1.0

@export_group("Repairs")
## Material used per house repair (GDD §5.5).
@export var house_repair_material_cost: int = 2
## HP a wood repair restores. Thatch restores half of this.
@export var house_repair_wood_hp: float = 100.0
@export var house_repair_thatch_factor: float = 0.5

@export_group("Waves")
## The first wave is always this matchup (GDD §14.5 tutorial). Later waves are random.
@export var first_wave_factions: Array[StringName] = [&"humans", &"orcs"]
## Troops per faction in each batch.
@export var wave_batch_size: int = 3
## Seconds between batches.
@export var wave_batch_interval: float = 5.0
@export var max_troops_per_side: int = 15
## How long a hostile troop beats on the house before marching on (GDD §8.2).
@export var hostile_raid_seconds: float = 5.0
## Ned learns the next matchup at the start of every season without visiting a town.
@export var rumors_known_at_season_start: bool = false
## Smarter pairing (GDD §6.1): last wave's exact matchup is this much less likely to repeat...
@export var wave_repeat_factor: float = 0.4
## ...and a faction that fought in each of the last `wave_rest_after` waves is this much less
## likely to fight again, so worn-out factions get a rest.
@export var wave_rest_after: int = 2
@export var wave_rest_factor: float = 0.25
## Besides its bones, a dead troop drops this many of its town's goods: each one a common material
## or a seed that town sells, picked at random (GDD §6.3).
@export var troop_goods_drop: int = 1
## A purse of gold is one more option in that random pick (as likely as any single material or
## seed). When it comes up, the troop drops this much gold. Max 0 = troops never drop gold.
@export var troop_gold_min: int = 1
@export var troop_gold_max: int = 3

@export_group("Tradesmen and Citizens")
## Chance each fighting faction sends a tradesman to a third faction's road (GDD §6.3)...
@export var tradesman_chance: float = 0.75
## ...and a second one once it's at least this strong.
@export var second_tradesman_strength: float = 90.0
## A tradesman who gets through adds this much strength to his home town and to the town he
## reached, and they each like the other this much more (GDD §8.4).
@export var trade_strength_gain: float = 6.0
@export var trade_reputation_gain: float = 4.0
## A killed tradesman drops this many of his town's common materials (plus its specialty once
## the town is strong enough, GDD §12.2).
@export var tradesman_goods: int = 2
## Citizens crossing the field on errands each wave (a random number in this range).
@export var citizens_min: int = 0
@export var citizens_max: int = 2
## Civilians run from fighting closer than this.
@export var civilian_flee_radius: float = 4.5
## Reputation lost with a faction when Ned's side (undead, spells, traps) kills one of its...
@export var tradesman_kill_reputation_penalty: float = 15.0
@export var citizen_kill_reputation_penalty: float = 12.0

@export_group("Collateral Damage")
## Hits splash onto Ned, the house and crops within this distance of the target (GDD §6.4).
@export var collateral_radius: float = 1.3
## Share of a hit's damage that splashes onto Ned or the house.
@export var collateral_fraction: float = 0.5

@export_group("Faction Strength")
@export var starting_strength: float = 60.0
## Compounding growth after every wave (GDD §7.2).
@export var strength_growth: float = 0.10
## Share of strength a faction spends on troops against an enemy at -100 reputation...
@export var spend_share_at_hatred: float = 0.5
## ...at 0 reputation (scaled linearly between)...
@export var spend_share_at_neutral: float = 0.1
## ...and at this reputation or higher it doesn't bother fighting at all.
@export var peace_reputation: float = 50.0

@export_group("Reputation")
@export var rival_starting_reputation: float = -40.0
@export var other_starting_reputation: float = -10.0
@export var ned_starting_reputation: float = 0.0
## Tier thresholds (GDD §8.2): Allied >= allied, Friendly >= friendly, Wary <= wary, Hostile <= hostile.
@export var allied_threshold: float = 75.0
@export var friendly_threshold: float = 25.0
@export var wary_threshold: float = -25.0
@export var hostile_threshold: float = -50.0
## Faction-to-faction reputation moves this share of the way back to its starting value each wave.
@export var reputation_drift: float = 0.05
## A troop escaping through a faction's road costs that faction this much reputation toward the attacker.
@export var escape_reputation_penalty: float = 2.0

@export_group("Economy")
## Reputation per gold of value donated (5 gold -> +1).
@export var reputation_per_gold_donated: float = 0.2
## Donating goods the town makes itself is worth this share of the reputation (GDD §5.4).
@export var own_goods_donation_factor: float = 0.5
## Strength the faction gains per gold of value donated (GDD §5.4).
@export var strength_per_gold_donated: float = 0.5
## Donating to a faction annoys its rival by this share of the reputation gained.
@export var rival_donation_penalty: float = 0.5
## Reputation per gold earned selling to a town.
@export var reputation_per_gold_sold: float = 0.05
## A town pays this share for crops it grows itself.
@export var own_goods_sell_factor: float = 0.6
## Scales every town's buying prices (upgrades lower it).
@export var buy_price_multiplier: float = 1.0

@export_group("Soul Ink")
## Soul Ink earned at the end of a run (GDD §13.2), per...
@export var ink_per_wave: int = 1
@export var ink_per_soul: int = 1
@export var ink_per_undead_raised: int = 2
## ...and per full year survived (reaching a new spring).
@export var ink_per_year: int = 3
