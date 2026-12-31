// =============================================================================
// Module:      uart_axi_lite
// Description: AXI4-Lite register wrapper around the verified uart_tx/uart_rx
//              cores so the Zynq-7010/7020 ARM PS (Linux / Python /dev/mem or
//              Red Pitaya `monitor`) can drive and read the 8N1 FPGA UART
//              safely while coexisting with Red Pitaya OS 6.12.0.
//
// Register Map (byte offsets, 32-bit aligned, base 0x4000_0000):
//   0x00  TX_DATA  (W)   [7:0]  Byte to transmit (write triggers tx_start)
//   0x04  RX_DATA  (R)   [7:0]  Last received byte (reading clears RX_VALID)
//   0x08  STATUS   (R)   [0]    tx_busy
//                        [1]    rx_valid_sticky (set on RX frame, clr on read)
//                        [2]    rx_frame_err_sticky
//                        [3]    tx_done_sticky
//                        [4]    internal_loopback_en
//                        [31:16] rx_byte_count[15:0] (wraps mod 65536)
//   0x0C  CONTROL  (R/W) [0]    soft_rst (self-clearing 1-cycle strobe)
//                        [1]    internal_loopback_en (routes TX -> RX internally)
//                        [2]    clear_flags (self-clearing strobe)
//   0x10  BAUD_DIV (R/W) [15:0] Clocks per bit (default 1085 @ 125 MHz = 115200)
//   0x14  ID_REG   (R)   [31:0] Constant 0x55415254 ("UART")
// =============================================================================
`timescale 1ns / 1ps

module uart_axi_lite #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 6,
    parameter integer DEFAULT_CLKS_PER_BIT = 1085 // 125 MHz / 115200
) (
    // AXI4-Lite Slave Interface
    input  wire                            s_axi_aclk,
    input  wire                            s_axi_aresetn,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]   s_axi_awaddr,
    input  wire                            s_axi_awvalid,
    output reg                             s_axi_awready,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]   s_axi_wdata,
    input  wire [C_S_AXI_DATA_WIDTH/8-1:0] s_axi_wstrb,
    input  wire                            s_axi_wvalid,
    output reg                             s_axi_wready,
    output reg  [1:0]                      s_axi_bresp,
    output reg                             s_axi_bvalid,
    input  wire                            s_axi_bready,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]   s_axi_araddr,
    input  wire                            s_axi_arvalid,
    output reg                             s_axi_arready,
    output reg  [C_S_AXI_DATA_WIDTH-1:0]   s_axi_rdata,
    output reg  [1:0]                      s_axi_rresp,
    output reg                             s_axi_rvalid,
    input  wire                            s_axi_rready,

    // Physical UART pins & LEDs
    input  wire                            uart_rx_i,
    output wire                            uart_tx_o,
    output reg  [7:0]                      led_o
);

    localparam [31:0] UART_ID_MAGIC = 32'h5541_5254; // "UART"

    localparam [3:0] REG_TX_DATA = 4'h0; // 0x00
    localparam [3:0] REG_RX_DATA = 4'h1; // 0x04
    localparam [3:0] REG_STATUS  = 4'h2; // 0x08
    localparam [3:0] REG_CONTROL = 4'h3; // 0x0C
    localparam [3:0] REG_BAUDDIV = 4'h4; // 0x10
    localparam [3:0] REG_ID      = 4'h5; // 0x14

    // Registers & UART control signals
    reg        soft_rst;
    reg        loopback_en;
    reg [15:0] clks_per_bit;
    reg        tx_start;
    reg [7:0]  tx_data_reg;

    wire       core_rst = (~s_axi_aresetn) | soft_rst;
    wire       tx_serial;
    wire       tx_busy;
    wire       tx_done;
    wire       rx_mux = loopback_en ? tx_serial : uart_rx_i;
    wire [7:0] rx_data;
    wire       rx_valid;
    wire       rx_frame_err;

    reg [7:0]  rx_latched;
    reg        rx_valid_sticky;
    reg        rx_err_sticky;
    reg        tx_done_sticky;
    reg [15:0] rx_count;

    assign uart_tx_o = tx_serial;

    // -------------------------------------------------------------------------
    // Runtime-programmable 8N1 TX & RX cores (reuse verified FSM structure)
    // -------------------------------------------------------------------------
    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_START = 2'd1;
    localparam [1:0] S_DATA  = 2'd2;
    localparam [1:0] S_STOP  = 2'd3;

    // --- TX ---
    reg [1:0]  tx_state;
    reg [15:0] tx_cnt;
    reg [2:0]  tx_bit;
    reg [7:0]  tx_shift;
    reg        tx_out_r;
    reg        tx_done_r;

    assign tx_serial = tx_out_r;
    assign tx_busy   = (tx_state != S_IDLE);
    assign tx_done   = tx_done_r;

    wire [15:0] cpb_safe = (clks_per_bit >= 16'd2) ? clks_per_bit : 16'd2;
    wire [15:0] half_cpb = cpb_safe >> 1;

    always @(posedge s_axi_aclk) begin
        if (core_rst) begin
            tx_state  <= S_IDLE;
            tx_cnt    <= 16'd0;
            tx_bit    <= 3'd0;
            tx_shift  <= 8'd0;
            tx_out_r  <= 1'b1;
            tx_done_r <= 1'b0;
        end else begin
            tx_done_r <= 1'b0;
            case (tx_state)
                S_IDLE: begin
                    tx_out_r <= 1'b1;
                    tx_cnt   <= 16'd0;
                    tx_bit   <= 3'd0;
                    if (tx_start) begin
                        tx_shift <= tx_data_reg;
                        tx_state <= S_START;
                    end
                end
                S_START: begin
                    tx_out_r <= 1'b0;
                    if (tx_cnt >= cpb_safe - 16'd1) begin
                        tx_cnt   <= 16'd0;
                        tx_state <= S_DATA;
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
                S_DATA: begin
                    tx_out_r <= tx_shift[tx_bit];
                    if (tx_cnt >= cpb_safe - 16'd1) begin
                        tx_cnt <= 16'd0;
                        if (tx_bit == 3'd7) begin
                            tx_bit   <= 3'd0;
                            tx_state <= S_STOP;
                        end else begin
                            tx_bit <= tx_bit + 3'd1;
                        end
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
                S_STOP: begin
                    tx_out_r <= 1'b1;
                    if (tx_cnt >= cpb_safe - 16'd1) begin
                        tx_cnt    <= 16'd0;
                        tx_done_r <= 1'b1;
                        tx_state  <= S_IDLE;
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
                default: tx_state <= S_IDLE;
            endcase
        end
    end

    // --- RX (2-FF CDC synchronizer + mid-bit start reject + framing err) ---
    reg rx_s1, rx_s2;
    reg [1:0]  rx_state;
    reg [15:0] rx_cnt;
    reg [2:0]  rx_bit;
    reg [7:0]  rx_shift;
    reg [7:0]  rx_data_r;
    reg        rx_valid_r;
    reg        rx_err_r;

    assign rx_data      = rx_data_r;
    assign rx_valid     = rx_valid_r;
    assign rx_frame_err = rx_err_r;

    always @(posedge s_axi_aclk) begin
        if (core_rst) begin
            rx_s1 <= 1'b1;
            rx_s2 <= 1'b1;
        end else begin
            rx_s1 <= rx_mux;
            rx_s2 <= rx_s1;
        end
    end

    always @(posedge s_axi_aclk) begin
        if (core_rst) begin
            rx_state   <= S_IDLE;
            rx_cnt     <= 16'd0;
            rx_bit     <= 3'd0;
            rx_shift   <= 8'd0;
            rx_data_r  <= 8'd0;
            rx_valid_r <= 1'b0;
            rx_err_r   <= 1'b0;
        end else begin
            rx_valid_r <= 1'b0;
            rx_err_r   <= 1'b0;
            case (rx_state)
                S_IDLE: begin
                    rx_cnt <= 16'd0;
                    rx_bit <= 3'd0;
                    if (!rx_s2) begin
                        rx_state <= S_START;
                    end
                end
                S_START: begin
                    if (rx_cnt >= half_cpb - 16'd1) begin
                        if (!rx_s2) begin
                            rx_cnt   <= 16'd0;
                            rx_state <= S_DATA;
                        end else begin
                            rx_state <= S_IDLE;
                        end
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
                S_DATA: begin
                    if (rx_cnt >= cpb_safe - 16'd1) begin
                        rx_cnt           <= 16'd0;
                        rx_shift[rx_bit] <= rx_s2;
                        if (rx_bit == 3'd7) begin
                            rx_bit   <= 3'd0;
                            rx_state <= S_STOP;
                        end else begin
                            rx_bit <= rx_bit + 3'd1;
                        end
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
                S_STOP: begin
                    if (rx_cnt >= cpb_safe - 16'd1) begin
                        rx_cnt <= 16'd0;
                        if (rx_s2) begin
                            rx_data_r  <= rx_shift;
                            rx_valid_r <= 1'b1;
                        end else begin
                            rx_err_r <= 1'b1;
                        end
                        rx_state <= S_IDLE;
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
                default: rx_state <= S_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // AXI4-Lite Write & Read FSMs (single-cycle handshake, zero wait states)
    // -------------------------------------------------------------------------
    reg [C_S_AXI_ADDR_WIDTH-1:0] aw_addr_lat;
    reg aw_seen;
    reg w_seen;
    reg [31:0] w_data_lat;

    wire rd_fire = s_axi_arvalid && s_axi_arready;
    wire [3:0] rd_idx = s_axi_araddr[5:2];

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_awready   <= 1'b0;
            s_axi_wready    <= 1'b0;
            s_axi_bvalid    <= 1'b0;
            s_axi_bresp     <= 2'b00;
            s_axi_arready   <= 1'b0;
            s_axi_rvalid    <= 1'b0;
            s_axi_rresp     <= 2'b00;
            s_axi_rdata     <= 32'd0;
            aw_seen         <= 1'b0;
            w_seen          <= 1'b0;
            aw_addr_lat     <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            w_data_lat      <= 32'd0;
            soft_rst        <= 1'b0;
            loopback_en     <= 1'b0;
            clks_per_bit    <= DEFAULT_CLKS_PER_BIT[15:0];
            tx_start        <= 1'b0;
            tx_data_reg     <= 8'd0;
            rx_latched      <= 8'd0;
            rx_valid_sticky <= 1'b0;
            rx_err_sticky   <= 1'b0;
            tx_done_sticky  <= 1'b0;
            rx_count        <= 16'd0;
            led_o           <= 8'd0;
        end else begin
            // Default 1-cycle strobes
            tx_start      <= 1'b0;
            soft_rst      <= 1'b0;
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;

            // Track RX events & sticky flags
            if (rx_valid) begin
                rx_latched      <= rx_data;
                rx_valid_sticky <= 1'b1;
                rx_count        <= rx_count + 16'd1;
                led_o           <= rx_data;
            end
            if (rx_frame_err) begin
                rx_err_sticky <= 1'b1;
            end
            if (tx_done) begin
                tx_done_sticky <= 1'b1;
            end

            // Capture AW / W channels independently
            if (s_axi_awvalid && !aw_seen && !s_axi_bvalid) begin
                aw_seen       <= 1'b1;
                aw_addr_lat   <= s_axi_awaddr;
                s_axi_awready <= 1'b1;
            end
            if (s_axi_wvalid && !w_seen && !s_axi_bvalid) begin
                w_seen       <= 1'b1;
                w_data_lat   <= s_axi_wdata;
                s_axi_wready <= 1'b1;
            end

            // Commit write when both AW and W have arrived
            if (aw_seen && w_seen && !s_axi_bvalid) begin
                aw_seen      <= 1'b0;
                w_seen       <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00; // OKAY

                case (aw_addr_lat[5:2])
                    REG_TX_DATA: begin
                        if (!tx_busy) begin
                            tx_data_reg <= w_data_lat[7:0];
                            tx_start    <= 1'b1;
                        end
                    end
                    REG_CONTROL: begin
                        if (w_data_lat[0]) begin
                            soft_rst        <= 1'b1;
                            rx_valid_sticky <= 1'b0;
                            rx_err_sticky   <= 1'b0;
                            tx_done_sticky  <= 1'b0;
                            rx_count        <= 16'd0;
                            led_o           <= 8'd0;
                        end
                        loopback_en <= w_data_lat[1];
                        if (w_data_lat[2]) begin
                            rx_valid_sticky <= 1'b0;
                            rx_err_sticky   <= 1'b0;
                            tx_done_sticky  <= 1'b0;
                        end
                    end
                    REG_BAUDDIV: begin
                        if (w_data_lat[15:0] >= 16'd2) begin
                            clks_per_bit <= w_data_lat[15:0];
                        end
                    end
                    default: ;
                endcase
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            // Read channel
            if (rd_fire) begin
                s_axi_arready <= 1'b0;
                s_axi_rvalid  <= 1'b1;
                s_axi_rresp   <= 2'b00; // OKAY
                case (rd_idx)
                    REG_TX_DATA: s_axi_rdata <= {24'd0, tx_data_reg};
                    REG_RX_DATA: begin
                        s_axi_rdata <= {24'd0, rx_latched};
                        if (!rx_valid) begin
                            rx_valid_sticky <= 1'b0; // Consume flag on read
                        end
                    end
                    REG_STATUS: begin
                        s_axi_rdata <= {
                            rx_count,
                            11'd0,
                            loopback_en,
                            tx_done_sticky,
                            rx_err_sticky,
                            rx_valid_sticky,
                            tx_busy
                        };
                    end
                    REG_CONTROL: s_axi_rdata <= {30'd0, loopback_en, 1'b0};
                    REG_BAUDDIV: s_axi_rdata <= {16'd0, clks_per_bit};
                    REG_ID:      s_axi_rdata <= UART_ID_MAGIC;
                    default:     s_axi_rdata <= 32'd0;
                endcase
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid  <= 1'b0;
                s_axi_arready <= 1'b1;
            end else if (!s_axi_rvalid) begin
                s_axi_arready <= 1'b1;
            end
        end
    end

endmodule
