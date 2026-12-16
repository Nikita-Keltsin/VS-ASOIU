# =============================================================================
# Makefile — сборка и проверка курсовой работы «WAM-16 Console»
#   make test    — все автоматические тесты (ассемблер, сортировка, ISA, сценарии)
#   make mole    — игра «Whack-a-Mole» (оценка «5»), нужен терминал
#   make city    — та же игра в оформлении «Неон-Сити: Облава»
#   make wash    — утилита «Стиральная машина» (оценка «4»)
#   make stress  — стресс-тест игры автопилотом (6000 кадров)
#   make synth   — синтез Yosys (+ Fmax через nextpnr, если установлен)
#   make lint    — проверка RTL: Icarus -Wall и Verilator -Wall (latch, width)
#   make waves   — временные диаграммы сортировки в GTKWave (waves-isa — TIMER_TICK)
# =============================================================================
PY      ?= python3
IVERILOG = iverilog -g2005 -Wall -I rtl
RTL      = $(wildcard rtl/*.v)
B        = build

.PHONY: all asm test asm-test lint sort isa scenarios mole city wash stress synth waves waves-isa clean

all: test

$(B):
	mkdir -p $(B)

# ---------------------------------------------------------------- ассемблер
asm: $(B)
	$(PY) tools/assembler.py sw/sort.asm     -o $(B)/sort --compare sw/sort_manual.bin
	$(PY) tools/assembler.py sw/isa_test.asm -o $(B)/isa_test
	$(PY) tools/assembler.py sw/wash.asm     -o $(B)/wash
	$(PY) tools/assembler.py sw/mole.asm     -o $(B)/mole

asm-test:
	$(PY) -m unittest tools/test_assembler.py

lint:
	@$(IVERILOG) -o /dev/null $(RTL) && echo "Icarus Verilog -Wall: 0 предупреждений"
	@if command -v verilator > /dev/null; then \
	    verilator --lint-only -Wall -Irtl --top-module soc_top $(RTL) && \
	    echo "Verilator -Wall: 0 предупреждений (нет LATCH, WIDTH, MULTIDRIVEN)"; \
	else echo "Verilator не установлен (brew install verilator) — пропуск"; fi

# ---------------------------------------------------------------- симуляция
sort: asm
	@echo "--- Сортировка выбором: ручной машинный код (оценка 3) ---"
	$(IVERILOG) -o $(B)/tb_sort_manual.vvp -P tb_sort.ROM_FILE=\"sw/sort_manual.bin\" \
	    -P tb_sort.ROM_BIN=1 -P tb_sort.VCD_FILE=\"$(B)/tb_sort.vcd\" tb/tb_sort.v $(RTL)
	vvp -n $(B)/tb_sort_manual.vvp
	@echo "--- Сортировка выбором: код из ассемблера (оценка 4) ---"
	$(IVERILOG) -o $(B)/tb_sort_asm.vvp -P tb_sort.ROM_FILE=\"$(B)/sort.hex\" \
	    -P tb_sort.ROM_BIN=0 -P tb_sort.VCD_FILE=\"$(B)/tb_sort_asm.vcd\" tb/tb_sort.v $(RTL)
	vvp -n $(B)/tb_sort_asm.vvp

isa: asm
	$(IVERILOG) -o $(B)/tb_isa.vvp tb/tb_isa.v $(RTL)
	vvp -n $(B)/tb_isa.vvp

scenarios: asm
	$(PY) -m unittest -v tools/test_console.py

test: lint asm-test sort isa scenarios

# ---------------------------------------------------------------- приложения
mole:
	$(PY) tools/run_console.py mole

city:
	$(PY) tools/run_console.py mole --theme city

wash:
	$(PY) tools/run_console.py wash

stress:
	$(PY) tools/run_console.py mole --autoplay --fps 0 --frames 6000 --quiet < /dev/null

# ---------------------------------------------------------------- синтез
YOSYS   ?= $(shell command -v yosys || command -v yowasp-yosys)
NEXTPNR ?= $(shell command -v nextpnr-ice40 || command -v yowasp-nextpnr-ice40)

synth: asm
	cd synth && $(YOSYS) -q -l yosys_generic.log -s synth_generic.ys
	cd synth && $(YOSYS) -q -l yosys_ice40.log -s synth_ice40.ys
	@if [ -n "$(NEXTPNR)" ]; then cd synth && $(NEXTPNR) --hx8k --package ct256 \
	    --json soc_ice40.json --freq 50 --seed 1 --report nextpnr_report.json \
	    -l nextpnr.log > /dev/null 2>&1; grep -A6 "Device utilisation" nextpnr.log; \
	    grep -i "max frequency" nextpnr.log | tail -1; fi

waves: sort
	gtkwave $(B)/tb_sort.vcd docs/gtkwave/sort.gtkw &

waves-isa: isa
	gtkwave $(B)/tb_isa.vcd docs/gtkwave/isa.gtkw &

clean:
	rm -rf $(B)/*.vvp $(B)/*.vcd $(B)/*.jsonl synth/*.json
