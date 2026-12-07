

module top (
        input  wire clk,
        output reg  led = 1'b1,

        output wire data0_p,
        output wire data0_n,

        output wire data1_p,
        output wire data1_n,

        output wire sync_p,
        output wire sync_n,

        input  wire uart_rx,
        output wire uart_tx
    );

    localparam integer UART_FIFO_DEPTH = 16;
    localparam integer UART_BAUD = 115200;
    localparam integer CLK_FREQ = 27_000_000;
    localparam integer CLK_PLL_FREQ = 100_000_000;
    

    (* syn_keep = 1 *) wire rst_n;
    imitate_reset_on_power_up i_reset_on_power_up (clk, rst_n);
    // ========================================
    // LED BLINK
    // ========================================

    reg [23:0] counter = 0;
    initial
        led = 1'b1;

    always @(posedge clk)
    begin
        if (counter == 13_499_999)
        begin
            counter <= 0;
            led <= ~led;
        end
        else
        begin
            counter <= counter + 1'b1;
        end
    end

    // ========================================
    // PRBS 127
    // ========================================

    wire prbs0_data, prbs1_data, prbs_sync;
    wire [1:0] gen_enable;
    wire [7:0] uart_pulse_ticks;
    wire [15:0] uart_delay_ticks;
    wire uart_timing_update;
    reg [7:0] psp_pulse_ticks;
    reg [15:0] psp_delay_ticks;
    (* syn_keep = 1 *) reg timing_update_meta;
    reg timing_update_sync;
    reg timing_update_seen;
    (* syn_keep = 1 *) reg [1:0] gen_enable_meta;
    reg [1:0] gen_enable_sync;
    (* syn_keep = 1 *) reg [1:0] psp_reset_sync;
    wire psp_start;
    wire [7:0] frame_pulse_ticks;

    Gowin_rPLL pll_inst(
        .clkout(clk_100mhz), //output clkout
        .clkin(clk) //input clkin
    );

    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n)
            psp_reset_sync <= 2'b00;
        else
            psp_reset_sync <= {psp_reset_sync[0], 1'b1};
    end

    always @(posedge clk_100mhz) begin
        if (!psp_reset_sync[1]) begin
            gen_enable_sync <= 2'b00;
            gen_enable_meta <= 2'b00;
            timing_update_meta <= 1'b0;
            timing_update_sync <= 1'b0;
            timing_update_seen <= 1'b0;
            psp_pulse_ticks <= 8'd4;
            psp_delay_ticks <= 16'd0;
        end else begin
            gen_enable_meta <= gen_enable;
            gen_enable_sync <= gen_enable_meta;
            // Timing bytes remain stable until another complete UART frame.
            timing_update_meta <= uart_timing_update;
            timing_update_sync <= timing_update_meta;
            if (timing_update_sync != timing_update_seen) begin
                timing_update_seen <= timing_update_sync;
                psp_pulse_ticks <= uart_pulse_ticks;
                psp_delay_ticks <= uart_delay_ticks;
            end
        end
    end

    psp_sync sync_inst (
        .clk_i          (clk_100mhz),
        .rstn_i         (psp_reset_sync[1]),
        .pulse_ticks_i  (psp_pulse_ticks),
        .frame_pulse_ticks_o (frame_pulse_ticks),
        .start_o        (psp_start),
        .sync_o         (prbs_sync)
    );

    psp_generator #(.TIMING_WIDTH(8)) psp0_inst (
        .clk_i         (clk_100mhz),
        .rstn_i        (psp_reset_sync[1]),
        .enable_i      (gen_enable_sync[0]),
        .start_i       (psp_start),
        .pulse_ticks_i (frame_pulse_ticks),
        .delay_ticks_i (psp_delay_ticks[7:0]),
        .data_o        (prbs0_data)
    );

    psp_generator #(.TIMING_WIDTH(8)) psp1_inst (
        .clk_i         (clk_100mhz),
        .rstn_i        (psp_reset_sync[1]),
        .enable_i      (gen_enable_sync[1]),
        .start_i       (psp_start),
        .pulse_ticks_i (frame_pulse_ticks),
        .delay_ticks_i (psp_delay_ticks[15:8]),
        .data_o        (prbs1_data)
    );

    // ========================================
    // COMPLEMENTARY DIFFERENTIAL OUTPUT BUFFERS
    // ========================================
    ELVDS_OBUF lvds_data (
                   .I  (prbs0_data),
                   .O  (data0_p),
                   .OB (data0_n)
               );

    ELVDS_OBUF lvds_clk (
                   .I  (prbs1_data),
                   .O  (data1_p),
                   .OB (data1_n)
               );

    ELVDS_OBUF lvds_sync (
                   .I  (prbs_sync),
                   .O  (sync_p),
                   .OB (sync_n)
               );


    (* syn_keep = 1 *) wire [7:0] uart_rx_data;
    (* syn_keep = 1 *) wire uart_rx_valid, uart_rx_ready;
    wire [7:0] uart_tx_data;
    (* syn_keep = 1 *) wire uart_tx_valid, uart_tx_ready;

    uart_fsm command_parser (
                 .clk_i              (clk),
                 .rstn_i             (rst_n),
                 .rx_data_i          (uart_rx_data),
                 .rx_valid_i         (uart_rx_valid),
                 .rx_ready_o         (uart_rx_ready),
                 .generator_enable_o (gen_enable),
                 .pulse_ticks_o       (uart_pulse_ticks),
                 .delay_ticks_o       (uart_delay_ticks),
                 .timing_update_o     (uart_timing_update),
                 .tx_data_o          (uart_tx_data),
                 .tx_valid_o         (uart_tx_valid),
                 .tx_ready_i         (uart_tx_ready)
             );

    uart #(
             .CLK_FREQ      (27_000_000),
             .BAUD_RATE     (115200),
             .RX_FIFO_DEPTH (16),
             .TX_FIFO_DEPTH (16)
         ) uart_inst (
             .clk_i      (clk),
             .rstn_i     (rst_n),

             .rx_i       (uart_rx),
             .tx_o       (uart_tx),

             .rx_data_o  (uart_rx_data),
             .rx_valid_o (uart_rx_valid),
             .rx_ready_i (uart_rx_ready),

             .tx_data_i  (uart_tx_data),
             .tx_valid_i (uart_tx_valid),
             .tx_ready_o (uart_tx_ready),

             .rx_busy_o  (),
             .tx_busy_o  (),
             .rx_level_o (),
             .tx_level_o ()
         );

endmodule
