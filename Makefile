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
	mkdir -p o
	time ./gen-cm > o/ComboMasteryLevels
	./gen-cm-tokens | sort -rn > o/ComboMasteryTokens
	./gen-cm-combined > Combos/ComboMastery

cm: cards deck gen_cm

d:
	./diff-report.sh
diff:
	git diff Decks/CARDS | grep ^\\+

clean:
	rm	-rf o/
