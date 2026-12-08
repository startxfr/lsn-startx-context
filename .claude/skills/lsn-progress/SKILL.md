---
name: lsn-progress
description: Progress report (état d'avancement, "où en est-on") on the ADRs and WPs of lsn-startx-context - what changed since the previous report, and the remaining actions sorted by priority with a time estimate, in compact tables. Use when the user asks for the state of progress, a status of the ADRs and WPs, what remains to do, or "où en est-on".
---

# lsn-progress

Read-only report on `docs/adr/` and `docs/wp/` of `lsn-startx-context`. It never edits an ADR or a
WP and never commits: a change found while reporting is proposed to the user (or to `lsn-main`).

## 1. Collect the facts

```bash
lsn-startx-context/scripts/lsn-progress.sh              # inventory + changes since the last report
lsn-startx-context/scripts/lsn-progress.sh --no-changes # inventory only
```

The script prints every ADR and WP (status, owner, tasks done/total, title), then what changed since
the baseline saved by the previous report: new or removed documents, status changes, task progress,
and the commits on `docs/adr`, `docs/wp` and elsewhere. The baseline is `.progress.state`
(git-ignored, local). Without it, say that this is the first report.

Then read what the numbers do not say:

- the WPs that changed, or that are `ready` or `in progress`: open tasks, Notes, blockers;
- [WP-0010](../../../docs/wp/WP-0010-release-roadmap.md) for the calendar and the gates (dates of the releases);
- the real state when it is cheap to check, rather than trusting a ticked box: `lsn-status`,
  `git log` of the repository concerned, `environments/kind` (`make doctor`, `kind get clusters`);
- messages from other sessions received since the last report, when they change a status.

Never report as done what the files do not show as done, and say so when a statement is unverified.

## 2. Write the report (in the user's language, tables first)

1. **Header**: date, baseline date and commit, one sentence of overall state (what is moving, what is blocked).
2. **Changes since the last report**: one table, `ID | Change | Effect`. Group commits by document;
   mention the contributor (user, `lsn-main`, `lsn-operator`, `lsn-assist`) when it matters. Empty
   result: say "no change".
3. **State**: one table of the WPs that are not `done` (`ID | Title | Status | Owner | Tasks | Next step`),
   and one line for the ADRs (count by status, the `proposed` ones and any ADR announced but missing,
   for instance the LiveKit exposure ADR required before wave 2 by WP-0010).
4. **Actions to do**, sorted by priority, then by date. One table:

   `P | ID | Action | Who | Estimate | Blocked by`

   - **P1**: blocks a release gate of WP-0010, another agent, or the user's current work.
   - **P2**: needed within the next two weeks of the roadmap.
   - **P3**: later, nice to have, or waiting for a decision.
   - `Who`: the user (access, `sudo`, push, pull request, decision), or the agent that owns it.
   - `Estimate`: hours or working days of real work, with a margin ("2-3 h", "1 d"). Base it on the
     number of open tasks, on similar work already done in this project, and on the dates of the
     roadmap. Add the waiting time apart when it is external (review, AWS access, CI).
   - Total per priority under the table.
5. **Decisions and pushes waiting for the user**: unpushed `devel` commits, branches to push together
   (for instance `lsn-startx-context` and `lsn-operator`), pull requests to open by hand, access to provide.
6. **Risks**: only those that moved since the last report.

Keep it short: tables, no repetition of the ADR text, no more than one line per cell.
Estimates are estimates: say which ones are guesses.

## 3. Save the baseline

After the report is delivered, record it as the reference of the next one:

```bash
lsn-startx-context/scripts/lsn-progress.sh --save --no-changes
```

Do not save when the user asked for a preview ("sans enregistrer") or when the report is partial.
Offer the HTML artifact or a file only when the user asks; a report is not committed.
