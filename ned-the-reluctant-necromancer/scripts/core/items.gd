class_name Items
extends RefCounted
## Display names for collectible materials (bones and so on). Will become data files once items
## have more properties (Milestone 3 summoning recipes).

const NAMES := {
	&"human_bones": "Human Bones",
	&"orc_bones": "Orc Bones",
	&"elf_bones": "Elf Bones",
	&"dwarf_bones": "Dwarf Bones",
}


static func display_name(item_id: StringName) -> String:
	return NAMES.get(item_id, String(item_id).capitalize())
