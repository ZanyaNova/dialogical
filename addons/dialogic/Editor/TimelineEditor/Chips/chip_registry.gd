@tool
class_name DialogicChipRegistry
extends RefCounted

## Maps shortcode commands to the DialogicChipProvider that draws them as chips. Providers come
## from DialogicIndexer._get_chip_providers(), loaded once per editor session.

## A shortcode on one line: [command], [command=value] or [command key="value" ...]. Quoted
## values may hold "]"; an escaped "\[" is text.
static var shortcode_regex := RegEx.create_from_string(r'(?<!\\)\[(?<command>\w+)(?:[^\]"\n]|"[^"\n]*")*\]')

static var _typed_command_regex := RegEx.create_from_string(r'(?<!\\)\[(?<command>\w+)$')
static var _by_command:Dictionary[String, DialogicChipProvider] = {}
static var _providers: Array[DialogicChipProvider] = []
static var _loaded := false


## Whether any provider is registered. Without one, every chip feature stays off.
static func has_providers() -> bool:
	_load()
	return not _providers.is_empty()


## Whether questions and choices show their cue fields; see DialogicChipProvider.has_choice_cues().
static func has_choice_cues() -> bool:
	return get_providers().any(func(provider: DialogicChipProvider) -> bool: return provider.has_choice_cues())


## Whether text lines hide their portrait picker; see DialogicChipProvider.changes_portraits().
static func has_portrait_chips() -> bool:
	return get_providers().any(func(provider: DialogicChipProvider) -> bool: return provider.changes_portraits())


static func get_providers() -> Array[DialogicChipProvider]:
	_load()
	return _providers


## The provider that claims command; null leaves the shortcode plain text.
static func get_provider(command: String) -> DialogicChipProvider:
	_load()
	return _by_command.get(command)


## Whether raw holds a shortcode some provider claims.
static func has_chips(raw: String) -> bool:
	if not has_providers():
		return false
	for found in shortcode_regex.search_all(raw):
		if _by_command.has(found.get_string("command")):
			return true
	return false


## Whether shortcode is exactly one shortcode some provider claims.
static func claims(shortcode: String) -> bool:
	return not _get_command(shortcode).is_empty()


## Describes shortcode through its provider; null when no provider claims it.
static func describe(shortcode: String, context: DialogicChipContext) -> DialogicChipInfo:
	var command := _get_command(shortcode)
	if command.is_empty():
		return null
	return get_provider(command).describe(command, shortcode, context)


## The provider that binds recordings to lines; see DialogicChipProvider.handles_voices(). Null
## leaves an audio drop making an audio event and hides "Add voicing…".
static func get_voice_provider() -> DialogicChipProvider:
	for provider in get_providers():
		if provider.handles_voices():
			return provider
	return null


## What every provider prefills event's chip field with; see DialogicChipProvider.get_new_event_prefill().
## Empty when event has no chip field.
static func get_new_event_prefill(event: DialogicEvent, context: DialogicChipContext) -> String:
	if not has_providers() or get_chip_property(event).is_empty():
		return ""
	context.property = get_chip_property(event)
	var prefill := ""
	for provider in get_providers():
		prefill += provider.get_new_event_prefill(event, context)
	return prefill


## Whether shortcode's provider took a Ctrl+click on its chip; see DialogicChipProvider.activate().
static func activate(shortcode: String, context: DialogicChipContext) -> bool:
	var command := _get_command(shortcode)
	if command.is_empty():
		return false
	return get_provider(command).activate(shortcode, context)


## The events shortcode's provider adds before its event; see DialogicChipProvider.get_events_before().
static func get_events_before(shortcode: String, context: DialogicChipContext) -> Array[DialogicEvent]:
	var command := _get_command(shortcode)
	if command.is_empty() or context.get_event() == null:
		return []
	return get_provider(command).get_events_before(shortcode, context)


## The property of event's chip field, its first multiline text field (where the visual editor
## draws chips); empty when it has none.
static func get_chip_property(event: DialogicEvent) -> String:
	for field in event.get_event_editor_info():
		if field.get("field_type", -1) == DialogicEvent.ValueType.MULTILINE_TEXT:
			return field.name
	return ""


## The first problem a provider reports with event's property; see DialogicChipProvider.get_field_problem().
static func get_field_problem(event: DialogicEvent, property: String) -> DialogicChipInfo:
	for provider in get_providers():
		var info := provider.get_field_problem(event, property)
		if info and not info.problem.is_empty():
			return info
	return null


## Whether any provider says event affects later chips; false without providers. See
## DialogicChipProvider.affects_chip_context().
static func affects_chip_context(event: DialogicEvent) -> bool:
	for provider in get_providers():
		if provider.affects_chip_context(event):
			return true
	return false


## The characters in the conversation at context's event, as identifiers: every provider's cast
## there, or without providers the speakers of earlier text lines; see DialogicChipProvider.get_cast_at().
static func get_cast_at(context: DialogicChipContext) -> PackedStringArray:
	var cast := PackedStringArray()
	if has_providers():
		for provider in get_providers():
			for identifier in provider.get_cast_at(context):
				if not identifier in cast:
					cast.append(identifier)
		return cast
	var end := context.event_index if context.event_index >= 0 else context.events.size()
	for i in range(mini(end, context.events.size()) - 1, -1, -1):
		var identifier := ""
		if context.events[i] is DialogicTextEvent:
			identifier = (context.events[i] as DialogicTextEvent).character_identifier
		elif context.events[i] is DialogicCharacterEvent:
			var character := (context.events[i] as DialogicCharacterEvent).character
			identifier = character.get_identifier() if character else ""
		if not identifier.is_empty() and not identifier in cast:
			cast.append(identifier)
	return cast


## Every provider's timeline actions, in provider order; see DialogicChipProvider.get_timeline_actions().
static func get_timeline_actions() -> Array[DialogicTimelineAction]:
	var actions: Array[DialogicTimelineAction] = []
	for provider in get_providers():
		actions.append_array(provider.get_timeline_actions())
	return actions


# The command of shortcode when it is exactly one claimed shortcode; empty otherwise.
static func _get_command(shortcode: String) -> String:
	var found := shortcode_regex.search(shortcode)
	if found == null or found.get_start() != 0 or found.get_end() != shortcode.length():
		return ""
	return found.get_string("command") if get_provider(found.get_string("command")) else ""


## The command typed at the end of before_caret, an unescaped "[" and a claimed command (e.g.
## "[em"); empty when there is none, or while another claimed command still extends it.
static func get_typed_command(before_caret: String) -> String:
	var found := _typed_command_regex.search(before_caret)
	if found == null or get_provider(found.get_string("command")) == null:
		return ""
	var command := found.get_string("command")
	for other in _by_command:
		if other.length() > command.length() and other.begins_with(command):
			return ""
	return command


## raw with every claimed shortcode replaced by its chip label, for one-line previews.
static func to_display_text(raw: String, context: DialogicChipContext) -> String:
	if not has_providers():
		return raw
	var shown := ""
	var from := 0
	for found in shortcode_regex.search_all(raw):
		var info := describe(found.get_string(), context)
		if info == null:
			continue
		shown += raw.substr(from, found.get_start() - from) + info.label
		from = found.get_end()
	return shown + raw.substr(from)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var event_shortcodes: Array[String] = []
	for event in DialogicResourceUtil.get_event_cache():
		event_shortcodes.append(event.get_shortcode())
	for indexer in DialogicUtil.get_indexers():
		for path in indexer._get_chip_providers():
			var script := load(path) as Script
			var provider: DialogicChipProvider = null
			if script:
				provider = script.new() as DialogicChipProvider
			if provider == null:
				push_error("[Dialogic] Chip provider '%s' is missing or does not extend DialogicChipProvider." % path)
				continue
			_providers.append(provider)
			for command in provider.get_commands():
				if _by_command.has(command):
					push_error("[Dialogic] Chip command '%s' is claimed by both '%s' and '%s'." % [
							command, _by_command[command].get_script().resource_path, path])
					continue
				if command in event_shortcodes:
					push_error("[Dialogic] Chip command '%s' (%s) is an event's shortcode; its event lines would turn into chips." % [command, path])
					continue
				_by_command[command] = provider
