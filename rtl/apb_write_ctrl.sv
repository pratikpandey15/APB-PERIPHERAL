//==============================================================================
// Module      : apb_write_ctrl
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Write control, byte-strobe masking, and APB4 PPROT access
//               protection checker. Generates one-hot register write enables
//               and error indicators without combinational loops or latches.
//==============================================================================
`timescale 1ns/1ps

module apb_write_ctrl #(
    parameter int DATA_WIDTH    = 32,
    parameter int NUM_REGS      = 8,
    parameter int REG_IDX_W     = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1,
    parameter bit EN_PROT_CHECK = 1'b1
) (
    input  logic                  access_fire_i,   // High on final cycle of APB transfer (PSEL & PENABLE & PREADY)
    input  logic                  pwrite_i,
    input  logic [DATA_WIDTH/8-1:0] pstrb_i,
    input  logic [2:0]            pprot_i,         // [0]: Privileged, [1]: Non-secure, [2]: Instruction
    input  logic [REG_IDX_W-1:0]  reg_idx_i,
    input  logic                  addr_valid_i,
    input  logic                  is_ro_reg_i,
    input  logic                  is_w1c_reg_i,
    input  logic                  ctrl_priv_only_i,
    input  logic                  ctrl_sec_only_i,

    output logic                  ro_write_err_o,
    output logic                  prot_err_o,
    output logic [NUM_REGS-1:0]   reg_wr_en_o,
    output logic                  w1c_wr_en_o,
    output logic [DATA_WIDTH/8-1:0] byte_en_o
);

    localparam int STRB_WIDTH = DATA_WIDTH / 8;

    logic prot_insn_err;
    logic prot_priv_err;
    logic prot_sec_err;
    logic wr_permitted;

    //--------------------------------------------------------------------------
    // APB4 PPROT checking:
    //   pprot_i[0] == 1'b1 : Privileged access (1'b0 = Normal/Unprivileged)
    //   pprot_i[1] == 1'b0 : Secure access     (1'b1 = Non-secure)
    //   pprot_i[2] == 1'b0 : Data access       (1'b1 = Instruction access)
    //--------------------------------------------------------------------------
    generate
        if (EN_PROT_CHECK) begin : gen_prot_check
            // Data peripheral rejects instruction fetches on both read & write
            assign prot_insn_err = pprot_i[2];
            // When PRIV_ONLY is enabled in CTRL, unprivileged writes are rejected
            assign prot_priv_err = ctrl_priv_only_i && pwrite_i && !pprot_i[0];
            // When SEC_ONLY is enabled in CTRL, non-secure accesses are rejected
            assign prot_sec_err  = ctrl_sec_only_i && pprot_i[1];
            assign prot_err_o    = prot_insn_err || prot_priv_err || prot_sec_err;
        end else begin : gen_no_prot_check
            assign prot_insn_err = 1'b0;
            assign prot_priv_err = 1'b0;
            assign prot_sec_err  = 1'b0;
            assign prot_err_o    = 1'b0;
        end
    endgenerate

    // Attempted write to a Read-Only register
    assign ro_write_err_o = addr_valid_i && pwrite_i && is_ro_reg_i;

    // A register write commits only on the final handshake cycle with no errors
    assign wr_permitted = access_fire_i && pwrite_i && addr_valid_i &&
                          !ro_write_err_o && !prot_err_o;

    // Byte lane enables directly follow PSTRB during valid writes
    assign byte_en_o = wr_permitted ? pstrb_i : {STRB_WIDTH{1'b0}};

    // W1C write pulse for INT_STATUS register
    assign w1c_wr_en_o = wr_permitted && is_w1c_reg_i;

    // One-hot write enable decoded for each register slot (unconditional loop prevents latch inference)
    integer idx;
    always_comb begin
        for (idx = 0; idx < NUM_REGS; idx = idx + 1) begin
            reg_wr_en_o[idx] = wr_permitted && !is_w1c_reg_i && (reg_idx_i == REG_IDX_W'(idx));
        end
    end

endmodule
