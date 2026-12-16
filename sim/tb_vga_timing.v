// 负责人 C  复核整帧 VGA 计数、消隐、同步和帧使能。
`timescale 1ns / 1ps
`default_nettype none

module tb_vga_timing;
    reg clk = 0;
    reg reset = 1;
    wire [9:0] x, y;
    wire active_video, hsync, vsync, frame_tick;
    integer p, expected_x, expected_y;
    integer active_count, hs_low, vs_low, ticks;

    vga_timing dut (
        .pixel_clk(clk), .reset(reset), .pixel_x(x), .pixel_y(y),
        .active_video(active_video), .hsync(hsync), .vsync(vsync), .frame_tick(frame_tick)
    );
    always #19.841 clk = ~clk;

    initial begin
        repeat (2) @(negedge clk);
        reset = 0;
        active_count = 0;
        hs_low = 0;
        vs_low = 0;
        ticks = 0;
        for (p = 0; p < 420000; p = p + 1) begin
            expected_x = p % 800;
            expected_y = p / 800;
            if (x !== expected_x || y !== expected_y
                || active_video !== ((expected_x < 640) && (expected_y < 480))
                || hsync !== ((expected_x < 656) || (expected_x >= 752))
                || vsync !== ((expected_y < 490) || (expected_y >= 492))
                || frame_tick !== ((expected_x == 0) && (expected_y == 480))) begin
                $display("FAIL: tb_vga_timing at (%0d,%0d) actual=(%0d,%0d)", expected_x, expected_y, x, y);
                $finish;
            end
            if (active_video) active_count = active_count + 1;
            if (!hsync) hs_low = hs_low + 1;
            if (!vsync) vs_low = vs_low + 1;
            if (frame_tick) ticks = ticks + 1;
            @(negedge clk);
        end
        if (x !== 0 || y !== 0 || active_count != 307200 || hs_low != 50400 || vs_low != 1600 || ticks != 1) begin
            $display("FAIL: tb_vga_timing frame totals or wrap");
            $finish;
        end
        $display("S2-06 pixels=%0d active=%0d hs_low=%0d vs_low=%0d frame_ticks=%0d", p, active_count, hs_low, vs_low, ticks);
        repeat (813) @(negedge clk);
        reset = 1;
        @(negedge clk);
        if (x !== 0 || y !== 0) begin
            $display("FAIL: tb_vga_timing midframe reset");
            $finish;
        end
        $display("PASS: tb_vga_timing 800x525 full-frame VGA timing");
        $finish;
    end
endmodule

`default_nettype wire
