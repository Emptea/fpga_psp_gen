module psp_sync (
    input wire clk_i,
    input wire rstn_i,
    input wire [7:0] pulse_ticks_i,
    input wire [11:0] length_i,
    input wire [1:0] custom_i,
    output reg [7:0] frame_pulse_reload_o,
    output reg [11:0] frame_length_o,
    output reg [1:0] frame_custom_o,
    output reg start_o,
    output reg sync_o
);
    reg [19:0] frame_ticks_left;
    reg [3:0] sync_ticks_left;
    reg [19:0] period_reload;
    reg [19:0] scaled_ticks;
    reg [8:0] reload_adjustment;
    reg [7:0] period_width;
    reg [11:0] period_length;
    reg [7:0] reload_width;
    reg [11:0] reload_length;
    reg [11:0] prepared_length;
    reg [19:0] prepared_bit_ticks;
    reg [4:0] length_select;
    reg [1:0] prepared_custom, period_custom, reload_custom;
    wire [19:0] bit_ticks = pulse_ticks_i == 0 ? 20'd1 : {12'd0, pulse_ticks_i};

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i) begin
            frame_ticks_left <= 20'd2;
            sync_ticks_left <= 0;
            period_reload <= 20'd507;
            scaled_ticks <= 20'd512;
            reload_adjustment <= 9'd5;
            period_width <= 8'd3;
            period_length <= 12'd127;
            reload_width <= 8'd3;
            reload_length <= 12'd127;
            prepared_length <= 12'd127;
            prepared_bit_ticks <= 20'd4;
            length_select <= 5'b0;
            prepared_custom <= 0;
            period_custom <= 0;
            reload_custom <= 0;
            frame_custom_o <= 0;
            frame_pulse_reload_o <= 8'd3;
            frame_length_o <= 12'd127;
            start_o <= 1'b0;
            sync_o <= 1'b0;
        end else begin
            // Period = width * (2**order - 1), independent of either delay.
            prepared_length <= length_i;
            prepared_bit_ticks <= bit_ticks;
            length_select <= {length_i == 12'd4095, length_i == 12'd2047,
                              length_i == 12'd1023, length_i == 12'd511,
                              length_i == 12'd255};
            prepared_custom <= custom_i;
            scaled_ticks <=
                ((prepared_bit_ticks << 7)  & {20{~|length_select}}) |
                ((prepared_bit_ticks << 8)  & {20{length_select[0]}}) |
                ((prepared_bit_ticks << 9)  & {20{length_select[1]}}) |
                ((prepared_bit_ticks << 10) & {20{length_select[2]}}) |
                ((prepared_bit_ticks << 11) & {20{length_select[3]}}) |
                ((prepared_bit_ticks << 12) & {20{length_select[4]}});
            reload_adjustment <= prepared_bit_ticks[8:0] + 1'b1;
            period_custom <= prepared_custom;
            period_width <= prepared_bit_ticks[7:0] - 1'b1;
            period_length <= prepared_length;
            period_reload <= scaled_ticks - {11'd0, reload_adjustment};
            reload_width <= period_width;
            reload_length <= period_length;
            reload_custom <= period_custom;
            start_o <= (frame_ticks_left == 20'd1);
            if (start_o) begin
                frame_ticks_left <= period_reload;
                frame_pulse_reload_o <= reload_width;
                frame_length_o <= reload_length;
                frame_custom_o <= reload_custom;
                sync_ticks_left <= 4'd10;
            end else begin
                frame_ticks_left <= frame_ticks_left - 1'b1;
                if (sync_ticks_left != 0)
                    sync_ticks_left <= sync_ticks_left - 1'b1;
            end
            // Match the registered start and data output in psp_generator.
            sync_o <= (sync_ticks_left != 0);
        end
    end
endmodule
