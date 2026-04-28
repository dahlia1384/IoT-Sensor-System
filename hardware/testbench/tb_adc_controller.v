// Self-checking testbench for adc_controller.
//
// Models an MCP3208-like SPI slave: captures the channel select bits sent
// by the DUT and returns a deterministic 12-bit value (channel * 256 + 0xAB).
// Verifies that out_channel and out_data match expectations for two full
// scan cycles (16 conversions).

`timescale 1ns/1ps
module tb_adc_controller;

// ─── Parameters ───────────────────────────────────────────────────────────────
localparam CLK_HZ    = 10_000_000;
localparam SPI_HZ    = 1_000_000;
localparam CHANNELS  = 8;
localparam CLK_PERIOD = 1_000_000_000 / CLK_HZ;  // ns

// ─── DUT ports ────────────────────────────────────────────────────────────────
reg        clk, rst_n;
wire       spi_cs_n, spi_clk, spi_mosi;
reg        spi_miso;
wire [2:0] out_channel;
wire [11:0]out_data;
wire       out_valid;
wire       busy;

adc_controller #(
    .CLK_HZ   (CLK_HZ),
    .SPI_HZ   (SPI_HZ),
    .CHANNELS (CHANNELS)
) dut (
    .clk        (clk),
    .rst_n      (rst_n),
    .spi_cs_n   (spi_cs_n),
    .spi_clk    (spi_clk),
    .spi_mosi   (spi_mosi),
    .spi_miso   (spi_miso),
    .out_channel(out_channel),
    .out_data   (out_data),
    .out_valid  (out_valid),
    .busy       (busy)
);

// ─── Clock ────────────────────────────────────────────────────────────────────
initial clk = 0;
always  #(CLK_PERIOD/2) clk = ~clk;

// ─── SPI slave model ──────────────────────────────────────────────────────────
// Tracks the SPI frame and drives MISO with a predictable value.
reg  [4:0]  slave_bit_cnt;
reg  [4:0]  slave_cmd;    // shift-in of the 5 TX bits
reg  [11:0] slave_reply;
reg         slave_active;

initial spi_miso = 1'b0;

always @(negedge spi_cs_n) begin
    slave_bit_cnt <= 5'd0;
    slave_cmd     <= 5'd0;
    slave_active  <= 1'b1;
    spi_miso      <= 1'b0;
end

always @(posedge spi_clk) begin
    if (slave_active) begin
        if (slave_bit_cnt < 5) begin
            // RX command bits from MOSI
            slave_cmd <= {slave_cmd[3:0], spi_mosi};
        end else if (slave_bit_cnt == 5) begin
            // Null bit: compute reply = channel * 256 + 0xAB
            // Channel select is in slave_cmd[2:0] (D2,D1,D0)
            slave_reply <= {1'b0, slave_cmd[2:0], 8'hAB};
            spi_miso    <= 1'b0;
        end else begin
            // Shift out reply MSB-first
            spi_miso    <= slave_reply[11];
            slave_reply <= {slave_reply[10:0], 1'b0};
        end
        slave_bit_cnt <= slave_bit_cnt + 5'd1;
    end
end

always @(posedge spi_cs_n) begin
    slave_active  <= 1'b0;
    spi_miso      <= 1'b0;
end

// ─── Checker ──────────────────────────────────────────────────────────────────
integer errors    = 0;
integer check_cnt = 0;

always @(posedge clk) begin
    if (out_valid) begin
        automatic reg [11:0] expected = {1'b0, out_channel, 8'hAB};
        check_cnt = check_cnt + 1;
        if (out_data !== expected) begin
            $display("[FAIL] ch=%0d  got=%03h  expected=%03h  @%0t",
                     out_channel, out_data, expected, $time);
            errors = errors + 1;
        end else begin
            $display("[OK]   ch=%0d  data=%03h  @%0t",
                     out_channel, out_data, $time);
        end
    end
end

// ─── Stimulus ─────────────────────────────────────────────────────────────────
initial begin
    rst_n = 1'b0;
    #(CLK_PERIOD * 10);
    rst_n = 1'b1;

    // Wait for 2 complete scan cycles (16 conversions)
    wait (check_cnt >= CHANNELS * 2);
    #(CLK_PERIOD * 4);

    if (errors == 0)
        $display("\n=== PASS: %0d conversions verified, 0 errors ===", check_cnt);
    else
        $display("\n=== FAIL: %0d error(s) in %0d conversions ===", errors, check_cnt);

    $finish;
end

// Safety timeout
initial begin
    #200_000_000;
    $display("[TIMEOUT] simulation did not complete");
    $finish;
end

endmodule
