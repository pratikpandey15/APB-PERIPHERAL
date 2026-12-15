#===============================================================================
# Makefile — Configurable AMBA APB4 Peripheral Controller
# Tools : Icarus Verilog (iverilog/vvp), GTKWave, Verilator, Yosys
#===============================================================================

RTL_SRCS := \
	rtl/apb_slave_if.sv \
	rtl/apb_addr_decoder.sv \
	rtl/apb_write_ctrl.sv \
	rtl/apb_resp_gen.sv \
	rtl/apb_reg_bank.sv \
	rtl/apb_rdata_mux.sv \
	rtl/apb_peripheral_top.sv

TB_SRCS := \
	tb/apb_protocol_assertions.sv \
	tb/apb_coverage.sv \
	tb/tb_apb_peripheral.sv

TOP_MODULE := apb_peripheral_top
SIM_DIR    := sim
BUILD_DIR  := build
VCD_FILE   := $(SIM_DIR)/apb_peripheral.vcd

IVERILOG   := iverilog
VVP        := vvp
VERILATOR  := verilator
YOSYS      := yosys
GTKWAVE    := gtkwave

.PHONY: all sim sim_param lint synth wave clean help

all: lint sim sim_param synth

help:
	@echo "Available targets:"
	@echo "  make sim        - Compile & run default APB4 regression (Icarus Verilog)"
	@echo "  make sim_param  - Run parameterized regression (WAIT_STATES=2, NUM_REGS=16)"
	@echo "  make lint       - Run Verilator strict lint (-Wall)"
	@echo "  make synth      - Run Yosys synthesis & structural checks"
	@echo "  make wave       - Open VCD waveform in GTKWave with signal layout"
	@echo "  make all        - Run lint, both simulations, and synthesis"
	@echo "  make clean      - Remove generated build and simulation artifacts"

$(SIM_DIR) $(BUILD_DIR):
	@mkdir -p $@

sim: $(SIM_DIR)
	$(IVERILOG) -g2012 -Wall -o $(SIM_DIR)/tb_apb.vvp $(RTL_SRCS) $(TB_SRCS)
	$(VVP) $(SIM_DIR)/tb_apb.vvp | tee $(SIM_DIR)/sim.log

sim_param: $(SIM_DIR)
	$(IVERILOG) -g2012 -Wall \
		-Ptb_apb_peripheral.WAIT_STATES=2 \
		-Ptb_apb_peripheral.NUM_REGS=16 \
		-o $(SIM_DIR)/tb_apb_param.vvp $(RTL_SRCS) $(TB_SRCS)
	$(VVP) $(SIM_DIR)/tb_apb_param.vvp | tee $(SIM_DIR)/sim_param.log

lint: $(BUILD_DIR)
	$(VERILATOR) --lint-only -Wall --top-module $(TOP_MODULE) $(RTL_SRCS) 2>&1 | tee $(BUILD_DIR)/lint.log

synth: $(BUILD_DIR)
	$(YOSYS) -s scripts/synth.ys | tee $(BUILD_DIR)/synth.log

wave: $(VCD_FILE)
	$(GTKWAVE) $(VCD_FILE) --script=scripts/gtkwave.tcl &

clean:
	rm -rf $(SIM_DIR) $(BUILD_DIR)
