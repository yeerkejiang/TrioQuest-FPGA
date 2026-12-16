`timescale 1ns / 1ps
module tb_game_top;
    reg clk100 = 0, reset_n = 0, ps2_clk = 1, ps2_data = 1;
    reg [3:1] ja = 3'b111;
    wire [11:0] rgb;
    wire hs, vs;
    wire [15:0] diagnostics;
    wire pixel_reset = dut.reset;
    wire frame_tick = dut.frame_tick;
    wire [7:0] key_code = dut.byte_data;
    wire key_valid = dut.byte_valid;
    wire [2:0] move_right = dut.core.move_right;
    wire [2:0] game_state = dut.core.game_state;
    wire [9:0] p1_x = dut.core.player_x[9:0];
    wire [9:0] p3_x = dut.core.player_x[29:20];
    wire [7:0] an;
    wire aud_pwm, aud_sd;
    reg [9:0] old_p1, old_p3;
    always #5 clk100 = ~clk100;

    game_top dut (
        .CLK100MHZ(clk100), .CPU_RESETN(reset_n), .PS2_CLK(ps2_clk), .PS2_DATA(ps2_data),
        .JA(ja), .SW(5'b0), .VGA_R(rgb[11:8]), .VGA_G(rgb[7:4]), .VGA_B(rgb[3:0]),
        .VGA_HS(hs), .VGA_VS(vs), .LED(diagnostics), .AN(an), .AUD_PWM(aud_pwm), .AUD_SD(aud_sd)
    );

    // Keep the board clocks and scan dimensions. Shorten startup/debounce only in this test.
    defparam dut.core.INTRO_FRAMES = 1;
    defparam dut.core.DEBOUNCE_CYCLES = 8;

    task send_ps2_bit;
        input value;
        begin
            ps2_data = value;
            #20000 ps2_clk = 0;
            #30000 ps2_clk = 1;
            #20000;
        end
    endtask
    task send_ps2_byte;
        input [7:0] value;
        integer index;
        begin
            send_ps2_bit(0);
            for (index = 0; index < 8; index = index + 1)
                send_ps2_bit(value[index]);
            send_ps2_bit(~^value);
            send_ps2_bit(1);
        end
    endtask
    task next_frame;
        begin
            // Skip the wait between frames, then let the VGA counters generate their own tick.
            @(negedge dut.pixel_clk);
            force dut.timing.pixel_x = 10'd799;
            force dut.timing.pixel_y = 10'd479;
            #1;
            release dut.timing.pixel_x;
            release dut.timing.pixel_y;
            @(posedge frame_tick);
            @(posedge dut.pixel_clk);
            #1;
        end
    endtask
    task check;
        input ok;
        input [511:0] message;
        begin
            if (ok !== 1'b1) begin
                $display("FAIL: tb_game_top %0s state=%0d x=%0d,%0d", message, game_state, p1_x, p3_x);
                $finish;
            end
        end
    endtask

    initial begin
        #300 reset_n = 1;
        wait (pixel_reset === 1'b0);
        repeat (3) @(negedge dut.pixel_clk);
        check(game_state == 0 && p1_x == 40 && p3_x == 104 && aud_sd, "title and default pose");
        send_ps2_byte(8'h1d);
        check(key_code == 8'h1d && dut.core.jump_pending[0], "PS/2 W generates a pending jump");
        next_frame;
        check(game_state == 3 && rgb == 0, "first real VGA frame starts the game during blanking");
        send_ps2_byte(8'hf0); send_ps2_byte(8'h1d);
        repeat (2) next_frame;
        check(game_state == 2, "LOAD and INTRO lead to PLAY");
        send_ps2_byte(8'h23);
        ja[2] = 0;
        repeat (20) @(negedge dut.pixel_clk);
        check(move_right == 3'b101, "D key and JA2 both request right");
        old_p1 = p1_x; old_p3 = p3_x;
        next_frame;
        check(p1_x > old_p1 && p3_x > old_p3 && diagnostics[4:2] == 3'b101,
              "both heroes move on one real VGA frame tick");
        $display("PASS: tb_game_top UNISIM clock, serial PS/2, JA, rules and VGA frame boundary");
        $finish;
    end
    initial begin
        #5000000;
        $display("FAIL: tb_game_top timeout");
        $finish;
    end
endmodule
