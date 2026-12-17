# UART 16550A UVM Verification IP (VIP)

A modular, reusable **UVM 1.2 Verification IP** built in SystemVerilog for full-duplex verification of a **UART 16550A** core (`all_mod`) in **AMD Xilinx Vivado 2026.1 (XSim)**.

## Verification Sign-Off Summary

| Metric | Result |
| :--- | :--- |
| **Regression Status** | **13/13 Suites Passed (`TC_01`–`TC_15`)** |
| **UVM Errors / Fatals / Warnings** | **0 / 0 / 0** |
| **SVA Protocol Failures** | **0** |
| **Scoreboard Checks** | **86 TX, 106 RX, 9 Register Checks (`0` mismatches)** |
| **Functional Coverage** | **100.00%** across all 4 covergroups (**21,112** samples) |
| **Total Simulation Time** | `498.5 µs` (single-pass regression in Vivado XSim) |

---

## VIP Architecture

The testbench decouples the parallel host register interface from the asynchronous serial interface using two independent UVM agents, a self-checking reference-model scoreboard, an automated functional coverage collector, and externally bound SystemVerilog Assertions (SVA) so the RTL remains untouched.

```mermaid
flowchart LR
    subgraph ENV [uart_env]
        direction TB
        HAGT[uart_host_agent<br/>Sequencer + Driver + Monitor]
        SAGT[uart_serial_agent<br/>Sequencer + Driver + Monitor]
        SCB[uart_scoreboard<br/>Golden Reference Model]
        COV[uart_cov<br/>4 Covergroups + Auto Report]
        CFG[uart_cfg<br/>Shared Config Object]

        HAGT -- host_imp --> SCB
        SAGT -- tx_imp / rx_imp --> SCB
        HAGT -- host_imp --> COV
        SAGT -- tx_imp / rx_imp --> COV
    end

    VIF[uart_if<br/>Virtual Interface]
    DUT[all_mod<br/>UART 16550A DUT]
    SVA[uart_sva<br/>External Bind]

    HAGT <--> VIF
    SAGT <--> VIF
    VIF <--> DUT
    SVA -. bind .-> DUT
```

### Key Architectural Decisions
* **Dual-Agent Full-Duplex Verification:** Separate `uart_host_agent` (parallel register bus) and `uart_serial_agent` (asynchronous TX/RX wire-level BFM with programmable parity error, framing error, and false-start glitch injection).
* **Non-Intrusive SVA Binding:** `uart_sva` is bound externally via `bind all_mod uart_sva u_sva (.*);` in `tb_top.sv` to check reset idle states, X/Z propagation, `wr`/`rd` mutual exclusion, and TX glitch immunity without modifying RTL.
* **Mid-Frame Reset Synchronization:** The scoreboard exposes `reset_model()` to cleanly flush in-flight expected queues during mid-frame hardware resets (`TC_02`) and verify clean post-reset recovery.
* **License-Independent Reporting:** Standard SystemVerilog `.get_inst_coverage()`, UVM 1.2 `uvm_default_report_server` error deltas, and `$fopen`/`$fdisplay` automatically generate `reports/coverage_report.txt` and `reports/regression_report.txt` without requiring paid `xcrg` licenses.

---

## Test Plan & Regression Results (`uart_full_reg_test`)

| Test ID | Verification Scenario | Errors | Status |
| :--- | :--- | :---: | :---: |
| `TC_01` | Power-on reset defaults (`LSR=0x60`, `LCR=0x00`, `SCR=0x00`, `TX=1`) | 0 | **PASS** |
| `TC_02` | Mid-frame hardware reset assertion & clean post-reset recovery | 0 | **PASS** |
| `TC_03` | Register R/W sweep (`SCR`, `IER`, `MCR`, `IIR`, `MSR`) & read-only `LSR` protection | 0 | **PASS** |
| `TC_04` | DLAB aliasing (`DLL`/`DLM` vs. `THR`/`RHR`/`IER`) | 0 | **PASS** |
| `TC_05-07` | Exhaustive 40-mode framing sweep (`5/6/7/8-bit` × `1/1.5-2 stop` × `N/O/E/M/S` parity) & baud divisors | 0 | **PASS** |
| `TC_08` | 16-byte TX & RX FIFO full burst transfer and drain | 0 | **PASS** |
| `TC_09` | Simultaneous full-duplex TX/RX traffic | 0 | **PASS** |
| `TC_10` | `FCR` soft-reset TX/RX FIFO flush | 0 | **PASS** |
| `TC_11` | Parity error (`PE`) injection across Odd, Even, Mark, and Space modes | 0 | **PASS** |
| `TC_12` | Framing error (`FE`) injection on corrupted stop bit & recovery | 0 | **PASS** |
| `TC_13` | RX FIFO overrun error (`OE`) via 17 consecutive unread frames | 0 | **PASS** |
| `TC_14` | TX break control (`LCR[6]`) & RX false-start glitch rejection | 0 | **PASS** |
| `TC_15` | Constrained-random full-duplex stress (20 randomized framing/divisor/data transfers) | 0 | **PASS** |

---

## Functional Coverage Closure

| Covergroup | Scope | Samples | Coverage |
| :--- | :--- | :---: | :---: |
| `cg_cfg` | Word length, stop bits, parity modes, baud divisors, and 40-mode cross (`cx_frame`) | 86 | **100.00%** |
| `cg_data` | TX/RX corner patterns (`0x00`, all-ones, `0x55`, `0xAA`, others) & `cx_wls_tx` (16 bins) | 197 | **100.00%** |
| `cg_reg` | Full 8-register address space × R/W × `DLAB` cross (`cx_reg`) | 20,734 | **100.00%** |
| `cg_err_fifo` | `PE`, `FE`, `OE`, TX break, TX/RX FIFO resets, and burst depths (`1`, `2–15`, `16`) | 95 | **100.00%** |
| **OVERALL** | **Total VIP Functional Coverage** | **21,112** | **100.00%** |

> **Coverage Closure Note (`cg_data`):** Initial regression hit `87.50%` on `cg_data` (`50%` on `cx_wls_tx`) because 5/6/7-bit frames mask upper bits on the wire, making literal 8-bit values like `0xFF` or `0xAA` physically unreachable in narrower modes. Rather than masking the cross with `ignore_bins`, `uart_cov` normalizes sampled bytes against `cfg.data_mask()` into protocol-relative corner patterns (`P_ZERO`, `P_ONES`, `P_ALT55`, `P_ALTAA`), closing all 16/16 bins genuinely on the wire.

---

## Verification Evidence

* **Full UVM Simulation Log:** [`reports/simulate.log`](reports/simulate.log)
* **Auto-Generated Sign-Off Tables:** [`reports/coverage_report.txt`](reports/coverage_report.txt) | [`reports/regression_report.txt`](reports/regression_report.txt)

### Functional Coverage Sign-Off (100.00% Across All 4 Covergroups)
![UART 16550A Functional Coverage Report](assets/tcl_signoff_2_functional_coverage_report_2026-12-17.png)

### Regression Pass/Fail Summary (13/13 Suites Passed, 0 Errors)
![UART 16550A Regression Report](assets/tcl_signoff_3_regression_report_2026-12-17.png)

<details>
<summary><b>Click to view Full UVM Execution Log, Report Summary &amp; Elaborated RTL Schematic</b></summary>

#### UVM 1.2 Test Execution (`TC_01`–`TC_15`)
![UVM Test Execution Log](assets/tcl_signoff_1_uvm_report_2026-12-17.png)

#### Final UVM Report Summary (`UVM_ERROR: 0`, `UVM_FATAL: 0`, `498.5 µs`)
![UVM Report Summary](assets/tcl_signoff_4_2026-12-17.png)

#### Elaborated RTL Schematic (`all_mod` — 118 Cells, 25 I/O Ports, 193 Nets)
![UART 16550A Elaborated RTL Schematic](assets/rtl_schematic_2026-12-17.png)

</details>

---

## How to Run (Vivado XSim)

1. Create a Vivado project and add `rtl/uart_16550a.sv` under **Design Sources**.
2. Add all files from `vip/` and `tb/` under **Simulation Sources** (ensure `.vh` files are set to **Verilog Header** and `tb_top` is set as simulation top).
3. In **Simulation Settings**:
   * **Compilation (`xsim.compile.xvlog.more_options`):** `-L uvm`
   * **Elaboration (`xsim.elaborate.xelab.more_options`):** `-L uvm`
4. Click **Run Behavioral Simulation**, then execute `run all` in the Tcl Console.
5. Inspect the Tcl log or the auto-generated `coverage_report.txt` and `regression_report.txt` in `<project>.sim/sim_1/behav/xsim/`.
