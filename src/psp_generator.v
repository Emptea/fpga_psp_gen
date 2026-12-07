module psp_generator #(
    parameter integer TIMING_WIDTH = 8
) (
    input wire clk_i,
    input wire rstn_i,
    input wire enable_i,
    input wire start_i,
    input wire [TIMING_WIDTH-1:0] pulse_ticks_i,
    input wire [TIMING_WIDTH-1:0] delay_ticks_i,
    output reg data_o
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

    reg sending;
    reg [6:0] bit_index;
    reg [TIMING_WIDTH-1:0] ticks_left, bit_reload;

    // A zero pulse width means one clock.
    wire [TIMING_WIDTH-1:0] next_reload =
        (pulse_ticks_i == 0) ? {TIMING_WIDTH{1'b0}} : pulse_ticks_i - 1'b1;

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
                         (start_i && delay_ticks_i == SLOT_DELAY));
            end
        end
    endgenerate

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i)
            delayed_start <= 1'b0;
        else
            delayed_start <= enable_i &&
                (pending_starts[0] || (start_i && delay_ticks_i == 0));
    end

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i) begin
            sending <= 1'b0;
            bit_index <= 0;
            ticks_left <= 0;
            bit_reload <= 0;
            data_o <= 1'b0;
        end else if (!enable_i) begin
            sending <= 1'b0;
            data_o <= 1'b0;
        end else begin
            if (delayed_start) begin
                sending <= 1'b1;
                bit_index <= 7'd125;
                bit_reload <= next_reload;
                data_o <= PRBS[126];
                ticks_left <= next_reload;
            end else if (sending) begin
                if (ticks_left != 0)
                    ticks_left <= ticks_left - 1'b1;
                else if (bit_index == 7'd127) begin
                    sending <= 1'b0;
                    data_o <= 1'b0;
                end else begin
                    bit_index <= bit_index - 1'b1;
                    data_o <= PRBS[bit_index];
                    ticks_left <= bit_reload;
                end
            end
        end
    end
endmodule
