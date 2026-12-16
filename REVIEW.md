# REVIEW.md

What the independent reviewer checks on every PR. The reviewer reads this file first, then uses the AI-SDLC review prompt (`references/review-prompt.md`). Changed by PR.

## Reviewer

- Primary: codex (OpenAI), model gpt-6.3-astra at reasoning effort medium (owner decision, 11 Dec 2026): `codex exec -m gpt-6.3-astra -c model_reasoning_effort=medium -s read-only --skip-git-repo-check -o <out> "<prompt with 'Never run Python'>" </dev/null`; read-only: no file edits, no state-changing git commands, no network writes.
- Fall-backs when the primary gives no verdict, for any cause, in order: grok, cursor. Examples of a cause: the primary's quota is spent; its sign-in is revoked. Grok runs read-only, as the primary does: `grok -p "<prompt with 'Never run Python'>" --cwd <checkout> -m grok-4.7 --reasoning-effort medium --permission-mode plan --sandbox read-only --no-memory --disable-web-search </dev/null`. Plan mode removes the edit tools and the sandbox keeps the checkout read-only. An answer with no `VERDICT:` line is no verdict, from the primary or from a fall-back. The review script runs grok when the primary gives no verdict, and stops with an error when grok gives none too; cursor and the last resort below are then run by hand.
- The posted verdict ends with a line `Reviewer: ...`. The line names the reviewer. For a fall-back, the line also says why the primary gave no verdict.
- Last resort: a Claude subagent in a fresh context. The PR says so, and the task type cannot merge above level 2 on that review.

Findings P0–P3, each with `file:line`, posted on the PR as a comment with `VERDICT:` and `Reviewed head: <sha>` lines. Re-reviews cover only the fix diff.

## Passes

Run all three, in order, against the PR's diff:

1. **Bugs and logic:** correctness on real inputs (empty and missing values, boundaries, time zones, encodings, concurrency, retries), failure behaviour when a dependency is down or wrong, silent failures, and whether the regression test really fails on the old code.
2. **Security:** secrets, injection, authorisation, untrusted input, new dependencies.
3. **Compliance:** the diff against the issue, the spec and plan when present, `docs/code-standards.md`, `docs/owner-decisions.md` and `docs/north-star.md`. A diff that departs from the plan without an update to the plan fails this pass. A diff that spends money without an `Expenditure:` decision fails this pass. A diff that removes an id from `tests/features.lock` fails this pass unless the PR body quotes the owner's word for that removal (a proved capability stays proved, `docs/FEATURES.md`). A diff that adds a verb, strip section, reader route or reader command adds its row (`tests/features_gate.lua` fails otherwise). New and changed code is checked against the Design rules (SOLID) of `docs/code-standards.md`, at the severity given there.

## Severity

- **Blocks**: P0 data loss, security hole, outage or irreversible damage; P1 wrong behaviour on a real path, or an acceptance criterion fails. The verdict is `REQUEST CHANGES` only when a P0 or a P1 stands.
- **Weighed** (does not block by itself): P2 edge-case bug, weak or missing test, undisclosed unrun check, missing docs. The lead fixes it, or accepts it in the PR body under "ACCEPTED limits" with the reason and, where it matters, a follow-up issue. Report at most **10** per review, the most serious first.
- **Nit** (never blocks): P3. Report at most **5** per review; drop the rest.

## Rounds

No over-gating (`docs/owner-decisions.md`, 2026-11-15: "do not overgate ... your own judge if necessary").

- At most **two** rounds a design: the review, and one re-review of the fix diff (a redesign after two `REQUEST CHANGES`, below, starts again at round 1). A re-review checks that the P0 and P1 findings are fixed and looks for a P0 or P1 in the fix diff. It opens no new P2 or P3 on text the first round already read.
- After the second round the lead decides. It merges when no P0 or P1 stands, by its own judgment of what is left, and says so in the PR body: which findings it fixed, which it accepted, and why.
- **Two rounds of `REQUEST CHANGES` on one PR are a design issue, not two bugs** (owner, 30 Nov 2026). Before any more change to that PR the lead stops patching and posts a redesign note on the PR: the class the findings share, the root cause in the design that let them in, and the redesign. The redesign is then built and reviewed as a new round 1 (in the same PR or a new one); a finding of the old design is not fixed on its own. A lead decision to merge after round 2 is open only when round 2's findings are P2 or P3.
- A commit after an APPROVE that only fixes that review's P2 or P3 findings, or changes wording, needs no new round. The PR body names it.
- A rebase onto a newer main that touches none of the PR's files needs no full review, when the latest independent verdict on the reviewed head is `APPROVE` (a head with `REQUEST CHANGES` keeps it). It is such a rebase when `git diff --raw --no-abbrev --no-renames <base> <head>` gives the same lines for the reviewed head and for the new head, each against its own merge base with main: the same paths, modes and blobs before and after, so main changed none of those files. The reviewer then checks only that equality and posts its `APPROVE` for the new head, so the merge gate passes as for any head; CI must pass on the new head. Any other rebase gets a review of the new head. (Owner, 2026-11-23; `git patch-id` is not enough: it ignores whitespace and line numbers, review of this rule.)
- A spec, a plan or another document gets one round unless a P0 or P1 was found.
- The lead may not use this to pass a P0 or a P1, a security fix it wrote itself, or an expenditure.

## Exclusions

Do not review:

- generated files: `dist/`;
- skill-owned copies: `.ai-sdlc/`, `.github/workflows/ai-sdlc-checks-impl.yml`, `.claude/hooks/` (check only that they match the skill);
- anything CI already enforces: luacheck on `HelloForever/` and `tests/`; the version agreement checked by `hellolink package --check`.

## Doc-only fast lane

A diff takes the doc-only fast lane when it changes nothing that runs, is copied, or is read as an instruction. In: `README.md`, `LESSONS.md`, `docs/solutions/`, `docs/metrics.md`, and prose under `docs/` that no agent or tool acts on. Out, always the full lane: `AGENTS.md`, `CLAUDE.md`, `REVIEW.md`, `docs/code-standards.md`, `docs/owner-decisions.md`, `docs/autonomy-ledger.md`, `docs/north-star.md`, `docs/plans/TEMPLATE.md`, skills, modules, prompts, agent definitions, hooks, workflows, scripts, templates of any kind, configuration, code and tests. The lane gets the compliance pass and the writing check (`modules/writing.md`). No regression test is required.

## Human review required

None. The owner's decision of 2026-11-12 (`docs/owner-decisions.md`) is that agents merge without asking. `docs/owner-decisions.md` stays append-only; the `owner-decisions` check holds that.

## Separation of duties

- The agent that wrote the change never reviews or approves it.
- A security fix is never approved by the agent that wrote it.

## Feedback

A kind of finding seen on two PRs becomes a `LESSONS.md` entry. A promoted lesson that a machine can check becomes a hook, lint or CI check, not another review pass.
