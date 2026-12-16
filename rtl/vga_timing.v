// 负责人 C  沿用 Week 01 的 VGA 行场扫描与帧使能。
`timescale 1ns / 1ps
`default_nettype none

module vga_timing (
    input  wire       pixel_clk,
    input  wire       reset,
    output reg  [9:0] pixel_x,
    output reg  [9:0] pixel_y,
    output wire       active_video,
    output wire       hsync,
    output wire       vsync,
    output wire       frame_tick
);
    localparam [9:0] H_VISIBLE    = 10'd640;
    localparam [9:0] H_SYNC_START = 10'd656;
    localparam [9:0] H_SYNC_END   = 10'd752;
    localparam [9:0] H_TOTAL      = 10'd800;
    localparam [9:0] V_VISIBLE    = 10'd480;
    localparam [9:0] V_SYNC_START = 10'd490;
    localparam [9:0] V_SYNC_END   = 10'd492;
    localparam [9:0] V_TOTAL      = 10'd525;

    always @(posedge pixel_clk) begin
        if (reset) begin
            pixel_x <= 10'd0;
            pixel_y <= 10'd0;
        end else if (pixel_x == H_TOTAL - 10'd1) begin
            pixel_x <= 10'd0;
            if (pixel_y == V_TOTAL - 10'd1)
                pixel_y <= 10'd0;
            else
                pixel_y <= pixel_y + 10'd1;
        end else begin
            pixel_x <= pixel_x + 10'd1;
        end
    end

    assign active_video = (pixel_x < H_VISIBLE) && (pixel_y < V_VISIBLE);
    assign hsync = !((pixel_x >= H_SYNC_START) && (pixel_x < H_SYNC_END));
    assign vsync = !((pixel_y >= V_SYNC_START) && (pixel_y < V_SYNC_END));

    // 第一行场消隐开始时产生一拍使能，供游戏状态更新。
    assign frame_tick = (pixel_x == 10'd0) && (pixel_y == V_VISIBLE);
endmodule

`default_nettype wire
