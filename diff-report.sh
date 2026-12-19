#!/usr/bin/env bash
#
# Summarize the notable changes between a git ref (default HEAD) and the working copy of
# Decks/CARDS and Combos/ComboMastery, i.e. what changed since the last commit after a `make`.
#
# Reports:
#   - totals: distinct maxed PCs, maxed PC copies, CM levels, CM 5 combos (before -> after)
#   - newly maxed PCs (0 maxed copies before), with their CM level
#   - CM level changes, with BGE
#   - BGE groups: BGEs with >= N notable changes (newly maxed cards of any type, CM bumps)
#
# "Maxed" means the top rank for the rarity: E 5**, L 6**, M 7**.
#
# usage: ./diff-report.sh [-n min-group-size] [-a] [base-ref]
#   -n N   minimum number of changes for a BGE to show as a group (default 3)
#   -a     also list PCs that gained extra maxed copies
#

min_group=3
show_extra=false
while getopts "n:a" opt; do
    case $opt in
        n) min_group=$OPTARG ;;
        a) show_extra=true ;;
        *) echo "usage: $0 [-n min-group-size] [-a] [base-ref]" >&2; exit 1 ;;
    esac
done
shift $((OPTIND - 1))
base=${1:-HEAD}

cd "$(dirname "$0")" || exit 1

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

git show "$base:Decks/CARDS" > "$tmp/old-cards" || exit 1
git show "$base:Combos/ComboMastery" > "$tmp/old-cm" || exit 1

LC_ALL=C awk -v min_group="$min_group" -v show_extra="$show_extra" -v base="$base" '
# Parse a Decks/CARDS line: "<count> <rarity> <name>: <rank> <show> <type> [<bge>] [<power>] [- skills]"
function parse_card(line, which,    cnt, rar, rest, after, f, n, name, rank, bge, top) {
    n = split(line, f, " ")
    cnt = f[1] + 0
    rar = f[2]
    rest = line
    sub(/^ *[0-9]+ [A-Z] /, "", rest)
    if (!match(rest, /: [0-9]+\**( |$)/)) return
    name = substr(rest, 1, RSTART - 1)
    after = substr(rest, RSTART + 2)
    n = split(after, f, " ")
    rank = f[1]
    bge = (f[4] != "" && f[4] !~ /^[0-9]+$/ && f[4] != "-") ? f[4] : "-"
    # metadata: prefer the working copy, fall back to the base
    if (which == "new" || !(name in type)) {
        type[name] = f[3]; show[name] = f[2]; bges[name] = bge; rarity[name] = rar
    }
    top = (rar == "E") ? "5**" : (rar == "M") ? "7**" : "6**"
    if (rank == top) {
        if (which == "old") old_max[name] += cnt; else new_max[name] += cnt
    }
    names[name] = 1
}

# Parse a Combos/ComboMastery line: "<level> | <name> [| <stones>]"
function parse_cm(line, which,    f, n, lvl, name, st) {
    n = split(line, f, "|")
    lvl = f[1]; gsub(/ /, "", lvl)
    # skip non-combo rows like "832850 | Mastery Stone" (CM levels are 0-5)
    if (lvl !~ /^[0-5]$/) return
    name = f[2]; sub(/^ +/, "", name); sub(/ +$/, "", name)
    st = (n >= 3) ? f[3] + 0 : 0
    if (which == "old") { old_cm[name] = lvl; old_st[name] = st }
    else                { new_cm[name] = lvl; new_st[name] = st }
    cmnames[name] = 1
}

# match on FILENAME rather than counting FNR == 1, so an empty file cannot shift the rest
FILENAME == ARGV[1] { parse_card($0, "old"); next }
FILENAME == ARGV[2] { parse_card($0, "new"); next }
FILENAME == ARGV[3] { parse_cm($0, "old"); next }
FILENAME == ARGV[4] { parse_cm($0, "new"); next }
# cards-w-id-and-rarity: "<id> <rarity> <name>"
FILENAME == ARGV[5] { id = $1; $1 = ""; $2 = ""; sub(/^ +/, ""); id_name[id] = $0; next }
# cards-w-meta: "<id> <show> <type> [<bge>]", used for the BGE of combos not in Decks/CARDS
FILENAME == ARGV[6] {
    if (!($1 in id_name) || $4 == "") next
    nm = id_name[$1]
    # a combo can share its name with an item; prefer the PC entry
    if (!(nm in meta_bge) || $3 == "PC") meta_bge[nm] = $4
    next
}

function bge_of(name) {
    if (name in bges && bges[name] != "-") return bges[name]
    if (name in meta_bge) return meta_bge[name]
    return "-"
}

function cm_str(name) {
    if (!(name in new_cm)) return "no CM"
    return "CM " new_cm[name] ((new_st[name] > 0) ? " (" new_st[name] " stones)" : "")
}

# Note a change for a card; group_report() later adds it to each of its BGEs
# (e.g. "disguised/musical" counts for both). Several changes to one card are merged.
function add_change(name, what) {
    changes[name] = (name in changes) ? changes[name] ", " what : what
}

function group_report(    nm, b, parts, k, n) {
    for (nm in changes) {
        b = bge_of(nm)
        if (b == "-") continue
        n = split(b, parts, "/")
        for (k = 1; k <= n; k++) {
            group_n[parts[k]]++
            group_items[parts[k]] = group_items[parts[k]] sprintf("\n      %-34s %s", nm, changes[nm])
        }
    }
}

function header(s) { printf "\n== %s ==\n", s }

END {
    # ---- totals ----
    for (nm in names) {
        if (type[nm] != "PC") continue
        if (old_max[nm] > 0) { o_pcs++; o_copies += old_max[nm] }
        if (new_max[nm] > 0) { n_pcs++; n_copies += new_max[nm] }
    }
    for (nm in cmnames) {
        if (nm in old_cm) { o_lvls += old_cm[nm]; if (old_cm[nm] == 5) o_cm5++; o_st += old_st[nm] }
        if (nm in new_cm) { n_lvls += new_cm[nm]; if (new_cm[nm] == 5) n_cm5++; n_st += new_st[nm] }
    }
    printf "Changes since %s\n", base
    header("Totals (before -> after)")
    printf "  maxed PCs (distinct):  %4d -> %4d  (%+d)\n", o_pcs, n_pcs, n_pcs - o_pcs
    printf "  maxed PC copies:       %4d -> %4d  (%+d)\n", o_copies, n_copies, n_copies - o_copies
    printf "  CM levels (sum):       %4d -> %4d  (%+d)\n", o_lvls, n_lvls, n_lvls - o_lvls
    printf "  CM 5 combos:           %4d -> %4d  (%+d)\n", o_cm5, n_cm5, n_cm5 - o_cm5
    printf "  mastery stones (sum):  %4d -> %4d  (%+d)\n", o_st, n_st, n_st - o_st

    # ---- newly maxed cards ----
    header("Newly maxed PCs")
    cnt = 0
    for (nm in names) {
        if (new_max[nm] > 0 && old_max[nm] == 0 && type[nm] == "PC") {
            printf "  %-34s %-6s %-20s x%d  %s\n", nm, show[nm], bges[nm], new_max[nm], cm_str(nm) | "sort"
            add_change(nm, "newly maxed PC")
            cnt++
        }
    }
    close("sort")
    if (!cnt) print "  (none)"

    header("Newly maxed items / chars")
    cnt = 0
    for (nm in names) {
        if (new_max[nm] > 0 && old_max[nm] == 0 && type[nm] != "PC") {
            printf "  %-34s %-6s %-5s %-20s x%d\n", nm, show[nm], type[nm], bges[nm], new_max[nm] | "sort"
            add_change(nm, "newly maxed " type[nm])
            cnt++
        }
    }
    close("sort")
    if (!cnt) print "  (none)"

    if (show_extra == "true") {
        header("PCs with more maxed copies")
        cnt = 0
        for (nm in names) {
            if (type[nm] == "PC" && old_max[nm] > 0 && new_max[nm] > old_max[nm]) {
                printf "  %-34s %-6s %-20s x%d -> x%d  %s\n", nm, show[nm], bges[nm], old_max[nm], new_max[nm], cm_str(nm) | "sort"
                cnt++
            }
        }
        close("sort")
        if (!cnt) print "  (none)"
    }

    # ---- CM changes ----
    header("CM level changes")
    cnt = 0
    for (nm in cmnames) {
        ol = (nm in old_cm) ? old_cm[nm] : -1
        nl = (nm in new_cm) ? new_cm[nm] : -1
        if (nl > ol) {
            printf "  %s -> %s  %-34s %-20s%s\n", (ol < 0 ? "-" : ol), nl, nm, bge_of(nm), \
                (new_max[nm] > 0 ? "  maxed x" new_max[nm] : "") | "sort -k3,3nr -k1,1n"
            # a brand-new combo at CM 0 is not notable on its own
            if (nl > 0) add_change(nm, "CM " (ol < 0 ? "-" : ol) " -> " nl)
            cnt++
        } else if (nl >= 0 && ol >= 0 && nl < ol) {
            printf "  %s -> %s  %-34s (went DOWN?)\n", ol, nl, nm | "sort -k3,3nr -k1,1n"
            cnt++
        }
    }
    close("sort -k3,3nr -k1,1n")
    if (!cnt) print "  (none)"

    # ---- BGE groups ----
    header("BGE groups with >= " min_group " changed cards")
    group_report()
    cnt = 0
    # sort the groups by size, biggest first
    for (g in group_n) if (group_n[g] >= min_group) { order[++cnt] = g }
    for (i = 1; i <= cnt; i++)
        for (j = i + 1; j <= cnt; j++)
            if (group_n[order[j]] > group_n[order[i]] || \
                (group_n[order[j]] == group_n[order[i]] && order[j] < order[i])) {
                t = order[i]; order[i] = order[j]; order[j] = t
            }
    for (i = 1; i <= cnt; i++) {
        g = order[i]
        printf "  %s (%d)%s\n", g, group_n[g], group_items[g]
    }
    if (!cnt) print "  (none)"
}
' "$tmp/old-cards" Decks/CARDS "$tmp/old-cm" Combos/ComboMastery \
    "$(test -f cards-w-id-and-rarity && echo cards-w-id-and-rarity || echo /dev/null)" \
    "$(test -f cards-w-meta && echo cards-w-meta || echo /dev/null)"
