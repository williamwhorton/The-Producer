# Lead-agent orchestration: implementation options and pilot contract

**Status:** Option A is a **supervised pilot** (`tools/orchestrate.py`). Board-driven single assignments completed #30–32. Opt-in continuous execution (#111) needs separate live acceptance before closing #96. Other options remain proposals. This does **not** authorize autonomous backlog execution, change permissions, or certify the workflow as production-ready.
**Environment:** The Creative Director runs OpenCode CLI on Bazzite Linux with ChatGPT-connected cloud models. Verify the installed version, effective permissions and account/model before launching a pilot.

## Objective and authority

The Creative Director should be able to ask: `Take approved Issue #N through development and independent review.` The Lead verifies prerequisites and coordinates a **separate Build developer**, a **fresh independent Reviewer**, and any bounded corrections. It hands off a verified PR and remaining acceptance questions to the Creative Director. It may prepare/reconcile existing issues and propose missing work, but **cannot self-approve game design, start unapproved work, change production architecture, merge PRs or introduce paid API charges**.

Authoritative issue body/parent fixtures, PR diffs, tests, screenshots, status comments and ADRs are the durable exchange format. A Developer's self-reported success is not the independent QA verdict. The reviewer must retrieve the issue and inspect the actual head commit/diff, and report `Approve`, `Request changes` or `Unable to verify` as a technical recommendation.

## Routine permissions (broker intentionally deferred)

The project-level `opencode.jsonc` uses ordered OpenCode V2 rules to preapprove routine inspect/test commands, plus normal Build agent commit, `agent/*` feature-branch push and PR creation. Exceptional commands still require approval, and dangerous operations such as force pushes, destructive resets and PR merges are explicitly denied for Build. The Reviewer profile has its own read-only shell allowances/denials. Do not use `--auto`, install an API permission broker, or broaden to unconditional shell execution.

After pulling the config, inspect the **effective** Build and Reviewer rules locally using `opencode debug agents --standalone` (OpenCode 2.6.6; 2.4.1 used `opencode debug agent NAME`). Local/global policy, saved approvals and MCP-specific permission requests may influence the actual result. Noninteractive OpenCode runs still cannot solicit permission decisions through the runner. This is intentionally a scoped reduction in prompt frequency, **not** a full solution to every permission request.

## Automatic worktree cleanup and local Godot testing

**Default behavior:** Standard manual assignments automatically check **all** known agent worktrees and safely remove eligible finished ones. Review-only runs check worktrees recorded for the reviewed issue, including the detached review checkout. The Ready pilot and human-authorized PR correction retain worktrees on failure and perform issue-scoped safe cleanup after verified handoff. The runner reports how many were removed and why any were retained. The primary checkout, PRs, local review logs/state and repository history are never deleted. A failed cleanup is reported, not ignored.

**One-time cleanup of existing worktrees** from previous runs (including the previously merged #13 and #14 prototype worktrees) needs only one command **after this PR is merged**:

```sh
cd ~/Projects/The-Producer
git switch main
git pull --ff-only
python3 tools/orchestrate.py --cleanup-worktrees
```

The cleanup command requires neither an issue number nor a model and starts **no AI agents**. It examines registered sibling worktrees matching the project's agent/issue/review naming conventions, not arbitrary directories. It removes a candidate only if:
- No running Linux process has its working directory inside the worktree.
- There are no uncommitted/untracked files, and ignored files are limited to disposable `.godot/` directories: editor caches (including under `spikes/*/`) and the Reviewer's `.godot/reviewer/` launcher and test output. These generated directories are removed **only after** commit preservation is verified; all other ignored files are retained.
- The worktree's HEAD is proved preserved in the matching GitHub PR (legacy issue worktrees must have a **merged** PR), or a fresh agent branch has no commits beyond `origin/main`.
- A detached review checkout has its expected commit recorded in runner state; for older runs that did not record every Reviewer commit, its commit must be verified as an ancestor of the head of a **merged PR that closes the same issue**, using the original issue's recorded PR URL.

Any unsafe or unverifiable checkout is **retained with an explicit explanation**. No `git clean`, `git reset --hard`, force-removal, or directory-level `rm` is used. Logs/state under `../.The-Producer-agent-runs/issue-N/` are intentionally retained as a durable audit trail; removing worktrees does not reset the runner's duplicate-issue protection.

After pulling merged work to `main`, test from the **single stable checkout**:

```sh
godot --path "$PWD/spikes/issue-4-2d"
godot --path "$PWD/spikes/issue-4-3d"
```

No issue branch checkout or separate Godot worktree is needed.

## Reviewer test initialization

The independent Reviewer works in the assigned disposable checkout at the exact review SHA. Read-only prohibits editing tracked source, tests, configuration or project instructions; commits, pushes, PR/issue mutations; and changes outside the assigned checkout. Godot can write to Linux XDG user data, config and cache even in headless mode. The host runner stages a copy of `tools/review_check.py` from its own checkout after verifying the detached review HEAD, and records the canonical review path, Git identity and SHA in `.godot/reviewer/`. The Reviewer never stages the launcher or substitutes the copy from the reviewed PR.

1. Verify the assigned worktree and PR SHA using separate shell invocations for `pwd`, `git rev-parse --show-toplevel`, `git rev-parse HEAD`, `git branch --show-current`, and `git status --short --branch`. Expect the assigned root, the exact SHA, a detached HEAD, and no changed files.
2. If Godot runtime or GUI checks are needed in a fresh checkout, run this as one shell invocation from the verified root, using the [pinned Godot version](../game/README.md). Docs/Python-only reviews skip import.

   ```sh
   python3 -I -B .godot/reviewer/review_check.py import
   ```

3. Check the exit status and the Godot output, including `ERROR:` and `SCRIPT ERROR:` even if Godot exits 0. After a clean import, independently run the relevant checks. Each line below is a separate shell invocation. The `godot` operation accepts the basename of a tracked `game/tests/*.gd` script, without extension. Test options are available only for scenarios in the trusted launcher policy. `menu-gui` runs the same menu regression graphically on an existing display and captures `game/.godot/issue-205-*.png`. `python` runs standard unittest discovery in `tests/`. Recheck `git status --short --branch` and `git rev-parse HEAD` after verification.

   ```sh
   python3 -I -B .godot/reviewer/review_check.py godot main_menu
   python3 -I -B .godot/reviewer/review_check.py menu-gui
   python3 -I -B .godot/reviewer/review_check.py python
   ```

4. On an import error, tracked changes, missing or stale staging, permission denial, an unavailable display, an unsupported required option or another essential blocker, preserve the output and stop the affected verification without automatic retry. Report `UNABLE_TO_VERIFY` unless a confirmed implementation defect warrants `REQUEST_CHANGES`. Give the specific reason and ask the host for the missing capability or a supervised check. Record the exact SHA, commands, modes and options, exit status/results and artifact paths. Distinguish headless results, scripted graphical assertions and personally observed visuals, input or audio.

The narrow Reviewer allowances replace the bare Godot, unittest and `py_compile` commands; Build permissions are unchanged. The launcher rechecks checkout identity and local output paths, rejects redirected output trees and portable Godot self-contained mode, and sets private HOME, XDG data/config/cache/state and temp paths for the test subprocess only. Godot runtime `user://logs` goes under the private data path. Python suppresses bytecode generation. Changes are confined for supported tests that honor these paths; this is **not a filesystem sandbox**. Inspect the relevant test and project code before execution: explicit absolute paths, subprocesses that ignore the environment, concurrent file changes and OS/driver services are outside this guarantee. An existing display can use the host display socket/authentication, and the launcher does not start a display server. OpenCode itself still uses its normal auth, configuration, logs and session storage; shell transcripts and runner state remain normal infrastructure.

For a separately supervised manual review (including initial adoption of a launcher change when the old runner is still active), the host first inspects the proposed launcher and permission diff and specifically authorizes that source for this one review. From the inspected runner checkout, stage to a **fresh linked detached checkout of the exact PR head in the same repository** with `python3 -I -B tools/review_check.py prepare "$REVIEW" "$SHA"` (canonical absolute checkout path and full SHA). Then start the fresh read-only Reviewer there with the verified provider/model and instructions above. A runner that predates staging cannot demonstrate the new commands by itself; retain any blocked transcript.

### Scenario-specific exact-head verification

After this launcher is merged, update the trusted host checkout to the accepted runner. For a future authorized scenario PR, use the [review-only procedure](#re-review-an-existing-pr-without-re-running-development) or the supervised manual staging procedure above. Verify the fresh detached checkout against the exact PR head and import with the staged launcher. For Rowan House, run the applicable commands individually from that checkout:

```sh
python3 -I -B .godot/reviewer/review_check.py godot rowan_house_cast --scenario-seed=21
python3 -I -B .godot/reviewer/review_check.py godot rowan_house_cast --scenario-seed=21 --rowan-house-four
python3 -I -B .godot/reviewer/review_check.py godot rowan_house_cast --scenario-seed=21 --gui --screenshots
python3 -I -B .godot/reviewer/review_check.py godot rowan_house_cast --scenario-seed=21 --rowan-house-four --gui --screenshots
```

Expect exit 0 and the corresponding `PASS: Rowan House 2-person` or `PASS: Rowan House 4-person` message. With captures enabled, inspect `game/.godot/issue-168-{2,4}-*.png`. For the preparation and floorboards replays, run the applicable command(s) individually:

```sh
python3 -I -B .godot/reviewer/review_check.py godot initial_preparation_resources --scenario-seed=21 --gui --resolution=1248x768 --screenshots
python3 -I -B .godot/reviewer/review_check.py godot initial_preparation_resources --scenario-seed=21 --gui --resolution=1600x900 --screenshots
python3 -I -B .godot/reviewer/review_check.py godot nightly_resources --scenario-seed=21 --gui --resolution=1248x768 --screenshots
python3 -I -B .godot/reviewer/review_check.py godot nightly_resources --scenario-seed=21 --gui --resolution=1600x900 --screenshots
python3 -I -B .godot/reviewer/review_check.py godot natural_floorboards --scenario-seed=21
```

Expect exit 0, the test's `PASS:` line and a fresh log; the resource GUI checks also report five fresh PNGs at the selected dimensions. See [initial preparation](issue-281/README.md) and [nightly preparation](issue-282/README.md) for replay behavior. Check Godot diagnostics under `.godot/reviewer/data/godot/app_userdata/The Producer/logs/` before running the next check; `reviewer.log` is replaced. Confirm the checkout remains clean at the assigned SHA. This procedure does not reopen or retry prior assignments.

### Reviewer check inventory

[#223](https://github.com/williamwhorton/The-Producer/issues/223) established confined output routing and [#237](https://github.com/williamwhorton/The-Producer/issues/237) added the approved cast options. The review of [#282/PR #291](https://github.com/williamwhorton/The-Producer/pull/291) still could not execute its required graphical preparation replay or the full regression/privacy export independently. The existing GDScript entry points already capture into `game/.godot`, but the old policy had no authorized resource sizes/options and could not supply the required floorboards seed. [#298](https://github.com/williamwhorton/The-Producer/issues/298) adds those targeted operations under the existing `godot` permission rule.

| Staged operation | Supported mode and evidence |
| --- | --- |
| `python` | Standard unittest discovery under `tests/`; no Godot import required. |
| `import` | Pinned Godot editor asset import, headless, into `game/.godot`. |
| `godot TEST_NAME` | Headless tracked test basename, no arbitrary arguments. Tests requiring flags need an approved entry below. |
| `menu-gui` | Existing scripted menu test with dummy audio, `game/.godot/issue-205-*.png`. |
| `godot rowan_house_cast` | Seed `21`, two-person default or `--rowan-house-four`; headless or `--gui` with optional `--screenshots`, `game/.godot/issue-168-{2,4}-*.png`. |
| `godot initial_preparation_resources` / `godot nightly_resources` | Headless with or without explicit seed `21`; rendered via `--gui --resolution=1248x768 --screenshots` or `--gui --resolution=1600x900 --screenshots` with seed `21`. Uses an existing X11 display large enough to fit the window. Captures `game/.godot/issue-{281,282}-WIDTHxHEIGHT-*.png`; `--record-evidence` is disallowed. |
| `godot natural_floorboards` | Seed `21`, headless only; checks seeded placement, restart and test-observed creak capture. |
| Full `game/tests/headless.sh` and privacy export | Supervised host check below. No staged Reviewer operation. |

All graphical checks and the new seeded headless replays have a 60-second Godot execution timeout. The launcher requires canonical signed 64-bit decimal seed syntax, then enforces each approved seed, mode, resolution and flag combination. It refuses arbitrary paths, flags, separators, and duplicate options. Rendered checks use scripted viewport input and dummy audio. Reviewers can inspect captures; physical input and audible playback require separate human testing.

To approve another scenario, inspect its entry point, supported modes, options and fixed outputs, then change the trusted `tools/review_check.py` policy through normal review and acceptance. Add targeted tests and invocation docs. Candidate files cannot add CLI options or graphical modes. A test that needs a different process boundary requires separate approval.

### Supervised full regression and privacy export

The actual suite in `game/tests/headless.sh` sequences import, boot, parameterized regression tests, the `Linux privacy check` pack from `game/export_presets.cfg`, `causal_trace.gd --verify-pack`, and an isolated `--main-pack` boot. Executing the candidate's shell script through the staged launcher would treat it as host instructions. Copying the command list into a trusted launcher would still run the candidate's editor/import/export configuration and boot its exported code under the host UID; fixed argv, time limits and private XDG paths alone cannot contain that execution. There is no approved, verified isolated full-suite dispatch in the current runner. Do not substitute an individual `causal_trace` test for the export gate.

The host can run the following in a **fresh disposable detached checkout at the exact PR head**, after inspecting and authorizing the shell script, project/export configuration and relevant changes. Use the pinned Godot on a host-owned `PATH`, and an isolated, credential-free host environment if candidate code cannot be trusted on the normal host. These are host terminal commands, outside the Reviewer tool policy:

```sh
git rev-parse HEAD
git status --short --branch
(
  set -eu
  mkdir -p .godot
  scratch=$(mktemp -d "$PWD/.godot/host-regression.XXXXXXXX")
  mkdir "$scratch"/{home,data,config,cache,state,tmp}
  result=0
  env -i PATH="$PATH" HOME="$scratch/home" XDG_DATA_HOME="$scratch/data" \
    XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache" \
    XDG_STATE_HOME="$scratch/state" TMPDIR="$scratch/tmp" \
    timeout --kill-after=10s 20m bash game/tests/headless.sh >"$scratch/suite.log" 2>&1 || result=$?
  tail -n 30 "$scratch/suite.log"
  printf 'Suite exit: %s; full log: %s\n' "$result" "$scratch/suite.log"
  exit "$result"
)
git rev-parse HEAD
git status --short --branch
```

Require exit 0, `PASS: player pack omits developer tooling`, `PASS: player pack boots without diagnostic output`, and clean source at the same SHA. The suite removes its temporary pack; the host records the SHA, exit and suite log for the Reviewer. Record this as supervised evidence. If essential verification is still missing, preserve the `UNABLE_TO_VERIFY` gate.

## Re-review an existing PR without re-running development

An earlier Issue #15 attempt produced [PR #79](https://github.com/williamwhorton/The-Producer/pull/79), but independent review stopped before inspecting the code because the Reviewer bundled several repository checks into **one composite shell command**. OpenCode 2.4.1 treated that entire string as an `ask` operation and automatically rejected it in noninteractive mode. No code defect or failed test was established by that verdict.

The Reviewer profile now **requires separate single-command shell calls** for its allowlisted read-only checks, including `pwd`, `git rev-parse --show-toplevel`, `git rev-parse HEAD`, `git branch --show-current`, and `git status --short --branch`. It must not combine those with `;`, `&&`, `printf`, pipes or redirects. Do not widen to `shell: *` / `external_directory: *` approval, and do not introduce the deferred permission broker.

To retry the **review only** of an existing open PR (with no additional Build session):

```sh
cd ~/Projects/The-Producer
git switch main
git pull --ff-only
python3 tools/orchestrate.py 15 --review-pr 79 \
  --model 'openai/YOUR-VERIFIED-MODEL#high'
```

Replace the model placeholder with the verified ChatGPT-connected model ID. For a no-write preflight, add `--dry-run`. The command validates the exact Issue #15/PR #79 relationship, expected branch, unchanged PR head, and real detached review SHA. It creates one new Reviewer session in a temporary worktree and records its transcript under a new issue-scoped review-only directory in `../.The-Producer-agent-runs/`. **It does not create another development branch, amend the PR, merge anything, or erase previous blocked-run transcripts.** On approval, requested changes, error, or handled interruption, automatic cleanup applies the usual safety checks only to worktrees recorded for that issue. Other issues' worktrees are not checked for removal. A Reviewer's `APPROVE` verdict is independent technical evidence, not Creative Director acceptance.

To verify cleanup scope from the repository root, run the network-free fixture:

```sh
python3 -m unittest discover -s tests -p 'test_orchestrate.py' -k test_cleanup_is_issue_scoped_on_every_review_exit -v
```

For each of the four outcomes, expect `2 removed, 3 retained`: the eligible target worktree and detached review checkout are removed; the dirty, in-use, and unpreserved target worktrees are reported as retained. The fixture asserts that unrelated clean and dirty worktrees are left unprobed and intact, and that the transcript and state survive cleanup. It creates disposable Git worktrees in a temporary directory and does not run the global cleanup command against your checkout.

If an individually allowlisted command is still rejected, preserve the new transcript and report the exact command/denial; no repeated developer run is needed. Any substantive `REQUEST_CHANGES` finding should be addressed against the existing PR, not by creating a duplicate.

## Correct an existing PR after human acceptance testing

From the clean primary checkout on `main`, verify the OpenCode version, effective Build/Reviewer permissions, and exact ChatGPT-connected model as described below. Use an **open issue and its existing non-draft PR to `main`**. Confirm the PR is on that issue's same-repository `agent/issue-N...` branch and identify the **full SHA you actually tested**. Describe the failed or unverified acceptance criterion, reproducible steps, observed result, and expected result. Keep credentials and other sensitive material out of findings; the text is passed to the agents and recorded locally.

```sh
read -r -p 'Issue number: ' ISSUE
read -r -p 'Existing PR number: ' PR
gh pr view "$PR" --repo williamwhorton/The-Producer --json headRefOid,headRefName,isDraft,state,baseRefName,url
read -r -p 'Full SHA you tested: ' SHA
read -r -p 'Exact ChatGPT-connected OpenCode model ID: ' MODEL
read -r -p 'Acceptance finding (format: Steps: ... Actual: ... Expected: ...): ' FINDINGS
python3 tools/orchestrate.py "$ISSUE" --correct-pr "$PR" \
  --expect-head "$SHA" --model "$MODEL" --findings "$FINDINGS" --dry-run
```

The preview checks the issue, PR, authorized head, and local branch placement without fetching or writing state. Check that it reports the intended PR and tested SHA. When you explicitly authorize one correction to that head, invoke:

```sh
python3 tools/orchestrate.py "$ISSUE" --correct-pr "$PR" \
  --expect-head "$SHA" --model "$MODEL" --findings "$FINDINGS" --approve-correction
```

The runner takes the local runner lock, checks for unfinished work, and uses a new isolated checkout of the existing branch at the authorized SHA. It launches one bounded Build session and requires a pushed descendant commit on the same PR and updated actionable **Human Testing** steps. It then starts a fresh read-only Reviewer in a separate detached checkout of the corrected SHA, with the original findings. Only `APPROVE` on the unchanged PR returns it to the Creative Director for another acceptance test. The command neither changes Project status nor merges.

**Recovery:** The command reports `../.The-Producer-agent-runs/issue-N-correct-pr-P-.../`, containing `state.json`, `developer-0.log`, and `review-0.log` when those stages ran. Earlier transcripts and PR history remain available. On a refusal, interruption, stale head, or review blocker, read the state and transcripts, inspect the current PR and local worktrees, and preserve any edits or unpushed commits. Resolve a retained checkout before authorizing another correction; `python3 tools/orchestrate.py --cleanup-worktrees` safely removes eligible idle checkouts and reports ones it cannot remove. A differing local branch or changed OpenCode policy needs manual reconciliation; do not force-reset a branch or edit runner state to bypass a blocker. If the corrected code and PR instructions are already complete, use [review-only recovery](#re-review-an-existing-pr-without-re-running-development). To authorize additional code changes, test the current PR head and provide updated findings and a fresh `--approve-correction`. The shared lock covers this checkout's Ready and manual CLI invocations, not other hosts or directly started agents.

## Correct worktree startup and safe retry after a blocked run

**Root cause addressed:** Python's `subprocess.Popen(cwd=...)` changes the launched process's working directory but does **not** rewrite the inherited `PWD` environment variable. Some OpenCode `run` versions prefer `PWD` to process cwd and can therefore initialize a new session in the primary checkout on `main`, even though the runner launched the CLI for a sibling worktree. The runner now sets **both the child cwd and `PWD` to the same resolved worktree path**, and checks Git's actual top-level directory and branch before and after Build, before correction, and verifies the Reviewer's detached HEAD matches the exact PR commit. Agent instructions also demand an independent startup identity check and stop rather than change files on an unexpected branch.

**Recovering the previously blocked Issue #15 run:** Once this change is merged and you have confirmed Issue #15 is still approved and no implementation PR exists, run the standard supervised assignment with `--retry-blocked`:

```sh
cd ~/Projects/The-Producer
git switch main
git pull --ff-only
python3 -m unittest discover -s tests -p 'test_orchestrate.py' -v
python3 tools/orchestrate.py 15 --model 'openai/YOUR-VERIFIED-MODEL#high' --approve-issue --retry-blocked
```

Replace the model placeholder with the **exact** working ChatGPT-connected model ID from `opencode models`. The retry flag only applies if the previous state is explicitly **blocked with no PR**. It safely attempts cleanup of old inactive worktrees, refuses any old worktree with changes or unpreserved commits, archives previous state/transcripts instead of deleting them, then starts a fresh branch/worktree and fresh Build session. If a run is still active, has a PR, or has an unsafe checkout, it refuses to retry. Do **not** delete state files, permit cross-directory access, or disable approval prompts to work around the problem.

The fix has **automated regression tests** for a stale parent `PWD`, wrong worktree/branch, exact detached reviewer SHA and conservative blocked-run recovery. A real OpenCode 2.4.1 execution on the Creative Director's computer is still necessary to validate the provider/session behavior; the Python test cannot prove OpenCode itself has no other worktree bugs.

## Resume interrupted development in its retained worktree

Use this only for an **open, approved issue with a native Project Status of Blocked**, a recorded blocked Build, an intact registered development worktree and no PR. This is the continuation path for dirty or unpushed work. `--retry-blocked` still starts a fresh assignment after its separate safe-cleanup checks. If there is already a PR, use the [existing PR review](#re-review-an-existing-pr-without-re-running-development) or [correction](#correct-an-existing-pr-after-human-acceptance-testing) path.

1. Stop any directly started or shared OpenCode sessions and other writers attached to the retained worktree. Use the current, clean primary checkout on `main`, with `PROJECT_NUMBER` set to the existing Project and `gh` authenticated as the repository owner. Verify `opencode run --help`, `opencode models`, `opencode debug agent build` and `opencode debug agent producer-reviewer`. Confirm the original model **and variant** are available through the existing ChatGPT sign-in and the Reviewer has effective read-only permissions. The local lock and Linux process check cannot detect a writer on another host or a shared server whose working directory is elsewhere.
2. Set the exact issue number and original model ID, then preview:

   ```sh
   read -r -p 'Blocked issue number: ' ISSUE
   read -r -p 'Original ChatGPT-connected model ID and variant: ' MODEL
   python3 tools/resume_blocked.py "$ISSUE" --model "$MODEL" --dry-run
   ```

    Expect the retained branch, worktree, HEAD, remote relationship, prior failure and transcript path, a committed diff summary, pending paths and a preview token. Preview uses read-only Git/GitHub checks; it starts no agent, does not fetch and does not write runner state, branch, index or Project status. If a tracked path has an `assume-unchanged` or `skip-worktree` flag, recovery refuses preview, execution, or PR handoff and reports the path. Inspect flagged paths with `git -C "$DEV" ls-files -v` (`S` means skip-worktree; lowercase means assume-unchanged), then reconcile them in the retained checkout before continuing.
3. Read the stated transcript and inspect the work before authorizing recovery. Set `DEV` and `MAIN_SHA` to the worktree path and remote `main` SHA printed by the preview:

   ```sh
   read -r -p 'Verified retained worktree: ' DEV
   read -r -p 'Remote main SHA from preview: ' MAIN_SHA
   git -C "$DEV" log --oneline "$MAIN_SHA"..HEAD
   git -C "$DEV" diff "$MAIN_SHA" HEAD
   git -C "$DEV" diff --cached
   git -C "$DEV" diff
   git -C "$DEV" status --short --untracked-files=all
   ```

    Inspect the untracked files and confirm the current issue and parent fixtures still authorize that work. If `--dry-run` reports that current `main` has advanced, follow the [reconciliation procedure below](#reconcile-a-retained-branch-after-main-advances), then return here with a fresh resume preview. Do not edit state or republish the issue as Ready as a workaround.
4. Authorize **one** attempt with the token from that preview:

   ```sh
   read -r -p 'Preview token: ' TOKEN
   python3 tools/resume_blocked.py "$ISSUE" --model "$MODEL" --approve-resume "$TOKEN"
   ```

   Execution takes the same lock as Ready polling and rechecks scope, prerequisite acceptance, PRs, refs, and retained changes. A changed preview requires fresh inspection and approval. The runner verifies `Blocked → In Progress` before one fresh Build in the existing worktree. Build opens one non-draft PR on that branch with Evidence and actionable Human Testing. The runner verifies `In Review`, runs a fresh Reviewer in a separate detached checkout of the exact PR head, and rechecks the head and card before handing an approved PR back for human acceptance. A review blocker goes through the existing PR path; recovery does not start a second Build to correct it.
5. Each attempt writes separate state and transcripts under `../.The-Producer-agent-runs/issue-N-resume-.../`, with pointers to the previous attempt and failure transcript. The original state, logs and retained checkout remain in place, even on success. After a Build failure, the runner posts and verifies `Blocked` only if it confirms there is no PR and the card is still `In Progress`. If there is a PR or GitHub cannot confirm its absence, the runner leaves the card alone; verify the PR and use existing PR recovery if one exists. A signal interruption records local `blocked` state; check the live card and reconcile it if necessary before authorizing again. A card verification failure stops without another status write. Never reuse the previous token, change the model or payment route, or let Ready polling pick up the retained issue. Human acceptance and merge remain separate.

### Reconcile a retained branch after main advances

Use the same clean primary checkout, owner login, `ISSUE` and original `MODEL` as above. Git must support `git merge-tree --write-tree` (Git 2.38 or newer). Stop other writers in the retained worktree first; the runner lock coordinates local runners only.

1. When the standard dry run identifies ordinary main advancement, inspect a reconciliation preview:

   ```sh
   python3 tools/resume_blocked.py "$ISSUE" --model "$MODEL" --reconcile-preview
   ```

   Expect the exact retained worktree, branch, HEAD, current GitHub `main`, published issue-branch SHA (or absence), planned fast-forward or merge commit, and pending paths. In the two-column pending status, the first column is staged, the second is unstaged, and `??` identifies an untracked path. Inspect the diffs and prior transcript using the commands above before approving anything. Preview does not fetch, change Git state or start an agent.

2. Use the diagnostic to choose the next action:

   | Diagnostic | Owner action |
   | --- | --- |
   | GitHub `main` commit is not available locally | From the primary checkout, run `git fetch origin main`, then preview again to determine the relationship. |
   | Primary `main` is behind GitHub `main` | In the clean primary checkout, run `git pull --ff-only origin main`, then preview again. |
   | Primary `main` is ahead of or has diverged from GitHub `main` | Use the `git log --left-right --oneline HEAD...` command printed by the runner to inspect both histories. Preserve the local commits and resolve the mismatch under owner supervision before previewing again. A fast-forward-only pull cannot resolve this mismatch. |
   | The published issue commit is missing locally | Run `git fetch origin "$BRANCH"` from the primary checkout with `BRANCH` set to the exact published issue branch named in the diagnostic. Inspect the local and published histories, then preview again. If the published SHA is still not an ancestor, reconcile those histories under owner supervision before using this path. |
   | Trusted policy changed, checkout is mismatched, or another run/PR exists | Inspect the named policy, checkout, claim or PR evidence. Resolve the blocker under the existing owner workflow before retrying. |
   | There are staged edits | Set `DEV` to the printed retained worktree path. Run `git -C "$DEV" diff --cached`. If every staged change is ready to record, run `git -C "$DEV" commit -m 'Preserve staged assignment work'`. This records just the staged changes and leaves unstaged and untracked work in place. Take a fresh reconciliation preview. |

3. If the preview is correct and you approve **only reconciliation**, use its token:

   ```sh
   read -r -p 'Reconciliation token: ' TOKEN
   python3 tools/resume_blocked.py "$ISSUE" --model "$MODEL" --approve-reconcile "$TOKEN"
   ```

   The runner takes the shared lock, rechecks the preview, and checks Git's merge result for conflicts and collisions with untracked or ignored files before merging the pinned main SHA with Git hooks disabled for that command. An approved operation can write Git objects for that check. On success it verifies the resulting HEAD, tracked diffs, and the original untracked files even if the merge adds an ignore rule that covers them. No push, Project transition, or OpenCode session occurs. Inspect the new audit in `../.The-Producer-agent-runs/issue-N-reconcile-.../state.json`; prior state and transcripts stay in place.

   On failure, use `git -C "$DEV" status --short --untracked-files=all` and the audit. For a committed conflict, inspect `git -C "$DEV" log --left-right --oneline "HEAD...$MAIN_SHA"` and resolve under owner supervision; if Git left an in-progress merge, inspect and resolve it before continuing. For an overlapping tracked edit, review and commit the named edit if ready; for a colliding untracked or ignored path, move only the named file to a safe location and inspect how to reintegrate it. Do not force-push, discard pending changes, or launch Build while reconciliation is unresolved.

4. After successful reconciliation, run `python3 tools/resume_blocked.py "$ISSUE" --model "$MODEL" --dry-run` again. Review the updated checkout and use the new **resume** token with `--approve-resume` only if you want to start Build.

If an interrupted or failed apply may have reached Git merge, the runner reports the unresolved audit and refuses preview tokens and Build, even if retained HEAD already contains `main`. A failure recorded before Git merge was invoked can be retried with a fresh reconciliation preview after fixing its cause. Older failed audits without that distinction require owner inspection.

To clear an unresolved audit, the owner must stop other writers, inspect the named audit and retained checkout (including pending files now covered by ignore rules), and resolve any conflicts or preservation discrepancies. Once satisfied that the checkout is safe to continue, archive the audit by renaming its directory in place with the `-owner-resolved` suffix:

```sh
read -r -p 'Unresolved audit directory (parent of state.json): ' AUDIT_DIR
mv -T --no-clobber -- "$AUDIT_DIR" "${AUDIT_DIR}-owner-resolved"
```

Confirm the directory moved and keep its contents intact. Take a fresh standard resume preview, or a fresh reconciliation preview if `main` still needs to be incorporated. The archive is the owner's acknowledgment of resolution; Build still requires a separate resume token and approval.

### Verify on owner-designated test work

First run `python3 -B -m unittest discover -s tests -p 'test_resume_blocked.py' -v` from the PR checkout. The fixtures create disposable Git worktrees with retained commits and pending edits. The reconciliation tests use a local bare remote and real Git history, merges and conflicts. OpenCode and GitHub Project calls are simulated. Expect preserved edits, a clean primary checkout, a fresh resume preview after successful reconciliation, and no resume token when a completed merge is followed by a failed preservation check or an interruption before the audit is finalized.

After merge, use a separately authorized, low-impact **test issue** with a bounded infrastructure deliverable and accepted prerequisites. Never use #44 or another real retained assignment as an experiment.

1. From the primary checkout, run `python3 tools/run_ready.py --model "$MODEL" --expect-issue "$ISSUE" --dry-run` with `ISSUE` set to the designated test issue. Verify it is the recommendation and then, when separately authorized, repeat without `--dry-run`. Interrupt Build once it has made part of the approved change and before it pushes a PR. Inspect local state and verify the native card is Blocked, using the owner `/status Blocked` command if the interrupt left it In Progress. Confirm there is one retained worktree, an existing branch and a failure transcript. If needed, the owner can add a harmless commit and staged, unstaged and untracked test artifacts within the test issue's authorized scope; do not manufacture runner state or intentionally exhaust model allowance.
2. Run the recovery preview above and compare worktree status and commit history before and after. Expect identical artifacts and no board mutation. Change one authorized untracked test file after preview and pass the old token to `--approve-resume`; expect refusal before status or Build. Review the new diff and take a fresh preview.
3. Run the approved recovery command above. Verify it uses the original branch and incorporates the retained work. Inspect the new attempt's state and logs, observe the native card reach In Review, and compare the SHA in the independent transcript with the PR head:

   ```sh
   read -r -p 'Recovery PR number: ' PR
   gh pr view "$PR" --repo williamwhorton/The-Producer --json headRefOid,headRefName,baseRefName,isDraft,body,url
   ```

   Expect the original branch, `main` base, a non-draft PR, the exact reviewed SHA, `Closes #N`, Evidence, and actionable Human Testing. The PR should still be open for human acceptance.

## Supervised runner: commands and guardrails

### Read-only Ready selection

From a checkout of this repository on the trusted host, with the existing `gh` login and configured `PROJECT_NUMBER`, run `python3 tools/read_ready.py` for the original Ready diagnostic or `python3 tools/read_ready.py --select` for the selection report. Use the runner's normal primary checkout and local run location for a complete duplicate-work check; a linked worktree uses that same checkout's run directory. The report is a snapshot, not a claim or permission to dispatch, and performs no writes.

The Lead prepares bounded Developer work with `agent:developer`, no human assignee, native Feature/Bug/Task/Spike Type, native Priority and Workstream, and the exact prerequisite issue numbers (including any human decisions) in the [v2 declaration](project-status-automation.md#owner-authorized-assignment-synchronization). Only the Creative Director authorizes publication. The selector verifies the owner receipt for the current revision, reads actual native fields, and compares the declaration against the local native links and GitHub's total. An absent, stale, legacy or inconsistent publication cannot dispatch. Direct launch, retry, retained-worktree recovery and correction Build checks also require v2 authorization and current accepted prerequisites; review-only runs can inspect an existing PR without starting Build. Direct launch requires native Ready; retained recovery uses its guarded Blocked claim.

Ready publishes specified, authorized scope, including assignments with unfinished native prerequisites. For dispatch, every prerequisite must have a known native Type and be closed as **Completed**. For code work, the latest closure must directly identify a PR merged into this repo's `main` by `williamwhorton`. For other typed non-code work, an owner-authored issue (not last edited by someone else) may use `Selection completion: non-code` as the first nonempty line with the latest manual **Completed** closure by the owner. Native Design Decisions additionally require the [owner's completed decision record](project-board-setup.md#human-decision-handoff); a closing PR cannot stand in for that record. The selector reports `WAIT` for open, inaccessible, rejected or otherwise unaccepted prerequisites and can still recommend independent eligible work. External or mismatched dependency links invalidate publication. The Lead handles exceptions instead of replaying history.

Drafts and other open implementation PRs found by GitHub closing link or `agent/issue-N` head, and retained local runner directories or registered issue worktrees, exclude the assignment. The selector checks native links from the PR and issue sides, including links to PRs targeting another repository. It does not interpret PR body text as a link. Archived retry logs are retained and are not active runs. The diagnostic does not search or repair abandoned history; the Lead must resolve any known ambiguity before declaring the assignment ready. Eligible issues are ranked first by how many unique, otherwise-valid Ready issues would have **no other** unsatisfied direct prerequisite after their acceptance, then by native Priority, then by ascending issue number. Successors still wait until acceptance. API/auth errors exit nonzero instead of reporting an empty queue.

### Ready pilot: one explicitly launched assignment

On the trusted Linux host, set `PROJECT_NUMBER` to the same configured number that Actions uses, and verify `gh` access and the exact ChatGPT-connected model with `opencode models`. From the **primary repository root**, run a read-only preview:

```sh
python3 tools/run_ready.py --model openai/gpt-6.2-sol --dry-run
```

Use the exact model ID available on your host. No eligible work exits successfully without creating a run or invoking agents. An API/auth/configuration failure is not an empty queue. After the pilot code is merged, the Lead should prepare one approved assignment using native fields, reconciled blockers and owner v2 publication. Proceed only when the preview recommends that issue. For one separately authorized invocation, use the number confirmed in the preview:

```sh
read -r -p "Approved prototype issue number: " PILOT_ISSUE
python3 tools/run_ready.py --model openai/gpt-6.2-sol --expect-issue "$PILOT_ISSUE"
```

`--expect-issue` refuses a different recommendation; it never forces selection. The live command requires `gh` authentication as `williamwhorton`. The primary checkout's local runner lock excludes concurrent live pilots and manual runner commands; a scan also refuses known active or unfinished runs and in-use agent worktrees. The lock is not a remote or cross-host claim.

The host rechecks the selected issue's eligibility and actual Ready card before posting `/status In Progress`. A claim waits up to 600 seconds by default to allow for serialized Actions runs, checking every three seconds while the original state persists. On a live Ready run, `--claim-wait-seconds` accepts 1–1800 seconds. A status read in flight can take up to its existing 60-second API timeout; an acknowledgement read after the deadline does not authorize Build. Other status transitions keep their 120-second verification window. The host verifies the posted owner comment and checks the current assignment publication revision, claim command and card before Build. Comment and card operations are asynchronous and non-atomic; a missing/edited claim, competing owner command, unexpected card state or failed read stops dispatch. Build does not post a duplicate command. The non-draft PR event owns `In Review`; a missing transition stops the handoff.

Before posting, the host writes `../.The-Producer-agent-runs/claim-issue-N.json` under the same local runner lock. The record distinguishes intent time, acknowledged command ID/server time, verified transition, and confirmed OpenCode child spawn. It includes the last observed card status and the stop reason if Build did not have a confirmed start. A missing POST response means delivery is unknown. A missing spawn confirmation does not prove absence of work, especially after a hard stop. The same evidence is recorded for supervised claims from Blocked. A late card update does not resume a stopped runner, and an unresolved record prevents fresh dispatch or retained-worktree resume for that issue even if the card later returns to Ready. Archived records are evidence only.

Any correction Build requires a fresh `In Review` read immediately before launch. If the card is missing, has a different status, or cannot be verified, the host stops without launching the correction or writing another status. For handoff, the host re-reads the PR after verifying `In Review` and requires the same PR number and reviewed SHA. Success reports that verified head, technical verdict and logs, with human acceptance and merge still pending. A runner failure retains any PR, local state, transcripts and worktrees. After a confirmed Build launch, a non-board failure can post and verify `/status Blocked` only while ownership of the claim and `In Progress` are still verified. Before a confirmed launch, the runner preserves the claim evidence and leaves status reconciliation to the owner. `In Review` by itself is not an approval. A single-assignment run ends after this handoff; neither mode retries a failed assignment, merges or closes an issue.

### Reconcile a delayed or interrupted claim

1. Stop the live pilot and use the primary checkout on the host that attempted the claim, with the normal `gh` login and `PROJECT_NUMBER`. Run the read-only check (replace `263` with the issue to investigate):

   ```sh
   ISSUE=263
   python3 tools/run_ready.py --reconcile-claim "$ISSUE"
   gh issue view "$ISSUE" --repo williamwhorton/The-Producer --json state,comments,projectItems,closedByPullRequestsReferences
   git worktree list --porcelain
   git ls-remote --heads origin "refs/heads/agent/issue-$ISSUE" "refs/heads/agent/issue-$ISSUE-*" "refs/heads/agent/issue-$ISSUE/*"
   ```

   Compare the record, current native status, local run state, transcripts, worktrees, branches and linked open/draft PRs. Check other hosts if used. In **Actions → Sync GitHub Project Status**, correlate the issue and command ID/time with the triggering issue comment and inspect queued, cancelled or failed jobs. If there is no acknowledged comment, look for one around the intent time. Wait for any relevant queued writer to settle before considering a status change. Do not resend an ambiguous command or infer abandonment from a card's age or a missing record.
2. If work or a PR exists, preserve it and keep the issue out of ordinary Ready dispatch. Use [review-only recovery](#re-review-an-existing-pr-without-re-running-development) for the existing PR, or [supervised retained-worktree recovery](#resume-interrupted-development-in-its-retained-worktree) if its state and transcript meet the recovery prerequisites. A worktree without sufficient state/transcript requires owner-supervised inspection; don't construct missing receipts or runner state.
3. Only if the owner confirms that work never started, that the issue is still open and approved, and that no competing status update or retained work exists, may the owner return it to Ready using the existing owner `/status Ready` command and verify the native readback. Preserve an existing Ready or Done card as appropriate; never reopen Done for this procedure.
4. Once the owner has explicitly decided and recorded the disposition, with the pilot stopped, archive the original unresolved `claim-issue-N.json` byte-for-byte with a unique `claim-issue-N-history-*.json` name in the same run directory. This removes the local hold while retaining evidence; it does not grant approval or launch recovery. Leave any run state, logs and worktrees intact. If the record is absent, there is nothing to archive. Leave the hold in place while the result is uncertain.

### Ready pilot: opt-in continuous execution

From the primary checkout on `main`, with the existing `PROJECT_NUMBER`, preview the actual queue before authorizing a session:

```sh
python3 tools/run_ready.py --model openai/gpt-6.2-sol --dry-run
python3 tools/run_ready.py --model openai/gpt-6.2-sol --continuous
```

Run the second command only if you intend to authorize **all** approved, eligible Ready assignments as they become available, not just the preview's recommendation. `--dry-run` takes one read-only snapshot and cannot be combined with `--continuous`. `--expect-issue` works for a single assignment or preview only. `--poll-seconds` is continuous-only (whole seconds, 1–3600; default 60).

The session holds the same local lock across assignments and idle waits. A default live invocation must acquire that lock even if the queue is empty; `--dry-run` does not take the lock. Continuous mode checks local run state and worktrees again, then refreshes the board after each verified handoff without waiting for merge to start independent work. An open PR or unresolved run still excludes a duplicate; dependent work waits for verified prerequisite acceptance, not technical approval. If nothing is eligible, it reports wait/skip reasons and polls without launching models or promoting Backlog. Each assignment uses the existing fresh `origin/main` fetch for its own worktree. Stop the session **before switching branches, pulling/updating the primary checkout, or running any live manual orchestrate, review or cleanup command**.

An explicit independent `UNABLE_TO_VERIFY` verdict can be tabled for owner triage. The host retains both worktrees, logs, and terminal `blocked` state with the verdict and reviewed SHA. Continuous mode continues only after verifying the owner-authored diagnostic, an inactive local runner/worktrees, the native **In Review** card and the same open PR at the reviewed SHA. It records the verified comment ID in `state.json` and logs the issue, PR and SHA before refreshing the queue. Single-assignment mode still exits nonzero. The tabled issue stays unresolved and its dependent issues still wait for accepted completion. Only an explicit, owner-authorized recovery can run another review.

Ctrl+C or SIGTERM stops the session; an active OpenCode process group is stopped and its artifacts retained. This includes interruption while draining the transcript after the process leader exits. If the bounded drain expires, the group is stopped and the assignment fails rather than handing off incomplete output. If an assignment with local state is interrupted before verified handoff, its local phase becomes `blocked` with a reason. An interruption does not post another status command, and interruption during cleanup does not undo a verified handoff. Other failures (including usage limits or ambiguous verdicts), uncertain claim/handoff, observed withdrawal, API/authentication errors or invalid local state stop the session. A GitHub API error during post-handoff cleanup also stops the session before the next selection; ordinary worktree retention (such as for untracked files) is not an API failure. No automatic retry, model/payment fallback or resumption. Inspect the actual card, Actions logs, `state.json`, transcripts, worktrees and any PR before deciding what to do:

- If there is a PR, preserve it. Resolve findings on that PR or use [review-only recovery](#re-review-an-existing-pr-without-re-running-development) if the owner reauthorizes review. Do not restart Build on a new assignment for the issue.
- If the run is explicitly `blocked` with no PR, the owner must reauthorize that issue before using [retained-worktree recovery](#resume-interrupted-development-in-its-retained-worktree) or the [clean restart with archive checks](#correct-worktree-startup-and-safe-retry-after-a-blocked-run). If local state is unfinished or unverifiable, a worktree is unsafe, or the card and artifacts disagree, stop for owner triage; do not delete or edit state to force a restart. Reconcile any stale card with the [status workflow procedure](project-status-automation.md) before returning to the pilot.

### Opt-in Ready replenishment signal

**Owner setup:** In `williamwhorton/The-Producer` → **Issues** → **Labels**, verify that `queue:replenish` exists or create it with that exact name. In the existing ChatGPT Lead automation, verify the GitHub trigger matches this repository and label and receives **created top-level PR conversation comments**. Use the existing owner `gh` login and Project read access. The runner won't provision credentials or change the Lead automation. With the feature off by default, authorize one genuine last-assignment run to verify the live webhook and the assignment-publication path before opting in routinely. From the trusted primary checkout on `main` with the code installed:

```sh
export PROJECT_NUMBER=2
opencode models
read -r -p "Verified ChatGPT-connected model ID: " MODEL
read -r -p "Authorized last-assignment issue number: " PILOT_ISSUE
python3 tools/run_ready.py --model "$MODEL" --expect-issue "$PILOT_ISSUE" --dry-run
python3 tools/run_ready.py --model "$MODEL" --expect-issue "$PILOT_ISSUE" --replenish-ready
```

Run the last command only with explicit Creative Director authorization to use that real assignment as the signal. The preview should list exactly that one eligible issue. `--replenish-ready` can also accompany an otherwise authorized `--continuous` pilot; it adds no idle polling. Omit the flag to disable it for new runs. An authorized retained-worktree resume inherits an already armed request and its original ID from local state. Manual single-issue, correction and review-only commands do not generate new requests. The single-assignment launcher can finish before publication; after the owner verifies new eligible work, starting the runner again is an ordinary user decision.

**Protocol:** The trusted host records the last-eligible check at claim on the original run. Once Build produces the open, non-draft, owner-authored, same-repository assignment PR to `main`, the host verifies its native closing link and rechecks the eligible queue using the live board. If other eligible Ready work appeared, it suppresses the request. On a complete post-claim snapshot with no eligible work, it applies and reads back `queue:replenish` before creating the owner-authored conversation comment. The first standalone line is exactly `Ready queue replenishment v1`, followed by one unindented fenced `queue-replenish-v1` JSON object with `request_id`, `captured_at` (UTC), `repository`, `project_number`, `issue_number`, `pr_number`, `eligible_ready: []`, and `board_cards`.

- Each card contains the native `issue_number`, `status`, `priority`, `type`, `workstreams`, `prerequisites`, `accepted_prerequisites`, `open_pr`, `local_run_blocked` and `publication_pending`. The last three report an open PR by the existing link/branch rules, unresolved local runner evidence, and a declared Developer assignment without verified current publication, respectively. JSON `null` means missing, unavailable, or outside recognized metadata (for example, no native value or ambiguous/external prerequisite identity); `[]` or `false` is a known empty/negative result. Only recognized field names/options and protocol data are exported: no titles, issue/PR/assignment text, account identifiers, credentials, paths, or logs.
- `board_order: "native_project_position"` is the Projects API `POSITION ASC` order, including Backlog. This order isn't necessarily a custom UI view's sorting. `archived_issue_numbers` identifies archived cards included for completeness; they do not participate in selection or replenishment. If authoritative native card enumeration/order or Status cannot be read, or the complete payload exceeds GitHub's comment length limit, the host suppresses the request and logs the failure. The normal selector uses its existing ranking (unlocks, Priority, issue number), independent of snapshot position. An explicitly unset Status is represented as `null`.
- The host records delivery intent before the comment POST and verifies the returned author, comment ID and exact body on read-back. A retained request can reconcile its exact existing comment, but an uncertain write is never resent. A labeled PR without a valid comment is not a request. A PR not produced or not verified follows the normal runner diagnostics; the owner handles no-PR cases. Signal-only failures are reported in host output and do not gate review. The signal adds no status writes; the runner and workflows retain their existing claim and review checks.

**Lead handling and owner verification:** The webhook can also wake the Lead on labeling or ordinary PR events. Ignore those for action; require a newly created, unedited, owner-authored top-level comment with the exact marker and a single valid v1 block. Confirm the comment and current label on the genuine PR, the repository/Project/source issue/PR identities and linkage, the empty eligible array, and the snapshot's completeness and capture time. The board, label and delivery are not a cross-service atomic transaction. Revalidate current relevance and native fields before any publication; stale, ambiguous or superseded requests do not authorize work. Check the source issue for `Queue replenishment disposition v1: <request_id>` before acting so repeat deliveries do not repeat publication. If the Lead cannot verify the current board or status, escalate to the owner.

For an actionable request, use the [normal Lead publication limits](agent-workflow.md#event-driven-lead-replenishment) and [owner `/assignment sync-v2` procedure](project-status-automation.md#owner-authorized-assignment-synchronization). Report verified receipts and native Ready separately from preparations still pending owner action. Leave one disposition on the source issue, starting with `Queue replenishment disposition v1: <request_id>`, even if no bounded work can be published. Use the approved owner identity/notification path; if permission or approval is missing, ask the Creative Director rather than granting it or writing Status directly. Do not add PR acknowledgement comments.

On the authorized live run, open the actual PR conversation and verify one owner signal and its JSON against the Project at capture. Inspect the Lead automation's run history for one actionable invocation for that comment ID (ordinary PR wakeups should take no action). On the source issue, check one disposition with the identical request ID; inspect any published issue's current v2 receipt and native Ready, or the Lead's explicit pending/owner notification. Verify the original PR proceeded to independent review without waiting for a disposition. Do not use a synthetic issue or PR to test this. Without live authorization, run the offline checks:

```sh
python3 -m unittest discover -s tests -p test_queue_replenishment.py -v
python3 -m unittest discover -s tests -p 'test_*.py' -v
```

### Issue conversation diagnostics

For a failed active Ready assignment, retained-worktree recovery, or explicitly supervised development, correction or review, the host attempts one separate issue comment using the existing owner GitHub CLI identity. It includes the failed phase, a shareable reason, any verified PR link and where to find the retained evidence (paths relative to the host runner state directory). Unrecognized or sensitive command output stays in the local state and logs. A known usage-limit failure is reported without account details.

The standalone `/status Blocked` command and Project read-back still govern transitions. The diagnostic records whether Blocked was confirmed, the current status was preserved (such as **In Review**), or verification failed. It does not drive Project changes. Ready prerequisite skips, preflight refusals before a run starts and operator interrupts do not generate diagnostic comments. If GitHub cannot create or verify a comment, check the issue conversation and the original local failure before intervening; the host does not resend an ambiguous write or retry the assignment. A separately authorized attempt can leave new evidence.

Offline tests do not establish Actions delivery, permissions, or multiple real assignments. If only one approved real issue is available, record the live handoff and idle behavior separately from the offline multiple-assignment evidence.

To exercise the tabled-review behavior from a checkout of this code without dispatching a model or writing to GitHub:

```sh
python3 -m unittest discover -s tests -p test_run_ready.py -k unable_to_verify -v
python3 -m unittest discover -s tests -p test_orchestrate.py -k surviving_child -v
```

The temporary runner fixture should table the explicit verdict, dispatch the next independent issue, and then idle while the dependent waits. It also verifies that a missing comment receipt, stale PR head, ambiguous verdict, uncertain card, active local run, or failed terminal-state write prevents the next queue read. Single mode should stop nonzero. The subprocess fixture uses a local Python child to verify that a surviving process prevents handoff even when the transcript has closed.

### Explicit single-issue execution

The initial runner is standard-library Python 3 (no pip dependencies). From the main checkout **after this PR merges**:

```sh
cd ~/Projects/The-Producer
git switch main
git pull --ff-only
python3 -m unittest discover -s tests -p 'test_orchestrate.py' -v
opencode models
```

Choose the **exact OpenAI model ID** from the working OpenCode sign-in. A previously selected interactive model does not necessarily become the default of a new CLI session; use an explicit ID and variant. The following **placeholder must be replaced**, not pasted literally:

```sh
python3 tools/orchestrate.py 14 --model 'openai/YOUR-VERIFIED-MODEL#high' --dry-run
```

The dry-run checks local commands, GitHub repo/auth, issue contents, existing open PRs, reviewer profile, and OpenCode CLI availability; **it does not call a model, fetch branches, write a worktree, or launch Build**. Once you have explicitly approved the issue's requirements and checked its dependencies and Ready status:

```sh
python3 tools/orchestrate.py 14 --model 'openai/YOUR-VERIFIED-MODEL#high' --approve-issue
```

For a real run, the script (1) requires the explicit `--approve-issue` authorization, (2) creates its own branch and sibling worktree from freshly fetched `origin/main`, (3) runs `opencode run --standalone --agent build --model ...`, (4) requires an open non-draft PR on the expected branch with `Closes #N`, a nonempty diff, an Evidence/Verification/Tests section and **Human Testing** steps for final acceptance, (5) creates a **separate detached worktree at the exact PR SHA** and runs a fresh `producer-reviewer` primary agent, and (6) allows one corrective Build pass followed by fresh review. It validates the PR head hasn't changed during review and only returns "ready for acceptance" for a validated `APPROVE` verdict. The Reviewer verdict remains a technical recommendation; the human still accepts and merges.

**Local state and cleanup:** State/transcripts remain under `../.The-Producer-agent-runs/issue-N/`, outside Git, while eligible worktrees are removed automatically on run exit. The runner records every Reviewer worktree and cleanup exceptions in `state.json`. Uncommitted, unpushed, in-use or unverifiable worktrees are retained and clearly reported. It does not automatically resume an interrupted run or delete audit records; see the cleanup command above.

**Reviewer verdict and audit logs (#300):** The fresh standalone Reviewer runs with `--format json` in standard, review-only, and correction flows. `review-N.log` preserves its raw JSON stdout; `review-N.stderr.log` preserves CLI diagnostics separately. Both stay local. The completed final assistant text must be exactly one bare JSON object:

```json
{"version":1,"verdict":"REQUEST_CHANGES","report":"Finding: the check exited nonzero.\nEvidence: inspected the test output."}
```

The version is integer `1`; the verdict is `APPROVE`, `REQUEST_CHANGES`, or `UNABLE_TO_VERIFY`; the report is a nonempty string. Duplicate keys, extra fields, prose or fences outside the object, and malformed responses block verification. The runner displays the validated verdict and report and passes the report to a corrective Build when applicable. Report formatting and wording have no effect on the verdict. Tool output and stderr cannot supply a response. Multiple assistant conclusions, an incomplete or ambiguous stream, or a changed PR/head block handoff.

The tagged CLI renderers emit retries as `retry` events with top-level `sessionID`, `messageID`, `attempt`, `nextRetryAt`, and `error`. The CLI suppresses repeated `step_start` events for the same assistant message. The runner accepts a retry only for the active session/message before it has emitted text or tool results, with a forward attempt number. It requires the message to complete normally and any subsequent text to carry a start time at or after the scheduled retry. If the stream cannot establish that boundary, check `opencode --version` and `opencode run --help` and inspect the local logs before authorizing a fresh review. The runner does not retry the review itself or infer a verdict from a transcript marker.

The owner’s [bounded transcript evidence](https://github.com/williamwhorton/The-Producer/issues/300#issuecomment-8296898833) traces both #288 collisions to the surviving-child regression test. On OpenCode 2.7.0, a disposable `run --format json` probe ran that test before its stdout was scoped: `part.state.output` in `tool_use` contained the nested `review.log` line, `REVIEW_VERDICT: UNABLE_TO_VERIFY`, and `ok`; the subsequent assistant `text` contained `REVIEW_VERDICT: REQUEST_CHANGES` and ended with a `step_finish` reason of `stop`. The CLI renderer [in 2.7.0](https://github.com/anomalyco/opencode/blob/v2.7.0/packages/cli/src/run/noninteractive.ts) and [in 2.6.6](https://github.com/anomalyco/opencode/blob/v2.6.6/packages/cli/src/run/noninteractive.ts) selects the prompted session and reconciles assistant messages only. The installed 2.7.0 binary was exercised; 2.6.6 was checked against its tagged source.

**Important limitations:** This is not a headless permission-approval mechanism. It does **not** pass `--auto`, and any OpenCode permission request that cannot be serviced from the CLI will cause a failure or timeout, leaving evidence for diagnosis. It checks an explicit `openai/...` model ID and rejects `OPENAI_API_KEY` in the shell environment, but **cannot prove which OpenAI credential/payment route the saved OpenCode account uses**; confirm ChatGPT plan access before a run. Logs can contain sensitive output and should not be shared or committed. The script checks the issue is open and has content; `--approve-issue` is the human affirmation that the issue and dependencies are approved, **not** an automated GitHub Projects Ready-field check. It does not independently interpret game acceptance criteria or execute arbitrary test suites: those remain Developer/Reviewer responsibilities, and PR evidence text alone is not proof. No autonomous backlog selection, event listening, automatic Project status writes, or PR merges.

## Candidate approaches

### A. Local CLI process runner (recommended first)

A small Python script or similarly simple executable, invoked intentionally by the Creative Director, controls a single issue's state machine:

1. Validate repo/issue/approval, `gh` auth and `opencode` binary/agents/provider. Check clean worktrees and avoid reusing an active issue branch without explicit consent.
2. Dispatch a **new, isolated** development session through `opencode run --agent build` in the issue worktree. Use the working ChatGPT-connected model; select it explicitly with `--model` only after verifying its exact CLI ID. Do not assume an interactive TUI's model choice transfers to every subprocess.
3. Capture exit status and logs; verify a real PR and its linked issue, commit, changed files and concrete test evidence. Never interpret a convincing final paragraph as success without artifacts.
4. Create a **fresh read-only Reviewer** session using `opencode run --agent producer-reviewer` in a separate disposable checkout at the PR head, with effective permissions verified. Follow [Reviewer test initialization](#reviewer-test-initialization). Do not reuse the Developer's conversation/session.
5. On confirmed review blockers, hand findings to a new/continued Developer session in the development worktree; then rerun validation and fresh review, with **one bounded correction cycle** initially. On ambiguity, failed tools, timeouts, or repeated defects, stop and escalate.
6. Return the PR URL, issue, head SHA, validation commands/results, review verdict, evidence and pending Creative Director acceptance. Do not merge, close issues manually, or delete worktrees automatically.

**Why first:** Native `opencode run` already supports one-shot prompts, `--agent`, `--model` and `--format json`; plain subprocess and `gh` operations are easier to inspect and debug than an event-driven service. Sequential execution avoids competing writer sessions and runaway token use. **This first version is implemented, with an authenticated live end-to-end pilot still pending.**

### B. OpenCode native subagents

Change suitable role profiles to `mode: subagent` or `mode: all` and let the Lead invoke them through OpenCode's native `subagent` tool, with explicit permission rules. Subagents have fresh child context and report to their parent. Good for research, architecture advice and **review**.

**Constraint:** The proven built-in **Build** agent is a **primary** agent; the standard native subagent tool is not an equivalent way to start a separate Build primary session. Replacing Build with a custom Developer subagent would be a separate capability experiment. Native subagents also need carefully verified permission and workspace separation. Therefore do **not** use this as the initial replacement for A.

### C. OpenCode server/API or SDK orchestrator

Use the local shared OpenCode server (or an explicitly started local server), session endpoints, and event/status APIs to create and observe **separate primary sessions**. This can support pause/resume, richer reporting, status visibility, and eventually parallel approved tasks. Keep the service local and authenticated; do not expose it to the internet.

**Tradeoff:** More moving parts (session tracking, permission events, crashes/reconnects, cancellation, idempotency) than a CLI runner. Consider only when the CLI pilot succeeds and additional control is justified.

### D. OpenCode built-in automations (version-dependent)

OpenCode **v2.4.0+** documents time/interval/cron and MCP-event automations; check `opencode --version` and `/automation` before relying on the feature. Useful later for reminding the Lead about a PR, a failed CI result, or a change in an issue. **Do not assume an automation can independently orchestrate all Build-primary/Reviewer permission and worktree boundaries**. The event-source/MCP integration would still need to be designed and authorized. Avoid unattended runs at first.

### E. GitHub Actions / webhook service

GitHub events can trigger CI and, eventually, an external coordinator. This is strongest for deterministic tests or a later always-on workflow. It is **not** the preferred initial AI worker: GitHub-hosted runners do not inherit the Creative Director's local ChatGPT sign-in; a hosted inference credential and potentially additional API spending would be required. Never copy local authentication credentials into CI.

## Recommended sequence

**Stage 0 — Verify locally (read-only).** From the repository root:

```sh
command -v opencode
opencode --version
opencode run --help
opencode debug agents
command -v gh
gh auth status
git status --short --branch
```

Do not paste any credentials. Confirm the exact connected model and that `producer-reviewer` is recognized with effective read-only tool restrictions. `opencode run --agent build "..." ` is a *documented syntax example*, not evidence that a background session has been successfully launched on this computer. Confirm the CLI supports the flags used before coding the runner.

**Stage 1 — One issue, supervised.** The standard-library CLI runner and unit tests are now committed. **Next:** perform a dry-run and one explicitly authorized live pilot on the Creative Director's machine. Validate the exact model/provider, permission handling, developer artifact, fresh Reviewer, PR gate and human acceptance. Do not advance to board automation until this succeeds.

**Stage 2 — After the pilot succeeds.** Make the Lead a consistent user-facing entry point that invokes the verified runner through a bounded interface. Introduce event-driven triggers or API orchestration only if continuous monitoring measurably reduces manual work. Do not run a fully autonomous backlog worker by default.

## Operational and safety contracts

- **Status and idempotency:** Record issue ID, authorized scope, branch/worktree, developer/reviewer session IDs (when available), PR, head SHA and phase. Do not open duplicate PRs or restart already-running work on repeated invocations.
- **Execution safeguards:** No `--auto` permission bypass by default; never silently use `git clean`, force-reset, overwrite existing work, push to `main`, or merge. Exact permissions must be tested; role text does not enforce filesystem or shell security. A Reviewer can run permitted tests in a disposable copy but must not mutate production or submit commits.
- **Failure detection:** Nonzero process exit, missing PR, missing main scene, failed tests, missing verification evidence, unsupported CLI flags, changed model/provider or repeated review defects are explicit blockers—not success.
- **Costs:** Use the existing ChatGPT subscription allowance; no API key fallbacks, paid credits, new subscriptions or unattended high-volume schedules without Creative Director approval. One issue at a time for the pilot.
- **PR handoff:** Include issue and parent references, exact tested commit, actual commands and outputs, screenshots or stated limits, independently grounded Reviewer verdict, and explicit pending Creative Director acceptance. No automatic merge/closure by the runner.
- **Scope:** This orchestration plan does not choose the production game engine. Issue #4 remains the architecture decision authority; Issue #14 is a comparison prototype, not permission to commit production rendering.

## Sources (check against installed version)

- OpenCode CLI: https://opencode.ai/docs/cli/commands/ (`run --agent`, `run --format json`, sessions)
- OpenCode agents and modes: https://opencode.ai/docs/agents/ (primary vs subagent, fresh contexts and permission rules)
- OpenCode service and API: https://opencode.ai/docs/api and https://opencode.ai/docs/cli/web
- OpenCode v2.4.0 automations: https://opencode.ai/changelog/v2.4.0
