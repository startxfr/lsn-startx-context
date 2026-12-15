#!/usr/bin/env bash
# Facts for the progress report on the ADRs and WPs of lsn-startx-context: inventory, and what
# changed since the last saved report. Read-only unless --save is given.
#
# Usage: lsn-progress.sh [--save] [--no-changes] [--html [--actions FILE] [--out FILE] [--lang fr|en]]
#   --save        record the current state as the baseline of the next report
#   --no-changes  only the inventory
#   --html        write the HTML report (summary, progress against the roadmap, next tasks ordered by
#                 priority and importance). --actions: JSON of the agent (see the lsn-progress skill).
#                 --out: default ~/.local/state/lsn-progress/progress-<date>.html; refused inside a
#                 Git repository, the report is never versioned. --lang: default fr.
#
# The baseline is .progress.state at the root of lsn-startx-context (git-ignored, local to the
# person who asks for the reports): the commit, the date, and for each ADR and WP its status and
# task counts. Without a baseline every document is reported as new.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
lsn_require git

save=0; changes=1; html=0; actions=""; out=""; lang="fr"
while (($#)); do
  case "$1" in
    --save) save=1 ;;
    --no-changes) changes=0 ;;
    --html) html=1 ;;
    --actions) actions="${2:?--actions needs a file}"; shift ;;
    --out) out="${2:?--out needs a file}"; shift ;;
    --lang) lang="${2:?--lang needs fr or en}"; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) lsn_die "unknown argument: $1" ;;
  esac
  shift
done

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
state="$root/.progress.state"
cd "$root"

# first match only: sed quits itself (no `| head -1`: under pipefail, sed killed by SIGPIPE on a later match fails the pipeline)
field() { sed -n "/^- $2: */{s///;p;q;}" "$1"; }

# id <TAB> kind <TAB> status <TAB> owner <TAB> done <TAB> total <TAB> updated <TAB> title
inventory() {
  local f id kind status owner done total upd title
  for f in docs/adr/ADR-[0-9]*.md docs/wp/WP-[0-9]*.md; do
    [[ -f "$f" ]] || continue
    id="$(basename "$f" | grep -oE '^(ADR|WP)-[0-9]+')"
    kind="${id%%-*}"
    status="$(field "$f" Status | sed 's/ *(.*//; s/, amended.*//; s/ by .*//')"
    owner="$(field "$f" Owner | sed 's/ (.*//')"
    done="$(grep -cE '^- \[[xX]\]' "$f" || true)"
    total="$(grep -cE '^- \[[ xX]\]' "$f" || true)"
    if [[ "$kind" == WP ]]; then upd="$(field "$f" Created | sed 's/.*Updated: *//')"; else upd="$(field "$f" Date)"; fi
    title="$(head -1 "$f" | sed 's/^# [A-Z]*-[0-9]*: *//')"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "${status:-?}" "${owner:--}" "$done" "$total" "${upd:--}" "$title"
  done
}

inv="$(inventory)"
head_commit="$(git rev-parse --short HEAD)"
today="$(date +%F)"

echo "== inventory ($today, $(git branch --show-current) @ $head_commit)"
printf '%s\n' "$inv" | awk -F'\t' 'BEGIN { printf "%-9s %-12s %-18s %-7s %s\n", "ID", "STATUS", "OWNER", "TASKS", "TITLE" }
  { t = ($6 > 0) ? $5 "/" $6 : "-"; printf "%-9s %-12s %-18s %-7s %s\n", $1, $3, substr($4, 1, 18), t, $8 }'

if ((changes)); then
  echo
  if [[ -f "$state" ]]; then
    base_date="$(sed -n 's/^# date=//p' "$state")"
    base_commit="$(sed -n 's/^# commit=//p' "$state")"
    echo "== changes since the last report ($base_date, commit $base_commit)"
    if ! git cat-file -e "$base_commit^{commit}" 2>/dev/null; then base_commit=""; fi
    old="$(grep -v '^#' "$state")"
    awk -F'\t' '
      NR == FNR { if ($1 == "") next; ost[$1] = $3; odone[$1] = $5; ototal[$1] = $6; seen[$1] = 1; next }
      { cur[$1] = 1
        if (!($1 in seen)) { printf "  new       %s (%s) %s\n", $1, $3, $8; next }
        if (ost[$1] != $3) printf "  status    %s: %s -> %s  (%s)\n", $1, ost[$1], $3, $8
        if (odone[$1] != $5 || ototal[$1] != $6) printf "  tasks     %s: %s/%s -> %s/%s  (%s)\n", $1, odone[$1], ototal[$1], $5, $6, $8 }
      END { for (i in seen) if (!(i in cur)) printf "  removed   %s\n", i }
    ' <(printf '%s\n' "$old") <(printf '%s\n' "$inv") | sort
    if [[ -n "$base_commit" ]]; then
      echo
      echo "== commits on docs/adr and docs/wp since $base_commit"
      git log --format='  %h %ad %s' --date=short "$base_commit..HEAD" -- docs/adr docs/wp || true
      echo
      echo "== other commits since $base_commit (context for the report)"
      git log -30 --format='  %h %ad %s' --date=short "$base_commit..HEAD" -- . ':!docs/adr' ':!docs/wp'
    else
      echo "  (baseline commit not found in this clone: only the comparison above is available)"
    fi
  else
    echo "== changes since the last report"
    echo "  no baseline yet ($state): this is the first report, everything is new."
    echo "  last commits on docs/adr and docs/wp:"
    git log --format='  %h %ad %s' --date=short -15 -- docs/adr docs/wp
  fi
fi

if ((html)); then
  lsn_require python3
  [[ -z "$actions" || -f "$actions" ]] || lsn_die "actions file not found: $actions"
  out="${out:-${XDG_STATE_HOME:-$HOME/.local/state}/lsn-progress/progress-$today.html}"
  tsv="$(mktemp)"; printf '%s\n' "$inv" > "$tsv"
  echo
  python3 -I "$root/scripts/lsn-progress-html.py" --inventory "$tsv" --state "$state" ${actions:+--actions "$actions"} \
    --root "$root" --out "$out" --lang "$lang" || { rm -f "$tsv"; exit 1; }
  rm -f "$tsv"
  lsn_ok "HTML report written (not versioned): $out"
fi

if ((save)); then
  { printf '# date=%s\n# commit=%s\n' "$today" "$head_commit"; printf '%s\n' "$inv"; } > "$state"
  echo
  lsn_ok "baseline saved in $state ($today, $head_commit)"
fi
