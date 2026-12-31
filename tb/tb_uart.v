// =============================================================================
// Testbench:   tb_uart
// Description: Self-checking simulation for uart_tx, uart_rx, and uart_echo.
//              Uses a fast scaled clock (10 MHz / 1 Mbaud => 10 clks/bit) for
//              rapid simulation plus a second exact 125 MHz / 115200 baud check.
// =============================================================================
`timescale 1ns / 1ps

module tb_uart;

    // Fast test parameters (exact 10 clocks/bit)
    localparam integer FAST_CLK_HZ  = 10_000_000;
    localparam integer FAST_BAUD    = 1_000_000;
    localparam integer FAST_CLK_NS  = 100;
    localparam integer FAST_CPB     = FAST_CLK_HZ / FAST_BAUD;

    // Real Red Pitaya parameters (1085 clocks/bit -> 115,207.37 baud, 0.006% err)
    localparam integer RP_CLK_HZ    = 125_000_000;
    localparam integer RP_BAUD      = 115_200;
    localparam integer RP_CPB       = (RP_CLK_HZ + (RP_BAUD / 2)) / RP_BAUD;

    reg        clk = 1'b0;
    reg        rst = 1'b1;
    reg        rx_line = 1'b1;
    wire       tx_line;
    wire [7:0] led;
    wire       rx_valid;
    wire       rx_frame_err;
    wire       tx_busy;

    always #(FAST_CLK_NS / 2) clk = ~clk;

    uart_echo #(
        .CLK_FREQ_HZ(FAST_CLK_HZ),
        .BAUD_RATE  (FAST_BAUD)
    ) dut_echo (
        .clk           (clk),
        .rst           (rst),
        .rx_i          (rx_line),
        .tx_o          (tx_line),
        .led_o         (led),
        .rx_valid_o    (rx_valid),
        .rx_frame_err_o(rx_frame_err),
        .tx_busy_o     (tx_busy)
    );

    // Independent monitor RX connected to echo TX output
    wire [7:0] mon_data;
    wire       mon_valid;
    wire       mon_frame_err;

    uart_rx #(
        .CLK_FREQ_HZ(FAST_CLK_HZ),
        .BAUD_RATE  (FAST_BAUD)
    ) u_mon_rx (
        .clk           (clk),
        .rst           (rst),
        .rx_i          (tx_line),
        .rx_data_o     (mon_data),
        .rx_valid_o    (mon_valid),
        .rx_frame_err_o(mon_frame_err)
    );

    // Exact Red Pitaya 125 MHz / 115200 baud standalone TX->RX loopback instance
    reg        rp_clk = 1'b0;
    reg        rp_rst = 1'b1;
    reg        rp_tx_start = 1'b0;
    reg  [7:0] rp_tx_data = 8'd0;
    wire       rp_serial;
    wire       rp_tx_busy;
    wire       rp_tx_done;
    wire [7:0] rp_rx_data;
    wire       rp_rx_valid;
    wire       rp_rx_err;

    always #4 rp_clk = ~rp_clk; // 125 MHz (8 ns period)

    uart_tx #(
        .CLK_FREQ_HZ(RP_CLK_HZ),
        .BAUD_RATE  (RP_BAUD)
    ) u_rp_tx (
        .clk       (rp_clk),
        .rst       (rp_rst),
        .tx_start_i(rp_tx_start),
        .tx_data_i (rp_tx_data),
        .tx_o      (rp_serial),
        .tx_busy_o (rp_tx_busy),
        .tx_done_o (rp_tx_done)
    );

    uart_rx #(
        .CLK_FREQ_HZ(RP_CLK_HZ),
        .BAUD_RATE  (RP_BAUD)
    ) u_rp_rx (
        .clk           (rp_clk),
        .rst           (rp_rst),
        .rx_i          (rp_serial),
        .rx_data_o     (rp_rx_data),
        .rx_valid_o    (rp_rx_valid),
        .rx_frame_err_o(rp_rx_err)
    );

    // Track spurious events during negative tests
    reg saw_rx_valid = 1'b0;
    reg saw_frame_err = 1'b0;
    always @(posedge clk) begin
        if (rx_valid)     saw_rx_valid  <= 1'b1;
        if (rx_frame_err) saw_frame_err <= 1'b1;
    end

    integer pass_count = 0;

    task automatic send_bit(input reg val);
        begin
            rx_line = val;
            repeat (FAST_CPB) @(posedge clk);
        end
    endtask

    task automatic send_byte_check_echo(input [7:0] b, input integer wait_echo);
        integer i;
        integer timeout;
        begin
            saw_rx_valid = 1'b0;
            // Start bit
            send_bit(1'b0);
            // 8 data bits, LSB first
            for (i = 0; i < 8; i = i + 1) begin
                send_bit(b[i]);
            end
            // Stop bit
            send_bit(1'b1);

            if (wait_echo) begin
                timeout = 0;
                while (!mon_valid && timeout < FAST_CPB * 30) begin
                    @(posedge clk);
                    timeout = timeout + 1;
                end
                if (!mon_valid) begin
                    $display("FAIL: Timed out waiting for echo of 0x%02h", b);
                    $fatal(1);
                end
                if (mon_data !== b) begin
                    $display("FAIL: Echo mismatch: sent=0x%02h got=0x%02h", b, mon_data);
                    $fatal(1);
                end
                if (led !== b) begin
                    $display("FAIL: LED mismatch: sent=0x%02h led=0x%02h", b, led);
                    $fatal(1);
                end
                if (mon_frame_err) begin
                    $display("FAIL: Unexpected monitor framing error on 0x%02h", b);
                    $fatal(1);
                end
                pass_count = pass_count + 1;
            end
        end
    endtask

    task automatic test_glitch_rejection;
        begin
            saw_rx_valid  = 1'b0;
            saw_frame_err = 1'b0;
            rx_line = 1'b0;
            repeat (FAST_CPB / 4) @(posedge clk); // Shorter than half-bit
            rx_line = 1'b1;
            repeat (FAST_CPB * 4) @(posedge clk);
            if (saw_rx_valid || saw_frame_err) begin
                $display("FAIL: Glitch triggered RX (valid=%b err=%b)", saw_rx_valid, saw_frame_err);
                $fatal(1);
            end
            $display("PASS: Start-bit glitch rejected");
            pass_count = pass_count + 1;
        end
    endtask

    task automatic test_framing_error;
        integer i;
        begin
            saw_rx_valid  = 1'b0;
            saw_frame_err = 1'b0;
            send_bit(1'b0); // Start
            for (i = 0; i < 8; i = i + 1) send_bit(1'b0); // 0x00
            send_bit(1'b0); // Bad STOP bit (forced LOW)
            rx_line = 1'b1;
            repeat (FAST_CPB * 3) @(posedge clk);
            if (!saw_frame_err || saw_rx_valid) begin
                $display("FAIL: Framing error check failed (valid=%b err=%b)", saw_rx_valid, saw_frame_err);
                $fatal(1);
            end
            $display("PASS: Framing error detected");
            pass_count = pass_count + 1;
        end
    endtask

    task automatic test_rp_125mhz_byte(input [7:0] b);
        integer timeout;
        begin
            @(posedge rp_clk);
            rp_tx_data  <= b;
            rp_tx_start <= 1'b1;
            @(posedge rp_clk);
            rp_tx_start <= 1'b0;

            timeout = 0;
            while (!rp_rx_valid && timeout < RP_CPB * 15) begin
                @(posedge rp_clk);
                timeout = timeout + 1;
            end
            if (!rp_rx_valid || rp_rx_data !== b || rp_rx_err) begin
                $display("FAIL: 125MHz/115200 loopback failed: sent=0x%02h got=0x%02h err=%b",
                         b, rp_rx_data, rp_rx_err);
                $fatal(1);
            end
            // Wait for TX stop bit to finish
            while (rp_tx_busy) @(posedge rp_clk);
            pass_count = pass_count + 1;
        end
    endtask

    reg [7:0] test_vec [0:9];
    integer idx;

    initial begin
        // Reset both clock domains
        rst    = 1'b1;
        rp_rst = 1'b1;
        repeat (10) @(posedge clk);
        rst    = 1'b0;
        rp_rst = 1'b0;
        repeat (5) @(posedge clk);

        // Edge patterns + ASCII "Hi RP!"
        test_vec[0] = 8'h00;
        test_vec[1] = 8'hFF;
        test_vec[2] = 8'h55;
        test_vec[3] = 8'hAA;
        test_vec[4] = 8'hA5;
        test_vec[5] = "H";
        test_vec[6] = "i";
        test_vec[7] = "R";
        test_vec[8] = "P";
        test_vec[9] = 8'h0A;

        for (idx = 0; idx < 10; idx = idx + 1) begin
            send_byte_check_echo(test_vec[idx], 1);
        end
        $display("PASS: Echo + LED readout passed for all 10 test bytes");

        test_glitch_rejection;
        test_framing_error;

        test_rp_125mhz_byte(8'hA5);
        test_rp_125mhz_byte(8'h3C);
        $display("PASS: Exact 125 MHz / 115200 baud (CLKS_PER_BIT=%0d) loopback passed", RP_CPB);

        $display("ALL %0d UART CHECKS PASSED!", pass_count);
        $finish;
    end

endmodule
