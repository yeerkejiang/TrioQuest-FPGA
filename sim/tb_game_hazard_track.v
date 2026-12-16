`timescale 1ns / 1ps
module tb_game_hazard_track;
    reg clk = 0, load = 1, frame_tick = 0, advance = 0;
    wire [9:0] x, y, next_x, next_y;
    always #5 clk = ~clk;
    game_hazard_track #(.STEP(10'd2)) dut (
        .clk(clk), .load(load), .frame_tick(frame_tick), .advance(advance),
        .min_x(10'd10), .min_y(10'd20), .max_x(10'd15), .max_y(10'd20),
        .x(x), .y(y), .next_x(next_x), .next_y(next_y)
    );
    task check;
        input [9:0] expected_x;
        begin
            if ((x !== expected_x) || (y !== 10'd20)) begin
                $display("FAIL: tb_game_hazard_track expected x=%0d, got (%0d,%0d)", expected_x, x, y);
                $finish;
            end
        end
    endtask
    task step_frame;
        begin
            @(negedge clk); frame_tick = 1;
            @(negedge clk); frame_tick = 0;
        end
    endtask
    initial begin
        @(negedge clk); load = 0;
        check(10); step_frame; check(10);
        advance = 1;
        repeat (2) @(negedge clk); check(10);
        step_frame; check(12);
        step_frame; check(14);
        step_frame; check(15);
        step_frame; check(13);
        step_frame; check(11);
        step_frame; check(10);
        step_frame; check(12);
        $display("PASS: tb_game_hazard_track frame enable, clamp and reverse");
        $finish;
    end
endmodule
