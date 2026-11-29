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

@export_group("Energy")
@export var max_energy: int = 30
@export var till_cost: int = 10
@export var sow_cost: int = 10
@export var harvest_cost: int = 10
@export var repair_cost: int = 10
@export var town_cost: int = 10

@export_group("Starting Inventory")
@export var starting_gold: int = 15
## Crop id -> number of seeds.
@export var starting_seeds: Dictionary[StringName, int] = {}

@export_group("Health")
@export var ned_max_hp: float = 100.0
@export var house_max_hp: float = 500.0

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
