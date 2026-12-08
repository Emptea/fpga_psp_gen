

module top (
        input  wire clk,
        output reg  led = 1'b1,

        output wire data0_p,
        output wire data0_n,

        output wire data1_p,
        output wire data1_n,

        output wire sync_p,
        output wire sync_n,
        output wire sync0_delayed_p,
        output wire sync0_delayed_n,
        output wire sync1_delayed_p,
        output wire sync1_delayed_n,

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
    wire [15:0] uart_sync_delay_ticks, uart_sync_width_ticks;
    wire [11:0] uart_length;
    wire [3:0] uart_published_banks, active_banks;
    wire [1:0] uart_custom_enable, frame_custom;
    wire [15:0] uart_first_bytes;
    wire upload_write, upload_generator;
    wire [10:0] upload_address;
    wire [7:0] upload_data;
    wire [10:0] custom0_address, custom1_address;
    wire [7:0] custom0_data, custom1_data;
    (* syn_keep = 1 *) reg [3:0] active_banks_meta;
    reg [3:0] uart_active_banks;
    wire uart_timing_update;
    reg [7:0] psp_pulse_ticks;
    reg [15:0] psp_delay_ticks;
    reg [15:0] psp_sync_delay_ticks, psp_sync_width_ticks;
    reg [11:0] psp_length;
    reg [3:0] psp_published_banks, frame_banks;
    reg [1:0] psp_custom_enable;
    reg [15:0] psp_first_bytes, frame_first_bytes;
    (* syn_keep = 1 *) reg timing_update_meta;
    reg timing_update_sync;
    reg timing_update_seen;
    (* syn_keep = 1 *) reg [1:0] gen_enable_meta;
    reg [1:0] gen_enable_sync;
    (* syn_keep = 1 *) reg [1:0] psp_reset_sync;
    wire psp_start;
    wire [1:0] delayed_sync;
    genvar sync_channel;
    generate
        for (sync_channel = 0; sync_channel < 2; sync_channel = sync_channel + 1) begin : sync_pulse
            wire [7:0] delay_ticks = psp_sync_delay_ticks[sync_channel*8 +: 8];
            wire [7:0] width_ticks = psp_sync_width_ticks[sync_channel*8 +: 8];
            reg [15:0] delay_low, delay_high;
            reg [254:0] pending;
            wire [255:0] shifted = {1'b0, pending};
            wire trigger_pulse = pending[0] || (psp_start && delay_low[0] && delay_high[0]);
            reg [7:0] ticks_left;

            always @(posedge clk_100mhz) begin
                delay_low <= 16'b1 << delay_ticks[3:0];
                delay_high <= 16'b1 << delay_ticks[7:4];
            end

            for (genvar slot = 0; slot < 255; slot = slot + 1) begin : delay_slot
                localparam [7:0] DELAY = slot + 1;
                always @(posedge clk_100mhz)
                    pending[slot] <= psp_reset_sync[1] &&
                        (shifted[slot+1] ||
                         (psp_start && delay_low[DELAY[3:0]] && delay_high[DELAY[7:4]]));
            end

            assign delayed_sync[sync_channel] = psp_reset_sync[1] &&
                                               (trigger_pulse || ticks_left != 0);
            always @(posedge clk_100mhz) begin
                if (!psp_reset_sync[1])
                    ticks_left <= 0;
                else if (trigger_pulse)
                    ticks_left <= width_ticks == 0 ? 8'd0 : width_ticks - 1'b1;
                else if (ticks_left != 0)
                    ticks_left <= ticks_left - 1'b1;
            end
        end
    endgenerate

    wire [7:0] frame_pulse_reload;
    wire [11:0] frame_length;

    Gowin_rPLL pll_inst(
                   .clkout(clk_100mhz), //output clkout
                   .clkin(clk) //input clkin
               );

    always @(posedge clk_100mhz or negedge rst_n)
    begin
        if (!rst_n)
            psp_reset_sync <= 2'b00;
        else
            psp_reset_sync <= {psp_reset_sync[0], 1'b1};
    end

    always @(posedge clk_100mhz)
    begin
        if (!psp_reset_sync[1])
        begin
            gen_enable_sync <= 2'b00;
            gen_enable_meta <= 2'b00;
            timing_update_meta <= 1'b0;
            timing_update_sync <= 1'b0;
            timing_update_seen <= 1'b0;
            psp_pulse_ticks <= 8'd4;
            psp_delay_ticks <= 16'd0;
            psp_sync_delay_ticks <= 16'd0;
            psp_sync_width_ticks <= 16'h0101;
            psp_length <= 12'd127;
            psp_published_banks <= 0;
            psp_custom_enable <= 0;
            psp_first_bytes <= 0;
            frame_banks <= 0;
            frame_first_bytes <= 0;
        end
        else
        begin
            gen_enable_meta <= gen_enable;
            gen_enable_sync <= gen_enable_meta;
            // Timing bytes remain stable until another complete UART frame.
            timing_update_meta <= uart_timing_update;
            timing_update_sync <= timing_update_meta;
            if (timing_update_sync != timing_update_seen)
            begin
                timing_update_seen <= timing_update_sync;
                psp_pulse_ticks <= uart_pulse_ticks;
                psp_delay_ticks <= uart_delay_ticks;
                psp_sync_delay_ticks <= uart_sync_delay_ticks;
                psp_sync_width_ticks <= uart_sync_width_ticks;
                psp_length <= uart_length;
                psp_published_banks <= uart_published_banks;
                psp_custom_enable <= uart_custom_enable;
                psp_first_bytes <= uart_first_bytes;
            end
            if (psp_start)
            begin
                frame_banks <= psp_published_banks;
                frame_first_bytes <= psp_first_bytes;
            end
        end
    end

    always @(posedge clk)
    begin
        if (!rst_n)
        begin
            active_banks_meta <= 0;
            uart_active_banks <= 0;
        end
        else
        begin
            active_banks_meta <= active_banks;
            uart_active_banks <= active_banks_meta;
        end
    end

    psp_custom_store custom0_store (
                         .write_clk_i(clk), .write_i(upload_write && !upload_generator),
                         .write_address_i(upload_address), .write_data_i(upload_data),
                         .read_clk_i(clk_100mhz), .read_address_i(custom0_address),
                         .read_data_o(custom0_data)
                     );

    psp_custom_store custom1_store (
                         .write_clk_i(clk), .write_i(upload_write && upload_generator),
                         .write_address_i(upload_address), .write_data_i(upload_data),
                         .read_clk_i(clk_100mhz), .read_address_i(custom1_address),
                         .read_data_o(custom1_data)
                     );

    psp_sync sync_inst (
                 .clk_i          (clk_100mhz),
                 .rstn_i         (psp_reset_sync[1]),
                 .pulse_ticks_i  (psp_pulse_ticks),
                 .length_i       (psp_length),
                 .custom_i       (psp_custom_enable),
                 .frame_pulse_reload_o (frame_pulse_reload),
                 .frame_length_o (frame_length),
                 .frame_custom_o (frame_custom),
                 .start_o        (psp_start),
                 .sync_o         (prbs_sync)
             );

    psp_generator #(.TIMING_WIDTH(8)) psp0_inst (
                      .clk_i         (clk_100mhz),
                      .rstn_i        (psp_reset_sync[1]),
                      .enable_i      (gen_enable_sync[0]),
                      .start_i       (psp_start),
                      .pulse_reload_i (frame_pulse_reload),
                      .delay_ticks_i (psp_delay_ticks[7:0]),
                      .length_i      (frame_length),
                      .custom_i      (frame_custom[0]),
                      .published_bank_i (frame_banks[1:0]),
                      .first_byte_i  (frame_first_bytes[7:0]),
                      .custom_read_data_i (custom0_data),
                      .custom_read_address_o (custom0_address),
                      .active_bank_o (active_banks[1:0]),
                      .data_o        (prbs0_data)
                  );

    psp_generator #(.TIMING_WIDTH(8)) psp1_inst (
                      .clk_i         (clk_100mhz),
                      .rstn_i        (psp_reset_sync[1]),
                      .enable_i      (gen_enable_sync[1]),
                      .start_i       (psp_start),
                      .pulse_reload_i (frame_pulse_reload),
                      .delay_ticks_i (psp_delay_ticks[15:8]),
                      .length_i      (frame_length),
                      .custom_i      (frame_custom[1]),
                      .published_bank_i (frame_banks[3:2]),
                      .first_byte_i  (frame_first_bytes[15:8]),
                      .custom_read_data_i (custom1_data),
                      .custom_read_address_o (custom1_address),
                      .active_bank_o (active_banks[3:2]),
                      .data_o        (prbs1_data)
                  );

    // ========================================
    // COMPLEMENTARY DIFFERENTIAL OUTPUT BUFFERS
    // ========================================
    ELVDS_OBUF lvds_data0 (
                   .I  (prbs0_data),
                   .O  (data0_p),
                   .OB (data0_n)
               );

    ELVDS_OBUF lvds_data1 (
                   .I  (prbs1_data),
                   .O  (data1_p),
                   .OB (data1_n)
               );

    ELVDS_OBUF lvds_sync (
                   .I  (psp_start),
                   .O  (sync_p),
                   .OB (sync_n)
               );

    ELVDS_OBUF lvds_sync0_delayed (
                    .I  (delayed_sync[0]),
                   .O  (sync0_delayed_p),
                   .OB (sync0_delayed_n)
               );

     ELVDS_OBUF lvds_sync1_delayed (
                    .I  (delayed_sync[1]),
                   .O  (sync1_delayed_p),
                   .OB (sync1_delayed_n)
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
                 .sync_delay_ticks_o  (uart_sync_delay_ticks),
                 .sync_width_ticks_o  (uart_sync_width_ticks),
                 .length_o            (uart_length),
                 .active_banks_i      (uart_active_banks),
                 .published_banks_o   (uart_published_banks),
                 .custom_enable_o     (uart_custom_enable),
                 .custom_first_bytes_o (uart_first_bytes),
                 .upload_write_o      (upload_write),
                 .upload_generator_o  (upload_generator),
                 .upload_address_o    (upload_address),
                 .upload_data_o       (upload_data),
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
