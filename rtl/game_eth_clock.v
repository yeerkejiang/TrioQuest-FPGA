`timescale 1ns / 1ps
`default_nettype none
module game_eth_clock (
    input wire clk100, pixel_reset,
    output wire eth_clk, eth_reset, phy_refclk,
    output reg phy_reset_n = 1'b0
);
    wire feedback, feedback_buf, eth_clk_raw, locked;
    reg [15:0] startup_count = 0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] tx_reset = 2'b11;
    wire reset_request = pixel_reset || !phy_reset_n;

    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0), .CLKFBOUT_MULT_F(10.0),
        .CLKOUT0_DIVIDE_F(20.0)
    ) ethernet_mmcm (
        .CLKIN1(clk100), .CLKFBIN(feedback_buf), .CLKFBOUT(feedback),
        .CLKOUT0(eth_clk_raw), .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0)
    );
    BUFG feedback_buffer (.I(feedback), .O(feedback_buf));
    BUFG ethernet_buffer (.I(eth_clk_raw), .O(eth_clk));
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) forward_clock (
        .C(eth_clk), .CE(1'b1), .D1(1'b1), .D2(1'b0),
        .R(1'b0), .S(1'b0), .Q(phy_refclk)
    );

    // Give the PHY over 1 ms of stable reference clock before reset release.
    always @(posedge eth_clk) begin
        if (!locked) begin
            startup_count <= 0;
            phy_reset_n <= 0;
        end else if (!phy_reset_n) begin
            startup_count <= startup_count + 1'b1;
            phy_reset_n <= &startup_count;
        end
    end

    always @(negedge eth_clk or posedge reset_request) begin
        if (reset_request)
            tx_reset <= 2'b11;
        else
            tx_reset <= {tx_reset[0], 1'b0};
    end
    assign eth_reset = tx_reset[1];
endmodule
`default_nettype wire
