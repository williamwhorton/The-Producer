# Gameplay UI layout sketches — #271

Two unapproved paper layouts for [#256](https://github.com/williamwhorton/The-Producer/issues/256), to read alongside the [current-game audit](README.md). Each row compares the same state. Labels and proportions are illustrative. The boxes represent reserved screen regions, not styling or final menu conventions.

**Shared grammar.** The status line stays in place as the phase changes; playback is available only when the phase permits it. In live and manual pause, **History** stays in the status line regardless of what is open in the dock. The view controls stay together whenever the house is interactive: current floor, rotate left/right, zoom/Overview (right-drag to pan). `*` marks the selected or previewed world target; `-->` shows pointer movement. `[−]` collapses the dock; its labeled entry reopens it. In either layout, dismissing a panel leaves the mic where it was. Cancel an armed fixture, an unconfirmed order, a queued order or a proposed doll explicitly: collapsing the dock must not silently commit or discard any of them.

### 1. Initial preparation · fixture tool armed

```text
A · SIDE INSPECTOR
+--------------------------------------------------------------+
| Preparation · stopped                   [Start] [Start paused]|
+---------------------------------------+----------------------+
| HOUSE / ground floor                  | Preparation      [−] |
|                                       | [Popping bulb]       |
|       * eligible Parlor bulb <--------| Click fixture        |
|         floor is not a bulb site      | [Cancel targeting]   |
|                                       | [Participant dossiers]|
+---------------------------------------+----------------------+
| [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]              |
+--------------------------------------------------------------+

B · LOWER TRAY
+--------------------------------------------------------------+
| Preparation · stopped                   [Start] [Start paused]|
+--------------------------------------------------------------+
| HOUSE / ground floor                                          |
|         * eligible Parlor bulb; floor is not a bulb site      |
+--------------------------------------------------------------+
| [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]              |
+--------------------------------------------------------------+
| Preparation [−]  [Popping bulb]  Click fixture                 |
|                  [Cancel targeting]  [Participant dossiers]  |
+--------------------------------------------------------------+
```

Choose the fixture preparation, then click its eligible physical site. Invalid click leaves the tool armed; cancel exits without installing. Selecting the same prepared fixture with its tool can remove it. Other setup tools use their actual sites; the portable doll is absent here. Start and Start paused remain phase exits.

### 2. Live · camera, mic and contextual action

```text
A · SIDE INSPECTOR
+--------------------------------------------------------------+
| Live · Day 1 08:07 [Pause] [Speed] [History] Orders 0 [Menu]   |
+---------------------------------------+----------------------+
| HOUSE / ground floor                  | Context          [−] |
|                                       | Study fixture        |
|                 * Study bulb          | Prepared bulb: ready |
|                                       | [Pop bulb]           |
+---------------------------------------+----------------------+
| Mic: Study · “I heard a phone ring.”                         |
| [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]              |
+--------------------------------------------------------------+

B · LOWER TRAY
+--------------------------------------------------------------+
| Live · Day 1 08:07 [Pause] [Speed] [History] Orders 0 [Menu]   |
+--------------------------------------------------------------+
| HOUSE / ground floor                    * Study bulb          |
+--------------------------------------------------------------+
| Mic: Study · “I heard a phone ring.”                         |
| [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]              |
+--------------------------------------------------------------+
| Context [−]   Study fixture · Prepared bulb: ready [Pop bulb] |
+--------------------------------------------------------------+
```

A room, object or participant click sets the room mic deliberately; floor, rotate, pan, zoom and panel navigation do not. Display captured speech at the view edge and keep the mic label visible if the focused room goes offscreen. **History** opens the same dock from any live or manually paused view and shows a scrollable record of attended intelligible dialogue; keep gaps and omit unavailable attribution. A live action opens confirmation in that same dock; confirming while running queues it for the scheduler, with no new auto-pause.

### 3. Paused · confirm an action, inspect or cancel an order

```text
A · SIDE INSPECTOR
+--------------------------------------------------------------+
| Paused Day 1 08:07 [Resume] [Speed] [History] [Orders 1] [Menu] |
+---------------------------------------+----------------------+
| HOUSE / ground floor                  | Action review    [−] |
|                                       | Study: Pop bulb      |
|                 * Study bulb          | [Queue for resume]   |
|                                       | [Back]               |
|                                       | Orders view:         |
|                                       | Parlor: Set hot      |
|                                       | [Cancel order]       |
+---------------------------------------+----------------------+
| Mic: Study   [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]|
+--------------------------------------------------------------+

B · LOWER TRAY
+--------------------------------------------------------------+
| Paused Day 1 08:07 [Resume] [Speed] [History] [Orders 1] [Menu] |
+--------------------------------------------------------------+
| HOUSE / ground floor                    * Study bulb          |
+--------------------------------------------------------------+
| Mic: Study   [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]|
+--------------------------------------------------------------+
| Action review [−]   Study: Pop bulb [Queue for resume] [Back] |
| Orders view:        Parlor: Set hot [Cancel order]             |
+--------------------------------------------------------------+
```

The “Orders view” line denotes alternate dock content opened by the persistent count, not a second list. Queue for resume changes the count to two and leaves the clock stopped. Back discards only the unconfirmed action. Cancel order removes the selected pending item while paused; resume executes only confirmed remaining orders. An unconfirmed action never becomes an order through Resume alone. Running cancellation availability is unchanged.

### 4. Dossier · pre-study research

```text
A · SIDE INSPECTOR
+--------------------------------------------------------------+
| Paused Day 1 08:07 [Resume] [Speed] [History] [Orders 1] [Menu] |
+---------------------------------------+----------------------+
| HOUSE / ground floor                  | Dossier          [−] |
|                                       | [Portrait] Mara Ellis|
|        * Mara                         | Age, sex, occupation |
|                                       | Background           |
|                                       | Documented hook      |
|                                       | [Back to selection]  |
+---------------------------------------+----------------------+
| Mic: Parlor  [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]|
+--------------------------------------------------------------+

B · LOWER TRAY
+--------------------------------------------------------------+
| Paused Day 1 08:07 [Resume] [Speed] [History] [Orders 1] [Menu] |
+--------------------------------------------------------------+
| HOUSE / ground floor       * Mara                            |
+--------------------------------------------------------------+
| Mic: Parlor  [Ground floor] [Rotate L/R] [Zoom −/+] [Overview]|
+--------------------------------------------------------------+
| Dossier [−]   [Portrait] Mara Ellis   [Back to selection]      |
| Age, sex, occupation | Background | Documented hook          |
+--------------------------------------------------------------+
```

Pre-study research is available through the cast during briefing/setup and from a selected contestant during live play. A documented hook appears only if known. Neither sketch adds tracking, emotional interpretation or current private state. In B, a long record scrolls inside the tray independently of the house; the portrait and metadata can sit beside the text.

### 5. Nightly checkpoint → nightly placement

In the normal seed-21 run, both sketches first show the automatic checkpoint as a modal card: **Round 1 complete · Day 2 02:00 · Paused**, **Attended dialogue**, **Continue to nightly preparation**. The house behind it is inactive. Continue takes the player to the corresponding layout below, still at 02:00. The same phase exit reads **Resume without a change** until a proposal is valid and pending.

```text
A · SIDE INSPECTOR
+--------------------------------------------------------------+
| Nightly · Day 2 02:00 paused → 03:00  [Stage doll and resume] |
+---------------------------------------+----------------------+
| HOUSE / upper floor                   | Minor change     [−] |
|                                       | 1 available          |
|       * open Reading Room floor <-----| [Drag doll]          |
|         Valid drop → proposal         | Proposed: Reading Rm |
|                                       | [Clear proposal]     |
+---------------------------------------+----------------------+
| Mic: Parlor   [Upper floor] [Rotate L/R] [Zoom −/+] [Overview]|
+--------------------------------------------------------------+

B · LOWER TRAY
+--------------------------------------------------------------+
| Nightly · Day 2 02:00 paused → 03:00  [Stage doll and resume] |
+--------------------------------------------------------------+
| HOUSE / upper floor          * open Reading Room floor       |
|                       ^        Valid drop → proposal          |
+-----------------------|--------------------------------------+
| Mic: Parlor   [Upper floor] [Rotate L/R] [Zoom −/+] [Overview]|
+-----------------------|--------------------------------------+
| Minor change [−]   [Drag doll]  1 available                   |
|    Proposed: Reading Room       [Clear proposal]              |
+--------------------------------------------------------------+
```

Drag across the dock boundary and drop on a valid floor or supported surface. Keep the preview and its valid/invalid explanation readable; navigating floors mid-drag must stay possible. A wall drop creates no proposal; dragging again can reposition a valid proposal. Escape/clear cancels placement according to the current gesture or proposal state. Only Stage doll and resume spends the one provisional slot; skipping spends none. Resume runs the existing one-hour simulation window, then returns to live operations.

### 6. Aftermath → results

In both layouts **Haunting established · Observation only [View results]** replaces the live phase actions while **History** and camera/listening remain available in aftermath. **Abandon…** instead opens a confirmation with a safe Cancel. Either outcome then uses the same centered results region with no active house or dock:

```text
                 SKIRMISH RESULTS
             +-------------------------+
             | Victory / Abandoned     |
             | Established outcome     |
             | Scenario seed           |
             | [New skirmish]          |
             | [Main Menu]             |
             +-------------------------+
```

**Collapsed state (A and B):** only the slim status/view rows and the labeled entry to reopen the dock remain. The house reclaims the reserved space. In live and manual pause, **History** stays in the status line and opens the dock directly to attended dialogue. If a task is outstanding, keep the armed tool/proposal and its cancel affordance reachable in that compact state; phase actions and the pending count do not move.
