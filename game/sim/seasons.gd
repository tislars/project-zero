class_name Seasons
extends RefCounted
## The season on the whole map and what it does to divisions (ADR-047). It follows from the date alone.

const DRY := "dry"
const MUD := "mud"
const WINTER := "winter"
## Month -> its season; the others are dry.
const MONTHS: Dictionary[int, String] = {10: MUD, 11: MUD, 12: WINTER, 1: WINTER, 2: WINTER, 3: MUD, 4: MUD}
## What is left of the speed in mud: of the types below, and of those on foot or behind horses.
const MUD_SPEED_ENGINES := 0.8
const MUD_SPEED := 0.9
const ENGINES: Array[String] = ["motorised", "armour", "armoured_car"]
const WINTER_SPEED := 0.75
## What is left of the recovery in winter, and in winter in the mountains.
const WINTER_RECOVERY := 0.5
const MOUNTAIN_RECOVERY := 0.25


static func at(hour: int) -> String:
	return MONTHS.get(GameState.date_of(hour)["month"], DRY)


## The first hour of the next season.
static func ends(hour: int) -> int:
	var date: Dictionary = GameState.date_of(hour)
	var next: int = hour
	while at(next) == at(hour):
		date = {"year": date["year"] + date["month"] / 12, "month": date["month"] % 12 + 1, "day": 1, "hour": 0}
		next = GameState.hour_of(date)
	return next


## The share of its speed a unit type keeps.
static func speed(season: String, unit_type: String) -> float:
	if season == MUD:
		return MUD_SPEED_ENGINES if ENGINES.has(unit_type) else MUD_SPEED
	return WINTER_SPEED if season == WINTER else 1.0


static func recovery(season: String, terrain: String) -> float:
	if season != WINTER:
		return 1.0
	return MOUNTAIN_RECOVERY if terrain == "mountains" else WINTER_RECOVERY
