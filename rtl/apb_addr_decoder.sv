//==============================================================================
// Module      : apb_addr_decoder
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Parameterized address decoder with word-alignment verification,
//               bounds checking, and register attribute classification.
//==============================================================================
`timescale 1ns/1ps

module apb_addr_decoder #(
    parameter int ADDR_WIDTH = 12,
    parameter int DATA_WIDTH = 32,
    parameter int NUM_REGS   = 8,
    parameter int REG_IDX_W  = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1
) (
    input  logic [ADDR_WIDTH-1:0] paddr_i,
    output logic [REG_IDX_W-1:0]  reg_idx_o,
    output logic                  addr_valid_o,
    output logic                  addr_align_err_o,
    output logic                  addr_oob_err_o,
    output logic                  is_ro_reg_o,
    output logic                  is_w1c_reg_o,
    output logic                  is_ctrl_reg_o
);

    localparam int STRB_WIDTH  = DATA_WIDTH / 8;
    localparam int BYTE_OFFSET = (STRB_WIDTH > 1) ? $clog2(STRB_WIDTH) : 0;
    localparam int WORD_ADDR_W = ADDR_WIDTH - BYTE_OFFSET;

    // Fixed architectural register indices
    localparam int IDX_CTRL       = 0;
    localparam int IDX_STATUS     = 1;
    localparam int IDX_INT_STATUS = 3;
    localparam int IDX_PERIPH_ID  = NUM_REGS - 1;

    logic [WORD_ADDR_W-1:0] word_addr;
    logic                   align_ok;
    logic                   in_range;

    // Extract word address and check alignment
    generate
        if (BYTE_OFFSET > 0) begin : gen_align_check
            assign word_addr = paddr_i[ADDR_WIDTH-1:BYTE_OFFSET];
            assign align_ok  = (paddr_i[BYTE_OFFSET-1:0] == {BYTE_OFFSET{1'b0}});
        end else begin : gen_no_align_check
            assign word_addr = paddr_i;
            assign align_ok  = 1'b1;
        end
    endgenerate

    // Range comparison against parameterized register count
    assign in_range         = ({1'b0, word_addr} < (WORD_ADDR_W + 1)'(NUM_REGS));
    assign addr_align_err_o = !align_ok;
    assign addr_oob_err_o   = align_ok && !in_range;
    assign addr_valid_o     = align_ok && in_range;

    // Clamp register index to valid range to prevent out-of-bounds mux indexing
    assign reg_idx_o = in_range ? word_addr[REG_IDX_W-1:0] : {REG_IDX_W{1'b0}};

    // Register access attribute flags (only asserted when address is valid)
    assign is_ctrl_reg_o = addr_valid_o && (reg_idx_o == REG_IDX_W'(IDX_CTRL));
    assign is_w1c_reg_o  = addr_valid_o && (reg_idx_o == REG_IDX_W'(IDX_INT_STATUS));
    assign is_ro_reg_o   = addr_valid_o &&
                           ((reg_idx_o == REG_IDX_W'(IDX_STATUS)) ||
                            (reg_idx_o == REG_IDX_W'(IDX_PERIPH_ID)));

endmodule
