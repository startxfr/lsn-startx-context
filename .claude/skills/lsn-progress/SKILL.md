---
name: lsn-progress
description: Progress report (état d'avancement, "où en est-on") on the ADRs and WPs of lsn-startx-context, as a local HTML page - overview of progress and work left, progress against the roadmap, what changed since the previous report, and the next tasks ordered by priority and importance (dependencies) with time estimates. Use when the user asks for the state of progress, a status of the ADRs and WPs, what remains to do, or "où en est-on".
---

# lsn-progress

Read-only report on `docs/adr/` and `docs/wp/` of `lsn-startx-context`, rendered as one HTML file.
It never edits an ADR or a WP and never commits: a change found while reporting is proposed to the
user (or to `lsn-main`). **The report is never versioned**: it is written outside every Git
repository (`~/.local/state/lsn-progress/progress-<date>.html`) and the script refuses an `--out`
inside one.

## 1. Collect the facts

```bash
lsn-startx-context/scripts/lsn-progress.sh --no-changes   # inventory only (text)
lsn-startx-context/scripts/lsn-progress.sh                # inventory + changes since the last report (text)
```

The script prints every ADR and WP (status, owner, tasks done/total, title), then what changed since
the baseline saved by the previous report: new or removed documents, status changes, task progress,
and the commits on `docs/adr`, `docs/wp` and elsewhere. The baseline is `.progress.state`
(git-ignored, local). Without it, say that this is the first report.

Then read what the numbers do not say:

- the WPs that changed, or that are `ready` or `in progress`: open tasks, Notes, blockers;
- [WP-0010](../../../docs/wp/WP-0010-release-roadmap.md) for the calendar and the gates, and the WPs of
  `lsn-operator` (`../lsn-operator/docs/wp`) that its release table cites;
- the real state when it is cheap to check, rather than trusting a ticked box: `lsn-status`,
  `git log` of the repository concerned, `environments/kind` (`make doctor`, `kind get clusters`);
- messages from other sessions received since the last report, when they change a status.

Never report as done what the files do not show as done, and say so when a statement is unverified.

## 2. Write the analysis, then render the HTML

The script computes the inventory, the changes, and the progress of every release of WP-0010 (from the
WPs the table cites, context and operator). You supply the judgement as a JSON file, in the session
scratchpad (not in a repository):

```json
{
  "summary": "One or two sentences: what moves, what is blocked, the next deadline.",
  "changes": [{"id": "WP-0001", "change": "what happened", "effect": "what it changes"}],
  "actions": [
    {"key": "A1", "p": 1, "id": "WP-0001", "title": "what to do", "who": "Vous | lsn-main | ...",
     "estimate": "1-2 h", "hours": [1, 2], "guess": true, "due": "2026-12-11",
     "depends": ["A2"], "blocked_by": "AWS account"}
  ],
  "waiting": ["unpushed devel commits, access to provide, decisions"],
  "risks": ["only those that moved since the last report"]
}
```

- `changes`: optional; without it the page lists the automatic differences with the baseline.
- `p`: **1** blocks a release gate of WP-0010, another agent or the user's current work; **2** needed
  within two weeks of the roadmap; **3** later, nice to have, or waiting for a decision.
- `depends`: keys of the actions that must be done first. The script derives the **importance** of an
  action from it (number of actions it unlocks, directly or not) and orders the table by priority,
  then importance, then `due`. Fill `depends` honestly, it drives the order.
- `hours`: a number or `[min, max]`, for the totals; `estimate` is the text shown; `guess: true`
  marks an estimate that is a guess (shown with `~`). Base estimates on the open tasks, on similar
  work already done here, and on the roadmap dates; state external waiting time in `blocked_by`.
- `who`: the user (access, `sudo`, push, pull request, decision) or the agent that owns it.

Render it (French by default, `--lang en` for English):

```bash
lsn-startx-context/scripts/lsn-progress.sh --html --actions "$SCRATCH/actions.json"
# or: make -C lsn-startx-context progress HTML=1 ACTIONS="$SCRATCH/actions.json"
```

The page has: an overview (tiles, state of every WP not done, ADRs by status), the progress against
the roadmap (timeline, then each release with its linked WPs, a progress bar and an état: done, late,
at risk, on track, upcoming), the changes since the last report, and the table of next tasks. The "at
risk" rule is a heuristic (due within 14 days with under 50 % of the linked tasks done); say so if it
matters.

Then:

1. Give the user the **full path** of the file, and a short summary in the chat (the P1 actions and
   what is waiting for them). Do not repeat the whole report. Open it with `xdg-open` only if asked.
2. Look at the page once before handing it over when the layout changed (headless Chrome screenshot).
3. Do not copy the file into a repository, do not commit it. Publishing it as a private artifact is an
   option to offer, only when the user wants to share it.

## 3. Save the baseline

After the report is delivered, record it as the reference of the next one:

```bash
lsn-startx-context/scripts/lsn-progress.sh --save --no-changes
```

Do not save when the user asked for a preview ("sans enregistrer") or when the report is partial.

## 4. Answer in the chat

When the user asks where things stand or what is left, check the verified state first (`git fetch`,
the registers, the peer requests received), then answer in this order:

1. Done since the last report.
2. In progress, and which session holds it.
3. Blocked on the user: owner-only actions, console steps, scripts to run.
4. Unpushed local commits, per repository (`git log origin/devel..devel`).

Reply in the user's language. The files stay in English (rule 8 of `CLAUDE.md`).
