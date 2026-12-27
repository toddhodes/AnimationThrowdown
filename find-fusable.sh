#!/usr/bin/env bash
#
# List PCs in Decks/CARDS with enough unfused copies to quad-fuse into a ** card.
#
# Fusing 2 of a tier makes 1 of the next: 2 singles (levels 1-6) make a *, and 2 *s make a **.
# So a quad needs 4 singles, 2 singles + 1 *, or 2 *s: singles + 2 * stars >= 4.
# Copies already at ** but not yet maxed are past quading; they are shown as "to level".
#
# Output, in Decks/CARDS column order:
#   <name> <show> <type> <bge> <power at max>  quads N (have ...)  [to level ...]  maxed xN  CM ...
#
# usage: ./find-fusable.sh [-a]
#   -a   include items and chars, not just PCs
#

all_types=false
while getopts "a" opt; do
    case $opt in
        a) all_types=true ;;
        *) echo "usage: $0 [-a]" >&2; exit 1 ;;
    esac
done

cd "$(dirname "$0")" || exit 1

LC_ALL=C awk -v all_types="$all_types" '
# cards-w-id-and-rarity: "<id> <rarity> <name>"
FILENAME == ARGV[1] {
    id = $1; id_rar[id] = substr("CRELM", $2, 1)
    $1 = ""; $2 = ""; sub(/^ +/, ""); id_name[id] = $0; next
}
# cards-w-power: "<id> <level> <power>", the max power of cards with no maxed copy yet
FILENAME == ARGV[2] {
    if (!($1 in id_name)) next
    k = id_name[$1] SUBSEP id_rar[$1]
    if ($3 + 0 > dbpow[k] + 0) dbpow[k] = $3 + 0
    next
}
# Combos/ComboMastery: "<level> | <name> [| <stones>]"
FILENAME == ARGV[3] {
    n = split($0, f, "|")
    lvl = f[1]; gsub(/ /, "", lvl)
    if (lvl !~ /^[0-5]$/) next
    nm = f[2]; sub(/^ +/, "", nm); sub(/ +$/, "", nm)
    cm[nm] = lvl; st[nm] = (n >= 3) ? f[3] + 0 : 0
    next
}
# Decks/CARDS: "<count> <rarity> <name>: <rank> <show> <type> [<bge>] [<power>] [- skills]"
FILENAME == ARGV[4] {
    cnt = $1 + 0; rar = $2
    rest = $0
    sub(/^ *[0-9]+ [A-Z] /, "", rest)
    if (!match(rest, /: [0-9]+\**( |$)/)) next
    nm = substr(rest, 1, RSTART - 1)
    split(substr(rest, RSTART + 2), f, " ")
    rank = f[1]
    bge = (f[4] != "" && f[4] !~ /^[0-9]+$/ && f[4] != "-") ? f[4] : "-"
    pw = (bge != "-") ? f[5] : f[4]
    # key by name and rarity: an E and an L card of the same name do not fuse together
    k = nm SUBSEP rar
    keys[k] = 1; name[k] = nm; rarity[k] = rar
    show[k] = f[2]; type[k] = f[3]; bges[k] = bge
    top = (rar == "E") ? "5**" : (rar == "M") ? "7**" : "6**"
    if (rank == top) {
        maxed[k] += cnt
        if (pw ~ /^[0-9]+$/) maxpow[k] = pw + 0
    } else if (rank ~ /\*\*$/) {
        dbl[k] = dbl[k] (dbl[k] == "" ? "" : " ") cnt "x" rank
    } else {
        units[k] += (rank ~ /\*$/) ? 2 * cnt : cnt
        have[k] = have[k] (have[k] == "" ? "" : " ") cnt "x" rank
    }
    next
}

END {
    for (k in keys) {
        if (all_types != "true" && type[k] != "PC") continue
        q = int(units[k] / 4)
        if (q < 1) continue
        p = (k in maxpow) ? maxpow[k] : (k in dbpow) ? dbpow[k] : "?"
        nm = name[k]
        cms = (nm in cm) ? "CM " cm[nm] (st[nm] > 0 ? " (" st[nm] " stones)" : "") : (type[k] == "PC" ? "no CM" : "")
        # hidden leading quad count is the sort key: most quads first, then by name
        printf "%d\t  %s %-34s %-6s %-5s %-20s %3s  quads %d (have %s)%s  maxed x%d  %s\n", q, rarity[k], nm, \
            show[k], type[k], bges[k], p, q, have[k], (dbl[k] != "" ? "  to level " dbl[k] : ""), maxed[k], cms
        found++
    }
    if (!found) print "0\t  (none)"
}
' "$(test -f o/cards-w-id-and-rarity && echo o/cards-w-id-and-rarity || echo /dev/null)" \
  "$(test -f o/cards-w-power && echo o/cards-w-power || echo /dev/null)" \
  Combos/ComboMastery Decks/CARDS \
  | sort -t "$(printf '\t')" -k1,1nr -k2 | cut -f2-
