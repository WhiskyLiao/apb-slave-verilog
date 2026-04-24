`timescale 1ns/1ps

// APB4 Slave — AMBA APB Protocol Specification (IHI0024E) compliant
// Supports: PREADY, PSLVERR, PSTRB (byte-enable), PPROT
// Internal 16-register file, 32-bit wide, word-addressed

module apb_slave #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter NUM_REGS   = 16   // must be power-of-2
) (
    // APB4 global signals
    input  wire                  PCLK,
    input  wire                  PRESETn,

    // APB4 slave signals
    input  wire [ADDR_WIDTH-1:0] PADDR,
    input  wire [2:0]            PPROT,
    input  wire                  PSEL,
    input  wire                  PENABLE,
    input  wire                  PWRITE,
    input  wire [DATA_WIDTH-1:0] PWDATA,
    input  wire [DATA_WIDTH/8-1:0] PSTRB,

    output reg  [DATA_WIDTH-1:0] PRDATA,
    output reg                   PREADY,
    output reg                   PSLVERR
);

    // -----------------------------------------------------------------------
    // Local parameters
    // -----------------------------------------------------------------------
    localparam REG_BITS   = $clog2(NUM_REGS);
    localparam BYTE_WIDTH = DATA_WIDTH / 8;

    // APB state machine
    localparam ST_IDLE   = 2'b00;
    localparam ST_SETUP  = 2'b01;
    localparam ST_ACCESS = 2'b10;

    // -----------------------------------------------------------------------
    // Internal register file
    // -----------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] regfile [0:NUM_REGS-1];

    // -----------------------------------------------------------------------
    // State register
    // -----------------------------------------------------------------------
    reg [1:0] state;

    // -----------------------------------------------------------------------
    // Address decode helpers
    // -----------------------------------------------------------------------
    wire [REG_BITS-1:0] reg_idx = PADDR[REG_BITS+1:2]; // word-addressed
    wire                addr_valid = (PADDR[ADDR_WIDTH-1:REG_BITS+2] == 0) &&
                                     (PADDR[1:0] == 2'b00);  // must be word-aligned

    // -----------------------------------------------------------------------
    // APB state machine + transfer logic
    // -----------------------------------------------------------------------
    integer i;

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            state   <= ST_IDLE;
            PRDATA  <= {DATA_WIDTH{1'b0}};
            PREADY  <= 1'b0;
            PSLVERR <= 1'b0;
            for (i = 0; i < NUM_REGS; i = i + 1)
                regfile[i] <= {DATA_WIDTH{1'b0}};
        end else begin
            case (state)
                // ---------------------------------------------------------
                ST_IDLE: begin
                    PREADY  <= 1'b0;
                    PSLVERR <= 1'b0;
                    if (PSEL && !PENABLE)
                        state <= ST_SETUP;
                end

                // ---------------------------------------------------------
                // SETUP phase: PSEL=1, PENABLE=0
                // Latch nothing yet; wait for PENABLE.
                ST_SETUP: begin
                    PREADY  <= 1'b0;
                    PSLVERR <= 1'b0;
                    if (PSEL && PENABLE)
                        state <= ST_ACCESS;
                    else if (!PSEL)
                        state <= ST_IDLE;
                end

                // ---------------------------------------------------------
                // ACCESS phase: complete transfer in one cycle (zero wait)
                ST_ACCESS: begin
                    PREADY <= 1'b1;

                    if (!addr_valid) begin
                        // Misaligned or out-of-range address
                        PSLVERR <= 1'b1;
                        PRDATA  <= {DATA_WIDTH{1'b0}};
                    end else begin
                        PSLVERR <= 1'b0;
                        if (PWRITE) begin
                            // Write with byte strobes (PSTRB)
                            if (PSTRB[0]) regfile[reg_idx][7:0]   <= PWDATA[7:0];
                            if (PSTRB[1]) regfile[reg_idx][15:8]  <= PWDATA[15:8];
                            if (PSTRB[2]) regfile[reg_idx][23:16] <= PWDATA[23:16];
                            if (PSTRB[3]) regfile[reg_idx][31:24] <= PWDATA[31:24];
                            PRDATA <= {DATA_WIDTH{1'b0}};
                        end else begin
                            // Read
                            PRDATA <= regfile[reg_idx];
                        end
                    end

                    // Return to IDLE (or SETUP if back-to-back transfer begins)
                    if (PSEL && !PENABLE)
                        state <= ST_SETUP;
                    else
                        state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
