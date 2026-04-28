// Top-level FPGA sensor interface.
//
// Instantiates adc_controller, buffers one snapshot per channel, then
// streams a compact ASCII frame over UART whenever all 8 channels have
// a fresh reading.
//
// Frame format (32 bytes):  HHH,HHH,HHH,HHH,HHH,HHH,HHH,HHH\n
//   where each HHH is the 12-bit ADC value in 3 uppercase hex digits,
//   channels 0..7 left-to-right, separated by commas, terminated by LF.

`timescale 1ns/1ps
module sensor_interface #(
    parameter CLK_HZ   = 50_000_000,
    parameter BAUD     = 115200,
    parameter CHANNELS = 8
) (
    input  wire        clk,
    input  wire        rst_n,

    // SPI ADC (MCP3208)
    output wire        adc_cs_n,
    output wire        adc_sclk,
    output wire        adc_mosi,
    input  wire        adc_miso,

    // UART TX (8N1)
    output wire        uart_tx,

    // Status LEDs: one bit per channel, high = alarm
    output reg  [CHANNELS-1:0] led_alarm,
    output reg                 led_activity
);

// ─────────────────────────────────────────────────────────────────────────────
// ADC controller
// ─────────────────────────────────────────────────────────────────────────────
wire [2:0]  adc_ch;
wire [11:0] adc_data;
wire        adc_valid;
wire        adc_busy;

adc_controller #(
    .CLK_HZ   (CLK_HZ),
    .SPI_HZ   (1_000_000),
    .CHANNELS (CHANNELS)
) u_adc (
    .clk        (clk),
    .rst_n      (rst_n),
    .spi_cs_n   (adc_cs_n),
    .spi_clk    (adc_sclk),
    .spi_mosi   (adc_mosi),
    .spi_miso   (adc_miso),
    .out_channel(adc_ch),
    .out_data   (adc_data),
    .out_valid  (adc_valid),
    .busy       (adc_busy)
);

// ─────────────────────────────────────────────────────────────────────────────
// Sample buffer — latest reading per channel
// ─────────────────────────────────────────────────────────────────────────────
reg [11:0] sample [0:CHANNELS-1];
reg [CHANNELS-1:0] sample_valid;

integer k;
initial begin
    for (k = 0; k < CHANNELS; k = k + 1) begin
        sample[k]       = 12'd0;
        sample_valid[k] = 1'b0;
    end
end

always @(posedge clk) begin
    if (adc_valid) begin
        sample[adc_ch]       <= adc_data;
        sample_valid[adc_ch] <= 1'b1;
    end
end

// Alarm: value below 50 or above 4000 counts (~40mV / ~3.22V)
localparam [11:0] ALARM_LO = 12'd50;
localparam [11:0] ALARM_HI = 12'd4000;

always @(posedge clk) begin : alarm_blk
    integer i;
    for (i = 0; i < CHANNELS; i = i + 1)
        led_alarm[i] <= sample_valid[i] &&
                        (sample[i] < ALARM_LO || sample[i] > ALARM_HI);
end

// ─────────────────────────────────────────────────────────────────────────────
// Frame trigger — fire once all channels have been sampled at least once
// ─────────────────────────────────────────────────────────────────────────────
reg [CHANNELS-1:0] valid_prev;
reg                frame_req;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        valid_prev  <= {CHANNELS{1'b0}};
        frame_req   <= 1'b0;
    end else begin
        frame_req  <= 1'b0;
        if (sample_valid == {CHANNELS{1'b1}} &&
            valid_prev   != {CHANNELS{1'b1}})
            frame_req <= 1'b1;
        valid_prev <= sample_valid;
    end
end

// ─────────────────────────────────────────────────────────────────────────────
// Snapshot registers (taken at frame_req to avoid mid-frame changes)
// ─────────────────────────────────────────────────────────────────────────────
reg [11:0] snap [0:CHANNELS-1];

always @(posedge clk) begin : snap_blk
    integer j;
    if (frame_req)
        for (j = 0; j < CHANNELS; j = j + 1)
            snap[j] <= sample[j];
end

// ─────────────────────────────────────────────────────────────────────────────
// UART 8N1 transmitter
// ─────────────────────────────────────────────────────────────────────────────
localparam UART_DIV = CLK_HZ / BAUD;

reg [$clog2(UART_DIV+1)-1:0] uart_div_cnt;
reg [9:0]                     uart_sr;    // {stop, data[7:0], start}
reg [3:0]                     uart_bcnt;  // bit counter 0..9
reg                           uart_busy;
reg                           uart_req;
reg [7:0]                     uart_din;

assign uart_tx = uart_busy ? uart_sr[0] : 1'b1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        uart_div_cnt <= 0;
        uart_sr      <= 10'h3FF;
        uart_bcnt    <= 4'd0;
        uart_busy    <= 1'b0;
    end else begin
        if (!uart_busy && uart_req) begin
            uart_sr      <= {1'b1, uart_din, 1'b0};
            uart_bcnt    <= 4'd0;
            uart_div_cnt <= 0;
            uart_busy    <= 1'b1;
        end else if (uart_busy) begin
            uart_div_cnt <= uart_div_cnt + 1;
            if (uart_div_cnt == UART_DIV - 1) begin
                uart_div_cnt <= 0;
                uart_sr      <= {1'b1, uart_sr[9:1]};
                uart_bcnt    <= uart_bcnt + 4'd1;
                if (uart_bcnt == 4'd9)
                    uart_busy <= 1'b0;
            end
        end
    end
end

// ─────────────────────────────────────────────────────────────────────────────
// Frame sequencer
// 32 bytes: channels 0..7 each as 3 hex digits + separator (',' or '\n')
//   byte_cnt[4:2] = channel index
//   byte_cnt[1:0] = position within slot
//     0 → upper nibble, 1 → middle nibble, 2 → lower nibble, 3 → separator
// ─────────────────────────────────────────────────────────────────────────────
localparam FRAME_BYTES = 32;

reg [4:0]  byte_cnt;
reg        tx_active;

// Mux the current channel's snapshot
reg [11:0] cur_snap;
always @(*) begin
    case (byte_cnt[4:2])
        3'd0: cur_snap = snap[0];
        3'd1: cur_snap = snap[1];
        3'd2: cur_snap = snap[2];
        3'd3: cur_snap = snap[3];
        3'd4: cur_snap = snap[4];
        3'd5: cur_snap = snap[5];
        3'd6: cur_snap = snap[6];
        default: cur_snap = snap[7];
    endcase
end

// Nibble to ASCII hex
function [7:0] to_hex;
    input [3:0] n;
    begin
        to_hex = (n < 4'd10) ? (8'd48 + {4'd0, n})
                              : (8'd55 + {4'd0, n});  // 'A'=65=55+10
    end
endfunction

// Current byte to transmit
reg [7:0] cur_byte;
always @(*) begin
    case (byte_cnt[1:0])
        2'd0: cur_byte = to_hex(cur_snap[11:8]);
        2'd1: cur_byte = to_hex(cur_snap[7:4]);
        2'd2: cur_byte = to_hex(cur_snap[3:0]);
        2'd3: cur_byte = (byte_cnt[4:2] == 3'd7) ? 8'h0A : 8'h2C;  // '\n' or ','
        default: cur_byte = 8'h20;
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        tx_active    <= 1'b0;
        byte_cnt     <= 5'd0;
        uart_req     <= 1'b0;
        uart_din     <= 8'd0;
        led_activity <= 1'b0;
    end else begin
        uart_req <= 1'b0;

        if (!tx_active) begin
            if (frame_req) begin
                tx_active    <= 1'b1;
                byte_cnt     <= 5'd0;
                led_activity <= ~led_activity;
            end
        end else begin
            if (!uart_busy && !uart_req) begin
                uart_din <= cur_byte;
                uart_req <= 1'b1;
                if (byte_cnt == FRAME_BYTES - 1)
                    tx_active <= 1'b0;
                else
                    byte_cnt <= byte_cnt + 5'd1;
            end
        end
    end
end

endmodule
