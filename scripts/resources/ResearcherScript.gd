class_name ResearcherScript
extends Resource
## Everything the Researcher says during a Trial, keyed by lifecycle beat.
##
## The Semantic Engine speaks through formal panels; the Researcher is the
## Trial's only human voice. Keeping every line in one resource keeps that
## voice consistent and lets writers revise it without touching presentation.
## Protocol-keyed entries use `ExperimentProtocol.protocol_id`.

@export_multiline var verb_selection: String = ""
@export_multiline var first_pair_draft: String = ""
@export_multiline var later_pair_draft: String = ""
## protocol_id -> one remark shown beneath the Engine's Experiment Brief.
@export var experiment_brief_remarks: Dictionary = {}
## protocol_id -> ordered lines for that Protocol's Thematic Moment.
@export var thematic_moments: Dictionary = {}
@export_multiline var collapse: String = ""
## Formatted with the Trial Winner's Subject id.
@export_multiline var sole_winner: String = ""
## Formatted with the Trial Winner's Subject id.
@export_multiline var collapse_winner: String = ""


func pair_draft_remark(round_number: int) -> String:
	return first_pair_draft if round_number <= 1 else later_pair_draft


func brief_remark(protocol: ExperimentProtocol) -> String:
	if protocol == null:
		return ""
	return str(experiment_brief_remarks.get(String(protocol.protocol_id), ""))


func thematic_lines(protocol: ExperimentProtocol) -> PackedStringArray:
	if protocol == null:
		return PackedStringArray()
	return PackedStringArray(thematic_moments.get(String(protocol.protocol_id), []))


func winner_remark(winner_id: int, decided_by_collapse: bool) -> String:
	var template: String = collapse_winner if decided_by_collapse else sole_winner
	return template % winner_id if template.contains("%d") else template
