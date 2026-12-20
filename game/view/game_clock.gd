class_name GameClock
extends Node
## Runs GameState ticks from real time (ADR-014): paused, or ×1 to ×5, where ×1 is one game day (24 ticks)
## per real minute.

const SECONDS_PER_TICK_AT_X1 := 60.0 / 24.0
const MAX_SPEED := 5
## A frame never runs more ticks than this; time past it is dropped, so a stall can't snowball.
const MAX_TICKS_PER_FRAME := 4

signal speed_changed(speed: int)

var state: GameState
## 0 is paused.
var speed: int = 0:
	set(value):
		speed = clampi(value, 0, MAX_SPEED)
		_carry = 0.0  # seconds saved up at one speed would be several ticks at a faster one
		speed_changed.emit(speed)
var _carry: float = 0.0


func _process(delta: float) -> void:
	var step: Array = advance(_carry, delta, speed)
	_carry = step[1]
	for i: int in step[0]:
		state.tick()


## How far the clock is into the next tick, 0 to 1, for smooth movement between ticks.
func tick_fraction() -> float:
	return clampf(_carry / (SECONDS_PER_TICK_AT_X1 / speed), 0.0, 1.0) if speed > 0 else 0.0


## Ticks due this frame and the time carried into the next one, as [ticks, carry].
static func advance(carry: float, delta: float, at_speed: int) -> Array:
	if at_speed <= 0:
		return [0, 0.0]
	var per_tick: float = SECONDS_PER_TICK_AT_X1 / at_speed
	var time: float = carry + delta
	var ticks: int = floori(time / per_tick)
	if ticks > MAX_TICKS_PER_FRAME:
		return [MAX_TICKS_PER_FRAME, 0.0]
	return [ticks, time - ticks * per_tick]
