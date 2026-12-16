// Frame-driven campaign, hazards, shields, L5 shield-break parry Boss, and warp exit.
`timescale 1ns / 1ps
`default_nettype none

module game_rules #(
    parameter integer INTRO_FRAMES = 90
) (
    input wire clk, reset, frame_tick,
    input wire [2:0] stage_select,
    input wire start, retry, pause_request,
    input wire [9:0] p3_center_x,
    input wire [1:0] plates_pressed,
    input wire gate_occupied, lock_hit, crack_hit,
    input wire [2:0] exit_hit, color_hits, star_hits, arena_hits, boss_plates,
    input wire [2:0] death_now, jump_now,
    input wire [1:0] mplat_present, mplat_run,
    input wire [19:0] mplat_home_x, mplat_home_y, mplat_max_x, mplat_max_y,
    input wire [1:0] saw_present,
    input wire [19:0] saw_home_x, saw_home_y, saw_max_x, saw_max_y,
    input wire [2:0] crumb_present, crumb_occupied, crumb_blocked,
    input wire turret_present, turret_dir,
    input wire [9:0] turret_x, turret_y, arena_y,
    input wire [2:0] projectile_hit_p3,

    output reg [2:0] level,
    output wire [2:0] game_state,
    output reg [2:0] arrived, color_open, stars_taken,
    output reg crack_broken, locked, arena,
    output wire title, intro, playing, won, passage_open, reload_round, level_complete,
    output wire spike_warn, spike_up, demo_arena,
    output wire exit_open, world_running,
    output reg paused,
    output wire single_stage_mode, clear_jump_edges,
    output wire boss_shielded,
    output reg shot_reflected,
    output wire [2:0] projectile_parryable,
    output wire boss_flash_white,
    output wire [5:0] warp_progress,
    output reg warp_start,
    output wire [19:0] mplat_x, mplat_y, mplat_next_x, mplat_next_y, saw_x, saw_y,
    output wire [5:0] crumb_state,
    output wire [2:0] fire_block,
    output wire p3_shield_ready,
    output reg [6:0] p3_shield_cd,
    output reg [2:0] projectile_active,
    output wire [29:0] projectile_x, projectile_y,

    output reg [15:0] time_bcd,
    output reg [7:0] death_bcd,
    output reg [3:0] stars_total,
    output reg [9:0] lava_y, boss_x,
    output wire [9:0] fire_x, fire2_x,
    output reg [1:0] boss_hp,
    output wire fire_active, fire2_active,
    output reg [5:0] boss_fx_frames,
    output reg [3:0] shake_frames,
    output reg [5:0] audio_events,
    output reg crack_sfx,
    output reg shield_sfx,
    output reg shield_break_sfx,
    output reg parry_reflect_sfx
);
    localparam [2:0] TITLE = 3'd0, INTRO = 3'd1, PLAY = 3'd2, LOAD = 3'd3, WIN = 3'd4;
    localparam [7:0] INTRO_LAST = INTRO_FRAMES - 1;
    localparam [7:0] BOSS_VULN_WINDOW = 8'd180; // 3.0s @ 60Hz shield-down window
    localparam [9:0] BOSS_CENTER_Y = 10'd220;

    reg [2:0] state, selected_stage, last_switch;
    reg [7:0] intro_frame, boss_vuln_timer;
    reg [5:0] second_frame, warp_frames, win_guard;
    reg [2:0] hitstop_frames;
    reg [1:0] boss_flash_frames;
    reg warp_active, bridge_latched;
    reg [2:0] lava_frame, arena_arrived;
    reg boss_right, was_open, quick_frame;
    reg [2:0] shot_right;
    reg [6:0] shot_timer [0:2];
    reg [9:0] shot_x [0:2];
    reg [9:0] shot_y [0:2];

    wire [2:0] requested_stage = stage_select;
    wire invalid_or_title_sw = (requested_stage == 3'd0) || (requested_stage >= 3'd6);
    wire pause_edge = playing && pause_request;
    wire frame_running = !paused && !pause_edge && (hitstop_frames == 0);
    wire win_restart = won && (win_guard == 0) && start;
    wire enter_win = level_complete && ((level == 3'd5) || single_stage_mode);
    wire start_campaign = title && start && (requested_stage == 3'd0);
    wire switch_commit = (requested_stage != selected_stage) && (requested_stage == last_switch);
    wire bridge_stage = (level == 3'd1) || (level == 3'd3);
    wire plate_open = bridge_stage ? (plates_pressed[0] || bridge_latched) : (&plates_pressed);
    wire [2:0] new_stars = star_hits & ~stars_taken;
    wire [2:0] new_colors = color_hits & ~color_open & ~death_now;
    wire [2:0] exited = arrived | (exit_hit & ~death_now);
    wire all_arena = &(arena_arrived | (arena_hits & ~death_now));

    reg can_exit;
    always @* begin
        case (level)
            3'd1, 3'd2, 3'd4: can_exit = locked && crack_broken;
            3'd3:             can_exit = locked && crack_broken && (&color_open);
            3'd5:             can_exit = arena && (boss_hp == 0) && (boss_fx_frames == 0);
            default:          can_exit = 1'b0;
        endcase
    end

    wire broke_crack = !crack_broken && crack_hit && !death_now[2];
    wire boss_mode = (level == 3'd5) && arena && (boss_hp != 0);
    wire boss_plates_break = boss_plates[0] && boss_plates[1];
    assign boss_shielded = boss_mode && (boss_vuln_timer == 8'd0);

    wire [9:0] ref_dx = (shot_x[0] >= boss_x) ? (shot_x[0] - boss_x) : (boss_x - shot_x[0]);
    wire [9:0] ref_dy = (shot_y[0] >= BOSS_CENTER_Y) ? (shot_y[0] - BOSS_CENTER_Y) : (BOSS_CENTER_Y - shot_y[0]);
    wire boss_hit = boss_mode && (boss_fx_frames == 0) && projectile_active[0] &&
                    shot_reflected && (ref_dx <= 10'd22) && (ref_dy <= 10'd22);

    wire start_warp_now = exit_open && !warp_active && (&exited);
    wire retry_now = playing && !warp_active && !switch_commit && retry;
    // Riders and support tracks commit together on the last arrival tick.
    // The next-position path cannot depend on the movement death decision.
    wire world_step = world_running && !switch_commit;
    wire round_reset = switch_commit || reload_round || start_campaign || retry_now ||
                       win_restart || (level_complete && !enter_win);
    wire shield_shatter_now = world_step && boss_mode && (boss_fx_frames == 0) &&
                              (boss_vuln_timer == 8'd0) && boss_plates_break && !boss_hit;

    wire turret_mode = (level == 3'd3) && turret_present && color_open[1];
    wire [9:0] turret_muzzle_y = turret_y + 10'd8;
    wire [2:0] shot_enabled = {boss_mode && (boss_hp == 1), boss_mode, boss_mode || turret_mode};
    wire [9:0] boss_step = (boss_hp == 3) ? 10'd1 :
                          ((boss_hp == 1 && quick_frame) ? 10'd3 : 10'd2);
    wire [9:0] shot_step = turret_mode ? 10'd2 : boss_step;
    wire [6:0] low_interval = (boss_hp == 3) ? 7'd72 : ((boss_hp == 2) ? 7'd56 : 7'd42);
    wire [6:0] mid_interval = (boss_hp == 3) ? 7'd92 : ((boss_hp == 2) ? 7'd68 : 7'd50);
    wire [29:0] shot_origin_y = {arena_y - 10'd104, arena_y - 10'd36,
                                 turret_mode ? turret_muzzle_y : (arena_y - 10'd6)};
    wire turret_right = !turret_dir;
    wire [9:0] turret_origin_x = turret_right ? (turret_x + 10'd25) : (turret_x - 10'd6);
    wire [29:0] shot_origin_x = {boss_x, boss_x, turret_mode ? turret_origin_x : boss_x};
    wire [2:0] shot_origin_right = {(boss_x < 10'd444), (boss_x >= 10'd444),
                                    turret_mode ? turret_right : (boss_x <= p3_center_x)};

    assign demo_arena = (selected_stage == 3'd5);
    assign game_state = state;
    assign title = (state == TITLE);
    assign intro = (state == LOAD || state == INTRO);
    assign playing = (state == PLAY);
    assign won = (state == WIN);
    assign reload_round = (state == LOAD);
    assign passage_open = (level <= 3'd3) && (locked || plate_open || gate_occupied);
    assign spike_warn = 1'b0;
    assign spike_up = 1'b1;
    assign exit_open = playing && can_exit;
    assign world_running = playing && frame_running && !warp_active && !switch_commit;
    assign single_stage_mode = (selected_stage >= 3'd1) && (selected_stage <= 3'd5);
    assign clear_jump_edges = intro || enter_win || (won && win_guard != 0) || paused || pause_edge;
    assign boss_flash_white = boss_flash_frames != 0;
    // Only the low Boss orb turns purple-gold parryable while P1+P2 hold the Boss shield down.
    assign projectile_parryable = {2'b00, boss_mode && projectile_active[0] && !boss_shielded && !shot_reflected};
    assign warp_progress = warp_active ? (6'd48 - warp_frames) : 6'd0;
    assign level_complete = frame_tick && playing && frame_running && !switch_commit && warp_active && (warp_frames == 0);

    assign p3_shield_ready = (p3_shield_cd == 0);
    // Consume/reflect at most one projectile per frame. Parry ignores normal shield cooldown.
    wire [2:0] shield_touch = projectile_active & projectile_hit_p3;
    wire block_low = shield_touch[0] && !shot_reflected &&
                     (projectile_parryable[0] ? 1'b1 : p3_shield_ready);
    assign fire_block[0] = world_running && block_low;
    assign fire_block[1] = world_running && p3_shield_ready && !block_low && shield_touch[1];
    assign fire_block[2] = world_running && p3_shield_ready && !block_low && !shield_touch[1] && shield_touch[2];
    wire parry_now = fire_block[0] && projectile_parryable[0];
    wire shield_clang = |fire_block;
    wire normal_shield_block = (fire_block[0] && !projectile_parryable[0]) || fire_block[1] || fire_block[2];

    assign projectile_x = {shot_x[2], shot_x[1], shot_x[0]};
    assign projectile_y = {shot_y[2], shot_y[1], shot_y[0]};
    assign fire_x = shot_x[0];
    assign fire2_x = shot_x[1];
    assign fire_active = projectile_active[0];
    assign fire2_active = projectile_active[1];

    genvar track, tile;
    generate
        for (track = 0; track < 2; track = track + 1) begin : tracks
            game_hazard_track #(.STEP(10'd2)) platform (
                .clk(clk), .load(reset || (frame_tick && round_reset)), .frame_tick(frame_tick),
                .advance(world_step && mplat_present[track] && mplat_run[track]),
                .min_x(mplat_home_x[track*10 +: 10]), .min_y(mplat_home_y[track*10 +: 10]),
                .max_x(mplat_max_x[track*10 +: 10]), .max_y(mplat_max_y[track*10 +: 10]),
                .x(mplat_x[track*10 +: 10]), .y(mplat_y[track*10 +: 10]),
                .next_x(mplat_next_x[track*10 +: 10]), .next_y(mplat_next_y[track*10 +: 10])
            );
            game_hazard_track #(.STEP(10'd1)) saw (
                .clk(clk), .load(reset || (frame_tick && round_reset)), .frame_tick(frame_tick),
                .advance(world_step && saw_present[track]),
                .min_x(saw_home_x[track*10 +: 10]), .min_y(saw_home_y[track*10 +: 10]),
                .max_x(saw_max_x[track*10 +: 10]), .max_y(saw_max_y[track*10 +: 10]),
                .x(saw_x[track*10 +: 10]), .y(saw_y[track*10 +: 10]),
                .next_x(), .next_y()
            );
        end
        for (tile = 0; tile < 3; tile = tile + 1) begin : brittle_tiles
            reg [1:0] tile_state;
            reg [7:0] remaining;
            assign crumb_state[tile*2 +: 2] = tile_state;
            always @(posedge clk) begin
                if (reset || (frame_tick && round_reset)) begin
                    tile_state <= 0;
                    remaining <= 0;
                end else if (frame_tick && world_step && crumb_present[tile]) begin
                    case (tile_state)
                        2'd0: if (crumb_occupied[tile]) begin
                            tile_state <= 2'd1;
                            remaining <= 8'd36;
                        end
                        2'd1: if (remaining == 8'd1) begin
                            tile_state <= 2'd2;
                            remaining <= 8'd180;
                        end else
                            remaining <= remaining - 1'b1;
                        2'd2: if (remaining > 8'd1)
                            remaining <= remaining - 1'b1;
                        else if (!crumb_blocked[tile])
                            tile_state <= 0;
                        default: tile_state <= 0;
                    endcase
                end
            end
        end
    endgenerate

    function [1:0] count_ones;
        input [2:0] value;
        begin
            count_ones = {1'b0, value[0]} + {1'b0, value[1]} + {1'b0, value[2]};
        end
    endfunction

    function [7:0] increment_deaths;
        input [7:0] count;
        input [1:0] additions;
        reg [4:0] units;
        reg [3:0] remainder;
        begin
            units = {1'b0, count[3:0]} + {3'b0, additions};
            remainder = units - 5'd10;
            if (units < 5'd10)
                increment_deaths = {count[7:4], units[3:0]};
            else if (count[7:4] == 4'd9)
                increment_deaths = 8'h99;
            else
                increment_deaths = {count[7:4] + 4'd1, remainder};
        end
    endfunction

    function [15:0] increment_time;
        input [15:0] count;
        begin
            if (count == 16'h9959)
                increment_time = count;
            else if (count[3:0] != 4'd9)
                increment_time = count + 16'd1;
            else if (count[7:4] != 4'd5)
                increment_time = {count[15:8], count[7:4] + 4'd1, 4'd0};
            else if (count[11:8] != 4'd9)
                increment_time = {count[15:12], count[11:8] + 4'd1, 8'd0};
            else
                increment_time = {count[15:12] + 4'd1, 12'd0};
        end
    endfunction

    always @(posedge clk) begin
        if (reset || (frame_tick && round_reset)) begin
            paused <= 0;
            hitstop_frames <= 0;
            boss_flash_frames <= 0;
        end else if (frame_tick) begin
            if (pause_edge)
                paused <= !paused;
            if (!paused && !pause_edge) begin
                if (hitstop_frames != 0)
                    hitstop_frames <= hitstop_frames - 1'b1;
                else if (world_step && boss_hit)
                    hitstop_frames <= 3'd4;
                else if (world_step && parry_now)
                    hitstop_frames <= 3'd2;
                if (world_step && boss_hit)
                    boss_flash_frames <= 2'd2;
                else if (boss_flash_frames != 0)
                    boss_flash_frames <= boss_flash_frames - 1'b1;
            end
        end

        if (reset)
            win_guard <= 0;
        else if (frame_tick) begin
            if (enter_win)
                win_guard <= 6'd45;
            else if (won && win_guard != 0)
                win_guard <= win_guard - 1'b1;
        end
    end

    always @(posedge clk) begin
        audio_events <= 0;
        warp_start <= 0;
        crack_sfx <= 0;
        shield_sfx <= 0;
        shield_break_sfx <= 0;
        parry_reflect_sfx <= 0;
        if (reset) begin
            state <= TITLE;
            level <= 3'd1;
            selected_stage <= 0;
            last_switch <= 0;
            intro_frame <= 0;
            second_frame <= 0;
            time_bcd <= 0;
            death_bcd <= 0;
            stars_total <= 0;
        end else if (frame_tick) begin
            last_switch <= requested_stage;
            if (switch_commit || start_campaign) begin
                selected_stage <= requested_stage;
                level <= invalid_or_title_sw ? 3'd1 : requested_stage;
                state <= (switch_commit && invalid_or_title_sw) ? TITLE : LOAD;
                second_frame <= 0;
                time_bcd <= 0;
                death_bcd <= 0;
                stars_total <= 0;
            end else begin
                case (state)
                    LOAD: begin
                        intro_frame <= 0;
                        state <= (INTRO_FRAMES == 0) ? PLAY : INTRO;
                    end
                    INTRO: begin
                        if (intro_frame == INTRO_LAST)
                            state <= PLAY;
                        else
                            intro_frame <= intro_frame + 1'b1;
                    end
                    PLAY: begin
                        if (level_complete) begin
                            if (enter_win) begin
                                state <= WIN;
                                audio_events[5] <= 1;
                            end else begin
                                level <= level + 1'b1;
                                state <= LOAD;
                            end
                        end else if (retry_now) begin
                            state <= LOAD;
                            stars_total <= stars_total - {2'b0, count_ones(stars_taken)};
                        end
                    end
                    WIN: begin
                        if (win_restart) begin
                            state <= single_stage_mode ? LOAD : TITLE;
                            if (!single_stage_mode)
                                level <= 3'd1;
                            second_frame <= 0;
                            time_bcd <= 0;
                            death_bcd <= 0;
                            stars_total <= 0;
                        end
                    end
                    default: state <= TITLE;
                endcase
            end

            if (world_step && !start_warp_now && !retry_now) begin
                if (second_frame == 6'd59) begin
                    second_frame <= 0;
                    time_bcd <= increment_time(time_bcd);
                end else
                    second_frame <= second_frame + 1'b1;

                stars_total <= stars_total + {2'b0, count_ones(new_stars)};
                if (|death_now)
                    death_bcd <= increment_deaths(death_bcd, count_ones(death_now));
                audio_events[0] <= |jump_now;
                audio_events[1] <= |new_stars;
                audio_events[2] <= (passage_open && !was_open) || (|new_colors) ||
                                   broke_crack ||
                                   (lock_hit && !locked && ((level == 3'd4) || passage_open)) || shield_clang;
                audio_events[3] <= boss_hit;
                audio_events[4] <= |death_now;
                crack_sfx         <= broke_crack;
                shield_sfx        <= shield_clang;
                shield_break_sfx  <= shield_shatter_now;
                parry_reflect_sfx <= parry_now;
            end

            if (world_running && !switch_commit && start_warp_now)
                warp_start <= 1;
        end
    end

    integer lane;
    always @(posedge clk) begin
        if (reset || (frame_tick && round_reset)) begin
            arrived <= 0;
            color_open <= 0;
            stars_taken <= 0;
            crack_broken <= 0;
            locked <= 0;
            bridge_latched <= 0;
            was_open <= 0;
            warp_active <= 0;
            warp_frames <= 0;
            arena <= !reset && reload_round && demo_arena;
            arena_arrived <= 0;
            lava_y <= (!reset && reload_round && demo_arena) ? 10'd304 : 10'd480;
            lava_frame <= 0;
            boss_x <= 10'd464;
            boss_right <= 1;
            boss_hp <= 2'd3;
            boss_vuln_timer <= 8'd0;
            shot_reflected <= 1'b0;
            projectile_active <= 0;
            shot_right <= 0;
            shot_timer[0] <= 7'd60;
            shot_timer[1] <= 7'd30;
            shot_timer[2] <= 7'd38;
            for (lane = 0; lane < 3; lane = lane + 1) begin
                shot_x[lane] <= 0;
                shot_y[lane] <= 0;
            end
            quick_frame <= 0;
            boss_fx_frames <= 0;
            shake_frames <= 0;
            p3_shield_cd <= 0;
        end else if (frame_tick && playing && frame_running && !switch_commit) begin
            if (warp_active) begin
                if (warp_frames != 0)
                    warp_frames <= warp_frames - 1'b1;
                else
                    warp_active <= 0;
            end else begin
                if (can_exit)
                    arrived <= exited;
                if (start_warp_now) begin
                    warp_active <= 1;
                    warp_frames <= 6'd47;
                end else begin
                    stars_taken <= stars_taken | new_stars;
                    color_open <= color_open | new_colors;
                    if (broke_crack)
                        crack_broken <= 1;
                    if (((level == 3'd4) || passage_open) && lock_hit)
                        locked <= 1;
                    if (bridge_stage && plates_pressed[0])
                        bridge_latched <= 1;
                    was_open <= passage_open;
                    if (p3_shield_cd != 0)
                        p3_shield_cd <= p3_shield_cd - 1'b1;
                    else if (normal_shield_block)
                        p3_shield_cd <= 7'd90;
                    if (|death_now)
                        shake_frames <= 4'd10;
                    else if (shield_clang || shield_shatter_now)
                        shake_frames <= 4'd6;
                    else if (shake_frames != 0)
                        shake_frames <= shake_frames - 1'b1;
                    if (level == 3'd5) begin
                        arena_arrived <= arena_arrived | (arena_hits & ~death_now);
                        if (all_arena)
                            arena <= 1;
                        lava_frame <= (lava_frame == 3'd4) ? 3'd0 : lava_frame + 1'b1;
                        if (lava_frame == 3'd4 && lava_y > (arena ? 10'd292 : 10'd304))
                            lava_y <= lava_y - 1'b1;
                        if (boss_fx_frames != 0)
                            boss_fx_frames <= boss_fx_frames - 1'b1;
                        if (arena && boss_hp != 0) begin
                            if (boss_hit) begin
                                boss_hp <= boss_hp - 2'd1;
                                boss_vuln_timer <= 8'd0;
                                shot_reflected <= 1'b0;
                                boss_fx_frames <= (boss_hp == 2'd1) ? 6'd45 : 6'd20;
                                shake_frames <= 4'd14;
                            end else begin
                                if (boss_fx_frames == 0) begin
                                    if (boss_plates_break)
                                        boss_vuln_timer <= BOSS_VULN_WINDOW;
                                    else if (boss_vuln_timer != 8'd0)
                                        boss_vuln_timer <= boss_vuln_timer - 1'b1;
                                end
                                quick_frame <= !quick_frame;
                                if (boss_right && boss_x >= 10'd558 - boss_step) begin
                                    boss_x <= 10'd558;
                                    boss_right <= 0;
                                end else if (!boss_right && boss_x <= 10'd354 + boss_step) begin
                                    boss_x <= 10'd354;
                                    boss_right <= 1;
                                end else
                                    boss_x <= boss_right ? boss_x + boss_step : boss_x - boss_step;
                            end
                        end
                    end

                    for (lane = 0; lane < 3; lane = lane + 1) begin
                        if (boss_hit) begin
                            projectile_active[lane] <= 0;
                            if (boss_hp == 3)
                                shot_timer[lane] <= (lane == 0) ? 7'd48 : ((lane == 1) ? 7'd25 : 7'd38);
                            else
                                shot_timer[lane] <= (lane == 0) ? 7'd34 : ((lane == 1) ? 7'd20 : 7'd30);
                        end else if (!shot_enabled[lane]) begin
                            projectile_active[lane] <= 0;
                            if (lane == 0)
                                shot_reflected <= 1'b0;
                            shot_timer[lane] <= (lane == 0) ? 7'd60 : ((lane == 1) ? 7'd30 : 7'd38);
                        end else begin
                            if (lane == 0 && shield_shatter_now && !projectile_active[0] && (shot_timer[0] > 7'd18))
                                shot_timer[0] <= 7'd18;
                            else if (shot_timer[lane] != 0)
                                shot_timer[lane] <= shot_timer[lane] - 1'b1;

                            if (projectile_active[lane]) begin
                                if (lane == 0 && shot_reflected) begin
                                    // Reflected golden orb rockets straight back to Boss center (boss_x, 220).
                                    if (shot_x[0] + 10'd4 <= boss_x)
                                        shot_x[0] <= shot_x[0] + 10'd4;
                                    else if (shot_x[0] >= boss_x + 10'd4)
                                        shot_x[0] <= shot_x[0] - 10'd4;
                                    else
                                        shot_x[0] <= boss_x;
                                    if (shot_y[0] + 10'd3 <= BOSS_CENTER_Y)
                                        shot_y[0] <= shot_y[0] + 10'd3;
                                    else if (shot_y[0] >= BOSS_CENTER_Y + 10'd3)
                                        shot_y[0] <= shot_y[0] - 10'd3;
                                    else
                                        shot_y[0] <= BOSS_CENTER_Y;
                                end else if (lane == 0 && parry_now) begin
                                    shot_reflected <= 1'b1;
                                    shot_y[0] <= (shot_y[0] >= 10'd4) ? (shot_y[0] - 10'd4) : 10'd0;
                                end else if (fire_block[lane] ||
                                    (shot_right[lane] ? (shot_x[lane] >= 10'd630) :
                                     (shot_x[lane] <= (turret_mode ? 10'd256 : 10'd228)))) begin
                                    projectile_active[lane] <= 0;
                                    if (lane == 0)
                                        shot_reflected <= 1'b0;
                                end else begin
                                    shot_x[lane] <= shot_right[lane] ? shot_x[lane] + shot_step :
                                                                       shot_x[lane] - shot_step;
                                end
                            end else if (shot_timer[lane] == 0) begin
                                projectile_active[lane] <= 1;
                                if (lane == 0)
                                    shot_reflected <= 1'b0;
                                shot_timer[lane] <= (lane == 0) ? (turret_mode ? 7'd88 : low_interval) :
                                                     ((lane == 1) ? mid_interval : 7'd62);
                                shot_x[lane] <= shot_origin_x[lane*10 +: 10];
                                shot_y[lane] <= shot_origin_y[lane*10 +: 10];
                                shot_right[lane] <= shot_origin_right[lane];
                            end
                        end
                    end
                end
            end
        end
    end
endmodule

// Low and high endpoints are inclusive. At a stopped track, next equals current
// so riders use exactly the displacement that the track will commit this frame.

`default_nettype wire
