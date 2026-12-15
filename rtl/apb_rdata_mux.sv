//==============================================================================
// Module      : apb_rdata_mux
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Latch-free combinational read data multiplexer. Masks PRDATA
//               to zero on non-read cycles or errored transfers to prevent
//               stale data leakage.
//==============================================================================
`timescale 1ns/1ps

module apb_rdata_mux #(
    parameter int DATA_WIDTH = 32,
    parameter int NUM_REGS   = 8,
    parameter int REG_IDX_W  = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1
) (
    input  logic                             read_en_i,
    input  logic                             err_i,
    input  logic [REG_IDX_W-1:0]             reg_idx_i,
    input  logic [NUM_REGS*DATA_WIDTH-1:0]   reg_bank_flat_i,
    output logic [DATA_WIDTH-1:0]            prdata_o
);

    logic [DATA_WIDTH-1:0] selected_word;
    integer idx;

    // Explicit combinational mux using full default assignment (no latches)
    always_comb begin
        selected_word = {DATA_WIDTH{1'b0}};
        for (idx = 0; idx < NUM_REGS; idx = idx + 1) begin
            if (reg_idx_i == REG_IDX_W'(idx)) begin
                selected_word = reg_bank_flat_i[idx*DATA_WIDTH +: DATA_WIDTH];
            end
        end
    end

    assign prdata_o = (read_en_i && !err_i) ? selected_word : {DATA_WIDTH{1'b0}};

endmodule
