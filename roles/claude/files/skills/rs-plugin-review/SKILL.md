---
name: rs-plugin-review
description: Review a RuneScape 3 Lua plugin branch, PR or diff for frame cost, client API misuse, Jagex moderation rules and game UI, then fix confirmed findings in their own commits. Use instead of deep-review whenever the code under review is an RS3 plugin (a main.lua and plugin.json the client loads).
---

# RS3 plugin review

A plugin runs inside the game client's frame. Every component write, client read and allocation in a handler is paid in the player's frame time. The API is thinly documented, Jagex moderates every release, and Lua has no type checker. The bugs a normal review misses sit on the *hot path*, in a call form nobody confirmed, and in game state the plugin changed and never restored. The review runs on the local branch, so the plugin is right before it is pushed or submitted.

Run the `deep-review` skill's workflow, `../deep-review/SKILL.md` from this skill's folder, including its ledger, refutation pass and report. Each step below adds to deep-review's step of the same number; where the two disagree, this file wins. Load `runescape-plugin-api` as well: every API name and call form in the change is checked against its references.

A cloud session has no `runescape-plugin-api` skill. Check names and call forms against the repo's client notes, the stand-ins in its `spec/support` and Jagex's docs under https://developer.runescape.com/rs/ instead, which WebFetch reads there. Look for em dashes, doc citations and attribution lines by hand in place of `no-doc-refs.sh`, and say in the report which names nothing confirmed. The fake client finds no name dumps there either, so sprites, interfaces, items and components have no ids and RuneUI does not load on it. Write the names from RuneUI's `spec/support/names.lua` to a scratch folder, at the path and in the columns `fake_client.lua` lists under `NAME_DUMPS`, and run with that folder as `HOME`.

## Step 1, scope

Add to the reading list `plugin.json`, `.luacheckrc`, `.stylua.toml`, every module `main.lua` requires, and the repo's client notes, the doc that lists client behaviour found by testing (`docs/client-notes.md` in RuneUI). Read a plugin under about 3,000 lines in full: a handler's cost is the sum of its call tree, so a one-line change in a tick handler is judged against everything it reaches.

- Record `git rev-parse HEAD` before reading and check it again before the report. Review any commits that landed between.
- When the branch is gone or equals its base, take the base from the parent of the first commit the plan lists, or the reflog. For a whole-plugin review, use the root commit and say so.
- A plan step left unticked that the branch does not claim is open, not missing. List it under "Plan and spec" as open.
- When the plan links a picked mock, read it with the Artifact tool before judging look, layout or copy.
- The ledger's "Frame budget" section holds the steady numbers the last review measured per hot path handler. Keep them as the baseline for step 6. RuneUI needs none, since step 6 measures the base and the branch in one run.

## Step 2, change map and hot path map

`change_map.py` finds Lua `function` and `local function` definitions. Trace fields assigned as `M.name = ...` and functions returned inside tables by hand with `rg`. Skip it when the whole plugin is read in full.

Then map the hot path: every `Event.<Name>.Subscribe` and every `:Subscribe(ui.Hook...)`, its rate, and the functions it reaches. The fake client in step 6 prints the subscriptions to check the map against.

- `Event.Draw` runs every rendered frame. RuneUI measured about 30 a second; the client can draw at the display's rate.
- `Event.Logic` runs 50 times a second.
- `Event.ServerLogic` runs every 0.6 s.
- `Event.VarTransmit` and the inventory events arrive in bursts, many per tick in combat.
- `ONMOUSEREPEAT`, `ONHOLD` and `ONCLICKREPEAT` repeat while the cursor hovers or holds. Other hooks fire once per user action.

Everything reachable from the first four is hot path.

## Step 4, plan and spec

Grade a requirement "needs a client run" when only the real client can settle it: rendering, layout, font metrics, the frame cost of a client call, or how a game interface behaves. Name the `prl` check that settles it. A visible change whose check nobody has done is open, however good the specs are.

## Step 5, checklists

Walk the five references in place of deep-review's stack files, and answer each item with "checked, fine because ..." or "finding". Keep deep-review's `references/bug-classes.md` for nil, boundaries and copy drift.

- `references/frame-budget.md`: hot path writes, client reads, allocation and idle handlers.
- `references/api-contract.md`: call forms, proxy reads, lifecycle and restore, components, persistence, Lua 5.4.
- `references/game-ui.md`: accessibility, play over the game world, input, tooltips and states.
- `references/moderation.md`: Jagex plugin rules per feature, and what a player or moderator reads.
- `references/structure.md`: copied code, long functions, unused code and comments, which `deep-review` leaves out.

## Step 6, execute

From the plugin root, with `eval "$(luarocks --lua-version 5.4 path)"` and `~/.luarocks/bin` on `PATH`:

1. `busted`, `luacheck .`, `luac5.4 -p` on every `.lua` file, and `stylua --check` on the paths CI checks. Paste the results. A StyLua failure is MINOR. Run `stylua` on each file a fix touches and repeat until `--check` passes, since one pass does not always settle a table.
2. The repo's submission zip script, such as `tools/build-zip.sh`, and its listing: per `references/moderation.md`, only runtime files. A repo without one gets a finding. Then the `runescape-plugin-api` skill's `scripts/no-doc-refs.sh --range <base>`. It fails on an added line that cites the skills or the Jagex docs or carries an em dash, and on a commit message that does so or carries a Claude session or co-author line. Check that the repo has it installed as `pre-commit` and `commit-msg`. Install it if not, or report it in a report-only run.
3. Run the fake client, `scripts/fake_client.lua` beside this file: `lua5.4 <this skill's folder>/scripts/fake_client.lua <plugin dir> [scenario.lua]`. With no scenario it ticks against an empty game. For a change that draws, write a scenario in the scratchpad: set the vars and game components the change reads, as named in the plugin's adapter and the API skill's `references/observed/`, call `fake.load()`, tick until the state settles, then measure two unchanged ticks, a hover, a click, an idle Logic tick, and any window the change touches through `fake.ribbon`, `fake.button`, `fake.checkbox` and `fake.confirm`. The script header lists the calls. Scenarios are scratch checks, never committed.

   A drag, a hover or a press goes through the mouse, `fake.moveTo`, `fake.down`, `fake.up` and `fake.wheel`, which finds the hit area on top and lets go of it as the client does. `fake.hook` runs a hook the mouse might never reach.

   For RuneUI, run `scripts/runeui/compare.sh <plugin dir> <base>` first, which takes under three minutes on four cores. It plays the base and a copy of the working tree through the same 69 walks, some from settings the last release and the base saved, and reports errors, steady writes, leftovers after shutdown, what is drawn, changed in the game or saved differently, and the frame budget of both. One walk opens every page and tab and the guided setup, and goes through a boss fight. The rest drag at random, interrupt half of the drags, and meet a crowd, another character and frames that come late. The budget covers a tick at rest, in a fight, with a cast and in a crowd of 200, how often a cast builds the cooldown bars, and the memory held before the options open and after they close.

   The report counts the pages it opened: fewer than the sidebar has means a file named at the top of `walk.lua` was renamed. Trace every difference to the change that means it. No difference is not proof: its walks save no boss fight, press no right click menu entry, and do not count what a window reads as it is built again, so write a scenario for a change there. Before a release run it against the last approved version's tag too.
4. Hold the *steady tick* bar: a tick where no game state, cursor or hover changed makes 0 writes. "writes by field" names the property that keeps changing. An idle steady tick above 0 on a hot path is MAJOR. Writes while the player drags or configures are expected, per frame-budget.md's "Configuring versus playing"; a drag that follows the cursor slower than every frame is the finding there. Compare each handler's client reads and KB allocated with the ledger's baseline; growth the change does not explain is a finding. Zero writes hides work done twice, so run a tick with a cast through `fake.calls` too and look for a model or a bar built more than once.
5. End the scenario with `fake.shutdown()`. It must report 0 plugin layer children left and 0 game component properties left changed. Before that, open, use and close each window the change touches a few times, and call `fake.hooksOnDestroyed()` after each round. A count that grows is graded per `references/api-contract.md`, "Lifecycle and restore".
6. When the change claims a cost improvement, run the same scenario on the commit before the claim's commit and report both. Extract it with `git archive <sha> | tar -x -C <scratch dir>`, which leaves the repo untouched.
7. A commit labelled `refactor:` draws, changes and saves what its parent does. For RuneUI, `compare.sh` against the parent reports 0 on every line but nesting. A difference is a finding, or the commit is not a refactor.
8. In a repo with busted specs, once the change is committed, run `scripts/breaks.py <repo> <base> <file>...` on the files it touched. It breaks one changed line at a time and lists the breaks no spec catches. Each needs a spec, or the line does nothing and goes. It lists those that timed out apart, since a time out says nothing about the specs: read the line, or run it again alone. A file most specs reach takes a few minutes, so run those one at a time.

The fake client proves counts, allocation and Lua errors. It does not prove rendering, layout or real client behaviour. Mark anything that depends on the client as unverified, such as a position or the frame cost of a client call, and name the `prl` check that would settle it. When the repo has a `verify-*` skill, drive each user-facing change through it. When a client run confirms a fact, record it per the API skill's "Recording discoveries".

## Step 7, refute and triage in game terms

A claim's trigger is a game state or player action: a combat burst of `VarTransmit`, a swap of target, weapon, ammo or profile, an interface that unloads or reloads, a target picked after the cast that marks it, logging out and in as another character, a loading screen, the world map opening, a crowd at a bank, a slow computer whose first frame after a tick comes late, `prl` or a re-enable, the option turned off mid-session, a drag released off the component, another mouse button or the game's menu in the middle of a drag, a Retina display, saved data from an older version.

For the refutation, give the fresh subagent the plugin directory, the base ref, `scripts/fake_client.lua`, and the `runescape-plugin-api` references, and leave out your notes. A claim about counts, allocation or a Lua error is settled by a fake client scenario, not by reading. A claim about the real client that no reading or scenario settles stays only when its impact is high, marked unverified with its `prl` check.

These stay out of the report: luacheck or StyLua output a fix already resolves, "cache this" without a steady tick count behind it, a call form the references confirm, and an API name you could settle by opening the reference. Findings from `references/structure.md` stay in, although `deep-review` leaves style out.

Write the failure scenarios as a player or a moderator meets them. What catches each one: a busted spec, a fake client scenario, luacheck, the `no-doc-refs.sh` hook, Jagex moderation, or a player report.

Severity in game terms:

- **BLOCKER**: a submission zip holding anything the runtime does not load. Another player's data saved. Any name tied to purchases, Treasure Hunter, banking or account security, even to read a harmless value. A hidden interface taking other windows or a needed control with it. An error raised from a hot path handler, which repeats every tick. A game interface left invisible, broken or recoloured after shutdown, reload or the option turning off. A prohibited feature under moderation. Saved settings lost through a renamed key or a load that raises on old data.
- **MAJOR**: a bare id number, in a data file or anywhere else. Code copied to a second place, a function the change takes past about 300 lines, or a limit raised to let the change pass. A default colour unlike the game's. An idle steady tick above 0 writes. Client reads or allocation that grow with session length or loop without a bound, including a scan over config structs at runtime. A Draw or Logic handler that works while idle. An API name or call form missing from the references. A `GetComponent` call that can receive nil. A game change with no restore path. A combat feature with no visible source in the game. A signal carried only by a forbidden colour pair. A comment, doc or commit message citing the skills or the Jagex docs, or a commit message carrying an attribution line.
- **MINOR**: a player-facing doc left stale by the change, or one that names source files. Otherwise MINOR and NOTE follow deep-review.

## Step 8, fix

Each fix commit passes `no-doc-refs.sh`, `luacheck`, `stylua --check` and `busted`, and re-runs the scenario that found it. When a check on the code could have caught the finding, the fix adds one to the repo's spec for that, such as RuneUI's `spec/rules_spec.lua`. Fixes have faults of their own: when a full review's fixes change what the plugin does, give their commits to one fresh subagent that has not seen the findings, fix what it confirms, and repeat until a pass finds nothing above MINOR. Fix commits stay local. Nothing is uploaded to mod.io or submitted for moderation; the person does that after reading the report.

## Step 9, report additions

The ledger is `.scratch/<branch>/review.md` with deep-review's `Reviewed:` line, so `file-pr` reads it the same way. In a report-only run, "Fixed" says so, and each open finding carries its suggested fix.

Every pull request is meant to be launched the day it merges. The summary calls the branch ready only when no BLOCKER or MAJOR is open, old settings load, and the repo's changelog says what changed since the last approved version. List each open `prl` check in "Not covered" as something a player can follow, and say the branch waits for them. They go in the pull request unticked.

Add a "Frame budget" section after "Fixed": one line per hot path handler with its rate and the fake client's steady numbers (writes, client reads, KB allocated) beside the last review's, then the shutdown result, then the fake client output. Add a "Moderation" section listing each user-visible feature the change adds or alters, with its class from `references/moderation.md`.
