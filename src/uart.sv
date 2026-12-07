module uart #(
    parameter integer CLK_FREQ      = 27_000_000,
    parameter integer BAUD_RATE     = 115200,
    parameter integer RX_FIFO_DEPTH = 16,
    parameter integer TX_FIFO_DEPTH = 16
)(
    input  logic clk_i,
    input  logic rstn_i,

    input  logic rx_i,
    output logic tx_o,

    output logic [7:0] rx_data_o,
    output logic       rx_valid_o,
    input  logic       rx_ready_i,

    input  logic [7:0] tx_data_i,
    input  logic       tx_valid_i,
    output logic       tx_ready_o,

    output logic rx_busy_o,
    output logic tx_busy_o,

    output logic [$clog2(RX_FIFO_DEPTH):0]
        rx_level_o,

    output logic [$clog2(TX_FIFO_DEPTH):0]
        tx_level_o
);

    localparam logic [15:0] BAUD_DIV =
        (CLK_FREQ + BAUD_RATE / 2)
        / BAUD_RATE - 1;

    logic [7:0] rx_data;
    logic       rx_valid;
    logic       rx_ready;

    logic [7:0] tx_data;
    logic       tx_valid;
    logic       tx_ready;

    // ========================================
    // UART Receiver
    // ========================================

    uart_rx rx_inst (
        .clk_i           (clk_i),
        .rstn_i          (rstn_i),

        .rx_i            (rx_i),

        .cfg_div_i       (BAUD_DIV),
        .cfg_en_i        (1'b1),
        .cfg_parity_en_i (1'b0),
        .cfg_bits_i      (2'b11),

        .busy_o          (rx_busy_o),
        .err_o           (),
        .err_clr_i       (1'b1),

        .rx_data_o       (rx_data),
        .rx_valid_o      (rx_valid),
        .rx_ready_i      (rx_ready)
    );

    // ========================================
    // RX FIFO
    // ========================================

    io_generic_fifo #(
        .DATA_WIDTH   (8),
        .BUFFER_DEPTH (RX_FIFO_DEPTH)
    ) rx_fifo_inst (
        .clk_i      (clk_i),
        .rstn_i     (rstn_i),
        .clr_i      (1'b0),

        .elements_o (rx_level_o),

        // Input from UART RX
        .data_i     (rx_data),
        .valid_i    (rx_valid),
        .ready_o    (rx_ready),

        // Output to application
        .data_o     (rx_data_o),
        .valid_o    (rx_valid_o),
        .ready_i    (rx_ready_i)
    );

    // ========================================
    // TX FIFO
    // ========================================

    io_generic_fifo #(
        .DATA_WIDTH   (8),
        .BUFFER_DEPTH (TX_FIFO_DEPTH)
    ) tx_fifo_inst (
        .clk_i      (clk_i),
        .rstn_i     (rstn_i),
        .clr_i      (1'b0),

        .elements_o (tx_level_o),

        // Input from application
        .data_i     (tx_data_i),
        .valid_i    (tx_valid_i),
        .ready_o    (tx_ready_o),

        // Output to UART TX
        .data_o     (tx_data),
        .valid_o    (tx_valid),
        .ready_i    (tx_ready)
    );

    // ========================================
    // UART Transmitter
    // ========================================

    uart_tx tx_inst (
        .clk_i           (clk_i),
        .rstn_i          (rstn_i),

        .tx_o            (tx_o),
        .busy_o          (tx_busy_o),

        .cfg_en_i        (1'b1),
        .cfg_div_i       (BAUD_DIV),
        .cfg_parity_en_i (1'b0),
        .cfg_bits_i      (2'b11),
        .cfg_stop_bits_i (1'b0),

        .tx_data_i       (tx_data),
        .tx_valid_i      (tx_valid),
        .tx_ready_o      (tx_ready)
    );

endmodule