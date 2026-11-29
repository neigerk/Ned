class_name Seasons
extends RefCounted
## The four seasons. One between-waves phase = one season (GDD §9.2).

enum Season { SPRING, SUMMER, FALL, WINTER }

const COUNT := 4
const NAMES: Array[String] = ["Spring", "Summer", "Fall", "Winter"]


static func display_name(season: Season) -> String:
	return NAMES[season]


static func next(season: Season) -> Season:
	return ((season + 1) % COUNT) as Season
