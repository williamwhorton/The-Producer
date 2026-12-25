# Assignment v2 cutover and approval-field retirement (#241)

The Creative Director owns the cutover and field retirement. Keep the field and its existing values through verification. The repository code changes the publication/dispatch contract; it does not migrate live issues in bulk.

## Tooling affected

- `tools/sync_assignment.py` and the default-branch status workflow replace v1 sync with owner-authorized v2 reconciliation and publication. The generic Type/Priority/Workstream metadata backfill never authorized work and does not consume the old field.
- `tools/ready_selection.py`, `tools/run_ready.py`, direct `tools/orchestrate.py` launches/retries and corrections, and `tools/resume_blocked.py` use the new gate. Existing code-merge acceptance and read-only PR review remain separate.
- `tools/read_ready.py` and `tools/board_snapshot.py` stop reporting the legacy value. The private snapshot's record is `BOARD_SNAPSHOT_V2`; update consumers to require schema 2. Historical investigation records and old test fixtures preserve legacy evidence.
- Role instructions, decision/feature templates, and board and assignment guides describe today's human handoff and publication procedure.

## Read-only inventory — 2026-12-25 UTC

`gh issue list` returned 39 open issues: 36 Backlog (none labeled `agent:developer`), two Ready (#52 and #54, both labeled `agent:developer`), and one In Progress (#241). The only open v1 declaration was #241. Per-issue CLI reads verified the referenced design issue states, native types and assignees. Public REST issue and `blocked_by` reads for #52 and #54 returned `total_blocked_by: 0` and `[]`: their issue-body references are not native dependencies. Owner-only field values were not available from the development session; an anonymous empty list does not establish that an owner field is unset. The repository reported public visibility, so the private-only `/board` snapshot is not a live verification route here. Refresh this inventory before cutover.

| Category | Observed issues | Required owner/Lead action |
|---|---|---|
| Approved Developer work eligible for controlled migration | #241 is explicitly authorized and active, so leave its v1 record in place for the current run. No other open issue was confirmed eligible for migration as-is. | Drain the active #241 run through review. For a future already-approved assignment, verify its authorization, native fields and prerequisites individually; convert and publish it using the steps below. |
| Stale Ready / unresolved gate | [#52 onboarding](https://github.com/williamwhorton/The-Producer/issues/52), native Feature, Ready, no v1/v2 declaration or native blockers. | Lead: reconcile existing open decisions #20 (journeys; owner assigned, native Type unset), #189 (experience gates), and #191 (usability). Reconcile the already closed references #16, #17, #40, #41, #42 and #51 against actual accepted scope/completion. #16/#17 lacked native Type on this read; see the historical procedure below for #16. Owner: confirm the bounded onboarding scope and which links actually gate it before publication. |
| Stale Ready / unresolved gate | [#54 settings](https://github.com/williamwhorton/The-Producer/issues/54), native Feature, Ready, no v1/v2 declaration or native blockers. | Lead: reconcile existing open decisions #21 (platform; native Type unset), #191 (input/accessibility), and #192 (audio direction). Read accepted completion of the already closed #40, #41, #42, #44 work. Owner: confirm target platform, supported input/display and accessibility scope, and the exact dependency set before publication. |
| Existing human decision work | #20 was the only owner-assigned open decision found, with native Type unset and status Backlog. Native Design Decisions #173–#175, #187–#192, #195, #197, #198 and #202 were unassigned Backlog. #21, #22 and #25 propose decisions and had neither native Type nor assignee. | Keep their historical records. Confirm the role of each existing issue, and set native Design Decision and assign `williamwhorton` when the owner wants that decision prepared. Make its ask, decision evidence and downstream links explicit. Do not duplicate existing decisions to fill metadata gaps. |
| Other Backlog / unresolved scope | Remaining Backlog work had no Developer label/publication and was not selected for migration. | Leave it unscheduled until the Lead identifies a bounded approved deliverable. For any Yes, unset, conflicting or inaccessible approval evidence, the owner reconciles the decision and scope before authorizing migration. |

Refresh the open issue inventory and inspect full issue records with the owner's existing authenticated CLI. These commands are read-only:

```sh
gh issue list --repo williamwhorton/The-Producer --state open --limit 1000 --json number,title,body,issueType,labels,assignees,projectItems
gh issue view 52 --repo williamwhorton/The-Producer --json number,title,state,body,issueType,assignees,labels,projectItems
gh issue view 54 --repo williamwhorton/The-Producer --json number,title,state,body,issueType,assignees,labels,projectItems
```

For each candidate or prerequisite, set `ISSUE` to its issue number and use the same API version as the runner. Compare the exact issue number/URL, count and native links, including closed dependencies. Read the old field while it still exists; if the token cannot see it, use the owner's GitHub issue field UI and record the unknown until verified.

```sh
gh api --method GET -H 'X-GitHub-Api-Version: 2026-03-10' "repos/williamwhorton/The-Producer/issues/$ISSUE" --jq '{number,title,type,issue_dependencies_summary}'
gh api --method GET --paginate -H 'X-GitHub-Api-Version: 2026-03-10' "repos/williamwhorton/The-Producer/issues/$ISSUE/issue-field-values?per_page=100"
gh api --method GET --paginate -H 'X-GitHub-Api-Version: 2026-03-10' "repos/williamwhorton/The-Producer/issues/$ISSUE/dependencies/blocked_by?per_page=100"
gh issue view "$ISSUE" --repo williamwhorton/The-Producer --comments
```

## Carry forward an accepted historical decision

Use this procedure only for a documented owner decision with a current manual **Completed** closure before `2026-12-25T00:00:00Z` (the start of the #241 inventory date). The Creative Director must verify the original acceptance and exact scope before editing. A closed state, old marker, or related merged PR alone is insufficient. Keep unknown, rejected or reopened decisions pending.

For [#16](https://github.com/williamwhorton/The-Producer/issues/16), the owner closed it on `2026-11-27T01:36:33Z`, then edited the resolution on `2026-11-27T01:42:49Z`. It has the legacy non-code marker, is assigned to the owner, and points to [PR #87](https://github.com/williamwhorton/The-Producer/pull/87), merged into `main` by the owner. Setting native Type alone cannot carry that acceptance forward. Read the evidence without changing the issue:

```sh
gh issue view 16 --repo williamwhorton/The-Producer --json body,issueType,assignees
gh pr view 87 --repo williamwhorton/The-Producer --json state,mergedBy,baseRefName,url
gh api graphql -f 'query={repository(owner:"williamwhorton",name:"The-Producer"){issue(number:16){state stateReason lastEditedAt editor{login} timelineItems(last:1,itemTypes:[CLOSED_EVENT,REOPENED_EVENT]){nodes{__typename ... on ClosedEvent{id createdAt actor{login} closer{__typename}}}}}}}'
```

If the owner confirms #16 is needed as a prerequisite and the evidence still matches, set its native Type to **Design Decision**, verify `williamwhorton` is the sole assignee, and have the owner edit the first five nonempty lines as shown below. Copy the **current** `ClosedEvent.id` from the query; the example uses #16's verified ID. Keep the existing resolution, historical body and links below the record. Leave the issue closed.

```text
Selection completion: non-code
Decision outcome: approved
Approved choice: The five starter actions recorded in PR #87.
Approved scope: The qualitative shared mechanics in PR #87; numerical balance and implementation remain deferred.
Historical decision closure: CE_lADOV3Osq88AAAABhkRMtM8AAAAItr5uUQ
```

From the v2 checkout, verify the same prerequisite gate used by selection and direct dispatch:

```sh
python3 -c 'from tools.read_ready import gh_json; from tools.ready_selection import accepted_closure; print(accepted_closure(gh_json, 16) or "accepted")'
```

Before migration, expect a native Type or decision-record exclusion. After the owner records the verified migration, expect `accepted`. A later closure cannot reuse this record; if the decision needs to be revisited, follow the standard decision handoff and record a new approval before a new owner closure. This check only validates the prerequisite; #52 still needs its own approval, exact links and v2 publication.

## Stage, publish, and verify

1. **Before merge:** Review #241's exact PR head and run `python3 -m unittest discover -s tests`. On the trusted host, with the configured `PROJECT_NUMBER`, save a pre-cutover `python3 tools/read_ready.py --select` report using the installed runner's checkout. Confirm known Yes/unset/ambiguous or unapproved Ready cards are excluded. Snapshot the existing declarations, native fields/links and accepted evidence for the issues the owner intends to migrate. Do not disclose credentials.
2. **Pause all dispatch:** Stop Ready polling and manual `orchestrate.py`, correction and recovery starts on all hosts. Let the active #241 runner finish its already authorized review handoff; do not interrupt or duplicate retained work. Check the status/assignment and metadata workflow queue for pending commands before switching code. The previous Ready selector cannot select a v2 issue because its first-line marker is different, and the previous default-branch workflow cannot consume `/assignment sync-v2`. The previous direct launcher is not a safe dispatch fallback during cutover.
3. **Owner merges after review and updates supported checkouts.** In the clean primary checkout on `main`, run `git pull --ff-only origin main` and `git rev-parse HEAD`; confirm the merged change is installed on each dispatch/recovery host and the trusted default-branch workflows. Keep automated polling stopped and the legacy field intact. Leave historical v1 declarations and evidence intact on completed or already-active issues. Review any existing PR in review-only mode; if a legacy active issue needs a new Build pass, escalate to the owner for a separately scoped handoff rather than relabeling or rewinding its active card.
4. **Migrate only a confirmed issue.** Review scope, legacy value, Type, Priority, Workstream, assignees and actual dependencies. An old `No` is not enough; old Yes/unset/unreadable clears only after explicit owner reconciliation and, when required, a human-owned decision with verified scope. Use the [decision handoff](project-board-setup.md#human-decision-handoff) on existing suitable issues. Preserve prior issue/ADR/acceptance links. Update the reviewed issue body with the documented [v2 declaration](project-status-automation.md#owner-authorized-assignment-synchronization). Leave the legacy field alone, and wait until the next second after editing before publishing.
5. **Owner publishes one issue:** `gh issue comment "$ISSUE" --repo williamwhorton/The-Producer --body '/assignment sync-v2'`. Inspect the matching **Sync GitHub Project Status** run. Expect the exact native Type, Priority, Workstream and prerequisites to verify, the card to read Ready, and a new or already-current `Assignment publication v2:` receipt authored by `williamwhorton`. Use the GET commands above and `gh issue view "$ISSUE" --repo williamwhorton/The-Producer --json projectItems` for independent read-back. If conflicted, inspect the exact mismatch; only the owner may explicitly authorize `/assignment sync-v2 --replace` for that issue after reviewing the intended changes.
6. **Post-merge acceptance while the field is still present:** With approved fixtures only, run `python3 tools/read_ready.py --select`. Verify a published issue with accepted prerequisites is eligible; a published dependent with an open or unaccepted decision says `WAIT`; a human-owned Ready decision and legacy Yes/unset/unmigrated Ready issues say `SKIP`. #52 and #54 should remain excluded until owner reconciliation. For a single eligible test issue, run `python3 tools/orchestrate.py "$ISSUE" --model openai/gpt-6.2-sol --dry-run` using an available ChatGPT-connected model. Expect successful read-only preview only for the authorized Ready issue; an unresolved or unpublished issue must fail. Record the tested revision, fixture issue numbers, run URL, status and outputs. If there is no eligible fixture available, the positive live check and retirement are pending; do not promote #52 or #54 to supply one.
7. **Retirement gate:** Only after independent review, evidence from both selectors during cutover, a successful live v2 publication/read-back, and confirmation that all supported runner versions, workflows and board snapshot consumers use v2 may the Creative Director retire **Requires human approval** through GitHub's field configuration. Preserve owner-reviewed historical evidence before removal. Re-run the read-only checks after retirement and resume dispatch only after the owner accepts the results. No Developer-driven schema deletion.

## Recovery and rollback

If publication fails, keep dispatch paused. Inspect native links and field values, the current card, receipt and exact Actions run; assume some writes may have landed. Resolve the issue-specific problem and use a fresh owner command. Do not replay old jobs, infer approval from stale Ready, restore old fields from guesses or delete decision evidence.

If the rollout cannot proceed, keep the field, values, publication records and claims intact. The owner can review a revert PR to restore the previous default-branch workflow and install the matching previous tooling; keep dispatch stopped throughout. Restoring code alone leaves v2 issues ineligible to the old selector. Prefer fixing forward; any temporarily restored v1 assignment needs an individual owner review of the archived declaration, current native field values/links, actual accepted prerequisites and lack of active claims. Do not convert an unresolved decision into `No` to restore service. After field retirement, do not roll back to a runner that depends on the retired field; keep dispatch paused and repair v2.
