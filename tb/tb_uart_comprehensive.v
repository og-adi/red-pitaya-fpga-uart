// =============================================================================
// Testbench:   tb_uart_comprehensive
// Description: Exhaustive self-checking verification suite for Red Pitaya 8N1
//              UART RTL. Emits machine-readable result lines and a compact VCD
//              for annotated waveform rendering.
//
// Tests executed:
//   1. Exhaustive 256-byte echo + LED readout sweep (0x00 .. 0xFF)
//   2. Back-to-back zero-idle-gap 4-byte burst through uart_echo pending buffer
//   3. Start-bit glitch rejection sweep (1 .. HALF_BIT-1 clocks)
//   4. Framing-error injection (STOP bit LOW) + clean next-byte recovery
//   5. Exact 125 MHz / 115,200 baud (CLKS_PER_BIT=1085) TX->RX loopback
//   6. Empirical RX baud-rate drift tolerance sweep (-6.0% to +6.0%, 0.5% step)
// =============================================================================
`timescale 1ns / 1ps

module tb_uart_comprehensive;

    // Fast scaled domain for exhaustive 256-byte & glitch sweeps (20 clks/bit)
    localparam integer FAST_CLK_HZ = 20_000_000;
    localparam integer FAST_BAUD   = 1_000_000;
    localparam integer FAST_CLK_NS = 50;
    localparam integer FAST_CPB    = FAST_CLK_HZ / FAST_BAUD; // 20
    localparam integer FAST_HALF   = FAST_CPB / 2;            // 10

    // Exact Red Pitaya domain (125 MHz / 115,200 baud -> CLKS_PER_BIT = 1085)
    localparam integer RP_CLK_HZ   = 125_000_000;
    localparam integer RP_BAUD     = 115_200;
    localparam integer RP_CPB      = (RP_CLK_HZ + (RP_BAUD / 2)) / RP_BAUD; // 1085
    localparam real    RP_BIT_NS   = 1.0e9 / 115200.0; // 8680.555... ns

    // --- Fast domain signals ---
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

    wire [7:0] mon_data;
    wire       mon_valid;
    wire       mon_err;

    uart_rx #(
        .CLK_FREQ_HZ(FAST_CLK_HZ),
        .BAUD_RATE  (FAST_BAUD)
    ) u_mon_rx (
        .clk           (clk),
        .rst           (rst),
        .rx_i          (tx_line),
        .rx_data_o     (mon_data),
        .rx_valid_o    (mon_valid),
        .rx_frame_err_o(mon_err)
    );

    // Track flags in fast domain
    reg saw_valid = 1'b0;
    reg saw_err   = 1'b0;
    always @(posedge clk) begin
        if (rx_valid)     saw_valid <= 1'b1;
        if (rx_frame_err) saw_err   <= 1'b1;
    end

    // --- Exact 125 MHz / 115200 domain signals ---
    reg        rp_clk = 1'b0;
    reg        rp_rst = 1'b1;
    reg        rp_tx_start = 1'b0;
    reg  [7:0] rp_tx_data = 8'd0;
    wire       rp_tx_serial;
    wire       rp_tx_busy;
    wire       rp_tx_done;
    wire [7:0] rp_rx_data;
    wire       rp_rx_valid;
    wire       rp_rx_err;

    // Drift-injection line driven directly by real-time testbench for sweep
    reg        drift_rx_line = 1'b1;
    wire [7:0] drift_rx_data;
    wire       drift_rx_valid;
    wire       drift_rx_err;

    always #4 rp_clk = ~rp_clk; // 125 MHz (8 ns period)

    uart_tx #(
        .CLK_FREQ_HZ(RP_CLK_HZ),
        .BAUD_RATE  (RP_BAUD)
    ) u_rp_tx (
        .clk       (rp_clk),
        .rst       (rp_rst),
        .tx_start_i(rp_tx_start),
        .tx_data_i (rp_tx_data),
        .tx_o      (rp_tx_serial),
        .tx_busy_o (rp_tx_busy),
        .tx_done_o (rp_tx_done)
    );

    uart_rx #(
        .CLK_FREQ_HZ(RP_CLK_HZ),
        .BAUD_RATE  (RP_BAUD)
    ) u_rp_rx (
        .clk           (rp_clk),
        .rst           (rp_rst),
        .rx_i          (rp_tx_serial),
        .rx_data_o     (rp_rx_data),
        .rx_valid_o    (rp_rx_valid),
        .rx_frame_err_o(rp_rx_err)
    );

    uart_rx #(
        .CLK_FREQ_HZ(RP_CLK_HZ),
        .BAUD_RATE  (RP_BAUD)
    ) u_drift_rx (
        .clk           (rp_clk),
        .rst           (rp_rst),
        .rx_i          (drift_rx_line),
        .rx_data_o     (drift_rx_data),
        .rx_valid_o    (drift_rx_valid),
        .rx_frame_err_o(drift_rx_err)
    );

    reg drift_saw_valid = 1'b0;
    reg drift_saw_err   = 1'b0;
    reg [7:0] drift_captured = 8'd0;
    always @(posedge rp_clk) begin
        if (drift_rx_valid) begin
            drift_saw_valid <= 1'b1;
            drift_captured  <= drift_rx_data;
        end
        if (drift_rx_err) drift_saw_err <= 1'b1;
    end

    // --- Fast domain tasks ---
    task automatic send_fast_bit(input reg v);
        begin
            rx_line = v;
            repeat (FAST_CPB) @(posedge clk);
        end
    endtask

    task automatic send_fast_byte(input [7:0] b);
        integer i;
        begin
            send_fast_bit(1'b0);
            for (i = 0; i < 8; i = i + 1) send_fast_bit(b[i]);
            send_fast_bit(1'b1);
        end
    endtask

    task automatic check_echo_byte(input [7:0] b);
        integer tmo;
        begin
            send_fast_byte(b);
            tmo = 0;
            while (!mon_valid && tmo < FAST_CPB * 30) begin
                @(posedge clk);
                tmo = tmo + 1;
            end
            if (!mon_valid || mon_data !== b || led !== b || mon_err) begin
                $display("FAIL: Echo byte 0x%02h (valid=%b data=0x%02h led=0x%02h err=%b)",
                         b, mon_valid, mon_data, led, mon_err);
                $fatal(1);
            end
            // Allow monitor to return cleanly to IDLE
            repeat (2) @(posedge clk);
        end
    endtask

    // --- 125 MHz / 115200 loopback task ---
    task automatic check_rp_byte(input [7:0] b);
        integer tmo;
        begin
            @(posedge rp_clk);
            rp_tx_data  <= b;
            rp_tx_start <= 1'b1;
            @(posedge rp_clk);
            rp_tx_start <= 1'b0;
            tmo = 0;
            while (!rp_rx_valid && tmo < RP_CPB * 14) begin
                @(posedge rp_clk);
                tmo = tmo + 1;
            end
            if (!rp_rx_valid || rp_rx_data !== b || rp_rx_err) begin
                $display("FAIL: 125MHz/115200 byte 0x%02h (valid=%b got=0x%02h err=%b)",
                         b, rp_rx_valid, rp_rx_data, rp_rx_err);
                $fatal(1);
            end
            while (rp_tx_busy) @(posedge rp_clk);
        end
    endtask

    // --- Drift sweep task ---
    task automatic test_baud_drift(input real drift_pct, output integer passed);
        integer i;
        reg [7:0] pat;
        real bit_period_ns;
        begin
            pat = 8'hA5; // Alternating bits (worst-case accumulated edge drift)
            bit_period_ns = RP_BIT_NS / (1.0 + drift_pct / 100.0);
            drift_saw_valid = 1'b0;
            drift_saw_err   = 1'b0;
            drift_captured  = 8'h00;

            // Start bit
            drift_rx_line = 1'b0;
            #(bit_period_ns);
            // Data bits LSB-first
            for (i = 0; i < 8; i = i + 1) begin
                drift_rx_line = pat[i];
                #(bit_period_ns);
            end
            // Stop bit
            drift_rx_line = 1'b1;
            #(bit_period_ns * 2.0);

            passed = (drift_saw_valid && !drift_saw_err && (drift_captured === pat)) ? 1 : 0;
            $display("BAUD_SWEEP,%.2f,%0d,0x%02h,%0d,%0d",
                     drift_pct, passed, drift_captured, drift_saw_valid, drift_saw_err);
        end
    endtask

    integer b, g, k, burst_ok, glitch_rejected, total_checks, drift_ok, drift_pass_cnt;
    integer burst_rx_cnt;
    reg [7:0] burst_exp [0:3];
    reg [7:0] burst_got [0:3];
    reg [7:0] rp_pats   [0:5];
    real drift_val;

    // Monitor burst echoes
    reg capture_burst = 1'b0;
    always @(posedge clk) begin
        if (capture_burst && mon_valid && burst_rx_cnt < 4) begin
            burst_got[burst_rx_cnt] <= mon_data;
            burst_rx_cnt <= burst_rx_cnt + 1;
        end
    end

    initial begin
        total_checks = 0;
        glitch_rejected = 0;
        drift_pass_cnt = 0;

        // Capture a clean, compact VCD of the demo waveforms first
        $dumpfile("results/uart_waveform_capture.vcd");
        $dumpvars(1, clk, rst, rx_line, tx_line, led, rx_valid, rx_frame_err, tx_busy,
                     mon_valid, mon_data);

        // Reset both domains
        repeat (10) @(posedge clk);
        rst = 1'b0;
        rp_rst = 1'b0;
        repeat (5) @(posedge clk);

        // --- Demo waveform sequence recorded into VCD ---
        // 1) Valid 0xA5 echo + LED update
        check_echo_byte(8'hA5);
        // 2) Short glitch (4 clks < HALF_BIT=10) rejected
        saw_valid = 1'b0;
        saw_err   = 1'b0;
        rx_line   = 1'b0;
        repeat (4) @(posedge clk);
        rx_line   = 1'b1;
        repeat (FAST_CPB * 3) @(posedge clk);
        if (saw_valid || saw_err) begin
            $display("FAIL: Demo glitch triggered RX");
            $fatal(1);
        end
        // 3) Framing error (STOP=0)
        saw_valid = 1'b0;
        saw_err   = 1'b0;
        send_fast_bit(1'b0);
        for (k = 0; k < 8; k = k + 1) send_fast_bit(1'b0);
        send_fast_bit(1'b0); // Bad stop bit
        rx_line = 1'b1;
        repeat (FAST_CPB * 3) @(posedge clk);
        if (!saw_err || saw_valid) begin
            $display("FAIL: Framing error not detected");
            $fatal(1);
        end
        // 4) Recovery byte 0x5A
        check_echo_byte(8'h5A);
        $dumpoff;
        $display("PASS: Demo VCD sequence (0xA5 echo, glitch reject, frame err, 0x5A recovery)");
        total_checks = total_checks + 4;

        // --- Test 1: Exhaustive 256-byte echo + LED sweep ---
        for (b = 0; b < 256; b = b + 1) begin
            check_echo_byte(b[7:0]);
        end
        $display("PASS: EXHAUSTIVE_256_BYTES 256/256 bytes echoed and latched on LEDs");
        total_checks = total_checks + 256;

        // --- Test 2: Zero-gap back-to-back 4-byte burst ---
        burst_exp[0] = 8'h11;
        burst_exp[1] = 8'h22;
        burst_exp[2] = 8'h33;
        burst_exp[3] = 8'h44;
        burst_rx_cnt = 0;
        capture_burst = 1'b1;
        for (k = 0; k < 4; k = k + 1) begin
            send_fast_byte(burst_exp[k]);
        end
        // Wait for last echo to complete
        repeat (FAST_CPB * 30) @(posedge clk);
        capture_burst = 1'b0;
        burst_ok = (burst_rx_cnt == 4);
        for (k = 0; k < 4; k = k + 1) begin
            if (burst_got[k] !== burst_exp[k]) burst_ok = 0;
        end
        if (!burst_ok) begin
            $display("FAIL: Back-to-back burst count=%0d got=[%02h,%02h,%02h,%02h]",
                     burst_rx_cnt, burst_got[0], burst_got[1], burst_got[2], burst_got[3]);
            $fatal(1);
        end
        $display("PASS: BACK_TO_BACK_BURST 4/4 zero-gap bytes echoed cleanly");
        total_checks = total_checks + 1;

        // --- Test 3: Start-bit glitch rejection sweep (1 .. HALF_BIT-1 clocks) ---
        for (g = 1; g < FAST_HALF; g = g + 1) begin
            saw_valid = 1'b0;
            saw_err   = 1'b0;
            rx_line   = 1'b0;
            repeat (g) @(posedge clk);
            rx_line   = 1'b1;
            repeat (FAST_CPB * 2) @(posedge clk);
            if (saw_valid || saw_err) begin
                $display("FAIL: Glitch width %0d clocks triggered RX!", g);
                $fatal(1);
            end
            $display("GLITCH_SWEEP,%0d,REJECTED", g);
            glitch_rejected = glitch_rejected + 1;
        end
        $display("PASS: GLITCH_SWEEP %0d/%0d sub-half-bit pulses rejected (HALF_BIT=%0d)",
                 glitch_rejected, FAST_HALF - 1, FAST_HALF);
        total_checks = total_checks + glitch_rejected;

        // --- Test 4: Exact 125 MHz / 115,200 baud loopback ---
        rp_pats[0] = 8'h00;
        rp_pats[1] = 8'hFF;
        rp_pats[2] = 8'h55;
        rp_pats[3] = 8'hAA;
        rp_pats[4] = 8'hA5;
        rp_pats[5] = 8'h3C;
        for (k = 0; k < 6; k = k + 1) begin
            check_rp_byte(rp_pats[k]);
        end
        $display("PASS: EXACT_125MHZ_115200 6/6 bytes passed (CLKS_PER_BIT=%0d)", RP_CPB);
        total_checks = total_checks + 6;

        // --- Test 5: Empirical RX baud-rate drift tolerance (-6.0% to +6.0%) ---
        for (k = -12; k <= 12; k = k + 1) begin
            drift_val = k * 0.5;
            test_baud_drift(drift_val, drift_ok);
            if (drift_ok) drift_pass_cnt = drift_pass_cnt + 1;
        end
        $display("SUMMARY: TOTAL_CHECKS=%0d DRIFT_PASS=%0d/25", total_checks, drift_pass_cnt);
        $display("ALL COMPREHENSIVE UART CHECKS PASSED!");
        $finish;
    end

endmodule
