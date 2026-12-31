// =============================================================================
// Module:      uart_echo
// Description: Portable 8N1 UART echo core with 1-byte pending buffer and LED
//              byte readout. Zero vendor primitives so it simulates cleanly in
//              Icarus Verilog and instantiates inside red_pitaya_uart_top.
// =============================================================================
`timescale 1ns / 1ps

module uart_echo #(
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer BAUD_RATE   = 115_200
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       rx_i,
    output wire       tx_o,
    output reg  [7:0] led_o,
    output wire       rx_valid_o,
    output wire       rx_frame_err_o,
    output wire       tx_busy_o
);

    wire [7:0] rx_data;
    reg        tx_start;
    reg  [7:0] tx_data;
    reg        pending_valid;
    reg  [7:0] pending_data;

    uart_rx #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE  (BAUD_RATE)
    ) u_rx (
        .clk           (clk),
        .rst           (rst),
        .rx_i          (rx_i),
        .rx_data_o     (rx_data),
        .rx_valid_o    (rx_valid_o),
        .rx_frame_err_o(rx_frame_err_o)
    );

    uart_tx #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE  (BAUD_RATE)
    ) u_tx (
        .clk       (clk),
        .rst       (rst),
        .tx_start_i(tx_start),
        .tx_data_i (tx_data),
        .tx_o      (tx_o),
        .tx_busy_o (tx_busy_o),
        .tx_done_o ()
    );

    always @(posedge clk) begin
        if (rst) begin
            led_o         <= 8'd0;
            tx_start      <= 1'b0;
            tx_data       <= 8'd0;
            pending_valid <= 1'b0;
            pending_data  <= 8'd0;
        end else begin
            tx_start <= 1'b0;

            if (rx_valid_o) begin
                led_o <= rx_data;
                if (!tx_busy_o && !tx_start) begin
                    tx_data  <= rx_data;
                    tx_start <= 1'b1;
                end else begin
                    pending_data  <= rx_data;
                    pending_valid <= 1'b1;
                end
            end else if (pending_valid && !tx_busy_o && !tx_start) begin
                tx_data       <= pending_data;
                tx_start      <= 1'b1;
                pending_valid <= 1'b0;
            end
        end
    end

endmodule
