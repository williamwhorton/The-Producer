# AI-agent development workflow

**Status:** Cloud-first working baseline (provisional beyond the smoke test). **Decision:** [ADR-0003](decisions/ADR-0003-cloud-first-agent-development.md), which supersedes the local model choice in [ADR-0001](decisions/ADR-0001-local-agent-model-selection.md). This is a **development tooling** decision, not a production game-engine or in-game inference decision.

## Environment and default setup
- Bazzite Linux; the Creative Director runs **OpenCode from the terminal (native CLI, not Flatpak)**. The default **implementation agent is OpenCode's standard Build role using a cloud coding model connected through ChatGPT sign-in**. Verify the actual selected provider/model at each session start; model availability and plan limits may change.
- The existing project-local profiles under `.opencode/agents/` remain available for specialized duties, but they were tuned in part for local-model tool compatibility. **Do not assume `producer-developer` is equivalent to the verified Build configuration.** Do not modify these profiles just to make a particular task appear successful.
- Local LM Studio models are **not** routine development, lead, architect, or review defaults. They may be evaluated for optional bounded tasks, but local inference is no longer a dependency for project delivery.
- Keep credentials, ChatGPT session tokens, API keys, provider secrets, model weights, and machine-specific local paths out of Git.
- Cloud-based **development assistance** does not authorize cloud inference, cloud service dependencies, or paid API calls in the **shipped game**; game architecture decisions remain governed by their own requirements and approvals.

## Role assignments (provisional)
| Responsibility | Default | Evidence and limits |
|---|---|---|
| Implementation and self-debugging | OpenCode **Build**, ChatGPT-connected cloud coding model | The reported ~2-minute minimal Godot test passed; the Issue #13 corrective 2D prototype was independently reviewed, launched on the Creative Director's Linux desktop, and merged via PR #72; broader autonomy remains unproven |
| Reviewer / QA | Fresh cloud-model session with **read-only** tools/permissions, separate from implementation | Review actual diff, exact issue and parent constraints; confirm errors independently where possible; no automatic approval |
| Lead / Producer | Cloud assistant with project-local `producer-lead` instructions | Triage approved issues, maintain dependencies, and prepare/track handoffs. **Automatic Build/Reviewer dispatch is not implemented yet**; see [orchestration design](agent-orchestration.md) |
| Architect | Cloud assistant; project-specific role instructions as appropriate | Evaluate tradeoffs and ADRs; cannot select production architecture without Creative Director approval |
| Automated verification | Local Godot CLI, tests and CI | No LLM required; cannot substitute headless checks for rendered visual acceptance |
| Creative Director | Human | Approves scope, accepts visual work, makes architecture decisions and merges PRs |

A reviewer can share the **same underlying model** as the developer if it uses a **fresh independent session**, has read-only access, and inspects source code and actual evidence instead of inheriting the developer's claims. Cross-model review is optional, not a prerequisite. Existing specialized agent profiles must be checked for effective permissions before use.

## Evidence and rationale
- Earlier local-model utility work showed some success, but the subsequent Issue #13 minimal Godot GUI assignment repeatedly failed despite direct tool access, execution errors and substantial human intervention. The reviewer also raised incorrect scope requirements and missed observable defects.
- On **2026-11-23**, a **ChatGPT-connected cloud coding model in OpenCode Build** reportedly completed a separate minimal Godot capability test in **about two minutes**, with a successful independent launch and visible markers, and no implementation debugging required from the Creative Director.
- The same workflow subsequently delivered the corrective Issue #13 2D isometric prototype in [PR #72](https://github.com/williamwhorton/The-Producer/pull/72), with exact-fixture tests and rendered GUI evidence. An independent Reviewer found no confirmed defects, the Creative Director launched the scene on the native Bazzite desktop, and the PR was merged. This improves confidence in bounded feature delivery but does not yet validate unattended multi-agent coordination.
- **Both model and agent role changed**, and the tasks were not benchmark-controlled. The result establishes a practical working baseline, not proof that either component alone caused the improvement or that larger autonomous features will succeed.
- Preserve the historical experiments and their limitations in ADR-0001. Prefer observed task completion and human intervention per accepted deliverable over parameter-count comparisons or theoretical throughput.

## Cost and tool boundaries
- **Preferred initial funding:** existing ChatGPT subscription through supported OpenCode sign-in, subject to subscription and usage limits. Sign-in does not imply unlimited access or unrestricted API billing.
- **No paid API credits, automatic top-ups, new subscriptions, or paid provider fallback without explicit Creative Director approval.** Check the selected provider before running long tasks; report when plan limits or billing could force a change.
- Use the built-in **Build** agent for the known working implementation path; do not transfer experimental local-model `execute`/tool-routing restrictions into Build without evidence of need.
- At session start verify `git rev-parse --show-toplevel`, `git status --short --branch`, exact issue contents, and actual access to the intended Godot binary and required tools. For a future CLI runner, also verify `command -v opencode`, `opencode --version`, `opencode run --help`, effective agents/configuration, and GitHub CLI authentication **on the Creative Director's machine**. These are preflight checks, not verified remotely. Distinguish local command, authentication, configuration and code failures.
- For visual work, demand executable project configuration, real GUI launch, and **observed** content. A scene node in source code is not evidence that its sprite/shape actually renders. Use screenshot inspection when tooling permits; otherwise mark visual behavior unverified and leave it for explicit human inspection.
- Limit repeated identical failures; after two unsuccessful attempts at the same underlying blocker, stop and report what failed and what is needed. Do not manufacture test results or repeatedly modify prompt templates to avoid a failed task.

## Lead coordination and supervised CLI orchestration

The Lead is a technical producer rather than a second Developer: it maintains a complete backlog, verifies approvals and dependencies, chooses **only approved/Ready work**, prepares the original issue and evidence for handoff, coordinates independent QA and corrections, and reports outcomes to the Creative Director. It may not invent mechanics, approve architecture, or merge. The Architect advises; the Developer implements; the Reviewer independently verifies; the Creative Director accepts and merges.

**Current state:** `tools/orchestrate.py` implements the **opt-in, single-issue** subprocess flow: separate OpenCode Build and read-only Reviewer sessions in isolated worktrees, PR checks, and at most one correction. The board-driven single-assignment pilot has completed live game issues #30–32. `tools/run_ready.py` defaults to one assignment; the Creative Director can explicitly opt in to continuous Ready polling from the primary checkout on `main`. The continuous pilot requires separate live acceptance under #96/#111. Neither mode may start unapproved backlog work or merge. Manual sessions and short prompts remain valid.

**Pilot:** From the main repository checkout, use `python3 tools/orchestrate.py ISSUE --model openai/MODEL#variant --dry-run` for a read-only preflight; after explicit approval of the issue, repeat with `--approve-issue` instead of `--dry-run`. Find the **exact** model ID with `opencode models`. The runner creates separate worktrees and local transcripts, rejects duplicate active work, pins OpenCode's subprocess cwd **and inherited PWD** to the assigned worktree, verifies the actual branch/commit before dispatch, and automatically removes clean, inactive, safely preserved worktrees when finished. For an existing open PR, `--review-pr NUMBER` starts **only** a fresh independent Reviewer; see the [review-only recovery procedure](agent-orchestration.md#re-review-an-existing-pr-without-re-running-development). It retains local edits, unpushed commits and active checkouts with an explicit warning. Existing worktrees can be reconciled with `python3 tools/orchestrate.py --cleanup-worktrees` from the main checkout; no model or issue argument is needed. A previous run blocked without a PR (such as Issue #15's wrong-worktree preflight) may be retried with `--approve-issue --retry-blocked` after verifying the approved scope; the previous logs/state are archived and any unsafe worktrees prevent restart. It uses no `--auto`, never merges, and cannot guarantee a payment method from an OpenAI model ID alone. If OpenCode permissions cannot be handled through the CLI, execution stops instead of silently escalating. Full usage and limitations: [runner guide](agent-orchestration.md).

Use the [human-authorized correction command](agent-orchestration.md#correct-an-existing-pr-after-human-acceptance-testing) when a failed acceptance test requires changes to an existing PR. It requires the tested SHA and concrete findings before launching Build and sends the corrected head to a fresh Reviewer. See [Lead orchestration options and pilot contract](agent-orchestration.md) for permissions, failure handling and cost boundaries.

If Build was interrupted before opening a PR, use [supervised retained-worktree recovery](agent-orchestration.md#resume-interrupted-development-in-its-retained-worktree) to continue approved work on the same branch. The owner inspects a read-only preview and explicitly authorizes one attempt with its token and the original model. The attempt preserves prior state and transcripts, verifies the native Project transitions, and requires a fresh exact-head review for handoff.

### Event-driven Lead replenishment

The owner can opt in to the [last-assignment PR signal](agent-orchestration.md#opt-in-ready-replenishment-signal). The trusted Ready runner sends it on the genuine PR when the assignment was the only eligible work at claim and no eligible work remains at the post-PR recheck. Independent review proceeds without waiting for the Lead.

The Lead may prepare already-approved, bounded Backlog work whose native prerequisites have verified accepted completion. Recheck live status, scope and exclusions before acting; the signal is capture-time evidence, not publication or execution authority. Record verified publication separately from pending owner action. Use the owner-authorized `/assignment sync-v2` workflow and leave unresolved scope, dependencies or approvals to the Creative Director. Record the disposition on the source **issue** using the request ID; do not directly mutate Project Status, create design decisions in response to the event, or acknowledge on the PR. The owner still controls publication authorization, acceptance and merge.

## Issue intake and triage
Follow [GitHub issue types, fields and priority conventions](project-board-setup.md).

- **GitHub's native Issue Type**: **Feature**, **Bug**, **Task**, **Spike**, **Design Decision**; it is **not** a label, title prefix or Workstream. **Priority** and **Workstream** are existing issue custom fields and should be populated in the actual field UI/API, not represented only by issue-body prose.
- **Executable Spike rule:** an approved investigation can explicitly require disposable code, test harnesses, scenes or measurements. The Developer carries out those acceptance criteria even when Type=Spike; do not use the issue type to decline authorized prototype work. A prototype does not establish a production engine, mechanics or architecture without Creative Director approval. In #13–#15 the correct Type is **Task**, with #4 as the broader investigative Spike.
- On creating new issues, use the actual Issue Type/Priority/Workstream fields. When a connector cannot write them, supply `**Issue Type:** Task`, `**Priority:** High`, `**Workstream:** Architecture` (with appropriate values) as **temporary intake metadata** and verify GitHub Actions populates the fields. See [Issue metadata migration](issue-metadata-migration.md).
- Priority: **Urgent / High / Medium / Low**. A High-priority issue can still be Blocked.
- Before starting, check **Type**, **Priority**, **Workstream**, **Status**, current owner assignment publication, native prerequisites, issue body and supporting ADR.
- Spikes gather evidence. For a human decision, prepare a separate [Design Decision handoff](project-board-setup.md#human-decision-handoff) with the owner, exact ask and acceptance instructions. Implementation waits for an accepted, explicitly recorded choice and scope; already authorized routine engineering work needs no ceremonial decision.
- Do not invent dates, effort estimates, approvals or completed checks.

## GitHub Project status sync
The automation and one-time setup are documented in [Project Status automation](project-status-automation.md). The board's **Status** field is an operational signal and must be maintained at each handoff, not at the end of a week.

- New issues enter **Backlog** automatically. The owner may move an actionable, owner-assigned Design Decision to **Ready** through `/status Ready`. This hands the decision to the human.
- For a Lead-prepared Developer assignment, the owner uses [`/assignment sync-v2`](project-status-automation.md#owner-authorized-assignment-synchronization) after reviewing the declaration and scope. It verifies native fields and dependency relationships, sets Ready, and records publication. A Ready assignment may still have unfinished native **Blocked by** prerequisites. The runner independently requires accepted prerequisite completion before dispatch.
- When an agent starts on an issue, it posts `/status In Progress` unless the host pilot owns the claim. If active work cannot proceed, the agent posts `/status Blocked` and describes the blocker in a separate issue comment or handoff. Resume with `/status In Progress`.
- A non-draft PR with `Closes #N` in its body transitions the linked issue to **In Review**. For a non-PR review, the Lead or host pilot handles `/status In Review`.
- After Creative Director acceptance and issue closure, GitHub Actions moves it to **Done**. Closing or reopening an issue is never a substitute for human approval.
- Posting `/status ...` requires an authenticated GitHub actor: only comments authored by the repository owner trigger updates. If tools cannot post, report the exact pending transition rather than silently assuming it occurred. The Creative Director should not need to watch the board.
- Run the manual reconciliation workflow if an event is missed. Existing active statuses are preserved. It needs the Project token and number configured before it can succeed.

## Issue-to-artifact verification gate

Before starting an assignment, both the Developer and the Reviewer must independently establish:

1. **Exact issue:** authenticated `gh issue view ISSUE --repo williamwhorton/The-Producer` (or full user-provided issue text), with issue number, title, URL, expected deliverable and acceptance criteria. If neither source exists, stop; issue number alone is not enough without verified issue content.
2. **Actual workspace:** repository, current branch, working tree state and baseline/PR diff. The reviewer must not simply review whatever files are already open.
3. **Deliverable match:** a Godot prototype must contain relevant Godot project/scene/script files and Godot execution or manual inspection evidence; Python metadata tests only establish metadata functionality. Unrelated work cannot satisfy another issue, regardless of its passing tests.
4. **Explicit evidence map:** each criterion must be marked met with observed proof, not verified, or unmet. Missing the primary deliverable is a blocking defect; Reviewer returns **Request Changes**. Failure to retrieve the issue or inspect the diff is **Unable to verify — not approved**.
5. **Safe recovery:** when an agent starts on the wrong branch/issue, stop, report local changes and preserve them (no destructive reset/clean); start a fresh task-scoped context and dedicated branch before retrying.

This check is intentionally lightweight and procedural; it doesn't authorize the agents to approve creative decisions or bypass human merging.

## Development, verification and review cycle
1. Creative Director approves scope and acceptance criteria. Lead prepares a bounded assignment that includes the *actual* requirements from the assigned issue and all authoritative parent fixtures; don't invent or silently widen criteria.
2. Developer starts a **fresh Build session**, verifies its cloud model/provider and repository state, and uses a dedicated branch/worktree. Keep existing PRs and any uncommitted work intact.
3. Developer implements, **runs** the Godot project or relevant tests, inspects actual errors, and fixes them. Confirm the main scene is independently launchable; for visible features, run a GUI check where tools allow it. A successful headless import is necessary when relevant but not sufficient to claim visual success.
4. **Self-verification gate before review:** record the exact commands, actual results, files/commit, acceptance-criterion evidence map, GUI observations or explicitly unverified visuals, and outstanding blockers. If the primary deliverable cannot be demonstrated, **stop as blocked rather than requesting review**. Avoid more than two attempts at the same unresolved failure without escalation.
5. Reviewer starts a **different fresh session** using verified read-only permissions. Independently fetch the issue (including its authoritative parent constraints) and inspect the real diff and artifacts. After verifying the assigned disposable worktree and exact HEAD, follow [Reviewer test initialization](agent-orchestration.md#reviewer-test-initialization) to run supported Godot and Python checks with the host-staged launcher. Read-only permits ignored `.godot` imports/cache and bounded test outputs only in that worktree; tracked files and GitHub state must remain unchanged. Do not take developer assertions as verified evidence.
6. Reviewer labels each finding **confirmed defect**, **plausible but unverified**, or **optional enhancement**, with file/line, reproducible impact and the requirement supporting a blocking claim. No invented requirements or changes beyond scope. Technical outcome: **Approve / Request changes / Unable to verify**. In runner-launched reviews, follow the [JSON response contract](agent-orchestration.md#explicit-single-issue-execution) supplied in the review prompt and put the findings in its `report` string.
7. Developer addresses substantiated findings and reruns checks; Creative Director independently inspects visual deliverables, follows the PR's **Human Testing** walkthrough, accepts or rejects the result, and controls merging. Do not auto-merge while the workflow is being established.

**Review independence:** A fresh context is session-level independence, not model-family independence. A model acting through the repository owner's GitHub credentials does **not** count as approval by a separate GitHub user. PR-only changes, applicable CI, actual tests, and human acceptance remain the gates.

## PR body requirements and routine tool permissions
Every pull request must contain a **Human Testing** section in its **PR body** (not only a linked README). It must give specific steps, expected results, and exact commands when required to launch or test the deliverable. For non-runnable changes, specify what the human should inspect. The Developer maintains the steps after corrections; independent review checks they are accurate and actionable; the Lead must not mark a PR ready for acceptance without them. The PR template and `tools/orchestrate.py` validate presence/structure, but the Reviewer must assess substance.

Give the working directory and setup before the steps, put runnable commands in code blocks or inline code, and state an observable `Expected:` result with each check. For example:

1. From the repository root, run `python3 -m unittest discover -s tests -p test_orchestrate.py -k human_testing -v`. Expected: the tests end in `OK`; the screenshot-path example passes validation and the unfilled PR template is rejected.
2. In the screenshot-path fixture in `tests/test_orchestrate.py`, compare the two replay commands with `game/.godot/issue-282-<resolution>-same-cell-draft.png`. Expected: the commands supply both substitutions (`1248x768` and `1600x900`) and the step describes what to look for in both images.

Parameterized paths, markup like `<strong>PASS</strong>`, and comparisons like `2 < 3` can appear in completed instructions. Give concrete runnable commands. If an invocation uses a named slot, include the exact substitution in Human Testing, for example: “Replace `<script>` with `tests/check.py`.” Introduce a syntax illustration such as `tool <command> <file>` separately with `Syntax example:`. An `Expected:` result can be inline, indented on the following line, or in an attached nonempty fenced output block before the next step or heading.

For a docs-only PR, an actionable step can name a file and heading to inspect and the result to verify there. Fill in template slots such as `<exact command, if applicable>` and `<observable result>` and remove TODO/TBD markers. The same structural check runs on corrected PRs before re-review; the independent Reviewer still verifies the actual instructions and evidence.

`opencode.jsonc` contains OpenCode **V2 ordered permission rules**: routine read-only repository inspection, issue/PR retrieval, and Godot/Python test commands are preapproved. The standard Build agent may commit and push only its `agent/*` branch and create/edit an issue-scoped PR; other shell commands continue to ask, while destructive Git/merge commands are denied. The read-only Reviewer retains its own final overrides. **This is the permission-configuration first step, not an interactive permission broker.** Unknown or MCP-specific approval requests may still block a noninteractive CLI invocation, which must fail or stop rather than bypass approval. Verify the installed CLI's effective agent configuration using `opencode debug agents --standalone` on OpenCode 2.6.6 (2.4.1 used `opencode debug agent NAME`). Do not use `--auto`. OpenCode shell permissions are command-pattern checks, not a true filesystem sandbox.

See [orchestration documentation](agent-orchestration.md) for safe worktree inspection/cleanup after merging.

## Tool reliability and handoffs
- Use tools actually exposed in OpenCode; do not invent call syntax or tool identifiers.
- If a tool fails, inspect the result, correct the call, and stop/report the blocker after repeated identical failures. Do not enter a retry or self-talk loop.
- Keep durable context in docs, GitHub issues, ADRs, test evidence and PRs—not in indefinite conversations.
- Do not treat self-authored passing tests as the sole proof of correctness; avoid speculative fixes requested by a reviewer without a demonstrated need.
- Do not add unapproved dependencies, change major design decisions, publish releases, or incur additional paid API/service charges without Creative Director approval. Existing ChatGPT-connected development use is approved within the current subscription allowance.
