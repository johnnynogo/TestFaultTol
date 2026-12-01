# Testing and Fault Tolerance (01RKZYG) — Laboratory 6 (short version)
## Software-Based Self-Test and Functional Fault Simulation: exercises and command cheat sheet

> **What this is:** the exercises of Lab 6 without the explanations, plus a summary of the scripts and commands. The full guide (`lab6_guide.html`) explains every step, the reasons behind it and the theory: use it the first time, or whenever something here is not clear.  
> **Working directory:** `~/lab6` (clone of `cad-polito-it/cvw`, tag `tft_lab-2026-27`) · all outputs in `~/lab6/run` · **Tools:** Questa (`vsim`), Design Compiler, Z01X (`zoix`), RISC-V GNU toolchain  
> **Self-check:** Moodle quiz *Lab 6 - Software-based self-test*, one section per part.

---

## 1. Cheat sheet

### 1.1 Set-up (every new terminal: the last two lines)

```console
$ git clone --depth 1 --branch tft_lab-2026-27 https://github.com/cad-polito-it/cvw ~/lab6
$ cd ~/lab6 && unzip ~/Downloads/lab6.zip
$ export PATH=/opt/riscv-2023.10.18/bin:$PATH
$ latest() { ls -d run/$1/*/ | tail -1; }      # latest questa/rtl, questa/gate, zoix
```

### 1.2 Scripts

| What | How |
|---|---|
| Synthesis (once) | `bash run_synthesis.sh --check` · `bash run_synthesis.sh > synth.log 2>&1 &` → `gate/syn_polito_rv32e/`, reports in `run/synth/<time>/reports/` |
| Build a program | `bash compile_sbst.sh` (skeleton `main.S`) · `bash compile_sbst.sh MAIN=add_test.S` → `sbst/sbst.{elf,hex,objdump,sections,symbols,map}` |
| RTL simulation | `bash run_rtl_nogui.sh` · `bash run_rtl_gui.sh` |
| Gate-level simulation (stimulus of Z01X) | `bash run_gate_nogui.sh` · `bash run_gate_gui.sh` |
| Your Questa commands before the run | `... --do-file inject.do` (never used as stimulus of Z01X) |
| Fault simulation | `bash run_zoix_fsim.sh` (ALU) · `bash run_zoix_fsim.sh --faults zoix/faults_shifter.sff` |
| Clean | `python3 bin/run_cvw.py clean` (keeps sources and netlist) |

Files of a simulation run (`$(latest questa/rtl)` or `questa/gate`): `stores.log` (time ps, address, data, mask), `register_writes.log`, `core.evcd` (gate only). The program passes when it writes 1 to `tohost` (`0x80040000`): `CVW PASS: exit=0 cycles=<n>`.

### 1.3 Programs and tables (`sbst/`)

| File | Content |
|---|---|
| `add_test.S` + `add_vectors.inc` | for each pair: `lw`, `lw`, `add`, `sw` |
| `shift_test.S` + `shift_vectors.inc` | for each pair (value, amount): `sll`, `srl`, `sra`, three stores |
| `addsub_test.S` + `addsub_vectors.inc` | E2: a table for `add`, a table for `sub` |
| `vectors/*.inc` | ready tables: `add_handpicked`, `add_random16`, `shift_sweep`, `shift_2x6`, `shift_random16` |

In a table: `.word A, B` per pair; `.equ OBSERVE, n` with 1 = store each result, 2 = no store, 0 = XOR signature, 3 = rotate-left-by-one then XOR, 4 = sum signature.

### 1.4 Z01X (`run/zoix/<time>/`)

| File | What to read |
|---|---|
| `zoix_logic.log` | `VCD stimulus completed with 0 mismatches` |
| `fault_simulation.log` | last lines: `Total Faults`, classes, `Test Coverage`, columns Prime and Total |
| `sim.rpt` | one line per prime fault: `<...> class 0\|1 {PORT "pin"}`; equivalent faults below it with `--` |
| `cvw_coverage_hierarchical.sff` | per scope: total, ND, DD (with % of the total) |

Fault list: `NA [0,1] { PORT "wallypipelinedcore_gate.<scope>.**" }`. Strobes: `zoix/strobe.sv`, every 10 ns, AHB outputs. Classes: DD detected, ND not detected, PD possibly detected, UU/UT/UB untestable.

### 1.5 Questa and the netlist

| What | Command |
|---|---|
| Stuck-at on a signal for the whole run | `force -freeze {/cvw_tb/dut/ieu/dp/alu/Sum[24]} 0` (in a do-file) |
| Zoom (Transcript) | `wave zoom range 2895ns 3235ns` |
| Cell that drives a port bit | `awk '/^module alu__363949_DW01_add_4 /,/^endmodule/' gate/syn_polito_rv32e/wallypipelinedcore.sv \| grep "(SUM\[24\])"` |
| Sections, symbols, disassembly | `riscv64-unknown-elf-readelf -W -S\|-s sbst/sbst.elf` · `less sbst/sbst.objdump` |

---

## 2. Exercises

**Part 0.** Clone, extract `lab6.zip`, set `PATH`, start the synthesis in the background.

**Part A.** From `sbst/link.ld`: limits of `instrram` and `dataram`; region of `.TEST_RODATA` and `.TEST_DATA`, and why. Build the skeleton; with `readelf`: start and size of both sections, `__TEST_DATA_START`/`_END`, `tohost`.

**Part B.** From `crt0.S`, `sbst_boot.S`, `main.S`, `vectors.S`: chain of calls to `main` and back; why all registers are written with 0; what an illegal instruction does; the value written to `tohost`. Check with `sbst.objdump`; run the skeleton on the RTL (cycles).

**Part C.** Compute the ten sums of `add_vectors.inc` and the address of the first one. Build `add_test.S`, run on the RTL, read `stores.log` (what is the first store?). Five pairs instead of ten: cycles per pair, formula, 37 pairs. In the waveform (third pair, 2895–3235 ns): transfers on the bus and their kind, the discarded fetch, the register write of the sum, address and data of the store, `alu/Sum` during the `sw`.

**Part D.** After the synthesis: area, modules `alu`, `shifter`, `regfile`. Gate-level run of `add_test.S`: cycles, `diff` of the stores with the RTL; ports in `core.evcd`.

**Part E.** Predict, then inject one at a time with `--do-file`: `alu/Sum[31]` sa0, `alu/Sum[24]` sa0, `alu/Shift[5]` sa0, `alu/Shift[5]` sa1. Outcome (PASS, FAIL, stop), stores that change. Follow `Sum[24]` sa0 in the waveform on the netlist.

**Part F.** Fault-free gate-level run, then Z01X on the ALU: mismatches, faults Prime and Total, coverage. Find the cells of `SUM[31]`, `SUM[24]`, `Y[5]` and the class of the four faults in `sim.rpt`. Why do the faults of the shifter appear under another cell?

**Part G.** Hierarchical report: adder and shifter. Strobes: only addresses and control, only data. The skeleton: how much of the adder, and why.

**Part H.** `shift_test.S` with `shift_sweep`, `shift_2x6`, `shift_random16`: cycles and coverage of the shifter (`--faults zoix/faults_shifter.sff`). With the random table, `OBSERVE` = 1, 2, 0, 3: cycles and coverage; why no store detects nothing, why XOR loses what the rotation keeps. Your table: at least 97 % with at most 20 pairs.

**Optional.** E1: ATPG of the adder with TestMAX (constraints and masks as in Lab 2), `bin/stil2vectors.py`, coverage against random pairs; without constraints. E2: carry-in free, `--addsub`, `addsub_test.S`. E3: March test of the register file (`faults_regfile.sff`). E4: the whole core (`faults_core.sff`). E5: the digits of your student ID.
