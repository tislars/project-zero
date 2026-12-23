class_name SkipSeasonCommand
extends RefCounted
## Moves the date to the first hour of the next season; for the debug tools. Nothing else happens in between.


func apply(state: GameState) -> bool:
	state.hour = state.season_ends
	state.report_time()
	return true
