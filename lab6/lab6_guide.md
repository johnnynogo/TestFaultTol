# Testing and Fault Tolerance (01RKZYG) — Laboratory 6
## Software-Based Self-Test and Functional Fault Simulation

> **Course:** 01RKZYG – Testing and Fault Tolerance, Politecnico di Torino  
> **Working directory:** `~/lab6`, a clone of the CVW repository · every run writes into `~/lab6/run`  
> **Tools:** Siemens Questa (`vsim`), as in Labs 1 and 5; Synopsys Design Compiler (`dc_shell`), as in Lab 3; Synopsys Z01X (`zoix`), new; the RISC-V GNU toolchain (`riscv64-unknown-elf-*`)  
> **Structure:** two sessions. Session 1: Parts 0–E. Session 2: Parts F–H. The exercises of Section 5 are optional

---

## 1. Objectives and Prerequisites

### 1.1 Why this lab

In Labs 2–5 the processor of a chip would have been tested like any other logic block: scan chains, ATPG patterns or an LBIST, all through test hardware added to the design. A processor can also **test itself**: it runs a program written to activate faults in its own units and to make their effects visible. This is **software-based self-test (SBST)**, a kind of functional test. It needs no test hardware, it runs at the speed of the chip, and it can be repeated in the field, for example at every power-on of a car's control unit.

Three questions come with it:

1. **How does an instruction test a fault?** The fault must be activated by the values the program produces, and its effect must reach a point that somebody observes.
2. **How good is a test program?** For a structural test the ATPG gives the coverage. For a program you need a **functional fault simulator**: it runs the program on the gate-level netlist once for each fault. Here you use Synopsys Z01X.
3. **How do you write a better one?** By choosing the operands, by making the results observable, and by checking that the test fits in the time available.

The processor of this lab is **CORE-V Wally (CVW)**, an open-source RISC-V core developed by Harvey Mudd College and the OpenHW Foundation, configured as a small RV32I core. You will clone it, synthesize it, write small test programs in assembly, run them on the RTL and on the netlist, inject faults by hand, and finally grade and improve the programs with Z01X.

### 1.2 What you will be able to do at the end of this lab

1. **Read** a linker script and an ELF file (`readelf`, `objdump`): where the code, the test data and the results of a test program live.
2. **Explain** the start-up code of a bare-metal test program and how it reports PASS or FAIL.
3. **Write** a data-driven test program (a loop over a table of operands) and **compute** its test length in clock cycles.
4. **Read** the processor bus in a waveform: instruction fetches, loads and stores, address and data phases.
5. **Predict**, for a stuck-at fault, whether a program detects it on the bus, makes the test fail, or misses it; **check** with a fault injected by hand.
6. **Run** a functional fault simulation with Z01X and **read** its results: fault classes, prime and total faults, coverage by block; **validate** it against cases you know.
7. **Improve** a test program for a unit: operands, observability of the results (a store per result or a signature), test length.

### 1.3 Theory you must have clear (lecture slides)

| Concept used in this lab | Where it is in the course material |
|---|---|
| Functional test: two definitions; black-box test of a module | *07 – Functional test*, slides 3–17 |
| SBST: principle, how a test program works, test architecture, key aspects (memories, activation, result collection) | *07*, slides 22–37 |
| Test program generation: manual methods, unit-oriented methods, adder and multiplier, ATPG patterns turned into instructions | *07*, slides 38–47 |
| In-field test, test at start-up and during operation, functionally untestable faults | *07*, slides 75–84 |
| A test program for the adder from ATPG vectors; test of an ALU with a signature and its duration | *Exercises – Functional test*, #2 and #3 |
| Stuck-at faults, equivalent faults and collapsing | *03 – The stuck-at fault model* (Lab 1) |
| Fault simulation, fault classes, test and fault coverage | *04 – ATPG* (Lab 2) |
| Signatures and aliasing | *10 – LFSRs*, slides 35–57 (Lab 5) |

**Prerequisites:** from Lab 1, `force` in Questa; from Lab 3, what Design Compiler does with an RTL description; from Lab 5, signatures and aliasing; for the optional exercise E1, your TestMAX command files of Lab 2 (`atpg_c6288.tcl` and the masks and constraints of Parts B and C). The RISC-V instructions used in this lab are in the Appendix.

---

## 2. Files and Workspace Provided

### 2.1 The repository

The core and every script of the lab are in a public Git repository: the branch `tft_lab` of `cad-polito-it/cvw`, a copy of CVW to which the course has only **added** files. You clone the version of this year (the tag `tft_lab-2026-27`), so that everybody works on the same files. The Nangate45 cell library cannot be published on GitHub: it comes from Moodle, in `lab6.zip`, together with this guide.

```text
~/lab6/
├── src/ config/                CVW: RTL and configurations (do not edit)
├── config/derivlist_polito.txt the core of the course: syn_polito_rv32e
├── testbench/cvw_tb.sv         testbench: the core and a memory on its bus
├── testbench/waves.tcl         the waveform window (signals and groups)
├── sbst/                       test programs: start-up, linker script, Makefile, the programs of the lab
│   └── vectors/                ready tables of operands
├── zoix/                       Z01X: fault lists (.sff), strobes (strobe.sv), fault simulation script (fsim.fmsh)
├── synthDC/scripts/            Design Compiler script of the course
├── atpg/                       optional exercise E1 (TestMAX)
├── lib/                        Nangate45 files, from lab6.zip
├── gate/                       the netlist, written by the synthesis
├── run/                        every result, in a folder per run (created by the scripts)
├── bin/run_cvw.py              the launcher behind the scripts
└── *.sh                        the scripts of §2.4
```

### 2.2 The core

`syn_polito_rv32e` is CVW configured as small as possible for this lab (`config/derivlist_polito.txt`):

| Feature | Value | Why |
|---|---|---|
| Instruction set | RV32I + Zicsr: 32-bit integer instructions, no multiply/divide, no compressed instructions | every instruction you need for the tests, nothing more |
| Pipeline | five stages: fetch, decode, execute, memory, writeback | as in the computer architecture courses |
| Memory interface | one AHB-Lite bus for instructions and data, no cache; 32-bit data, 34-bit address | everything the core does is visible on its bus |
| Reset vector | `0x80000000` | where the program starts |
| Register file | 31 registers of 32 bits, built from latches | |
| Memory protection (PMP) | none | half of the faults of the core would be there, and no program of this lab reaches them |

Synthesis keeps the hierarchy of the core: the ALU (`ieu/dp/alu`) with its adder and shifter, and the register file (`ieu/dp/regf`) are separate modules in the netlist, so you can name them in fault lists and find them in reports.

### 2.3 The testbench

`testbench/cvw_tb.sv` contains one core, RTL or gate-level, and a memory model on its bus that answers every access in the same cycle. It loads the program, releases the reset, and writes three things in the folder of the run:

| File | Content |
|---|---|
| `stores.log` | one line per **store** on the bus: time (ps), address, data, byte mask |
| `register_writes.log` | one line per clock cycle in which a register is written: time, register, value |
| `core.evcd` | gate level only: the values on every port of the core, cycle by cycle (extended VCD), for Z01X |

The program ends by writing a word to the **mailbox** `tohost` (address `0x80040000`): the value 1 means PASS. The testbench then prints `CVW PASS: exit=0 cycles=<n>`. Any other value prints `CVW FAIL`. It also stops the simulation with an error if the core accesses an address outside the memory, or after 100 000 cycles (`CVW TIMEOUT`).

### 2.4 Scripts

| Script | What it does | Why |
|---|---|---|
| `bash run_synthesis.sh [--check]` | Design Compiler: maps the core to Nangate45, writes `gate/syn_polito_rv32e/` (netlist, cell models, reports in `run/synth/<time>/`) | the fault simulation needs the netlist; `--check` only checks tools and library |
| `bash compile_sbst.sh [MAIN=<file>.S]` | assembles and links the start-up code and the main program (default `main.S`) | writes `sbst/sbst.elf` and the memory image `sbst/sbst.hex`, plus `sbst.objdump`, `sbst.sections`, `sbst.symbols`, `sbst.map` |
| `bash run_rtl_nogui.sh` · `bash run_rtl_gui.sh` | Questa on the RTL, without or with the waveform window | does the program do what you expect? |
| `bash run_gate_nogui.sh` · `bash run_gate_gui.sh` | Questa on the netlist; the batch run also writes `core.evcd` | the stimulus for Z01X |
| `... --do-file <file>` | executes your Questa commands before the run (e.g. `force`) | Part E; a run with a do-file never becomes the stimulus of Z01X |
| `bash run_zoix_fsim.sh [--faults <file>.sff]` | Z01X on the last fault-free gate-level run: compile, replay, fault simulation, report; default fault list `zoix/faults.sff` (the ALU) | how many faults the program detects |
| `python3 bin/run_cvw.py clean` | deletes `run/` and the compiled program; keeps sources and netlist | free disk space |

Every run creates its own folder `run/<tool>/<date-time>/`, so nothing is overwritten. The scripts also refuse to use results that are older than their sources: if you edit a program and forget to recompile, or run Z01X on a stale gate-level run, they stop with a message that says what to run first (§4.5).

### 2.5 Z01X: functional fault simulation

Z01X runs in three steps, all started by `run_zoix_fsim.sh` in a new folder `run/zoix/<date-time>/` (*Z01X Manufacturing Assurance User Guide*):

| Step | Command | What it does |
|---|---|---|
| Compile | `zoix` with the netlist, the cell models and `strobe.sv`; `+delay_mode_fault` | builds the simulator `zoix.sim`; combinational cells with zero delay, flip-flops with unit delay |
| Replay | `zoix.sim +vcd+file+stimulus.evcd +vcd+dut+... +vcd+verify` | applies the inputs recorded in the eVCD to the core and checks that its outputs are the recorded ones. Must end with **0 mismatches**: otherwise Z01X does not simulate the circuit you simulated in Questa |
| Fault simulation | `fmsh -load fsim.fmsh` | reads the fault list (`.sff`), simulates the good and the faulty machines together, and compares them at every **strobe** |

Then `fault_report` writes the results. In the run folder:

* `fault_simulation.log` ends with the summary: number of faults and coverage, in two columns, **Prime** and **Total**;
* `sim.rpt` lists every fault with its class;
* `cvw_coverage_hierarchical.sff` gives the same results block by block.

The **fault list** is a Standard Fault Format file. `zoix/faults.sff` contains:

```text
FaultGenerate
{
    NA [0,1] { PORT "wallypipelinedcore_gate.ieu.dp.alu.**" }
}
```

which means: stuck-at-0 and stuck-at-1 (`[0,1]`) on every cell pin (`PORT`) below the ALU instance (`**`), initially Not Attempted (`NA`). `zoix/` also has `faults_adder.sff`, `faults_shifter.sff`, `faults_regfile.sff` and `faults_core.sff`.

The **strobes** are in `zoix/strobe.sv`: every 10 ns, 2 ns after each rising clock edge, Z01X compares the outputs of the core on the AHB bus (`HADDR`, `HWDATA`, `HWSTRB`, `HWRITE`, `HTRANS` and the other control signals). A fault is **detected** when a strobed output differs between the good and the faulty machine. Classes you will meet: **DD** (detected; Z01X then drops the fault from the simulation), **ND** (not detected), **PD** (possibly detected: the faulty value is unknown), and the untestable classes **UU** (unused), **UT** (tied to a constant), **UB** (blocked by a constant), which are excluded from the test coverage.

---

## 3. Guided Workflow

| Session | Part | Topic |
|---|---|---|
| 1 | 0 | Set-up |
| 1 | A | Where the program lives |
| 1 | B | From reset to `main` and back |
| 1 | C | A first test program |
| 1 | D | The same program on the netlist |
| 1 | E | Four faults by hand |
| 2 | F | Z01X: the same four faults, then all of them |
| 2 | G | Where the undetected faults are |
| 2 | H | A better test for the shifter |

**Self-assessment quiz.** On the course page on Moodle you find the quiz *Lab 6 - Software-based self-test*, with one section for each part of this guide. It is **not graded**: you can answer as many times as you want, and each answer comes with an explanation.

---

### Part 0 — Set-up

Download `lab6.zip` from the course page on Moodle (the cell library, this guide, and a spare netlist), then clone the repository and start the synthesis:

```console
$ cd ~
$ git clone --depth 1 --branch tft_lab-2026-27 https://github.com/cad-polito-it/cvw lab6
$ cd ~/lab6
$ unzip ~/Downloads/lab6.zip            # use the folder where your browser saved the file
$ export PATH=/opt/riscv-2023.10.18/bin:$PATH
$ latest() { ls -d run/$1/*/ | tail -1; }
$ bash run_synthesis.sh --check
$ bash run_synthesis.sh > synth.log 2>&1 &
```

* `--depth 1` downloads only the files of the tag, not the whole history of CVW.
* Git then prints a note about a *detached HEAD*: it is normal when you clone a tag (a fixed version, not a branch you work on), and you will not commit anything in this lab.
* `unzip` puts the Nangate files into `lib/`, where the synthesis looks for them.
* `export PATH=...` lets you call the RISC-V tools by name in this terminal. Do it again in every new terminal.
* `latest questa/rtl` prints the folder of the last RTL run, and the same for `questa/gate` and `zoix`. You will use it to open the files of a run.
* The synthesis runs in the background (`&`) and writes its output to `synth.log`. You need the netlist only from Part D, so go on with Parts A–C meanwhile.

**Checkpoint 0.** `--check` prints `File/tool preflight passed`; later, `tail -3 synth.log` ends with `Synthesis installed in .../gate/syn_polito_rv32e`. If the synthesis fails, ask the instructor; to go on, copy the spare netlist of the zip: `cp -r fallback/gate .`

---

### Part A — Where the program lives

A test program needs memory for three things: the code, the **test data** (constant operands, read only) and the **results** (written by the program, read by whoever checks the test). The **linker script** `sbst/link.ld` decides where each goes.

**Predict first.** Read the `MEMORY` and `SECTIONS` blocks of `sbst/link.ld`.

1. What are the first and the last address of the regions `instrram` and `dataram`?
2. In which region are the sections `.TEST_RODATA` and `.TEST_DATA`? Why does it make sense to put them there?

Now build the skeleton program (`main.S` and the start-up files) and look at what the linker did:

```console
$ bash compile_sbst.sh
$ riscv64-unknown-elf-readelf -W -S sbst/sbst.elf
$ riscv64-unknown-elf-readelf -W -s sbst/sbst.elf | grep -E "TEST_|tohost"
```

`readelf -S` lists the sections with their address and size; `readelf -s` lists the symbols. The build saves the same outputs in `sbst/sbst.sections` and `sbst/sbst.symbols`, and the memory map in `sbst/sbst.map`.

3. Start and size of `.TEST_RODATA` and `.TEST_DATA`.
4. Values of `__TEST_DATA_START` and `__TEST_DATA_END`. How are they related to the section `.TEST_DATA`, and what are they for?
5. Address of `tohost`. Which section is it in?

**Checkpoint A.** Your answers to questions 1 and 2 agree with the `readelf` output; `.TEST_DATA` starts at `0x80040010`.
*Quiz: section A.*

---

### Part B — From reset to `main` and back

Before the first test instruction runs, the **start-up code** (`sbst/crt0.S`) must put the processor in a known state; after the last one, somebody must learn whether the test passed.

**Predict first.** Read `sbst/crt0.S`, `sbst/sbst_boot.S`, `sbst/main.S` and `sbst/vectors.S`.

1. Write the chain of calls from the first instruction executed after reset to `main`, and what happens when `main` returns.
2. `_start` writes 0 into all 31 registers, although `main` does not read most of them. Why is that necessary for this lab? (Think of the gate-level simulation and of Z01X.)
3. What happens if the program executes an illegal instruction? (Look at `mtvec` and `vectors.S`.)
4. Which value does `_exit` write to `tohost` when `main` returns 0?

Check with the disassembly, then run the skeleton on the RTL:

```console
$ grep -E "<(_start|_sbst_boot|main|_exit)>" sbst/sbst.objdump
$ bash run_rtl_nogui.sh
$ head -5 $(latest questa/rtl)register_writes.log
```

5. Addresses of `_start`, `_sbst_boot` and `main`. Which one is the reset vector?
6. How many cycles does the skeleton take?

**Checkpoint B.** The simulation prints `CVW PASS: exit=0 cycles=316`; the first register writes are zeros, written by `_start`.
*Quiz: section B.*

---

### Part C — A first test program

This is the SBST of the slides (*07*, slides 24–28) in its simplest form: load two operands, add them, store the sum where the outside can see it. `sbst/add_test.S` does it for every pair of a table:

```asm
main:
    la   t0, add_vectors        # first pair of the table (.TEST_RODATA)
    la   t1, add_vectors_end
    la   t2, add_results        # first result (.TEST_DATA)
1:  beq  t0, t1, 2f             # end of the table?
    lw   a0, 0(t0)              # operand A
    lw   a1, 4(t0)              # operand B
    add  a2, a0, a1
    sw   a2, 0(t2)              # the sum goes on the bus
    addi t0, t0, 8
    addi t2, t2, 4
    j    1b
2:  li   a0, 0                  # return 0: PASS
    ret
```

The loop is fixed. The only file you edit is the table, `sbst/add_vectors.inc`: ten pairs of 32-bit words, `.word A, B`, plus the option `OBSERVE` that you will use in Part H.

**Predict first.** Open `sbst/add_vectors.inc`.

1. Compute the ten 32-bit sums. Mind the carries out of bit 31: they are lost.
2. At which address is the first sum stored? (`add_results` follows the data of `sbst_boot.S` in `.TEST_DATA`.)

```console
$ bash compile_sbst.sh MAIN=add_test.S
$ bash run_rtl_nogui.sh
$ cat $(latest questa/rtl)stores.log
```

3. Do the stored values agree with your sums? The first line of `stores.log` is not a sum: which instruction writes it?
4. Copy `sbst/add_vectors.inc` aside, delete the last five pairs, compile and run again; then restore the file and compile again. How many cycles does each pair add? Write the test length as a formula in the number of pairs *N*. How long is a test with 37 pairs?

**Predict first.** The loop has eight instructions, two loads and one store. On a processor with one instruction per cycle, how many cycles would an iteration take?

Look at one iteration in the waveform window:

```console
$ bash run_rtl_gui.sh
```

The window shows four groups of signals (`testbench/waves.tcl`): the AHB bus, the program counter in the fetch and in the execute stage (`PCE`), the inputs and outputs of the ALU, and the write port of the register file. In the Transcript window type `wave zoom range 2895ns 3235ns`: this is the iteration of the third pair, 0xFFFFFFFF + 0xFFFFFFFF.

5. A transfer starts in a cycle where `HTRANS` is 2. How many transfers does the bus carry in this iteration? How many are instruction fetches (addresses near `PCE`), loads (addresses in the table) and stores (`HWRITE` = 1)? One fetch reads an instruction that is never executed: which one, and why?
6. When does `regf/wd3` show 0xFFFFFFFE, and with which `regf/a3`? Which register is it?
7. The store: in which cycle does `HADDR` show its address, and in which one does `HWDATA` show the sum? Where is `HADDR` at that moment?
8. During the `sw`, what does `alu/Sum` contain? Keep this in mind for Part E.

**Checkpoint C.** Sums and addresses as you computed them; the test takes 274 + 33·N cycles (604 for ten pairs). In one iteration the bus carries 12 transfers in 33 cycles: instructions and data share the same bus, there is no cache, and each transfer occupies the bus for about three cycles. The data of a store follows its address by one cycle, while the next fetch already drives `HADDR`. Note that `register_writes.log` may show the same write for several cycles: the instruction waits in the writeback stage while the bus is busy.
*Quiz: section C.*

---

### Part D — The same program on the netlist

Fault simulation works on the netlist, not on the RTL. Check that the synthesis is over, then look at what it produced:

```console
$ tail -3 synth.log
$ grep "Total cell area" run/synth/*/reports/area.rep
$ grep -n "^module alu\|^module shifter\|^module regfile" gate/syn_polito_rv32e/wallypipelinedcore.sv
```

**Predict first.** Will the gate-level simulation of `add_test.S` write the same stores as the RTL? In the same number of cycles?

```console
$ bash run_gate_nogui.sh
$ diff $(ls -d run/questa/rtl/*/ | tail -1)stores.log $(latest questa/gate)stores.log
$ grep '\$var' $(latest questa/gate)core.evcd | head
```

1. Same cycles and same stores? Why is that expected here?
2. `core.evcd` contains the ports of the core. Which ones will Z01X **drive** from this file, and which ones will it **compare**?

**Checkpoint D.** `CVW PASS: exit=0 cycles=604`; `diff` prints nothing; `core.evcd` exists. The last fault-free gate-level run is the one Z01X will replay.
*Quiz: section D.*

---

### Part E — Four faults by hand

Before a tool grades thousands of faults, follow four of them yourself. Each is a stuck-at on a named signal of the ALU, forced for the whole simulation with the `force` command of Lab 1:

* `alu/Sum` is the output of the adder. Remember question C.8: in this core the adder also computes the address of every load and store.
* `alu/Shift` is the output of the shifter. The only shift in the program is the `slli` of `_exit`, which computes `(status << 1) | 1`.

**Predict first.** For each fault, does the program end with PASS, end with FAIL, or stop? Which stores change: none, only the data, the addresses?

| Fault | Your prediction |
|---|---|
| `alu/Sum[31]` stuck-at-0 | |
| `alu/Sum[24]` stuck-at-0 | |
| `alu/Shift[5]` stuck-at-0 | |
| `alu/Shift[5]` stuck-at-1 | |

Inject one fault at a time and compare the stores with the fault-free gate-level run of Part D:

```console
$ cp $(latest questa/gate)stores.log golden_stores.log
$ echo 'force -freeze {/cvw_tb/dut/ieu/dp/alu/Sum[31]} 0' > inject.do
$ bash run_gate_nogui.sh --do-file inject.do
$ diff golden_stores.log $(latest questa/gate)stores.log
```

The braces keep Tcl from reading `[31]` as a command. A run with a do-file is never used by Z01X, so these runs do not change Part F.

1. For each fault: outcome, number of stores that change, and what changes in them.
2. For `Sum[24]` stuck-at-0, which four sums are wrong, and why exactly those?
3. `Sum[24]` stuck-at-0: is the fault **detected**? By whom, if the program reports PASS?
4. `Shift[5]`: why do the two polarities give different results?

Now look at the second fault in the waveform, on the netlist:

```console
$ echo 'force -freeze {/cvw_tb/dut/ieu/dp/alu/Sum[24]} 0' > inject.do
$ bash run_gate_gui.sh --do-file inject.do
```

Zoom from 3145 ns to 3235 ns and follow bit 24 from `alu/Sum` to `regf/wd3` and to `HWDATA`.

**Checkpoint E.** `Sum[31]` stuck-at-0 stops the simulation at the first access (`Address outside configured RAM`); `Sum[24]` stuck-at-0 ends with PASS but four stored sums are wrong; `Shift[5]` stuck-at-0 changes nothing; `Shift[5]` stuck-at-1 ends with `CVW FAIL: exit mailbox=00000021`.
*Quiz: section E.*

---

### Part F — Z01X: the same four faults, then all of them

Z01X does what you did in Part E for every fault of a list at once (§2.5). Run it on the fault-free gate-level run of Part D, with the default fault list (the ALU):

```console
$ bash run_gate_nogui.sh
$ time bash run_zoix_fsim.sh
$ grep "VCD stimulus completed" $(latest zoix)zoix_logic.log
$ tail -25 $(latest zoix)fault_simulation.log
```

You rerun the gate-level simulation first because the last runs of Part E had a fault: Z01X needs a fault-free stimulus, and refuses a stale one.

1. Did the replay end with 0 mismatches? What would a mismatch mean?
2. How many faults are in the list, in the column Prime and in the column Total? What is the test coverage in each column?

**Predict first.** Which class will Z01X give to each of the four faults of Part E?

Z01X names faults by **cell pin**, not by signal. To find the four faults, look for the cells that drive the signals:

```console
$ N=gate/syn_polito_rv32e/wallypipelinedcore.sv
$ awk '/^module alu__363949_DW01_add_4 /,/^endmodule/' $N | grep "(SUM\[31\])\|(SUM\[24\])"
$ awk '/^module shifter__363949 /,/^endmodule/' $N | grep -B2 "(Y\[5\])"
```

`awk` prints only one module of the netlist: the first command the adder of the ALU (instance `add_1_root_add_50_2`), the second the shifter (instance `sh`). `grep` then finds the cells whose output is `SUM[31]` and `SUM[24]`, and `Y[5]` (the cell name is on the line, or just above it). Then search their output pins in the report (replace `Uxxx` with the cell names you found):

```console
$ grep -n "add_1_root_add_50_2.Uxxx.ZN\"\|add_1_root_add_50_2.Uxxx.Z\"" $(latest zoix)sim.rpt
$ grep -n -B3 "sh.Uxxx.ZN\"" $(latest zoix)sim.rpt
```

3. Class of each of the four faults. Do they agree with Part E?
4. The two faults of the shifter have no line of their own: they appear, with `--`, under a fault of another cell of the ALU. What does that mean? (*03*, fault collapsing, and the collapsing rules in the Z01X guide: the output of a cell with a single fanout.) What are the columns Prime and Total, then?
5. How long did the whole flow take? Which step takes most of the time?

**Checkpoint F.** 0 mismatches; the four classes agree with what you saw in Part E (DD, DD, ND, DD); the coverage of the ALU is around 40 %.
*Quiz: section F.*

---

### Part G — Where the undetected faults are

One coverage number hides where the test is weak. `cvw_coverage_hierarchical.sff` splits it by block: for each scope, the total number of faults, then how many are not detected (ND) and detected (DD), with their percentage of the total.

**Predict first.** The program of Part C only adds. Inside the ALU, which block will be tested best, and which worst?

```console
$ less $(latest zoix)cvw_coverage_hierarchical.sff
```

1. Faults and detected percentage of the adder (`add_1_root_add_50_2`) and of the shifter (`sh`).

**Predict first.** The strobes watch all the outputs of the bus. If they watched only the addresses and the control signals, which block would lose more? And if they watched only the written data?

Copy `zoix/strobe.sv` aside and delete the two lines with `HWDATA` and `HWSTRB`; run Z01X again (it replays the same gate-level run, which is still the last one). Then copy the original back and repeat, deleting instead the lines of `HADDR` and of the control signals (`HWRITE`, `HSIZE`, `HBURST`, `HPROT`, `HTRANS`, `HMASTLOCK`). Finally restore the file with `git checkout zoix/strobe.sv`.

2. Detected percentage of adder and shifter with all the strobes, with only addresses and control, with only the data. Explain the result of the shifter with only the addresses.

**Predict first.** The skeleton of Part B has no arithmetic instruction at all. How much of the adder will it detect?

Build the skeleton (`bash compile_sbst.sh`, without `MAIN`), run it on the netlist and grade it with Z01X.

3. Detected percentage of the adder for the skeleton. Explain it with question C.8.

**Checkpoint G.** With `add_test.S` the adder is mostly detected and the shifter almost not. With only the address and control strobes the shifter drops to zero, while the adder keeps about two thirds of its faults; with only the data strobes both lose little. The skeleton detects about two thirds of the adder too: through the addresses.
*Quiz: section G.*

---

### Part H — A better test for the shifter

Now target the weak block. `sbst/shift_test.S` applies `sll`, `srl` and `sra` to every pair (value, amount) of `sbst/shift_vectors.inc`, and stores the three results. Three tables are ready in `sbst/vectors/`:

| Table | Content |
|---|---|
| `shift_sweep.inc` | one value, 0x80000001, shifted by every amount from 0 to 31 (32 pairs) |
| `shift_2x6.inc` | two values, 0x80000001 and 0x7FFFFFFE, each shifted by 1, 2, 4, 8, 16, 31 (12 pairs) |
| `shift_random16.inc` | 16 random pairs |

**Predict first.** Order the three tables by the coverage of the shifter you expect. Which one looks most "systematic", and is that enough?

For each table:

```console
$ cp sbst/vectors/shift_sweep.inc sbst/shift_vectors.inc
$ bash compile_sbst.sh MAIN=shift_test.S
$ bash run_gate_nogui.sh
$ bash run_zoix_fsim.sh --faults zoix/faults_shifter.sff
$ grep -E "Total Faults|Test Coverage" $(latest zoix)fault_simulation.log
```

1. Cycles and prime test coverage of the shifter for each table. Was your order right? Why is the sweep of one value poor?

With the random table, change only the line `.equ OBSERVE, 1` of `sbst/shift_vectors.inc`:

| `OBSERVE` | What `shift_test.S` does with the three results |
|---|---|
| 1 | stores each one (as so far) |
| 2 | nothing: computes them and throws them away |
| 0 | XORs them into a signature, stored once at the end |
| 3 | rotates the signature left by one bit, then XORs: a MISR in software (Lab 5) |

**Predict first.** Order the four options by coverage, and by number of cycles.

2. Cycles and coverage for each option.
3. With `OBSERVE` = 2 the faults are still activated: why are they not detected?
4. Why does the plain XOR lose so many faults that the rotation recovers? Think of a stuck-at on one output bit of the shifter: in how many results is that bit wrong, and what does an even number of errors in the same bit do to an XOR?
5. What does the signature cost, and what does it save, compared with a store per result?

**Your turn.** Write a table of your own that reaches at least 97 % of the shifter with at most 20 pairs. There is no solution in this guide.

**Checkpoint H.** The random table beats both systematic ones; without stores the coverage collapses; the XOR signature loses many faults, the rotate-and-XOR signature none, at the price of about eight cycles per result.
*Quiz: section H.*

---

## 4. Wrap-up and Discussion

### 4.1 What you have seen

| Concept | Where |
|---|---|
| A test program needs code, read-only test data and results, each in its region | Part A |
| The start-up code makes the state known; the mailbox reports the verdict | Part B |
| Data-driven SBST: a fixed loop, a table of operands; test length from the number of pairs | Part C |
| One bus for instructions and data: a test instruction costs several cycles | Part C |
| Activation and propagation: a fault is detected only if the program produces the right values and makes the effect reach the bus | Parts E, G, H |
| "Detected" means seen by the observer of the strobes, not reported by the program | Part E |
| The same unit can serve the test infrastructure (addresses, exit code) | Parts E, G |
| Functional fault simulation: replay, good and faulty machines, strobes, classes | Part F |
| Validate a tool on cases you know before trusting its numbers | Part F |
| Prime and total faults: collapsing of equivalent faults | Part F |
| Observability: store, signature, nothing; aliasing of a weak signature | Part H |

### 4.2 Questions for discussion

1. SBST needs no test hardware. Which faults of a processor can it never reach? Think of the scan chains, the debug logic, the reset, and the memory protection removed from this core (*07*, slides 83–84).
2. Here the strobes watch the bus every cycle. On a real chip at the end of manufacturing, or in the field, who watches? What does that change in the way the program must report its results?
3. `sbst_boot.S` must preserve `sp`, `ra` and the callee-saved registers. Why does that matter for a test run during operation, between two tasks of an application?
4. The adder is easy to test because the program uses it all the time. Is that good news or bad news for the coverage of a unit that the application rarely uses?
5. The test of Part C does not compare its results with expected values. What would it take to make it self-checking, and what would it gain in the field?

### 4.3 Self-check: can you do it without a tool?

1. A loop takes 274 + 33·N cycles. How many pairs fit in a test of 2000 cycles?
2. Give two operands for which a stuck-at-0 on bit 7 of the sum is activated and propagated to the stored result.
3. A stuck-at-1 on bit 0 of the shifter output, and a program whose only shift is `slli a0, a0, 1` with `a0` = 0: which value reaches the mailbox?
4. Four results 0x01, 0x03, 0x05, 0x07 are compacted by XOR. A stuck-at-0 on bit 0 changes all four. Is the signature wrong? And with a rotation by one bit before each XOR, starting from 0?

### 4.4 Habits for the next labs

* Predict a result before reading it: in Part H the systematic tables looked better than the random one.
* Check a tool on a few faults you understand before trusting its percentages (Part F).
* A result that nobody observes is not a test.
* Disk space: each Z01X run keeps about 30 MB in `run/zoix/`. Delete the runs you no longer need, or use `python3 bin/run_cvw.py clean`.

### 4.5 Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `SBST sources or outputs changed. Run bash compile_sbst.sh first.` | you edited a file in `sbst/` after compiling | compile again (with the same `MAIN=`) |
| `Gate trace is stale. Recompile SBST and rerun the gate simulation.` | the program, the netlist or the testbench changed after the last gate-level run | `bash run_gate_nogui.sh`, then Z01X |
| `Missing file: .../latest_gate.json` | no fault-free gate-level run yet (runs with `--do-file` do not count) | `bash run_gate_nogui.sh` |
| `Missing file: .../lib/NangateOpenCellLibrary_typical.db` | the files of `lab6.zip` are not in `lib/` | extract `lab6.zip` in `~/lab6` |
| `riscv64-unknown-elf-readelf: command not found` | `PATH` not set in this terminal | `export PATH=/opt/riscv-2023.10.18/bin:$PATH` |
| `Address outside configured RAM` | the program (or a fault) produced an address outside the memory | check the addresses in your program; in Part E it is expected |
| `CVW TIMEOUT after 100000 cycles` | the program never writes `tohost`: an endless loop, or a `main` that never returns | return from `main`; never loop forever |
| Replay with mismatches | the eVCD does not come from this netlist | rerun the gate-level simulation, then Z01X |
| `Disk quota exceeded` | too many runs | delete old folders in `run/zoix/` and `run/questa/` |

---

## 5. Optional Exercises and Further Study

### E1 — ATPG patterns as instructions

Slide 45 of *07* suggests generating the test of the adder with an ATPG and turning each pattern into instructions. Do it with TestMAX:

1. Copy the module of the adder from the netlist: `awk '/^module alu__363949_DW01_add_4 /,/^endmodule/' gate/syn_polito_rv32e/wallypipelinedcore.sv > atpg/adder.v`.
2. Write `atpg/atpg_adder.tcl` from your `atpg_c6288.tcl` of Lab 2. The cell models are `../../gate/syn_polito_rv32e/techLib.v`. The adder is 33 bits wide, but look at how the ALU instantiates it: for an `add`, which inputs are fixed, and which output never reaches the result? Declare them as in Parts B and C of Lab 2. Run it with `cd atpg && ./tmax.sh atpg_adder.tcl`.
3. `python3 bin/stil2vectors.py atpg/run/adder.stil sbst/add_vectors.inc 16` writes the first 16 patterns as a table. Check the first pair by hand against the STIL file. Then compile `add_test.S`, run, and grade with `zoix/faults_adder.sff`.
4. Compare 16 ATPG pairs with as many random pairs, and with 37 random pairs (`sbst/vectors/add_random16.inc` is a start). What does the ATPG know that the random generator does not?
5. Remove the constraints and run the ATPG again. What happens to the coverage reported by TestMAX, and to the conversion?

### E2 — ADD and SUB

A `sub` drives the adder with `~rs2` and a carry-in of 1. Free the carry-in in the ATPG, convert with `stil2vectors.py --addsub` (patterns with carry-in 1 become `sub`s), and run `addsub_test.S`. Which faults do you recover, and which remain untestable with any program?

### E3 — A March test for the register file

The register file is a small memory. Write a program that applies a March-like sequence to the 31 registers (write a pattern, read it back through a store, write the complement, and so on), and grade it with `zoix/faults_regfile.sff`.

### E4 — The whole core

Grade your best program with `zoix/faults_core.sff` (about a minute). Which blocks stay below 5 %? Are their faults untested, or untestable in this system?

### E5 — Your student ID

The 2025 version of this lab started with a routine that splits a hexadecimal number into its digits. Write it for your student ID, store the digits in `digit_results` (in `.TEST_DATA`), and check `stores.log`.

---

## Appendix — RISC-V registers and instructions used in this lab

| Register | ABI name | Use |
|---|---|---|
| x0 | `zero` | always 0 |
| x1 | `ra` | return address |
| x2 | `sp` | stack pointer |
| x3 | `gp` | global pointer |
| x5–x7 | `t0`–`t2` | temporaries |
| x8–x9 | `s0`–`s1` | saved (callee) |
| x10–x17 | `a0`–`a7` | arguments, return value (`a0`) |
| x18–x27 | `s2`–`s11` | saved (callee) |
| x28–x31 | `t3`–`t6` | temporaries |

| Instruction | Meaning |
|---|---|
| `lw rd, off(rs1)` · `sw rs2, off(rs1)` | load / store a 32-bit word at `rs1 + off` (the adder of the ALU computes the address) |
| `add rd, rs1, rs2` · `sub` · `addi rd, rs1, imm` | sum, difference, sum with a constant |
| `sll` · `srl` · `sra rd, rs1, rs2` | shift left, right logical, right arithmetic by `rs2[4:0]` |
| `slli` · `srli rd, rs1, imm` | the same, by a constant |
| `and` · `or` · `xor` (and `andi`, `ori`, `xori`) | bitwise logic |
| `beq` · `bne rs1, rs2, label` | branch if equal / not equal |
| `j label` · `call f` · `ret` | jump; call a function (address in `ra`); return |
| `la rd, symbol` · `li rd, value` | load an address, load a constant (pseudo-instructions) |
| `.word v1, v2` · `.equ NAME, value` | data words; a constant for the assembler |
