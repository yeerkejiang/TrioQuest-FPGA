// 负责人 A：将板载 100 MHz 转为 25.2 MHz，并同步释放像素域复位。
`timescale 1ns / 1ps
`default_nettype none

module pixel_clock_reset (
    input  wire clk100,
    input  wire reset_n,
    output wire pixel_clk,
    output wire reset
);
    wire clock_feedback;
    wire clock_feedback_buf;
    wire pixel_clock_unbuffered;
    wire clock_locked;
    wire reset_request;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *)
    reg [1:0] reset_stages = 2'b11;

    // 沿用 Week 01 的 MMCM，VCO 为 787.5 MHz。
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0),
        .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(7.875),
        .CLKOUT0_DIVIDE_F(31.25)
    ) pixel_clock_mmcm (
        .CLKIN1(clk100),
        .CLKFBIN(clock_feedback_buf),
        .CLKFBOUT(clock_feedback),
        .CLKOUT0(pixel_clock_unbuffered),
        .LOCKED(clock_locked),
        .PWRDWN(1'b0),
        .RST(!reset_n)
    );

    BUFG feedback_buffer (.I(clock_feedback), .O(clock_feedback_buf));
    BUFG pixel_buffer (.I(pixel_clock_unbuffered), .O(pixel_clk));

    // 失锁或按键立即置位，锁定且松键后等两个像素时钟再释放。
    assign reset_request = !reset_n || !clock_locked;
    always @(posedge pixel_clk or posedge reset_request) begin
        if (reset_request)
            reset_stages <= 2'b11;
        else
            reset_stages <= {reset_stages[0], 1'b0};
    end

    assign reset = reset_stages[1];
endmodule

`default_nettype wire
