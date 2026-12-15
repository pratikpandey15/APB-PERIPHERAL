//==============================================================================
// Module      : apb_slave_if
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : AMBA APB4 slave protocol FSM (IDLE, SETUP, ACCESS) and
//               configurable wait-state controller supporting both compile-time
//               WAIT_STATES and runtime CTRL.WAIT_CFG wait cycles.
//==============================================================================
`timescale 1ns/1ps

module apb_slave_if #(
    parameter int WAIT_STATES = 0
) (
    input  logic       pclk_i,
    input  logic       presetn_i,
    input  logic       psel_i,
    input  logic       penable_i,
    input  logic       pready_i,
    input  logic [3:0] wait_cfg_i,

    output logic       setup_phase_o,
    output logic       access_phase_o,
    output logic       wait_done_o,
    output logic       busy_o
);

    // Explicit 2-bit APB state encoding for clean FSM tracking & synthesis
    typedef enum logic [1:0] {
        ST_IDLE   = 2'b00,
        ST_SETUP  = 2'b01,
        ST_ACCESS = 2'b10
    } apb_state_t;

    apb_state_t state_q;
    apb_state_t state_d;

    // 5-bit wait counter supports static WAIT_STATES (0..15) + runtime wait_cfg_i (0..15)
    localparam logic [4:0] STATIC_WAIT = 5'(WAIT_STATES);

    logic [4:0] eff_wait_cycles;
    logic [4:0] wait_cnt_q;
    logic [4:0] wait_cnt_d;

    // Effective wait cycles for current transfer
    assign eff_wait_cycles = STATIC_WAIT + {1'b0, wait_cfg_i};

    // Direct protocol phase indicators
    assign setup_phase_o  = psel_i && !penable_i;
    assign access_phase_o = psel_i && penable_i;

    // Wait-state completion: high immediately on first ACCESS cycle when eff_wait == 0
    assign wait_done_o = (wait_cnt_q >= eff_wait_cycles);

    // Busy indicator while actively handling a transfer
    assign busy_o = psel_i;

    // Next-state logic (tracks AMBA APB4 state transitions cleanly)
    always_comb begin
        state_d = state_q;
        case (state_q)
            ST_IDLE: begin
                if (psel_i && !penable_i) begin
                    state_d = ST_SETUP;
                end else if (psel_i && penable_i) begin
                    // Defensive recovery if master enters ACCESS directly
                    state_d = ST_ACCESS;
                end else begin
                    state_d = ST_IDLE;
                end
            end

            ST_SETUP: begin
                if (psel_i && penable_i) begin
                    state_d = ST_ACCESS;
                end else if (!psel_i) begin
                    state_d = ST_IDLE;
                end else begin
                    state_d = ST_SETUP;
                end
            end

            ST_ACCESS: begin
                if (!psel_i) begin
                    state_d = ST_IDLE;
                end else if (pready_i) begin
                    // Transfer finished; if PSEL stays high with PENABLE=0, next transfer starts
                    if (penable_i) begin
                        state_d = ST_IDLE;
                    end else begin
                        state_d = ST_SETUP;
                    end
                end else begin
                    state_d = ST_ACCESS;
                end
            end

            default: begin
                state_d = ST_IDLE;
            end
        endcase
    end

    // Wait-state counter next-value logic:
    // - Reset to 0 during IDLE, SETUP, or upon handshake completion so back-to-back
    //   transfers always start with a fresh counter.
    // - Increment during stalled ACCESS cycles (PSEL && PENABLE && !PREADY).
    always_comb begin
        if (!access_phase_o || pready_i) begin
            wait_cnt_d = 5'd0;
        end else begin
            wait_cnt_d = wait_cnt_q + 5'd1;
        end
    end

    // Asynchronous active-low reset per AMBA APB4 specification
    always_ff @(posedge pclk_i or negedge presetn_i) begin
        if (!presetn_i) begin
            state_q    <= ST_IDLE;
            wait_cnt_q <= 5'd0;
        end else begin
            state_q    <= state_d;
            wait_cnt_q <= wait_cnt_d;
        end
    end

endmodule
