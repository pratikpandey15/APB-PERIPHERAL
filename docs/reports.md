# Verification, Linting & Synthesis Reports

All results below were executed directly against the repository RTL and testbench using **Icarus Verilog 11.0**, **Verilator 5.006**, and **Yosys 0.23**.

---

## 1. Bugs & Tool Findings Caught and Fixed During Development

| # | Tool | Finding | Root Cause & Fix |
|---|------|---------|------------------|
| 1 | Yosys 0.23 | `ERROR: Latch inferred for signal apb_write_ctrl.\idx` | Module-scope `integer idx` was only assigned inside a conditional `if (...) for (idx = ...)` inside `always_comb`. Converted to an unconditional `for` loop assigning `reg_wr_en_o[idx] = wr_permitted && !is_w1c_reg_i && (reg_idx_i == REG_IDX_W'(idx))`, eliminating the inferred latch completely. |
| 2 | Verilator 5.006 | `%Warning-UNUSEDPARAM: IDX_INT_EN` in `apb_addr_decoder.sv` | Unused localparam left in address decoder. Removed for zero-warning `-Wall` lint sign-off. |
| 3 | Icarus Verilog 11.0 | Enum ternary assignment cast error in `apb_slave_if.sv` & `always_comb` constant-select warning in `apb_reg_bank.sv` | Replaced ternary enum assignment with explicit `if/else` and converted `w1c_clear_mask` to a continuous `assign`, yielding zero compile warnings across all tools. |

---

## 2. Simulation Results (Icarus Verilog 11.0)

### 2.1 Default Configuration (`ADDR_WIDTH=12, DATA_WIDTH=32, NUM_REGS=8, WAIT_STATES=0, EN_PROT_CHECK=1`)

**Command:**
```bash
make sim
```

**Observed Output:**
```text
====================================================================
  AMBA APB4 PERIPHERAL CONTROLLER - VERIFICATION SUITE
  Params: ADDR_W=12 DATA_W=32 NUM_REGS=8 WAIT_STATES=0 PROT=1
====================================================================
[TEST 01] Reset state & default register values...
[TEST 02] Directed full-word Read/Write across all DATA registers...
[TEST 03] APB4 Byte-Strobe (PSTRB) lane masking tests...
[TEST 04] Back-to-back zero-idle transactions (W->W, W->R, R->R, R->W)...
[TEST 05] Invalid address tests (Out-of-Range & Unaligned)...
[TEST 06] Read-Only register write protection (STATUS, PERIPH_ID)...
[TEST 07] APB4 PPROT protection enforcement (INSN, PRIV_ONLY, SEC_ONLY)...
[TEST 08] Interrupt controller & W1C semantics...
[TEST 09] Programmable wait-state tests (0, 1, 2, 3, 5 cycles)...
[TEST 10] Reset during IDLE, SETUP, and stalled ACCESS wait state...
[TEST 11] Constrained-random stress test (200 transactions vs golden model)...

====================================================================
                APB4 FUNCTIONAL COVERAGE REPORT
====================================================================
  Total Transactions : 279 (Reads=123, Writes=156)
  [Registers]        All 8 registers hit (RD & WR on all 8 slots)
  [PSTRB Patterns]   zero=8  1-byte=45  halfword=20  full=28  sparse=55
  [PPROT Modes]      priv=238  unpriv=9  non-sec=15  insn=17
  [Wait States]      0w=104  1w=117  2w=18  3w=37  4+w=3
  [Back-to-Back]     R->R=1  R->W=1  W->R=6  W->W=1
  [Error Responses]  align=5  oob=28  ro_wr=32  prot=22
  [Reset Scenarios]  idle=1  setup=1  access=2
--------------------------------------------------------------------
  OVERALL FUNCTIONAL COVERAGE : 41 / 41 bins (100.0%)
====================================================================

====================================================================
                    SIMULATION SUMMARY
====================================================================
  Scoreboard Checks  : 369 total | 369 PASSED | 0 FAILED
  Protocol Assertions: 1144 checks | 0 VIOLATIONS
  RESULT             : *** ALL TESTS PASSED ***
====================================================================
```

### 2.2 Parameterized Regression (`WAIT_STATES=2, NUM_REGS=16`)

**Command:**
```bash
make sim_param
```

**Observed Summary:**
- **Scoreboard Checks:** `394 total | 394 PASSED | 0 FAILED`
- **Protocol Assertions:** `1696 checks | 0 VIOLATIONS`
- **Functional Coverage:** `55 / 57 bins (96.5%)` — the only 2 unhit bins are `0w` and `1w`, which are structurally unreachable when static `WAIT_STATES = 2`.

---

## 3. Verilator Lint Report (Verilator 5.006)

**Command:**
```bash
make lint
```

**Result:**
- Exit code `0` — **0 errors, 0 warnings** under `-Wall` across all 7 RTL modules.

---

## 4. Yosys Synthesis Report (Yosys 0.23)

**Command:**
```bash
make synth
```

### Structural Verification (`check -assert`)
- **Combinational loops:** `0`
- **Inferred latches:** `0`
- **Undriven nets:** `0`
- **Result:** `PASS`

### Per-Module Cell Breakdown (Generic Standard-Cell Technology Mapping)

| Module | Total Cells | Sequential Flip-Flops | Notes |
|--------|------------:|----------------------:|-------|
| `apb_slave_if` | 42 | 5 (`$_DFF_PN0_`) | 5-bit wait-state counter; FSM state collapsed during optimization |
| `apb_addr_decoder` | 22 | 0 | Pure combinational alignment & range decode |
| `apb_write_ctrl` | 35 | 0 | Pure combinational `PPROT` + one-hot write decode |
| `apb_resp_gen` | 8 | 0 | Minimal `PREADY`/`PSLVERR` gating |
| `apb_reg_bank` | 190 | 126 (`122 $_DFFE_PN0P_`, `1 $_DFFE_PN1P_`, `3 $_DFF_PN0_`) | Exact register storage (3×32-bit DATA + 7-bit CTRL + 3-bit INT_EN + 3-bit INT_STATUS + 1-bit LAST_ERR + 8-bit TXN_CNT + 8-bit ERR_CNT = 126 FFs) |
| `apb_rdata_mux` | 528 | 0 | 8:1 × 32-bit read mux + error/idle zero-masking |
| `apb_peripheral_top` | 2 (glue) | 0 | Interconnect gating |
| **Total Hierarchy** | **827** | **131 Flip-Flops** | **696 combinational gates + 131 DFFs, 0 latches** |

### Synthesis Warnings & Explanations
1. `Warning: Replacing memory \data_regs_q with list of registers. See rtl/apb_reg_bank.sv:106`
   - **Explanation:** Expected and desirable. Because `data_regs_q` is an asynchronous-reset, byte-enabled APB register file (not a synchronous SRAM macro), Yosys expands the array into discrete flip-flops and prunes unused slots (`0..3` and `NUM_REGS-1`) during `opt`.
2. `ABC: Warning: The network is combinational (run "fraig" or "fraig_sweep").`
   - **Explanation:** Standard informational notice from Berkeley ABC when optimizing combinational submodules (`apb_addr_decoder`, `apb_write_ctrl`, `apb_resp_gen`, `apb_rdata_mux`). Safe and benign.
