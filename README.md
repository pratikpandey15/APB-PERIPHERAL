# Configurable AMBA APB4 Peripheral Controller

A modular, synthesizable **AMBA APB4 slave peripheral controller** written in SystemVerilog and designed to comply with the AMBA APB Protocol Specification (ARM IHI 0024C).

## Features

- Implements APB Setup and Access phases.
- Supports zero-wait and multi-cycle transfers using `PREADY`.
- Generates `PSLVERR` only for valid, completed Access transfers.
- Supports byte-lane write strobes through `PSTRB`.
- Optionally checks access protection attributes through `PPROT`.
- Supports compile-time and runtime-configurable wait states.
- Provides configurable read/write, read-only, and write-one-to-clear (W1C) registers.
- Includes hardware transaction and error counters.
- Provides write, read, and error interrupt sources through `irq_o`.
- Supports configurable address width, data width, register count, wait states, protection checking, and peripheral ID.
- Uses seven single-responsibility synthesizable SystemVerilog modules.
- Includes a self-checking testbench, protocol assertions, functional coverage, and synthesis checks.

## Repository Structure

```text
APB-PERIPHERAL/
├── rtl/
│   ├── apb_slave_if.sv
│   ├── apb_addr_decoder.sv
│   ├── apb_write_ctrl.sv
│   ├── apb_resp_gen.sv
│   ├── apb_reg_bank.sv
│   ├── apb_rdata_mux.sv
│   └── apb_peripheral_top.sv
├── tb/
│   ├── apb_protocol_assertions.sv
│   ├── apb_coverage.sv
│   └── tb_apb_peripheral.sv
├── scripts/
│   ├── synth.ys
│   └── gtkwave.tcl
├── docs/
│   ├── architecture.md
│   ├── verification_plan.md
│   └── reports.md
├── Makefile
└── README.md
```

## RTL Modules

| Module | Responsibility |
|---|---|
| `apb_slave_if.sv` | APB state machine and static/runtime wait-state counter |
| `apb_addr_decoder.sv` | Address alignment, range checking, and register attributes |
| `apb_write_ctrl.sv` | Byte-strobe masking, read-only write protection, and `PPROT` validation |
| `apb_resp_gen.sv` | `PREADY` generation and gated `PSLVERR` response |
| `apb_reg_bank.sv` | Parameterized register bank and interrupt logic |
| `apb_rdata_mux.sv` | Latch-free combinational read-data multiplexer |
| `apb_peripheral_top.sv` | Top-level APB4 peripheral integration |

## Parameters

| Parameter | Description |
|---|---|
| `ADDR_WIDTH` | APB address bus width |
| `DATA_WIDTH` | Data width: 8, 16, or 32 bits |
| `NUM_REGS` | Number of registers; minimum supported value is 5 |
| `WAIT_STATES` | Compile-time wait-state configuration |
| `EN_PROT_CHECK` | Enables or disables `PPROT` protection checking |
| `PERIPH_ID` | Value returned by the read-only peripheral ID register |

## Register Map

The following map applies to the documented `DATA_WIDTH=32`, `NUM_REGS=8` configuration.

| Offset | Register | Access | Reset | Description |
|---|---|---|---|---|
| `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` EN, `[1]` PRIV_ONLY, `[2]` SEC_ONLY, `[7:4]` WAIT_CFG |
| `0x04` | `STATUS` | RO | `0x0000_0000` | `[0]` BUSY, `[1]` LAST_ERR, `[15:8]` TXN_CNT, `[23:16]` ERR_CNT |
| `0x08` | `INT_EN` | RW | `0x0000_0000` | `[0]` ERR_IRQ_EN, `[1]` WR_IRQ_EN, `[2]` RD_IRQ_EN |
| `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | `[0]` ERR_IRQ, `[1]` WR_IRQ, `[2]` RD_IRQ |
| `0x10` | `DATA0` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x14` | `DATA1` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x18` | `DATA2` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Configurable peripheral identifier |

`STATUS` contains hardware transaction and error counters. Writing a `1` to a bit in `INT_STATUS` clears the corresponding interrupt status bit. Enabled interrupt sources contribute to `irq_o`.

## Verification Results

| Tool / Configuration | Result |
|---|---|
| Icarus Verilog 11.0 — default regression | 369/369 scoreboard checks passed |
| Icarus Verilog 11.0 — protocol monitor | 1,144/1,144 assertions passed |
| Functional coverage — default regression | 41/41 bins covered (100.0%) |
| Icarus Verilog — `WAIT_STATES=2`, `NUM_REGS=16` | 394/394 scoreboard checks passed |
| Icarus Verilog — parameterized protocol monitor | 1,696/1,696 assertions passed |
| Verilator 5.006 | 0 warnings and 0 errors with `--lint-only -Wall` |
| Yosys 0.23 | 827 generic cells; 0 latches; `check -assert` passed |

The reported Yosys cell counts are generic synthesis results, not technology-mapped area estimates. Additional details are available in [`docs/reports.md`](docs/reports.md).

## Quick Start

### Prerequisites

- Icarus Verilog 11.0 or later (`iverilog`, `vvp`)
- Verilator 5.0 or later
- Yosys 0.23 or later
- GNU Make
- GTKWave (optional)

### Run All Checks

```bash
make all
```

### Run Individual Flows

```bash
# Default APB4 simulation
make sim

# Parameterized simulation: WAIT_STATES=2, NUM_REGS=16
make sim_param

# Strict Verilator lint
make lint

# Yosys synthesis and structural checks
make synth

# Open the configured GTKWave view
make wave

# Remove generated artifacts
make clean
```

The default simulation writes its waveform to `sim/apb_peripheral.vcd`. Synthesis outputs are written to `build/`.

## Documentation

- [`docs/architecture.md`](docs/architecture.md) — Architecture, timing diagrams, register map, and design specification.
- [`docs/verification_plan.md`](docs/verification_plan.md) — Test matrix, assertion catalog, and waveform guide.
- [`docs/reports.md`](docs/reports.md) — Simulation, coverage, lint, and synthesis reports.
