# Zanya Fork of Dialogic

This is Dialogic forked for the Zanya games (nlr1, lewd-vn), branch `zanya` of `C:\Coding Projects\dialogical`. Upstream's timeline editor did not scale to timelines of thousands of events, and the developer wants free rein on editor UX, so the fork rebuilds the visual timeline editor and adds editor extension points. Paths below are relative to `addons/dialogic/`.

## Ground rules

- **Formats and public names stay upstream's where they can.** `.dtl` and `.dch` files, event shortcodes and public class names keep upstream's shape, so upstream timelines open here and upstream patches can still be taken. Questions are the one break (see Questions): an upstream timeline's bare choices load wrapped in questions, and a timeline saved here carries `?` lines upstream can't read.
- **Project styling never lives here.** Colors, fonts and game look belong to the project's theme or its `dialogic_additions`, because anything in this folder is overwritten by the next sync and shared by every game.
- **Fork code never statically names a game or suite class.** The game's Dialogic extensions extend fork classes (`DialogicEvent`, `DialogicIndexer`, `DialogicSubsystem`), so a fork script that names one of theirs closes a cycle, and a cycle in GDScript's class registration leaves classes unregistered and the editor full of parse errors. The fork inverts instead:
  - fork virtuals on its own bases, which game events override: `DialogicEvent._get_editor_layout_units()`, `DialogicEvent._get_editor_shortcut()`;
  - fork abstracts a project registers through its indexer: `DialogicChipProvider` via `DialogicIndexer._get_chip_providers()` (`Core/index_class.gd`), `DialogicChoiceRequirements` (`Modules/Choice/subsystem_choice_requirements.gd`) via `_get_subsystems()` under `SUBSYSTEM_NAME`.
  - `ZUtils` (the suite's `addons/zutils/`, used by `Modules/Choice/`) is the one exception: it is a dependency-free leaf every Zanya project carries, so naming it can't close a cycle.

## Questions

A question (`Modules/Choice/event_question.gd`, `DialogicQuestionEvent`, a `?` line) holds its choices as its children and owns what belongs to the question as a whole: its name (a jump target), cue, Picked before and mode. It exists because those used to live on whichever choice came first, so reordering choices moved them and every choice carried fields only one used. A choice holds only its own data.

- **Every choice has a question.** `DialogicTimeline.process()` wraps a run of bare choices (upstream's format, or hand-typed lines) in one (`_wrap_bare_choices()`, the question from `DialogicChoiceEvent._create_question()`), so runtime and editor have one path. The editor keeps it that way: inserts and moves never put anything but a choice directly inside a question, or a choice outside one (`_get_outside_question_index()`, `move_rows_to_index()`).
- **Modes.** Branch plays the picked choice and moves on. Explore (`explores`) asks again after each choice's branch, through `DialogicEvent._get_branch_return_index()`, and always offers a Continue (the Choices subsystem adds it last) so the player decides when they're done; a choice marked `exits` moves on instead. A kind with its own class is a mode too: the suite's exclusive question claims `?` lines carrying `mode="exclusive"` (`_get_mode_words()`, `has_mode_word()`). The bar's Mode field lists every mode of every registered kind; picking another kind swaps the question and its choices in one undo step (`set_question_kind()`), copying what the kinds share. New questions start in the project's `dialogic/choices/new_question_mode`.
- **Said choices.** With `dialogic/choices/said_speaker` set, a picked choice plays as that character's line before its branch, in the choice's `bubble_style`, advancing on its own (`_say_choice()` in `subsystem_choices.gd`), so the player's character is seen to say it. Empty, the default, keeps upstream's straight-into-the-branch. A choice that is an action, not speech, turns `said` off (`[said="false"]`, the field hidden while no speaker is set): it goes straight into its branch and History records it as upstream does; the choice info's `said` tells layouts which is which (`is_said()`). The player has already read a said choice, so it takes `dialogic/choices/said_pace_ratio` of an ordinary line's time: `DialogicTextEvent.pace_ratio`, passed to `update_dialog_text()`, scales the letter speed and relative pauses after the player's text speed, and `DialogicAutoAdvance.delay_ratio_for_current_event` scales the calculated hold after their delay modifier. Both reset with the next line; an `[aa=]` override and a voiced line ignore the ratio, so a voice sets its own pace. Buttons prefix thought and yell choices (`thought_prefix`, `yell_prefix`), and `choice_highlighted` fires for the autofocused choice too, unlike `choice_hovered`, so a layout can preview what the highlighted choice will say.
- **Explained choices.** The choice info carries `requirement_uid`, so a game's button can tell players what unlocked a choice (the suite's `DialogueChoiceButton`). A game that does turns on `dialogic/choices/warn_on_conditions`, which badges choices whose string condition can't be explained that way. Off, the default, changes nothing.
- **In the editor** a question's row is its group bar alone, its fields in the bar, its choices one level in as the group's members (`Row.group_starter`, `group_members`). Its end row and each choice's end row use `ui_choice_end.tscn`, whose "+" adds a choice of the question's kind; an Explore choice's end reads "↩" and the question's name.

## Visual timeline editor

`Editor/TimelineEditor/VisualEditor/timeline_editor_visual.gd` (`DialogicVisualTimelineEditor`) is the orchestrator: it loads the timeline into the row model, builds and frees blocks around the view, and owns undo, the palette and the label section. Read the files below for the parts it composes.

### Row model

`timeline_row_model.gd` (`DialogicTimelineRowModel`) holds the timeline as data: order, nesting (`parent`, `end`, `opener`), questions as groups, collapse and group fold, the filter, selection, flashes, and each row's offset. It never touches nodes, so it runs ahead of what is built and can be tested alone. Rows are keyed by event: `get_row(event)`.

- Outside code goes through row APIs, never `%Timeline` child indexes: `get_row()`, `get_row_at_y()`, `get_offset()`, `DialogicTimelineArea.get_rows_between()`, and `DialogicVisualTimelineEditor.ensure_entry()` when a node is truly needed (focus a field, select text). Child order is not timeline order, because pooled blocks park at the end.
- A `Row` held across frames may have left the model (undo, reload, `clear()`), so a holder checks `rows.get_row(row.event) == row` before use, and code that clears the model also drops the rows it held (the palette's label rows, search matches, the scroll anchor).
- State a block shows but must survive the block's freeing (`properties_open`, `collapsed`, `flash`) lives on the `Row`, because blocks come and go with the scroll.

### Virtualization

Only rows near the view have blocks. `_update_window()` builds the view's rows first, then an overscan nearest-first inside `BUILD_BUDGET_USEC` a frame, and frees blocks past `KEEP_OVERSCAN`; rows pinned by `ensure_entry()` or a focused field stay built. A freed block goes to a pool per event script (`_free_entry()`), and the next row of that type takes it with `_take_pooled()` and `DialogicEventBlock.rebind()`; `release()` detaches it from its event first, so a late edit can't reach the wrong row. A block for an event just added by a button is built fresh, for autofocus.

`%Timeline` is a `DialogicTimelineRows` (`timeline_rows.gd`): a VBox-like stack that leaves row widths out of its minimum, so one too-wide row overflows alone instead of widening every row.

### Height and span prediction

Unbuilt rows still need heights for the scroll extent, Collapse, and the minimap. `row_metrics.gd` (`DialogicRowMetrics`) predicts them.

- Layout decisions are static functions both the block and the prediction call: `hugs_right()`, `decide_inline()`, `decide_rise()`, `get_hug_room()`, `get_body_extent()`, `get_indent_width()`, `has_end_margin()`. What fonts can't tell (a type's header, panel and body chrome) is learned from built blocks with `learn()`, keyed by the row state that changes it, and per layout unit from `_get_editor_layout_units()`.
- Each row's span, the part of its width its content covers, is predicted the same way and drawn by the minimap.
- **Change a block's layout through those shared functions, never beside them,** because a block that decides differently from its prediction makes rows jump as they build and the minimap lie. A setting that changes row size joins `LAYOUT_SETTINGS`, so learned shapes are cleared when it moves.
- **A new block's first height is read by `_settle_rows()`, the frame after it builds,** never from `resized` mid-build, because a block passes through part-built and last-row layouts while it builds and sorts, and the minimap draws the first layout change of a frame. Later resizes report at once, so the scroll anchor follows them.
- Proof is the real-content probe's `metrics` and `spans` modes (see Verifying changes): predicted against built heights and spans, at several widths.

### Scrolling and jumps

`TimelineArea.gd` (`DialogicTimelineArea`) is the scroll container; it also draws branch lines and runs drags.

- `scroll_to_row(row, fraction)` scrolls a row into the room below the sticky rows, solving with the sticky stack, whose height depends on the scroll. `KEEP_VISIBLE` scrolls the least; `jump_to_row()` puts the row `JUMP_FRACTION` down the room and flashes it, so the eye finds where it landed.
- `anchor_row()` holds a row still in the view while rows above it swap predicted for measured heights; every scroll re-anchors at the view's top. That is what keeps virtualized scrolling from drifting.
- The timeline is never wider than the view: `horizontal_scroll_mode` is off and a block's `%HeaderContent` is an `HFlowContainer`, so header fields wrap. Horizontal scrolling would hide the right-hugging dialogue the layout is built around.

### Sticky headers

`sticky_headers.gd` (`DialogicStickyHeaders`) pins one row per branch around the topmost visible event, up to `MAX_ROWS`. Each is a real `DialogicEventBlock` whose `mirror_of` names the timeline row it copies, so it looks the same and stays editable; edits route back through the editor. A question shows as its pill beside its choice's header, so one row stands for both, and as a pill-only row while its own choices are at the top. Copies leaving the context are cached for `CACHE_CHANGES` row-set changes and pooled after, because building a choice copy costs a scroll frame. A click jumps to the row. Everything reads the row model, so a sticky row shows whether or not its source is built.

### Minimap

`timeline_minimap.gd` (`DialogicTimelineMinimap`) replaces the vertical scroll bar with a code-editor style overview of bars in event colors and a viewport box. Past the height that fits, it compresses down to `minimap_min_compression`, then scrolls so the view stays at the map's center. A press jumps to the row under it, a drag pans; the real scroll bar beside it is for long moves. `LabelStrip`, left of the map, shows named jump targets (labels and named questions, from `DialogicJumpLinks`) and jumps to them; nested or crowded ones take further columns, up to a cap. A question's row, its bar, draws from its indent to the map's edge, so questions stand out, with each choice's own bar under it. A type never built borrows the learned shape of the event class it extends (`_resolve_type_key()`: an Exclusive Choice reads Choice's), so its rows don't jump when first scrolled to. It reads rows, offsets and spans from the row model, never from blocks, and draws only the bars in range (`get_bars()`).

### Palette and labels

The palette's label section (`#region CONTENT LIST` in `timeline_editor_visual.gd`) lists the named jump targets, labels and named questions; a click calls `jump_to_label_row()`, which opens collapses and folds around it. `_update_current_label()` highlights the label being read by bisecting row offsets, so it stays cheap per scroll frame; `_hold_current_label()` keeps a jumped-to label current when the scroll clamps. `label_list_popout.gd` (`DialogicLabelListPopout`) redraws names the collapsed palette elides at full length while hovered.

Right-clicking an event's palette button opens `event_color_popup.gd` (`DialogicEventColorPopup`) to set the user's color for that event. An event's color resolves in `DialogicUtil.get_event_color()`: the user's override (per user, by event script UID), else the palette color named by `set_default_color()`, else the `event_color` its script set. A new event sets its own `event_color` to stand apart from the palette groups. Blocks color themselves when built, so the built ones rebuild when the popup closes.

### Jumps

A jump targets anything that names itself through `DialogicEvent._get_jump_target_name()`: a label, or a named question, which is asked again. Names are unique per timeline, because a jump goes to the first match: committing a field marked `jump_target` gives a colliding name a number (`DialogicJumpTargetRename.get_unique_name()`), then rewrites this timeline's jumps through their rows and other timelines' on disk, as one undo step whose undo renames everything back (`commit_jump_target_name()` in `timeline_editor_visual.gd`). It runs on commit, not per keystroke, so half-typed names rewrite nothing. `_on_jump_target_renamed()` lets an event rename what is named after it (an exclusive question's choice flag).

`jump_links.gd` (`DialogicJumpLinks`) indexes which jumps reach which targets: this timeline's from its rows on every content update, other timelines' from their files when it opens. A Jump's button goes to its target, opening that timeline if needed; a target's button, shown while a jump aims at it, returns to the jump last arrived from, and hovering it lists them all (`jump_sources_popup.gd`). Sources are kept as a timeline path and an ordinal among its jumps to that target, since rows don't survive a reload. With one row selected, the minimap's label strip joins it and its jumps in one notched line, with a target icon left of the target's bar; a selected branch or group gets a span line along the strip's map edge (`set_highlight()`).

A field whose display_info has `issue` (a missing value) marks its row's minimap bar with a ringed red dot. Rows judge their issues from the event alone (`Row.has_issue()`), once per edit (`forget_issues()`), because the map asks for every row it draws.

### Visual settings

`visual_editor_settings.gd` (`DialogicVisualEditorSettings`) is the per-user look, saved as one Dictionary under `SETTING`. To add a setting, add a `Definition` to `DEFINITIONS` (label, section, tooltip, kind, range) and a var whose setter calls `_changed()`; `DialogicVisualEditorSettingsPanel` builds its row. Consumers listen to `changed(key)` and skip keys they don't read, because every slider tick emits. A `Kind.FILE` row reuses the event editor's file field with filesystem access, since a per-user setting never ships and needn't live in the project. `timeline_background.gd` (`DialogicTimelineBackground`) draws the user's background image under the rows with a reverse vignette, so it frames the timeline without sitting under the text. Its blur is baked into the texture when the image or blur setting changes (a shrink and cubic upscale), never per frame.

### Feedback

`Editor/Events/EventBlock/event_block.gd` (`DialogicEventBlock`) draws the row background: a soft edge gradient on hovered and selected rows (`EDGE_ALPHA_SCALE`), and a flash on added, restored and jumped-to rows through `flash_rows()`. The flash lives on the `Row`, so a block built mid-fade continues it.

## Extension points

- **Chips** (`Editor/TimelineEditor/Chips/`): a `DialogicChipProvider` claims shortcode commands, describes each chip (`describe()` → `DialogicChipInfo`) from a `DialogicChipContext`, fills the search popup, and can add toolbar buttons (`get_timeline_actions()`). Its optional hooks are documented in `chip_provider.gd`. Without a provider, shortcodes stay plain text. nlr1's `conversation_chip_provider.gd` is the full example.
- **Reveal effects** (`Modules/Text/reveal_effect.gd`, `reveal_spans.gd`): a `DialogicRevealEffect` animates letters as the typewriter reaches them. A DialogText's `reveal_effect` wraps every line; ones listed in `dialogic/text/custom_bbcode_effects` are tags writers put around words. Each letter belongs to its innermost reveal tag, because RichTextLabel chains nested effects and the outer would otherwise animate it twice. A tag's `letter_pace_scale` shrinks the reveal times inside it only, relative to the line's pacing so it holds when the reader changes text speed, because the engine hides letters past `visible_characters` whatever an effect says. Tag outlines go in as `[outline_size]` and `[outline_color]` tags, because an effect can fade an outline but not draw or recolour one. Colours mix over the text's own rather than multiply, so dark text can start tinted. The reader's `reduced_text_motion` Dialogic setting drops the motion and keeps colour and fades. In the timeline editors Ctrl+/ (`Editor/TimelineEditor/reveal_tag_menu.gd`) wraps the selection in a listed reveal tag; comment toggling keeps Ctrl+K.
- **Typing sounds in late textboxes:** the Text subsystem keeps the line's `typing_sound_mood` and a TypeSounds node applies it when ready, because a speech bubble opened for a line exists only after the mood was sent.
- **Event editor hooks** on `DialogicEvent` (`Resources/event.gd`): `_get_editor_layout_units()` for bodies that repeat a part per item, so heights predict from the count; `_get_editor_shortcut()` for a key that adds the event, and `_take_editor_shortcut()` for an event that, while it is the one selected, uses its key to grow instead of adding another. `_get_jump_target_name()` and `_on_jump_target_renamed()` make an event a jump target (see Jumps).
- **`display_info` keys** (e.g. `autofocus`, `font_scale`, `inline_when_fits`, `dialogue`) shape how a field builds; grep `display_info.get(` in `event_block.gd` for the set, and see `event_text.gd` and `event_label.gd` for typical use. Enter moves the writer on without the mouse: `enter_focuses` names a property Enter jumps to while it is empty, and a branch opener's `autofocus` field hands Enter down to the first event in its branch, which takes its own `autofocus` field while empty (`hand_off_focus()`); an empty branch gets a new text line. `no_enter_handoff` opts a field out. `jump_target` marks a target's name field, `issue` a field that shows a problem, and `go_to_jump` a header button that follows the event's jump. `no_line_breaks` on a line (a choice's, which its timeline line stores on one line) wraps it but turns Enter into that hand-off instead of a new line. A block builds its body's content with its header but its properties only when their panel opens, because a choice's properties cost more than the rest of its block.
- **Custom fields:** `ValueType.CUSTOM` with `display_info.path` to a scene whose root extends `DialogicVisualEditorField` (`Editor/Events/event_field.gd`).
- **Questions:** a question kind subclasses `DialogicQuestionEvent` (`_get_mode_words()`, `_create_choice()`, `_is_question_closed()`), its choices `DialogicChoiceEvent` (`_create_question()`, `_on_chosen()`); see Questions.
- **Runtime:** `DialogicChoiceRequirements` decides choice requirements by UID; the Text subsystem's `text_restored` signal (`Modules/Text/subsystem_text.gd`) lets a game layer rewrite a line after a load or style change.

## Traps

- **A character style that rebuilds the layout loses its portraits' state.** A text line switches to its speaker's own `style`, and when that style shares no inheritance root with the running one, `load_style()` frees the layout and restores the portraits into a new one. Nothing packs their state first (`get_extra_state()` is filled only when a save loads), so each portrait's `_load_state()` gets an empty dictionary. `layered_portrait.gd` then hides every layer, and a game's own portrait scene may fall back to its default look. Until that is fixed here, by packing extra state before the layout is freed, give characters the style their timelines launch in, or one that shares its root.

## Performance principles

Measurements behind each live in nlr1 `documentation/optimization_journal_editor.md`.

- **Hold what a hot getter loads,** because `load()` caches only while something holds the resource, so a getter over an unheld file re-parses it on every call. Hold it at the source; a cache in the reader fixes one caller and adds invalidation.
- **Pooled blocks park hidden in `%Timeline`,** because leaving and re-entering the tree costs milliseconds per block while a hidden child costs almost nothing. A hidden holder node doesn't help: moving into it is a reparent.
- **Per-frame work is O(visible), never O(rows),** because the target timelines have thousands of rows. Read offsets and spans from the row model, bisect, and draw in range.
- **Settings reads are cached,** because the editor settings file was parsed on every read and that alone cost a scroll frame. `DialogicUtil._get_editor_settings_file()` parses once and `set_editor_setting()` updates it in place.

## Verifying changes

Judge on real content, because stub timelines miss the shapes (long dialogue, dense choices, relationship rows) where predictions and frame costs go wrong.

- `C:\Coding Projects\dialogical_probe_virt` and its copies `dialogical_probe_chips` and `dialogical_probe_pal` are probe projects that run the developer's real huge timeline headless in the editor (`real_probe.gd`, timeline from nlr1 `content/sandbox/huge_timeline/`). Each has its own user dir, so they run in parallel; one agent per probe at a time.
- `scratch/run2.ps1 -Name x -Flags "--real --real-metrics"` runs one mode; `scratch/b1_regress.ps1` copies an addon in and runs the six regression modes; `_pal`'s `scratch/regress_batch.ps1 -Tag x -Source <addon>` runs them in one launch and splits the logs.
- Modes: `metrics` (predicted against built heights), `scroll` and `grow` (traces while scrolling and building), `rel` (relationship rows), `spans` (minimap spans), `bar` (scroll bar and extent). Feature probes (`k1`, `o1`, `p1`, `l1`, `chips`, ...) are listed in `real_probe.gd`.
- **Rescan the class cache after copying in an addon with new class names** (`run2.ps1 -Scan`), because the probe scripts fail to parse against a stale cache and every mode then silently times out.
- **A probe that flips an editor setting restores it,** because all Dialogic editor settings share `user://dialogic/editor_settings.cfg` and a flipped one changes every later mode's results.

## Syncing into the game projects

Game projects take a pinned `zanya` commit, never a working tree another agent is in.

1. Run steps 2-4 inside an agent restart request (nlr1: `addons/agent_restart/architecture_agent_restart.md`), because a live editor saves stale state over the copy. The user presses one button when they reach a stopping point, instead of leaving the editor closed while you wait.
2. `git archive` the pinned commit's `addons/dialogic` to a temp folder, then `robocopy <temp> <project>\addons\dialogic /MIR /XF *.import`, so the project keeps its own import files.
3. Back up `project_time_tracker.json` before and restore it after, because the headless runs write to it.
4. Run two `--headless --editor --import` scans. The first after a new class name shows one-time compile errors while the class cache catches up; the second must be clean.
5. In nlr1, run GUT. Commit the sync naming the fork commit.

Suite-side Dialogic events (`zanya_game_core/dialogue/`) sync separately, through `godot-zanya-suite`'s `tools/zanya-sync.ps1`.
