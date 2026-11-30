class_name UndeadData
extends UnitData
## An undead type Ned can raise (GDD §10.4). Combat stats come from UnitData; this adds the recipe,
## role and necromancy-specific rules. One .tres per type in res://data/undead/.

enum Role { COMBAT, LABORER }
## Which grey-box body it gets.
enum Look { SKELETON, ZOMBIE, ARCHER, GHOUL }

## Recipe key for Ned's soul stock.
const SOULS := &"souls"
## Recipe key that accepts bones of any race.
const ANY_BONES := &"any_bones"

@export var role: Role = Role.COMBAT
## Ingredients: item id -> count. Use SOULS for souls and ANY_BONES for bones of any race.
@export var recipe: Dictionary[StringName, int] = {}
## How much of Ned's control limit this undead takes up (GDD §10.2).
@export var control_cost: int = 1
## Combat undead attack troops that come within this distance of their post.
@export var guard_radius: float = 5.0
## The race this undead is raised from, for reputation (GDD §8.3). Recipes using ANY_BONES take
## the race of whichever bones were used most.
@export var kin_bones: StringName
## Laborers: wild tiles tilled at the start of each season (GDD §10.4)...
@export var tills_per_season: int = 0
## ...and ripe crops (or tiles with loot on them) harvested.
@export var harvests_per_season: int = 0
@export var body_color: Color = Color(0.85, 0.82, 0.72)
@export var look: Look = Look.SKELETON
## False for undead that can't be summoned with the Summon action (the Risen Corpse spell's zombie).
@export var summonable: bool = true
## The Tome page that teaches this recipe. Empty = known from the start.
@export var unlock_id: StringName


func is_laborer() -> bool:
	return role == Role.LABORER


func recipe_text() -> String:
	var parts: PackedStringArray = []
	for key in recipe:
		var count: int = recipe[key]
		if key == SOULS:
			parts.append("%d soul%s" % [count, "" if count == 1 else "s"])
		elif key == ANY_BONES:
			parts.append("%d bones (any)" % count)
		else:
			parts.append("%d %s" % [count, Items.display_name(key)])
	return ", ".join(parts)


static func load_all() -> Array[UndeadData]:
	var result: Array[UndeadData] = []
	for resource in ResourceDirectory.load_all("res://data/undead/"):
		if resource is UndeadData:
			result.append(resource)
	result.sort_custom(func(a: UndeadData, b: UndeadData) -> bool: return a.display_name < b.display_name)
	return result
