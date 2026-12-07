module psp_sync (
    input wire clk_i,
    input wire rstn_i,
    input wire [7:0] pulse_ticks_i,
    output reg [7:0] frame_pulse_ticks_o,
    output reg start_o,
    output reg sync_o
);
    reg [14:0] frame_ticks_left;
    reg [3:0] sync_ticks_left;
    reg [14:0] period_reload;
    wire [14:0] bit_ticks = pulse_ticks_i == 0 ? 15'd1 : {7'd0, pulse_ticks_i};
    // The SYNC period is exactly 127 bit intervals.
    wire [14:0] period_ticks = (bit_ticks << 7) - bit_ticks;

    always @(posedge clk_i or negedge rstn_i) begin
        if (!rstn_i) begin
            frame_ticks_left <= 15'd1;
            sync_ticks_left <= 0;
            period_reload <= 15'd507;
            frame_pulse_ticks_o <= 8'd4;
            start_o <= 1'b0;
            sync_o <= 1'b0;
        end else begin
            // Pipeline the period calculation alongside its matching width.
            period_reload <= period_ticks - 1'b1;
            frame_pulse_ticks_o <= pulse_ticks_i;
            start_o <= (frame_ticks_left == 15'd1);
            if (start_o) begin
                frame_ticks_left <= period_reload;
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
