`timescale 1ns / 1ps
module tb_game_core;
    reg clk = 0, reset = 1, frame_tick = 0, byte_valid = 0;
    reg [7:0] byte_data = 0;
    reg [2:0] pad_n = 3'b111;
    wire [11:0] rgb;
    wire [2:0] level, player_active;
    wire paused;
    wire [9:0] p1_x = dut.player_x[9:0];
    wire [9:0] p1_y = dut.player_y[9:0];
    wire [2:0] game_state = dut.game_state;
    wire [2:0] jump_pending = dut.jump_pending;
    reg [9:0] previous_x, previous_y;
    always #5 clk = ~clk;

    game_core #(.INTRO_FRAMES(2), .DEBOUNCE_CYCLES(3)) dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .byte_data(byte_data),
        .byte_valid(byte_valid), .byte_error(1'b0), .pad_n(pad_n), .stage_select(3'd0),
        .bgm_mute_sw(1'b0), .pixel_x(10'd16), .pixel_y(10'd16), .active_video(1'b1),
        .rgb(rgb), .level(level), .player_active(player_active), .paused(paused)
    );
    task check;
        input ok;
        input [511:0] message;
        begin
            if (ok !== 1'b1) begin
                $display("FAIL: tb_game_core %0s x=%0d y=%0d state=%0d", message, p1_x, p1_y, game_state);
                $finish;
            end
        end
    endtask
    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); byte_data = value; byte_valid = 1;
            @(negedge clk); byte_valid = 0;
        end
    endtask
    task step_frame;
        begin
            @(negedge clk); frame_tick = 1;
            @(negedge clk); frame_tick = 0;
            repeat (2) @(negedge clk);
        end
    endtask
    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        check(game_state == 0 && level == 1 && p1_x == 40, "title and initial x");
        send_byte(8'h1d);
        check(jump_pending == 3'b001 && game_state == 0, "W is pending before frame");
        step_frame;
        check(game_state == 3, "W starts the campaign at a frame boundary");
        send_byte(8'hf0); send_byte(8'h1d);
        repeat (5) step_frame;
        check(game_state == 2 && (^rgb !== 1'bx), "enters PLAY; RGB is defined");
        previous_x = p1_x;
        send_byte(8'h23);
        repeat (3) @(negedge clk);
        check(p1_x == previous_x && player_active[0], "D is decoded, no movement until frame");
        step_frame;
        check(p1_x > previous_x, "P1 moves right at frame boundary");
        send_byte(8'hf0); send_byte(8'h23);
        previous_y = p1_y;
        send_byte(8'h1d); step_frame;
        check(p1_y < previous_y, "W makes P1 rise (smaller y)");
        send_byte(8'h4d); step_frame;
        previous_x = p1_x; previous_y = p1_y;
        repeat (3) step_frame;
        check(paused && p1_x == previous_x && p1_y == previous_y, "pause freezes coordinates");
        $display("PASS: tb_game_core input -> frame -> move -> pause -> RGB");
        $finish;
    end
endmodule
