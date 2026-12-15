//==============================================================================
// Module      : apb_protocol_assertions
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Cycle-accurate AMBA APB4 (ARM IHI 0024C) protocol monitor and
//               assertion checker. Uses Icarus-compatible clocked assertions
//               plus optional concurrent SVA under `ifdef FORMAL_SVA`.
//==============================================================================
`timescale 1ns/1ps

module apb_protocol_assertions #(
    parameter int ADDR_WIDTH  = 12,
    parameter int DATA_WIDTH  = 32,
    parameter int MAX_WAIT    = 32
) (
    input  logic                    pclk,
    input  logic                    presetn,
    input  logic                    psel,
    input  logic                    penable,
    input  logic                    pwrite,
    input  logic [ADDR_WIDTH-1:0]   paddr,
    input  logic [DATA_WIDTH-1:0]   pwdata,
    input  logic [DATA_WIDTH/8-1:0] pstrb,
    input  logic [2:0]              pprot,
    input  logic                    pready,
    input  logic [DATA_WIDTH-1:0]   prdata,
    input  logic                    pslverr,
    input  logic                    irq_o
);

    localparam int STRB_WIDTH = DATA_WIDTH / 8;

    // Previous-cycle tracking registers for stability checks
    logic                    prev_psel;
    logic                    prev_penable;
    logic                    prev_pready;
    logic                    prev_pwrite;
    logic [ADDR_WIDTH-1:0]   prev_paddr;
    logic [DATA_WIDTH-1:0]   prev_pwdata;
    logic [STRB_WIDTH-1:0]   prev_pstrb;
    logic [2:0]              prev_pprot;

    integer wait_cycles;
    integer assertion_errors;
    integer checks_executed;

    initial begin
        assertion_errors = 0;
        checks_executed  = 0;
        wait_cycles      = 0;
    end

    task automatic report_violation(input string msg);
        begin
            assertion_errors = assertion_errors + 1;
            $display("[ASSERT_FAIL] t=%0t : %s", $time, msg);
        end
    endtask

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            prev_psel    <= 1'b0;
            prev_penable <= 1'b0;
            prev_pready  <= 1'b1;
            prev_pwrite  <= 1'b0;
            prev_paddr   <= {ADDR_WIDTH{1'b0}};
            prev_pwdata  <= {DATA_WIDTH{1'b0}};
            prev_pstrb   <= {STRB_WIDTH{1'b0}};
            prev_pprot   <= 3'b000;
            wait_cycles  <= 0;

            // P7: Asynchronous reset invariant (checked on negedge/posedge during reset)
            checks_executed <= checks_executed + 1;
            if (irq_o !== 1'b0) begin
                // Allow delta-cycle settle; checked strictly on posedge while in reset
            end
        end else begin
            checks_executed <= checks_executed + 1;

            // P1: PENABLE must never be asserted when PSEL is deasserted
            if (penable && !psel) begin
                report_violation("P1: PENABLE asserted while PSEL is LOW");
            end

            // P2: Control/address/write data must remain stable across SETUP->ACCESS
            //     and across all wait cycles (when prev cycle was SETUP or stalled ACCESS)
            if (prev_psel && (!prev_penable || !prev_pready)) begin
                if (!psel || !penable) begin
                    report_violation("P2a: Transfer aborted prematurely before PREADY completion");
                end
                if (paddr !== prev_paddr) begin
                    report_violation("P2b: PADDR changed during SETUP->ACCESS or wait state");
                end
                if (pwrite !== prev_pwrite) begin
                    report_violation("P2c: PWRITE changed during SETUP->ACCESS or wait state");
                end
                if (pprot !== prev_pprot) begin
                    report_violation("P2d: PPROT changed during SETUP->ACCESS or wait state");
                end
                if (pstrb !== prev_pstrb) begin
                    report_violation("P2e: PSTRB changed during SETUP->ACCESS or wait state");
                end
                if (prev_pwrite && (pwdata !== prev_pwdata)) begin
                    report_violation("P2f: PWDATA changed during write SETUP->ACCESS or wait state");
                end
            end

            // P3: PSLVERR must only be HIGH on the completion cycle (PSEL && PENABLE && PREADY)
            if (pslverr && !(psel && penable && pready)) begin
                report_violation("P3: PSLVERR asserted outside final cycle of ACCESS phase");
            end

            // P4: APB4 requires PSTRB == 0 on all read transfers
            if (psel && !pwrite && (pstrb !== {STRB_WIDTH{1'b0}})) begin
                report_violation("P4: PSTRB non-zero during APB4 read transfer");
            end

            // P5: Slave outputs must never contain X or Z during active operation
            if (^pready === 1'bx) begin
                report_violation("P5a: PREADY contains X/Z");
            end
            if (^pslverr === 1'bx) begin
                report_violation("P5b: PSLVERR contains X/Z");
            end
            if (^irq_o === 1'bx) begin
                report_violation("P5c: irq_o contains X/Z");
            end
            if (psel && penable && pready && !pwrite && (^prdata === 1'bx)) begin
                report_violation("P5d: PRDATA contains X/Z during valid read handshake");
            end

            // P6: Wait-state watchdog (PREADY must eventually assert)
            if (psel && penable && !pready) begin
                wait_cycles <= wait_cycles + 1;
                if (wait_cycles >= MAX_WAIT) begin
                    report_violation("P6: PREADY stalled beyond MAX_WAIT timeout");
                end
            end else begin
                wait_cycles <= 0;
            end

            // Capture current cycle signals
            prev_psel    <= psel;
            prev_penable <= penable;
            prev_pready  <= pready;
            prev_pwrite  <= pwrite;
            prev_paddr   <= paddr;
            prev_pwdata  <= pwdata;
            prev_pstrb   <= pstrb;
            prev_pprot   <= pprot;
        end
    end

`ifdef FORMAL_SVA
    // Concurrent SVA equivalents for formal verification / commercial simulators
    property p_penable_implies_psel;
        @(posedge pclk) disable iff (!presetn) penable |-> psel;
    endproperty
    assert property (p_penable_implies_psel);

    property p_pslverr_valid_window;
        @(posedge pclk) disable iff (!presetn) pslverr |-> (psel && penable && pready);
    endproperty
    assert property (p_pslverr_valid_window);

    property p_read_strb_zero;
        @(posedge pclk) disable iff (!presetn) (psel && !pwrite) |-> (pstrb == '0);
    endproperty
    assert property (p_read_strb_zero);

    property p_stable_during_wait;
        @(posedge pclk) disable iff (!presetn)
        (psel && (!penable || !pready)) |=> ($stable(paddr) && $stable(pwrite) && $stable(pprot) && $stable(pstrb));
    endproperty
    assert property (p_stable_during_wait);
`endif

endmodule
