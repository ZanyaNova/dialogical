@abstract
class_name DialogicPaceProvider
extends DialogicSubsystem

## Times a line's reveal per character instead of at one letter speed, so text and the
## effects in it ([pause], [signal], custom cues) land on a voice or a pacing profile.
## The game registers the subsystem under SUBSYSTEM_NAME through its indexer's
## _get_subsystems(); with none registered, text reveals at the letter speed as before.
## Dialogic never depends on game code this way.

const SUBSYSTEM_NAME := "PaceProvider"


## Seconds from the reveal's start at which each character of [param spoken_text] shows,
## then one more entry for the end of the reveal: [code]spoken_text.length() + 1[/code]
## values, never decreasing. [param spoken_text] is what the reader sees, with bbcode and
## effects already stripped. [param letter_delay] is the current seconds per character,
## user speed included. An empty array keeps the letter-speed reveal for this line.
@abstract func get_reveal_times(spoken_text: String, letter_delay: float) -> PackedFloat32Array


## True when [param spoken_text]'s times are fixed, such as a voice's: a speed change
## mid-line ([speed], [lspeed], the reader's text speed) leaves them instead of rescaling
## the rest of the reveal. Asked after [method get_reveal_times] for the same text, so a
## provider may answer from what that call found.
func are_reveal_times_fixed(_spoken_text: String) -> bool:
	return false


## Seconds into the current reveal by the provider's own clock, such as a voice's playback
## position, read every frame of a fixed reveal; negative to count frame time instead.
func get_reveal_clock() -> float:
	return -1.0


## The voice position, in seconds, at which the section after the current one starts, for a
## line whose [n+] sections slice one recording; negative when there is none. The text event
## holds a finished section until the voice reaches it, and a press seeks the voice there.
func get_next_section_start() -> float:
	return -1.0
