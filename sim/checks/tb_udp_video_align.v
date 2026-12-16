`timescale 1ns/1ps
`default_nettype none
module tb_udp_video_align;
    reg clk = 0, rst = 1, scan_active = 0, scan_frame = 0;
    reg [9:0] scan_x = 0, scan_y = 0;
    reg [11:0] scan_rgb = 0;
    wire [11:0] vga;
    wire mdio;
    integer x, pair, address;
    reg [11:0] a, b;

    always #5 clk = ~clk;
    game_top dut (
        .CLK100MHZ(clk), .CPU_RESETN(!rst), .PS2_CLK(1'b1), .PS2_DATA(1'b1),
        .JA(3'b111), .SW(5'b0), .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(), .AN(),
        .AUD_PWM(), .AUD_SD(), .VGA_R(vga[11:8]), .VGA_G(vga[7:4]), .VGA_B(vga[3:0]),
        .VGA_HS(), .VGA_VS(), .LED(), .UART_TXD_IN(1'b1), .ETH_REFCLK(), .ETH_RSTN(),
        .ETH_TXEN(), .ETH_TXD(), .ETH_MDC(), .ETH_MDIO(mdio)
    );

    function [11:0] color;
        input integer col;
        reg [3:0] r, g, b;
        begin
            r = col[5:2] ^ 4'h5;
            g = col[3:0] + 4'h3;
            b = col[7:4] ^ 4'h9;
            color = {r,g,b};
        end
    endfunction

    initial begin
        force dut.pixel_x = scan_x;
        force dut.pixel_y = scan_y;
        force dut.active_video = scan_active;
        force dut.frame_tick = scan_frame;
        force dut.rgb = scan_rgb;
        force dut.slow_link = 1'b0;

        repeat (4) @(negedge clk);
        rst = 0;
        scan_frame = 1;
        scan_y = 480;
        @(negedge clk);
        scan_frame = 0;
        scan_y = 0;
        scan_active = 1;
        for (x = 0; x < 640; x = x + 1) begin
            scan_x = x;
            scan_rgb = color(x);
            @(negedge clk);
            if (dut.preview_x !== scan_x || dut.preview_y !== scan_y ||
                dut.preview_active !== 1'b1 || dut.preview_frame_tick !== 1'b0 ||
                dut.preview_rgb !== scan_rgb || vga !== scan_rgb) begin
                $display("FAIL: tb_udp_video_align position and VGA RGB mismatch at x=%0d", x);
                $finish;
            end
        end

        scan_active = 0;
        scan_x = 640;
        scan_rgb = 12'hbad;
        repeat (3) @(negedge clk);
        if (dut.ethernet_preview.frame_id !== 16'd1 ||
            dut.ethernet_preview.row_frame !== 16'd1 ||
            dut.ethernet_preview.row_number !== 8'd0 ||
            dut.ethernet_preview.request !== 1'b1) begin
            $display("FAIL: tb_udp_video_align frame/row metadata mismatch");
            $finish;
        end
        for (pair = 0; pair < 160; pair = pair + 1) begin
            a = color(pair * 4);
            b = color(pair * 4 + 2);
            address = pair * 3;
            if ({dut.ethernet_preview.row_pixels[address],
                 dut.ethernet_preview.row_pixels[address + 1],
                 dut.ethernet_preview.row_pixels[address + 2]} !== {a,b}) begin
                $display("FAIL: tb_udp_video_align RGB444 row mismatch at pair %0d", pair);
                $finish;
            end
        end
        $display("PASS: tb_udp_video_align 640 VGA pixels, 320 exact RGB444 samples and aligned frame metadata");
        $finish;
    end
endmodule
// Clock stubs keep this check focused on the video-stream interface.
module pixel_clock_reset (
    input wire clk100, reset_n,
    output wire pixel_clk, reset
);
    assign pixel_clk = clk100;
    assign reset = !reset_n;
endmodule

module game_eth_clock (
    input wire clk100, pixel_reset,
    output wire eth_clk, eth_reset, phy_refclk, phy_reset_n
);
    assign eth_clk = clk100;
    assign eth_reset = pixel_reset;
    assign phy_refclk = clk100;
    assign phy_reset_n = !pixel_reset;
endmodule
`default_nettype wire
