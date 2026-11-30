class_name UndeadRecord
extends RefCounted
## One of Ned's undead, as the run remembers it between waves (GDD §10.3: undead persist).
## The Undead node on the field is just its body during a wave.

var id: int
var data: UndeadData
var hp: float
## Its type's max HP, plus any Tome upgrades in force when it was raised.
var max_hp: float
## The tile it guards (combat undead) or works from (laborers).
var post: Vector2i
var in_crypt := false
## Race of the bones it was raised from (for reputation, GDD §8.3).
var kin: StringName
## Raised by the Raise Corpse spell: fights for this wave only and isn't on Ned's roster.
var temporary := false
## Bones it falls back into (temporary undead return the corpse's bones).
var bone_count := 1


func _init(record_id: int, undead_data: UndeadData, post_coords: Vector2i, kin_bones: StringName,
		hit_points: float = -1.0) -> void:
	id = record_id
	data = undead_data
	max_hp = hit_points if hit_points > 0.0 else undead_data.max_hp
	hp = max_hp
	post = post_coords
	kin = kin_bones


func is_laborer() -> bool:
	return data.is_laborer()


## On the field where troops can see it (combat undead outside the Crypt).
func is_visible_to_troops() -> bool:
	return not in_crypt and not is_laborer()


func describe_location() -> String:
	if in_crypt:
		return "in the Crypt"
	return "at tile (%d, %d)" % [post.x, post.y]
