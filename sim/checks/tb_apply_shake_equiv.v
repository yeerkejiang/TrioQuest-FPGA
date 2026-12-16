`timescale 1ns / 1ps
module tb_apply_shake_equiv;
    localparam [9:0] HUD_HEIGHT = 10'd40;
    integer c, m, d, checks;
function [9:0] apply_shake_x;
        input [9:0] coord;
        input [2:0] mag;
        input       neg;
        begin
            if (mag == 3'd0)
                apply_shake_x = coord;
            else if (neg)
                apply_shake_x = (coord > {7'd0, mag}) ? (coord - {7'd0, mag}) : 10'd0;
            else
                apply_shake_x = (coord + {7'd0, mag} < 10'd640) ? (coord + {7'd0, mag}) : 10'd639;
        end
    endfunction
function [9:0] apply_shake_y;
        input [9:0] coord;
        input [2:0] mag;
        input       neg;
        begin
            if ((mag == 3'd0) || (coord < HUD_HEIGHT))
                apply_shake_y = coord;
            else if (neg)
                apply_shake_y = (coord > HUD_HEIGHT + {7'd0, mag}) ? (coord - {7'd0, mag}) : HUD_HEIGHT;
            else
                apply_shake_y = (coord + {7'd0, mag} < 10'd480) ? (coord + {7'd0, mag}) : 10'd479;
        end
    endfunction
function [9:0] apply_shake;
        input [9:0] coord, origin, limit;
        input [2:0] magnitude;
        input negative;
        reg [9:0] shift, shifted;
        begin
            shift = {7'd0, magnitude};
            shifted = coord + shift;
            if ((magnitude == 3'd0) || (coord < origin))
                apply_shake = coord;
            else if (negative)
                apply_shake = (coord > origin + shift) ? coord - shift : origin;
            else
                apply_shake = (shifted < limit) ? shifted : limit - 10'd1;
        end
    endfunction
    initial begin
        checks = 0;
        for (c = 0; c < 1024; c = c + 1) begin
            for (m = 0; m < 8; m = m + 1) begin
                for (d = 0; d < 2; d = d + 1) begin
                    if (apply_shake_x(c[9:0], m[2:0], d[0]) !==
                        apply_shake(c[9:0], 10'd0, 10'd640, m[2:0], d[0]))
                        $fatal(1, "FAIL: shake X changed c=%0d m=%0d d=%0d", c, m, d);
                    if (apply_shake_y(c[9:0], m[2:0], d[0]) !==
                        apply_shake(c[9:0], HUD_HEIGHT, 10'd480, m[2:0], d[0]))
                        $fatal(1, "FAIL: shake Y changed c=%0d m=%0d d=%0d", c, m, d);
                    checks = checks + 2;
                end
            end
        end
        $display("PASS: tb_apply_shake_equiv %0d comparisons across both axes, 1024 coordinates, 8 magnitudes and 2 directions", checks);
        $finish;
    end
endmodule
