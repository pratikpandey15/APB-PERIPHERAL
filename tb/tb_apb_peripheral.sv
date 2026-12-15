//==============================================================================
// Module      : tb_apb_peripheral
// Project     : Configurable AMBA APB4 Peripheral Controller
// Description : Self-checking SystemVerilog verification environment with
//               AMBA APB4 master BFM, golden scoreboard, protocol assertions,
//               functional coverage, directed tests, error/wait/reset tests,
//               and constrained-random stress testing.
//==============================================================================
`timescale 1ns/1ps

module tb_apb_peripheral;

    //--------------------------------------------------------------------------
    // Testbench Parameters (overridable via iverilog -P for regression runs)
    //--------------------------------------------------------------------------
    parameter int          ADDR_WIDTH    = 12;
    parameter int          DATA_WIDTH    = 32;
    parameter int          NUM_REGS      = 8;
    parameter int          WAIT_STATES   = 0;
    parameter bit          EN_PROT_CHECK = 1'b1;
    parameter logic [31:0] PERIPH_ID     = 32'hA4B0_0100;

    localparam int STRB_WIDTH  = DATA_WIDTH / 8;
    localparam int BYTE_OFFSET = (STRB_WIDTH > 1) ? $clog2(STRB_WIDTH) : 0;
    localparam time CLK_PERIOD = 10; // 100 MHz PCLK

    // Register byte addresses
    localparam logic [ADDR_WIDTH-1:0] ADDR_CTRL       = 0 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_STATUS     = 1 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_INT_EN     = 2 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_INT_STATUS = 3 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_DATA0      = 4 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_DATA1      = 5 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_DATA2      = 6 * STRB_WIDTH;
    localparam logic [ADDR_WIDTH-1:0] ADDR_PERIPH_ID  = (NUM_REGS - 1) * STRB_WIDTH;

    //--------------------------------------------------------------------------
    // DUT Interface Signals
    //--------------------------------------------------------------------------
    logic                    pclk;
    logic                    presetn;
    logic                    psel;
    logic                    penable;
    logic                    pwrite;
    logic [ADDR_WIDTH-1:0]   paddr;
    logic [DATA_WIDTH-1:0]   pwdata;
    logic [STRB_WIDTH-1:0]   pstrb;
    logic [2:0]              pprot;

    logic                    pready;
    logic [DATA_WIDTH-1:0]   prdata;
    logic                    pslverr;
    logic                    irq_o;

    // Scoreboard counters
    integer tests_passed;
    integer tests_failed;
    integer total_checks;

    // Golden reference model state (for randomized stress testing)
    logic [DATA_WIDTH-1:0]   gold_regs [0:NUM_REGS-1];
    logic [2:0]              gold_int_status;
    logic [2:0]              gold_int_en;
    logic [7:0]              gold_ctrl;
    logic                    gold_last_err;
    logic [7:0]              gold_txn_cnt;
    logic [7:0]              gold_err_cnt;

    //--------------------------------------------------------------------------
    // Clock Generation
    //--------------------------------------------------------------------------
    initial pclk = 1'b0;
    always #(CLK_PERIOD/2) pclk = ~pclk;

    //--------------------------------------------------------------------------
    // DUT Instantiation
    //--------------------------------------------------------------------------
    apb_peripheral_top #(
        .ADDR_WIDTH    (ADDR_WIDTH),
        .DATA_WIDTH    (DATA_WIDTH),
        .NUM_REGS      (NUM_REGS),
        .WAIT_STATES   (WAIT_STATES),
        .EN_PROT_CHECK (EN_PROT_CHECK),
        .PERIPH_ID     (PERIPH_ID)
    ) dut (
        .pclk    (pclk),
        .presetn (presetn),
        .psel    (psel),
        .penable (penable),
        .pwrite  (pwrite),
        .paddr   (paddr),
        .pwdata  (pwdata),
        .pstrb   (pstrb),
        .pprot   (pprot),
        .pready  (pready),
        .prdata  (prdata),
        .pslverr (pslverr),
        .irq_o   (irq_o)
    );

    //--------------------------------------------------------------------------
    // Protocol Assertion Monitor
    //--------------------------------------------------------------------------
    apb_protocol_assertions #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .MAX_WAIT   (32)
    ) u_assertions (
        .pclk    (pclk),
        .presetn (presetn),
        .psel    (psel),
        .penable (penable),
        .pwrite  (pwrite),
        .paddr   (paddr),
        .pwdata  (pwdata),
        .pstrb   (pstrb),
        .pprot   (pprot),
        .pready  (pready),
        .prdata  (prdata),
        .pslverr (pslverr),
        .irq_o   (irq_o)
    );

    //--------------------------------------------------------------------------
    // Functional Coverage Collector
    //--------------------------------------------------------------------------
    apb_coverage #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_REGS   (NUM_REGS)
    ) u_coverage (
        .pclk    (pclk),
        .presetn (presetn),
        .psel    (psel),
        .penable (penable),
        .pwrite  (pwrite),
        .paddr   (paddr),
        .pstrb   (pstrb),
        .pprot   (pprot),
        .pready  (pready),
        .pslverr (pslverr)
    );

    //--------------------------------------------------------------------------
    // Waveform Dump (VCD for GTKWave)
    //--------------------------------------------------------------------------
    initial begin
        $dumpfile("sim/apb_peripheral.vcd");
        $dumpvars(0, tb_apb_peripheral);
    end

    //--------------------------------------------------------------------------
    // Scoreboard & Helper Tasks
    //--------------------------------------------------------------------------
    task automatic check_eq(
        input logic [DATA_WIDTH-1:0] actual,
        input logic [DATA_WIDTH-1:0] expected,
        input string                 label
    );
        begin
            total_checks = total_checks + 1;
            if (actual === expected) begin
                tests_passed = tests_passed + 1;
            end else begin
                tests_failed = tests_failed + 1;
                $display("[FAIL] t=%0t | %s : got=0x%08X exp=0x%08X", $time, label, actual, expected);
            end
        end
    endtask

    task automatic check_bit(
        input logic  actual,
        input logic  expected,
        input string label
    );
        begin
            total_checks = total_checks + 1;
            if (actual === expected) begin
                tests_passed = tests_passed + 1;
            end else begin
                tests_failed = tests_failed + 1;
                $display("[FAIL] t=%0t | %s : got=%b exp=%b", $time, label, actual, expected);
            end
        end
    endtask

    task automatic bus_idle;
        begin
            psel    <= 1'b0;
            penable <= 1'b0;
            pwrite  <= 1'b0;
            paddr   <= {ADDR_WIDTH{1'b0}};
            pwdata  <= {DATA_WIDTH{1'b0}};
            pstrb   <= {STRB_WIDTH{1'b0}};
            pprot   <= 3'b001; // Privileged, Secure, Data
        end
    endtask

    task automatic apply_reset(input integer cycles);
        integer c;
        begin
            presetn <= 1'b0;
            bus_idle();
            for (c = 0; c < cycles; c = c + 1) begin
                @(posedge pclk);
            end
            #1;
            presetn <= 1'b1;
            @(posedge pclk);
        end
    endtask

    //--------------------------------------------------------------------------
    // AMBA APB4 Master BFM: Single Transfer (with optional keep_sel for B2B)
    //--------------------------------------------------------------------------
    task automatic apb_transfer(
        input  logic                  write_en,
        input  logic [ADDR_WIDTH-1:0] addr,
        input  logic [DATA_WIDTH-1:0] wdata,
        input  logic [STRB_WIDTH-1:0] strb,
        input  logic [2:0]            prot,
        input  logic                  back_to_back,
        output logic [DATA_WIDTH-1:0] rdata,
        output logic                  slverr,
        output integer                observed_waits
    );
        begin
            observed_waits = 0;

            // T1: SETUP Phase (drive synchronously after posedge)
            @(posedge pclk);
            #1;
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= write_en;
            paddr   <= addr;
            pwdata  <= write_en ? wdata : {DATA_WIDTH{1'b0}};
            pstrb   <= write_en ? strb  : {STRB_WIDTH{1'b0}};
            pprot   <= prot;

            // T2: ACCESS Phase
            @(posedge pclk);
            #1;
            penable <= 1'b1;

            // Sample at posedge until PREADY == 1
            @(posedge pclk);
            while (pready !== 1'b1) begin
                observed_waits = observed_waits + 1;
                @(posedge pclk);
            end

            // Capture slave response at the completing rising edge
            rdata  = prdata;
            slverr = pslverr;

            // Return to IDLE unless caller immediately issues a back-to-back SETUP
            if (!back_to_back) begin
                #1;
                psel    <= 1'b0;
                penable <= 1'b0;
                pstrb   <= {STRB_WIDTH{1'b0}};
            end
        end
    endtask

    // Back-to-back continuation transfer (starts SETUP immediately without extra clock)
    task automatic apb_b2b_next(
        input  logic                  write_en,
        input  logic [ADDR_WIDTH-1:0] addr,
        input  logic [DATA_WIDTH-1:0] wdata,
        input  logic [STRB_WIDTH-1:0] strb,
        input  logic [2:0]            prot,
        input  logic                  more_b2b,
        output logic [DATA_WIDTH-1:0] rdata,
        output logic                  slverr,
        output integer                observed_waits
    );
        begin
            observed_waits = 0;

            // Immediately transition to SETUP phase after previous completing posedge
            #1;
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= write_en;
            paddr   <= addr;
            pwdata  <= write_en ? wdata : {DATA_WIDTH{1'b0}};
            pstrb   <= write_en ? strb  : {STRB_WIDTH{1'b0}};
            pprot   <= prot;

            // Next edge -> ACCESS phase
            @(posedge pclk);
            #1;
            penable <= 1'b1;

            @(posedge pclk);
            while (pready !== 1'b1) begin
                observed_waits = observed_waits + 1;
                @(posedge pclk);
            end

            rdata  = prdata;
            slverr = pslverr;

            if (!more_b2b) begin
                #1;
                psel    <= 1'b0;
                penable <= 1'b0;
                pstrb   <= {STRB_WIDTH{1'b0}};
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Golden Reference Reset & Step (for Randomized Verification)
    //--------------------------------------------------------------------------
    task automatic gold_reset;
        integer r;
        begin
            gold_ctrl       = 8'h01;
            gold_int_en     = 3'b000;
            gold_int_status = 3'b000;
            gold_last_err   = 1'b0;
            gold_txn_cnt    = 8'd0;
            gold_err_cnt    = 8'd0;
            for (r = 0; r < NUM_REGS; r = r + 1) begin
                gold_regs[r] = {DATA_WIDTH{1'b0}};
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Verification Sequence (11 Comprehensive Test Suites)
    //--------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] rdata;
    logic                  err;
    integer                waits;
    integer                i, b, iter;
    integer                seed;

    // Random test variables
    logic                  r_wr;
    logic [ADDR_WIDTH-1:0] r_addr;
    logic [DATA_WIDTH-1:0] r_wdata;
    logic [STRB_WIDTH-1:0] r_strb;
    logic [2:0]            r_prot;
    logic                  exp_err;
    logic [DATA_WIDTH-1:0] exp_rdata;
    integer                r_idx;
    logic                  r_align;
    logic                  r_in_range;
    logic                  r_is_ro;
    logic                  r_is_w1c;
    logic                  r_prot_err;
    logic [2:0]            w1c_mask;
    logic                  hw_wr, hw_rd;

    initial begin
        tests_passed = 0;
        tests_failed = 0;
        total_checks = 0;
        seed         = 32'hCAFE_BABE;

        $display("====================================================================");
        $display("  AMBA APB4 PERIPHERAL CONTROLLER - VERIFICATION SUITE");
        $display("  Params: ADDR_W=%0d DATA_W=%0d NUM_REGS=%0d WAIT_STATES=%0d PROT=%0d",
                 ADDR_WIDTH, DATA_WIDTH, NUM_REGS, WAIT_STATES, EN_PROT_CHECK);
        $display("====================================================================");

        //----------------------------------------------------------------------
        // TEST 1: Initial Reset & Default Register Values
        //----------------------------------------------------------------------
        $display("[TEST 01] Reset state & default register values...");
        apply_reset(4);

        check_bit(irq_o,   1'b0, "T1: irq_o low after reset");
        check_bit(pslverr, 1'b0, "T1: pslverr low after reset");

        apb_transfer(1'b0, ADDR_CTRL, 32'h0, 4'h0, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T1: Read CTRL no err");
        check_eq(rdata, 32'h0000_0001, "T1: CTRL reset value == 0x1");

        apb_transfer(1'b0, ADDR_PERIPH_ID, 32'h0, 4'h0, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T1: Read PERIPH_ID no err");
        check_eq(rdata, PERIPH_ID[DATA_WIDTH-1:0], "T1: PERIPH_ID matches parameter");

        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'h0, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h0000_0000, "T1: DATA0 reset value == 0");

        //----------------------------------------------------------------------
        // TEST 2: Directed Read/Write Across All General-Purpose Registers
        //----------------------------------------------------------------------
        $display("[TEST 02] Directed full-word Read/Write across all DATA registers...");
        for (i = 4; i < NUM_REGS - 1; i = i + 1) begin
            apb_transfer(1'b1, i * STRB_WIDTH, 32'hA5A5_0000 | (i * 32'h11), {STRB_WIDTH{1'b1}}, 3'b001, 1'b0, rdata, err, waits);
            check_bit(err, 1'b0, "T2: Write DATA[i] no err");
        end
        for (i = 4; i < NUM_REGS - 1; i = i + 1) begin
            apb_transfer(1'b0, i * STRB_WIDTH, 32'h0, {STRB_WIDTH{1'b0}}, 3'b001, 1'b0, rdata, err, waits);
            check_bit(err, 1'b0, "T2: Read DATA[i] no err");
            check_eq(rdata, 32'hA5A5_0000 | (i * 32'h11), "T2: Readback DATA[i] matches");
        end

        //----------------------------------------------------------------------
        // TEST 3: APB4 Byte-Strobe (PSTRB) Tests
        //----------------------------------------------------------------------
        $display("[TEST 03] APB4 Byte-Strobe (PSTRB) lane masking tests...");
        // Seed DATA0 = 0x11223344
        apb_transfer(1'b1, ADDR_DATA0, 32'h1122_3344, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        // Byte 0 only
        apb_transfer(1'b1, ADDR_DATA0, 32'hDEAD_BEEF, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h1122_33EF, "T3: PSTRB=0001 updates byte 0 only");

        // Byte 1 only
        apb_transfer(1'b1, ADDR_DATA0, 32'hDEAD_BE00, 4'b0010, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h1122_BEEF, "T3: PSTRB=0010 updates byte 1 only");

        // Byte 2 only
        apb_transfer(1'b1, ADDR_DATA0, 32'h00AD_0000, 4'b0100, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h11AD_BEEF, "T3: PSTRB=0100 updates byte 2 only");

        // Byte 3 only
        apb_transfer(1'b1, ADDR_DATA0, 32'hDE00_0000, 4'b1000, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hDEAD_BEEF, "T3: PSTRB=1000 updates byte 3 only");

        // Lower halfword (0011)
        apb_transfer(1'b1, ADDR_DATA0, 32'h0000_CAFE, 4'b0011, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hDEAD_CAFE, "T3: PSTRB=0011 updates lower halfword");

        // Upper halfword (1100)
        apb_transfer(1'b1, ADDR_DATA0, 32'h1234_0000, 4'b1100, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h1234_CAFE, "T3: PSTRB=1100 updates upper halfword");

        // Sparse pattern (1010)
        apb_transfer(1'b1, ADDR_DATA0, 32'hAA00_BB00, 4'b1010, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hAA34_BBFE, "T3: PSTRB=1010 updates sparse lanes");

        // Zero strobe (0000) — valid no-op write per APB4
        apb_transfer(1'b1, ADDR_DATA0, 32'hFFFF_FFFF, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T3: PSTRB=0000 returns no error");
        apb_transfer(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hAA34_BBFE, "T3: PSTRB=0000 leaves register untouched");

        //----------------------------------------------------------------------
        // TEST 4: Back-to-Back Transactions (W->W, W->R, R->R, R->W)
        //----------------------------------------------------------------------
        $display("[TEST 04] Back-to-back zero-idle transactions (W->W, W->R, R->R, R->W)...");
        apb_transfer(1'b1, ADDR_DATA0, 32'hCAFE_0001, 4'b1111, 3'b001, 1'b1, rdata, err, waits);
        check_bit(err, 1'b0, "T4: B2B #1 (W) ok");
        apb_b2b_next(1'b1, ADDR_DATA1, 32'hCAFE_0002, 4'b1111, 3'b001, 1'b1, rdata, err, waits);
        check_bit(err, 1'b0, "T4: B2B #2 (W->W) ok");
        apb_b2b_next(1'b0, ADDR_DATA0, 32'h0,         4'b0000, 3'b001, 1'b1, rdata, err, waits);
        check_eq(rdata, 32'hCAFE_0001, "T4: B2B #3 (W->R) reads DATA0");
        apb_b2b_next(1'b0, ADDR_DATA1, 32'h0,         4'b0000, 3'b001, 1'b1, rdata, err, waits);
        check_eq(rdata, 32'hCAFE_0002, "T4: B2B #4 (R->R) reads DATA1");
        apb_b2b_next(1'b1, ADDR_DATA2, 32'hCAFE_0003, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T4: B2B #5 (R->W) ok");
        apb_transfer(1'b0, ADDR_DATA2, 32'h0,         4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hCAFE_0003, "T4: B2B #5 write committed cleanly");

        //----------------------------------------------------------------------
        // TEST 5: Invalid Address Tests (Out-of-Range & Unaligned)
        //----------------------------------------------------------------------
        $display("[TEST 05] Invalid address tests (Out-of-Range & Unaligned)...");
        // Out-of-range write
        apb_transfer(1'b1, NUM_REGS * STRB_WIDTH, 32'hBAD0_0001, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T5: OOB write asserts PSLVERR");

        // Out-of-range read
        apb_transfer(1'b0, (NUM_REGS + 5) * STRB_WIDTH, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T5: OOB read asserts PSLVERR");
        check_eq(rdata, 32'h0000_0000, "T5: OOB read masks PRDATA to zero");

        // Unaligned write (offset +1, +2, +3)
        apb_transfer(1'b1, ADDR_DATA0 + 1, 32'hBAD0_0002, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T5: Unaligned +1 write asserts PSLVERR");

        // Unaligned read
        apb_transfer(1'b0, ADDR_DATA0 + 2, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T5: Unaligned +2 read asserts PSLVERR");
        check_eq(rdata, 32'h0000_0000, "T5: Unaligned read masks PRDATA to zero");

        // Confirm DATA0 was NOT corrupted by failed unaligned write
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'hCAFE_0001, "T5: DATA0 uncorrupted after unaligned error");

        //----------------------------------------------------------------------
        // TEST 6: Read-Only Register Write Protection
        //----------------------------------------------------------------------
        $display("[TEST 06] Read-Only register write protection (STATUS, PERIPH_ID)...");
        apb_transfer(1'b1, ADDR_STATUS, 32'hFFFF_FFFF, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T6: Write to STATUS asserts PSLVERR");

        apb_transfer(1'b1, ADDR_PERIPH_ID, 32'h1234_5678, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T6: Write to PERIPH_ID asserts PSLVERR");

        apb_transfer(1'b0, ADDR_PERIPH_ID, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, PERIPH_ID[DATA_WIDTH-1:0], "T6: PERIPH_ID unchanged after rejected write");

        //----------------------------------------------------------------------
        // TEST 7: APB4 PPROT Protection Signal Enforcement
        //----------------------------------------------------------------------
        $display("[TEST 07] APB4 PPROT protection enforcement (INSN, PRIV_ONLY, SEC_ONLY)...");
        // 7a. Instruction access (PPROT[2]=1) rejected even with default CTRL
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b101, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T7a: Instruction read (PPROT[2]=1) triggers PSLVERR");

        apb_transfer(1'b1, ADDR_DATA0, 32'h9999_9999, 4'b1111, 3'b101, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T7a: Instruction write (PPROT[2]=1) triggers PSLVERR");

        // 7b. Enable PRIV_ONLY (CTRL[1]=1) and SEC_ONLY (CTRL[2]=1)
        apb_transfer(1'b1, ADDR_CTRL, 32'h0000_0007, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T7b: Enable PRIV_ONLY + SEC_ONLY via privileged secure write");

        // Unprivileged secure write (PPROT = 3'b000) -> PSLVERR
        apb_transfer(1'b1, ADDR_DATA0, 32'h5555_5555, 4'b1111, 3'b000, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T7b: Unprivileged write rejected when PRIV_ONLY=1");

        // Unprivileged secure read (PPROT = 3'b000) -> allowed (PRIV_ONLY gates writes)
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b000, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T7b: Unprivileged secure read succeeds");
        check_eq(rdata, 32'hCAFE_0001, "T7b: DATA0 preserved after unpriv write reject");

        // Non-secure privileged read/write (PPROT = 3'b011) -> rejected when SEC_ONLY=1
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b011, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T7c: Non-secure read rejected when SEC_ONLY=1");
        apb_transfer(1'b1, ADDR_DATA0, 32'h7777_7777, 4'b1111, 3'b011, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T7c: Non-secure write rejected when SEC_ONLY=1");

        // Restore CTRL to normal mode (EN=1, PRIV_ONLY=0, SEC_ONLY=0, WAIT_CFG=0)
        apb_transfer(1'b1, ADDR_CTRL, 32'h0000_0001, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b0, "T7d: Restore CTRL=0x01");

        //----------------------------------------------------------------------
        // TEST 8: Interrupts (INT_EN, INT_STATUS W1C, irq_o)
        //----------------------------------------------------------------------
        $display("[TEST 08] Interrupt controller & W1C semantics...");
        // Clear all pending interrupts via W1C
        apb_transfer(1'b1, ADDR_INT_STATUS, 32'h0000_0007, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        // Enable ERR_IRQ (bit 0) and WR_IRQ (bit 1)
        apb_transfer(1'b1, ADDR_INT_EN, 32'h0000_0003, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        // That write to INT_EN itself generates WR_IRQ -> irq_o should assert!
        @(posedge pclk);
        check_bit(irq_o, 1'b1, "T8: irq_o asserted after enabled write event");

        // Read INT_STATUS -> WR_IRQ (bit 1) should be 1
        apb_transfer(1'b0, ADDR_INT_STATUS, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_bit(rdata[1], 1'b1, "T8: INT_STATUS.WR_IRQ == 1");

        // Clear WR_IRQ (bit 1) only; writing 0 to bit 2 leaves RD_IRQ set
        apb_transfer(1'b1, ADDR_INT_STATUS, 32'h0000_0002, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        @(posedge pclk);
        check_bit(irq_o, 1'b0, "T8: irq_o deasserted after W1C clear of WR_IRQ");

        // Trigger error -> ERR_IRQ sets and drives irq_o
        apb_transfer(1'b0, NUM_REGS * STRB_WIDTH, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_bit(err, 1'b1, "T8: OOB triggers error");
        @(posedge pclk);
        check_bit(irq_o, 1'b1, "T8: irq_o asserted on ERR_IRQ");

        // Clear ERR_IRQ & disable interrupts for subsequent tests
        apb_transfer(1'b1, ADDR_INT_STATUS, 32'h0000_0007, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        apb_transfer(1'b1, ADDR_INT_EN,     32'h0000_0000, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        @(posedge pclk);
        check_bit(irq_o, 1'b0, "T8: irq_o deasserted when INT_EN=0");

        //----------------------------------------------------------------------
        // TEST 9: Wait-State Testing (0, 1, 2, 3, 5 wait cycles + B2B)
        //----------------------------------------------------------------------
        $display("[TEST 09] Programmable wait-state tests (0, 1, 2, 3, 5 cycles)...");
        begin : blk_wait_tests
            integer w_cfg;
            integer wait_list [0:4];
            wait_list[0] = 0;
            wait_list[1] = 1;
            wait_list[2] = 2;
            wait_list[3] = 3;
            wait_list[4] = 5;

            for (i = 0; i < 5; i = i + 1) begin
                w_cfg = wait_list[i];
                // Configure CTRL.WAIT_CFG = w_cfg
                apb_transfer(1'b1, ADDR_CTRL, {24'h0, w_cfg[3:0], 4'h1}, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
                check_bit(err, 1'b0, "T9: Write CTRL.WAIT_CFG ok");

                // Write with configured wait states
                apb_transfer(1'b1, ADDR_DATA1, 32'h5A00_0000 | w_cfg, 4'b1111, 3'b001, 1'b1, rdata, err, waits);
                check_eq(waits, WAIT_STATES + w_cfg, "T9: Observed write wait cycles match config");

                // Back-to-back read with same wait states
                apb_b2b_next(1'b0, ADDR_DATA1, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
                check_eq(waits, WAIT_STATES + w_cfg, "T9: Observed B2B read wait cycles match config");
                check_eq(rdata, 32'h5A00_0000 | w_cfg, "T9: Read data accurate under wait states");
            end

            // Restore CTRL.WAIT_CFG = 0
            apb_transfer(1'b1, ADDR_CTRL, 32'h0000_0001, 4'b0001, 3'b001, 1'b0, rdata, err, waits);
        end

        //----------------------------------------------------------------------
        // TEST 10: Asynchronous Reset During IDLE, SETUP, and ACCESS Wait State
        //----------------------------------------------------------------------
        $display("[TEST 10] Reset during IDLE, SETUP, and stalled ACCESS wait state...");
        // 10a. Reset in IDLE
        apb_transfer(1'b1, ADDR_DATA0, 32'hABCD_1234, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        @(posedge pclk);
        apply_reset(2);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h0000_0000, "T10a: DATA0 cleared after IDLE reset");

        // 10b. Reset during SETUP phase
        apb_transfer(1'b1, ADDR_DATA0, 32'h1111_2222, 4'b1111, 3'b001, 1'b0, rdata, err, waits);
        @(posedge pclk); #1;
        psel    <= 1'b1;
        penable <= 1'b0;
        pwrite  <= 1'b1;
        paddr   <= ADDR_DATA1;
        pwdata  <= 32'h3333_4444;
        pstrb   <= 4'b1111;
        pprot   <= 3'b001;
        @(posedge pclk); // Now in SETUP
        #2;
        presetn <= 1'b0; // Async reset asserted mid-SETUP!
        bus_idle();
        repeat (2) @(posedge pclk);
        #1; presetn <= 1'b1;
        @(posedge pclk);
        apb_transfer(1'b0, ADDR_DATA0, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h0000_0000, "T10b: DATA0 cleared after SETUP reset");
        apb_transfer(1'b0, ADDR_DATA1, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h0000_0000, "T10b: Aborted SETUP write did not commit");

        // 10c. Reset mid-ACCESS during multi-cycle wait state
        apb_transfer(1'b1, ADDR_CTRL, 32'h0000_0041, 4'b0001, 3'b001, 1'b0, rdata, err, waits); // 4 wait cycles
        @(posedge pclk); #1;
        psel    <= 1'b1;
        penable <= 1'b0;
        pwrite  <= 1'b1;
        paddr   <= ADDR_DATA2;
        pwdata  <= 32'h9988_7766;
        pstrb   <= 4'b1111;
        pprot   <= 3'b001;
        @(posedge pclk); #1;
        penable <= 1'b1; // Enter ACCESS phase
        repeat (2) @(posedge pclk); // Stalled in wait state
        #2;
        presetn <= 1'b0; // Async reset mid-wait-state!
        bus_idle();
        repeat (2) @(posedge pclk);
        #1; presetn <= 1'b1;
        @(posedge pclk);
        // Verify recovery: CTRL back to 0x01 (0 runtime waits), DATA2 == 0
        apb_transfer(1'b0, ADDR_CTRL, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(waits, WAIT_STATES, "T10c: Wait counter recovered cleanly after mid-ACCESS reset");
        check_eq(rdata, 32'h0000_0001, "T10c: CTRL reset to 0x01 after mid-ACCESS reset");
        apb_transfer(1'b0, ADDR_DATA2, 32'h0, 4'b0000, 3'b001, 1'b0, rdata, err, waits);
        check_eq(rdata, 32'h0000_0000, "T10c: Aborted ACCESS write did not commit");

        //----------------------------------------------------------------------
        // TEST 11: Constrained-Random Stress Test (200 Transactions + Golden Model)
        //----------------------------------------------------------------------
        $display("[TEST 11] Constrained-random stress test (200 transactions vs golden model)...");
        apply_reset(3);
        gold_reset();

        for (iter = 0; iter < 200; iter = iter + 1) begin
            r_wr    = $random(seed) & 1'b1;
            r_wdata = $random(seed);
            r_strb  = r_wr ? ($random(seed) & {STRB_WIDTH{1'b1}}) : {STRB_WIDTH{1'b0}};

            // 80% normal privileged/secure data, 20% random PPROT combinations
            if (($unsigned($random(seed)) % 10) < 8)
                r_prot = 3'b001;
            else
                r_prot = $random(seed) & 3'b111;

            // 85% legal word-aligned addresses, 10% OOB, 5% unaligned
            case ($unsigned($random(seed)) % 20)
                0, 1:    r_addr = (NUM_REGS + ($unsigned($random(seed)) % 4)) * STRB_WIDTH; // OOB
                2:       r_addr = (($unsigned($random(seed)) % NUM_REGS) * STRB_WIDTH) + 1; // Unaligned
                default: r_addr = ($unsigned($random(seed)) % NUM_REGS) * STRB_WIDTH;
            endcase

            // Keep random CTRL.WAIT_CFG modest (0..3) so simulation stays fast
            if (r_wr && (r_addr == ADDR_CTRL)) begin
                r_wdata[7:4] = $unsigned($random(seed)) % 4;
            end

            // Execute real APB4 transaction
            apb_transfer(r_wr, r_addr, r_wdata, r_strb, r_prot, 1'b0, rdata, err, waits);

            // Predict golden outcome
            r_align    = (BYTE_OFFSET > 0) ? (r_addr[BYTE_OFFSET-1:0] == {BYTE_OFFSET{1'b0}}) : 1'b1;
            r_idx      = r_addr >> BYTE_OFFSET;
            r_in_range = (r_idx < NUM_REGS);
            r_is_ro    = r_align && r_in_range && ((r_idx == 1) || (r_idx == NUM_REGS - 1));
            r_is_w1c   = r_align && r_in_range && (r_idx == 3);

            if (EN_PROT_CHECK) begin
                r_prot_err = r_prot[2] ||
                             (gold_ctrl[1] && r_wr && !r_prot[0]) ||
                             (gold_ctrl[2] && r_prot[1]);
            end else begin
                r_prot_err = 1'b0;
            end

            exp_err = (!r_align) || (!r_in_range) || (r_wr && r_is_ro) || r_prot_err;

            // Predict expected read data BEFORE post-edge register updates
            if (!r_wr && !exp_err) begin
                case (r_idx)
                    0:          exp_rdata = {{(DATA_WIDTH-8){1'b0}}, (gold_ctrl & 8'hF7)};
                    1:          exp_rdata = {{(DATA_WIDTH-24){1'b0}}, gold_err_cnt, gold_txn_cnt, 6'd0, gold_last_err, 1'b1};
                    2:          exp_rdata = {{(DATA_WIDTH-3){1'b0}}, gold_int_en};
                    3:          exp_rdata = {{(DATA_WIDTH-3){1'b0}}, gold_int_status};
                    NUM_REGS-1: exp_rdata = PERIPH_ID[DATA_WIDTH-1:0];
                    default:    exp_rdata = gold_regs[r_idx];
                endcase
            end else begin
                exp_rdata = {DATA_WIDTH{1'b0}};
            end

            check_bit(err, exp_err, "T11: Random PSLVERR matches golden model");
            if (!r_wr) begin
                check_eq(rdata, exp_rdata, "T11: Random PRDATA matches golden model");
            end

            // Update golden state identically to DUT on completing clock edge
            w1c_mask = (r_wr && !exp_err && r_is_w1c && r_strb[0]) ? r_wdata[2:0] : 3'b000;
            hw_wr    = gold_ctrl[0] && (!exp_err) && r_wr && !r_is_w1c;
            hw_rd    = gold_ctrl[0] && (!exp_err) && (!r_wr);

            if (r_wr && !exp_err) begin
                if (r_idx == 0) begin
                    if (r_strb[0]) gold_ctrl = r_wdata[7:0];
                end else if (r_idx == 2) begin
                    if (r_strb[0]) gold_int_en = r_wdata[2:0];
                end else if (r_idx >= 4 && r_idx < NUM_REGS - 1) begin
                    for (b = 0; b < STRB_WIDTH; b = b + 1) begin
                        if (r_strb[b]) gold_regs[r_idx][b*8 +: 8] = r_wdata[b*8 +: 8];
                    end
                end
            end

            gold_int_status[0] = (gold_int_status[0] & ~w1c_mask[0]) | exp_err;
            gold_int_status[1] = (gold_int_status[1] & ~w1c_mask[1]) | hw_wr;
            gold_int_status[2] = (gold_int_status[2] & ~w1c_mask[2]) | hw_rd;

            if (exp_err) begin
                gold_last_err = 1'b1;
                gold_err_cnt  = gold_err_cnt + 8'd1;
            end else if (w1c_mask[0]) begin
                gold_last_err = 1'b0;
            end
            if (!exp_err) begin
                gold_txn_cnt = gold_txn_cnt + 8'd1;
            end
        end

        //----------------------------------------------------------------------
        // Final Reports
        //----------------------------------------------------------------------
        repeat (4) @(posedge pclk);
        u_coverage.print_coverage_report();

        $display("");
        $display("====================================================================");
        $display("                    SIMULATION SUMMARY");
        $display("====================================================================");
        $display("  Scoreboard Checks  : %0d total | %0d PASSED | %0d FAILED",
                 total_checks, tests_passed, tests_failed);
        $display("  Protocol Assertions: %0d checks | %0d VIOLATIONS",
                 u_assertions.checks_executed, u_assertions.assertion_errors);
        if ((tests_failed == 0) && (u_assertions.assertion_errors == 0)) begin
            $display("  RESULT             : *** ALL TESTS PASSED ***");
        end else begin
            $display("  RESULT             : *** VERIFICATION FAILED ***");
        end
        $display("====================================================================");

        if ((tests_failed != 0) || (u_assertions.assertion_errors != 0)) begin
            $fatal(1, "Verification failed with %0d scoreboard errors and %0d assertion errors.",
                   tests_failed, u_assertions.assertion_errors);
        end
        $finish;
    end

endmodule
