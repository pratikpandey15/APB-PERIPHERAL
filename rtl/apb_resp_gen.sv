//==============================================================================
// Module      : apb_resp_gen
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Generates AMBA APB4 compliant PREADY and PSLVERR responses.
//               Per ARM IHI 0024C, PSLVERR is driven HIGH only on the final
//               cycle of an APB transfer (PSEL && PENABLE && PREADY).
//==============================================================================
`timescale 1ns/1ps

module apb_resp_gen (
    input  logic access_phase_i,    // High when PSEL && PENABLE
    input  logic wait_done_i,       // High when wait-state counter reaches target
    input  logic addr_align_err_i,
    input  logic addr_oob_err_i,
    input  logic ro_write_err_i,
    input  logic prot_err_i,

    output logic pready_o,
    output logic pslverr_o,
    output logic any_err_o,
    output logic transfer_done_o,   // Valid or errored handshake completion pulse
    output logic transfer_ok_o,     // Error-free handshake completion pulse
    output logic transfer_err_o     // Errored handshake completion pulse
);

    // Aggregate all error sources
    assign any_err_o = addr_align_err_i || addr_oob_err_i || ro_write_err_i || prot_err_i;

    // PREADY is asserted during ACCESS when wait states have elapsed.
    // Outside ACCESS, PREADY stays HIGH (idle-ready) so zero-wait transfers
    // have no unnecessary stall and the bus stays clean.
    assign pready_o = access_phase_i ? wait_done_i : 1'b1;

    // Handshake completion strobes
    assign transfer_done_o = access_phase_i && pready_o;
    assign transfer_ok_o   = transfer_done_o && !any_err_o;
    assign transfer_err_o  = transfer_done_o && any_err_o;

    // Strictly gate PSLVERR to the completion cycle of the ACCESS phase
    assign pslverr_o = transfer_err_o;

endmodule
