module psp_custom_store (
    input wire write_clk_i,
    input wire write_i,
    input wire [10:0] write_address_i,
    input wire [7:0] write_data_i,
    input wire read_clk_i,
    input wire [10:0] read_address_i,
    output reg [7:0] read_data_o
);
    reg [7:0] contents [0:2047];

    always @(posedge write_clk_i) begin
        if (write_i)
            contents[write_address_i] <= write_data_i;
    end

    always @(posedge read_clk_i)
        read_data_o <= contents[read_address_i];

endmodule
