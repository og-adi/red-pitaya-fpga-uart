// =============================================================================
// Module:      uart_tx
// Description: Synthesizable 8N1 UART transmitter (LSB-first, parameterized).
//              Default: 125 MHz Red Pitaya clock, 115200 baud (0.006% error).
// =============================================================================
`timescale 1ns / 1ps

module uart_tx #(
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer BAUD_RATE   = 115_200
) (
    input  wire       clk,
    input  wire       rst,        // Synchronous active-high reset
    input  wire       tx_start_i, // 1-cycle strobe to latch tx_data_i and send
    input  wire [7:0] tx_data_i,  // Byte to transmit
    output reg        tx_o,       // Serial TX line (idles HIGH)
    output wire       tx_busy_o,  // High while transmitting a frame
    output reg        tx_done_o   // 1-cycle pulse when STOP bit finishes
);

    localparam integer CLKS_PER_BIT = (CLK_FREQ_HZ + (BAUD_RATE / 2)) / BAUD_RATE;
    localparam integer CNT_WIDTH    = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_START = 2'd1;
    localparam [1:0] S_DATA  = 2'd2;
    localparam [1:0] S_STOP  = 2'd3;

    reg [1:0]           state;
    reg [CNT_WIDTH-1:0] clk_cnt;
    reg [2:0]           bit_idx;
    reg [7:0]           shift_reg;

    assign tx_busy_o = (state != S_IDLE);

    always @(posedge clk) begin
        if (rst) begin
            state     <= S_IDLE;
            clk_cnt   <= {CNT_WIDTH{1'b0}};
            bit_idx   <= 3'd0;
            shift_reg <= 8'd0;
            tx_o      <= 1'b1;
            tx_done_o <= 1'b0;
        end else begin
            tx_done_o <= 1'b0;

            case (state)
                S_IDLE: begin
                    tx_o    <= 1'b1;
                    clk_cnt <= {CNT_WIDTH{1'b0}};
                    bit_idx <= 3'd0;
                    if (tx_start_i) begin
                        shift_reg <= tx_data_i;
                        state     <= S_START;
                    end
                end

                S_START: begin
                    tx_o <= 1'b0; // Start bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= {CNT_WIDTH{1'b0}};
                        state   <= S_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    tx_o <= shift_reg[bit_idx]; // LSB-first
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= {CNT_WIDTH{1'b0}};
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
                    tx_o <= 1'b1; // Stop bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt   <= {CNT_WIDTH{1'b0}};
                        tx_done_o <= 1'b1;
                        state     <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
