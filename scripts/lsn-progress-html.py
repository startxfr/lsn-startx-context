#!/usr/bin/env python3
"""HTML progress report on the ADRs and WPs of lsn-startx-context.

Called by lsn-progress.sh --html; run it through that script. It reads:
  --inventory  TSV written by lsn-progress.sh (id, kind, status, owner, done, total, updated, title)
  --state      baseline of the previous report (.progress.state), optional
  --actions    JSON written by the agent that makes the report: summary, changes, actions, waiting,
               risks (see .claude/skills/lsn-progress/SKILL.md), optional
and the repository: docs/wp/WP-0010 (roadmap) and ../lsn-operator/docs/wp (operator WPs) and ../lsn-socle/docs/wp (socle WPs).
It writes one self-contained HTML file (no script, no external resource), outside any Git
repository: the report is never versioned.
"""
import argparse
import collections
import datetime
import html
import json
import os
import re
import subprocess
import sys

LABELS = {
    "fr": {
        "title": "Avancement des ADR et WP", "baseline": "Référence", "none": "aucune (premier rapport)",
        "adr": "ADR", "wp": "WP", "tasks": "Tâches faites", "next_release": "Prochaine release",
        "in_days": "dans {n} j", "actions_open": "Actions ouvertes", "hours": "h", "days": "j",
        "sec_state": "Avancement", "sec_roadmap": "Avancement par rapport à la roadmap", "sec_changes": "Changements depuis le dernier rapport",
        "sec_next": "Prochaines tâches", "sec_waiting": "En attente de vous", "sec_risks": "Risques",
        "wp_not_done": "Work packages en cours ou à faire", "adr_by_status": "ADR par statut",
        "col_id": "ID", "col_title": "Titre", "col_status": "Statut", "col_owner": "Responsable", "col_tasks": "Tâches",
        "col_release": "Release", "col_date": "Date", "col_milestone": "Jalon", "col_wps": "WP rattachés", "col_progress": "Avancement", "col_state": "État",
        "col_rank": "Rang", "col_p": "P", "col_ref": "Réf.", "col_action": "Action", "col_who": "Qui", "col_estimate": "Estimation",
        "col_due": "Échéance", "col_unlocks": "Débloque", "col_deps": "Dépend de", "col_change": "Changement", "col_effect": "Effet",
        "today": "aujourd'hui", "none_change": "Aucun changement.", "no_baseline": "Pas de référence : tout est nouveau.",
        "r_done": "terminé", "r_late": "en retard", "r_risk": "à risque", "r_track": "en bonne voie", "r_upcoming": "à venir", "r_nowp": "pas de WP rattaché",
        "legend_release": "État d'une release : terminé = tous les WP rattachés terminés ; en retard = échéance passée ; à risque (heuristique) = échéance dans 14 jours ou moins avec moins de 50 % des tâches faites ; à venir = rien de commencé, échéance au-delà de 14 jours.",
        "legend_actions": "Tri : priorité (P1 d'abord), puis importance (nombre d'actions que celle-ci débloque, directement ou non), puis échéance. ~ = estimation supposée.",
        "totals": "Totaux estimés", "guess": "supposé", "unlock_n": "{n} action(s)", "phase": "Phase", "undated": "Sans date :",
        "generated": "Généré le {d} à {t} depuis la branche {b} ({c}). Rapport local, non versionné.",
        "ctx": "contexte", "op": "opérateur", "tasks_of": "{d}/{t}", "no_actions": "Aucune liste d'actions fournie : relancer avec --actions.",
        "p1": "P1", "p2": "P2", "p3": "P3", "new": "nouveau", "removed": "retiré", "status": "statut", "tasks_word": "tâches",
        "commits": "Commits sur docs/adr et docs/wp", "other_commits": "Autres commits",
    },
    "en": {
        "title": "ADR and WP progress", "baseline": "Baseline", "none": "none (first report)",
        "adr": "ADRs", "wp": "WPs", "tasks": "Tasks done", "next_release": "Next release",
        "in_days": "in {n} d", "actions_open": "Open actions", "hours": "h", "days": "d",
        "sec_state": "Progress", "sec_roadmap": "Progress against the roadmap", "sec_changes": "Changes since the last report",
        "sec_next": "Next tasks", "sec_waiting": "Waiting for you", "sec_risks": "Risks",
        "wp_not_done": "Work packages in progress or to do", "adr_by_status": "ADRs by status",
        "col_id": "ID", "col_title": "Title", "col_status": "Status", "col_owner": "Owner", "col_tasks": "Tasks",
        "col_release": "Release", "col_date": "Date", "col_milestone": "Milestone", "col_wps": "Linked WPs", "col_progress": "Progress", "col_state": "State",
        "col_rank": "Rank", "col_p": "P", "col_ref": "Ref.", "col_action": "Action", "col_who": "Who", "col_estimate": "Estimate",
        "col_due": "Due", "col_unlocks": "Unlocks", "col_deps": "Depends on", "col_change": "Change", "col_effect": "Effect",
        "today": "today", "none_change": "No change.", "no_baseline": "No baseline: everything is new.",
        "r_done": "done", "r_late": "late", "r_risk": "at risk", "r_track": "on track", "r_upcoming": "upcoming", "r_nowp": "no WP linked",
        "legend_release": "Release state: done = every linked WP done; late = due date passed; at risk (heuristic) = due within 14 days with less than 50% of tasks done; upcoming = nothing started, due after 14 days.",
        "legend_actions": "Order: priority (P1 first), then importance (number of actions this one unlocks, directly or not), then due date. ~ = guessed estimate.",
        "totals": "Estimated totals", "guess": "guess", "unlock_n": "{n} action(s)", "phase": "Phase", "undated": "No date:",
        "generated": "Generated on {d} at {t} from branch {b} ({c}). Local report, not versioned.",
        "ctx": "context", "op": "operator", "tasks_of": "{d}/{t}", "no_actions": "No action list given: run again with --actions.",
        "p1": "P1", "p2": "P2", "p3": "P3", "new": "new", "removed": "removed", "status": "status", "tasks_word": "tasks",
        "commits": "Commits on docs/adr and docs/wp", "other_commits": "Other commits",
    },
}

CSS = """
:root{color-scheme:light;--page:#f9f9f9;--surface:#fff;--ink:#191919;--ink2:#666;--grid:#e7e7e7;--axis:#c2c2c2;--ring:rgba(11,11,11,.10);
--bar:#257de0;--bar-ink:#fff;--good:#0aac23;--good-text:#006c10;--warning:#fbb315;--serious:#f18a59;--critical:#dc3c3d;--neutral:#8a8a8a;--band:#f1f1f1}
@media (prefers-color-scheme:dark){:root{color-scheme:dark;--page:#0b0b0b;--surface:#191919;--ink:#efefef;--ink2:#9c9c9c;--grid:#303030;--axis:#474747;--ring:rgba(255,255,255,.10);
--bar:#338ced;--good-text:#53c556;--band:#222}}
*{box-sizing:border-box}
body{margin:0;background:var(--page);color:var(--ink);font:14px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:1180px;margin:0 auto;padding:24px 20px 48px}
h1{font-size:22px;margin:0 0 4px}h2{font-size:16px;margin:32px 0 10px}h3{font-size:13px;margin:16px 0 6px;color:var(--ink2);font-weight:600}
.sub{color:var(--ink2);margin:0 0 14px}.lead{font-size:15px;margin:0 0 16px}
section{margin:0}
.card{background:var(--surface);border:1px solid var(--ring);border-radius:8px;padding:14px 16px}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:10px;margin:0 0 6px}
.tile{background:var(--surface);border:1px solid var(--ring);border-radius:8px;padding:10px 14px}
.tile .k{color:var(--ink2);font-size:12px}.tile .v{font-size:24px;font-weight:600;line-height:1.2}.tile .n{color:var(--ink2);font-size:12px}
table{border-collapse:collapse;width:100%;background:var(--surface);border:1px solid var(--ring);border-radius:8px;overflow:hidden}
th,td{text-align:left;padding:6px 10px;border-bottom:1px solid var(--grid);vertical-align:top}
th{font-size:12px;color:var(--ink2);font-weight:600;background:var(--band)}tr:last-child td{border-bottom:0}
td.nw,th.nw{white-space:nowrap}td.num,th.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.bar{display:inline-block;width:100%;min-width:90px;height:8px;background:var(--grid);border-radius:4px;overflow:hidden;vertical-align:middle}
.bar>i{display:block;height:100%;background:var(--bar);border-radius:4px}
.bar.mini{min-width:60px;width:60px}
.pc{white-space:nowrap;font-variant-numeric:tabular-nums;color:var(--ink2);font-size:12px;margin-left:6px}
.chip{display:inline-block;padding:1px 8px;border-radius:10px;font-size:12px;font-weight:600;white-space:nowrap;color:#fff;background:var(--neutral)}
.chip.good{background:var(--good)}.chip.warning{background:var(--warning);color:#0b0b0b}.chip.serious{background:var(--serious);color:#0b0b0b}.chip.critical{background:var(--critical)}
.chip.info{background:var(--bar)}.chip.neutral{background:var(--neutral)}
.p{display:inline-block;min-width:26px;text-align:center;padding:1px 6px;border-radius:4px;font-weight:700;font-size:12px}
.p1{background:var(--ink);color:var(--surface)}.p2{border:1.5px solid var(--ink);color:var(--ink)}.p3{border:1px dashed var(--ink2);color:var(--ink2)}
.small{font-size:12px;color:var(--ink2)}.guess{font-style:italic}
code{font-size:12px;background:var(--band);padding:0 4px;border-radius:3px}
.two{display:grid;grid-template-columns:2fr 1fr;gap:14px}@media (max-width:820px){.two{grid-template-columns:1fr}}
.adrrow{display:flex;gap:8px;align-items:center;margin:4px 0}.adrrow .l{width:110px;color:var(--ink2);font-size:12px}
ul.l{margin:6px 0 0;padding-left:20px}ul.l li{margin:3px 0}
.tl{width:100%;height:auto;display:block}
.tl text{fill:var(--ink2);font-size:10px}.tl .lbl{fill:var(--ink);font-weight:600}
@media (max-width:820px){th,td{padding:5px 6px}.tile .v{font-size:20px}}
@media print{body{background:#fff}main{max-width:none;padding:0}.card,table,.tile{break-inside:avoid}}
"""


def esc(s):
    return html.escape(str(s), quote=True)


def read_inventory(path):
    rows = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            p = line.rstrip("\n").split("\t")
            if len(p) < 8:
                continue
            rows.append(dict(id=p[0], kind=p[1], status=p[2], owner=p[3], done=int(p[4]), total=int(p[5]), upd=p[6], title=p[7]))
    return rows


def read_state(path):
    meta, rows = {}, {}
    if not path or not os.path.isfile(path):
        return None, None
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            m = re.match(r"# (\w+)=(.*)", line)
            if m:
                meta[m.group(1)] = m.group(2)
                continue
            p = line.split("\t")
            if len(p) >= 8 and p[0]:
                rows[p[0]] = dict(id=p[0], status=p[2], done=int(p[4]), total=int(p[5]), title=p[7])
    return meta, rows


def diff(old, inv, L):
    out = []
    cur = {r["id"]: r for r in inv}
    for r in inv:
        o = old.get(r["id"])
        if o is None:
            out.append((r["id"], L["new"], "%s (%s)" % (r["title"], r["status"])))
            continue
        if o["status"] != r["status"]:
            out.append((r["id"], L["status"], "%s → %s" % (o["status"], r["status"])))
        if (o["done"], o["total"]) != (r["done"], r["total"]):
            out.append((r["id"], L["tasks_word"], "%d/%d → %d/%d" % (o["done"], o["total"], r["done"], r["total"])))
    for i in old:
        if i not in cur:
            out.append((i, L["removed"], ""))
    return out


def git(root, *args):
    try:
        return subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True, check=False).stdout
    except OSError:
        return ""


def wp_progress(r):
    if r["status"] == "done":
        t = max(r["total"], 1)
        return t, t
    return r["done"], max(r["total"], 1)


def operator_wps(opdir):
    res = {}
    wpdir = os.path.join(opdir, "docs", "wp")
    if not os.path.isdir(wpdir):
        return res
    for name in sorted(os.listdir(wpdir)):
        m = re.match(r"(WP-\d+)-", name)
        if not m:
            continue
        text = open(os.path.join(wpdir, name), encoding="utf-8").read()
        st = re.search(r"^- Status: *(.*)$", text, re.M)
        status = re.sub(r" *\(.*", "", st.group(1)) if st else "?"
        done = len(re.findall(r"^- \[[xX]\]", text, re.M))
        total = len(re.findall(r"^- \[[ xX]\]", text, re.M))
        title = text.splitlines()[0] if text else name
        title = re.sub(r"^# WP-\d+: *", "", title)
        res[m.group(1)] = dict(id=m.group(1), status=status, done=done, total=total, title=title)
    return res


def parse_roadmap(root):
    """Phases, dated releases, and the release rows that have no date (for example v2.0.0)."""
    path = os.path.join(root, "docs", "wp", "WP-0010-release-roadmap.md")
    phases, releases, undated = [], [], []
    if not os.path.isfile(path):
        return phases, releases, undated
    for line in open(path, encoding="utf-8"):
        m = re.match(r"\| ([ABC])\. (.+?) \| (\d{4}-\d{2}-\d{2}) to (\d{4}-\d{2}-\d{2}) \|", line)
        if m:
            phases.append(dict(letter=m.group(1), name=m.group(2), start=datetime.date.fromisoformat(m.group(3)), end=datetime.date.fromisoformat(m.group(4))))
            continue
        if not line.startswith("| `v"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 6:
            continue
        # a Markdown link keeps its text only, a table cell is not the place for a URL
        milestone = re.sub(r"\*\*", "", re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", cells[2]))
        d = re.search(r"\d{4}-\d{2}-\d{2}", cells[1])
        if not d:
            undated.append(dict(name=cells[0].strip("`"), note=cells[1], milestone=milestone))
            continue
        op = cells[3]
        # a Markdown link keeps its text only: a WP cited as [WP-0002](https://.../WP-0002-x.md) must count once, and its URL must not count at all
        wp_cell = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", cells[4])
        released = re.match(r"Released (\d{4}-\d{2}-\d{2})", milestone)
        releases.append(dict(
            name=cells[0].strip("`"), date=datetime.date.fromisoformat(d.group(0)),
            released=datetime.date.fromisoformat(released.group(1)) if released else None,
            milestone=milestone,
            # "WP-0004" is a context WP; "socle WP-0002" is a lsn-socle WP; "hand-over WP-0012" is a pointer to a WP that was taken over, not counted
            ctx=sorted(set("WP-" + n for n in re.findall(r"(?<!operator )(?<!socle )(?<!hand-over )WP-(\d{4})", wp_cell))),
            socle=sorted(set("WP-" + n for n in re.findall(r"socle WP-(\d{4})", wp_cell))),
            op=sorted(set("WP-" + n for n in re.findall(r"operator WP-(\d{4})", op))),
        ))
    return phases, releases, undated


def release_state(rel, ctx_wps, op_wps, socle_wps, today, L):
    items = ([("ctx", i, ctx_wps[i]) for i in rel["ctx"] if i in ctx_wps] + [("op", i, op_wps[i]) for i in rel["op"] if i in op_wps]
             + [("socle", i, socle_wps[i]) for i in rel["socle"] if i in socle_wps])
    rel["items"] = items
    if not items:
        rel.update(pct=None, state="done" if rel.get("released") else "nowp", days=(rel["date"] - today).days)
        return
    d = t = 0
    for _, _, w in items:
        a, b = wp_progress(w)
        d += a
        t += b
    pct = 100.0 * d / t
    days = (rel["date"] - today).days
    if rel.get("released") or all(w["status"] == "done" for _, _, w in items):
        state = "done"
    elif days < 0:
        state = "late"
    elif days <= 14 and pct < 50:
        state = "risk"
    elif pct == 0:
        state = "upcoming"
    else:
        state = "track"
    rel.update(pct=pct, state=state, days=days)


def analyse_actions(actions):
    byk = {a["key"]: a for a in actions}
    for a in actions:
        a.setdefault("depends", [])
        a["depends"] = [k for k in a["depends"] if k in byk and k != a["key"]]
    rev = collections.defaultdict(list)
    for a in actions:
        for k in a["depends"]:
            rev[k].append(a["key"])

    def down(k, seen):
        for c in rev.get(k, []):
            if c not in seen:
                seen.add(c)
                down(c, seen)
        return seen

    for a in actions:
        a["unlocks"] = len(down(a["key"], set()))
        a["p"] = int(a.get("p", 3))
        h = a.get("hours")
        if isinstance(h, (list, tuple)) and len(h) == 2:
            a["h_mid"] = (float(h[0]) + float(h[1])) / 2.0
        elif h is not None:
            a["h_mid"] = float(h)
        else:
            a["h_mid"] = 0.0
    far = "9999-12-31"
    actions.sort(key=lambda a: (a["p"], -a["unlocks"], a.get("due") or far, a["key"]))
    return actions


def fmt_hours(h, L):
    if h >= 8:
        return "%.1f %s" % (h / 8.0, L["days"])
    return "%.1f %s" % (h, L["hours"])


def chip(cls, text, icon=""):
    return '<span class="chip %s">%s%s</span>' % (cls, (icon + " ") if icon else "", esc(text))


def bar(pct, label=None, mini=False):
    pct = max(0.0, min(100.0, pct))
    return '<span class="bar%s" role="img" aria-label="%s"><i style="width:%.1f%%"></i></span><span class="pc">%d %%</span>' % (
        " mini" if mini else "", esc(label or "%d %%" % pct), pct, round(pct))


WP_STATUS = {"done": ("good", "✓"), "in progress": ("info", "▶"), "ready": ("neutral", "○"), "draft": ("neutral", "✎")}


def wp_chip(status):
    cls, icon = WP_STATUS.get(status, ("neutral", ""))
    return chip(cls, status, icon)


STATE_CHIP = {"done": ("good", "✓", "r_done"), "late": ("critical", "✕", "r_late"), "risk": ("warning", "▲", "r_risk"),
              "track": ("info", "▶", "r_track"), "upcoming": ("neutral", "○", "r_upcoming"), "nowp": ("neutral", "–", "r_nowp")}


def timeline(phases, releases, today, L):
    if not phases or not releases:
        return ""
    start = min(p["start"] for p in phases)
    end = max(p["end"] for p in phases)
    span = float((end - start).days) or 1.0
    W, X0, X1 = 1000, 20, 980
    ROWS = [72, 61, 50, 39, 28, 17]      # label baselines, nearest to the bar first
    BAR, CY, H = 84, 94, 146             # top of the phase bar, centre of the markers, height

    def x(d):
        return X0 + (X1 - X0) * max(0.0, min(1.0, (d - start).days / span))

    out = ['<svg class="tl" viewBox="0 0 %d %d" role="img" aria-label="%s">' % (W, H, esc(L["sec_roadmap"]))]
    for p in phases:
        x0, x1 = x(p["start"]), x(p["end"])
        out.append('<rect x="%.1f" y="%d" width="%.1f" height="20" fill="var(--band)" stroke="var(--surface)" stroke-width="2"><title>%s</title></rect>' % (
            x0, BAR, max(x1 - x0, 1), esc("%s %s: %s → %s" % (L["phase"], p["letter"], p["start"], p["end"]))))
        out.append('<text x="%.1f" y="%d" text-anchor="middle">%s %s</text>' % ((x0 + x1) / 2, BAR + 38, esc(L["phase"]), esc(p["letter"])))
    ends = [-1e9] * len(ROWS)            # right end of the last label of each row
    last = -1e9                          # markers of the same date are moved apart (the tooltip keeps the exact date)
    for r in sorted(releases, key=lambda r: r["date"]):
        st = r["state"]
        cx = max(x(r["date"]), last + 9)
        last = cx
        fill = {"done": "var(--good)", "late": "var(--critical)", "risk": "var(--warning)", "track": "var(--bar)"}.get(st, "var(--surface)")
        stroke = "var(--ink)" if st in ("upcoming", "nowp") else fill
        short = {"v1.0.0-rc.1": "rc1", "v1.0.0": "v1.0", "v2.0.0": "v2.0"}.get(r["name"], r["name"])
        half = 3.2 * len(short) + 3        # half the width of a 10 px label
        k = next((i for i, e in enumerate(ends) if cx - half > e), len(ROWS) - 1)
        ends[k] = cx + half
        row = ROWS[k]
        cls = "lbl" if r["milestone"] and not r["milestone"].startswith("Released") else ""
        out.append('<line x1="%.1f" x2="%.1f" y1="%d" y2="%d" stroke="var(--axis)"/>' % (cx, cx, row + 2, CY))
        out.append('<circle cx="%.1f" cy="%d" r="5" fill="%s" stroke="%s" stroke-width="1.5"><title>%s</title></circle>' % (
            cx, CY, fill, stroke, esc("%s, %s, %s" % (r["name"], r["date"], L[STATE_CHIP[st][2]]))))
        out.append('<text x="%.1f" y="%d" text-anchor="middle" class="%s">%s</text>' % (cx, row, cls, esc(short)))
    tx = x(today)
    out.append('<line x1="%.1f" x2="%.1f" y1="8" y2="%d" stroke="var(--ink)" stroke-width="2"/>' % (tx, tx, BAR + 22))
    anchor = "start" if tx < 70 else ("end" if tx > X1 - 70 else "middle")
    out.append('<text x="%.1f" y="%d" text-anchor="%s" class="lbl">%s</text>' % (tx, BAR + 52, anchor, esc(L["today"])))
    out.append("</svg>")
    return "".join(out)


def render(args):
    L = LABELS[args.lang]
    today = datetime.date.fromisoformat(args.today) if args.today else datetime.date.today()
    root = args.root
    inv = read_inventory(args.inventory)
    meta, old = read_state(args.state)
    data = {}
    if args.actions:
        with open(args.actions, encoding="utf-8") as fh:
            data = json.load(fh)
    actions = analyse_actions(list(data.get("actions", [])))
    ctx = {r["id"]: r for r in inv if r["kind"] == "WP"}
    op = operator_wps(os.path.abspath(os.path.join(root, "..", "lsn-operator")))
    socle = operator_wps(os.path.abspath(os.path.join(root, "..", "lsn-socle")))
    phases, releases, undated = parse_roadmap(root)
    for r in releases:
        release_state(r, ctx, op, socle, today, L)

    adrs = [r for r in inv if r["kind"] == "ADR"]
    wps = [r for r in inv if r["kind"] == "WP"]
    tasks_done = sum(w["done"] for w in wps)
    tasks_total = sum(w["total"] for w in wps)
    nxt = next((r for r in sorted(releases, key=lambda r: r["date"]) if r["state"] != "done" and r["date"] >= today), None)
    branch = git(root, "branch", "--show-current").strip()
    commit = git(root, "rev-parse", "--short", "HEAD").strip()
    now = datetime.datetime.now()

    h = []
    h.append('<!DOCTYPE html><html lang="%s"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' % args.lang)
    h.append("<title>%s, %s</title><style>%s</style></head><body><main>" % (esc(L["title"]), today, CSS))
    h.append("<h1>%s</h1>" % esc(L["title"]))
    base = ("%s (%s)" % (meta.get("date", "?"), meta.get("commit", "?"))) if meta else L["none"]
    h.append('<p class="sub">%s, %s · %s : %s</p>' % (esc(today), esc("lsn-startx-context"), esc(L["baseline"]), esc(base)))
    if data.get("summary"):
        h.append('<p class="lead">%s</p>' % esc(data["summary"]))

    # tiles
    open_by_p = {1: 0.0, 2: 0.0, 3: 0.0}
    cnt_by_p = {1: 0, 2: 0, 3: 0}
    for a in actions:
        cnt_by_p[a["p"]] = cnt_by_p.get(a["p"], 0) + 1
        open_by_p[a["p"]] = open_by_p.get(a["p"], 0.0) + a["h_mid"]
    wp_done = sum(1 for w in wps if w["status"] == "done")
    accepted = sum(1 for a in adrs if a["status"] == "accepted")
    h.append('<div class="tiles">')
    h.append('<div class="tile"><div class="k">%s</div><div class="v">%d / %d</div><div class="n">%s</div></div>' % (esc(L["adr"]), accepted, len(adrs), esc("accepted")))
    h.append('<div class="tile"><div class="k">%s</div><div class="v">%d / %d</div><div class="n">done</div></div>' % (esc(L["wp"]), wp_done, len(wps)))
    h.append('<div class="tile"><div class="k">%s</div><div class="v">%d / %d</div><div class="n">%d %%</div></div>' % (
        esc(L["tasks"]), tasks_done, tasks_total, round(100.0 * tasks_done / max(tasks_total, 1))))
    if nxt:
        h.append('<div class="tile"><div class="k">%s</div><div class="v">%s</div><div class="n">%s, %s</div></div>' % (
            esc(L["next_release"]), esc(nxt["name"]), esc(nxt["date"]), esc(L["in_days"].format(n=(nxt["date"] - today).days))))
    if actions:
        h.append('<div class="tile"><div class="k">%s</div><div class="v">%d</div><div class="n">P1 %d · P2 %d · P3 %d</div></div>' % (
            esc(L["actions_open"]), len(actions), cnt_by_p[1], cnt_by_p[2], cnt_by_p[3]))
    h.append("</div>")

    # state
    h.append("<h2>%s</h2>" % esc(L["sec_state"]))
    order = {"in progress": 0, "ready": 1, "draft": 2, "done": 3}
    h.append('<div class="two"><div><h3>%s</h3><table><tr><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th></tr>' % (
        esc(L["wp_not_done"]), esc(L["col_id"]), esc(L["col_title"]), esc(L["col_status"]), esc(L["col_owner"]), esc(L["col_tasks"])))
    for w in sorted(wps, key=lambda w: (order.get(w["status"], 9), w["id"])):
        a, b = wp_progress(w)
        pct = 100.0 * a / b
        h.append("<tr><td class=\"nw\"><b>%s</b></td><td>%s</td><td class=\"nw\">%s</td><td>%s</td><td class=\"nw\">%s <span class=\"small\">%s</span></td></tr>" % (
            esc(w["id"]), esc(w["title"]), wp_chip(w["status"]), esc(w["owner"]),
            bar(pct, mini=True), esc(L["tasks_of"].format(d=w["done"], t=w["total"]) if w["total"] else "–")))
    h.append("</table></div><div><h3>%s</h3><div class=\"card\">" % esc(L["adr_by_status"]))
    by = collections.Counter(a["status"] for a in adrs)
    for st, n in sorted(by.items(), key=lambda kv: -kv[1]):
        h.append('<div class="adrrow"><span class="l">%s</span>%s<span class="small">%d</span></div>' % (esc(st), bar(100.0 * n / max(len(adrs), 1), "%d" % n, mini=True), n))
    h.append("</div></div></div>")

    # roadmap
    h.append("<h2>%s</h2>" % esc(L["sec_roadmap"]))
    if releases:
        h.append('<div class="card">%s</div>' % timeline(phases, releases, today, L))
        if undated:
            h.append('<p class="small">%s %s</p>' % (esc(L["undated"]), esc("; ".join("%s (%s)" % (u["name"], u["milestone"] or u["note"]) for u in undated))))
        h.append('<h3></h3><table><tr><th>%s</th><th>%s</th><th class="num"></th><th>%s</th><th>%s</th><th>%s</th><th>%s</th></tr>' % (
            esc(L["col_release"]), esc(L["col_date"]), esc(L["col_milestone"]), esc(L["col_wps"]), esc(L["col_progress"]), esc(L["col_state"])))
        for r in releases:
            cls, icon, key = STATE_CHIP[r["state"]]
            days = (r["date"] - today).days
            wpl = "<br>".join('<span class="small" title="%s">%s%s</span>' % (
                esc(w["title"]), esc({"op": "op ", "socle": "socle "}.get(k, "ctx ") + i), esc(" %d/%d" % (w["done"], w["total"]) if w["total"] else ""))
                for k, i, w in r["items"]) or '<span class="small">–</span>'
            h.append('<tr><td><b>%s</b></td><td class="num">%s</td><td class="num small">%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>' % (
                esc(r["name"]), esc(r["date"]), esc("" if r["state"] == "done" else ("%+d" % days) + " " + L["days"]), esc(r["milestone"]), wpl,
                bar(r["pct"], mini=True) if r["pct"] is not None else '<span class="small">–</span>', chip(cls, L[key], icon)))
        h.append("</table>")
        h.append('<p class="small">%s</p>' % esc(L["legend_release"]))
    else:
        h.append('<p class="small">WP-0010 not found.</p>')

    # changes
    h.append("<h2>%s</h2>" % esc(L["sec_changes"]))
    changes = data.get("changes")
    if changes:
        h.append("<table><tr><th>%s</th><th>%s</th><th>%s</th></tr>" % (esc(L["col_id"]), esc(L["col_change"]), esc(L["col_effect"])))
        for c in changes:
            h.append("<tr><td><b>%s</b></td><td>%s</td><td>%s</td></tr>" % (esc(c.get("id", "")), esc(c.get("change", "")), esc(c.get("effect", ""))))
        h.append("</table>")
    elif old is not None:
        d = diff(old, inv, L)
        if d:
            h.append("<table><tr><th>%s</th><th>%s</th><th>%s</th></tr>" % (esc(L["col_id"]), esc(L["col_change"]), esc(L["col_effect"])))
            for i, k, t in d:
                h.append("<tr><td><b>%s</b></td><td>%s</td><td>%s</td></tr>" % (esc(i), esc(k), esc(t)))
            h.append("</table>")
        else:
            h.append('<p class="small">%s</p>' % esc(L["none_change"]))
    else:
        h.append('<p class="small">%s</p>' % esc(L["no_baseline"]))
    if meta and meta.get("commit"):
        log = git(root, "log", "--format=%h %ad %s", "--date=short", "%s..HEAD" % meta["commit"], "--", "docs/adr", "docs/wp").strip()
        if log:
            h.append("<h3>%s</h3><ul class=\"l small\">%s</ul>" % (esc(L["commits"]), "".join("<li>%s</li>" % esc(x) for x in log.splitlines())))

    # next tasks
    h.append("<h2>%s</h2>" % esc(L["sec_next"]))
    if not actions:
        h.append('<p class="small">%s</p>' % esc(L["no_actions"]))
    else:
        h.append("<table><tr><th class=\"num\">%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th><th>%s</th></tr>" % (
            esc(L["col_rank"]), esc(L["col_p"]), esc(L["col_ref"]), esc(L["col_id"]), esc(L["col_action"]), esc(L["col_who"]),
            esc(L["col_estimate"]), esc(L["col_due"]), esc(L["col_unlocks"]), esc(L["col_deps"])))
        for n, a in enumerate(actions, 1):
            est = esc(a.get("estimate", ""))
            if a.get("guess"):
                est = '<span class="guess" title="%s">~ %s</span>' % (esc(L["guess"]), est)
            dep = ", ".join(a["depends"]) or "–"
            unl = esc(L["unlock_n"].format(n=a["unlocks"])) if a["unlocks"] else "–"
            blocked = ('<div class="small">%s</div>' % esc(a["blocked_by"])) if a.get("blocked_by") else ""
            h.append('<tr><td class="num">%d</td><td><span class="p p%d">P%d</span></td><td class="small">%s</td><td><b>%s</b></td><td>%s%s</td><td>%s</td><td class="num">%s</td><td class="num">%s</td><td class="small nw">%s</td><td class="small nw">%s</td></tr>' % (
                n, a["p"], a["p"], esc(a["key"]), esc(a.get("id", "")), esc(a["title"]), blocked, esc(a.get("who", "")), est, esc(a.get("due", "") or "–"), unl, esc(dep)))
        h.append("</table>")
        h.append('<p class="small">%s</p>' % esc(L["legend_actions"]))
        h.append("<h3>%s</h3><ul class=\"l\">" % esc(L["totals"]))
        for p in (1, 2, 3):
            if cnt_by_p[p]:
                guessed = any(a.get("guess") for a in actions if a["p"] == p)
                h.append("<li><span class=\"p p%d\">P%d</span> %d · %s%s</li>" % (
                    p, p, cnt_by_p[p], esc(fmt_hours(open_by_p[p], L)), (" (%s)" % esc(L["guess"])) if guessed else ""))
        h.append("</ul>")

    for key, title in (("waiting", L["sec_waiting"]), ("risks", L["sec_risks"])):
        items = data.get(key) or []
        if items:
            h.append("<h2>%s</h2><ul class=\"l\">%s</ul>" % (esc(title), "".join("<li>%s</li>" % esc(i) for i in items)))

    h.append('<p class="small" style="margin-top:32px">%s</p>' % esc(L["generated"].format(d=now.strftime("%Y-%m-%d"), t=now.strftime("%H:%M"), b=branch or "?", c=commit or "?")))
    h.append("</main></body></html>")
    return "\n".join(h)


def inside_git_repo(path):
    d = os.path.dirname(os.path.abspath(path))
    while not os.path.isdir(d):
        d = os.path.dirname(d)
    r = subprocess.run(["git", "-C", d, "rev-parse", "--is-inside-work-tree"], capture_output=True, text=True)
    return r.returncode == 0 and r.stdout.strip() == "true"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--inventory", required=True)
    ap.add_argument("--state")
    ap.add_argument("--actions")
    ap.add_argument("--root", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--lang", default="fr", choices=sorted(LABELS))
    ap.add_argument("--today")
    args = ap.parse_args()
    if inside_git_repo(args.out):
        sys.exit("refusing to write the report inside a Git repository (it must not be versioned): %s" % args.out)
    page = render(args)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(page)
    print(args.out)


if __name__ == "__main__":
    main()
