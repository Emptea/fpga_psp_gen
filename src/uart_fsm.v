module uart_fsm (
    input  wire       clk_i,
    input  wire       rstn_i,
    input  wire [7:0] rx_data_i,
    input  wire       rx_valid_i,
    output wire       rx_ready_o,
    output reg  [1:0] generator_enable_o,
    output reg  [7:0] pulse_ticks_o,
    output reg [15:0] delay_ticks_o,
    output reg [15:0] sync_delay_ticks_o, sync_width_ticks_o,
    output reg [11:0] length_o,
    input wire [3:0] active_banks_i,
    output reg [3:0] published_banks_o,
    output reg [1:0] custom_enable_o,
    output reg [15:0] custom_first_bytes_o,
    output wire upload_write_o,
    output wire upload_generator_o,
    output wire [10:0] upload_address_o,
    output wire [7:0] upload_data_o,
    output reg        timing_update_o,
    output wire [7:0] tx_data_o,
    output wire       tx_valid_o,
    input  wire       tx_ready_i
);
    localparam [2:0] HEADER = 3'd0, COMMAND = 3'd1, GENERATOR = 3'd2,
                     ARGUMENT = 3'd3, CRC_HIGH = 3'd4, CRC_LOW = 3'd5,
                     LENGTH_LOW = 3'd6, UPLOAD = 3'd7;
    localparam [7:0] SYNC_BYTE = 8'hAA, SET_ENABLE = 8'h01;
    localparam [7:0] SET_PULSE = 8'h02, SET_DELAY = 8'h03;
    localparam [7:0] SET_LENGTH = 8'h04, SET_CUSTOM = 8'h05, RESPONSE_HEADER = 8'hBB;
    localparam [7:0] GET_VERSION = 8'h00, SET_SYNC_DELAY = 8'h06;
    localparam [7:0] SET_SYNC_WIDTH = 8'h07;
    localparam [7:0] VERSION_MAJOR = 8'd1;
    localparam [7:0] VERSION_MINOR = 8'd3;
    localparam [7:0] STATUS_OK = 8'h00, STATUS_BAD_LENGTH = 8'h01;
    localparam [7:0] STATUS_UNKNOWN_COMMAND = 8'h02, STATUS_BAD_GENERATOR = 8'h03;

    reg [2:0] state;
    // Inter-byte timeout: 20 ms at the 27 MHz UART clock.
    localparam [19:0] RX_TIMEOUT_LAST = 20'd539999;
    reg [19:0] rx_idle_ticks;
    reg [7:0] command_byte, argument_byte, crc_high_byte;
    reg [7:0] generator_byte;
    reg [7:0] length_low_byte;
    reg [15:0] crc;
    reg [47:0] response;
    reg [2:0] response_bytes_left;
    reg [8:0] upload_index;
    reg [1:0] upload_bank;
    reg [7:0] upload_first_byte;
    wire [1:0] active_bank = active_banks_i[rx_data_i[0] * 2 +: 2];
    wire [1:0] published_bank = published_banks_o[rx_data_i[0] * 2 +: 2];

    assign upload_write_o = rx_ready_o && rx_valid_i && state == UPLOAD &&
                            generator_byte <= 8'h01;
    assign upload_generator_o = generator_byte[0];
    assign upload_address_o = {upload_bank, upload_index};
    assign upload_data_o = rx_data_i;

    // CRC-16/CCITT-FALSE: poly 0x1021, init 0xFFFF, MSB first, xorout 0.
    // Request CRC covers header, command, generator and argument.
    function [15:0] crc_next;
        input [15:0] current;
        input [7:0] data;
        reg [15:0] remainder;
        integer bit_index;
        begin
            remainder = current ^ {data, 8'h00};
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                remainder = (remainder << 1) ^
                            (remainder[15] ? 16'h1021 : 16'h0000);
            crc_next = remainder;
        end
    endfunction

    wire [15:0] requested_length = {argument_byte, length_low_byte};
    wire length_valid = requested_length == 16'd127 || requested_length == 16'd255 ||
                        requested_length == 16'd511 || requested_length == 16'd1023 ||
                        requested_length == 16'd2047 || requested_length == 16'd4095;
    wire command_known = (command_byte == SET_ENABLE) || (command_byte == SET_PULSE) ||
                         (command_byte == SET_DELAY) || (command_byte == SET_LENGTH) ||
                         (command_byte == SET_CUSTOM) || (command_byte == SET_SYNC_DELAY) ||
                         (command_byte == SET_SYNC_WIDTH) || (command_byte == GET_VERSION);
    wire [7:0] response_status =
        !command_known ? STATUS_UNKNOWN_COMMAND :
        (generator_byte > 8'h01) ? STATUS_BAD_GENERATOR :
        (command_byte == SET_LENGTH && !length_valid) ? STATUS_BAD_LENGTH : STATUS_OK;
    reg [15:0] response_command_crc;
    reg [15:0] response_crc;

    assign rx_ready_o = rstn_i && !tx_valid_o;
    wire [15:0] version_crc = crc_next(crc_next(
        crc_next(crc_next(16'hFFFF, RESPONSE_HEADER), GET_VERSION), VERSION_MAJOR), VERSION_MINOR);
    assign tx_data_o = response[47:40];
    assign tx_valid_o = (response_bytes_left != 0);

    wire silent_argument_error = command_byte == SET_ENABLE &&
                                 generator_byte <= 8'h01 && argument_byte > 8'h01;
    wire [3:0] timing_offset = {generator_byte[0], 3'b000};

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i) begin
            rx_idle_ticks <= 20'd0;
            sync_delay_ticks_o <= 16'd0;
            sync_width_ticks_o <= 16'h0101;
            state <= HEADER;
            command_byte <= 8'h00;
            generator_byte <= 8'h00;
            argument_byte <= 8'h00;
            length_low_byte <= 8'h00;
            crc_high_byte <= 8'h00;
            crc <= 16'hFFFF;
            generator_enable_o <= 2'b11;
            pulse_ticks_o <= 8'd4;
            delay_ticks_o <= 16'd0;
            length_o <= 12'd127;
            published_banks_o <= 4'd0;
            custom_enable_o <= 2'b00;
            custom_first_bytes_o <= 0;
            upload_first_byte <= 0;
            upload_index <= 0;
            upload_bank <= 0;
            timing_update_o <= 1'b0;
            response <= 48'h0;
            response_bytes_left <= 3'd0;
        end else if (tx_valid_o) begin
            if (tx_ready_i) begin
                response <= {response[39:0], 8'h00};
                response_bytes_left <= response_bytes_left - 3'd1;
            end
        end else if (rx_valid_i && rx_ready_o) begin
            rx_idle_ticks <= 20'd0;
            case (state)
                HEADER: if (rx_data_i == SYNC_BYTE) begin
                    crc <= crc_next(16'hFFFF, rx_data_i);
                    state <= COMMAND;
                end
                COMMAND: begin
                    command_byte <= rx_data_i;
                    response_command_crc <= crc_next(crc_next(16'hFFFF, RESPONSE_HEADER), rx_data_i);
                    crc <= crc_next(crc, rx_data_i);
                    state <= GENERATOR;
                end
                GENERATOR: begin
                    generator_byte <= rx_data_i;
                    crc <= crc_next(crc, rx_data_i);
                    if (command_byte == GET_VERSION) begin
                        state <= CRC_HIGH;
                    end else if (command_byte == SET_CUSTOM) begin
                        // Keep both the bank being played and the published bank intact.
                        if (active_bank != 0 && published_bank != 0)
                            upload_bank <= 2'd0;
                        else if (active_bank != 1 && published_bank != 1)
                            upload_bank <= 2'd1;
                        else
                            upload_bank <= 2'd2;
                        upload_index <= 0;
                        state <= UPLOAD;
                    end else begin
                        state <= ARGUMENT;
                    end
                end
                UPLOAD: begin
                    crc <= crc_next(crc, rx_data_i);
                    if (upload_index == 0)
                        upload_first_byte <= rx_data_i;
                    if (&upload_index)
                        state <= CRC_HIGH;
                    else
                        upload_index <= upload_index + 1'b1;
                end
                ARGUMENT: begin
                    argument_byte <= rx_data_i;
                    crc <= crc_next(crc, rx_data_i);
                    state <= (command_byte == SET_LENGTH) ? LENGTH_LOW : CRC_HIGH;
                end
                LENGTH_LOW: begin
                    length_low_byte <= rx_data_i;
                    crc <= crc_next(crc, rx_data_i);
                    state <= CRC_HIGH;
                end
                CRC_HIGH: begin
                    crc_high_byte <= rx_data_i;
                    response_crc <= crc_next(response_command_crc, response_status);
                    state <= CRC_LOW;
                end
                CRC_LOW: begin
                    if ({crc_high_byte, rx_data_i} == crc && !silent_argument_error) begin
                        if (response_status == STATUS_OK) begin
                            case (command_byte)
                                SET_ENABLE: generator_enable_o[generator_byte[0]] <= argument_byte[0];
                                SET_PULSE: begin
                                    pulse_ticks_o <= argument_byte;
                                    timing_update_o <= ~timing_update_o;
                                end
                                SET_DELAY: begin
                                    delay_ticks_o[timing_offset +: 8] <= argument_byte;
                                    timing_update_o <= ~timing_update_o;
                                end
                                SET_SYNC_DELAY: begin
                                     sync_delay_ticks_o[timing_offset +: 8] <= argument_byte;
                                     timing_update_o <= ~timing_update_o;
                                 end
                                 SET_SYNC_WIDTH: begin
                                     sync_width_ticks_o[timing_offset +: 8] <= argument_byte;
                                    timing_update_o <= ~timing_update_o;
                                end
                                SET_LENGTH: begin
                                    length_o <= requested_length[11:0];
                                    timing_update_o <= ~timing_update_o;
                                end
                                SET_CUSTOM: begin
                                    published_banks_o[generator_byte[0] * 2 +: 2] <= upload_bank;
                                    custom_enable_o[generator_byte[0]] <= 1'b1;
                                    custom_first_bytes_o[timing_offset +: 8] <= upload_first_byte;
                                    timing_update_o <= ~timing_update_o;
                                end
                            endcase
                        end
                         if (command_byte == GET_VERSION && response_status == STATUS_OK) begin
                             response <= {RESPONSE_HEADER, GET_VERSION, VERSION_MAJOR, VERSION_MINOR, version_crc};
                             response_bytes_left <= 3'd6;
                         end else begin
                             response <= {RESPONSE_HEADER, command_byte, response_status, response_crc, 8'h00};
                             response_bytes_left <= 3'd5;
                         end
                    end
                    state <= HEADER;
                end
                default: state <= HEADER;
            endcase
        end else if (state != HEADER) begin
            if (rx_idle_ticks == RX_TIMEOUT_LAST) begin
                state <= HEADER;
                rx_idle_ticks <= 20'd0;
            end else begin
                rx_idle_ticks <= rx_idle_ticks + 1'b1;
            end
        end
    end
endmodule
