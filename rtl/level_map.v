// Shared stage geometry for physics and VGA. Packed slot zero occupies the low bits.
// Stars are role-exclusive: slot 0 = P1 Red, slot 1 = P2 Cyan, slot 2 = P3 Gold.
`timescale 1ns / 1ps
`default_nettype none

module level_map #(parameter PHASE2 = 1) (
    input wire [2:0] level,
    input wire passage_open, crack_broken,
    input wire [2:0] stars_taken,
    input wire [2:0] color_open,
    output reg [299:0] solid_tiles,
    output wire [299:0] blue_tiles, crack_tiles,
    output reg [299:0] red_tiles, cyan_tiles, gold_tiles,
    output wire [29:0] spawn_x,
    output wire [9:0] spawn_y,
    output reg [9:0] plate_a_x, plate_a_y, plate_b_x, plate_b_y, lock_x, lock_y, exit_x, exit_y,
    output reg plate_b_present,
    output reg [29:0] star_x, star_y,
    output wire [9:0] spring_x, spring_y,
    output reg [3:0] spike_present,
    output reg [39:0] spike_x, spike_y,
    output reg [1:0] blue_wall_present, blue_wall_lethal,
    output reg [19:0] blue_wall_x, blue_wall_y, blue_wall_h,
    output reg [3:0] crack_present,
    output reg [39:0] crack_x, crack_y,
    output reg [9:0] crack_col_x, crack_top_y, crack_bot_y,
    output wire [9:0] portal_a_x, portal_a_y, portal_b_x, portal_b_y,
    output wire [29:0] boss_plate_x,
    output wire [29:0] boss_plate_y,
    output wire [9:0] arena_y,
    output reg [9:0] bridge_x, bridge_y, bridge_w,
    output reg [1:0] mplat_present, mplat_switch,
    output reg [19:0] mplat_home_x, mplat_home_y, mplat_max_x, mplat_max_y, mplat_w,
    output reg [1:0] saw_present,
    output reg [19:0] saw_home_x, saw_home_y, saw_max_x, saw_max_y,
    output reg [2:0] crumb_present,
    output reg [29:0] crumb_x, crumb_y,
    output reg turret_present, turret_dir,
    output reg [9:0] turret_x, turret_y
);
    localparam integer COLS = 20;
    localparam integer FLOOR = 14 * COLS;
    reg [299:0] crack_base;
    integer row;

    function [299:0] crack_column;
        input integer col;
        begin
            crack_column = (300'b1 << (10*COLS+col)) | (300'b1 << (11*COLS+col)) |
                           (300'b1 << (12*COLS+col)) | (300'b1 << (13*COLS+col));
        end
    endfunction

    assign spawn_x = (level == 3'd5) ? {10'd64, 10'd40, 10'd16} :
                                       {10'd104, 10'd72, 10'd40};
    assign spawn_y = 10'd424;
    assign blue_tiles = 300'b0;  // EMP changes hazards, never solid geometry.
    assign crack_tiles = crack_broken ? 300'b0 : crack_base;
    assign spring_x = 10'd192;
    assign spring_y = 10'd448;
    assign portal_a_x = 10'd160;
    assign portal_a_y = 10'd448;
    assign portal_b_x = 10'd416;
    assign portal_b_y = 10'd384;
    // L5 shield-breaker plates: slot 0 = P1 Red (high shelf), slot 1 = P2 Cyan (inside blue laser).
    assign boss_plate_x = {10'd520, 10'd432, 10'd328};
    assign boss_plate_y = {10'd288, 10'd288, 10'd192};
    assign arena_y = 10'd288;

    always @* begin
        solid_tiles = 300'b0;
        red_tiles = 300'b0;
        cyan_tiles = 300'b0;
        gold_tiles = 300'b0;
        solid_tiles[FLOOR +: COLS] = 20'hfffff;
        plate_a_x = 10'd0;
        plate_a_y = 10'd448;
        plate_b_x = 10'd256;
        plate_b_y = 10'd416;
        plate_b_present = 1'b0;
        lock_x = 10'd384;
        lock_y = 10'd448;
        exit_x = 10'd576;
        exit_y = 10'd448;
        star_x = 0;
        star_y = 0;

        spike_present = 4'b0000;
        spike_x = 40'd0;
        spike_y = 40'd0;
        blue_wall_present = 2'b00;
        blue_wall_lethal = 2'b00;
        blue_wall_x = 20'd0;
        blue_wall_y = 20'd0;
        blue_wall_h = 20'd0;
        crack_base = 300'd0;
        crack_col_x = 10'd0;
        crack_top_y = 10'd320;
        crack_bot_y = 10'd448;
        bridge_x = 0;
        bridge_y = 10'd448;
        bridge_w = 0;
        mplat_present = 0;
        mplat_switch = 0;
        mplat_home_x = 0;
        mplat_home_y = 0;
        mplat_max_x = 0;
        mplat_max_y = 0;
        mplat_w = 0;
        saw_present = 0;
        saw_home_x = 0;
        saw_home_y = 0;
        saw_max_x = 0;
        saw_max_y = 0;
        crumb_present = 0;
        crumb_x = 0;
        crumb_y = 0;
        turret_present = 0;
        turret_dir = 0;
        turret_x = 0;
        turret_y = 0;

        case (level)
            3'd1: begin
                // Moon Ruins: Red opens bridge (high star above shelf), Cyan walks through laser, Gold breaks wood wall.
                solid_tiles[11*COLS+7 +: 2] = 2'b11;
                solid_tiles[FLOOR+9 +: 4] = {4{passage_open}};
                plate_a_x = 10'd224;
                plate_a_y = 10'd352;
                bridge_x = 10'd288;
                bridge_w = 10'd128;
                lock_x = 10'd424;
                // {Gold inside crack wall, Cyan inside left laser, Red high above shelf}
                star_x = {10'd496, 10'd144, 10'd256};
                star_y = {10'd424, 10'd424, 10'd232};
                blue_wall_present = 2'b11;
                blue_wall_x = {10'd432, 10'd128};
                blue_wall_y = {10'd320, 10'd256};
                blue_wall_h = {10'd72, 10'd192};
                crack_col_x = 10'd480;
                crack_base = crack_column(15);
                spike_present = 4'b1111;
                spike_x = {10'd384, 10'd352, 10'd320, 10'd288};
                spike_y = {4{10'd464}};
                saw_present = 2'b01;
                saw_home_x = {10'd0, 10'd520};
                saw_max_x = {10'd0, 10'd552};
                saw_home_y = {10'd0, 10'd402};
                saw_max_y = saw_home_y;
            end
            3'd2: begin
                // Sand Temple: Co-op box push + gold heavy plate unlock gate & moving platforms.
                solid_tiles[13*COLS+7 +: 3] = 3'b111;
                solid_tiles[12*COLS+1 +: 3] = 3'b111;
                solid_tiles[10*COLS+15] = 1'b1;
                solid_tiles[6*COLS+10] = 1'b1;
                solid_tiles[7*COLS+10] = 1'b1;
                solid_tiles[FLOOR+11 +: 4] = 4'b0000;
                plate_a_x = 10'd192;
                plate_b_present = 1'b1;
                lock_x = 10'd480;
                lock_y = 10'd320;
                // {Gold inside crack wall, Cyan inside floating mid-chasm laser, Red high above left ledge}
                star_x = {10'd560, 10'd368, 10'd80};
                star_y = {10'd424, 10'd326, 10'd260};
                crumb_present = 3'b001;
                crumb_x = {20'd0, 10'd224};
                crumb_y = {20'd0, 10'd352};
                mplat_present = 2'b11;
                mplat_switch = 2'b11;
                mplat_home_x = {10'd480, 10'd352};
                mplat_max_x = {10'd480, 10'd416};
                mplat_home_y = {10'd410, 10'd410};
                mplat_max_y = {10'd440, 10'd410};
                mplat_w = {10'd32, 10'd64};
                saw_present = 2'b01;
                saw_home_x = {10'd0, 10'd440};
                saw_max_x = saw_home_x;
                saw_home_y = {10'd0, 10'd330};
                saw_max_y = {10'd0, 10'd344};
                // blue_wall[1] hovers y=260..360 (26px clearance over players standing on mplat[0] at y=410).
                blue_wall_present = 2'b11;
                blue_wall_x = {10'd352, 10'd512};
                blue_wall_y = {10'd260, 10'd192};
                blue_wall_h = {10'd100, 10'd256};
                crack_col_x = 10'd544;
                crack_base = crack_column(17);
                spike_present = 4'b1111;
                spike_x = {10'd448, 10'd416, 10'd384, 10'd352};
                spike_y = {4{10'd454}};
            end
            3'd3: begin
                // Shadow Maze: Dark mode, upper red bridge switch + lower three-color corridor & turret.
                solid_tiles[12*COLS+3] = 1'b1;
                solid_tiles[11*COLS+4] = 1'b1;
                solid_tiles[10*COLS+8] = 1'b1;
                solid_tiles[FLOOR+14 +: 3] = {3{passage_open}};
                plate_a_x = 10'd256;
                plate_a_y = 10'd320;
                bridge_x = 10'd448;
                bridge_w = 10'd96;
                lock_x = 10'd548;
                // {Gold inside crack wall, Cyan inside right bridge laser, Red high above far-left step}
                star_x = {10'd400, 10'd528, 10'd112};
                star_y = {10'd424, 10'd424, 10'd256};
                spike_present = 4'b0111;
                spike_x = {10'd0, 10'd512, 10'd480, 10'd448};
                spike_y = {10'd0, {3{10'd464}}};
                crack_col_x = 10'd384;
                crack_base = crack_column(12);
                blue_wall_present = 2'b11;
                blue_wall_x = {10'd512, 10'd352};
                blue_wall_y = {10'd320, 10'd288};
                blue_wall_h = {10'd128, 10'd160};
                crumb_present = 3'b011;
                crumb_x = {10'd0, 10'd224, 10'd192};
                crumb_y = {10'd0, 10'd320, 10'd320};
                saw_present = 2'b01;
                saw_home_x = {10'd0, 10'd152};
                saw_max_x = {10'd0, 10'd204};
                saw_home_y = {10'd0, 10'd272};
                saw_max_y = saw_home_y;
                turret_present = 1;
                turret_dir = 1;
                turret_x = 10'd430;
                turret_y = 10'd414;
            end
            3'd4: begin
                // Jade Sky City: Three routes split at the chasm (ceiling gravity flip, wind glide, powered portal).
                if (PHASE2) begin
                    solid_tiles[2*COLS +: COLS] = 20'hfffff;
                    solid_tiles[4*COLS+2] = 1'b1;
                    solid_tiles[3*COLS+9] = 1'b1;
                    solid_tiles[4*COLS+9] = 1'b1;
                    solid_tiles[5*COLS+9] = 1'b1;
                end
                solid_tiles[FLOOR+6 +: 6] = 6'b000000;
                solid_tiles[12*COLS+13 +: 2] = 2'b11;
                solid_tiles[7*COLS+13 +: 2] = 2'b11;
                mplat_present = 2'b01;
                mplat_home_x = {10'd0, 10'd490};
                mplat_home_y = {10'd0, 10'd352};
                mplat_max_x = mplat_home_x;
                mplat_max_y = mplat_home_y;
                mplat_w = {10'd0, 10'd32};
                lock_x = 10'd432;
                lock_y = 10'd224;
                // {Gold inside crack wall, Cyan inside mid-chasm wind laser, Red on inverted ceiling}
                star_x = {10'd560, 10'd304, 10'd240};
                star_y = {10'd424, 10'd368, PHASE2 ? 10'd116 : 10'd300};
                blue_wall_present = 2'b11;
                blue_wall_x = {10'd480, 10'd288};
                blue_wall_y = {10'd256, 10'd272};
                blue_wall_h = {10'd192, 10'd176};
                crack_col_x = 10'd544;
                crack_base = crack_column(17);
                crumb_present = 3'b001;
                crumb_x = {20'd0, 10'd320};
                crumb_y = {20'd0, 10'd416};
                saw_present = 2'b01;
                saw_home_x = {10'd0, 10'd156};
                saw_max_x = {10'd0, 10'd192};
                saw_home_y = {10'd0, 10'd112};
                saw_max_y = saw_home_y;
            end
            3'd5: begin
                // Magma Core: Climb stairs escaping lava, P1+P2 drop Boss shield, P3 reflects orb back at Boss.
                solid_tiles[FLOOR +: COLS] = 20'h00007;
                solid_tiles[13*COLS+3] = 1'b1;
                solid_tiles[12*COLS+4] = 1'b1;
                solid_tiles[11*COLS+5] = 1'b1;
                solid_tiles[10*COLS+6] = 1'b1;
                solid_tiles[9*COLS+7 +: 13] = 13'h1fff;
                solid_tiles[6*COLS+10 +: 2] = 2'b11;
                blue_wall_present = 2'b01;
                blue_wall_x = {10'd0, 10'd432};
                blue_wall_y = {10'd0, 10'd224};
                blue_wall_h = {10'd0, 10'd64};
                crumb_present = 3'b011;
                crumb_x = {10'd0, 10'd192, 10'd128};
                crumb_y = {10'd0, 10'd304, 10'd368};
                exit_y = arena_y;
                // {Gold far right under Boss fire, Cyan inside blue laser, Red high above upper shelf}
                star_x = {10'd596, 10'd448, 10'd352};
                star_y = {10'd266, 10'd264, 10'd82};
            end
            default: begin
            end
        endcase

        blue_wall_lethal = blue_wall_present;
        crack_present = !crack_broken && (|crack_base) ? 4'b1111 : 4'b0000;
        crack_x = {4{crack_col_x}};
        crack_y = {10'd416, 10'd384, 10'd352, 10'd320};
        // Static cap above each breakable wall removes jump-over shortcuts.
        for (row = 5; row < 10; row = row + 1) begin
            solid_tiles[row*COLS+15] = solid_tiles[row*COLS+15] | (level == 3'd1);
            solid_tiles[row*COLS+12] = solid_tiles[row*COLS+12] | (level == 3'd3);
            solid_tiles[row*COLS+17] = solid_tiles[row*COLS+17] |
                                       ((level == 3'd2) || (level == 3'd4));
        end
        for (row = 8; row < 14; row = row + 1)
            solid_tiles[row*COLS+10] = solid_tiles[row*COLS+10] |
                                      ((level == 3'd2) && !passage_open);
        for (row = 9; row < 14; row = row + 1) begin
            red_tiles[row*COLS+7]   = (level == 3'd3) && !color_open[0];
            cyan_tiles[row*COLS+10] = (level == 3'd3) && !color_open[1];
            gold_tiles[row*COLS+13] = (level == 3'd3) && !color_open[2];
        end
    end
endmodule

`default_nettype wire
