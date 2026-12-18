# Configurable AMBA APB4 Peripheral Controller

A modular, fully synthesizable **AMBA APB4 slave peripheral controller** written in SystemVerilog, targeting the **AMBA APB Protocol Specification (ARM IHI 0024C)**. The design provides a complete, verified, parameterizable bus-facing front end — protocol FSM, address decode, strobed writes, protection checks, wait-state control, error responses, a register bank, and interrupt generation — suitable as a drop-in template for real peripherals.

## Table of Contents

- [Highlights](#highlights)
- [APB4 Interface](#apb4-interface)
- [Transfer Timing](#transfer-timing)
- [Error Responses](#error-responses)
- [Architecture](#architecture)
- [Parameters](#parameters)
- [Register Map](#register-map)
- [Register Field Reference](#register-field-reference)
- [Interrupt Behavior](#interrupt-behavior)
- [Integration Example](#integration-example)
- [Repository Structure](#repository-structure)
- [Verification](#verification)
- [Build and Test](#build-and-test)
- [Design Conventions](#design-conventions)
- [Scope and Limitations](#scope-and-limitations)
- [Documentation](#documentation)

## Highlights

- **Full AMBA APB4 protocol compliance**
  - Setup and Access phase FSM
  - Zero-wait-state and multi-cycle wait-state transfers via `PREADY`
  - Byte-lane write strobes via `PSTRB`
  - Protection attribute checking via `PPROT`
  - `PSLVERR` asserted only during a valid, completed Access phase
- **Fully parameterized RTL**
  - `ADDR_WIDTH`, `DATA_WIDTH` (8/16/32), `NUM_REGS` (≥ 5), compile-time `WAIT_STATES`, `EN_PROT_CHECK`, `PERIPH_ID`
- **Realistic peripheral feature set**
  - Runtime-programmable wait states (`CTRL.WAIT_CFG`)
  - Privileged / secure access guards (`CTRL.PRIV_ONLY`, `CTRL.SEC_ONLY`)
  - Hardware transaction and error counters (`STATUS`)
  - Write-1-to-Clear interrupts (`INT_EN`, `INT_STATUS`, `irq_o`)
  - Byte-strobed `DATA` registers
- **Clean modular architecture** — seven single-responsibility synthesizable modules
- **End-to-end open-source verification**
  - Icarus Verilog regression with scoreboard, protocol assertions, and functional coverage
  - Verilator lint-clean under `-Wall`
  - Yosys synthesis with structural checks

## APB4 Interface

### Port Summary

| Port | Width | Direction | Description |
|---|---|---|---|
| `pclk` | 1 | in | APB clock; all logic is synchronous to this clock |
| `presetn` | 1 | in | Active-low APB reset |
| `psel` | 1 | in | APB select — asserted for the entire transfer |
| `penable` | 1 | in | Distinguishes the Access phase from the Setup phase |
| `paddr` | `ADDR_WIDTH` | in | Transfer address, word aligned |
| `pwrite` | 1 | in | 1 = write transfer, 0 = read transfer |
| `pwdata` | `DATA_WIDTH` | in | Write data, qualified by `pstrb` |
| `pstrb` | `DATA_WIDTH/8` | in | Byte-lane write strobes (write transfers only) |
| `pprot` | 3 | in | Protection attributes (see below) |
| `pready` | 1 | out | Asserted to complete the Access phase |
| `prdata` | `DATA_WIDTH` | out | Read data, valid when the Access phase completes |
| `pslverr` | 1 | out | Error response, qualified to a completed Access phase |
| `irq_o` | 1 | out | Level interrupt request driven by `INT_EN` & `INT_STATUS` |

### PPROT Encoding (APB4)

| Bit | Meaning | Value |
|---|---|---|
| `pprot[0]` | Data / Instruction | 0 = data access, 1 = instruction access |
| `pprot[1]` | Privileged / Unprivileged | 0 = unprivileged, 1 = privileged |
| `pprot[2]` | Secure / Non-secure | 0 = secure, 1 = non-secure |

When `EN_PROT_CHECK` is enabled, incoming transfers are validated against the policy configured in `CTRL.PRIV_ONLY` / `CTRL.SEC_ONLY`. A violating transfer completes with `PSLVERR` asserted.

## Transfer Timing

### Zero-Wait-State Write

| Cycle | Phase | `psel` | `penable` | `pready` | Activity |
|---|---|---:|---:|---:|---|
| T1 | Setup | 1 | 0 | – | `paddr`, `pwrite`, `pwdata`, `pstrb`, `pprot` driven by master |
| T2 | Access (complete) | 1 | 1 | 1 | Register bank updated; transfer ends |
| T3 | Idle / next Setup | – | – | – | Master may begin the next transfer |

### Multi-Cycle (Wait-State) Read

| Cycle | Phase | `psel` | `penable` | `pready` | Activity |
|---|---|---:|---:|---:|---|
| T1 | Setup | 1 | 0 | – | Address and control presented |
| T2 | Access (waiting) | 1 | 1 | 0 | Wait-state counter counting down |
| T3 | Access (waiting) | 1 | 1 | 0 | All control signals held stable by the master |
| T4 | Access (complete) | 1 | 1 | 1 | `prdata` valid; transfer ends |

Wait states come from two sources, whichever applies to the configuration:
- **Compile-time** `WAIT_STATES` parameter
- **Runtime** `CTRL.WAIT_CFG` field, programmable over the bus

### Back-to-Back Transfers

`psel` may remain high between transfers: the FSM returns to the Setup phase and the next transfer begins on the following cycle. The protocol monitor checks signal stability rules during wait states.

## Error Responses

`PSLVERR` is driven **only** in the final cycle of a completed Access phase (when `psel`, `penable`, and `pready` are all high). It is never asserted during Setup, idle, or wait cycles.

Error conditions that produce `PSLVERR`:

| Condition | Detected by |
|---|---|
| Write to a read-only register (`STATUS`, `PERIPH_ID`) | `apb_write_ctrl` RO guard |
| Out-of-range or misaligned address | `apb_addr_decoder` |
| Protection violation, when `EN_PROT_CHECK` is set | `apb_write_ctrl` PPROT validation |

Every error response also increments the `STATUS.ERR_CNT` counter, latches `STATUS.LAST_ERR`, and sets the `INT_STATUS.ERR_IRQ` bit.

## Architecture

```text
                       ┌─────────────────────────────────────────────────┐
 pclk / presetn ──────►│                                                 │
                       │  ┌───────────────┐      ┌──────────────────┐    │
 psel / penable ─────► │  │ apb_slave_if  │      │  apb_addr_decoder│◄──┼── paddr
 pwrite ─────────────► │  │  FSM + wait   │      │ align + range +  │    │
                       │  │  counter      │      │ reg attributes   │    │
 pwdata / pstrb ─────► │  └──────┬────────┘      └────────┬─────────┘    │
                       │         │                        │              │
 pprot ──────────────► │         ▼                        ▼              │
                       │  ┌──────────────────────────────────────┐       │
                       │  │ apb_write_ctrl                       │       │
                       │  │ byte mask / RO guard / PPROT check   │       │
                       │  └──────────────┬───────────────────────┘       │
                       │                 ▼                               │
                       │  ┌───────────────────┐        ┌────────────┐    │
                       │  │ apb_reg_bank      │───────►│  irq_o     │───►│ irq output
                       │  │ RW/RO/W1C + IRQ   │        └────────────┘    │
                       │  └─────────┬─────────┘                          │
                       │            │ reg outputs                        │
                       │            ▼                                    │
                       │  ┌───────────────────┐                          │
                       │  │ apb_rdata_mux     │─────► prdata ────────────┼──► read data
                       │  └─────────┬─────────┘                          │
                       │            │                                    │
                       │            ▼                                    │
                       │  ┌───────────────────┐                          │
                       │  │ apb_resp_gen      │── pready / pslverr ─────┼──► responses
                       │  └───────────────────┘                          │
                       └─────────────────────────────────────────────────┘
```

### Module Responsibilities

| File | Responsibility |
|---|---|
| `rtl/apb_slave_if.sv` | APB Setup/Access FSM; static and runtime wait-state counter |
| `rtl/apb_addr_decoder.sv` | Word alignment check, address range check, register attribute lookup |
| `rtl/apb_write_ctrl.sv` | `PSTRB` byte masking, read-only write guard, `PPROT` validation |
| `rtl/apb_resp_gen.sv` | `PREADY` generation; strictly gated `PSLVERR` |
| `rtl/apb_reg_bank.sv` | Parameterized RW / RO / W1C register storage and interrupt logic |
| `rtl/apb_rdata_mux.sv` | Latch-free combinational read-data multiplexer |
| `rtl/apb_peripheral_top.sv` | Top-level integration and parameter propagation |

### Data Flow

1. **Setup phase** — `apb_slave_if` detects `psel` with `penable` low and transitions the FSM into the Access phase. `apb_addr_decoder` decodes `paddr` into a register index plus alignment/range status.
2. **Access phase** — the wait-state counter in `apb_slave_if` delays completion. `apb_write_ctrl` masks `pwdata` with `pstrb` (writes) and applies the RO guard and `PPROT` checks. `apb_resp_gen` asserts `pready` when the counter expires.
3. **Completion** — on the completing edge, `apb_reg_bank` commits the write (or the read data is selected combinationally by `apb_rdata_mux`), counters and interrupt status are updated, and `apb_resp_gen` returns the gated `pslverr`.
4. **Interrupt** — `apb_reg_bank` combines `INT_EN` and `INT_STATUS` to drive `irq_o`.

## Parameters

| Parameter | Type / Range | Description |
|---|---|---|
| `ADDR_WIDTH` | integer | Width of the APB address bus |
| `DATA_WIDTH` | 8, 16, or 32 | Data bus width; `pstrb` width follows as `DATA_WIDTH/8` |
| `NUM_REGS` | ≥ 5 | Number of registers in the bank (5 fixed-function + general-purpose) |
| `WAIT_STATES` | ≥ 0 | Compile-time wait states inserted in the Access phase |
| `EN_PROT_CHECK` | 0 / 1 | Enables `PPROT` validation; when 0, all protection attributes are accepted |
| `PERIPH_ID` | `DATA_WIDTH` value | Constant returned by the read-only ID register |

Notes:

- The **fixed-function registers** (`CTRL`, `STATUS`, `INT_EN`, `INT_STATUS`, `PERIPH_ID`) occupy the first five slots; the remainder are byte-strobed `DATA` registers. This is why `NUM_REGS ≥ 5`.
- Both wait-state sources apply — the runtime `CTRL.WAIT_CFG` value extends transfers programmed through the bus.
- A parameterized regression is provided for `WAIT_STATES=2`, `NUM_REGS=16`.

## Register Map

Documented for the reference configuration `DATA_WIDTH=32`, `NUM_REGS=8`. Offsets are byte offsets.

| Offset | Register | Access | Reset | Summary |
|---|---|---|---|---|
| `0x00` | `CTRL` | RW | `0x0000_0001` | Control: enable, protection policy, runtime wait states |
| `0x04` | `STATUS` | RO | `0x0000_0000` | Busy, last error, transaction and error counters |
| `0x08` | `INT_EN` | RW | `0x0000_0000` | Interrupt enables |
| `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | Interrupt status (write-1-to-clear) |
| `0x10` | `DATA0` | RW | `0x0000_0000` | Byte-strobed general-purpose data |
| `0x14` | `DATA1` | RW | `0x0000_0000` | Byte-strobed general-purpose data |
| `0x18` | `DATA2` | RW | `0x0000_0000` | Byte-strobed general-purpose data |
| `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Constant peripheral identifier (from `PERIPH_ID` parameter) |

## Register Field Reference

### `CTRL` — RW, offset `0x00`, reset `0x0000_0001`

| Bits | Field | Reset | Description |
|---|---|---|---|
| `[0]` | `EN` | 1 | Peripheral enable |
| `[1]` | `PRIV_ONLY` | 0 | When set, only privileged accesses (`pprot[1]=1`) are accepted |
| `[2]` | `SEC_ONLY` | 0 | When set, only secure accesses (`pprot[2]=0`) are accepted |
| `[7:4]` | `WAIT_CFG` | 0 | Runtime wait-state count inserted into the Access phase |
| `[31:8]` | — | 0 | Reserved |

### `STATUS` — RO, offset `0x04`

| Bits | Field | Description |
|---|---|---|
| `[0]` | `BUSY` | A transfer is in progress (Access phase active) |
| `[1]` | `LAST_ERR` | The most recent completed transfer ended with `PSLVERR` |
| `[15:8]` | `TXN_CNT` | Count of completed transactions (wraps at field width) |
| `[23:16]` | `ERR_CNT` | Count of error transactions (wraps at field width) |
| `[31:24]` | — | Reserved |

Writes to `STATUS` are ignored and answered with `PSLVERR`.

### `INT_EN` — RW, offset `0x08`

| Bits | Field | Description |
|---|---|---|
| `[0]` | `ERR_IRQ_EN` | Enable the error interrupt source |
| `[1]` | `WR_IRQ_EN` | Enable the write-complete interrupt source |
| `[2]` | `RD_IRQ_EN` | Enable the read-complete interrupt source |

### `INT_STATUS` — W1C, offset `0x0C`

| Bits | Field | Set by | Description |
|---|---|---|---|
| `[0]` | `ERR_IRQ` | Error response | Cleared by writing `1` to this bit |
| `[1]` | `WR_IRQ` | Write completes | Cleared by writing `1` to this bit |
| `[2]` | `RD_IRQ` | Read completes | Cleared by writing `1` to this bit |

### `DATA0`–`DATA2` — RW, offsets `0x10`–`0x18`

General-purpose storage. On writes, each byte lane updates only when the corresponding `pstrb` bit is set; unselected bytes retain their value. Reads return the full register. With `NUM_REGS > 8`, additional `DATA` registers continue at word-aligned offsets.

### `PERIPH_ID` — RO, offset `0x1C`

Returns the elaboration-time `PERIPH_ID` parameter (default `0xA4B0_0100`). Writes are ignored and answered with `PSLVERR`.

## Interrupt Behavior

- Each completed transaction sets exactly one source bit in `INT_STATUS`: `WR_IRQ` for writes, `RD_IRQ` for reads, and `ERR_IRQ` for error responses.
- `irq_o` is the level-AND of `INT_EN` and `INT_STATUS` — it stays high until every asserted-and-enabled bit is cleared.
- Clearing is by the W1C protocol: write `1` to clear, write `0` to leave unchanged. A bit that sets in the same cycle as a clear request is handled so no event is lost.
- Typical service flow: read `INT_STATUS`, write the same value back to clear, then service the source.

## Integration Example

```systemverilog
apb_peripheral_top #(
  .ADDR_WIDTH   ( 32          ),
  .DATA_WIDTH   ( 32          ),
  .NUM_REGS     ( 8           ),
  .WAIT_STATES  ( 0           ),
  .EN_PROT_CHECK( 1'b1        ),
  .PERIPH_ID    ( 32'hA4B0_0100 )
) u_apb_periph (
  .pclk    ( pclk    ),
  .presetn ( presetn ),
  .psel    ( psel    ),
  .penable ( penable ),
  .paddr   ( paddr   ),
  .pwrite  ( pwrite  ),
  .pwdata  ( pwdata  ),
  .pstrb   ( pstrb   ),
  .pprot   ( pprot   ),
  .pready  ( pready  ),
  .prdata  ( prdata  ),
  .pslverr ( pslverr ),
  .irq_o   ( irq     )
);
```

Typical bring-up sequence from the bus master:

```text
1. Write 0x0000_0011 to CTRL   → enable + WAIT_CFG=1 (one runtime wait state)
2. Write 0x0000_ABCD to DATA0  → full-word write
3. Write 0x0000_00AB to DATA0 with pstrb=4'b0010
                               → only byte 1 updates
4. Read  DATA0                  → returns merged value
5. Read  STATUS                 → check TXN_CNT / ERR_CNT
6. Read  INT_STATUS, write back → clear served interrupts
```

## Repository Structure

```text
APB-PERIPHERAL/
├── rtl/
│   ├── apb_slave_if.sv            # APB FSM & static/runtime wait-state counter
│   ├── apb_addr_decoder.sv        # Word alignment, range checking & register attributes
│   ├── apb_write_ctrl.sv          # PSTRB byte masking, RO guard & PPROT validation
│   ├── apb_resp_gen.sv            # PREADY & strictly-gated PSLVERR generation
│   ├── apb_reg_bank.sv            # Parameterized RW/RO/W1C register bank & IRQ logic
│   ├── apb_rdata_mux.sv           # Latch-free combinational read data multiplexer
│   └── apb_peripheral_top.sv      # Top-level APB4 slave integration wrapper
├── tb/
│   ├── apb_protocol_assertions.sv # Cycle-accurate AMBA APB4 protocol monitor & SVA
│   ├── apb_coverage.sv            # Functional coverage collector & reporting
│   └── tb_apb_peripheral.sv       # 11-suite self-checking testbench + golden model
├── scripts/
│   ├── synth.ys                   # Yosys synthesis & structural check script
│   └── gtkwave.tcl                # Pre-configured GTKWave signal layout
├── docs/
│   ├── architecture.md            # Block diagram, timing diagrams, register map & spec
│   ├── verification_plan.md       # Test matrix, assertion catalog & waveform guide
│   └── reports.md                 # Simulation, coverage, Verilator & Yosys reports
├── Makefile                       # Single-command simulation, lint, synth & wave flows
└── README.md
```

## Verification

### Environment

The testbench (`tb/tb_apb_peripheral.sv`) is fully self-checking:

- **Bus driver tasks** perform APB reads/writes with configurable strobes, protection, and wait behavior.
- **Golden model** mirrors the register bank semantics (byte merging, W1C, counters, IRQ logic) and every read is compared against it by the scoreboard.
- **Protocol monitor** (`tb/apb_protocol_assertions.sv`) checks AMBA APB4 rules cycle-by-cycle: phase ordering, `psel`/`penable` relationships, signal stability during wait states, `PREADY` qualification, and `PSLVERR` gating.
- **Coverage collector** (`tb/apb_coverage.sv`) samples functional bins and prints a coverage report at end of test.

### Functional Areas Exercised

The 11 test suites cover the following areas:

| # | Area |
|---|---|
| 1 | Reset state and register default values |
| 2 | Basic read/write to every register |
| 3 | `PSTRB` byte-lane write combinations on `DATA` registers |
| 4 | Read-only register protection (`STATUS`, `PERIPH_ID`) |
| 5 | W1C semantics of `INT_STATUS` |
| 6 | Interrupt enable/disable and `irq_o` behavior |
| 7 | Error responses: RO write, decode error, protection violation |
| 8 | `STATUS` counters and busy/last-error tracking |
| 9 | Compile-time `WAIT_STATES` insertion |
| 10 | Runtime `CTRL.WAIT_CFG` wait-state programming |
| 11 | Back-to-back and random transfer sequences |

### Results

| Tool / Configuration | Result |
|---|---|
| Icarus Verilog 11.0 — default regression | 369/369 scoreboard checks passed |
| Icarus Verilog 11.0 — default protocol monitor | 1,144/1,144 assertions passed |
| Functional coverage — default regression | 41/41 bins covered (**100.0%**) |
| Icarus Verilog — `WAIT_STATES=2`, `NUM_REGS=16` | 394/394 scoreboard checks passed |
| Protocol monitor — parameterized regression | 1,696/1,696 assertions passed |
| Verilator 5.006 — `--lint-only -Wall` | 0 warnings, 0 errors |
| Yosys 0.23 — synthesis & `check -assert` | 827 generic cells (131 FFs + 696 comb.), **0 latches**, passed |

The Yosys cell counts are technology-independent generic results, not a technology-mapped area estimate. Full logs and analysis are in [`docs/reports.md`](docs/reports.md).

## Build and Test

### Prerequisites

| Tool | Version | Used for |
|---|---|---|
| Icarus Verilog (`iverilog`, `vvp`) | ≥ 11.0 | Simulation & regression |
| Verilator | ≥ 5.0 | Lint (`--lint-only -Wall`) |
| Yosys | ≥ 0.23 | Synthesis & structural checks |
| GNU Make | any | Flow orchestration |
| GTKWave | any (optional) | Waveform viewing |

### Makefile Targets

| Target | Description | Output |
|---|---|---|
| `make sim` | Default APB4 regression | `sim/apb_peripheral.vcd` + console report |
| `make sim_param` | Parameterized regression (`WAIT_STATES=2`, `NUM_REGS=16`) | `sim/` |
| `make lint` | Strict Verilator lint | console report |
| `make synth` | Yosys synthesis & structural checks | `build/` netlist + report |
| `make wave` | Open GTKWave with the pre-configured layout | GUI |
| `make clean` | Remove `sim/`, `build/`, and generated files | — |
| `make all` | `sim` + `sim_param` + `lint` + `synth` | — |

### Usage

```bash
# Run everything: simulation, parameterized regression, lint, synthesis
make all

# Or individually
make sim          # default regression, VCD in sim/
make sim_param    # WAIT_STATES=2, NUM_REGS=16
make lint         # Verilator -Wall
make synth        # Yosys netlist in build/
make wave         # GTKWave with scripts/gtkwave.tcl layout
make clean        # remove generated artifacts
```

### Waveform Viewing

`make wave` opens `sim/apb_peripheral.vcd` with the layout from `scripts/gtkwave.tcl`, which groups the APB signals, per-module internal state, the register bank, and the IRQ lines into organized waves.

## Design Conventions

- **Single clock domain** — all state advances on `pclk`; no internal clocks or PLLs.
- **Reset** — applied through `presetn`; every state element has a defined reset value.
- **Latch-free** — the read path is a purely combinational mux; Yosys confirms zero inferred latches.
- **Fully synchronous, synthesizable RTL** — no delays, no initial blocks in RTL, no simulation-only constructs.
- **Gated error response** — `pslverr` is qualified to a single, completed Access cycle per the APB4 spec.
- **Parameter-safe** — elaboration guards reject unsupported `DATA_WIDTH` values and `NUM_REGS < 5`.

## Scope and Limitations

- Implements the **APB4** protocol (with `PSTRB`/`PPROT`); not an APB2/APB3 interface.
- A **single slave** instance: one `psel` input, one decode space.
- The `DATA` registers are the user-facing storage; the design is a bus-facing controller template, not an application-specific peripheral core.
- No clock gating or power-management features beyond the `CTRL.EN` flag.
- Generic Yosys synthesis numbers are for structural sanity (no latches, no undriven/undetected issues), not for area/timing sign-off against a real library.

## Documentation

| Document | Contents |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | Block diagram, timing diagrams, register map, and full design specification |
| [`docs/verification_plan.md`](docs/verification_plan.md) | Test matrix, assertion catalog, coverage plan, and waveform guide |
| [`docs/reports.md`](docs/reports.md) | Simulation logs, coverage results, Verilator lint output, and Yosys synthesis reports |
