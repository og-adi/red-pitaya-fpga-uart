// =============================================================================
// Module:      uart_rx
// Description: Synthesizable 8N1 UART receiver with 2-FF CDC synchronizer,
//              mid-bit start glitch rejection, and framing error detection.
//              Default: 125 MHz Red Pitaya clock, 115200 baud (0.006% error).
// =============================================================================
`timescale 1ns / 1ps

module uart_rx #(
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer BAUD_RATE   = 115_200
) (
    input  wire       clk,
    input  wire       rst,           // Synchronous active-high reset
    input  wire       rx_i,          // Asynchronous serial RX line
    output reg  [7:0] rx_data_o,     // Last valid received byte
    output reg        rx_valid_o,    // 1-cycle pulse on valid frame reception
    output reg        rx_frame_err_o // 1-cycle pulse when stop bit is LOW
);

    localparam integer CLKS_PER_BIT = (CLK_FREQ_HZ + (BAUD_RATE / 2)) / BAUD_RATE;
    localparam integer HALF_BIT     = CLKS_PER_BIT / 2;
    localparam integer CNT_WIDTH    = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_START = 2'd1;
    localparam [1:0] S_DATA  = 2'd2;
    localparam [1:0] S_STOP  = 2'd3;

    // 2-flip-flop synchronizer for external asynchronous RX input
    reg rx_sync1;
    reg rx_sync2;

    reg [1:0]           state;
    reg [CNT_WIDTH-1:0] clk_cnt;
    reg [2:0]           bit_idx;
    reg [7:0]           shift_reg;

    always @(posedge clk) begin
        if (rst) begin
            rx_sync1 <= 1'b1;
            rx_sync2 <= 1'b1;
        end else begin
            rx_sync1 <= rx_i;
            rx_sync2 <= rx_sync1;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            state          <= S_IDLE;
            clk_cnt        <= {CNT_WIDTH{1'b0}};
            bit_idx        <= 3'd0;
            shift_reg      <= 8'd0;
            rx_data_o      <= 8'd0;
            rx_valid_o     <= 1'b0;
            rx_frame_err_o <= 1'b0;
        end else begin
            rx_valid_o     <= 1'b0;
            rx_frame_err_o <= 1'b0;

            case (state)
                S_IDLE: begin
                    clk_cnt <= {CNT_WIDTH{1'b0}};
                    bit_idx <= 3'd0;
                    if (!rx_sync2) begin
                        state <= S_START;
                    end
                end

                S_START: begin
                    // Sample at mid-bit to reject short glitches
                    if (clk_cnt == HALF_BIT - 1) begin
                        if (!rx_sync2) begin
                            clk_cnt <= {CNT_WIDTH{1'b0}};
                            state   <= S_DATA;
                        end else begin
                            state <= S_IDLE;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt            <= {CNT_WIDTH{1'b0}};
                        shift_reg[bit_idx] <= rx_sync2; // LSB-first
                        if (bit_idx == 3'd7) begin
                            bit_idx <= 3'd0;
                            state   <= S_STOP;
                        end else begin
                            bit_idx <= bit_idx + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_STOP: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= {CNT_WIDTH{1'b0}};
                        if (rx_sync2) begin
                            rx_data_o  <= shift_reg;
                            rx_valid_o <= 1'b1;
                        end else begin
                            rx_frame_err_o <= 1'b1;
                        end
                        state <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
