//==============================================================================
// Module      : apb_reg_bank
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Parameterized register bank supporting byte-lane PSTRB writes,
//               Read-Only hardware status & ID registers, Write-1-to-Clear
//               interrupt status with simultaneous HW set / SW clear priority,
//               and asynchronous active-low reset.
//
// Register Map (word-aligned offsets = idx * (DATA_WIDTH/8)):
//   [0]          CTRL       (RW)  : [0] EN, [1] PRIV_ONLY, [2] SEC_ONLY, [7:4] WAIT_CFG
//   [1]          STATUS     (RO)  : [0] BUSY, [1] LAST_ERR, [15:8] TXN_CNT, [23:16] ERR_CNT
//   [2]          INT_EN     (RW)  : [0] ERR_IRQ_EN, [1] WR_IRQ_EN, [2] RD_IRQ_EN
//   [3]          INT_STATUS (W1C) : [0] ERR_IRQ, [1] WR_IRQ, [2] RD_IRQ
//   [4..N-2]     DATA[k]    (RW)  : General-purpose byte-addressable scratchpad registers
//   [N-1]        PERIPH_ID  (RO)  : Hardware Identification & Version constant
//==============================================================================
`timescale 1ns/1ps

module apb_reg_bank #(
    parameter int                  DATA_WIDTH = 32,
    parameter int                  NUM_REGS   = 8,
    parameter logic [31:0]         PERIPH_ID  = 32'hA4B0_0100
) (
    input  logic                           pclk_i,
    input  logic                           presetn_i,
    input  logic [NUM_REGS-1:0]            reg_wr_en_i,
    input  logic                           w1c_wr_en_i,
    input  logic [DATA_WIDTH/8-1:0]        byte_en_i,
    input  logic [DATA_WIDTH-1:0]          pwdata_i,

    // Hardware status & event inputs
    input  logic                           busy_i,
    input  logic                           transfer_ok_i,
    input  logic                           transfer_err_i,
    input  logic                           pwrite_i,

    // Decoded control outputs
    output logic                           ctrl_en_o,
    output logic                           ctrl_priv_only_o,
    output logic                           ctrl_sec_only_o,
    output logic [3:0]                     ctrl_wait_cfg_o,
    output logic                           irq_o,

    // Flattened register array for Read Data Mux
    output logic [NUM_REGS*DATA_WIDTH-1:0] reg_bank_flat_o
);

    localparam int STRB_WIDTH     = DATA_WIDTH / 8;
    localparam int IDX_CTRL       = 0;
    localparam int IDX_STATUS     = 1;
    localparam int IDX_INT_EN     = 2;
    localparam int IDX_INT_STATUS = 3;
    localparam int IDX_PERIPH_ID  = NUM_REGS - 1;

    // Reset value for CTRL: EN=1, PRIV_ONLY=0, SEC_ONLY=0, WAIT_CFG=0
    localparam logic [DATA_WIDTH-1:0] CTRL_RESET_VAL = {{(DATA_WIDTH-1){1'b0}}, 1'b1};

    // Internal storage
    logic [DATA_WIDTH-1:0] ctrl_q;
    logic [DATA_WIDTH-1:0] int_en_q;
    logic [2:0]            int_status_q;
    logic                  last_err_q;
    logic [7:0]            txn_cnt_q;
    logic [7:0]            err_cnt_q;

    // General-purpose data register file (indices 0..NUM_REGS-1 allocated cleanly;
    // synthesis optimizes away unused slots 0..3 and NUM_REGS-1)
    logic [DATA_WIDTH-1:0] data_regs_q [0:NUM_REGS-1];

    // Live assembled views of special registers
    logic [DATA_WIDTH-1:0] status_word;
    logic [DATA_WIDTH-1:0] int_status_word;
    logic [DATA_WIDTH-1:0] periph_id_word;

    // Hardware interrupt event pulses (only when peripheral is enabled)
    logic hw_err_evt;
    logic hw_wr_evt;
    logic hw_rd_evt;

    assign ctrl_en_o        = ctrl_q[0];
    assign ctrl_priv_only_o = (DATA_WIDTH >= 2) ? ctrl_q[1] : 1'b0;
    assign ctrl_sec_only_o  = (DATA_WIDTH >= 3) ? ctrl_q[2] : 1'b0;
    assign ctrl_wait_cfg_o  = (DATA_WIDTH >= 8) ? ctrl_q[7:4] : 4'd0;

    assign hw_err_evt = transfer_err_i;
    assign hw_wr_evt  = ctrl_en_o && transfer_ok_i && pwrite_i && !w1c_wr_en_i;
    assign hw_rd_evt  = ctrl_en_o && transfer_ok_i && !pwrite_i;

    //--------------------------------------------------------------------------
    // Register Update Logic (Asynchronous active-low reset)
    //--------------------------------------------------------------------------
    integer r, b;
    logic [2:0] w1c_clear_mask;

    assign w1c_clear_mask = (w1c_wr_en_i && byte_en_i[0]) ? pwdata_i[2:0] : 3'b000;

    always_ff @(posedge pclk_i or negedge presetn_i) begin
        if (!presetn_i) begin
            ctrl_q       <= CTRL_RESET_VAL;
            int_en_q     <= {DATA_WIDTH{1'b0}};
            int_status_q <= 3'b000;
            last_err_q   <= 1'b0;
            txn_cnt_q    <= 8'd0;
            err_cnt_q    <= 8'd0;
            for (r = 0; r < NUM_REGS; r = r + 1) begin
                data_regs_q[r] <= {DATA_WIDTH{1'b0}};
            end
        end else begin
            // 1. CTRL register (RW with byte strobes, mask reserved upper bits cleanly)
            if (reg_wr_en_i[IDX_CTRL]) begin
                for (b = 0; b < STRB_WIDTH; b = b + 1) begin
                    if (byte_en_i[b]) begin
                        ctrl_q[b*8 +: 8] <= pwdata_i[b*8 +: 8];
                    end
                end
            end

            // 2. INT_EN register (RW, only bits [2:0] implemented)
            if (reg_wr_en_i[IDX_INT_EN] && byte_en_i[0]) begin
                int_en_q[2:0] <= pwdata_i[2:0];
            end

            // 3. INT_STATUS register (W1C with HW set taking priority on simultaneous cycle)
            int_status_q[0] <= (int_status_q[0] & ~w1c_clear_mask[0]) | hw_err_evt;
            int_status_q[1] <= (int_status_q[1] & ~w1c_clear_mask[1]) | hw_wr_evt;
            int_status_q[2] <= (int_status_q[2] & ~w1c_clear_mask[2]) | hw_rd_evt;

            // 4. STATUS counters and sticky error flag
            if (transfer_err_i) begin
                last_err_q <= 1'b1;
                err_cnt_q  <= err_cnt_q + 8'd1;
            end else if (w1c_clear_mask[0]) begin
                last_err_q <= 1'b0;
            end

            if (transfer_ok_i) begin
                txn_cnt_q <= txn_cnt_q + 8'd1;
            end

            // 5. General-purpose DATA registers (indices 4 .. NUM_REGS-2)
            for (r = 4; r < NUM_REGS - 1; r = r + 1) begin
                if (reg_wr_en_i[r]) begin
                    for (b = 0; b < STRB_WIDTH; b = b + 1) begin
                        if (byte_en_i[b]) begin
                            data_regs_q[r][b*8 +: 8] <= pwdata_i[b*8 +: 8];
                        end
                    end
                end
            end
        end
    end

    //--------------------------------------------------------------------------
    // Interrupt output (active-high level interrupt)
    //--------------------------------------------------------------------------
    assign irq_o = |(int_status_q & int_en_q[2:0]);

    //--------------------------------------------------------------------------
    // Assemble readback words (width-parameterized safely for 8/16/32-bit)
    //--------------------------------------------------------------------------
    always_comb begin
        status_word     = {DATA_WIDTH{1'b0}};
        int_status_word = {DATA_WIDTH{1'b0}};
        periph_id_word  = PERIPH_ID[DATA_WIDTH-1:0];

        status_word[0] = busy_i;
        if (DATA_WIDTH >= 2)  status_word[1]     = last_err_q;
        if (DATA_WIDTH >= 16) status_word[15:8]  = txn_cnt_q;
        if (DATA_WIDTH >= 24) status_word[23:16] = err_cnt_q;

        int_status_word[2:0] = int_status_q;
    end

    //--------------------------------------------------------------------------
    // Flatten register bank onto bus for apb_rdata_mux
    //--------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < NUM_REGS; gi = gi + 1) begin : gen_reg_flatten
            if (gi == IDX_CTRL) begin : gen_ctrl
                // Mask unimplemented CTRL bits [3] and [DATA_WIDTH-1:8] on readback
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] =
                    ctrl_q & {{(DATA_WIDTH-8){1'b0}}, 4'hF, 1'b0, 3'b111};
            end else if (gi == IDX_STATUS) begin : gen_status
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] = status_word;
            end else if (gi == IDX_INT_EN) begin : gen_int_en
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] = int_en_q;
            end else if (gi == IDX_INT_STATUS) begin : gen_int_status
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] = int_status_word;
            end else if (gi == IDX_PERIPH_ID) begin : gen_periph_id
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] = periph_id_word;
            end else begin : gen_data
                assign reg_bank_flat_o[gi*DATA_WIDTH +: DATA_WIDTH] = data_regs_q[gi];
            end
        end
    endgenerate

endmodule
