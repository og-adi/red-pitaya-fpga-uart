// =============================================================================
// Module:      red_pitaya_uart_top
// Description: Standalone top-level 8N1 UART echo design for Red Pitaya
//              STEMlab 125-14 (Zynq-7010 / Zynq-7020).
//              - Clock: 125 MHz differential ADC clock (adc_clk_i[1:0])
//              - TX:    E1 DIO0_P (G17, LVCMOS33)
//              - RX:    E1 DIO0_N (G18, LVCMOS33)
//              - LEDs:  Last received byte displayed on led_o[7:0]
// =============================================================================
`timescale 1ns / 1ps

module red_pitaya_uart_top #(
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer BAUD_RATE   = 115_200
) (
    input  wire [1:0] adc_clk_i, // adc_clk_i[1]=P (U18), adc_clk_i[0]=N (U19)
    input  wire       uart_rx_i, // E1 DIO0_N (G18)
    output wire       uart_tx_o, // E1 DIO0_P (G17)
    output wire [7:0] led_o      // On-board LEDs [7:0]
);

    wire clk_ibuf;
    wire clk;

    IBUFGDS u_clk_ibuf (
        .I (adc_clk_i[1]),
        .IB(adc_clk_i[0]),
        .O (clk_ibuf)
    );

    BUFG u_clk_bufg (
        .I(clk_ibuf),
        .O(clk)
    );

    // Internal power-on reset (~8.2 us @ 125 MHz)
    reg [10:0] por_cnt = 11'd0;
    wire rst = ~por_cnt[10];

    always @(posedge clk) begin
        if (!por_cnt[10]) begin
            por_cnt <= por_cnt + 11'd1;
        end
    end

    uart_echo #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE  (BAUD_RATE)
    ) u_uart_echo (
        .clk           (clk),
        .rst           (rst),
        .rx_i          (uart_rx_i),
        .tx_o          (uart_tx_o),
        .led_o         (led_o),
        .rx_valid_o    (),
        .rx_frame_err_o(),
        .tx_busy_o     ()
    );

endmodule
