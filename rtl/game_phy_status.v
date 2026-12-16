`timescale 1ns / 1ps
`default_nettype none
module game_phy_status (
    input wire eth_clk, phy_reset_n,
    output wire mdc,
    inout wire mdio,
    output reg slow_link
);
    // Clause 22 read of LAN8720A register 31 at PHY address 1.
    localparam [13:0] READ_HEADER = 14'b01_10_00001_11111;
    reg [4:0] divider;
    reg [5:0] bit_index;
    reg turnaround_ok;
    reg [15:0] status;
    wire drive = phy_reset_n && bit_index < 46;
    wire mdio_value = (bit_index < 32) ? 1'b1 : READ_HEADER[6'd45 - bit_index];
    assign mdc = divider[4];
    assign mdio = drive ? mdio_value : 1'bz;

    always @(posedge eth_clk) begin
        if (!phy_reset_n) begin
            divider <= 0;
            bit_index <= 0;
            turnaround_ok <= 0;
            status <= 0;
            slow_link <= 0;
        end else begin
            divider <= divider + 1'b1;
            if (divider == 15) begin
                if (bit_index == 47)
                    turnaround_ok <= !mdio;
                if (bit_index >= 48)
                    status <= {status[14:0], mdio};
            end
            if (divider == 31) begin
                bit_index <= bit_index + 1'b1;
                if (bit_index == 63 && turnaround_ok) begin
                    if (status[3:2] == 2'b01)
                        slow_link <= 1;
                    if (status[3:2] == 2'b10)
                        slow_link <= 0;
                end
            end
        end
    end
endmodule
`default_nettype wire
