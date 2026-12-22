class_name HostLoad
extends RefCounted
## Tells a slow host from slow code, for tests with a time budget.

## How long _reference_us takes on an idle gemstone.
const REFERENCE_US := 410.0


## How many times slower this host is now than an idle gemstone, at least 1. Multiply a time budget by it.
static func factor() -> float:
	return maxf(1.0, _reference_us() / REFERENCE_US)


## A fixed piece of dictionary and vector work, best of 30.
static func _reference_us() -> float:
	var best := 1 << 30
	for run: int in 30:
		var start: int = Time.get_ticks_usec()
		var cells: Dictionary = {}
		var total := 0.0
		for i: int in 2000:
			cells[i] = Vector2(i, i * 0.5)
			total += (cells[i] as Vector2).length()
		best = mini(best, Time.get_ticks_usec() - start)
	return best
