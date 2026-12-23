# AGENTS.md

AI-SDLC: v3 (2026-11-12)

Routing table only. Each row names the document that governs an area. Rules live in those documents, never here. Read `LESSONS.md` and `docs/autonomy-ledger.md` before every task; read the rest when a row sends you there.

| Area | Governing doc |
|---|---|
| Delivery loop: intent, plan, PR, review, merge, deploy, report | AI-SDLC skill, `SKILL.md` |
| How far each task type runs without the owner | `docs/autonomy-ledger.md` |
| Why this repo exists and how it earns | `docs/north-star.md` |
| What is built next, in order | `docs/roadmap.md` |
| Decisions PRs must not reverse; approved expenditure | `docs/owner-decisions.md` |
| Commands: test, lint, deploy, rollback, health | `docs/code-standards.md` (Commands) |
| Repo-specific hard rules and acceptance criteria | `docs/code-standards.md` |
| Design rules (SOLID) | `docs/code-standards.md` (Design) |
| Lessons from recent mistakes | `LESSONS.md`; older ones in `docs/solutions/` |
| Handoff to a new lead session: state now, open items, next steps | `docs/handoff.md` |
| What the reviewer checks; reviewer and fall-backs | `REVIEW.md` |
| Intent (issue) fields | `.github/ISSUE_TEMPLATE/intent.md` |
| PR body | `.github/pull_request_template.md` |
| Plans and specs | `docs/plans/`, `docs/specs/` |
| Hooks and checks | `.claude/settings.json`, `.github/workflows/ai-sdlc-checks.yml` |
| Nightly audit, agent-setup evals, weekly metrics | not set up (`docs/code-standards.md`, Enforcement in this repo) |
| HelloForever saved-data format (what the offline pipeline reads) | `docs/SCHEMA.md` |
| HelloForever version history | `CHANGELOG.md`, `HelloForever/HISTORY.md` |
| HelloTrade, the trading app's in-game addon: commands, results, the trade strip | `docs/specs/414.md`, `docs/specs/414-strip.md`, `plan/06-hellotrade.md` |
| HelloTrade's contract for a reader: each outcome, its why, the waits and limits (machine-readable) | `docs/specs/414-contract.md` |
| HelloAim (proposal only, no code) | `HelloAim/PLAN.md` |
| The party section (strip id 13) and HelloCast, keys that cast one spell on one unit, for a healer; its manifest (strip object 31) | `docs/specs/685.md` |
| The assistant and HelloLink | `docs/north-star.md`, `docs/specs/115.md`, `plan/05-assistant-link.md` |
| Values the client keeps secret from add-ons, and how each reaches the screen | `docs/SECRETS.md` |
| The live-state strip: what a reader needs (format, vectors) | `docs/STRIP.md`; the reasons in `docs/specs/29.md` |
| HelloLink's saved data for a reader (the character's looks, its learnt recipes) | `docs/STRIP.md`, section 11 |
| The reader's record of each pull (`--pulls`) | `docs/PULLS.md` |
| The reader's record of the hostile nameplates (`--plates`) | `docs/PLATES.md` |
| The reader's record of each fight record of the strip (`--fights`), and its `fight` event | `docs/FIGHTS.md` |
| Work that needs the game client | `plan/` |
| The local game install and what it loads | `docs/code-standards.md` (This machine) |
| The MacBook Pro, the second game machine | `docs/code-standards.md` (The MacBook Pro) |
| Diagnostics: read-only tools, procedures by hand, the method | `tools/diagnostics/README.md` |
| Every capability a peer uses, its tests and its live check (the regression gate) | `docs/FEATURES.md` |
