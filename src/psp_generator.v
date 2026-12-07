module psp_generator #(
    parameter integer TIMING_WIDTH = 8
) (
    input wire clk_i,
    input wire rstn_i,
    input wire enable_i,
    input wire start_i,
    input wire [TIMING_WIDTH-1:0] pulse_reload_i,
    input wire [TIMING_WIDTH-1:0] delay_ticks_i,
    input wire [11:0] length_i,
    input wire custom_i,
    input wire [1:0] published_bank_i,
    input wire [7:0] first_byte_i,
    input wire [7:0] custom_read_data_i,
    output wire [10:0] custom_read_address_o,
    output reg [1:0] active_bank_o,
    output wire data_o
);
    localparam [126:0] PRBS = {
        16'b1101100100000111, 16'b1000101101011000,
        16'b0100010011101111, 16'b0100011001101001,
        16'b1000111001010101, 16'b1101010010010111,
        16'b1111001111101101, 15'b110000001010000
    };
    // One slot per possible nonzero delay. A new SYNC does not cancel
    // an already scheduled start or interrupt a frame before its start is due.
    localparam integer MAX_DELAY = (1 << TIMING_WIDTH) - 1;
    reg [MAX_DELAY-1:0] pending_starts;
    wire [MAX_DELAY:0] shifted_starts = {1'b0, pending_starts};
    reg delayed_start;
    localparam integer LOW_WIDTH = TIMING_WIDTH / 2;
    localparam integer HIGH_WIDTH = TIMING_WIDTH - LOW_WIDTH;
    reg [(1 << LOW_WIDTH)-1:0] delay_low;
    reg [(1 << HIGH_WIDTH)-1:0] delay_high;

    always @(posedge clk_i) begin
        delay_low <= {{((1 << LOW_WIDTH)-1){1'b0}}, 1'b1} << delay_ticks_i[LOW_WIDTH-1:0];
        delay_high <= {{((1 << HIGH_WIDTH)-1){1'b0}}, 1'b1} << delay_ticks_i[TIMING_WIDTH-1:LOW_WIDTH];
    end

    reg sending;
    reg [125:0] legacy_bits;
    reg [6:0] legacy_remaining;
    reg legacy_done;
    reg [11:0] lfsr, active_length;
    reg [4:0] lfsr_order;
    reg lfsr_done;
    reg active_custom, custom_done;
    reg [11:0] custom_index;
    reg [7:0] custom_byte;
    reg [8:0] next_byte_address;
    reg builtin_data, custom_data;
    reg builtin_legacy;
    reg bit_due;
    assign data_o = sending && (active_custom ? custom_data : builtin_data);
    assign custom_read_address_o = {active_bank_o, next_byte_address};
    wire use_legacy = builtin_legacy;
    wire sequence_done = active_custom ? custom_done :
                          use_legacy ? legacy_done : lfsr_done;
    reg [TIMING_WIDTH-1:0] ticks_left, bit_reload;

    // Bits above the selected order stay zero; inject feedback at its top bit.
    wire [4:0] lfsr_feedback = {
        lfsr_order[4] & (lfsr[0] ^ lfsr[1] ^ lfsr[4] ^ lfsr[6]),
        lfsr_order[3] & (lfsr[0] ^ lfsr[2]),
        lfsr_order[2] & (lfsr[0] ^ lfsr[3]),
        lfsr_order[1] & (lfsr[0] ^ lfsr[4]),
        lfsr_order[0] & (lfsr[0] ^ lfsr[2] ^ lfsr[3] ^ lfsr[4])
    };
    wire [11:0] lfsr_next = {1'b0, lfsr[11:1]} | {lfsr_feedback, 7'b0};

    genvar slot;
    generate
        for (slot = 0; slot < MAX_DELAY; slot = slot + 1) begin : delay_slot
            localparam [TIMING_WIDTH-1:0] SLOT_DELAY = slot + 1;
            always @(posedge clk_i or negedge rstn_i) begin
                if (!rstn_i)
                    pending_starts[slot] <= 1'b0;
                else
                    pending_starts[slot] <= enable_i &&
                        (shifted_starts[slot + 1] ||
                         (start_i && delay_low[SLOT_DELAY[LOW_WIDTH-1:0]] &&
                          delay_high[SLOT_DELAY[TIMING_WIDTH-1:LOW_WIDTH]]));
            end
        end
    endgenerate

    always @(posedge clk_i) begin
        delayed_start <= enable_i &&
            (pending_starts[0] || (start_i && delay_low[0] && delay_high[0]));
    end

    // These registers are loaded before sending; only the control needs reset.
    always @(posedge clk_i) begin
        if (delayed_start) begin
            active_length <= length_i;
            builtin_legacy <= length_i == 12'd127;
            // Supported lengths are 2^k-1, so the uppermost set bit
            // identifies the order without a full-width comparison.
            lfsr_order <= {length_i[11], length_i[10] & ~length_i[11],
                           length_i[9] & ~length_i[10], length_i[8] & ~length_i[9],
                           length_i[7] & ~length_i[8]};
            bit_reload <= pulse_reload_i;
            // First bit is seed[0] (always 1); retain the next state.
            lfsr <= {1'b0, length_i[11:1]};
            lfsr_done <= 1'b0;
        end else if (sending && bit_due) begin
            lfsr <= lfsr_next;
            // This state shifts back to the all-ones seed on this edge.
            lfsr_done <= (lfsr == {active_length[11:1], 1'b0});
        end
    end

    always @(posedge clk_i) begin
        if (delayed_start) begin
            legacy_bits <= PRBS[125:0];
            legacy_remaining <= 7'd126;
            legacy_done <= 1'b0;
        end else if (sending && bit_due) begin
            legacy_bits <= {legacy_bits[124:0], 1'b0};
            legacy_remaining <= legacy_remaining - 1'b1;
            legacy_done <= (legacy_remaining == 7'd1);
        end
    end

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i) begin
            sending <= 1'b0;
            ticks_left <= 0;
            builtin_data <= 1'b0;
            bit_due <= 1'b1;
            active_bank_o <= 0;
            active_custom <= 1'b0;
            custom_done <= 1'b0;
            custom_index <= 0;
            next_byte_address <= 0;
        end else if (!enable_i) begin
            sending <= 1'b0;
            builtin_data <= 1'b0;
        end else begin
            if (delayed_start) begin
                sending <= 1'b1;
                active_bank_o <= published_bank_i;
                active_custom <= custom_i;
                custom_done <= 1'b0;
                custom_index <= 12'd1;
                next_byte_address <= 9'd1;
                builtin_data <= PRBS[126];
                ticks_left <= pulse_reload_i;
                bit_due <= (pulse_reload_i == 0);
            end else if (sending) begin
                if (!bit_due) begin
                    ticks_left <= ticks_left - 1'b1;
                    bit_due <= (ticks_left == 1);
                end else if (sequence_done) begin
                    sending <= 1'b0;
                    builtin_data <= 1'b0;
                end else begin
                    if (active_custom) begin
                        custom_index <= custom_index + 1'b1;
                        custom_done <= custom_index == {active_length[11:1], 1'b0};
                        if (&custom_index[2:0]) begin
                            next_byte_address <= next_byte_address + 1'b1;
                        end
                    end else begin
                        builtin_data <= use_legacy ? legacy_bits[125] : lfsr[0];
                    end
                    ticks_left <= bit_reload;
                    bit_due <= (bit_reload == 0);
                end
            end
        end
    end

    // The byte shifter runs on bit boundaries; sending gates the output
    // after the last bit, so the datapath does not need the end-of-frame mux.
    always @(posedge clk_i) begin
        if (delayed_start) begin
            custom_data <= first_byte_i[0];
            custom_byte <= {1'b0, first_byte_i[7:1]};
        end else if (sending && bit_due) begin
            custom_data <= custom_byte[0];
            custom_byte <= (&custom_index[2:0]) ? custom_read_data_i :
                           {1'b0, custom_byte[7:1]};
        end
    end
endmodule
