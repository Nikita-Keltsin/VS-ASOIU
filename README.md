# WAM-16 Console: процессорное ядро для игры «Ударь крота»

Курсовая работа по дисциплине «Вычислительные средства АСОИУ».
Ядро на Verilog выполняет сортировку выбором, управление стиральной машиной и игру Whack-a-Mole.
**Выполнил:** Кельцин Н.М., группа ИУ5-51Б, 2026

Вариант получен скриптом из [методички](https://github.com/Nikita-Keltsin/VS_ASOIU_2026/blob/main/Курсовая%20работа/variants.md) (2026, ИУ5-51Б, № 6):

| Оценка | Задание | Что сделано |
|---|---|---|
| «3» | № 15 «Сортировка выбором» | `sw/sort_manual.bin` — машинный код вручную, `tb/tb_sort.v` |
| «4» | ассемблер + утилита № 23 «Стиральная машина» | `tools/assembler.py`, `sw/sort.asm` (сверка с машкодом), `sw/wash.asm` |
| «5» | № 9 «Whack-a-Mole», инструкция `TIMER_TICK` | банк таймеров, `TIMER_TICK`, `RND`, `sw/mole.asm` |

## Материалы для защиты

- [Презентация (PPTX)](docs/Защита%20WAM-16.pptx)
- [Расчётно-пояснительная записка (PDF)](docs/РПЗ%20WAM-16.pdf)

## Сборка из чистой копии

Понадобятся Git, Make, Python 3 и Icarus Verilog с командой `vvp`.
На macOS установите инструменты командной строки Xcode и выполните `brew install icarus-verilog`.
В Debian и Ubuntu выполните `sudo apt install git make python3 iverilog`.

```bash
git clone https://github.com/Nikita-Keltsin/VS-ASOIU.git
cd VS-ASOIU
make test
make mole
```

Команды ниже выполняются в каталоге с Makefile. Тесты запускаются без графического интерфейса.
Для игры и управления стиральной машиной нужен интерактивный терминал.

```bash
make city                        # та же игра в оформлении «Неон-Сити: Облава»
make wash                        # утилита «Стиральная машина»
```

**Управление в игре:** клетки поля 4×4 — клавиши `1 2 3 4 / Q W E R / A S D F / Z X C V`
(работает и в русской раскладке); пробел — новая игра; `Esc` или `Ctrl+C` — выход.
**Тема «Неон-Сити»** (`make city` или `run_console.py mole --theme city`): поле 4×4 — окна
небоскрёба на фоне ночного города, кроты — бандиты в окнах, очки — награда в $, уровни — районы
города. Меняется только отрисовка в `tb/tb_console.v` (параметр `THEME`), процессор и программа
те же. Нужен терминал с 256 цветами (Terminal.app, iTerm2).
**Стиральная машина:** пробел — старт/пауза, `M` — программа, `P` — стоп, `Esc` — выход.

## Прошивки

Команда `make asm` собирает четыре программы и сверяет сортировку с ручным машинным кодом.

| Программа | Исходник | Образ ROM | Образ RAM |
|---|---|---|---|
| Сортировка | [sort.asm](sw/sort.asm) | [sort.hex](build/sort.hex) | [sort_data.hex](build/sort_data.hex) |
| Проверка системы команд | [isa_test.asm](sw/isa_test.asm) | [isa_test.hex](build/isa_test.hex) | [isa_test_data.hex](build/isa_test_data.hex) |
| Стиральная машина | [wash.asm](sw/wash.asm) | [wash.hex](build/wash.hex) | [wash_data.hex](build/wash_data.hex) |
| «Ударь крота» | [mole.asm](sw/mole.asm) | [mole.hex](build/mole.hex) | [mole_data.hex](build/mole_data.hex) |

Двоичные образы и листинги также лежат в `build/`. Ручная прошивка сортировки хранится в [sw/sort_manual.bin](sw/sort_manual.bin).
Для построения графиков в `tools/vcd2png.py` требуется matplotlib.

## Что где лежит

| Каталог / файл | Содержимое |
|---|---|
| `rtl/` | Verilog: `alu.v`, `register_file.v`, `program_counter.v`, `control_unit.v` (FSM), `instr_rom.v`, `data_ram.v`, `mmio.v`, `timer_bank.v`, `memory_top.v`, `seg7_decoder.v`, `lfsr.v`, `cpu_core.v`, `soc_top.v`, `defines.vh` |
| `tools/assembler.py` | двухпроходный ассемблер (метки, `.equ`, выражения, `.data/.word/.space/.ascii`, псевдоинструкции, сверка `--compare`) |
| `tools/test_assembler.py` | 23 модульных теста ассемблера |
| `tools/run_console.py` | интерактивный мост «клавиатура ↔ симулятор» |
| `tools/test_console.py` | 15 сценарных тестов игры и стиральной машины |
| `tools/vcd2png.py` | построение временных диаграмм для отчёта |
| `sw/` | `sort_manual.bin`, `sort.asm`, `wash.asm`, `mole.asm`, `isa_test.asm` |
| `tb/` | `tb_sort.v`, `tb_isa.v` (автотесты), `tb_console.v` (лицевая панель) |
| `build/` | собранные прошивки (`*.hex`, `*.bin`) и листинги (`*.lst`) |
| `synth/` | скрипты и отчёты Yosys / nextpnr |
| `docs/` | [шесть листов draw.io](docs/schemes/WAM-16.drawio), схемы PNG, логи тестов и настройки GTKWave |

## Команды

| Команда | Что делает |
|---|---|
| `make asm` | ассемблирует все программы и сверяет `sort.asm` с ручным машинным кодом |
| `make test` | тесты ассемблера + сортировка (29 массивов × 2 прошивки) + тест ISA + сценарные тесты |
| `make mole` / `make city` / `make wash` | интерактивный запуск (`city` — тема «Неон-Сити»); `python3 tools/run_console.py mole --fps 30` — быстрее |
| `make stress` | 6000 кадров игры автопилотом без задержек |
| `make synth` | синтез (нужен `yosys`/`nextpnr-ice40` или `pip install yowasp-yosys yowasp-nextpnr-ice40`) |
| `make lint` | Icarus `-Wall` и Verilator `-Wall`: защёлки, разрядности, множественные драйверы |
| `make waves` / `make waves-isa` | GTKWave с готовым набором сигналов: сортировка / TIMER_TICK (`brew install --cask gtkwave`) |

## Архитектура кратко

* Команда 32 бита: `[31:24] OPCODE | [23:20] RD | [19:16] RS | [15:12] RT | [15:0] IMM16`.
* 16 регистров по 16 бит, R0 = 0, R14 = SP, R15 = LR. Флаги Z, N, C, V. Многотактное ядро (FSM).
* Гарвардская архитектура: ROM 512×32, RAM 256×16 (0x0000–0x00FF), MMIO 0xFF00–0xFF0F,
  банк таймеров кротов 0xFF10–0xFF1F.
* Кастомные инструкции: `TIMER_TICK rd` — в такте EXEC уменьшает все ненулевые таймеры из 16
  и возвращает маску истёкших; `RND rd` — аппаратный 16-битный LFSR.
* Синтез (iCE40 HX8K): 1612 LUT4, 667 триггеров, 5 BRAM, Fmax = 67,45 МГц.

## Проверка результатов

Команда `make test` выполняет 132 проверки. В их число входят 23 теста ассемблера, 29 массивов на каждой из двух прошивок сортировки, 36 проверок ISA и 15 сценариев приложений. Отдельно ассемблер сверяет все 23 слова сортировки с ручным кодом. Сохранены [протокол тестов](docs/proof/test.log) и [прогон 6000 кадров](docs/proof/stress.log). Проверка Verilator выполняется при наличии программы. Данные синтеза приведены по сохранённым отчётам из `synth/`.

В `sw/isa_test.asm` значения таймеров 0, 5 и 15 до первого тика равны 1, 3 и 1. После тика они равны 0, 2 и 0. В R3 поступает маска 0x8001. Команда занимает четыре такта (FETCH, DECODE, EXEC, WB). Само обновление выполняется за один такт EXEC.

## Схемы проекта

Исходник [WAM-16.drawio](docs/schemes/WAM-16.drawio) содержит редактируемые блоки и связи. Откройте его в diagrams.net. Листы доступны отдельно для просмотра на GitHub.

[Структура SoC](docs/schemes/soc.png) · [Автомат управления](docs/schemes/fsm.png) · [Стиральная машина](docs/schemes/wash.png) · [Цикл игры](docs/schemes/game.png) · [Обмен с терминалом](docs/schemes/bridge.png) · [Банк таймеров](docs/schemes/timer.png)

![Структура системы](docs/schemes/soc.png)
