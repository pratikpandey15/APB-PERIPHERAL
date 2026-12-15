#===============================================================================
# GTKWave Auto-Layout Script — AMBA APB4 Peripheral Controller
# Usage: gtkwave sim/apb_peripheral.vcd --script=scripts/gtkwave.tcl
#===============================================================================

gtkwave::/Edit/Insert_Comment "=== Clock & Reset ==="
gtkwave::addSignalsFromList [list \
    tb_apb_peripheral.pclk \
    tb_apb_peripheral.presetn \
]

gtkwave::/Edit/Insert_Comment "=== AMBA APB4 Bus ==="
gtkwave::addSignalsFromList [list \
    tb_apb_peripheral.psel \
    tb_apb_peripheral.penable \
    tb_apb_peripheral.pwrite \
    tb_apb_peripheral.paddr \
    tb_apb_peripheral.pwdata \
    tb_apb_peripheral.pstrb \
    tb_apb_peripheral.pprot \
    tb_apb_peripheral.pready \
    tb_apb_peripheral.prdata \
    tb_apb_peripheral.pslverr \
    tb_apb_peripheral.irq_o \
]

gtkwave::/Edit/Insert_Comment "=== Internal FSM & Decode ==="
gtkwave::addSignalsFromList [list \
    tb_apb_peripheral.dut.u_apb_slave_if.state_q \
    tb_apb_peripheral.dut.u_apb_slave_if.wait_cnt_q \
    tb_apb_peripheral.dut.u_apb_slave_if.eff_wait_cycles \
    tb_apb_peripheral.dut.reg_idx \
    tb_apb_peripheral.dut.addr_valid \
    tb_apb_peripheral.dut.any_err \
    tb_apb_peripheral.dut.transfer_ok \
    tb_apb_peripheral.dut.transfer_err \
]

gtkwave::/Time/Zoom/Zoom_Best_Fit
