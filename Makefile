.PHONY: all cards deck gen_cards gen_cm cm clean d
export TIMEFORMAT=.	%Rs real
export LC_ALL = C


all: cards deck gen_cards gen_cm

cards:
	time ./get-cards

deck:
	time ./get-deck

gen_cards:
	time ./gen-cards | sort | uniq -c > Decks/CARDS

gen_cm:
	time ./gen-cm > Combos/ComboMasteryLevels
	./gen-cm-tokens | sort -rn > Combos/ComboMasteryTokens
	./gen-cm-combined > Combos/ComboMastery

cm: cards deck gen_cm

d:
	./diff-report.sh
diff:
	git diff Decks/CARDS | grep ^\\+

clean:
	rm	-f cards-w-id-and-rarity cards-w-meta cards-w-power cards-w-skills units-w-levels ids-with-cm vars meta_vars power_vars skill_vars o-* Combos/ComboMasteryLevels Combos/ComboMasteryTokens
