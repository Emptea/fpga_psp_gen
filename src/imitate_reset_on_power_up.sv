module imitate_reset_on_power_up
(
    input  clk,
    output rstn
);

    // Note that flop initialization works only in FPGA and not ASIC

    logic [25:0] rstn_cnt = '1;
    assign rstn = ~|rstn_cnt;

    always_ff @ (posedge clk)
        if (!rstn)
            rstn_cnt <= rstn_cnt - 1'b1;

endmodule
