class_name FactionLedger
extends RefCounted
## Per-run state of the four factions (GDD §7-8): strength (their war chest), the reputation web
## (every faction's opinion of every other faction and of Ned), wave matchups, and destruction.
## Pure logic, no nodes.

signal reputation_changed(from_id: StringName, to_id: StringName, value: float)
signal strength_changed(faction_id: StringName, value: float)
signal faction_destroyed(faction_id: StringName)

## Key used for Ned in the reputation web.
const NED := &"ned"

enum Tier { HOSTILE, WARY, NEUTRAL, FRIENDLY, ALLIED }
const TIER_NAMES: Array[String] = ["Hostile", "Wary", "Neutral", "Friendly", "Allied"]

var config: GameConfig
var factions: Dictionary[StringName, FactionData] = {}
var strength: Dictionary[StringName, float] = {}
var destroyed: Dictionary[StringName, bool] = {}

## from_id -> {to_id -> reputation}. Not symmetric: grudges can be one-sided (GDD §8.1).
var _reputation: Dictionary = {}
var _starting_reputation: Dictionary = {}


func _init(game_config: GameConfig, faction_list: Dictionary[StringName, FactionData]) -> void:
	config = game_config
	factions = faction_list
	for id in factions:
		strength[id] = config.starting_strength
		_reputation[id] = {}
		_starting_reputation[id] = {}
		for other in factions:
			if other == id:
				continue
			var start := config.rival_starting_reputation if factions[id].rival == other else config.other_starting_reputation
			_reputation[id][other] = start
			_starting_reputation[id][other] = start
		_reputation[id][NED] = config.ned_starting_reputation
		_starting_reputation[id][NED] = config.ned_starting_reputation


# --- Reputation ------------------------------------------------------------

## How `from_id` feels about `to_id` (another faction or NED), -100..100.
func reputation(from_id: StringName, to_id: StringName) -> float:
	if not _reputation.has(from_id):
		return 0.0
	return _reputation[from_id].get(to_id, 0.0)


func change_reputation(from_id: StringName, to_id: StringName, delta: float) -> void:
	set_reputation(from_id, to_id, reputation(from_id, to_id) + delta)


func set_reputation(from_id: StringName, to_id: StringName, value: float) -> void:
	if not _reputation.has(from_id) or from_id == to_id:
		return
	var clamped := clampf(value, -100.0, 100.0)
	if is_equal_approx(clamped, reputation(from_id, to_id)):
		return
	_reputation[from_id][to_id] = clamped
	reputation_changed.emit(from_id, to_id, clamped)


func tier(from_id: StringName, to_id: StringName) -> Tier:
	return tier_of(reputation(from_id, to_id))


func tier_of(value: float) -> Tier:
	if value >= config.allied_threshold:
		return Tier.ALLIED
	if value >= config.friendly_threshold:
		return Tier.FRIENDLY
	if value <= config.hostile_threshold:
		return Tier.HOSTILE
	if value <= config.wary_threshold:
		return Tier.WARY
	return Tier.NEUTRAL


func is_hostile_to_ned(faction_id: StringName) -> bool:
	return tier(faction_id, NED) == Tier.HOSTILE


# --- Strength --------------------------------------------------------------

func is_alive(faction_id: StringName) -> bool:
	return factions.has(faction_id) and not destroyed.get(faction_id, false)


## Factions that are still standing and have troops to send.
func alive_factions() -> Array[StringName]:
	var result: Array[StringName] = []
	for id in factions:
		if is_alive(id) and factions[id].troop != null:
			result.append(id)
	return result


func add_strength(faction_id: StringName, amount: float) -> void:
	if not is_alive(faction_id):
		return
	strength[faction_id] = maxf(strength[faction_id] + amount, 0.0)
	strength_changed.emit(faction_id, strength[faction_id])


## Share of its strength `attacker` spends on troops against `defender` (GDD §7.2):
## the more it hates them, the more it spends. At peace_reputation or above it doesn't fight.
func spend_share(attacker: StringName, defender: StringName) -> float:
	var rep := reputation(attacker, defender)
	if rep >= config.peace_reputation:
		return 0.0
	if rep <= 0.0:
		return lerpf(config.spend_share_at_neutral, config.spend_share_at_hatred, -rep / 100.0)
	return lerpf(config.spend_share_at_neutral, 0.0, rep / config.peace_reputation)


## Decides how many troops `attacker` sends against `defender` this wave, and spends the strength.
func muster_troops(attacker: StringName, defender: StringName) -> int:
	if not is_alive(attacker):
		return 0
	var cost := factions[attacker].troop.strength_cost
	var share := spend_share(attacker, defender)
	var count := floori(strength[attacker] * share / cost)
	if count == 0 and share > 0.0 and strength[attacker] >= cost:
		count = 1  # A faction that wants to fight always manages at least one soldier.
	count = mini(count, config.max_troops_per_side)
	if count > 0:
		add_strength(attacker, -count * cost)
	return count


## Picks which two factions fight next (GDD §6.1). Random, but pairs that hate each other
## more are more likely, so rivals clash often without fighting every single wave.
func pick_wave_pair(rng: RandomNumberGenerator) -> Array[StringName]:
	var alive := alive_factions()
	var pairs: Array = []
	var weights: Array[float] = []
	var total := 0.0
	for i in alive.size():
		for j in range(i + 1, alive.size()):
			var a := alive[i]
			var b := alive[j]
			var mutual := (reputation(a, b) + reputation(b, a)) / 2.0
			var weight := 1.0 + maxf(0.0, -mutual) / 20.0
			pairs.append([a, b])
			weights.append(weight)
			total += weight
	if pairs.is_empty():
		return []
	var roll := rng.randf() * total
	for k in pairs.size():
		roll -= weights[k]
		if roll <= 0.0:
			return _typed_pair(pairs[k])
	return _typed_pair(pairs[pairs.size() - 1])


## A troop of `faction_id` marched out through `into_faction`'s road (GDD §6.8): the target
## faction loses strength and resents the attacker more.
func troop_escaped(faction_id: StringName, into_faction: StringName, cost: float) -> void:
	add_strength(into_faction, -cost)
	change_reputation(into_faction, faction_id, -config.escape_reputation_penalty)


## End-of-wave upkeep: strength grows, grudges cool a little, and factions that can no longer
## field an army are destroyed. Returns the ids destroyed this time.
func end_of_wave() -> Array[StringName]:
	for id in alive_factions():
		add_strength(id, strength[id] * config.strength_growth)
	for from_id in factions:
		for to_id in factions:
			if from_id == to_id:
				continue
			var current := reputation(from_id, to_id)
			var start: float = _starting_reputation[from_id][to_id]
			set_reputation(from_id, to_id, current + (start - current) * config.reputation_drift)
	var newly_destroyed: Array[StringName] = []
	for id in alive_factions():
		if strength[id] < factions[id].troop.strength_cost:
			destroyed[id] = true
			newly_destroyed.append(id)
			faction_destroyed.emit(id)
	return newly_destroyed


func _typed_pair(pair: Array) -> Array[StringName]:
	var result: Array[StringName] = [pair[0], pair[1]]
	return result
