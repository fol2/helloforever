# Owner decisions

Decisions that PRs must not reverse. Append-only. The orchestrator adds entries with `scripts/record_decision.sh` from the AI-SDLC skill; nobody edits or removes one. CI fails a PR that removes a line from this file.

- The orchestrator records a decision when the owner states one and quotes the owner's words. A paraphrase says so. The owner can add or correct entries at any time.
- If a task seems to need a reversal, stop and ask the owner. If the owner's new direction conflicts with an entry, ask once. Do not open a PR that contradicts an entry.
- A step may wait on a human only at the three AI-SDLC touchpoints (north star, owner decisions, expenditure), or when an entry here names that step as the owner's.
- **Expenditure** entries record approved spend: a new paid service, an API key for a paid service, a spend-cap rise, a one-off purchase or ad spend. Without an entry the agent proposes and waits; see `docs/autonomy-ledger.md`.
- The autonomy levels live in `docs/autonomy-ledger.md`, not here. An entry here can set a level by hand.

Entry format (newest first):

```markdown
## YYYY-MM-DD: <decision, one line>
- Decision: <what was decided>
- Why: <the owner's reason, quoted; or "Paraphrased: ...">
- Scope: <what it covers, and what it does not>
```

## Decisions

## 2027-01-01: The mini is no development machine: nothing builds, tests or checks there
- Decision: Every build, test, check and review of this repository runs on the Mac Studio. Only finished files go to the mini, in the day's one swap. What stays there: the trading game with its add-ons and its reader, the copy of the files in a swap and their comparison with `main`, and light reads.
- Why: Owner, 1 Jan 2027, relayed by the companion's lead session: "mini is no longer a dev machine. all dev goe to studio".
- Scope: It replaces every earlier entry that lets a build run on the mini, when it is idle or while the MacBook Pro is offline.

## 2027-01-01: Every test, every check and the signed build run on the Mac Studio
- Decision: No job of this repository runs on a GitHub machine. The Studio has two runners: `studio-helloforever` runs the code of pull requests and of `main` (`ci.yml`); `studio-helloforever-trusted` runs only what is on `main` or a `swap/` branch: the signed build and the AI-SDLC checks' scripts. Tests may run there beside the owner's own reader, at a lower priority: no trade runs on that Mac.
- Why: Owner, 31 Dec 2026, in this lane's chat: "all studio, no need github anymore. act now". On 1 Jan 2027 the owner said "all" to the four points of the review of #865. The way (two runners, real Lua 5.1, all test groups in one job) is the lane's.
- Scope: It replaces the sentence on the Linux jobs and the AI-SDLC checks in the entry "The Mac Studio runs this repository's Mac CI job". Both runners work as the owner's user: the second one keeps a pull request's run out of the signed build's folders by habit, not by force. The limits on who may open a pull request stay as they are. When the Studio is off, no check runs and nothing merges.

## 2026-12-31: The reader's signed build runs on the Mac Studio too
- Decision: `reader-artifact.yml` builds and signs the reader on the runner of the Mac Studio, not on a GitHub Mac. `tools/reader-artifact.sh` takes that build; it still checks GitHub's signed provenance: this repository, this workflow, that commit.
- Why: Owner, 31 Dec 2026, in this lane's chat: "all studio, no need github anymore. act now". GitHub's `xcode-27` machines took no job twice that day (16:26 and 19:45), and the swap of the evening waited on one.
- Scope: It replaces the last sentence of the next entry's scope. What is weaker: a program that runs as the owner's user on the Studio could change a build before it is signed. The limits on who may open a pull request stay as they are.

## 2026-12-31: The Mac Studio runs this repository's Mac CI job
- Decision: The CI job that needs macOS (`capture-tool` in `ci.yml`) runs on a runner of this repository on the owner's Mac Studio, not on a GitHub Mac. The repository stays public and where it is. The lane chose this way, not a move to the organisation as a private repository: on its plan GitHub signs no build of a private repository, and the reader's install needs that signature.
- Why: Owner, 31 Dec 2026, in this lane's chat: "why we use github's mac? we use local ci runner. we use this studio for ci.", then "it doesn't matter we public/private. it should be convenience ourselves". The way is the lane's own choice under those words.
- Scope: The Mac job of `ci.yml`. The runner works as the owner's user, so only collaborators may open a pull request (`pull_request_creation_policy` = `collaborators_only`), and every outside contributor's run needs an approval. The runner and its HOME are under `/Users/Shared`, not in his home folder, because the logs of a public repository are public; they still show the Mac's name. Before either setting is loosened, take the runner off. The Linux jobs and the AI-SDLC checks stay on GitHub's free machines. The reader's signed build stays on a GitHub machine: `tools/reader-artifact.sh` refuses one from a self-hosted runner.

## 2026-12-13: Every lane may do every task that helps the goal, without asking the owner
- Decision: While the owner is away from the desktop (from 13 Dec 2026, for about three weeks), every lane does each task that helps the goal without his approval and without questions to him. Work that needs his play is done another way (captured frames, the trading character's own trips, a walk leg) or parked with a record. Only the companion's lead session sends him messages (one daily report).
- Why: Owner, 13 Dec 2026, relayed by the companion's lead session: "I explicitly approve you and all other lanes for all the tasks that is helping our goal." and "I am not with the desktop anymore". The parts on play and messages are the lead session's paraphrase of the same instruction.
- Scope: All task types of `docs/autonomy-ledger.md`. Not covered: expenditure (level 0 stays), deleting the owner's data, a password, macOS or Claude permission dialogs, and the existing hard rules.

## 2026-12-11: Code review uses codex with gpt-6.3-astra at medium effort
- Decision: The independent review runs codex with the model gpt-6.3-astra and reasoning effort medium, for every repo: `codex exec -m gpt-6.3-astra -c model_reasoning_effort=medium -s read-only --skip-git-repo-check -o <out> "<prompt with 'Never run Python'>" </dev/null`. It needs codex-cli 0.177 or later (0.172.0 refused the model). It replaces the entry of 18 Nov 2026 (gpt-6.2-sol, xhigh).
- Why: Owner, 11 Dec 2026, relayed by the companion's app session: "codex reviewer permanently switch to astra 6.3 medium", "update codex", "then use 6.3", "remember to update ai-sdlc and code reviewer req for all".
- Scope: Every review of this repo from the merge of this entry on. The review script of this lane's ops skill uses the same command.

## 2026-12-11: The healer's open questions are answered from sources, not a live test
- Decision: The healer's open questions (`docs/specs/685.md`, A5 and B4) are answered from sources, with no live test first. The sources are the client's UI source, its API documentation and the web (the Warcraft Wiki, Blizzard's forums). The live boxes in `plan/01` sections 26 and 27 stay open. They are checked at the first real use. No work waits for them.
- Why: Owner, 11 Dec 2026: "you should do the work without real test. you gather the information from the internet."
- Scope: The healer's work in this repo: the party section, HelloCast and the secret values. An install still follows the install rules.

## 2026-12-08: Every ohmyrust lint at deny in all Rust
- Decision: Every Rust workspace in this repository takes the lint set of github agnogad/ohmyrust (`assets/lints.toml` and `assets/clippy.toml`, MIT), every lint at deny, at once. CI runs `cargo clippy --all-targets --locked -- -D warnings` on each workspace on every pull request.
- Why: Owner, 8 Dec 2026, 03:15: "Install this and apply to all rust scripts". Asked which way, the owner chose "every lint at deny, at once". Relayed by the app session.
- Scope: Every Rust workspace in this repo (`reader/`, `tools/diagnostics/record-tools`). Lua is out of scope.

## 2026-12-07: SOLID is part of the delivery loop
- Decision: New and changed code follows SOLID. The rules and their severity are in `docs/code-standards.md` (Design); the reviewer checks them in the compliance pass (`REVIEW.md`).
- Why: Owner, 7 Dec 2026: "I think we need to add SOLID into SDLC and Claude.md".
- Scope: Code that a PR adds or changes. It is no reason to rewrite code that a PR does not touch.

## 2026-12-06: While the MacBook Pro is paused, the mini may build and install at any time
- Decision: While the MacBook Pro is offline, builds and installs may run on the mini at any time, even while the owner uses it. Live runs, walks, trade slots and the open game still hold: no compiler beside them. When the MacBook Pro is back, the idle rule of 3 Dec returns.
- Why: Owner, 6 Dec 2026, about 23:00, to the app lane: "我用緊 Mini 嘅時候，你可以照樣喺 Mini 上面標同埋裝 App" (while I use the mini, you may still build and install the app on it). Relayed by the app lane; recorded on 7 Dec 2026, when a reader record needed it (#648).
- Scope: The mini, while the MacBook Pro is paused (since 6 Dec 2026). It narrows the 2 Dec "stop compiling on mini".

## 2026-12-05: The addons are the layer between the app and the game: live information, and the buttons for automation
- Decision: This lane owns the addons in the game. They do two things. The first is information. The normal data path goes over the strip, with no /reload and no new login. The strip carries three kinds of data: (1) the state that it sends all the time; (2) a feature's own data, for example the trade data; (3) later, live fight information (in the backlog). SavedVariables are a backup only: a backfill for reads that the strip missed, and a check. The second is help for automation. By compliance, every feature is a button for someone to press: a key press. The addon gives the button. This lane builds any addon feature that helps automation. The other lanes ask for these features. The lane builds what it knows how to build. When the game does not allow a request, the lane tells the other lane early, with the reason. The lane keeps making the reads faster and the information fuller. The largest aim is to read all the information that the game gives.
- Why: Owner, 5 Dec 2026: "SavedVariables 其實只係一個 backup"; "根據返 compliance，其實每一個 feature 都係要撳掣，所以你就要喺個 add-on 度 develop 個掣出嚟俾人撳"; "任何輔助 automate 嘅嘢都會喺你身上做"; "你嘅角色就係幫手做我哋 App 同 Game 之間嗰個 layer 嘅 communicator 同 smoother"; "如果可以完全讀到晒個 game 能夠提供嘅所有 information，我哋都可以透過你讀得到，呢個就係 enable 我哋做到更多嘢嘅最大模式". The English text of the Decision is paraphrased.
- Scope: All addon work in this repository: HelloForever, HelloLink and HelloTrade. It changes the entry of 1 Dec 2026 (HelloTrade is developed by the trading session) for the features that help automation: this lane builds them, and the trading session writes their specs and asks for them. It agrees with the entry of 3 Dec 2026 (the strip first) and with the north star's non-goal (every cast is a key press).

## 2026-12-04: A review's edge cases about the game are guesses too; check them before they gate
- Decision: an edge case about the game's behaviour that a reviewer (Codex) raises is a guess until it is checked, as the entry of 30 Nov 2026 says: with the owner, the client's documentation or a live probe. Do not trust it fully, and do not build for a case the game does not have.
- Why: Owner, 4 Dec 2026: "remember the codex point out edge cases are also by "guessing" don't trust it fully." Paraphrased: the owner's example was a reviewer's request to handle collisions between players, creatures and other characters, which the game does not have.
- Scope: Every review in this repository of a finding that depends on the game's behaviour. It adds to the entry of 30 Nov 2026 (validate guesses and review findings before they gate).

## 2026-12-04: The cause of a failed command reaches the app by the strip too; never wait for a /reload to read it
- Decision: diagnostic data (why a command failed, the client's error) is app data: it goes over the strip, as the entry of 3 Dec 2026 says. A plan that waits for a /reload to read a log from the saved data breaks that rule, also when another lane does that /reload for its own reasons.
- Why: Owner, 4 Dec 2026, on a plan to read why `bag` failed from HelloTrade's log after the trading session's next /reload: "i thought we should not use /reload ?" The fix was #542 (HelloTrade 0.4.18: a `not done` message with the step where the calls stopped, and the type of the last client error while the command ran, else 0; information only, because the error names no command; `docs/specs/414.md`, 15.14).
- Scope: HelloForever, HelloLink and HelloTrade diagnostics. The saved logs stay as a backfill.

## 2026-12-03: The mini may build when it is completely idle
- Decision: A build may run on the mini when no person uses it (no human input for a while) and no live walk, test or trade slot runs. It stops or pauses when human input returns.
- Why: Owner, 3 Dec 2026, about 16:05: "If mini is completely idle (no human inputs) then you can use mini too. Eg today I never use mini. So actually mini can be for the triage too. Right?" Relayed by the app lane; recorded on 7 Dec 2026 (#648).
- Scope: Builds on the mini. It narrows the 2 Dec "stop compiling on mini" to a mini in use.

## 2026-12-03: Addon data reaches the app by the strip and the reader first; saved data and a /reload only as a backfill
- Decision: Every data path from an addon to the companion's app goes over the strip and the reader first, large data in chunks. The saved data (SavedVariables) is only a backfill for what the strip missed. A /reload is never a step of the normal path.
- Why: Owner, 3 Dec 2026 at about 00:3x, relayed by the companion's session as a standing rule for every future addon-to-app data path: "remember this, maximum strip and reader, minimum the savedvariables and reload". Before it, the same night, for merchants: "of course i want instant. also instant update the database. strip can do such things". Recorded with #481, the merchant list over the strip.
- Scope: All new addon-to-app data paths (HelloForever, HelloLink, HelloTrade). Saved data that exists stays as a backfill; this entry does not remove any.

## 2026-12-01: HelloTrade's data goes in a dedicated trade area; today's HelloLink strip is not touched
- Decision: The trade data (the scan and the small live messages) go in a dedicated area of its own, as many lines as needed, drawn only in trader mode (it may cover the UI), read by the same reader from the same capture stream. Today's HelloLink strip is not changed for it. This states how the entries of 30 Nov below fit together: 'never touches the strip' means today's HelloLink strip, and the new strip line is this dedicated area.
- Why: Owner, 30 Nov 2026, relayed by the trading session on 1 Dec 2026 as the owner's direction for the strip: "a DEDICATED area, as many lines as needed, drawn only in trader mode (covering the UI is fine), read by the same reader from the same capture; today's strip is not touched" (the session's words for the owner's direction). Recorded for the handover.
- Scope: HelloTrade's trade area and the reader change it needs. Spec: docs/specs/414-strip.md (PR #417).

## 2026-12-01: HelloTrade's scan results reach the companion through a new strip line
- Decision: HelloTrade scans the auction house in the game and sends its results to the companion's app live through a new strip line of its own (its own format and compression, drawn only while trading), not through the saved files and a /reload. The requirements draft is on #417 (docs/specs/414-strip.md); the encoding waits for task S, agreed with this lane, because the reader must read the new line from its own capture stream.
- Why: Owner, 30 Nov 2026 at about 22:5x, relayed by the trading session: "strip can transfer data pretty intensive should be easy ... we use new strip, the format and compress can be adjust. i am quite confident strip can do that. you can ask helloforever." Recorded for the handover.
- Scope: HelloTrade and a future reader change. The existing strip's format does not change by this entry.

## 2026-12-01: HelloTrade gives information and one-key actions; it does not trade by itself
- Decision: HelloTrade shows information (listings under the vendor price) and offers one-key actions on a selected candidate. It decides nothing about money and never buys without a key press. The trader is the companion's app.
- Why: Owner, 30 Nov 2026, quoted by the trading session in #417: "hellotrade won't do autotrade, it's just an addon provide information and QoL. the main trader is with the jevcompanion rs app". Recorded for the handover.
- Scope: HelloTrade (#414, spec PR #417).

## 2026-12-01: HelloTrade is a dedicated addon in this repository, developed by the trading session
- Decision: A new addon folder HelloTrade/ lives in this repository beside HelloForever and HelloLink. The trading session (JevCompanion-Trader) develops and maintains it, under this repository's gate and review. For its scan it reads the auction house's replicate list; it never changes today's HelloLink strip or HelloForever's saved data; its trade actions run only on an explicit key press or command (the entry above on information and one-key actions).
- Why: Owner, 30 Nov 2026 at about 17:15, relayed by the trading session: "Few minutes vs few seconds if that's what the difference, then should do. So we do helloTrade, different from main helloforever, it's dedicated module. Still in the helloforever set, but you'll be for the developing." Recorded for the handover.
- Scope: HelloTrade. This lane stays code owner of the repository and reviews its PRs.

## 2026-12-01: Commits in this repository use the GitHub noreply address
- Decision: The repository-local git user.email is the owner's GitHub noreply address (set on 30 Nov 2026), so new commits carry no private address. Commits already pushed are not rewritten.
- Why: Owner, 30 Nov 2026, in this lane's chat, to the question whether to set it: "Yes, noreply".
- Scope: New commits from a checkout of this repository. A new checkout or machine sets it again to the same address.

## 2026-11-30: Validate guesses and review findings before they gate; specs before code for HelloTrade
- Decision: before a design leans on a guess, validate it (the owner, the client's documentation, a live probe). A review finding is a claim: check it against facts and the owner's intent before it gates; the round rules are flexible. HelloTrade: the spec first, a Codex review, then code.
- Why: Owner, 30 Nov 2026: "when facing random guess, the first thing first is to validate"; "codex is wrong. how can we buy unauthorised goods. that's non-sense. you need to validate before gate"; "the rules is flexible"; "go for spec, and ask codex review, before write code. that's easier."
- Scope: HelloTrade work (#414) and its reviews.

## 2026-11-30: Two failed review rounds on one PR mean a redesign, not more patches
- Decision: When one PR gets `REQUEST CHANGES` in two review rounds, the lead stops patching it. It writes a redesign note on the PR (the class the findings share, the root cause in the design, the redesign), then builds the redesign and has it reviewed as a new round 1. `REVIEW.md`, Rounds.
- Why: Owner, 30 Nov 2026, relayed by the companion's app session at about 00:30: "if we keep patched the same PR that means design issue, we need to re-design … do all agents obey it?" Recorded the same day.
- Scope: Every PR of this repository. It narrows the lead decision after round 2: that is open only when round 2's findings are P2 or P3.

## 2026-11-29: HelloForever and HelloLink share one 0.x version line
- Decision: HelloLink goes back to a 0.x version, because the project has no 1.0 release yet. HelloForever and HelloLink share one version line: HelloLink takes HelloForever's version (now 0.21.0). HelloLink, which changes faster, adds its own variation to that shared version. The lead set the form: a fourth number (0.21.0.1, 0.21.0.2, ...); the shared part moves only with a HelloForever release, and HelloLink's fourth number then starts again (0.22.0, then 0.22.0.1). Low priority: done at the next HelloLink release, not as a release of its own.
- Why: Paraphrased: from the owner's Cantonese, 29 Nov 2026: change the version back to 0.x, as we are not at an official 1.0 yet; it is low priority, do it next time. HelloForever and HelloLink should use the same version, 0.21. If HelloLink changes faster, give it a variation on HelloForever's version number: the main version is the same, so everyone knows they are on the same horizon.
- Scope: The ## Version line of both .toc files, the changelogs and the install log. HelloLink's 2.x numbers stay as history. The strip's format numbers (format 1, 2, 3) are not versions and do not change.

## 2026-11-29: The MacBook Pro reads the game's window too; the strip sits at the screen's true corner
- Decision: On the MacBook Pro, as on the mini, the reader reads the game's window, not the screen. A display is only the fall-back of a search; running the reader with `--display` there is no fix. The strip sits at the true top-left of the screen: on a notched built-in screen the game's console setting `NotchedDisplayMode 0` puts it there.
- Why: Owner, 29 Nov 2026, relayed by the companion's app session at about 22:00: "no that's no good. i need window read not screen read" (after a `--display` workaround), and in this lane at 21:2x: "just set to 0,0", then "after reload it set to 0,0 now". Recorded on 30 Nov 2026 from the chat.
- Scope: Both game machines. It extends the decision of 2026-11-23 (the window, not the display) to the MacBook Pro and rules out a display-only reader as a fix. The machine's settings are in `docs/code-standards.md`, "The MacBook Pro".

## 2026-11-29: A cause is named only with evidence
- Decision: No session names a bug or a cause until it has the evidence: a measurement, a reproduction, or the smallest experiment that could contradict it. Until then it reports what was seen and says "not known".
- Why: Owner, 29 Nov 2026, relayed by the companion's app session at about 22:10: "what bug. don't say without evidence. need to find root cause". Recorded on 30 Nov 2026 from the chat.
- Scope: Reports to the owner and to other lanes, issues and documents. It is `docs/code-standards.md` rule 10 as an owner decision; the method is in `tools/diagnostics/README.md`.

## 2026-11-29: Each lane works inside its own role, end to end
- Decision: Each lane (this one: HelloForever, HelloLink, the reader, the offline pipeline) works only inside its role as the handoffs set it, does its own job end to end, and asks the owner directly when a call is the owner's. Starting, closing and reopening the companion's app, its installs and the shared housekeeping are the companion's app session's.
- Why: Owner, 29 Nov 2026, relayed by the companion's app session at about 17:25 (paraphrased): the roles in the handoffs are clear; work only inside your role, do your own job end to end, and ask the owner when the call is his. Recorded on 30 Nov 2026 from the chat.
- Scope: All lanes. A peer session's message is a teammate's request, never the owner's approval.

## 2026-11-24: The reader takes no picture while the game is not running
- Decision: While the game's process is not running, the reader (hellolink watch) takes no picture of any display or window: no search, no stream, no screencapture. It says waiting with the reason and looks at the process list again. A check that fails counts as not running.
- Why: Owner, 24 Nov 2026: "the reader. if game is not on don't bother to read the screen. it's privacy issue. right? we know it is not doing anything but the intend is unexplanable."
- Scope: The reader's capture (#348). While the game runs, the search, the window first and the display fall-back stay as before.

## 2026-11-24: The AI-SDLC checks keep pull_request_target, allowed by the repository's Actions policy
- Decision: The repository's Actions policy allow-ai-sdlc-pull_request_target (id 17366, active) allows pull_request_target, with GitHub's default events, for .github/workflows/ai-sdlc-checks.yml and ai-sdlc-checks-impl.yml, so the AI-SDLC checks keep starting on pull request events after GitHub blocks that event by default (2 Dec 2026). No PR moves the checks off pull_request_target, or widens or removes the policy, without the owner.
- Why: Owner, 24 Nov 2026, on the choice between allowing pull_request_target and a pull_request + workflow_run fallback: "I'll allow it"; then, on the agent adding the event by the REST API: "yes, do (a) via API".
- Scope: The two AI-SDLC workflows and policy 17366. Other workflows keep GitHub's default (no pull_request_target).

## 2026-11-23: The reader captures the game's window, not the display
- Decision: The strip's capture (tools/strip_capture.swift, run by the Rust reader) takes the game's own window through ScreenCaptureKit, not a rectangle of a display, so that another window over the game does not hide the row. A game in full screen is a window too. This replaces the line "Window capture or an invisible strip (the owner plays full screen; the strip must show)" of docs/specs/232.md, section 8 (Not in format 3). By the spec's rule 1 a probe comes first: the window read while another app is in front, on another Space and minimised.
- Why: Owner, 23 Nov 2026: "are we not agreed to get window not screen?", "so - is "full screen" != window?", and, on the lead's proposal to capture the window, "yes. think smartly next time".
- Scope: The reader's capture and the capture tool. The strip itself (format 3) does not change; the display capture stays for the search when no window of the game is found.

## 2026-11-23: Play records are kept as data
- Decision: The reader's play records (`watch --record`) keep being written and are kept, as training and analysis data. They are the owner's data: no session deletes them; deleting the owner's data is the owner's call.
- Why: Owner, 23 Nov 2026: "Keep recording, as training data/analysis data/etc." Recorded on 30 Nov 2026 from the chat.
- Scope: The records under `~/Library/Application Support/HelloLink/records/` on each game machine. They show the character and other players: never in this repository.

## 2026-11-23: The agent may start the game itself and paste chat lines
- Decision: The agent may start the game itself: bring Battle.net to the front (it may be a Stage Manager thumbnail) and make one headed click on Play. It may use the clipboard to paste a chat line into the game, and puts the clipboard's text back after.
- Why: Owner, 21 Nov 2026: "you can open game by yourself"; 23 Nov 2026: "It's stage manager you can bring it to front" and "i prefer you copy and paste. i allow you to use the paste cache". Recorded on 30 Nov 2026 from the chat.
- Scope: Within the decision of 2026-11-14 (the level 1 bank character only, its limits) and of 2026-11-16 (background only). Never a password. Ask the trading session first while it runs its cycles.

## 2026-11-23: The agent may install any tool it needs on the MacBook Pro
- Decision: The agent may install any tool it needs on the MacBook Pro (for example `luacheck` through Homebrew, a side Rust toolchain).
- Why: Owner, 23 Nov 2026: "I also approve you install any tool you need on MBP". Recorded on 30 Nov 2026 from the chat.
- Scope: Tools, not paid services (those are expenditure). The machine's default toolchain stays as it is: side toolchains are used by name.

## 2026-11-22: HelloLink draws strip format 3 only; formats 1 and 2 are legacy
- Decision: From HelloLink 2.0.0 the addon draws strip format 3 only: the code of formats 1 and 2 leaves the addon, with the command `/hlink strip format`, and the tests test format 3 only, against fixed bars (the last measures of format 2) in place of a format 2 run beside it. A saved format 1 or 2 loads as format 3. This replaces the line "Formats 2 and 1 stay one command away" of the entry of 2026-11-21, "Strip format 3 is the default".
- Why: Owner, 22 Nov 2026: "why we still testing format 2. we should straight away use format 3 and test format 3", then "go ahead, drop format 1 and 2" and "they are legacy".
- Scope: HelloLink's addon and its tests. The Rust reader keeps reading formats 1 and 2 (the records of November are format 2, and a replay needs them); its format 1 and 2 code gets no new work.

## 2026-11-22: The strip's colour palette is computed, not drawn
- Decision: In strip format 3 the colours of a square follow from a formula. The row no longer draws every colour of the palette; it carries only what a reader needs to calibrate the formula against what the capture did to the colours (a short ramp of each channel's levels, from a floor that is not black). This holds at 6 bits and at 9 bits a square. The design is in `docs/specs/232.md`, part C, "The computed palette".
- Why: Owner, 22 Nov 2026: "we said the colour palette we use calculation/algorithm instead of direct layout", and, on the lead's proposal to settle it, "定案，寫入 spec" (settled; write it into the spec).
- Scope: The palette of strip format 3 and what its row carries. It does not change formats 1 and 2, the 3-bit row, the fall-back of 2026-11-13, or the reader's ability to read a drawn palette. The spec's rule "probe first" stays: the addon sends the drawn palette until the computed one passes its measures; if a measure fails, the lead returns to the owner and does not reverse this entry by a PR.

## 2026-11-22: Housekeeping is part of every task
- Decision: Housekeeping is part of the work, not a separate task: after each merge and at each session's start and end, delete merged branches and worktrees, build output that grows (`reader/target/debug`, the MacBook Pro's `/tmp` clones), old scratch folders, and check the free disk space. In `dist/`, keep the newest three backups. Merge your own PRs as soon as they pass.
- Why: Owner, 22 Nov 2026: "when you do rust builds, remember to do housekeeping, it is too big if accumulate the storage will collapse" and "remember housekeeping is a good habit"; 24 Nov 2026: "Yes, keep the last 3"; 29 Nov 2026: "Remember to do housekeeping and merge when necessary. Don't make your repo messy. You are owner of the codebase". Recorded on 30 Nov 2026 from the chat.
- Scope: Both Macs. Deleting the owner's data (records, saved data, logs) is not housekeeping: it stays the owner's call, and files go to the Trash.

## 2026-11-21: Strip format 3 is the default
- Decision: HelloLink 1.1.0 makes strip format 3 (`docs/specs/232.md`) the strip's default, before the hour of play that the spec's step 5 asks for; the lead tests it on the banker instead. Formats 2 and 1 stay one command away (`/hlink strip format 2`, `format 1`), and the reader reads all three.
- Why: Owner, 21 Nov 2026, when asked to play an hour in format 3: "No need I'm not playing, just set as default and do testing if needed".
- Scope: HelloLink's default and the install into the local game. It changes the spec's order (the hour of play came before the default); the hour, the recovery times and the costs in play stay open in `plan/05`, section 28. It does not change the reader's support for formats 1 and 2.

## 2026-11-21: Build strip format 3, with four aims in this order
- Decision: Strip format 3 (`docs/specs/232.md`) is built. Its aims, in order: (1) the least work in the game, so that the strip does not make the game slower; (2) a good recovery when frames are lost, as when the game stops for a moment; (3) more bandwidth; (4) more data. The strip may grow to up to 4 rows of 1-pixel squares (the spec's decision 1) when that gives the bandwidth.
- Why: Owner, 21 Nov 2026: "Sure let's do format 3. For the game loss frame. Probably the game itself frozen. Due to computer not good. I always got “stuck” in game. So format 3 need 2 things to support, 1 is least compute possible don't drag down the game performance further, and if loss frame, still able to have good recovery. Plus more bandwidth and more comprehensive info, that could be a great one".
- Scope: The format 3 design and its build. The lanes are taken as approved from "Sure let's do format 3" and "more bandwidth"; the owner named no height, so the spec's limit of 4 pixels holds. Formats 1 and 2 stay readable; format 2 stays the default until format 3 passes its play check.

## 2026-11-21: Release strip format 2 as the default
- Decision: Strip format 2 (`docs/specs/213.md`) is released as the strip's default format in HelloLink 1.0.0, before the hour of play that the spec's acceptance asked for. Format 1 stays one command away (`/hlink strip format 1`) and stays readable by the reader.
- Why: Owner, 21 Nov 2026: "complete everything, collaborate with JevCompanion, release format 2."
- Scope: HelloLink's default and the install into the local game. The spec's open measurements (an hour of play, the frames no capture saw, raid health) go on after the release; it does not change the reader's support for format 1.

## 2026-11-21: The design is the lead's
- Decision: The lead session is the owner and long-term maintainer of this codebase. Design choices are its own: it decides them, records them as lead decisions (in the PR, a spec or here as a paraphrase), and does not ask the owner design questions.
- Why: Owner, 21 Nov 2026: "you are the owner and long-term maintainer of this codebase. Its design are up to you." Recorded on 30 Nov 2026 from the chat.
- Scope: Design and code. The owner's touchpoints stay: the north star, the decisions here, expenditure, deleting the owner's data, and when the game plays or closes.

## 2026-11-19: Tests and CI stay slim: each under a minute, with no check dropped
- Decision: Each CI job and the local suite stay fast, under a minute where they can, so that they are never the bottleneck. No check is dropped to get there: make it cheaper instead. A PR that changes the tests or CI states the job times.
- Why: Owner, 19 Nov 2026: "remember the tests and CI should be slim without compromise, better be under 1 minute. I don't want it to be bottleneck." Recorded on 30 Nov 2026 from the chat.
- Scope: `tests/run_all.sh` and `.github/workflows/`.

## 2026-11-19: Builds and the suite run on the MacBook Pro, not on the game machine
- Decision: Builds and the full suite run on the MacBook Pro over ssh (one clone, one shared target, the clone deleted after: the procedure in `tools/diagnostics/README.md`), not on the mini that runs the game. Since 29 Nov 2026 the MacBook Pro runs a game and a reader too: then no heavy build or suite runs there either, and CI on the pushed commit stands for the local suite (`docs/code-standards.md`, rule 9).
- Why: Owner, 19 Nov 2026: "please use macbook pro to build/test". The 29 Nov 2026 limit: the window stream there gave no frame during heavy builds (#395). Recorded on 30 Nov 2026 from the chat.
- Scope: The lead's builds and tests. The companion's builds on the MacBook Pro are the owner's allowance to that lane, at background priority.

## 2026-11-19: Everything in Rust; never Python
- Decision: The reader and every tool are Rust (Lua for the addons; Swift only for the capture tool; shell and Perl for small scripts). Nothing runs Python, not even a version check, in a session, a script or a review.
- Why: Owner, 19 Nov 2026: "Can we not use python. I hate python. Can we use either rust or go", then "Everything in Rust"; 20 Nov 2026: "remember we wont go back to python. we are in fully rust". Recorded on 30 Nov 2026 from the chat (it was in `LESSONS.md` only).
- Scope: This repository and every session working on it, the reviewer included.

## 2026-11-18: Code review uses codex with gpt-6.2-sol at extra-high effort
- Decision: The independent review runs codex with the model gpt-6.2-sol and reasoning effort xhigh: `codex exec -m gpt-6.2-sol -c model_reasoning_effort=xhigh -s read-only --skip-git-repo-check -o <out> "<prompt with 'Never run Python'>" </dev/null`.
- Why: Owner, 18 Nov 2026: "Code review use sol 6.2 xhigh". Recorded on 30 Nov 2026 from the chat.
- Scope: Every PR's review (`REVIEW.md`). A fall-back reviewer is used only when codex cannot run.

## 2026-11-16: The agent drives the game in the background only
- Decision: The agent never uses full-screen computer control for game checks. It acts only on the game's own window in the background (`agent-desktop press --app Wow` and screenshots of the window), so the owner keeps the screen. A step that needs full-screen control is asked of the owner.
- Why: Owner, 16 Nov 2026 (Cantonese, paraphrased): this computer-use mode does not suit me; you should only work in the background; do not use full screen, as I am doing other things. Recorded on 30 Nov 2026 from the chat (it was in `plan/README.md` only).
- Scope: The game client on both machines. It narrows the owner's approval of full screen of 15 Nov 2026.

## 2026-11-15: No branch protection; the loop keeps the merge gate
- Decision: The repository does not set branch protection. The loop holds the merge gate itself: the review on the head (`.ai-sdlc/review_on_head.sh`) and green checks, then `gh pr merge --match-head-commit`.
- Why: Owner, 15 Nov 2026, on the roadmap's line for branch protection: "we don't need branch protection."
- Scope: This repository's GitHub settings. The checks still run on every pull request; nothing else changes.

## 2026-11-15: REVIEW.md is loosened
- Decision: The review rules in REVIEW.md are loosened, following the entry of 2026-11-15 'Reviews must not over-gate'.
- Why: Owner, 15 Nov 2026, asked whether REVIEW.md should be changed so that its blocking rule fits that entry: "放寬 REVIEW.md"
- Scope: REVIEW.md. How it is loosened (only P0 and P1 block, P2 is weighed by the lead, at most two rounds) is the lead's choice in the pull request that changes it; the owner named no detail. It does not lift the checks, the separation of duties or the expenditure rule.

## 2026-11-15: Reviews must not over-gate; the lead uses its own judgment
- Decision: A review must not over-gate a pull request. The lead knows that the reviewer tends to over-gate, weighs each finding, and decides by its own judgment when that is necessary.
- Why: Owner, 15 Nov 2026, while the fourth review round of the assistant's spec (#118) ran: "Just saying do not overgate. Codex always overgating you need to be aware, your own judge if necessary"
- Scope: Reviews of pull requests in this repository. The owner set no number of rounds and named no kind of finding, and REVIEW.md is not changed by this entry: how its severities and this judgment fit together is for a change to REVIEW.md. It does not lift the checks, the append-only rule of this file or the expenditure rule.

## 2026-11-15: The assistant has a GUI for every setting; commands are not the only way
- Decision: The assistant has a graphical interface, and each of its settings can be changed there. A slash command is never the only way to a setting.
- Why: Owner, 15 Nov 2026, on the first draft of the assistant's spec: "The gui is needed not sure if it is by the plan? The configs are not only accessible by cmd"
- Scope: The assistant's settings (docs/specs/115.md, decision 15 and section 4). That its actions have a control too is the lead's addition in that spec. The owner said it of the assistant; the other settings of HelloForever and HelloLink are a line of docs/roadmap.md by the lead's reading, not by this entry.

## 2026-11-15: The player chooses the language of the assistant's cards
- Decision: The texts of the assistant's cards come in a language the player chooses. English is the default. Cantonese is an option. Other major languages can be added as further options.
- Why: Owner, 15 Nov 2026, asked which language the cards are in: "Can choose between languages, default English, an option to support Cantonese. (Other options support other major languages)"
- Scope: The texts of the assistant's cards, the addon's and the companion's, and an AI answer (docs/specs/115.md, decision 14). Not the words of the slash commands or their help.

## 2026-11-15: The assistant covers fights, gear, gold, supplies and quests, in that order
- Decision: The parts of play the assistant covers are built in this order: fights, gear, gold, supplies, quests. A part ranks by the gap it fills: what other addons cannot do.
- Why: Owner, 15 Nov 2026, asked which parts of play come first: "1. Fight, 2. Gear, 3. Gold, 4. Supplies, 5. Quest; I rank this by gap that other addons cannot do"
- Scope: The order in which the assistant's cards are built (docs/specs/115.md, decision 13 and section 5). Not the order of the build steps: the north star puts the bar before AI, and docs/specs/115.md, section 11, orders the rest.

## 2026-11-15: The reader streams only
- Decision: While it has a capture program, the reference reader never falls back to screencapture: a capture stream that fails is tried again after a growing pause (2 to 30 s), and the reader says waiting meanwhile. screencapture stays only for a machine where the capture program cannot be built.
- Why: Owner, 15 Nov 2026: "i always wanted streaming not capturing. please find the most elegant solution." Under load (load about 11) the first frame took 4.5 to 10 s; the 3 s limit sent the reader to whole-display screenshots, which added load and lost the row again and again.
- Scope: tools/hellolink_strip.py, follow(); docs/STRIP.md section 1

## 2026-11-15: Heavy work waits until the owner stops playing
- Decision: Heavy CPU work (builds, the full suite, long computations) waits until the owner has finished playing; while the owner plays, the agent may observe and do light work. When it observes play, it measures the CPU too.
- Why: Owner, 15 Nov 2026: "you can do the heavy load when i finish play game. i'm in the game so you can continue observe. this time meaasure cpu too so you know the full picture." Recorded on 30 Nov 2026 from the chat.
- Scope: Both game machines. The owner says when play starts and ends.

## 2026-11-14: The agent may operate the game client for development, on a level 1 bank character
- Decision: The agent may operate the game client itself (keys and mouse) for development and verification, on the owner's level 1 bank character, started through the launcher without a password. Default limits: no combat (a human does combat); no trade, mail, auction, sale or deletion of items; no talk to other players; the client is not taken while the owner plays. Anything past these limits needs the owner's extra approval each time. The repository still holds no code that presses a key, casts or moves: the agent operates the game, the product does not.
- Why: Owner, 14 Nov 2026: "We are doing development, so I think that's alright ... it's part of the automate development. Use the lv1 banker to do all the way. Let's for now set the boundary, that for combat, still need human operate." and "Let's not set as hard rules, but a rule for override. If anything beyond those, need extra approval." The wait for the owner to type a reload or a dump was the slow part of the loop.
- Scope: How game checks are done; no change to the addon or the reader

## 2026-11-13: The strip's acceptance (#29) is closed; four game checks go on as a checkpoint (#60)
- Decision: Issue #29 is closed with four game checks not done: the fall-back a reader asks for, six bits for an hour and on another display, the row at a scale other than 1, and another player's item in a group. They are listed in plan/05 (section 5) and in #60, and are noted when a play session happens to show them. Nobody has to play a session for them. Work that waited for #29 (#45, the next step of priority 3) may start.
- Why: "i think i don't want to do all 4. can i declare that complete? i rather make it on going checkpoint than the work we doing now."
- Scope: The live-state strip's acceptance in this repository. It does not tick any check: a check is ticked only with what was seen. A check that fails becomes a bug.

## 2026-11-13: The secret values go out as squares the client colours, not as bars
- Decision: On the live-state strip the player's health and power, the target's health and the pet's health are squares that the client colours itself from a step colour curve (three squares a value), in place of the status bars of the entry of 2026-11-12. Threat, which is not secret, is a number. The rule of that entry stays: the value goes from the client straight to the display, and the addon never tests, compares or computes on it.
- Why: "i can say the hp bar etc are too wasted space. can't theye be use colour bar too? to compress the space." and, on the lead's plan to probe colour curves and replace the bars: "sure, let's do that." Both ways were then measured in the game and agreed to within 1 per cent.
- Scope: The live-state strip (docs/specs/29.md). It replaces the bars of the entry of 2026-11-12 'The strip shows live health and power, as bars'; it does not change that the values are shown live.

## 2026-11-13: The strip uses six bits a square by default and falls back to three on errors
- Decision: The live-state strip starts at four colour levels a channel (six bits a square). When a reader finds it unstable (frames failing the check, or palette colours too close) it asks the addon, through the slots, to fall back to two levels (three bits) for the session.
- Why: "let's try default 6bit. it should be fine. if unstable and received certain error, then fallback to lower bit. i think this is the better work" The lead had proposed three bits as the default and six as a setting, because six bits were measured once, on one display.
- Scope: The live-state strip's default depth (docs/specs/29.md). The player can still set the depth by hand.

## 2026-11-12: A changed Lua file of HelloForever is hot-loaded too; the TOC waits for a restart
- Decision: A HelloForever release whose code changes are in existing .lua files is copied in while the game runs and loaded by /reload, like any other addon here. The .toc (with the new version number) is replaced when the game is next closed; until then the addon reports the old version and the new source revision.
- Why: "aren't we say we do hot load?" The lead had held HelloForever releases back because they change the .toc version.
- Scope: HelloForever in the local game. It corrects the sentence in the entry of 2026-11-12 on hot loading that said HelloForever releases still wait.

## 2026-11-12: The strip is one row of 2 or 3 pixels at the very top-left
- Decision: The live-state strip is a single row, 2 pixels high by default (3 can be set), starting at (0, 0) of the game's UI.
- Why: "the colour bar i suggest 1 line only and can do 3/2 px start from 0,0 so it won't interrupt normal plays"
- Scope: The live-state strip's default geometry. The player can still move it or switch it off.

## 2026-11-12: The strip shows live health and power, as bars
- Decision: Values the client keeps secret from addons (the player's health and power, the target's health, the pet's health) are shown on the live-state strip as status bars, which the client lets an addon feed with such values; a reader measures them. The addon passes the value straight from the API to the bar and never tests, compares or computes on it.
- Why: "that's a part of our box features, i prefer real live, as you are not the only user. i'll expand to other use cases. so please do that." The lead had proposed to leave them unknown in the first version.
- Scope: The live-state strip (docs/specs/29.md). It does not lift the rule that nothing here presses a key or casts.

## 2026-11-12: HelloForever stays an adviser; the live-state strip is a shared, public channel
- Decision: The rule that no addon here automates a key press or a cast stays. This repository provides a general live-state strip (the coloured squares) with a public format, which the assistant needs itself. Another, private project of the owner may read the same strip from its own repository, under its own rules, like any client of a public interface; what it does with the data is not part of this repository. No code that presses a key or casts for the player is added here.
- Why: "I agree", answering the lead's question whether to keep the no-automation rule and share the channel only. Paraphrased: the owner had proposed to move the addons of that private project here as an integration, and to put more information into the coloured squares by compression or other means. Later: "what you will do is leave a note ... just like API working. what they doing not involve your side".
- Scope: This repository and what it ships. Not the other project, which is not changed from here without the owner asking.

## 2026-11-12: A changed Lua file may be copied in while the game runs, then /reload
- Decision: When a release changes only existing .lua files of an addon, the agent may copy them into the running game and ask the owner to /reload. A changed .toc, a new file or a new addon still waits until the game is closed. HelloForever releases change the .toc version, so they still wait.
- Why: "can we support hot load? can i just type reload?" Seen to work on 12 Nov 2026 with HelloLink.lua.
- Scope: Addons of this repository in the local game. It narrows the entry of 2026-11-12 on installing (the folder is never replaced while the game runs): a file copy of unchanged file names is allowed; replacing the folder is not.

## 2026-11-12: The agent installs a build when the game is closed, without asking
- Decision: Before installing, the agent checks whether the game is running. If it is, the agent waits until it has closed. It does not ask the owner to close it or to confirm.
- Why: "You can always check if game is running or not. Then you can adjust time and gap to install"
- Scope: Installing HelloForever into the local game. The addon folder is never replaced while the game runs.

## 2026-11-12: The agent acts as code owner and may start work itself
- Decision: The agent may start work in this repository without an owner message (fixes, features, reports, releases), merge it after an independent APPROVE on the head, and install a build into the game.
- Why: "You can do whatever you want. You are code owner"
- Scope: This repository and the local game install. Not expenditure. The loop's gates stay: independent review on the head, checks, and a report of what was done.

## 2026-11-12: Agents merge without asking the owner
- Decision: An agent merges a pull request itself once the independent review approves the head and the checks are green. It does not ask the owner first.
- Why: "don't ask me about merge. please apply ai-sdlc"
- Scope: Merges in this repo. Not expenditure, not releases to the game, and not actions outside the repo.
## 2026-11-12: Copilot's "no quota" notes on PRs are ignored
- Decision: The notes GitHub Copilot posts on PRs about having no quota are false positives: ignore them; they are no review and no finding.
- Why: Owner, 12 Nov 2026: "ignore those false positive". Recorded on 30 Nov 2026 from the chat.
- Scope: PR comments from Copilot only.

## 2026-11-12: The owner is willing to provide an AI API for the assistant
- Decision: The owner is willing to provide an API (an AI service) for the assistant, if the other way (a QR code link) cannot connect. This is intent, not an approved spend: a paid API still needs its own Expenditure entry here.
- Why: Owner, 12 Nov 2026 (Cantonese, paraphrased): no problem, I can provide an API for this; if the QR code cannot connect, I do not mind really using an API. Recorded on 30 Nov 2026 from the chat.
- Scope: The assistant (`docs/roadmap.md`). No key or spend is approved by this entry.
