extends SceneTree
## Tuning tool, not a test: simulates the faction war economy (the real FactionLedger rules) over
## many runs and prints how strength develops. Battles use a rough Lanchester model instead of the
## real real-time fight, so treat the numbers as trends.
## Run from the workspace root:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path ned-the-reluctant-necromancer --script res://tests/sim_faction_economy.gd

const RUNS := 300
const WAVES := 80
const REPORT_AT: Array[int] = [0, 10, 20, 40, 60, 80]
## Rough fighting power per troop (HP x damage per second), Human Militia = 1.
const POWER := {&"humans": 1.0, &"elves": 1.0, &"orcs": 1.3, &"dwarves": 1.35}


func _initialize() -> void:
	# "cap" > 0 switches compounding growth to logistic growth: rate x strength x (1 - strength / cap).
	# "escape" scales the strength an escaped troop drains (1.0 = its full cost).
	# "restraint" makes a faction below its starting strength spend proportionally less on war.
	# "trade" adds Milestone 5 tradesmen: each fighting faction may send some to a third faction,
	# and "trade_survival" of them get through (the rest die in the crossfire). "gain" overrides
	# trade_strength_gain.
	var setups := [
		{"name": "no trade (Milestone 4)", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 1.0, "restraint": false, "trade": false},
		{"name": "trade, gain 6 (shipped)", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 1.0, "restraint": false, "trade": true, "gain": 6.0},
		{"name": "trade, gain 8", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 1.0, "restraint": false, "trade": true, "gain": 8.0},
		{"name": "trade, gain 10", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 1.0, "restraint": false, "trade": true, "gain": 10.0},
		{"name": "trade 6, escape 50%", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 0.5, "restraint": false, "trade": true, "gain": 6.0},
		{"name": "trade 8, escape 50%", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 0.5, "restraint": false, "trade": true, "gain": 8.0},
		{"name": "trade 6, esc 50%, restraint", "start": 60.0, "growth": 0.10, "cap": 0.0, "escape": 0.5, "restraint": true, "trade": true, "gain": 6.0},
	]
	print("Average strength per faction at wave N (all four factions, fallen ones count as 0):")
	for setup in setups:
		_simulate(setup)
	quit(0)


func _simulate(setup: Dictionary) -> void:
	var base := load("res://data/game_config.tres") as GameConfig
	var factions: Dictionary[StringName, FactionData] = {}
	for faction in FactionData.load_all():
		factions[faction.id] = faction
	var totals: Array[float] = []
	totals.resize(WAVES + 1)
	totals.fill(0.0)
	var early_troops := 0.0
	var destroyed_count := 0
	var destroyed_by_40 := 0
	var first_fall_total := 0.0
	var runs_with_fall := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var logistic: bool = setup.cap > 0.0
	for run in RUNS:
		var config := base.duplicate() as GameConfig
		config.starting_strength = setup.start
		config.strength_growth = 0.0 if logistic else setup.growth
		config.trade_strength_gain = setup.get("gain", config.trade_strength_gain)
		var ledger := FactionLedger.new(config, factions)
		totals[0] += _average_strength(ledger)
		var first_fall := -1
		for wave in WAVES:
			var pair := ledger.pick_wave_pair(rng)
			if pair.size() == 2:
				var a := pair[0]
				var b := pair[1]
				ledger.record_wave(pair)
				var count_a := _muster(ledger, a, b, setup)
				var count_b := _muster(ledger, b, a, setup)
				if wave < 20:
					early_troops += count_a + count_b
				_battle(ledger, a, count_a, b, count_b, setup.escape)
				if setup.get("trade", false):
					_trade(ledger, a, b, rng)
					_trade(ledger, b, a, rng)
			if logistic:
				for id in ledger.alive_factions():
					var s: float = ledger.strength[id]
					ledger.add_strength(id, setup.growth * s * (1.0 - s / setup.cap))
			ledger.end_of_wave()
			if first_fall < 0 and not ledger.destroyed.is_empty():
				first_fall = wave + 1
			if wave + 1 == 40:
				destroyed_by_40 += ledger.destroyed.size()
			totals[wave + 1] += _average_strength(ledger)
		destroyed_count += ledger.destroyed.size()
		if first_fall >= 0:
			first_fall_total += first_fall
			runs_with_fall += 1
	var line := "%-34s" % setup.name
	for wave in REPORT_AT:
		line += " w%-2d %6.1f" % [wave, totals[wave] / RUNS]
	var first_fall_text := "%.0f" % (first_fall_total / runs_with_fall) if runs_with_fall > 0 else "never"
	line += "  | troops/wave (first 20) %.1f | fallen by w40 %.2f, by w80 %.2f | first fall ~w%s (%d%% of runs)" % [
		early_troops / (RUNS * 20), float(destroyed_by_40) / RUNS, float(destroyed_count) / RUNS,
		first_fall_text, roundi(100.0 * runs_with_fall / RUNS)]
	print(line)


## FactionLedger.muster_troops, optionally with restraint: below its starting strength a faction
## scales its war spending down by strength / start.
func _muster(ledger: FactionLedger, attacker: StringName, defender: StringName, setup: Dictionary) -> int:
	if not setup.restraint:
		return ledger.muster_troops(attacker, defender)
	if not ledger.is_alive(attacker):
		return 0
	var cost := ledger.factions[attacker].troop.strength_cost
	var strength: float = ledger.strength[attacker]
	var share := ledger.spend_share(attacker, defender) * minf(1.0, strength / setup.start)
	var count := mini(floori(strength * share / cost), ledger.config.max_troops_per_side)
	if count == 0 and share > 0.0 and strength >= cost:
		count = 1
	if count > 0:
		ledger.add_strength(attacker, -count * cost)
	return count


## Lanchester's square law: the stronger side wins and keeps sqrt(1 - (weaker/stronger)^2) of its
## troops. Survivors march out through the loser's road, draining `escape_factor` of their cost.
func _battle(ledger: FactionLedger, a: StringName, count_a: int, b: StringName, count_b: int, escape_factor: float) -> void:
	var power_a: float = count_a * POWER.get(a, 1.0)
	var power_b: float = count_b * POWER.get(b, 1.0)
	if power_a == power_b:
		return
	var winner := a if power_a > power_b else b
	var loser := b if winner == a else a
	var winner_count := count_a if winner == a else count_b
	var ratio := minf(power_a, power_b) / maxf(power_a, power_b)
	var survivors := roundi(winner_count * sqrt(1.0 - ratio * ratio))
	for i in survivors:
		ledger.troop_escaped(winner, loser, ledger.factions[winner].troop.strength_cost * escape_factor)


## RunState._plan_tradesmen's rule, plus a guess that 85% of tradesmen survive the crossing.
func _trade(ledger: FactionLedger, home: StringName, enemy: StringName, rng: RandomNumberGenerator) -> void:
	if not ledger.is_alive(home):
		return
	var count := 1 if rng.randf() < ledger.config.tradesman_chance else 0
	if count > 0 and ledger.strength[home] >= ledger.config.second_tradesman_strength:
		count += 1
	for i in count:
		var destination := ledger.pick_trade_destination(home, enemy, rng)
		if destination != &"" and rng.randf() < 0.85:
			ledger.trade_arrived(home, destination)


func _average_strength(ledger: FactionLedger) -> float:
	var total := 0.0
	for id in ledger.factions:
		total += ledger.strength[id]
	return total / ledger.factions.size()
