// =============================================================================
// Testbench:   tb_uart_axi_lite
// Description: Self-checking AXI4-Lite verification for uart_axi_lite.
//              Verifies ID_REG ("UART"), runtime BAUD_DIV, internal loopback
//              (256/256 bytes), external pin loopback, sticky flags, rx_count,
//              LED readout, and soft reset.
// =============================================================================
`timescale 1ns / 1ps

module tb_uart_axi_lite;

    localparam [5:0] ADDR_TX_DATA = 6'h00;
    localparam [5:0] ADDR_RX_DATA = 6'h04;
    localparam [5:0] ADDR_STATUS  = 6'h08;
    localparam [5:0] ADDR_CONTROL = 6'h0C;
    localparam [5:0] ADDR_BAUDDIV = 6'h10;
    localparam [5:0] ADDR_ID      = 6'h14;

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;
    reg  [5:0]  awaddr = 6'd0;
    reg         awvalid = 1'b0;
    wire        awready;
    reg  [31:0] wdata = 32'd0;
    reg  [3:0]  wstrb = 4'hF;
    reg         wvalid = 1'b0;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready = 1'b0;
    reg  [5:0]  araddr = 6'd0;
    reg         arvalid = 1'b0;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready = 1'b0;

    wire        tx_pin;
    reg         ext_rx_force = 1'b1;
    reg         ext_loopback_wire = 1'b0;
    wire        rx_pin = ext_loopback_wire ? tx_pin : ext_rx_force;
    wire [7:0]  led;

    always #4 aclk = ~aclk; // 125 MHz

    uart_axi_lite #(
        .DEFAULT_CLKS_PER_BIT(1085)
    ) dut (
        .s_axi_aclk   (aclk),
        .s_axi_aresetn(aresetn),
        .s_axi_awaddr (awaddr),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),
        .s_axi_wdata  (wdata),
        .s_axi_wstrb  (wstrb),
        .s_axi_wvalid (wvalid),
        .s_axi_wready (wready),
        .s_axi_bresp  (bresp),
        .s_axi_bvalid (bvalid),
        .s_axi_bready (bready),
        .s_axi_araddr (araddr),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),
        .s_axi_rdata  (rdata),
        .s_axi_rresp  (rresp),
        .s_axi_rvalid (rvalid),
        .s_axi_rready (rready),
        .uart_rx_i    (rx_pin),
        .uart_tx_o    (tx_pin),
        .led_o        (led)
    );

    task automatic axi_write(input [5:0] addr, input [31:0] data);
        reg aw_done, w_done;
        begin
            aw_done = 1'b0;
            w_done  = 1'b0;
            @(posedge aclk);
            awaddr  <= addr;
            awvalid <= 1'b1;
            wdata   <= data;
            wvalid  <= 1'b1;
            bready  <= 1'b1;
            while (!aw_done || !w_done) begin
                @(posedge aclk);
                if (awvalid && awready) begin
                    aw_done = 1'b1;
                    awvalid <= 1'b0;
                end
                if (wvalid && wready) begin
                    w_done = 1'b1;
                    wvalid <= 1'b0;
                end
            end
            while (!bvalid) @(posedge aclk);
            if (bresp !== 2'b00) begin
                $display("FAIL: AXI write BRESP=%b addr=0x%02h", bresp, addr);
                $fatal(1);
            end
            @(posedge aclk);
            bready <= 1'b0;
        end
    endtask

    task automatic axi_read(input [5:0] addr, output [31:0] val);
        begin
            @(posedge aclk);
            araddr  <= addr;
            arvalid <= 1'b1;
            rready  <= 1'b1;
            while (!(arvalid && arready)) @(posedge aclk);
            arvalid <= 1'b0;
            while (!rvalid) @(posedge aclk);
            val = rdata;
            if (rresp !== 2'b00) begin
                $display("FAIL: AXI read RRESP=%b addr=0x%02h", rresp, addr);
                $fatal(1);
            end
            @(posedge aclk);
            rready <= 1'b0;
        end
    endtask

    task automatic send_and_check(input [7:0] b);
        reg [31:0] st, rxv;
        integer tmo;
        begin
            axi_write(ADDR_TX_DATA, {24'd0, b});
            tmo = 0;
            st  = 32'd0;
            while (!(st[1]) && tmo < 500) begin
                axi_read(ADDR_STATUS, st);
                tmo = tmo + 1;
            end
            if (!st[1]) begin
                $display("FAIL: Timed out waiting for RX_VALID on 0x%02h (STATUS=0x%08h)", b, st);
                $fatal(1);
            end
            if (st[2]) begin
                $display("FAIL: Unexpected framing error on 0x%02h", b);
                $fatal(1);
            end
            axi_read(ADDR_RX_DATA, rxv);
            if (rxv[7:0] !== b || led !== b) begin
                $display("FAIL: Loopback mismatch sent=0x%02h got=0x%02h led=0x%02h", b, rxv[7:0], led);
                $fatal(1);
            end
            // Ensure TX finishes before next byte
            tmo = 0;
            st  = 32'h1;
            while (st[0] && tmo < 200) begin
                axi_read(ADDR_STATUS, st);
                tmo = tmo + 1;
            end
        end
    endtask

    reg [31:0] rd;
    integer i;

    initial begin
        aresetn = 1'b0;
        repeat (10) @(posedge aclk);
        aresetn = 1'b1;
        repeat (5) @(posedge aclk);

        // 1. Check ID register and default BAUD_DIV
        axi_read(ADDR_ID, rd);
        if (rd !== 32'h5541_5254) begin
            $display("FAIL: ID_REG expected 0x55415254 got 0x%08h", rd);
            $fatal(1);
        end
        axi_read(ADDR_BAUDDIV, rd);
        if (rd !== 32'd1085) begin
            $display("FAIL: Default BAUD_DIV expected 1085 got %0d", rd);
            $fatal(1);
        end
        $display("PASS: AXI_ID=0x55415254 ('UART'), default BAUD_DIV=1085");

        // 2. Speed up simulation via runtime BAUD_DIV=10 + internal loopback
        axi_write(ADDR_BAUDDIV, 32'd10);
        axi_read(ADDR_BAUDDIV, rd);
        if (rd !== 32'd10) begin
            $display("FAIL: BAUD_DIV update failed got %0d", rd);
            $fatal(1);
        end
        axi_write(ADDR_CONTROL, 32'h0000_0002); // internal_loopback_en = 1

        // 3. Exhaustive 256-byte AXI internal loopback sweep
        for (i = 0; i < 256; i = i + 1) begin
            send_and_check(i[7:0]);
        end
        axi_read(ADDR_STATUS, rd);
        if (rd[31:16] !== 16'd256) begin
            $display("FAIL: rx_count expected 256 got %0d", rd[31:16]);
            $fatal(1);
        end
        $display("PASS: AXI_INTERNAL_LOOPBACK 256/256 bytes (rx_count=256)");

        // 4. External pin loopback (DIO0_P -> DIO0_N simulation wire)
        axi_write(ADDR_CONTROL, 32'h0000_0001); // soft_rst (clears loopback_en & count)
        repeat (5) @(posedge aclk);
        ext_loopback_wire = 1'b1;
        send_and_check(8'hA5);
        send_and_check(8'h3C);
        send_and_check(8'hFF);
        send_and_check(8'h00);
        axi_read(ADDR_STATUS, rd);
        if (rd[31:16] !== 16'd4) begin
            $display("FAIL: External loopback rx_count expected 4 got %0d", rd[31:16]);
            $fatal(1);
        end
        $display("PASS: AXI_EXTERNAL_PIN_LOOPBACK 4/4 bytes (rx_count=4)");

        // 5. Verify rx_valid sticky clears on RX_DATA read
        if (rd[1] !== 1'b0) begin
            $display("FAIL: rx_valid_sticky should be cleared after RX_DATA read");
            $fatal(1);
        end
        $display("ALL AXI4-LITE UART CHECKS PASSED!");
        $finish;
    end

endmodule
