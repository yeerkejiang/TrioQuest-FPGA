// Font bitmaps, sprite shapes, and RGB444 palettes used by game_draw.
    function [4:0] font_row;
        input [5:0] ch;
        input [2:0] row;
        begin
            font_row = 5'b00000;
            case (ch)
                CH_0: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10011; 3'd2: font_row=5'b10101; 3'd3: font_row=5'b11001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_1: case (row) 3'd0: font_row=5'b00100; 3'd1: font_row=5'b01100; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_2: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b00001; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b11111; default: font_row=5'b0; endcase
                CH_3: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b00001; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b00001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_4: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11111; 3'd3: font_row=5'b00001; 3'd4: font_row=5'b00001; default: font_row=5'b0; endcase
                CH_5: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b00001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_6: case (row) 3'd0: font_row=5'b01111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_7: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b00001; 3'd2: font_row=5'b00010; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b00100; default: font_row=5'b0; endcase
                CH_8: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_9: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b01111; 3'd3: font_row=5'b00001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_A: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11111; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_B: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_C: case (row) 3'd0: font_row=5'b01111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b10000; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b01111; default: font_row=5'b0; endcase
                CH_D: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10001; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_E: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b11111; default: font_row=5'b0; endcase
                CH_F: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b10000; default: font_row=5'b0; endcase
                CH_G: case (row) 3'd0: font_row=5'b01111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b10111; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_H: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11111; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_I: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b00100; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_J: case (row) 3'd0: font_row=5'b00111; 3'd1: font_row=5'b00010; 3'd2: font_row=5'b00010; 3'd3: font_row=5'b10010; 3'd4: font_row=5'b01100; default: font_row=5'b0; endcase
                CH_K: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10010; 3'd2: font_row=5'b11100; 3'd3: font_row=5'b10010; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_L: case (row) 3'd0: font_row=5'b10000; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b10000; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b11111; default: font_row=5'b0; endcase
                CH_M: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b11011; 3'd2: font_row=5'b10101; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_N: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b11001; 3'd2: font_row=5'b10101; 3'd3: font_row=5'b10011; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_O: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10001; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_P: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10000; 3'd4: font_row=5'b10000; default: font_row=5'b0; endcase
                CH_Q: case (row) 3'd0: font_row=5'b01110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10101; 3'd3: font_row=5'b10010; 3'd4: font_row=5'b01101; default: font_row=5'b0; endcase
                CH_R: case (row) 3'd0: font_row=5'b11110; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b11110; 3'd3: font_row=5'b10010; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_S: case (row) 3'd0: font_row=5'b01111; 3'd1: font_row=5'b10000; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b00001; 3'd4: font_row=5'b11110; default: font_row=5'b0; endcase
                CH_T: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b00100; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b00100; default: font_row=5'b0; endcase
                CH_U: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10001; 3'd3: font_row=5'b10001; 3'd4: font_row=5'b01110; default: font_row=5'b0; endcase
                CH_V: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10001; 3'd3: font_row=5'b01010; 3'd4: font_row=5'b00100; default: font_row=5'b0; endcase
                CH_W: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b10001; 3'd2: font_row=5'b10101; 3'd3: font_row=5'b11011; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_X: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b01010; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b01010; 3'd4: font_row=5'b10001; default: font_row=5'b0; endcase
                CH_Y: case (row) 3'd0: font_row=5'b10001; 3'd1: font_row=5'b01010; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b00100; default: font_row=5'b0; endcase
                CH_Z: case (row) 3'd0: font_row=5'b11111; 3'd1: font_row=5'b00010; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b01000; 3'd4: font_row=5'b11111; default: font_row=5'b0; endcase
                CH_EXC: case (row) 3'd0: font_row=5'b00100; 3'd1: font_row=5'b00100; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b00000; 3'd4: font_row=5'b00100; default: font_row=5'b0; endcase
                CH_COL: case (row) 3'd0: font_row=5'b00000; 3'd1: font_row=5'b00100; 3'd2: font_row=5'b00000; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b00000; default: font_row=5'b0; endcase
                CH_SLH: case (row) 3'd0: font_row=5'b00001; 3'd1: font_row=5'b00010; 3'd2: font_row=5'b00100; 3'd3: font_row=5'b01000; 3'd4: font_row=5'b10000; default: font_row=5'b0; endcase
                CH_DSH: case (row) 3'd0: font_row=5'b00000; 3'd1: font_row=5'b00000; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b00000; 3'd4: font_row=5'b00000; default: font_row=5'b0; endcase
                CH_DOT: case (row) 3'd0: font_row=5'b00000; 3'd1: font_row=5'b00000; 3'd2: font_row=5'b00000; 3'd3: font_row=5'b01100; 3'd4: font_row=5'b01100; default: font_row=5'b0; endcase
                CH_PLS: case (row) 3'd0: font_row=5'b00000; 3'd1: font_row=5'b00100; 3'd2: font_row=5'b01110; 3'd3: font_row=5'b00100; 3'd4: font_row=5'b00000; default: font_row=5'b0; endcase
                default: font_row = 5'b00000;
            endcase
        end
    endfunction

    function text8_hit;
        input [9:0] px, py, ox, oy;
        input [1:0] scale_shift;
        input [47:0] packed_chars;
        reg [9:0] dx, dy, box_w, box_h;
        reg [5:0] ux;
        reg [2:0] uy, ci, fx;
        reg [5:0] ch;
        reg [4:0] bits;
        begin
            box_w = (scale_shift == 2'd2) ? 10'd192 : ((scale_shift == 2'd1) ? 10'd96 : 10'd48);
            box_h = (scale_shift == 2'd2) ? 10'd20  : ((scale_shift == 2'd1) ? 10'd10 : 10'd5);
            text8_hit = 1'b0;
            if ((py >= oy) && (py < oy + box_h) && (px >= ox) && (px < ox + box_w)) begin
                dx = px - ox;
                dy = py - oy;
                ux = (scale_shift == 2'd2) ? dx[7:2] : ((scale_shift == 2'd1) ? dx[6:1] : dx[5:0]);
                uy = (scale_shift == 2'd2) ? dy[4:2] : ((scale_shift == 2'd1) ? dy[3:1] : dy[2:0]);
                if (ux < 6'd6)       begin ci = 3'd0; fx = ux[2:0]; end
                else if (ux < 6'd12) begin ci = 3'd1; fx = ux - 6'd6; end
                else if (ux < 6'd18) begin ci = 3'd2; fx = ux - 6'd12; end
                else if (ux < 6'd24) begin ci = 3'd3; fx = ux - 6'd18; end
                else if (ux < 6'd30) begin ci = 3'd4; fx = ux - 6'd24; end
                else if (ux < 6'd36) begin ci = 3'd5; fx = ux - 6'd30; end
                else if (ux < 6'd42) begin ci = 3'd6; fx = ux - 6'd36; end
                else                 begin ci = 3'd7; fx = ux - 6'd42; end
                case (ci)
                    3'd0: ch = packed_chars[47:42];
                    3'd1: ch = packed_chars[41:36];
                    3'd2: ch = packed_chars[35:30];
                    3'd3: ch = packed_chars[29:24];
                    3'd4: ch = packed_chars[23:18];
                    3'd5: ch = packed_chars[17:12];
                    3'd6: ch = packed_chars[11:6];
                    default: ch = packed_chars[5:0];
                endcase
                if ((fx < 3'd5) && (ch != CH_SPC)) begin
                    bits = font_row(ch, uy);
                    text8_hit = bits[3'd4 - fx];
                end
            end
        end
    endfunction

    function [1:0] star_pixel;
        input [2:0] sx, sy;
        reg [15:0] rbits;
        begin
            case (sy)
                3'd0: rbits = 16'b00_00_00_01_01_00_00_00;
                3'd1: rbits = 16'b00_00_01_11_10_01_00_00;
                3'd2: rbits = 16'b01_01_11_10_10_10_01_01;
                3'd3: rbits = 16'b01_11_10_10_10_10_10_01;
                3'd4: rbits = 16'b00_01_10_10_10_10_01_00;
                3'd5: rbits = 16'b00_01_10_01_01_10_01_00;
                3'd6: rbits = 16'b01_10_01_00_00_01_10_01;
                default: rbits = 16'b01_01_00_00_00_00_01_01;
            endcase
            case (sx)
                3'd0: star_pixel = rbits[15:14];
                3'd1: star_pixel = rbits[13:12];
                3'd2: star_pixel = rbits[11:10];
                3'd3: star_pixel = rbits[9:8];
                3'd4: star_pixel = rbits[7:6];
                3'd5: star_pixel = rbits[5:4];
                3'd6: star_pixel = rbits[3:2];
                default: star_pixel = rbits[1:0];
            endcase
        end
    endfunction

    function [2:0] sprite_pixel;
        input [1:0] pid;
        input [1:0] pose;
        input [3:0] sx, sy;
        reg [29:0] row_bits;
        begin
            row_bits = 30'd0;
            case (pid)
                2'd0: case (pose)
                    2'd1: case (sy)
                        4'd0: row_bits=30'h00049240; 4'd1: row_bits=30'h002da488; 4'd2: row_bits=30'h01692491;
                        4'd3: row_bits=30'h014adb69; 4'd4: row_bits=30'h0156eb91; 4'd5: row_bits=30'h014adb69;
                        4'd6: row_bits=30'h003fcfc8; 4'd7: row_bits=30'h01e92488; 4'd8: row_bits=30'h01892508;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h01908321; 4'd11: row_bits=30'h01240049;
                        default: row_bits=30'd0;
                    endcase
                    2'd2: case (sy)
                        4'd0: row_bits=30'h00049240; 4'd1: row_bits=30'h002da488; 4'd2: row_bits=30'h01692491;
                        4'd3: row_bits=30'h014adb69; 4'd4: row_bits=30'h0156eb91; 4'd5: row_bits=30'h014adb69;
                        4'd6: row_bits=30'h013fcfc8; 4'd7: row_bits=30'h0fe92488; 4'd8: row_bits=30'h00312508;
                        4'd9: row_bits=30'h00321908; 4'd10: row_bits=30'h00248248; default: row_bits=30'd0;
                    endcase
                    default: case (sy)
                        4'd0: row_bits=30'h00049240; 4'd1: row_bits=30'h002da488; 4'd2: row_bits=30'h01692491;
                        4'd3: row_bits=30'h014adb69; 4'd4: row_bits=30'h0156eb91; 4'd5: row_bits=30'h014adb69;
                        4'd6: row_bits=30'h003fcfc8; 4'd7: row_bits=30'h01e92488; 4'd8: row_bits=30'h01892508;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h00321908; 4'd11: row_bits=30'h00248248;
                        default: row_bits=30'd0;
                    endcase
                endcase
                2'd1: case (pose)
                    2'd1: case (sy)
                        4'd0: row_bits=30'h00200040; 4'd1: row_bits=30'h003c9e40; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h01692499; 4'd4: row_bits=30'h0156db51; 4'd5: row_bits=30'h0156eb91;
                        4'd6: row_bits=30'h0156db51; 4'd7: row_bits=30'h00324908; 4'd8: row_bits=30'h01692499;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h01908321; 4'd11: row_bits=30'h01240049;
                        default: row_bits=30'd0;
                    endcase
                    2'd2: case (sy)
                        4'd0: row_bits=30'h00200040; 4'd1: row_bits=30'h003c9e40; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h01692499; 4'd4: row_bits=30'h0156db51; 4'd5: row_bits=30'h0156eb91;
                        4'd6: row_bits=30'h0156db51; 4'd7: row_bits=30'h01324909; 4'd8: row_bits=30'h0b492499;
                        4'd9: row_bits=30'h00321908; 4'd10: row_bits=30'h00248248; default: row_bits=30'd0;
                    endcase
                    default: case (sy)
                        4'd0: row_bits=30'h00200040; 4'd1: row_bits=30'h003c9e40; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h01692499; 4'd4: row_bits=30'h0156db51; 4'd5: row_bits=30'h0156eb91;
                        4'd6: row_bits=30'h0156db51; 4'd7: row_bits=30'h00324908; 4'd8: row_bits=30'h01692499;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h00321908; 4'd11: row_bits=30'h00248248;
                        default: row_bits=30'd0;
                    endcase
                endcase
                default: case (pose)
                    2'd1: case (sy)
                        4'd0: row_bits=30'h00009000; 4'd1: row_bits=30'h0007f200; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h017fffd9; 4'd4: row_bits=30'h014adb51; 4'd5: row_bits=30'h014aeb91;
                        4'd6: row_bits=30'h01492491; 4'd7: row_bits=30'h002d24c8; 4'd8: row_bits=30'h018924a1;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h01908321; 4'd11: row_bits=30'h01240049;
                        default: row_bits=30'd0;
                    endcase
                    2'd2: case (sy)
                        4'd0: row_bits=30'h00009000; 4'd1: row_bits=30'h0007f200; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h017fffd9; 4'd4: row_bits=30'h014adb51; 4'd5: row_bits=30'h014aeb91;
                        4'd6: row_bits=30'h01492491; 4'd7: row_bits=30'h012d24c9; 4'd8: row_bits=30'h0c4924a1;
                        4'd9: row_bits=30'h00321908; 4'd10: row_bits=30'h00248248; default: row_bits=30'd0;
                    endcase
                    default: case (sy)
                        4'd0: row_bits=30'h00009000; 4'd1: row_bits=30'h0007f200; 4'd2: row_bits=30'h002db640;
                        4'd3: row_bits=30'h017fffd9; 4'd4: row_bits=30'h014adb51; 4'd5: row_bits=30'h014aeb91;
                        4'd6: row_bits=30'h01492491; 4'd7: row_bits=30'h002d24c8; 4'd8: row_bits=30'h018924a1;
                        4'd9: row_bits=30'h00291488; 4'd10: row_bits=30'h00321908; 4'd11: row_bits=30'h00248248;
                        default: row_bits=30'd0;
                    endcase
                endcase
            endcase
            case (sx)
                4'd0: sprite_pixel = row_bits[29:27];
                4'd1: sprite_pixel = row_bits[26:24];
                4'd2: sprite_pixel = row_bits[23:21];
                4'd3: sprite_pixel = row_bits[20:18];
                4'd4: sprite_pixel = row_bits[17:15];
                4'd5: sprite_pixel = row_bits[14:12];
                4'd6: sprite_pixel = row_bits[11:9];
                4'd7: sprite_pixel = row_bits[8:6];
                4'd8: sprite_pixel = row_bits[5:3];
                4'd9: sprite_pixel = row_bits[2:0];
                default: sprite_pixel = 3'd0;
            endcase
        end
    endfunction

    function [11:0] player_palette;
        input [1:0] pid;
        input [2:0] code;
        begin
            player_palette = 12'h000;
            case (pid)
                2'd0: case (code)
                    3'd1: player_palette = 12'h112;
                    3'd2: player_palette = 12'hf54;
                    3'd3: player_palette = 12'hfa7;
                    3'd4: player_palette = 12'hb22;
                    3'd5: player_palette = 12'hfed;
                    3'd6: player_palette = 12'h112;
                    3'd7: player_palette = 12'hff6;
                    default: player_palette = 12'h000;
                endcase
                2'd1: case (code)
                    3'd1: player_palette = 12'h112;
                    3'd2: player_palette = 12'h3df;
                    3'd3: player_palette = 12'haff;
                    3'd4: player_palette = 12'h18b;
                    3'd5: player_palette = 12'h124;
                    3'd6: player_palette = 12'hfff;
                    3'd7: player_palette = 12'hf7b;
                    default: player_palette = 12'h000;
                endcase
                default: case (code)
                    3'd1: player_palette = 12'h112;
                    3'd2: player_palette = 12'hfc3;
                    3'd3: player_palette = 12'hff9;
                    3'd4: player_palette = 12'hc71;
                    3'd5: player_palette = 12'hfff;
                    3'd6: player_palette = 12'h112;
                    3'd7: player_palette = 12'h4d5;
                    default: player_palette = 12'h000;
                endcase
            endcase
        end
    endfunction

    function [2:0] boss_half_pixel;
        input [3:0] hx;
        input [4:0] sy;
        input       roar;
        reg [35:0] r;
        begin
            case (sy)
                5'd0:  r = 36'o001100000000;
                5'd1:  r = 36'o016510000000;
                5'd2:  r = 36'o015421000000;
                5'd3:  r = 36'o014231111111;
                5'd4:  r = 36'o001233224233;
                5'd5:  r = 36'o001222245422;
                5'd6:  r = 36'o001321112222;
                5'd7:  r = 36'o001216761242;
                5'd8:  r = 36'o001215651222;
                5'd9:  r = 36'o001221112222;
                5'd10: r = 36'o001322111111;
                5'd11: r = roar ? 36'o000121677767 : 36'o000121456545;
                5'd12: r = roar ? 36'o000121567656 : 36'o000121114114;
                5'd13: r = 36'o011232111111;
                5'd14: r = 36'o133222324222;
                5'd15: r = 36'o132112245542;
                5'd16: r = 36'o154101256765;
                5'd17: r = 36'o142101257776;
                5'd18: r = 36'o122101345654;
                5'd19: r = 36'o011001224422;
                5'd20: r = 36'o000001322211;
                5'd21: r = 36'o000013242100;
                5'd22: r = 36'o000012452100;
                5'd23: r = 36'o000011111100;
                default: r = 36'd0;
            endcase
            case (hx)
                4'd0:  boss_half_pixel = r[35:33];
                4'd1:  boss_half_pixel = r[32:30];
                4'd2:  boss_half_pixel = r[29:27];
                4'd3:  boss_half_pixel = r[26:24];
                4'd4:  boss_half_pixel = r[23:21];
                4'd5:  boss_half_pixel = r[20:18];
                4'd6:  boss_half_pixel = r[17:15];
                4'd7:  boss_half_pixel = r[14:12];
                4'd8:  boss_half_pixel = r[11:9];
                4'd9:  boss_half_pixel = r[8:6];
                4'd10: boss_half_pixel = r[5:3];
                4'd11: boss_half_pixel = r[2:0];
                default: boss_half_pixel = 3'd0;
            endcase
        end
    endfunction

    function [11:0] boss_palette;
        input [2:0] code;
        input       flash;
        input       pulse;
        begin
            if (flash) begin
                boss_palette = (code == 3'd1) ? 12'hfd8 : 12'hfff;
            end else begin
                case (code)
                    3'd1: boss_palette = 12'h101;
                    3'd2: boss_palette = 12'h323;
                    3'd3: boss_palette = 12'h545;
                    3'd4: boss_palette = pulse ? 12'he41 : 12'hb21;
                    3'd5: boss_palette = pulse ? 12'hf82 : 12'hf61;
                    3'd6: boss_palette = 12'hfe4;
                    3'd7: boss_palette = 12'hfff;
                    default: boss_palette = 12'h000;
                endcase
            end
        end
    endfunction
