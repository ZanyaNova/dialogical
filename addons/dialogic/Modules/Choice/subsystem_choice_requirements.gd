@abstract
class_name DialogicChoiceRequirements
extends DialogicSubsystem

## Decides whether a Choice's requirement passes. A Choice stores only the requirement's UID; the
## game registers the subsystem that knows what that UID names, under SUBSYSTEM_NAME, through
## its indexer's _get_subsystems(). Dialogic never depends on game code this way.

const SUBSYSTEM_NAME := "ChoiceRequirements"


## Whether the requirement named by requirement_uid passes now.
@abstract func is_met(requirement_uid: String) -> bool
