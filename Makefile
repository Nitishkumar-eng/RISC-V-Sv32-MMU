IVERILOG ?= iverilog
VVP ?= vvp
SIZES ?= 1 3 4 8 16
.PHONY: check measure clean
check: measure
	diff -u reports/results.txt build/results.txt
	diff -u reports/sample.csv build/sample.csv
	diff -u reports/wave.svg build/wave.svg

measure:
	@mkdir -p build
	@: > build/results.txt
	@set -eu; for n in $(SIZES); do \
	  python3 tb/model.py $$n; \
	  $(IVERILOG) -g2012 -s test -Ptest.N=$$n -o build/test rtl/sv32_mmu.sv tb/test.sv; \
	  option=; if [ $$n = 8 ]; then option=+trace; fi; \
	  $(VVP) build/test $$option >build/sim$$n.log || { cat build/sim$$n.log; exit 1; }; \
	  grep -E '^PASS|^reuse_requests' build/sim$$n.log >>build/results.txt; \
	  yosys -ql build/synth$$n.log -p "read_verilog -sv rtl/sv32_mmu.sv; chparam -set ENTRIES $$n sv32_mmu; synth -noabc -top sv32_mmu; check -assert; stat"; \
	  awk '/Number of cells:/ {n=$$NF} END {if(!n)exit 1;print "generic_cells=" n}' build/synth$$n.log >>build/results.txt; \
	done
	@cat build/results.txt
	python3 tb/wave.py

clean:
	rm -rf build
