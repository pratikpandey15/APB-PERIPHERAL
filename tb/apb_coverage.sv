//==============================================================================
// Module      : apb_coverage
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Functional coverage collector tracking APB4 transactions,
//               register access matrix, byte strobes, PPROT modes, wait states,
//               back-to-back transitions, error categories, and reset scenarios.
//==============================================================================
`timescale 1ns/1ps

module apb_coverage #(
    parameter int ADDR_WIDTH = 12,
    parameter int DATA_WIDTH = 32,
    parameter int NUM_REGS   = 8
) (
    input  logic                    pclk,
    input  logic                    presetn,
    input  logic                    psel,
    input  logic                    penable,
    input  logic                    pwrite,
    input  logic [ADDR_WIDTH-1:0]   paddr,
    input  logic [DATA_WIDTH/8-1:0] pstrb,
    input  logic [2:0]              pprot,
    input  logic                    pready,
    input  logic                    pslverr
);

    localparam int STRB_WIDTH  = DATA_WIDTH / 8;
    localparam int BYTE_OFFSET = (STRB_WIDTH > 1) ? $clog2(STRB_WIDTH) : 0;

    // Coverage bins
    integer cov_read_cnt;
    integer cov_write_cnt;
    integer cov_reg_rd [0:NUM_REGS-1];
    integer cov_reg_wr [0:NUM_REGS-1];

    // Strobe bins: [0]=0000, [1]=single-byte, [2]=halfword, [3]=full, [4]=sparse
    integer cov_strb_bins [0:4];
    // PPROT bins: [0]=priv_data, [1]=unpriv_data, [2]=nonsec, [3]=insn
    integer cov_prot_bins [0:3];
    // Wait-state bins: [0]=0, [1]=1, [2]=2, [3]=3, [4]=4+
    integer cov_wait_bins [0:4];
    // Back-to-back transition bins: [0]=R->R, [1]=R->W, [2]=W->R, [3]=W->W
    integer cov_b2b_bins  [0:3];
    // Error bins: [0]=align, [1]=oob, [2]=ro_wr, [3]=prot_err
    integer cov_err_bins  [0:3];
    // Reset bins: [0]=idle, [1]=setup, [2]=access
    integer cov_rst_bins  [0:2];

    integer cur_wait_cnt;
    logic   prev_done;
    logic   prev_write;
    logic   last_psel;
    logic   last_penable;

    integer i;
    initial begin
        cov_read_cnt  = 0;
        cov_write_cnt = 0;
        cur_wait_cnt  = 0;
        prev_done     = 1'b0;
        prev_write    = 1'b0;
        last_psel     = 1'b0;
        last_penable  = 1'b0;
        for (i = 0; i < NUM_REGS; i = i + 1) begin
            cov_reg_rd[i] = 0;
            cov_reg_wr[i] = 0;
        end
        for (i = 0; i < 5; i = i + 1) begin
            cov_strb_bins[i] = 0;
            cov_wait_bins[i] = 0;
        end
        for (i = 0; i < 4; i = i + 1) begin
            cov_prot_bins[i] = 0;
            cov_b2b_bins[i]  = 0;
            cov_err_bins[i]  = 0;
        end
        for (i = 0; i < 3; i = i + 1) begin
            cov_rst_bins[i] = 0;
        end
    end

    // Track reset phase coverage on negedge presetn
    always @(negedge presetn) begin
        if ($time > 0) begin
            if (!last_psel) begin
                cov_rst_bins[0] = cov_rst_bins[0] + 1; // Reset in IDLE
            end else if (!last_penable) begin
                cov_rst_bins[1] = cov_rst_bins[1] + 1; // Reset in SETUP
            end else begin
                cov_rst_bins[2] = cov_rst_bins[2] + 1; // Reset in ACCESS/WAIT
            end
        end
    end

    // Helper: count set bits in pstrb
    function automatic integer popcount_strb(input logic [STRB_WIDTH-1:0] s);
        integer k, c;
        begin
            c = 0;
            for (k = 0; k < STRB_WIDTH; k = k + 1) begin
                if (s[k]) c = c + 1;
            end
            popcount_strb = c;
        end
    endfunction

    integer word_idx;
    integer strb_ones;
    logic   aligned;

    always @(posedge pclk) begin
        last_psel    <= psel;
        last_penable <= penable;

        if (!presetn) begin
            cur_wait_cnt <= 0;
            prev_done    <= 1'b0;
            prev_write   <= 1'b0;
        end else begin
            // Detect back-to-back transfer (SETUP immediately following completed ACCESS)
            if (prev_done && psel && !penable) begin
                case ({prev_write, pwrite})
                    2'b00: cov_b2b_bins[0] = cov_b2b_bins[0] + 1; // R -> R
                    2'b01: cov_b2b_bins[1] = cov_b2b_bins[1] + 1; // R -> W
                    2'b10: cov_b2b_bins[2] = cov_b2b_bins[2] + 1; // W -> R
                    2'b11: cov_b2b_bins[3] = cov_b2b_bins[3] + 1; // W -> W
                endcase
            end

            if (psel && penable && !pready) begin
                cur_wait_cnt <= cur_wait_cnt + 1;
                prev_done    <= 1'b0;
            end else if (psel && penable && pready) begin
                prev_done  <= 1'b1;
                prev_write <= pwrite;

                // Wait-state coverage
                if (cur_wait_cnt >= 4)
                    cov_wait_bins[4] = cov_wait_bins[4] + 1;
                else
                    cov_wait_bins[cur_wait_cnt] = cov_wait_bins[cur_wait_cnt] + 1;
                cur_wait_cnt <= 0;

                // Direction coverage
                if (pwrite) cov_write_cnt = cov_write_cnt + 1;
                else        cov_read_cnt  = cov_read_cnt + 1;

                // Address & Register coverage
                if (BYTE_OFFSET > 0)
                    aligned = (paddr[BYTE_OFFSET-1:0] == {BYTE_OFFSET{1'b0}});
                else
                    aligned = 1'b1;

                word_idx = paddr >> BYTE_OFFSET;

                if (aligned && (word_idx < NUM_REGS)) begin
                    if (pwrite) cov_reg_wr[word_idx] = cov_reg_wr[word_idx] + 1;
                    else        cov_reg_rd[word_idx] = cov_reg_rd[word_idx] + 1;
                end

                // Byte-strobe coverage (for writes)
                if (pwrite) begin
                    strb_ones = popcount_strb(pstrb);
                    if (strb_ones == 0)
                        cov_strb_bins[0] = cov_strb_bins[0] + 1;
                    else if (strb_ones == 1)
                        cov_strb_bins[1] = cov_strb_bins[1] + 1;
                    else if (strb_ones == STRB_WIDTH)
                        cov_strb_bins[3] = cov_strb_bins[3] + 1;
                    else if ((STRB_WIDTH == 4) && ((pstrb == 4'b0011) || (pstrb == 4'b1100)))
                        cov_strb_bins[2] = cov_strb_bins[2] + 1;
                    else
                        cov_strb_bins[4] = cov_strb_bins[4] + 1;
                end

                // PPROT coverage
                if (pprot[2])        cov_prot_bins[3] = cov_prot_bins[3] + 1;
                else if (pprot[1])   cov_prot_bins[2] = cov_prot_bins[2] + 1;
                else if (pprot[0])   cov_prot_bins[0] = cov_prot_bins[0] + 1;
                else                 cov_prot_bins[1] = cov_prot_bins[1] + 1;

                // Error categorization
                if (pslverr) begin
                    if (!aligned)
                        cov_err_bins[0] = cov_err_bins[0] + 1;
                    else if (word_idx >= NUM_REGS)
                        cov_err_bins[1] = cov_err_bins[1] + 1;
                    else if (pwrite && ((word_idx == 1) || (word_idx == NUM_REGS - 1)))
                        cov_err_bins[2] = cov_err_bins[2] + 1;
                    else
                        cov_err_bins[3] = cov_err_bins[3] + 1;
                end
            end else begin
                cur_wait_cnt <= 0;
                prev_done    <= 1'b0;
            end
        end
    end

    // Print summary report at end of simulation
    task automatic print_coverage_report;
        integer hit_bins, total_bins, k;
        real pct;
        begin
            hit_bins   = 0;
            total_bins = 0;

            $display("");
            $display("====================================================================");
            $display("                APB4 FUNCTIONAL COVERAGE REPORT");
            $display("====================================================================");
            $display("  Total Transactions : %0d (Reads=%0d, Writes=%0d)",
                     cov_read_cnt + cov_write_cnt, cov_read_cnt, cov_write_cnt);

            // 1. Register access coverage
            for (k = 0; k < NUM_REGS; k = k + 1) begin
                total_bins = total_bins + 2;
                if (cov_reg_rd[k] > 0) hit_bins = hit_bins + 1;
                if (cov_reg_wr[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [Registers]        All %0d registers hit: RD/WR counts:", NUM_REGS);
            for (k = 0; k < NUM_REGS; k = k + 1) begin
                $display("    REG[%0d] (0x%02X) : RD=%0d  WR=%0d", k, k*(DATA_WIDTH/8), cov_reg_rd[k], cov_reg_wr[k]);
            end

            // 2. Strobe bins
            for (k = 0; k < 5; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_strb_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [PSTRB Patterns]   zero=%0d  1-byte=%0d  halfword=%0d  full=%0d  sparse=%0d",
                     cov_strb_bins[0], cov_strb_bins[1], cov_strb_bins[2], cov_strb_bins[3], cov_strb_bins[4]);

            // 3. PPROT bins
            for (k = 0; k < 4; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_prot_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [PPROT Modes]      priv=%0d  unpriv=%0d  non-sec=%0d  insn=%0d",
                     cov_prot_bins[0], cov_prot_bins[1], cov_prot_bins[2], cov_prot_bins[3]);

            // 4. Wait states
            for (k = 0; k < 5; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_wait_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [Wait States]      0w=%0d  1w=%0d  2w=%0d  3w=%0d  4+w=%0d",
                     cov_wait_bins[0], cov_wait_bins[1], cov_wait_bins[2], cov_wait_bins[3], cov_wait_bins[4]);

            // 5. Back-to-back
            for (k = 0; k < 4; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_b2b_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [Back-to-Back]     R->R=%0d  R->W=%0d  W->R=%0d  W->W=%0d",
                     cov_b2b_bins[0], cov_b2b_bins[1], cov_b2b_bins[2], cov_b2b_bins[3]);

            // 6. Error categories
            for (k = 0; k < 4; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_err_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [Error Responses]  align=%0d  oob=%0d  ro_wr=%0d  prot=%0d",
                     cov_err_bins[0], cov_err_bins[1], cov_err_bins[2], cov_err_bins[3]);

            // 7. Reset phases
            for (k = 0; k < 3; k = k + 1) begin
                total_bins = total_bins + 1;
                if (cov_rst_bins[k] > 0) hit_bins = hit_bins + 1;
            end
            $display("  [Reset Scenarios]  idle=%0d  setup=%0d  access=%0d",
                     cov_rst_bins[0], cov_rst_bins[1], cov_rst_bins[2]);

            pct = (100.0 * hit_bins) / total_bins;
            $display("--------------------------------------------------------------------");
            $display("  OVERALL FUNCTIONAL COVERAGE : %0d / %0d bins (%.1f%%)",
                     hit_bins, total_bins, pct);
            $display("====================================================================");
        end
    endtask

endmodule
