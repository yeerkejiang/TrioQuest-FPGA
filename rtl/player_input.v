// 负责人 A  解码双人键盘和三键手柄，锁存三人的跳跃事件。
`timescale 1ns / 1ps
`default_nettype none

module player_input #(
    parameter integer DEBOUNCE_CYCLES = 201600,     // 25.2 MHz 下 8 ms
    parameter integer PREFIX_TIMEOUT_CYCLES = 504000 // 约 20 ms，为 F0 后的空闲与下一帧收完整留出余量。
) (
    input wire clk, reset,
    input wire [7:0] byte_data,
    input wire byte_valid, byte_error,
    input wire [2:0] pad_n,
    input wire frame_tick, clear_jumps,
`ifdef GAME_ETH_PREVIEW
    input wire [11:0] pc_keys_down, pc_keys_pressed,
`endif
    output wire [5:0] key_down,
    output wire [2:0] move_left, move_right,
    output reg [2:0] jump_pending,
    output wire [2:0] jump_held,
    output reg retry_pending,
    output reg mute_pending,
    output reg pause_pending,
    output wire p3_aim_vertical
);
    // PS/2 Set 2 普通码：A/D/W (P1), J/L/I (P2), F/H/T (P3), R (重开本关), M (BGM静音切换)。
    localparam [7:0] KEY_A = 8'h1c, KEY_D = 8'h23, KEY_W = 8'h1d,
                     KEY_J = 8'h3b, KEY_L = 8'h4b, KEY_I = 8'h43,
                     KEY_F = 8'h2b, KEY_H = 8'h33, KEY_T = 8'h2c,
                     KEY_R = 8'h2d, KEY_M = 8'h3a, KEY_P = 8'h4d, KEY_ESC = 8'h76,
                     ARROW_LEFT = 8'h6b, ARROW_RIGHT = 8'h74, ARROW_UP = 8'h75;
    localparam [7:0] BREAK_PREFIX = 8'hf0, EXTENDED_PREFIX = 8'he0;

    function integer bits_for;
        input integer count;
        integer value;
        begin
            value = count - 1;
            bits_for = 1;
            while (value > 1) begin
                value = value >> 1;
                bits_for = bits_for + 1;
            end
        end
    endfunction

    localparam integer PAD_BITS = bits_for(DEBOUNCE_CYCLES);
    localparam integer PREFIX_BITS = bits_for(PREFIX_TIMEOUT_CYCLES);
    localparam [PAD_BITS-1:0] PAD_LIMIT = DEBOUNCE_CYCLES - 1;
    localparam [PREFIX_BITS-1:0] PREFIX_LIMIT = PREFIX_TIMEOUT_CYCLES - 1;

    reg extended_pending, break_pending;
    reg [PREFIX_BITS-1:0] prefix_count;
    reg [5:0] key_mask, ordinary_down;
    reg [2:0] arrow_mask, arrow_down;
    reg [2:0] p3_key_mask, p3_key_down;
    reg [2:0] sys_key_mask, sys_key_down;
    wire [5:0] key_pressed;
    wire [2:0] p3_key_pressed;
    wire [2:0] sys_key_pressed;
    (* ASYNC_REG = "TRUE" *) reg [2:0] pad_meta, pad_sync;
    reg [2:0] pad_down;
    reg [PAD_BITS-1:0] pad_count [0:2];
    wire [2:0] pad_change;
    wire [2:0] new_jump;
    wire key_make = byte_valid && !byte_error && !break_pending;
    wire clear_ps2_keys = key_make && !extended_pending &&
                          ((byte_data == KEY_ESC) || (byte_data == KEY_R));
    integer button;

    always @* begin
        key_mask = 6'b000000;
        arrow_mask = 3'b000;
        p3_key_mask = 3'b000;
        sys_key_mask = 3'b000;
        if (extended_pending) begin
            case (byte_data)
                ARROW_LEFT: arrow_mask = 3'b001;
                ARROW_RIGHT: arrow_mask = 3'b010;
                ARROW_UP: arrow_mask = 3'b100;
                default: ;
            endcase
        end else begin
            case (byte_data)
                KEY_A: key_mask = 6'b000001;
                KEY_D: key_mask = 6'b000010;
                KEY_W: key_mask = 6'b000100;
                KEY_J: key_mask = 6'b001000;
                KEY_L: key_mask = 6'b010000;
                KEY_I: key_mask = 6'b100000;
                KEY_F: p3_key_mask = 3'b001;
                KEY_H: p3_key_mask = 3'b010;
                KEY_T: p3_key_mask = 3'b100;
                KEY_R: sys_key_mask = 3'b001;
                KEY_M: sys_key_mask = 3'b010;
                KEY_P: sys_key_mask = 3'b100;
                default: ;
            endcase
        end
    end

    // Arrow and letter keys can overlap. Releasing one source leaves the other held.
    assign key_down = ordinary_down | {arrow_down, 3'b000};
    assign key_pressed = key_make ? ((key_mask | {arrow_mask, 3'b000}) & ~key_down) : 6'b0;
    assign p3_key_pressed = key_make ? (p3_key_mask & ~p3_key_down) : 3'b0;
    assign sys_key_pressed = key_make ? (sys_key_mask & ~sys_key_down) : 3'b0;

    always @(posedge clk) begin
        if (reset) begin
            ordinary_down <= 0;
            arrow_down <= 0;
            p3_key_down <= 0;
            sys_key_down <= 0;
            extended_pending <= 0;
            break_pending <= 0;
            prefix_count <= 0;
        end else if (byte_error) begin
            extended_pending <= 0;
            break_pending <= 0;
            prefix_count <= 0;
        end else if (byte_valid) begin
            prefix_count <= 0;
            case (byte_data)
                EXTENDED_PREFIX: extended_pending <= 1;
                BREAK_PREFIX: break_pending <= 1;
                default: begin
                    if (clear_ps2_keys) begin
                        ordinary_down <= 0;
                        arrow_down <= 0;
                        p3_key_down <= 0;
                    end else if (break_pending) begin
                        ordinary_down <= ordinary_down & ~key_mask;
                        arrow_down <= arrow_down & ~arrow_mask;
                        p3_key_down <= p3_key_down & ~p3_key_mask;
                    end else begin
                        ordinary_down <= ordinary_down | key_mask;
                        arrow_down <= arrow_down | arrow_mask;
                        p3_key_down <= p3_key_down | p3_key_mask;
                    end
                    sys_key_down <= break_pending ? sys_key_down & ~sys_key_mask :
                                                    sys_key_down | sys_key_mask;
                    extended_pending <= 0;
                    break_pending <= 0;
                end
            endcase
        end else if (extended_pending || break_pending) begin
            if (prefix_count == PREFIX_LIMIT) begin
                extended_pending <= 0;
                break_pending <= 0;
                prefix_count <= 0;
            end else
                prefix_count <= prefix_count + 1'b1;
        end
    end

    genvar index;
    generate
        for (index = 0; index < 3; index = index + 1) begin : detect_pad_change
            assign pad_change[index] = (~pad_sync[index] != pad_down[index])
                                      && (pad_count[index] == PAD_LIMIT);
        end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            pad_meta <= 3'b111;
            pad_sync <= 3'b111;
            pad_down <= 0;
            for (button = 0; button < 3; button = button + 1)
                pad_count[button] <= 0;
        end else begin
            pad_meta <= pad_n;
            pad_sync <= pad_meta;
            for (button = 0; button < 3; button = button + 1) begin
                if ((~pad_sync[button] == pad_down[button]) || pad_change[button])
                    pad_count[button] <= 0;
                else
                    pad_count[button] <= pad_count[button] + 1'b1;
                if (pad_change[button])
                    pad_down[button] <= ~pad_sync[button];
            end
        end
    end

    // Down = held state. Pressed = new edge from the PC source.
`ifdef GAME_ETH_PREVIEW
    wire [11:0] pc_down = pc_keys_down;
    wire [11:0] pc_pressed = pc_keys_pressed;
`else
    wire [11:0] pc_down = 12'b0;
    wire [11:0] pc_pressed = 12'b0;
`endif

    wire [5:0] effective_keys = key_down | pc_down[5:0];
    wire [5:0] effective_presses = (key_pressed & ~pc_down[5:0]) |
                                   (pc_pressed[5:0] & ~key_down);
    wire [2:0] p3_keys = pad_down | p3_key_down | pc_down[8:6];
    // A jump edge counts only while all other controls for that player are up.
    wire p3_jump = (pad_change[2] && !pad_sync[2] && !p3_key_down[2] && !pc_down[8]) ||
                   (p3_key_pressed[2] && !pad_down[2] && !pc_down[8]) ||
                   (pc_pressed[8] && !pad_down[2] && !p3_key_down[2]);
    wire [2:0] sys_pressed = (sys_key_pressed & ~pc_down[11:9]) |
                             (pc_pressed[11:9] & ~sys_key_down);
    wire new_retry = sys_pressed[0];
    wire new_mute = sys_pressed[1];
    wire new_pause = sys_pressed[2];

    assign move_left  = {p3_keys[0] & ~p3_keys[1],
                         effective_keys[3] & ~effective_keys[4], effective_keys[0] & ~effective_keys[1]};
    assign move_right = {p3_keys[1] & ~p3_keys[0],
                         effective_keys[4] & ~effective_keys[3], effective_keys[1] & ~effective_keys[0]};
    assign jump_held  = {p3_keys[2], effective_keys[5], effective_keys[2]};
    assign new_jump   = {p3_jump, effective_presses[5], effective_presses[2]};
    assign p3_aim_vertical = &p3_keys[1:0];

    always @(posedge clk) begin
        if (reset) begin
            jump_pending <= 0;
            retry_pending <= 0;
            mute_pending <= 0;
            pause_pending <= 0;
        end else begin
            // 游戏读取本拍之前的 pending；同拍新事件留给下一帧。
            jump_pending  <= (clear_jumps || clear_ps2_keys) ? 3'b000 :
                             (new_jump | (frame_tick ? 3'b000 : jump_pending));
            retry_pending <= clear_jumps ? 1'b0   : (new_retry | (frame_tick ? 1'b0 : retry_pending));
            mute_pending  <= new_mute | (frame_tick ? 1'b0 : mute_pending);
            pause_pending <= new_pause | (frame_tick ? 1'b0 : pause_pending);
        end
    end
endmodule

`default_nettype wire
