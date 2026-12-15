//==============================================================================
// Module      : apb_peripheral_top
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Top-level synthesizable AMBA APB4 slave peripheral integrating:
//                 - apb_slave_if     (Protocol FSM & wait-state generator)
//                 - apb_addr_decoder (Alignment, range & attribute decoder)
//                 - apb_write_ctrl   (Write enable, PSTRB & PPROT validation)
//                 - apb_reg_bank     (Parameterized RW/RO/W1C register bank)
//                 - apb_rdata_mux    (Combinational read data multiplexer)
//                 - apb_resp_gen     (PREADY & PSLVERR response generator)
//
// Specification Compliance: ARM AMBA APB Protocol v2.0 / APB4 (IHI 0024C)
//==============================================================================
`timescale 1ns/1ps

module apb_peripheral_top #(
    parameter int          ADDR_WIDTH    = 12,           // APB address width (bits)
    parameter int          DATA_WIDTH    = 32,           // APB data width: 8, 16, or 32
    parameter int          NUM_REGS      = 8,            // Total registers (min 5)
    parameter int          WAIT_STATES   = 0,            // Minimum fixed wait states (0..15)
    parameter bit          EN_PROT_CHECK = 1'b1,         // Enable APB4 PPROT checks
    parameter logic [31:0] PERIPH_ID     = 32'hA4B0_0100 // Read-only ID constant
) (
    // Clock & Asynchronous Active-Low Reset
    input  logic                    pclk,
    input  logic                    presetn,

    // AMBA APB4 Slave Interface
    input  logic                    psel,
    input  logic                    penable,
    input  logic                    pwrite,
    input  logic [ADDR_WIDTH-1:0]   paddr,
    input  logic [DATA_WIDTH-1:0]   pwdata,
    input  logic [DATA_WIDTH/8-1:0] pstrb,
    input  logic [2:0]              pprot,

    output logic                    pready,
    output logic [DATA_WIDTH-1:0]   prdata,
    output logic                    pslverr,

    // Peripheral Interrupt Output
    output logic                    irq_o
);

    localparam int REG_IDX_W  = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1;
    localparam int STRB_WIDTH = DATA_WIDTH / 8;

    //--------------------------------------------------------------------------
    // Internal Interconnect Signals
    //--------------------------------------------------------------------------
    logic                           setup_phase;
    logic                           access_phase;
    logic                           wait_done;
    logic                           busy;

    logic [REG_IDX_W-1:0]           reg_idx;
    logic                           addr_valid;
    logic                           addr_align_err;
    logic                           addr_oob_err;
    logic                           is_ro_reg;
    logic                           is_w1c_reg;
    logic                           is_ctrl_reg;

    logic                           ro_write_err;
    logic                           prot_err;
    logic                           any_err;
    logic                           transfer_done;
    logic                           transfer_ok;
    logic                           transfer_err;

    logic [NUM_REGS-1:0]            reg_wr_en;
    logic                           w1c_wr_en;
    logic [STRB_WIDTH-1:0]          byte_en;

    logic                           ctrl_en;
    logic                           ctrl_priv_only;
    logic                           ctrl_sec_only;
    logic [3:0]                     ctrl_wait_cfg;

    logic [NUM_REGS*DATA_WIDTH-1:0] reg_bank_flat;

    // Suppress unused-signal lint warnings for observability wires
    logic _unused_signals;
    assign _unused_signals = &{1'b0, setup_phase, is_ctrl_reg, ctrl_en};

    //--------------------------------------------------------------------------
    // 1. APB4 Slave Interface & Wait-State Controller
    //--------------------------------------------------------------------------
    apb_slave_if #(
        .WAIT_STATES (WAIT_STATES)
    ) u_apb_slave_if (
        .pclk_i         (pclk),
        .presetn_i      (presetn),
        .psel_i         (psel),
        .penable_i      (penable),
        .pready_i       (pready),
        .wait_cfg_i     (ctrl_wait_cfg),
        .setup_phase_o  (setup_phase),
        .access_phase_o (access_phase),
        .wait_done_o    (wait_done),
        .busy_o         (busy)
    );

    //--------------------------------------------------------------------------
    // 2. Address Decoder
    //--------------------------------------------------------------------------
    apb_addr_decoder #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_REGS   (NUM_REGS),
        .REG_IDX_W  (REG_IDX_W)
    ) u_apb_addr_decoder (
        .paddr_i          (paddr),
        .reg_idx_o        (reg_idx),
        .addr_valid_o     (addr_valid),
        .addr_align_err_o (addr_align_err),
        .addr_oob_err_o   (addr_oob_err),
        .is_ro_reg_o      (is_ro_reg),
        .is_w1c_reg_o     (is_w1c_reg),
        .is_ctrl_reg_o    (is_ctrl_reg)
    );

    //--------------------------------------------------------------------------
    // 3. Write Control & APB4 Protection Logic
    //--------------------------------------------------------------------------
    apb_write_ctrl #(
        .DATA_WIDTH    (DATA_WIDTH),
        .NUM_REGS      (NUM_REGS),
        .REG_IDX_W     (REG_IDX_W),
        .EN_PROT_CHECK (EN_PROT_CHECK)
    ) u_apb_write_ctrl (
        .access_fire_i    (transfer_done),
        .pwrite_i         (pwrite),
        .pstrb_i          (pstrb),
        .pprot_i          (pprot),
        .reg_idx_i        (reg_idx),
        .addr_valid_i     (addr_valid),
        .is_ro_reg_i      (is_ro_reg),
        .is_w1c_reg_i     (is_w1c_reg),
        .ctrl_priv_only_i (ctrl_priv_only),
        .ctrl_sec_only_i  (ctrl_sec_only),
        .ro_write_err_o   (ro_write_err),
        .prot_err_o       (prot_err),
        .reg_wr_en_o      (reg_wr_en),
        .w1c_wr_en_o      (w1c_wr_en),
        .byte_en_o        (byte_en)
    );

    //--------------------------------------------------------------------------
    // 4. Response Generation Logic (PREADY & PSLVERR)
    //--------------------------------------------------------------------------
    apb_resp_gen u_apb_resp_gen (
        .access_phase_i   (access_phase),
        .wait_done_i      (wait_done),
        .addr_align_err_i (addr_align_err),
        .addr_oob_err_i   (addr_oob_err),
        .ro_write_err_i   (ro_write_err),
        .prot_err_i       (prot_err),
        .pready_o         (pready),
        .pslverr_o        (pslverr),
        .any_err_o        (any_err),
        .transfer_done_o  (transfer_done),
        .transfer_ok_o    (transfer_ok),
        .transfer_err_o   (transfer_err)
    );

    //--------------------------------------------------------------------------
    // 5. Parameterized Register Bank
    //--------------------------------------------------------------------------
    apb_reg_bank #(
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_REGS   (NUM_REGS),
        .PERIPH_ID  (PERIPH_ID)
    ) u_apb_reg_bank (
        .pclk_i           (pclk),
        .presetn_i        (presetn),
        .reg_wr_en_i      (reg_wr_en),
        .w1c_wr_en_i      (w1c_wr_en),
        .byte_en_i        (byte_en),
        .pwdata_i         (pwdata),
        .busy_i           (busy),
        .transfer_ok_i    (transfer_ok),
        .transfer_err_i   (transfer_err),
        .pwrite_i         (pwrite),
        .ctrl_en_o        (ctrl_en),
        .ctrl_priv_only_o (ctrl_priv_only),
        .ctrl_sec_only_o  (ctrl_sec_only),
        .ctrl_wait_cfg_o  (ctrl_wait_cfg),
        .irq_o            (irq_o),
        .reg_bank_flat_o  (reg_bank_flat)
    );

    //--------------------------------------------------------------------------
    // 6. Read Data Multiplexer
    //--------------------------------------------------------------------------
    apb_rdata_mux #(
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_REGS   (NUM_REGS),
        .REG_IDX_W  (REG_IDX_W)
    ) u_apb_rdata_mux (
        .read_en_i       (access_phase && !pwrite),
        .err_i           (any_err),
        .reg_idx_i       (reg_idx),
        .reg_bank_flat_i (reg_bank_flat),
        .prdata_o        (prdata)
    );

endmodule
