# Configurable AMBA APB4 Peripheral Controller

[![Protocol](https://img.shields.io/badge/Protocol-AMBA%20APB4%20(IHI%200024C)-0091BD.svg)](https://developer.arm.com/documentation/ihi0024/latest)
[![Language](https://img.shields.io/badge/HDL-SystemVerilog-blue.svg)](#architecture)
[![Simulation](https://img.shields.io/badge/Icarus%20Verilog-369%2F369%20Pass-brightgreen.svg)](#verification--synthesis-results)
[![Coverage](https://img.shields.io/badge/Functional%20Coverage-100.0%25%20(41%2F41)-brightgreen.svg)](#verification--synthesis-results)
[![Lint](https://img.shields.io/badge/Verilator%20--Wall-0%20Warn%20%7C%200%20Err-brightgreen.svg)](#verification--synthesis-results)
[![Synthesis](https://img.shields.io/badge/Yosys-0%20Latches%20%7C%20827%20Cells-success.svg)](#verification--synthesis-results)

A synthesizable, parameterized, and modular **AMBA APB4 (ARM IHI 0024C)** slave peripheral controller written in SystemVerilog. It is designed as a reusable SoC register-interface peripheral featuring zero-wait and programmable multi-cycle handshaking, byte-lane write strobes, optional protection enforcement, hardware telemetry counters, Write-1-to-Clear (W1C) interrupts, and a complete open-source verification, lint, and synthesis flow.

---

## Table of Contents

- [Key Features](#key-features)
- [Architecture](#architecture)
  - [Block Diagram](#block-diagram)
  - [RTL Module Breakdown](#rtl-module-breakdown)
  - [Data & Control Flow](#data--control-flow)
- [APB4 Protocol & Interface](#apb4-protocol--interface)
  - [Top-Level Signals](#top-level-signals)
  - [Transfer State Machine & Timing](#transfer-state-machine--timing)
  - [Byte-Lane Write Strobes (`PSTRB`)](#byte-lane-write-strobes-pstrb)
  - [Protection Encoding (`PPROT`)](#protection-encoding-pprot)
  - [Error Handling (`PSLVERR`)](#error-handling-pslverr)
- [Configuration Parameters](#configuration-parameters)
- [Register Map](#register-map)
  - [Summary (`DATA_WIDTH = 32`, `NUM_REGS = 8`)](#summary-data_width--32-num_regs--8)
  - [Bit-Field Descriptions](#bit-field-descriptions)
  - [Interrupt Behavior](#interrupt-behavior)
- [Integration Example](#integration-example)
- [Repository Structure](#repository-structure)
- [Getting Started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Installing Tools (Ubuntu / Debian)](#installing-tools-ubuntu--debian)
  - [Makefile Targets](#makefile-targets)
  - [Running the Flows](#running-the-flows)
- [Verification & Synthesis Results](#verification--synthesis-results)
  - [Verification Architecture](#verification-architecture)
  - [Simulation & Lint Summary](#simulation--lint-summary)
  - [Synthesis Breakdown (Yosys)](#synthesis-breakdown-yosys)
- [Design Notes & Limitations](#design-notes--limitations)
- [Documentation](#documentation)

---

## Key Features

- **Full AMBA APB4 Compliance (ARM IHI 0024C)**
  - Clean `IDLE` → `SETUP` → `ACCESS` state-machine handling for single and back-to-back transfers.
  - Zero-wait-state and multi-cycle wait-state insertion via `PREADY`.
  - Strictly gated `PSLVERR` responses (asserted only during a valid, completing `ACCESS` phase).
  - Sparse/partial-word writes via byte-lane strobes (`PSTRB`).
  - Optional privileged and secure access enforcement via `PPROT`.
- **Compile-Time & Runtime Configurability**
  - Parameterized `ADDR_WIDTH`, `DATA_WIDTH` (`8`, `16`, or `32` bits), `NUM_REGS` (`>= 5`), `WAIT_STATES`, `EN_PROT_CHECK`, and `PERIPH_ID`.
  - Runtime-programmable wait states via `CTRL.WAIT_CFG` and software-controlled protection guards via `CTRL.PRIV_ONLY` and `CTRL.SEC_ONLY`.
- **Realistic SoC Peripheral Capabilities**
  - Mixed register access policies: Read/Write (`RW`), Read-Only (`RO`), and Write-1-to-Clear (`W1C`).
  - Hardware status telemetry: busy flag, last-error indicator, 8-bit transaction counter (`TXN_CNT`), and 8-bit error counter (`ERR_CNT`).
  - Maskable interrupt subsystem (`INT_EN`, `INT_STATUS`) with dedicated error, write, and read sources driving `irq_o`.
  - Constant, parameterizable `PERIPH_ID` register for firmware discovery.
- **Clean, Synthesis-Friendly RTL**
  - Partitioned into 7 single-responsibility SystemVerilog modules.
  - Latch-free combinational read-data multiplexer (`0` inferred latches in Yosys).
  - Zero warnings and zero errors under strict `verilator --lint-only -Wall`.
- **End-to-End Open-Source EDA Flow**
  - Single-command `Makefile` automation for simulation, parameterized regression, linting, synthesis, and GTKWave inspection.

---

## Architecture

### Block Diagram

```text
                         +-------------------------------------------------------------------+
                         |                        apb_peripheral_top                         |
                         |                                                                   |
  PSEL, PENABLE -------->|  +----------------+                                               |
  PCLK, PRESETn -------->|  |  apb_slave_if  |<--- CTRL.WAIT_CFG                             |
                         |  | (FSM & Wait)   |                                               |
                         |  +-------+--------+                                               |
                         |          | phase / wait_done                                      |
                         |          v                                                        |
  PADDR ---------------->|  +----------------+     +------------------+                      |
                         |  |apb_addr_decoder|---->|  apb_write_ctrl  |<--- PWRITE, PSTRB,   |
                         |  |(Align/Range/   |     | (Mask/RO/PPROT)  |     PPROT, CTRL      |
                         |  | Attributes)    |     +--------+---------+                      |
                         |  +-------+--------+              |                                |
                         |          | reg_idx / err         | wr_en, byte_en, err            |
                         |          +-----------+-----------+                                |
                         |          |           |           |                                |
                         |          |           v           v                                |
  PWDATA ----------------|----------|---------->+------------------+                         |
                         |          |           |   apb_reg_bank   |----------------> irq_o  |
                         |          |           | (RW/RO/W1C, Cnt, |                         |
                         |          |           |  IRQ Logic)      |                         |
                         |          |           +--------+---------+                         |
                         |          |                    | reg_array                         |
                         |          v                    v                                   |
                         |  +----------------+  +------------------+                         |
  PREADY  <--------------|  |  apb_resp_gen  |  |  apb_rdata_mux   |----------------> PRDATA |
  PSLVERR <--------------|  | (Gated Resp)   |  |  (Latch-Free)    |                         |
                         |  +----------------+  +------------------+                         |
                         +-------------------------------------------------------------------+
```

### RTL Module Breakdown

| Module | File | Responsibility |
|---|---|---|
| `apb_peripheral_top` | `rtl/apb_peripheral_top.sv` | Top-level integration wrapper exposing APB4 slave ports, parameters, and `irq_o`. |
| `apb_slave_if` | `rtl/apb_slave_if.sv` | AMBA APB4 FSM (`IDLE`/`SETUP`/`ACCESS`) and static/runtime wait-state counter. |
| `apb_addr_decoder` | `rtl/apb_addr_decoder.sv` | Word-alignment verification, address-range checking, register indexing, and access attributes. |
| `apb_write_ctrl` | `rtl/apb_write_ctrl.sv` | `PSTRB` byte-lane masking, read-only (`RO`) write guard, and `PPROT` privilege/security validation. |
| `apb_resp_gen` | `rtl/apb_resp_gen.sv` | `PREADY` handshaking and strictly gated `PSLVERR` generation. |
| `apb_reg_bank` | `rtl/apb_reg_bank.sv` | Parameterized `RW`/`RO`/`W1C` register storage, `STATUS` counters, and `irq_o` logic. |
| `apb_rdata_mux` | `rtl/apb_rdata_mux.sv` | Latch-free combinational read-data multiplexer driving `PRDATA`. |

### Data & Control Flow

1. **Decode:** On a selected transfer, `apb_addr_decoder` validates address alignment and bounds against `NUM_REGS` and derives the target register index and attributes (`RW`, `RO`, `W1C`).
2. **Validate:** `apb_write_ctrl` evaluates `PSTRB` byte enables, blocks writes to `RO` registers, and—when `EN_PROT_CHECK` is enabled—checks `PPROT` against `CTRL.PRIV_ONLY` and `CTRL.SEC_ONLY`.
3. **Handshake:** `apb_slave_if` tracks the APB4 phase and counts down any configured compile-time (`WAIT_STATES`) or runtime (`CTRL.WAIT_CFG`) wait cycles before signaling completion.
4. **Execute & Respond:** On a valid completing `ACCESS` cycle (`PSEL && PENABLE && PREADY`), `apb_reg_bank` commits masked writes (or clears `W1C` bits), updates `STATUS` counters and `INT_STATUS`, `apb_rdata_mux` presents `PRDATA` for reads, and `apb_resp_gen` asserts `PSLVERR` if an error occurred.

---

## APB4 Protocol & Interface

### Top-Level Signals

| Signal | Direction | Width | Description |
|---|---|---:|---|
| `PCLK` | Input | 1 | APB bus clock (all sequential transitions are synchronous to the rising edge). |
| `PRESETn` | Input | 1 | Active-low APB reset. |
| `PADDR` | Input | `ADDR_WIDTH` | Byte address of the target register. |
| `PPROT` | Input | 3 | Protection type (privilege, security, instruction/data). |
| `PSEL` | Input | 1 | Slave select; high indicates a transfer is targeting this peripheral. |
| `PENABLE` | Input | 1 | Enable; high indicates the second and subsequent cycles (`ACCESS` phase). |
| `PWRITE` | Input | 1 | Transfer direction (`1` = write, `0` = read). |
| `PWDATA` | Input | `DATA_WIDTH` | Write data bus. |
| `PSTRB` | Input | `DATA_WIDTH/8` | Byte-lane write strobes (must be driven `0` during reads per APB4). |
| `PREADY` | Output | 1 | Ready handshake used to extend an `ACCESS` phase with wait states. |
| `PRDATA` | Output | `DATA_WIDTH` | Read data bus. |
| `PSLVERR` | Output | 1 | Transfer failure indicator, valid only when `PSEL && PENABLE && PREADY`. |
| `irq_o` | Output | 1 | Combined, maskable interrupt request output. |

> **Note:** Confirm exact port naming/casing and reset style directly in [`rtl/apb_peripheral_top.sv`](rtl/apb_peripheral_top.sv) before instantiating in an external SoC.

### Transfer State Machine & Timing

| State | `PSEL` | `PENABLE` | `PREADY` | Description |
|---|---:|---:|---:|---|
| `IDLE` | `0` | `0` | X | Default bus state; no transfer in progress. |
| `SETUP` | `1` | `0` | X | First cycle of a transfer; `PADDR`, `PWRITE`, `PPROT`, `PWDATA`, and `PSTRB` are driven. |
| `ACCESS` (wait) | `1` | `1` | `0` | Wait state inserted by slave; master must hold address and control signals stable. |
| `ACCESS` (done) | `1` | `1` | `1` | Transfer completes; `PRDATA` (reads) and `PSLVERR` are sampled on the rising clock edge. |

**Write Transfer with 1 Wait State (Illustrative):**

```text
Cycle:      T0      T1      T2      T3      T4
            ___     ___     ___     ___     ___
PCLK     __|   |___|   |___|   |___|   |___|   |__
                    _______________________
PSEL     __________|                       |______
                            _______________
PENABLE  __________________|               |______
                    _______________________
PADDR    ----------<       ADDR (0x10)     >------
                    _______________________
PWRITE   __________|                       |______
                    _______________________
PWDATA   ----------<         DATA          >------
                                    _______
PREADY   __________________________|       |______
                                    _______
PSLVERR  __________________________| (opt) |______
Phase:     IDLE    SETUP   ACCESS  ACCESS   IDLE
                           (wait)  (done)
```

### Byte-Lane Write Strobes (`PSTRB`)

Each bit `n` of `PSTRB` enables updates to `PWDATA[(8*n + 7) : (8*n)]`. For `DATA_WIDTH = 32`:

| `PSTRB` Bit | Data Slice | Example Use (`PSTRB`) |
|---|---|---|
| `PSTRB[0]` | `PWDATA[7:0]` | `4'b0001` — write lowest byte only |
| `PSTRB[1]` | `PWDATA[15:8]` | `4'b0011` — write lower halfword |
| `PSTRB[2]` | `PWDATA[23:16]` | `4'b1100` — write upper halfword |
| `PSTRB[3]` | `PWDATA[31:24]` | `4'b1111` — full 32-bit word write |

Unselected byte lanes retain their existing register contents. Per ARM IHI 0024C, `PSTRB` must be held all-zeros during read transfers (`PWRITE = 0`).

### Protection Encoding (`PPROT`)

Per the AMBA APB4 specification (ARM IHI 0024C):

| Bit | Value `0` | Value `1` | Peripheral Guard (when `EN_PROT_CHECK` is enabled) |
|---|---|---|---|
| `PPROT[0]` | Normal access | Privileged access | Checked when `CTRL.PRIV_ONLY = 1` |
| `PPROT[1]` | Secure access | Non-secure access | Checked when `CTRL.SEC_ONLY = 1` |
| `PPROT[2]` | Data access | Instruction access | Standard APB4 attribute bit |

### Error Handling (`PSLVERR`)

`apb_resp_gen` strictly gates `PSLVERR` so it is only asserted during a completing `ACCESS` phase (`PSEL && PENABLE && PREADY`). Error checks performed by the controller include:

- **Misaligned address** detected by `apb_addr_decoder`.
- **Out-of-range address** (beyond the configured `NUM_REGS` space) detected by `apb_addr_decoder`.
- **Write to a Read-Only (`RO`) register** (e.g., `STATUS`, `PERIPH_ID`) blocked by `apb_write_ctrl`.
- **Protection violation** when `EN_PROT_CHECK` is enabled and `PPROT` fails `CTRL.PRIV_ONLY` or `CTRL.SEC_ONLY`.

When an error occurs, `STATUS.LAST_ERR` and `STATUS.ERR_CNT` reflect the event, and `INT_STATUS.ERR_IRQ` can trigger `irq_o` if `INT_EN.ERR_IRQ_EN` is set. See [`docs/architecture.md`](docs/architecture.md) for exact error-precedence and disabled-peripheral (`CTRL.EN = 0`) behavior.

---

## Configuration Parameters

Set these parameters on `apb_peripheral_top` at elaboration time:

| Parameter | Valid Range / Values | Documented Example | Description |
|---|---|---|---|
| `ADDR_WIDTH` | Implementation-defined | — | Width of the `PADDR` bus in bits. |
| `DATA_WIDTH` | `8`, `16`, `32` | `32` | Width of `PWDATA` and `PRDATA` (`PSTRB` is `DATA_WIDTH/8`). |
| `NUM_REGS` | `>= 5` | `8` (`16` in `sim_param`) | Total register count: 5 fixed registers plus `NUM_REGS - 5` `DATA` registers. |
| `WAIT_STATES` | `>= 0` | `0` (`2` in `sim_param`) | Compile-time default wait-state count. |
| `EN_PROT_CHECK` | `0` or `1` | — | Enables (`1`) or disables (`0`) `PPROT` protection enforcement logic. |
| `PERIPH_ID` | `DATA_WIDTH`-bit value | `32'hA4B0_0100` | Constant value returned by the read-only `PERIPH_ID` register. |

---

## Register Map

### Summary (`DATA_WIDTH = 32`, `NUM_REGS = 8`)

All offsets are byte-addressed and 4-byte aligned in the 32-bit configuration.

| Offset | Register | Access | Reset Value | Description |
|---|---|---|---|---|
| `0x00` | `CTRL` | RW | `0x0000_0001` | Peripheral enable, protection policy, and runtime wait states |
| `0x04` | `STATUS` | RO | `0x0000_0000` | Busy flag, last-error status, transaction and error counters |
| `0x08` | `INT_EN` | RW | `0x0000_0000` | Interrupt enable mask |
| `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | Interrupt pending/status flags (write `1` to clear) |
| `0x10` | `DATA0` | RW | `0x0000_0000` | Byte-strobed general-purpose data register 0 |
| `0x14` | `DATA1` | RW | `0x0000_0000` | Byte-strobed general-purpose data register 1 |
| `0x18` | `DATA2` | RW | `0x0000_0000` | Byte-strobed general-purpose data register 2 |
| `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Constant hardware peripheral identifier |

> When `NUM_REGS` is increased (e.g., `NUM_REGS = 16`), additional `DATA` registers are mapped between `INT_STATUS` and `PERIPH_ID`. See [`docs/architecture.md`](docs/architecture.md) for scaling across `DATA_WIDTH` and `NUM_REGS`.

### Bit-Field Descriptions

#### `CTRL` (`0x00`, RW, Reset: `0x0000_0001`)

| Bits | Field | Access | Reset | Description |
|---|---|---|---|---|
| `[31:8]` | Reserved | — | `0` | Reserved. |
| `[7:4]` | `WAIT_CFG` | RW | `4'h0` | Runtime-programmable wait-state count (`0`–`15` cycles). |
| `[3]` | Reserved | — | `0` | Reserved. |
| `[2]` | `SEC_ONLY` | RW | `1'b0` | Restricts access to secure transfers (`PPROT[1] == 0`) when enabled. |
| `[1]` | `PRIV_ONLY` | RW | `1'b0` | Restricts access to privileged transfers (`PPROT[0] == 1`) when enabled. |
| `[0]` | `EN` | RW | `1'b1` | Peripheral enable bit (enabled out of reset). |

#### `STATUS` (`0x04`, RO, Reset: `0x0000_0000`)

| Bits | Field | Access | Reset | Description |
|---|---|---|---|---|
| `[31:24]` | Reserved | — | `0` | Reserved. |
| `[23:16]` | `ERR_CNT` | RO | `8'h00` | Hardware error-transfer counter. |
| `[15:8]` | `TXN_CNT` | RO | `8'h00` | Hardware transaction counter. |
| `[7:2]` | Reserved | — | `0` | Reserved. |
| `[1]` | `LAST_ERR` | RO | `1'b0` | Indicates whether the most recent transfer resulted in an error. |
| `[0]` | `BUSY` | RO | `1'b0` | Indicates the peripheral is actively servicing a transfer. |

#### `INT_EN` (`0x08`, RW, Reset: `0x0000_0000`)

| Bits | Field | Access | Reset | Description |
|---|---|---|---|---|
| `[31:3]` | Reserved | — | `0` | Reserved. |
| `[2]` | `RD_IRQ_EN` | RW | `1'b0` | Enable interrupt on read event. |
| `[1]` | `WR_IRQ_EN` | RW | `1'b0` | Enable interrupt on write event. |
| `[0]` | `ERR_IRQ_EN` | RW | `1'b0` | Enable interrupt on error event. |

#### `INT_STATUS` (`0x0C`, W1C, Reset: `0x0000_0000`)

| Bits | Field | Access | Reset | Description |
|---|---|---|---|---|
| `[31:3]` | Reserved | — | `0` | Reserved. |
| `[2]` | `RD_IRQ` | W1C | `1'b0` | Read interrupt status flag. Write `1` to clear. |
| `[1]` | `WR_IRQ` | W1C | `1'b0` | Write interrupt status flag. Write `1` to clear. |
| `[0]` | `ERR_IRQ` | W1C | `1'b0` | Error interrupt status flag. Write `1` to clear. |

### Interrupt Behavior

- `irq_o` is asserted whenever at least one pending status bit is also enabled:
  ```systemverilog
  irq_o = |(INT_STATUS & INT_EN);
  ```
- Writing `1` to a bit in `INT_STATUS` clears that bit; writing `0` leaves it unchanged.
- Disabling a bit in `INT_EN` masks `irq_o` without clearing the underlying `INT_STATUS` flag.

---

## Integration Example

```systemverilog
// Verify exact port names and defaults against rtl/apb_peripheral_top.sv
apb_peripheral_top #(
    .ADDR_WIDTH    (8),
    .DATA_WIDTH    (32),
    .NUM_REGS      (8),
    .WAIT_STATES   (0),
    .EN_PROT_CHECK (1),
    .PERIPH_ID     (32'hA4B0_0100)
) u_apb_periph (
    .PCLK          (pclk),
    .PRESETn       (preset_n),
    .PADDR         (paddr),
    .PPROT         (pprot),
    .PSEL          (psel),
    .PENABLE       (penable),
    .PWRITE        (pwrite),
    .PWDATA        (pwdata),
    .PSTRB         (pstrb),
    .PREADY        (pready),
    .PRDATA        (prdata),
    .PSLVERR       (pslverr),
    .irq_o         (periph_irq)
);
```

---

## Repository Structure

```text
APB-PERIPHERAL/
├── rtl/
│   ├── apb_slave_if.sv            # AMBA APB4 FSM & static/runtime wait-state counter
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

---

## Getting Started

### Prerequisites

| Tool | Minimum Version | Purpose | Required |
|---|---|---|---|
| Icarus Verilog (`iverilog`, `vvp`) | `>= 11.0` | RTL compilation and simulation | Yes |
| Verilator (`verilator`) | `>= 5.0` | Strict static linting (`--lint-only -Wall`) | Yes |
| Yosys (`yosys`) | `>= 0.23` | RTL synthesis, latch & structural checks | Yes |
| GNU Make (`make`) | Any recent | Build and flow automation | Yes |
| GTKWave (`gtkwave`) | Any recent | Waveform viewing (`sim/apb_peripheral.vcd`) | Optional |

### Installing Tools (Ubuntu / Debian)

```bash
sudo apt update
sudo apt install -y build-essential iverilog verilator yosys gtkwave
```

> Check `verilator --version` and `yosys -V` after installation; older distro releases may ship versions below `5.0` / `0.23` (use [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) if newer binaries are needed).

### Makefile Targets

| Target | Action | Output / Artifact |
|---|---|---|
| `make all` | Runs the complete verification, lint, and synthesis flow | `sim/`, `build/` |
| `make sim` | Runs default AMBA APB4 simulation | `sim/apb_peripheral.vcd` |
| `make sim_param` | Runs parameterized regression (`WAIT_STATES=2`, `NUM_REGS=16`) | Console report / `sim/` |
| `make lint` | Runs strict Verilator lint (`--lint-only -Wall`) | Console report |
| `make synth` | Runs Yosys synthesis and `check -assert` via `scripts/synth.ys` | `build/` (gate-level netlist) |
| `make wave` | Opens GTKWave with `scripts/gtkwave.tcl` signal layout | GUI waveform viewer |
| `make clean` | Removes generated simulation and synthesis artifacts | — |

### Running the Flows

```bash
# Run everything (simulation, regression, lint, synthesis)
make all

# Or run individual stages
make sim
make sim_param
make lint
make synth
make wave

# Clean generated files
make clean
```

---

## Verification & Synthesis Results

### Verification Architecture

- **Self-Checking Testbench (`tb/tb_apb_peripheral.sv`):** 11 directed/structured test suites paired with a reference golden model and scoreboard checking every read, write, register update, counter, error response, and interrupt transition.
- **Protocol Monitor (`tb/apb_protocol_assertions.sv`):** Cycle-accurate AMBA APB4 protocol checker and assertions verifying handshake transitions, signal stability during wait states, `PSTRB` rules, and `PSLVERR` gating.
- **Functional Coverage (`tb/apb_coverage.sv`):** Tracks and reports coverage across 41 functional bins.

### Simulation & Lint Summary

| Flow / Tool | Version | Configuration | Scoreboard Checks | Protocol Assertions | Coverage / Status |
|---|---|---|---|---|---|
| Icarus Verilog (`make sim`) | `11.0` | Default (`DATA_WIDTH=32`, `NUM_REGS=8`) | `369 / 369` passed | `1,144 / 1,144` passed | **100.0% (`41 / 41` bins)** |
| Icarus Verilog (`make sim_param`) | `11.0` | `WAIT_STATES=2`, `NUM_REGS=16` | `394 / 394` passed | `1,696 / 1,696` passed | Passed |
| Verilator (`make lint`) | `5.006` | `--lint-only -Wall` | — | — | **0 warnings, 0 errors** |

### Synthesis Breakdown (Yosys)

Synthesized with **Yosys `0.23`** using [`scripts/synth.ys`](scripts/synth.ys):

| Metric | Result |
|---|---:|
| Total generic cells | `827` |
| Sequential cells (flip-flops) | `131` |
| Combinational gates | `696` |
| Inferred latches | **`0`** |
| Structural check (`check -assert`) | **Passed** |

> **Note:** Cell counts are technology-independent (generic) Yosys synthesis metrics, not post-mapping ASIC standard-cell area or FPGA LUT/FF utilization.

---

## Design Notes & Limitations

- **Single-Clock Synchronous Interface:** All APB4 signals and `irq_o` operate in the `PCLK` domain; integrate an external CDC bridge if crossing clock domains.
- **Narrow Data Widths (`8` / `16` bits):** Some `STATUS` and `PERIPH_ID` bit fields span up to 32 bits; check [`docs/architecture.md`](docs/architecture.md) for field truncation/mapping when configuring `DATA_WIDTH` to `8` or `16`.
- **Counter Widths:** `STATUS.TXN_CNT` and `STATUS.ERR_CNT` are 8-bit fields (`0`–`255`).
- **Generic Synthesis Only:** `scripts/synth.ys` targets generic cells for structural verification; supply a target PDK `.lib` (ASIC) or vendor `synth_*` pass (FPGA) for timing closure and area sign-off.
- **APB4 Scope:** Targets AMBA APB4 (ARM IHI 0024C); APB5 extensions (such as `PWAKEUP`, `PAUSER`/`PWUSER`/`PRUSER`/`PBUSER`, and parity checks) are outside the scope of this release.

---

## Documentation

| Document | Contents |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | Detailed block diagram, timing diagrams, full register map, and microarchitectural specification. |
| [`docs/verification_plan.md`](docs/verification_plan.md) | 11-suite test matrix, protocol assertion catalog, coverage plan, and GTKWave debugging guide. |
| [`docs/reports.md`](docs/reports.md) | Full simulation logs, functional coverage breakdown, Verilator lint output, and Yosys synthesis reports. |
