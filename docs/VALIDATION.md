# Validation

VerbEndings targets Godot 4.3. Imports, runtime checks, and exports use that release because newer versions may rewrite scenes or resources incompatibly.

## Static Project Check

Run from the repository root:

```bash
python3 tools/validate_project.py
```

The validator checks the configured main scene and every `res://` resource reference in `.tscn` and `.gd` files. It does not execute GDScript, physics, signals, or deferred callbacks.

## Native Import And Parse Check

```bash
godot4.3 --headless --editor --path . --quit
```

The check passes only with a zero exit status and no `ERROR`, `SCRIPT ERROR`, or parse-error output.

## Runtime Smoke Check

```bash
timeout --signal=INT --kill-after=3s 8s godot4.3 --headless --path .
```

Exit status 124 is expected when `timeout` stops a healthy running process. The complete output must contain no runtime errors or unexpected warnings.

## Playtest Export Check

Godot 4.3 export templates must be installed. Build the supported Linux x86_64
playtest and run its exported main menu for a bounded smoke window with:

```bash
python3 tools/check_export.py --godot godot4.3
```

The command writes `build/linux/VerbEndings.x86_64`,
`build/linux/VerbEndings.pck`, and a copy of `docs/PLAYTEST.md`; verifies that
Godot 4.3 produced both runtime files; launches the executable outside the
editor; and rejects engine errors, script errors, parse errors and warnings.
The `build/` directory is ignored by Git. Use
`--output /tmp/verbendings-export/VerbEndings.x86_64` when a retained local
build is not required.

The tester-facing installation, host/join, Trial, diagnostic capture and smoke
procedure is [`docs/PLAYTEST.md`](PLAYTEST.md).

## Local Playtest Quick Start

Running the project opens the main menu. `resources/local_playtest.tres`
configures the local roster, seed, and developer quick start. The menu offers a
player-facing local Trial plus manual host and join flows. The local flow presents timed unique
Verb claims for the configured roster, each Pair Draft, authored Experiment
Briefs, the in-Experiment HUD, Result Announcements, Thematic Moments, and the
final winner.
Host and join use the entered address and port; the host starts after every
connected Subject has claimed a Verb.

The resource selects the Experiment Protocol used first by the developer quick
start, Trial seed, Subject count (one locally controlled Subject and up to eight
stationary participants), and preferred unique Verb assignments. Invalid or
duplicate preferred Verbs receive the first available Verb in canonical order.

The quick-start controls are:

- F5: start from the configured seed;
- F6: restart with the same seed; and
- F7: restart with the next seed.

During Laboratory Entry, Space Releases the locally controlled Subject from
its assigned Drop tube and WASD steers the descent. Every unreleased Subject
is automatically Released after a short presentation window so unattended
local participants cannot block the Trial.

The same seed reproduces the Protocol, global random stream used by current
Round layouts, roster identities, Verb assignments, and Pair or Self-Chain
state. Edit the `.tres` resource in the Godot inspector to change the supported
configuration without editing source code. This path uses the same domain
services as the programmatic ENet host/join flow but does not create a
multiplayer peer.

Run the player-facing Trial presentation suite with:

```bash
godot4.3 --headless --path . tests/TestTrialPresentation.tscn
```

It verifies the main menu and local/host/join entry points, timed unique Verb
claims, authoritative Pair Draft choices and odd-roster Self-Chains,
classification-free Experiment Briefs with the Researcher's remark and the
local Verb answer, viewport-contained lifecycle screens, the Stability/Verb
Expression/Objective/Round Score HUD with Verb and Partner identity,
non-colour Critical Stability and Destabilisation cues, the Collapse HUD,
individual Result Announcement rankings, host and client Thematic Moments, and
the build/seed diagnostics view.

Run the bounded session-summary suite with:

```bash
godot4.3 --headless --path . tests/TestSessionDiagnostics.tscn
```

It verifies build and seed identity, Protocol order, explicit lifecycle and
disconnect bounds, final result capture, valid JSON persistence, and exclusion
of addresses and machine-specific paths from the summary.

## Gameplay Tests

Run the shared Experiment lifecycle suite with:

```bash
godot4.3 --headless --path . tests/TestExperimentController.tscn
```

It verifies the contract every Protocol controller inherits: canonical
Elimination that keeps a Destabilised Subject out until Recall, Chain
Severance and its Collapse exemption, placement scoring before the result is
announced, single payment per Experiment, and performance ordering with a
stable Subject-id tie-break.

Run the Chain Severance suite with:

```bash
godot4.3 --headless --path . tests/TestChainSeverance.tscn
```

It verifies configurable once-only Severance Loss, the 1-Stability floor,
Self-Chain exemption, orphaned-Subject Overdrive state, and cost-free scheduled
and Collapse dissolution.

Run the focused Overdrive lifecycle suite with:

```bash
godot4.3 --headless --path . tests/TestOverdrive.tscn
```

It verifies Self-Chain entry, Collapse-wide entry, the exact 50% Verb
Expression cooldown, and cleanup when normal Pairing or Collapse resolution
ends Overdrive.

Run the Stability and Verb Expression suite with:

```bash
godot4.3 --headless --path . tests/TestStability.tscn
```

It verifies configurable Expression cost, the 1-Stability self-spend floor,
Critical Stability, external-Impact Destabilisation, Recall Restabilisation,
the always-on Stabilisation Rate and its baseline cap, and Material
absorption rules.

Run the Trial scoring and resolution suite with:

```bash
godot4.3 --headless --path . tests/TestTrialResolution.tscn
```

It verifies individual Round and Trial Scores, sole and tied First Place,
Collapse participation, protocol-authored Verb-Chain placement and bonus
sharing, Synergy-scaled shared rewards, an Eliminated Partner's shared result,
and single-payment odd-roster Self-Chains.

Run the complete non-presentation Trial lifecycle suite with:

```bash
godot4.3 --headless --path . tests/TestTrialLifecycle.tscn
```

It verifies deterministic three-Protocol sequencing, one Verb Selection,
three Pair Drafts, authored Experiment completion, Recall and result signals,
a Thematic Moment after every Result Announcement, an interactive Thematic
Moment that waits for acknowledgement before the next Pair Draft, distinct
Round Scores, cumulative Trial Scores, same-process replay, odd-roster
Self-Chains, sole First Place, and tied First Place handoff to the Collapse.

Run the Laboratory Entry, Drop, and Recall suite with:

```bash
godot4.3 --headless --path . tests/TestLaboratoryTransit.tscn
```

It verifies deterministic unique tube assignment, adjacent Pair tubes,
single-tube Self-Chains, the 24-Subject socket ceiling, independent Release,
steerable physics handoff, all-Subject Landing completion, floor collection
apertures, reversed-pressure Recall, and return to the Assignment Deck.

The Drop route check drives forward from every authored socket using the owning camera's initial heading. It checks floor contact inside the nearest pad in each Laboratory and repeats the Applied Attrition layout across five apparatus seeds.

```bash
godot4.3 --headless --fixed-fps 60 --path . tests/TestDropRoutes.tscn
```

Run the deterministic multiplayer scenario suite with:

```bash
python3 tests/run_multiplayer_scenarios.py --godot godot4.3 --seed 24680
```

The command runs every seeded scenario twice and rejects divergent Pairing,
score, lifecycle, Compound-entry, or final-result digests. Eight- and
nine-Subject scenarios drive the complete unique-Verb roster through Verb
Selection, all three Pair Drafts, Laboratory Entry, Expression spending,
Impact Destabilisation, Experiments, Recall, Result Announcements, and both
sole-winner and Collapse resolution. Twelve- and 24-Subject capacity scenarios
exercise the authored Compound entry sockets, physical spacing, seeded failure
order, and authoritative Collapse snapshot round trip. They deliberately do
not claim that the current nine-Verb roster supports a canonical Trial above
nine Subjects.

The same command launches a real headless ENet host and client through the
canonical three-Round lifecycle and compares their final replicated roster,
Verbs, Pair state, Stability, scores, Protocol history, lifecycle, and result.
A second real-peer scenario disconnects the client during an Experiment and
verifies that the host records the disconnect, safely releases the Subject,
and completes the Trial. A third real-peer scenario starts the Trial with
player-driven Pair Drafts: the client, which claimed its Verb last, must learn
from replicated state that it chooses first, then pairs with the host, and both
peers must reach the same Experiment Brief. The JSON summary includes per-scenario wall-clock
duration, physical socket spacing, divergence status, and disconnect count.
This is not a 24-peer soak and does not establish 24-Player support.

The focused real-peer runner remains available with:

```bash
python3 tests/run_network_session_test.py --godot godot4.3 --seed 24680
```

Run the Residual grammar suite with:

```bash
godot4.3 --headless --path . tests/TestResidualGrammar.tscn
```

It verifies seeded Adverb timing and selection, one-Verb and one-Adverb caps,
the separation of Assumption from self-development, and independently visible
behaviour changes on a Verbless Residual.

Run the Adaptive Containment entry and encounter-tool suite with:

```bash
godot4.3 --headless --path . tests/TestAdaptiveContainment.tscn
```

It verifies named physical entries through the specimen column, perimeter
pens, vents and wall cavities; concealed-to-threshold Residual staging; the
absence of a positional fallback; Subject-operated bait, emergency shutter
and defensive power effects; the retained configurable cadence and
strength curve; and the per-Subject ceiling on active Residuals, including
capacity freed by Destabilising a Residual.

Run the Experiment Protocol suite with:

```bash
godot4.3 --headless --path . tests/TestExperimentProtocols.tscn
```

It verifies deterministic seeded Protocol sequences, required authored fields,
explicit reward-sharing policies, and Experiment Brief terminology that does
not expose internal classifications.

Run the Sustained Exposure suite with:

```bash
godot4.3 --headless --path . tests/TestSustainedExposure.tscn
```

It verifies continuous atmospheric Stability Loss and eventual Destabilisation,
the absence of Impact-shed Material, survival-and-Material placement, all five
physics apparatuses as non-scoring traversal tools, elevated dispenser routes,
directional Impacts on floor reserves, single-use Material release and absorption, and an authored use for every Verb.

Run the local playtest bootstrap suite with:

```bash
godot4.3 --headless --path . tests/TestLocalPlaytestBootstrap.tscn
```

It verifies configured Protocol and seed selection, deterministic unique Verb
fallbacks, roster and actor identity, Pair and odd-roster Self-Chain state,
Overdrive, scoring reset, and same-seed/new-seed restart behaviour.

Run the animation adapter suite with:

```bash
godot4.3 --headless --path . tests/TestAnimationAdapter.tscn
```

It verifies in-place Subject movement, independent Verb colours on claims before and after spawn, and the body clip and twelve-frame sprite for each Expression. It also checks the return to locomotion, gameplay collision with hidden visuals, and single-Impact contact for the jelly arm, the proxy and marked or unmarked production clips.

Run the Compound topology and spatial-contract suite with:

```bash
godot4.3 --headless --path . tests/TestCompound.tscn
```

It verifies the Central Core, Assignment Deck, three 52 m Test Floors,
separator shutters, closed perimeter route, 30-degree dome modules, three
distinct and recoverable Landing strategies per Laboratory, route redundancy,
24-Subject floor-area allowance, non-colour cue hooks, cross-layer visibility
hooks, normal-Round confinement, retained Laboratory node identity, environment
kit naming and origins, metric contracts, and Godot-owned collision.

Run the facility state ledger suite with:

```bash
godot4.3 --headless --path . tests/TestFacilityStateLedger.tscn
```

It verifies deterministic named transitions across the four presentation
layers, retained authored Laboratory state, ordered prop thresholds,
cosmetic-only structural state, explicit collision state, final-route preservation,
Objective-safe and non-restorative event overlays, overlay channel conflict
rejection, and Compound consumption of accepted transitions.

Run the Compound-wide Collapse suite with:

```bash
godot4.3 --headless --path . tests/TestCollapseCompound.tscn
```

It verifies reproducible and unique fair entry sockets, comparable initial
hazard exposure, protected orientation, Assignment Deck sealing, staged
perimeter and Core access, warned facility-ledger failures, route redundancy,
permanent Elimination, and deterministic simultaneous final Eliminations.

Run the Material Dispenser visual-boundary suite with:

```bash
godot4.3 --headless --path . tests/TestMaterialDispenser.tscn
```

It instantiates the production scene and verifies the imported GLB `Visual`
child exists with mesh instances and no collision descendants, the Godot-owned
cylinder collision remains outside `Visual` and enabled while `Visual` is
hidden, the overall presentation bounds (approximately 1.6 m wide, 2.0 m high,
floor offset zero, depth no more than 1.92 m, front extent approximately
1.1 m in Godot +Z), the 8,000-to-15,000 production-preparation triangle budget,
the expected surface materials, the `DispenseSocket` alignment, and dispensing
Material at the socket while `Visual` is hidden. Tight physical tolerances retain
the authored envelope while the triangle range permits deliberate topology
revision.

Run the Compound lifetime and teardown regression twice with:

```bash
python3 tests/run_compound_lifetime_test.py --godot godot4.3 --attempts 2
```

It verifies direct Compound teardown and twelve repeated Environment, PVP, and PVE
Round transitions while retaining Laboratory identity, authored state, one
active Round, and correct Player placement. The subprocess wrapper rejects
Godot errors and warnings even when the engine exits with status zero.

Run the environment-kit live-rebuild regression twice with:

```bash
python3 -m unittest tests/test_environment_kit_piece_rebuild_runner.py
python3 tests/run_environment_kit_piece_rebuild_test.py \
  --godot godot4.3 --attempts 2 --timeout-seconds 30
```

The focused Python suite verifies runner validation, timeout classification,
and process-group cleanup. The Godot regression rebuilds collidable and
collision-disabled kit pieces, waits beyond deferred node deletion, and
materially checks for a live non-empty visual mesh and the expected live
gameplay collision state. Each attempt has a positive configurable wall-clock
limit (30 seconds by default). On timeout the wrapper terminates and reaps the
Godot process group, reports captured output, and fails the attempt even if its
success marker was already printed. On Linux, the wrapper temporarily acts as
a child subreaper so orphaned descendants in the process group are also reaped
before the attempt finishes. The wrapper also rejects Godot errors and warnings
even when the engine exits with status zero.

For graphical inspection, run:

```bash
godot4.3 --path .
```

## Scripted Gameplay Driver

`.claude/skills/verify/` drives the running game through player input and
captures evidence. Its wrapper checks prerequisites, builds the import cache,
and runs plain-text journeys against the real main scene with a real renderer:

```bash
.claude/skills/verify/scripts/verify.sh doctor
.claude/skills/verify/scripts/verify.sh prepare
.claude/skills/verify/scripts/verify.sh run .claude/skills/verify/journeys/local-trial-entry.steps
```

Each run isolates `user://` under `/tmp/verbendings-verify/<run-id>/data`,
writes screenshots, UI snapshots and logs to
`/tmp/verbendings-verify/<run-id>/evidence`, and fails on any engine error.
The maintained journeys and their player-facing proof criteria are indexed in
`.claude/skills/verify/features/README.md`. A graphical session is required.

## Continuous Integration

GitHub Actions runs the static, native import and parse, and timed runtime
checks on every push and pull request. CI pins Godot 4.3.0 and exposes the
engine as `godot`, so the equivalent native commands there are:

```bash
godot --headless --editor --path . --quit
timeout --signal=INT --kill-after=3s 8s godot --headless --path .
```

Focused gameplay test suites run as separate steps after the runtime smoke
check in `.github/workflows/validation.yml`, including the Material Dispenser
visual-boundary and session-diagnostics suites. CI installs the Godot 4.3
export templates, runs the same Linux export-and-launch check, and uploads the
playtest build and runbook as `VerbEndings-linux-x86_64`. New suites belong
alongside the existing focused steps, keeping failures isolated while using
the same pinned engine and imported project.

Static and headless checks do not establish visual correctness, control quality, internet traversal, latency quality, large-roster multiplayer correctness, or representative performance. Compound silhouette readability during a Drop, comfortable 8–12 Subject use, practical 24-Subject circulation, route legibility, and cross-layer sightline quality require graphical inspection and human playtesting.

The Godot and Python gate steps pipe their output through `tee` into `$LOG_DIR/<step-name>.log` (`cmd 2>&1 | tee "${LOG_DIR:?LOG_DIR is required}/<name>.log"`): the native import check, the runtime smoke check, every focused Godot suite, the deterministic multiplayer and compound-lifetime runners, the environment-kit rebuild runner and Godot regression, and the Linux export check. The `Scripted check tests` and `Verify gate tests` steps run plain `python3 -m unittest` with no `tee`. The Prepare Godot logs step creates `$RUNNER_TEMP/godot-logs` and sets `LOG_DIR`; a teed step fails immediately when `LOG_DIR` is unset. The `bash -eo pipefail {0}` default shell propagates a non-zero exit from either the command or `tee`, so a log write failure fails every teed step, including the runtime smoke step, which also checks its `tee` status explicitly after accepting exit 0 or 124 from `timeout`; the log is flushed synchronously before the step ends. The Check Godot logs step and the uploaded `godot-logs` artefact consume those files, and `tools/checks/godot_log_allowlist.txt` matches them by file name.

## Scripted Checks

Run the asset boundary, LFS pointer, and provenance checks from the repository root:

```bash
python3 tools/checks/run_all.py
python3 tools/checks/run_all.py --logs /path/to/logs
```

The optional log check reports Godot errors and warnings. Entries in
`tools/checks/godot_log_allowlist.txt` require a log-name glob, regular expression,
and reason; strict mode rejects entries that match nothing. The provenance
baseline in `tools/checks/provenance_baseline.txt` contains only existing
exceptions. Remove an entry when its asset gains provenance or is removed; new
assets require provenance instead of a baseline entry. The check compares against `origin/main` by default (override with `--base REF`) and fails if the base ref cannot be resolved. When the base ref has no baseline file, the current baseline is accepted as the initial baseline.

## Verify Gate

The `Verify gate` workflow evaluates the pull request head SHA against the latest
`verify/verbendings` commit status. It accepts a successful status whose
`PASS` description names that SHA and whose creator is listed in
`tools/checks/verify_gate_posters.txt`. The latest `validate` check by ID for the head must be completed successfully; an absent, incomplete, or otherwise concluded check blocks the gate. A new head requires its own verification status. The pull_request job checks out the head SHA and runs `tools/checks/verify_gate.py` with read-only permissions.

When Validation completes, a separate `rerun-verify-gate` job (with `actions: write` and `pull-requests: read`, and no checkout or pull request code) resolves the associated pull request in this order. It first selects an entry of the `workflow_run` event's `pull_requests` list whose `head.sha` equals the Validation head SHA, looks that pull request up by number and uses its `head.sha` when it is open. If that list has no match it falls back to the commits API lookup for the Validation head SHA, matching open pull requests whose head SHA or merge-commit SHA equals it, and uses that pull request's head SHA. If still nothing resolves it looks up the event entry by number and exits successfully without rerunning when that pull request is not open. Otherwise, for a `pull_request` Validation completion with no resolved open pull request it fails visibly; for a `push` (or any other) completion with no resolved pull request it exits successfully without rerunning. It then reruns the latest `pull_request`-event `Verify gate` run for the pull request head SHA with `gh run rerun` after each Validation completion, trying the Validation head SHA as the `--commit` filter when no run is labelled with the head SHA, and waiting (bounded, up to about a minute) while that run is still in progress. If an open pull request is resolved but no `pull_request` rerun target is found, or the latest run is still not `completed` after the bounded wait, it fails visibly instead of succeeding silently. A `workflow_run` check is associated with the default branch, so it does not replace the pull request check on the head SHA; the rerun refreshes the pull request's own `Verify gate` check so it reflects the latest `validate` result for that head.

The `workflow_run` definition is read from the default branch, so changes to this rerun behaviour take effect only after they merge. The workflow definition and gate script are editable by the pull request author, so protection should also restrict workflow changes when `verify-gate` is a required check.

A verifier with permission to post commit statuses can record a result and
request a gate rerun with:

```bash
python3 tools/checks/verify_gate.py attest --repo OWNER/REPO --sha FULL_SHA \
  --pr NUMBER --verdict pass --report-url-or-path REPORT
```

Use `--verdict blocked` for a blocked result. When supplied, `--pr` checks the
current pull request head before posting. A report URL is attached to the status;
a local report path is not uploaded. The command reruns the latest completed gate run it can associate with the exact head SHA, and reports a failure if no such run is found.
