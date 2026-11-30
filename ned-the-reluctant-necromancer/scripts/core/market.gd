class_name Market
extends RefCounted
## Town prices and stock (GDD §5.4, §12.2). Pure functions of the run state.
## Reputation sets the price multiplier; towns pay less for crops they grow themselves.

const BUY_MULTIPLIER := {
	FactionLedger.Tier.ALLIED: 0.8,
	FactionLedger.Tier.FRIENDLY: 0.9,
	FactionLedger.Tier.NEUTRAL: 1.0,
	FactionLedger.Tier.WARY: 1.25,
	FactionLedger.Tier.HOSTILE: 1.5,
}
const SELL_MULTIPLIER := {
	FactionLedger.Tier.ALLIED: 1.2,
	FactionLedger.Tier.FRIENDLY: 1.1,
	FactionLedger.Tier.NEUTRAL: 1.0,
	FactionLedger.Tier.WARY: 0.85,
	FactionLedger.Tier.HOSTILE: 0.7,
}


static func standing(run: RunState, faction_id: StringName) -> FactionLedger.Tier:
	return run.ledger.tier(faction_id, FactionLedger.NED)


## Price to buy one seed or material in this town.
static func buy_price(run: RunState, faction_id: StringName, item_id: StringName) -> int:
	var base := 0
	if run.crops.has(item_id):
		base = run.crops[item_id].seed_price
	else:
		base = Items.base_price(item_id)
	return maxi(1, ceili(base * BUY_MULTIPLIER[standing(run, faction_id)] * run.config.buy_price_multiplier))


## Gold this town pays for one harvested crop.
static func sell_price(run: RunState, faction_id: StringName, crop_id: StringName) -> int:
	var crop: CropData = run.crops.get(crop_id)
	if crop == null:
		return 0
	var price: float = crop.sell_value * SELL_MULTIPLIER[standing(run, faction_id)] * run.config.crop_sell_multiplier
	if run.factions[faction_id].produces(crop_id):
		price *= run.config.own_goods_sell_factor
	return maxi(1, floori(price))


## Everything this town lists for sale: [{id, kind ("seed"/"material"/"specialty"), price, reason}].
## `reason` is "" if it can be bought now, otherwise why not (e.g. a locked specialty).
static func stock(run: RunState, faction_id: StringName) -> Array[Dictionary]:
	var faction := run.factions[faction_id]
	var result: Array[Dictionary] = []
	for crop_id in faction.seeds_sold:
		if run.crops.has(crop_id):
			result.append({"id": crop_id, "kind": "seed", "price": buy_price(run, faction_id, crop_id), "reason": ""})
	for item_id in faction.materials_sold:
		result.append({"id": item_id, "kind": "material", "price": buy_price(run, faction_id, item_id), "reason": ""})
	if faction.specialty != &"":
		result.append({"id": faction.specialty, "kind": "specialty",
			"price": buy_price(run, faction_id, faction.specialty), "reason": specialty_lock_reason(run, faction_id)})
	return result


## "" if Ned may buy this faction's specialty, otherwise what's missing (GDD §12.2:
## the faction must be strong enough AND Ned must be at least Friendly).
static func specialty_lock_reason(run: RunState, faction_id: StringName) -> String:
	var faction := run.factions[faction_id]
	var missing: PackedStringArray = []
	if run.ledger.strength[faction_id] < faction.specialty_strength:
		missing.append("the %s to grow stronger (%d/%d)" % [faction.display_name, roundi(run.ledger.strength[faction_id]), roundi(faction.specialty_strength)])
	if run.ledger.reputation(faction_id, FactionLedger.NED) < run.config.friendly_threshold:
		missing.append("Friendly standing")
	if missing.is_empty():
		return ""
	return "Needs " + " and ".join(missing) + "."


static func sells(run: RunState, faction_id: StringName, item_id: StringName) -> bool:
	for entry in stock(run, faction_id):
		if entry.id == item_id:
			return true
	return false
