#!/usr/bin/env bash
#
# Summarize the notable changes between a git ref (default HEAD) and the working copy of
# Decks/CARDS and Combos/ComboMastery, i.e. what changed since the last commit after a `make`.
#
# Reports:
#   - totals: distinct maxed PCs, maxed PC copies, CM levels, CM 5 combos (before -> after)
#   - PCs newly maxed (x0 -> x1) or with more maxed copies (x1 -> x5), with their CM level
#   - maxable PCs: unmaxed copies now add up to one more fusable maxed copy (4 base copies each)
#   - items / chars newly maxed or with more maxed copies
#   The PC and item/char sections follow the Decks/CARDS column order: name, show, type, BGE,
#   power at max.
#   - CM level changes, with BGE
#   - BGE groups: BGEs with >= N notable changes (newly maxed cards of any type, cards gaining
#     >= M maxed copies, CM bumps)
#
# "Maxed" means the top rank for the rarity: E 5**, L 6**, M 7**.
#
# usage: ./diff-report.sh [-n min-group-size] [-m min-copy-gain] [base-ref]
#   -n N   minimum number of changes for a BGE to show as a group (default 3)
#   -m M   minimum gain in maxed copies of a card for it to count toward a BGE group (default 2)
#

min_group=3
min_gain=2
while getopts "n:m:" opt; do
    case $opt in
        n) min_group=$OPTARG ;;
        m) min_gain=$OPTARG ;;
        *) echo "usage: $0 [-n min-group-size] [-m min-copy-gain] [base-ref]" >&2; exit 1 ;;
    esac
done
shift $((OPTIND - 1))
base=${1:-HEAD}

cd "$(dirname "$0")" || exit 1

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

git show "$base:Decks/CARDS" > "$tmp/old-cards" || exit 1
git show "$base:Combos/ComboMastery" > "$tmp/old-cm" || exit 1

LC_ALL=C awk -v min_group="$min_group" -v min_gain="$min_gain" -v base="$base" '
# Parse a Decks/CARDS line: "<count> <rarity> <name>: <rank> <show> <type> [<bge>] [<power>] [- skills]"
function parse_card(line, which,    cnt, rar, rest, after, f, n, name, rank, bge, top, pw) {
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
    pw = (bge != "-") ? f[5] : f[4]
    if (rank == top) {
        if (which == "old") old_max[name] += cnt; else new_max[name] += cnt
        # power at max, e.g. 116 for a top item, 128 for a top PC
        if (pw ~ /^[0-9]+$/ && pw + 0 > maxpow[name] + 0) maxpow[name] = pw + 0
    } else {
        # unmaxed copies, in base copies: fusing 2 of a tier makes 1 of the next, so a
        # plain copy is 1, a * copy 2, a ** copy 4, and a maxed card takes 4
        w = (rank ~ /\*\*$/) ? 4 : (rank ~ /\*$/) ? 2 : 1
        if (which == "old") old_units[name] += cnt * w; else new_units[name] += cnt * w
        if (which == "new") unmaxed[name] = unmaxed[name] (unmaxed[name] == "" ? "" : " ") cnt "x" rank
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
# o/cards-w-id-and-rarity: "<id> <rarity> <name>"
FILENAME == ARGV[5] {
    id = $1; id_rar[id] = substr("CRELM", $2, 1)
    $1 = ""; $2 = ""; sub(/^ +/, ""); id_name[id] = $0; next
}
# o/cards-w-meta: "<id> <show> <type> [<bge>]", used for the BGE of combos not in Decks/CARDS
FILENAME == ARGV[6] {
    if (!($1 in id_name) || $4 == "") next
    nm = id_name[$1]
    # a combo can share its name with an item; prefer the PC entry
    if (!(nm in meta_bge) || $3 == "PC") meta_bge[nm] = $4
    next
}
# o/cards-w-power: "<id> <level> <power>", the max power of cards with no maxed copy yet
FILENAME == ARGV[7] {
    if (!($1 in id_name)) next
    k = id_name[$1] SUBSEP id_rar[$1]
    if ($3 + 0 > dbpow[k] + 0) dbpow[k] = $3 + 0
    next
}

# power at max: from a maxed copy in Decks/CARDS, else the card data
function power_of(name,    k) {
    if (name in maxpow) return maxpow[name]
    k = name SUBSEP rarity[name]
    if (k in dbpow) return dbpow[k]
    return "?"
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
    # card sections: sorted by name, like Decks/CARDS
    bycard = "sort"
    # PCs and items/chars: most maxed copies first; the hidden leading count is the sort key, cut off after
    bycount = "sort -t \"\t\" -k1,1nr -k2 | cut -f2-"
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
    printf "  CM 5 combos:           %4d -> %4d  (%+d)\n", o_cm5, n_cm5, n_cm5 - o_cm5

    # ---- newly maxed cards ----
    # both newly maxed (x0 -> xN) and more maxed copies (x1 -> x8)
    header("PCs")
    cnt = 0
    for (nm in names) {
        if (type[nm] == "PC" && new_max[nm] > old_max[nm]) {
            printf "%d\t  %-34s %-6s %-5s %-20s %3s  x%d -> x%d  %s\n", new_max[nm], nm, show[nm], type[nm], bges[nm], power_of(nm), old_max[nm], new_max[nm], cm_str(nm) | bycount
            if (old_max[nm] == 0)
                add_change(nm, "newly maxed PC")
            else if (new_max[nm] - old_max[nm] >= min_gain + 0)
                add_change(nm, "maxed x" old_max[nm] " -> x" new_max[nm])
            cnt++
        }
    }
    close(bycount)
    if (!cnt) print "  (none)"

    # PCs with enough unmaxed copies to fuse one more maxed copy than before
    header("Maxable PCs")
    cnt = 0
    for (nm in names) {
        if (type[nm] != "PC") continue
        om = int(old_units[nm] / 4); nmx = int(new_units[nm] / 4)
        if (nmx > om) {
            printf "  %-34s %-6s %-5s %-20s %3s  can max %d (have %s)  maxed x%d  %s\n", nm, show[nm], type[nm], bges[nm], power_of(nm), nmx, \
                unmaxed[nm], new_max[nm], cm_str(nm) | bycard
            add_change(nm, "maxable x" nmx)
            cnt++
        }
    }
    close(bycard)
    if (!cnt) print "  (none)"

    header("Items/Chars")
    cnt = 0
    for (nm in names) {
        if (type[nm] != "PC" && new_max[nm] > old_max[nm]) {
            printf "%d\t  %-34s %-6s %-5s %-20s %3s  x%d -> x%d\n", new_max[nm], nm, show[nm], type[nm], bges[nm], power_of(nm), old_max[nm], new_max[nm] | bycount
            if (old_max[nm] == 0)
                add_change(nm, "newly maxed " type[nm])
            else if (new_max[nm] - old_max[nm] >= min_gain + 0)
                add_change(nm, "maxed x" old_max[nm] " -> x" new_max[nm])
            cnt++
        }
    }
    close(bycount)
    if (!cnt) print "  (none)"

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
    "$(test -f o/cards-w-id-and-rarity && echo o/cards-w-id-and-rarity || echo /dev/null)" \
    "$(test -f o/cards-w-meta && echo o/cards-w-meta || echo /dev/null)" \
    "$(test -f o/cards-w-power && echo o/cards-w-power || echo /dev/null)"
