# Configurable AMBA APB4 Peripheral Controller

A professional, synthesizable, thoroughly verified **AMBA APB4 (ARM IHI 0024C)** slave peripheral controller written in modular SystemVerilog.

## Highlights

- **Full AMBA APB4 Protocol Compliance**: Setup & Access phases, zero-wait & multi-cycle wait-state handshaking (`PREADY`), gated error responses (`PSLVERR`), byte-lane write strobes (`PSTRB`), and protection enforcement (`PPROT`).
- **Fully Parameterized RTL**: Configurable `ADDR_WIDTH`, `DATA_WIDTH` (8/16/32-bit), `NUM_REGS` (≥ 5), compile-time `WAIT_STATES`, `EN_PROT_CHECK`, and `PERIPH_ID`.
- **Realistic Peripheral Feature Set**: Runtime-programmable wait states (`CTRL.WAIT_CFG`), privileged/secure access guards (`CTRL.PRIV_ONLY`, `CTRL.SEC_ONLY`), hardware transaction/error counters (`STATUS`), Write-1-to-Clear interrupts (`INT_EN`, `INT_STATUS`, `irq_o`), and byte-strobed `DATA` registers.
- **Clean Modular Architecture**: Separated into 7 single-responsibility synthesizable SystemVerilog modules (`rtl/`).
- **Verified End-to-End with Open-Source EDA Tools**:
  - **Icarus Verilog 11.0**: `369/369` scoreboard checks passed, `1,144/1,144` protocol assertions passed, **100.0% functional coverage (41/41 bins)**; parameterized regression (`WAIT_STATES=2, NUM_REGS=16`) `394/394` checks & `1,696/1,696` assertions passed.
  - **Verilator 5.006**: `0 warnings, 0 errors` under `--lint-only -Wall`.
  - **Yosys 0.23**: Clean synthesis (`827` generic cells: `131` FFs + `696` combinational gates, **0 latches**, `check -assert` passed).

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

## Quick Start

### Prerequisites
- `iverilog` & `vvp` (Icarus Verilog ≥ 11.0)
- `verilator` (≥ 5.0)
- `yosys` (≥ 0.23)
- `gtkwave` (optional, for waveform viewing)

### Run All Checks
```bash
make all
```

### Individual Flows
```bash
# Default AMBA APB4 simulation (writes sim/apb_peripheral.vcd)
make sim

# Parameterized simulation (WAIT_STATES=2, NUM_REGS=16)
make sim_param

# Strict Verilator lint (-Wall)
make lint

# Yosys synthesis & gate-level netlist generation (build/)
make synth

# Open GTKWave with grouped bus & internal signals
make wave

# Clean generated artifacts
make clean
```

---

## Register Map Summary (`DATA_WIDTH = 32`, `NUM_REGS = 8`)

| Offset | Register | Access | Reset | Description |
|--------|----------|--------|-------|-------------|
| `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` EN, `[1]` PRIV_ONLY, `[2]` SEC_ONLY, `[7:4]` WAIT_CFG |
| `0x04` | `STATUS` | RO | `0x0000_0000` | `[0]` BUSY, `[1]` LAST_ERR, `[15:8]` TXN_CNT, `[23:16]` ERR_CNT |
| `0x08` | `INT_EN` | RW | `0x0000_0000` | `[0]` ERR_IRQ_EN, `[1]` WR_IRQ_EN, `[2]` RD_IRQ_EN |
| `0x0C` | `INT_STATUS` | W1C | `0x0000_0000` | `[0]` ERR_IRQ, `[1]` WR_IRQ, `[2]` RD_IRQ |
| `0x10`–`0x18` | `DATA0`–`DATA2` | RW | `0x0000_0000` | Byte-strobed general-purpose data registers |
| `0x1C` | `PERIPH_ID` | RO | `0xA4B0_0100` | Constant hardware peripheral identifier |

See [`docs/architecture.md`](docs/architecture.md), [`docs/verification_plan.md`](docs/verification_plan.md), and [`docs/reports.md`](docs/reports.md) for complete engineering documentation.
