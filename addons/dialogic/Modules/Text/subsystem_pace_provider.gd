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
## the rest of the reveal.
func are_reveal_times_fixed(_spoken_text: String) -> bool:
	return false
