# Verification Strategy & Waveform Analysis Guide

## 1. Verification Architecture

The self-checking verification environment (`tb/`) verifies functional correctness, protocol compliance, configurability, and edge-case resilience across three coordinated components:

1. **Master BFM & Scoreboard (`tb/tb_apb_peripheral.sv`)**
   - Cycle-accurate AMBA APB4 master driver supporting single transfers, zero-idle back-to-back chains (`apb_b2b_next`), configurable `PSTRB`/`PPROT`, and asynchronous mid-transaction reset injection.
   - Golden reference model mirroring `CTRL`, `STATUS` (`BUSY`, `LAST_ERR`, `TXN_CNT`, `ERR_CNT`), `INT_EN`, `INT_STATUS`, `DATA[]`, and `PERIPH_ID` cycle-for-cycle during randomized stress testing.
2. **Protocol Assertion Monitor (`tb/apb_protocol_assertions.sv`)**
   - Continuously checks AMBA APB4 invariants on every `PCLK` cycle (compatible with Icarus Verilog and Verilator, plus optional `FORMAL_SVA` concurrent properties).
3. **Functional Coverage Collector (`tb/apb_coverage.sv`)**
   - Tracks 41 distinct coverage bins (default 8-register config) across transaction directions, per-register RD/WR hits, `PSTRB` patterns, `PPROT` modes, wait-state depths, back-to-back transitions, error causes, and reset contexts.

---

## 2. Directed & Randomized Test Matrix

| Suite | Test Name | Key Scenarios Verified |
|------:|-----------|------------------------|
| 01 | Reset & Defaults | Post-reset `irq_o=0`, `pslverr=0`, `CTRL=0x01`, `PERIPH_ID=0xA4B0_0100`, `DATA0=0x0000_0000` |
| 02 | Directed Read/Write | Full-word write and readback across all general-purpose `DATA` registers |
| 03 | Byte Strobes (`PSTRB`) | Individual bytes (`0001`, `0010`, `0100`, `1000`), halfwords (`0011`, `1100`), sparse (`1010`), and zero-strobe no-op (`0000`) |
| 04 | Back-to-Back Transfers | Zero-idle `W→W`, `W→R`, `R→R`, `R→W` sequences verifying zero bubble cycles and immediate write-to-read visibility |
| 05 | Invalid Addresses | Out-of-range reads/writes, unaligned offsets (`+1`, `+2`), `PSLVERR` assertion, `PRDATA` zero-masking, and no collateral register corruption |
| 06 | Read-Only Protection | Write attempts to `STATUS` and `PERIPH_ID` assert `PSLVERR` and leave contents intact |
| 07 | `PPROT` Protection | Instruction fetch (`PPROT[2]=1`) rejection, `CTRL.PRIV_ONLY` enforcement on unprivileged writes while permitting reads, `CTRL.SEC_ONLY` enforcement on non-secure accesses |
| 08 | Interrupts & W1C | `INT_EN` gating, `WR_IRQ`/`ERR_IRQ` assertion on `irq_o`, selective W1C clearing without disturbing other bits |
| 09 | Wait States | Runtime `CTRL.WAIT_CFG` ∈ {0, 1, 2, 3, 5} + exact cycle count verification on both single writes and back-to-back reads |
| 10 | Reset During Operation | Async `PRESETn` assertion during `IDLE`, mid-`SETUP`, and mid-stalled-`ACCESS` wait state; verifies aborted writes never commit and wait counter recovers cleanly |
| 11 | Constrained-Random Stress | 200 randomized transactions mixing legal/OOB/unaligned addresses, random strobes, random `PPROT`, random `WAIT_CFG`, checked against golden model |
| Param | Parameterized Regression | Full 11-suite regression re-executed with `-Ptb_apb_peripheral.WAIT_STATES=2 -Ptb_apb_peripheral.NUM_REGS=16` |

---

## 3. Protocol Assertions Catalog (`tb/apb_protocol_assertions.sv`)

| ID | Property Checked | AMBA APB4 Reference |
|----|------------------|---------------------|
| **P1** | `PENABLE` is never HIGH while `PSEL` is LOW | §2.1 Operating States |
| **P2a–f** | `PSEL`, `PENABLE`, `PADDR`, `PWRITE`, `PPROT`, `PSTRB`, and `PWDATA` (for writes) stay constant across SETUP→ACCESS and all wait cycles (`!PREADY`) | §3.1 Write / §3.2 Read |
| **P3** | `PSLVERR` is only HIGH during `PSEL && PENABLE && PREADY` | §3.3 Error Response |
| **P4** | `PSTRB == '0` on all read transfers (`PSEL && !PWRITE`) | §3.1.4 Write Strobes |
| **P5a–d** | No `X`/`Z` values on `PREADY`, `PSLVERR`, `irq_o`, or `PRDATA` during valid read handshakes | General RTL cleanliness |
| **P6** | `PREADY` asserts within `MAX_WAIT` (32) cycles (deadlock watchdog) | Liveness check |
| **P7** | Asynchronous reset clears outputs deterministically | §2.1 Reset |

---

## 4. GTKWave Waveform Analysis Guide

Launch GTKWave with the pre-configured signal grouping script:

```bash
make sim
make wave
```

### What to Inspect in `sim/apb_peripheral.vcd`
1. **Zero-Wait Handshake (Test 02 / Test 04)**: Zoom to `T1` (`psel=1, penable=0`) followed by `T2` (`psel=1, penable=1, pready=1`). Confirm `prdata` is valid at the rising edge of `pclk` ending `T2` and back-to-back transfers drop `penable` for exactly one cycle while keeping `psel` HIGH.
2. **Byte-Strobe Partial Updates (Test 03)**: Expand `dut.u_apb_reg_bank.data_regs_q[4]` alongside `pstrb` and `pwdata` to see individual byte lanes update cleanly while unstrobed bytes hold their previous value.
3. **Wait-State Stalls (Test 09)**: Observe `dut.u_apb_slave_if.wait_cnt_q` counting `0 → eff_wait_cycles` while `pready` stays LOW, then pulsing `pready=1` on the exact target cycle and resetting `wait_cnt_q` to `0` on the next cycle.
4. **Error Gating (Test 05–07)**: Confirm `pslverr` pulses for **exactly one clock cycle** (`psel & penable & pready`) and `prdata` stays `0x0000_0000` on errored reads.
5. **Mid-Wait Async Reset (Test 10c)**: Verify that pulling `presetn` LOW while `wait_cnt_q > 0` immediately zeroes `state_q`, `wait_cnt_q`, `ctrl_q`, and `data_regs_q` without committing the aborted write.
