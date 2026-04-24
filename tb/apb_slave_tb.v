`timescale 1ns/1ps

module apb_slave_tb;

    // -----------------------------------------------------------------------
    // DUT parameters
    // -----------------------------------------------------------------------
    localparam ADDR_WIDTH = 32;
    localparam DATA_WIDTH = 32;
    localparam NUM_REGS   = 16;

    // -----------------------------------------------------------------------
    // Clock & reset
    // -----------------------------------------------------------------------
    reg PCLK    = 0;
    reg PRESETn = 0;
    always #5 PCLK = ~PCLK;  // 100 MHz

    // -----------------------------------------------------------------------
    // APB bus signals
    // -----------------------------------------------------------------------
    reg  [ADDR_WIDTH-1:0] PADDR;
    reg  [2:0]            PPROT;
    reg                   PSEL;
    reg                   PENABLE;
    reg                   PWRITE;
    reg  [DATA_WIDTH-1:0] PWDATA;
    reg  [DATA_WIDTH/8-1:0] PSTRB;

    wire [DATA_WIDTH-1:0] PRDATA;
    wire                  PREADY;
    wire                  PSLVERR;

    // -----------------------------------------------------------------------
    // DUT instantiation
    // -----------------------------------------------------------------------
    apb_slave #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .NUM_REGS  (NUM_REGS)
    ) dut (
        .PCLK   (PCLK),
        .PRESETn(PRESETn),
        .PADDR  (PADDR),
        .PPROT  (PPROT),
        .PSEL   (PSEL),
        .PENABLE(PENABLE),
        .PWRITE (PWRITE),
        .PWDATA (PWDATA),
        .PSTRB  (PSTRB),
        .PRDATA (PRDATA),
        .PREADY (PREADY),
        .PSLVERR(PSLVERR)
    );

    // -----------------------------------------------------------------------
    // Scoreboard counters
    // -----------------------------------------------------------------------
    integer pass_cnt = 0;
    integer fail_cnt = 0;

    // -----------------------------------------------------------------------
    // Tasks
    // -----------------------------------------------------------------------
    task apb_idle;
        begin
            PSEL    = 0;
            PENABLE = 0;
            PWRITE  = 0;
            PADDR   = 0;
            PWDATA  = 0;
            PSTRB   = 4'hF;
            PPROT   = 3'b000;
        end
    endtask

    // Full APB write transfer
    task apb_write;
        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] data;
        input [DATA_WIDTH/8-1:0] strb;
        integer timeout;
        begin
            // SETUP phase
            @(posedge PCLK); #1;
            PADDR  = addr;
            PWDATA = data;
            PSTRB  = strb;
            PWRITE = 1;
            PSEL   = 1;
            PENABLE= 0;

            // ACCESS phase
            @(posedge PCLK); #1;
            PENABLE = 1;

            // Wait for PREADY
            timeout = 100;
            while (!PREADY && timeout > 0) begin
                @(posedge PCLK); #1;
                timeout = timeout - 1;
            end

            @(posedge PCLK); #1;
            apb_idle;
        end
    endtask

    // Full APB read transfer — result in rd_data
    task apb_read;
        input  [ADDR_WIDTH-1:0] addr;
        output [DATA_WIDTH-1:0] rd_data;
        output                  slv_err;
        integer timeout;
        begin
            // SETUP phase
            @(posedge PCLK); #1;
            PADDR   = addr;
            PWRITE  = 0;
            PSEL    = 1;
            PENABLE = 0;
            PSTRB   = 4'h0;

            // ACCESS phase
            @(posedge PCLK); #1;
            PENABLE = 1;

            // Wait for PREADY
            timeout = 100;
            while (!PREADY && timeout > 0) begin
                @(posedge PCLK); #1;
                timeout = timeout - 1;
            end

            rd_data = PRDATA;
            slv_err = PSLVERR;

            @(posedge PCLK); #1;
            apb_idle;
        end
    endtask

    task check;
        input [DATA_WIDTH-1:0] got;
        input [DATA_WIDTH-1:0] exp;
        input [127:0]          label;
        begin
            if (got === exp) begin
                $display("  PASS  %0s : got=0x%08h", label, got);
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("  FAIL  %0s : got=0x%08h  exp=0x%08h", label, got, exp);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

    // -----------------------------------------------------------------------
    // Test variables
    // -----------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] rdata;
    reg                  serr;
    integer idx;

    // -----------------------------------------------------------------------
    // Stimulus
    // -----------------------------------------------------------------------
    initial begin
        $dumpfile("sim/apb_slave_tb.vcd");
        $dumpvars(0, apb_slave_tb);

        apb_idle;
        @(posedge PCLK); #1;
        PRESETn = 0;
        repeat(4) @(posedge PCLK);
        PRESETn = 1;
        repeat(2) @(posedge PCLK);

        // ----------------------------------------------------------------
        // TC1: Write then read back all 16 registers
        // ----------------------------------------------------------------
        $display("\n=== TC1: Write/Read all registers ===");
        for (idx = 0; idx < NUM_REGS; idx = idx + 1) begin
            apb_write(idx * 4, 32'hA5A50000 | idx, 4'hF);
        end
        for (idx = 0; idx < NUM_REGS; idx = idx + 1) begin
            apb_read(idx * 4, rdata, serr);
            check(rdata, 32'hA5A50000 | idx, "reg_readback");
        end

        // ----------------------------------------------------------------
        // TC2: Byte-strobe write (low byte only)
        // ----------------------------------------------------------------
        $display("\n=== TC2: Byte-strobe write (PSTRB=0001) ===");
        apb_write(32'h00, 32'hDEADBEEF, 4'hF);   // seed
        apb_write(32'h00, 32'h000000AA, 4'h1);    // overwrite byte0 only
        apb_read (32'h00, rdata, serr);
        check(rdata, 32'hDEADBEAA, "byte_strobe_low");

        // TC2b: high byte only
        apb_write(32'h04, 32'hDEADBEEF, 4'hF);
        apb_write(32'h04, 32'hBB000000, 4'h8);
        apb_read (32'h04, rdata, serr);
        check(rdata, 32'hBBADBEEF, "byte_strobe_high");

        // ----------------------------------------------------------------
        // TC3: Misaligned address → PSLVERR expected
        // ----------------------------------------------------------------
        $display("\n=== TC3: Misaligned address (PSLVERR) ===");
        apb_read(32'h00000001, rdata, serr);
        if (serr) begin
            $display("  PASS  misalign_slverr : PSLVERR=1 as expected");
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("  FAIL  misalign_slverr : PSLVERR=0, expected 1");
            fail_cnt = fail_cnt + 1;
        end

        // TC3b: out-of-range address → PSLVERR
        apb_read(32'h00000100, rdata, serr);  // beyond NUM_REGS
        if (serr) begin
            $display("  PASS  oor_slverr : PSLVERR=1 as expected");
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("  FAIL  oor_slverr : PSLVERR=0, expected 1");
            fail_cnt = fail_cnt + 1;
        end

        // ----------------------------------------------------------------
        // TC4: Back-to-back transfers (no IDLE cycle between)
        // ----------------------------------------------------------------
        $display("\n=== TC4: Back-to-back transfers ===");
        // First transfer (write)
        @(posedge PCLK); #1;
        PADDR = 32'h20; PWDATA = 32'hCAFEBABE; PWRITE = 1;
        PSEL = 1; PENABLE = 0; PSTRB = 4'hF;
        @(posedge PCLK); #1;
        PENABLE = 1;
        // Poll PREADY
        while (!PREADY) @(posedge PCLK);
        // Start second transfer immediately (SETUP phase begins same cycle PREADY=1)
        @(posedge PCLK); #1;
        PADDR = 32'h24; PWDATA = 32'h12345678; PWRITE = 1;
        PSEL = 1; PENABLE = 0; PSTRB = 4'hF;
        @(posedge PCLK); #1;
        PENABLE = 1;
        while (!PREADY) @(posedge PCLK);
        @(posedge PCLK); #1;
        apb_idle;

        apb_read(32'h20, rdata, serr);
        check(rdata, 32'hCAFEBABE, "back2back_reg8");
        apb_read(32'h24, rdata, serr);
        check(rdata, 32'h12345678, "back2back_reg9");

        // ----------------------------------------------------------------
        // TC5: Reset clears registers
        // ----------------------------------------------------------------
        $display("\n=== TC5: Reset clears registers ===");
        apb_write(32'h00, 32'hFFFFFFFF, 4'hF);
        apb_idle;
        @(posedge PCLK); #1;
        PRESETn = 0;
        repeat(4) @(posedge PCLK);
        PRESETn = 1;
        repeat(2) @(posedge PCLK);
        apb_read(32'h00, rdata, serr);
        check(rdata, 32'h00000000, "reset_clear");

        // ----------------------------------------------------------------
        // Summary
        // ----------------------------------------------------------------
        $display("\n====================================");
        $display("  Results: %0d PASS  /  %0d FAIL", pass_cnt, fail_cnt);
        $display("====================================\n");

        if (fail_cnt == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED");

        $finish;
    end

    // Timeout watchdog
    initial begin
        #500000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
