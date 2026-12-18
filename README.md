# Configurable AMBA APB4 Peripheral Controller

A modular, synthesizable **AMBA APB4 slave peripheral controller** written in SystemVerilog. The design implements APB Setup and Access transfers, configurable wait states, register access controls, interrupt logic, and error responses.

## Features

- **APB4 interface**
  - Setup and Access phase handling
  - Zero-wait and multi-cycle transfers through `PREADY`
  - Byte-lane write strobes through `PSTRB`
  - Protection attributes through `PPROT`
  - `PSLVERR` asserted only for an active, completed Access transfer
- **Configurable RTL**
  - `ADDR_WIDTH`
  - `DATA_WIDTH` of 8, 16, or 32 bits
  - `NUM_REGS` of 5 or more
  - Compile-time `WAIT_STATES`
  - Optional `EN_PROT_CHECK`
  - Configurable `PERIPH_ID`
- **Peripheral functionality**
  - Read/write, read-only, and write-one-to-clear (W1C) registers
  - Runtime wait-state configuration through `CTRL.WAIT_CFG`
  - Privileged and secure access guards
  - Transaction and error status counters
  - Error, write, and read interrupt sources
  - Byte-strobed data registers
- **Verification and implementation checks**
  - Self-checking testbench with golden-model scoreboard
  - Cycle-accurate APB protocol assertions
  - Functional coverage collector
  - Verilator lint and Yosys synthesis flows

## APB Interface

The APB-facing signals have the following roles:

| Signal | Direction | Description |
|---|---|---|
| `PADDR` | Input | Transfer address |
| `PSEL` | Input | Selects this peripheral |
| `PENABLE` | Input | Indicates the Access phase |
| `PWRITE` | Input | Selects a write when high, read when low |
| `PWDATA` | Input | Write data |
| `PSTRB` | Input | Byte-lane write strobes |
| `PPROT` | Input | Access protection attributes |
| `PREADY` | Output | Indicates that the Access transfer can complete |
| `PRDATA` | Output | Read data |
| `PSLVERR` | Output | Transfer error response |
| `irq_o` | Output | Peripheral interrupt request |

The top-level module also has clock and reset ports. See the port declaration in [`rtl/apb_peripheral_top.sv`](rtl/apb_peripheral_top.sv) for their exact names and polarity.

### Transfer Phases

| Phase | `PSEL` | `PENABLE` | Description |
|---|---:|---:|---|
| Setup | 1 | 0 | The master presents the transfer address and control signals. |
| Access, waiting | 1 | 1 | The transfer remains active while `PREADY` is low. |
| Access, complete | 1 | 1 | The transfer completes when `PREADY` is high. |

During wait states, the master must keep the transfer control signals stable. The peripheral gates `PSLVERR` so that an error response is only asserted during an active, completed Access transfer.

## Register Map

This table describes the documented **32-bit, `NUM_REGS=8` configuration**. Register offsets are byte offsets.

| Offset | Register | Access | Reset / Value | Description |
|---|---|---|---|---|
| `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` EN, `[1]` PRIV_ONLY, `[2]` SEC_ONLY, `[7:4]` WAIT_CFG |
| `0x04` | `STATUS` | RO | `0x0000_0000` | `[0]` BUSY, `[1]` LAST_ERR, `[15:8]` TXN_CNT, `[23:16]` ERR_CNT |
| `0x08` | `INT_EN` | RW | `0x0000_0000` | `[0]` ERR_IRQ_EN, `[1]` WR_IRQ_EN, `[2]` RD_IRQ_EN |
| `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | `[0]` ERR_IRQ, `[1]` WR_IRQ, `[2]` RD_IRQ |
| `0x10` | `DATA0` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x14` | `DATA1` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x18` | `DATA2` | RW | `0x0000_0000` | Byte-strobed general-purpose data register |
| `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Read-only peripheral identifier, configurable through `PERIPH_ID` |

### Register Access Notes

- `STATUS` exposes the peripheral busy state, last error state, transaction count, and error count.
- `INT_STATUS` uses W1C semantics: writing `1` to a status bit clears that interrupt status; writing `0` does not clear it.
- `INT_EN` enables the error, write, and read interrupt sources. Enabled interrupt sources are reflected on `irq_o`.
- `PSTRB` selects the write-data byte lanes. Its width is `DATA_WIDTH / 8`.
- The address decoder checks address alignment and range. Register attributes and protection checks are handled by the decoder and write-control logic.
- The map above is specific to the documented 32-bit configuration. Refer to the RTL and [`docs/architecture.md`](docs/architecture.md) for other parameter settings.

## RTL Parameters

| Parameter | Description |
|---|---|
| `ADDR_WIDTH` | Width of the APB address bus |
| `DATA_WIDTH` | Data width; supported values are 8, 16, and 32 bits |
| `NUM_REGS` | Configured register count; minimum supported value is 5 |
| `WAIT_STATES` | Compile-time wait-state configuration |
| `EN_PROT_CHECK` | Enables or disables protection checking |
| `PERIPH_ID` | Value returned by the read-only peripheral ID register |

The controller also supports runtime wait-state configuration through `CTRL.WAIT_CFG`. The wait-state counter and its configuration logic are implemented in `apb_slave_if.sv`.

A parameterized regression is provided for `WAIT_STATES=2` and `NUM_REGS=16`.

## RTL Modules

| File | Responsibility |
|---|---|
| `rtl/apb_slave_if.sv` | APB state machine and static/runtime wait-state counter |
| `rtl/apb_addr_decoder.sv` | Address alignment, range checking, and register attributes |
| `rtl/apb_write_ctrl.sv` | `PSTRB` byte masking, read-only write guard, and `PPROT` validation |
| `rtl/apb_resp_gen.sv` | `PREADY` generation and gated `PSLVERR` response |
| `rtl/apb_reg_bank.sv` | Parameterized register bank and interrupt logic |
| `rtl/apb_rdata_mux.sv` | Latch-free combinational read-data multiplexer |
| `rtl/apb_peripheral_top.sv` | Top-level integration of the APB4 peripheral |

## Repository Structure

```text
APB-PERIPHERAL/
├── rtl/
│   ├── apb_slave_if.sv            # APB state machine and wait-state logic
│   ├── apb_addr_decoder.sv        # Address checks and register attributes
│   ├── apb_write_ctrl.sv           # Write strobes, access guards, and protection
│   ├── apb_resp_gen.sv             # APB completion and error responses
│   ├── apb_reg_bank.sv             # Registers and interrupt logic
│   ├── apb_rdata_mux.sv            # Read-data selection
│   └── apb_peripheral_top.sv       # Top-level peripheral wrapper
├── tb/
│   ├── apb_protocol_assertions.sv  # APB protocol monitor and assertions
│   ├── apb_coverage.sv             # Functional coverage collector
│   └── tb_apb_peripheral.sv        # Self-checking testbench and golden model
├── scripts/
│   ├── synth.ys                    # Yosys synthesis and structural checks
│   └── gtkwave.tcl                 # GTKWave signal layout
├── docs/
│   ├── architecture.md             # Architecture, timing, and register details
│   ├── verification_plan.md        # Test matrix and assertion catalog
│   └── reports.md                  # Simulation, lint, and synthesis reports
├── Makefile
└── README.md
```

## Build and Test

### Prerequisites

- Icarus Verilog 11.0 or later: `iverilog`, `vvp`
- Verilator 5.0 or later
- Yosys 0.23 or later
- GNU Make
- GTKWave (optional, for waveform viewing)

### Run All Checks

```bash
make all
```

### Run Individual Flows

```bash
# Default simulation; writes sim/apb_peripheral.vcd
make sim

# Parameterized simulation: WAIT_STATES=2, NUM_REGS=16
make sim_param

# Strict Verilator lint using --lint-only -Wall
make lint

# Yosys synthesis and structural checks
make synth

# Open the configured GTKWave view
make wave

# Remove generated artifacts
make clean
```

Simulation and synthesis outputs are written under `sim/` and `build/`, respectively. GTKWave is optional and is only needed for `make wave`.

## Verification Results

The testbench contains 11 self-checking test suites, a golden-model scoreboard, a cycle-accurate protocol monitor, and a functional coverage collector.

| Tool / Configuration | Result |
|---|---|
| Icarus Verilog 11.0 — default simulation | 369/369 scoreboard checks passed |
| APB protocol assertions — default simulation | 1,144/1,144 passed |
| Functional coverage — default simulation | 41/41 bins covered (100.0%) |
| Icarus Verilog — `WAIT_STATES=2`, `NUM_REGS=16` | 394/394 scoreboard checks passed |
| APB protocol assertions — parameterized simulation | 1,696/1,696 passed |
| Verilator 5.006 — `--lint-only -Wall` | 0 warnings, 0 errors |
| Yosys 0.23 — synthesis and structural checks | 827 generic cells; 0 latches; `check -assert` passed |

The reported Yosys result includes 131 flip-flops and 696 combinational cells. These are generic synthesis counts, not technology-mapped area estimates. See [`docs/reports.md`](docs/reports.md) for report details.

## Documentation

- [`docs/architecture.md`](docs/architecture.md) — Block diagram, timing diagrams, register map, and design details.
- [`docs/verification_plan.md`](docs/verification_plan.md) — Test matrix, assertion catalog, and waveform guide.
- [`docs/reports.md`](docs/reports.md) — Simulation, coverage, lint, and synthesis results.
