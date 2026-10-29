@abstract
class_name DialogicChoiceVisits
extends DialogicSubsystem

## Remembers which choices the player has picked, so questions can dim or hide them
## (DialogicQuestionEvent.visited_action). The Choices subsystem names each choice by
## get_choice_visit_key(); the game registers the subsystem that stores those keys, under
## SUBSYSTEM_NAME, through its indexer's _get_subsystems(), and so decides how long a visit lasts.
## Without one, Choices falls back to Dialogic's History.

const SUBSYSTEM_NAME := "ChoiceVisits"


## Whether the choice named by visit_key was picked before.
@abstract func is_visited(visit_key: String) -> bool


## Records that the choice named by visit_key was picked.
@abstract func mark_visited(visit_key: String) -> void
