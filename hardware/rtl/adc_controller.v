// SPI ADC controller compatible with MCP3208 (8-ch, 12-bit, SPI mode 0,0).
//
// Continuously cycles through all CHANNELS, issuing one SPI conversion per
// channel and presenting the result on {out_channel, out_data, out_valid}.
//
// Frame (18 SCK cycles per conversion):
//   TX bits [17:13] — start(1), SGL(1), D2, D1, D0
//   Bit  [12]       — null/sample-hold (MOSI=0)
//   RX bits [11:0]  — B11..B0 from DOUT

`timescale 1ns/1ps
module adc_controller #(
    parameter CLK_HZ   = 50_000_000,
    parameter SPI_HZ   = 1_000_000,
    parameter CHANNELS = 8
) (
    input  wire        clk,
    input  wire        rst_n,

    // SPI interface to MCP3208
    output reg         spi_cs_n,
    output reg         spi_clk,
    output reg         spi_mosi,
    input  wire        spi_miso,

    // Result port
    output reg  [2:0]  out_channel,
    output reg  [11:0] out_data,
    output reg         out_valid,

    output reg         busy
);

localparam CLK_DIV    = CLK_HZ / (2 * SPI_HZ);  // half-period in sys_clk cycles
localparam TOTAL_BITS = 18;
localparam TX_BITS    = 5;   // start + SGL + D2 + D1 + D0

localparam ST_IDLE    = 2'd0;
localparam ST_CS_LOW  = 2'd1;
localparam ST_XFER    = 2'd2;
localparam ST_CS_HIGH = 2'd3;

reg [1:0]                        state;
reg [$clog2(CLK_DIV+1)-1:0]     div_cnt;
reg [4:0]                        bit_cnt;
reg [2:0]                        cur_ch;
reg [TOTAL_BITS-1:0]             shift_rx;

// Inter-conversion idle gap: 1 SPI period
reg [$clog2(CLK_DIV*2+1)-1:0]   idle_cnt;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state      <= ST_IDLE;
        spi_cs_n   <= 1'b1;
        spi_clk    <= 1'b0;
        spi_mosi   <= 1'b0;
        out_valid  <= 1'b0;
        busy       <= 1'b0;
        cur_ch     <= 3'd0;
        bit_cnt    <= 5'd0;
        shift_rx   <= {TOTAL_BITS{1'b0}};
        div_cnt    <= 0;
        idle_cnt   <= 0;
        out_channel<= 3'd0;
        out_data   <= 12'd0;
    end else begin
        out_valid <= 1'b0;

        case (state)

            ST_IDLE: begin
                spi_cs_n <= 1'b1;
                spi_clk  <= 1'b0;
                busy     <= 1'b0;
                idle_cnt <= idle_cnt + 1;
                if (idle_cnt == CLK_DIV * 2 - 1) begin
                    idle_cnt <= 0;
                    state    <= ST_CS_LOW;
                end
            end

            ST_CS_LOW: begin
                spi_cs_n <= 1'b0;
                bit_cnt  <= 5'd0;
                shift_rx <= {TOTAL_BITS{1'b0}};
                div_cnt  <= 0;
                busy     <= 1'b1;
                // Pre-drive MOSI with start bit before first rising edge
                spi_mosi <= 1'b1;
                state    <= ST_XFER;
            end

            ST_XFER: begin
                div_cnt <= div_cnt + 1;
                if (div_cnt == CLK_DIV - 1) begin
                    div_cnt  <= 0;
                    spi_clk  <= ~spi_clk;

                    if (!spi_clk) begin
                        // About to go HIGH — rising edge: sample MISO
                        shift_rx <= {shift_rx[TOTAL_BITS-2:0], spi_miso};

                        // Prepare MOSI for the next bit (will be stable before next rising edge)
                        if (bit_cnt < TX_BITS - 1) begin
                            case (bit_cnt + 5'd1)
                                5'd0: spi_mosi <= 1'b1;          // start
                                5'd1: spi_mosi <= 1'b1;          // SGL
                                5'd2: spi_mosi <= cur_ch[2];
                                5'd3: spi_mosi <= cur_ch[1];
                                5'd4: spi_mosi <= cur_ch[0];
                                default: spi_mosi <= 1'b0;
                            endcase
                        end else begin
                            spi_mosi <= 1'b0;
                        end

                        bit_cnt <= bit_cnt + 5'd1;
                        if (bit_cnt == TOTAL_BITS - 1)
                            state <= ST_CS_HIGH;
                    end
                end
            end

            ST_CS_HIGH: begin
                spi_cs_n    <= 1'b1;
                spi_clk     <= 1'b0;
                out_data    <= shift_rx[11:0];
                out_channel <= cur_ch;
                out_valid   <= 1'b1;
                cur_ch      <= cur_ch + 3'd1;  // wraps 7→0
                state       <= ST_IDLE;
                idle_cnt    <= 0;
            end

        endcase
    end
end

endmodule
