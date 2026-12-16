// Pixel-domain connections between input, hero skills, traps, campaign, audio and VGA (v5.1).
`timescale 1ns / 1ps
`default_nettype none

module game_core #(
    parameter integer DEBOUNCE_CYCLES = 201600,
    parameter integer INTRO_FRAMES = 90,
    parameter PHASE2 = 1
) (
    input wire clk, reset, frame_tick,
    input wire [7:0] byte_data,
    input wire byte_valid, byte_error,
    input wire [2:0] pad_n, stage_select,
    input wire bgm_mute_sw,
`ifdef GAME_ETH_PREVIEW
    input wire [11:0] pc_keys_down, pc_keys_pressed,
`endif
    input wire [9:0] pixel_x, pixel_y,
    input wire active_video,
    output wire [11:0] rgb,
    output wire [15:0] time_bcd,
    output wire [7:0] death_bcd,
    output wire [15:0] audio_events,
    output wire bgm_play,
    output wire bgm_boss,
    output wire [1:0] bgm_boss_hp,
    output wire [2:0] level, stars_taken, player_active,
    output wire paused, bgm_muted, boss_shielded, shot_reflected
);
    localparam [9:0] WIDTH = 10'd20, HEIGHT = 10'd24;
    localparam [9:0] GATE_LEFT = 10'd320, GATE_RIGHT = 10'd352;
    localparam [9:0] GATE_TOP = 10'd256, GATE_BOTTOM = 10'd448;
    localparam [29:0] COLOR_X = {10'd416, 10'd320, 10'd224};

    wire [2:0] move_left, move_right, jump_pending, jump_held;
    wire title, intro, playing, won, passage_open, reload_round, level_complete;
    wire [299:0] solid_tiles, blue_tiles, crack_tiles, red_tiles, cyan_tiles, gold_tiles;
    wire [29:0] spawn_x, player_x, player_y, star_x, star_y, boss_plate_x, boss_plate_y;
    wire [9:0] spawn_y, plate_a_x, plate_a_y, plate_b_x, plate_b_y, lock_x, lock_y, exit_x, exit_y;
    wire [9:0] spring_x, spring_y, portal_a_x, portal_a_y, portal_b_x, portal_b_y;
    wire [3:0] spike_present, crack_present;
    wire [39:0] spike_x, spike_y, crack_x, crack_y;
    wire [9:0] crack_col_x, crack_top_y, crack_bot_y;
    wire [1:0] blue_wall_present, blue_wall_lethal;
    wire [19:0] blue_wall_x, blue_wall_y, blue_wall_h;
    wire [9:0] lava_y, arena_y, boss_x;
    wire [9:0] bridge_x, bridge_y, bridge_w, turret_x, turret_y;
    wire [1:0] mplat_present, mplat_switch, saw_present, blue_wall_jammed;
    wire [19:0] mplat_home_x, mplat_home_y, mplat_max_x, mplat_max_y, mplat_w;
    wire [19:0] mplat_x, mplat_y, mplat_next_x, mplat_next_y;
    reg  [1:0]  step_mplat_present;
    reg  [19:0] step_mplat_w, step_mplat_next_x, step_mplat_next_y;
    always @(posedge clk) begin
        if (reset) begin
            step_mplat_present <= 2'b00;
            step_mplat_w       <= 20'd0;
            step_mplat_next_x  <= 20'd0;
            step_mplat_next_y  <= 20'd0;
        end else begin
            step_mplat_present <= mplat_present;
            step_mplat_w       <= mplat_w;
            step_mplat_next_x  <= mplat_next_x;
            step_mplat_next_y  <= mplat_next_y;
        end
    end
    wire [19:0] saw_home_x, saw_home_y, saw_max_x, saw_max_y, saw_x, saw_y;
    wire [2:0] crumb_present, crumb_occupied, crumb_blocked, crumb_solid;
    wire [29:0] crumb_x, crumb_y, projectile_x, projectile_y;
    wire [5:0] crumb_state, warp_progress, rule_audio_events;
    wire [2:0] projectile_active, projectile_hit_p3, fire_block, participating;
    wire turret_present, turret_dir, p3_shield_ready, exit_open, warp_start, world_running;
    wire retry_pending, mute_pending, pause_pending, clear_jump_edges;
    wire crack_sfx, shield_sfx, shield_break_sfx, parry_reflect_sfx;
    wire [2:0] projectile_parryable;
    wire single_stage_mode, boss_flash_white;
    wire [17:0] player_velocity_y;
    wire spring_present = (level == 3'd1);
    wire [9:0] p3_center_x = player_x[29:20] + 10'd10;
    wire [6:0] p3_shield_cd;
    reg soft_mute, prev_djump, prev_emp, djump_sfx, spring_sfx, emp_sfx;
    wire door_sfx = rule_audio_events[2] && !crack_sfx && !shield_sfx;
    wire [2:0] grounded, dead, invulnerable, death_now, jump_now;
    wire [2:0] plate_a_hit, gate_hit, lock_hit, exit_hit, crack_contact;
    wire [2:0] arrived, color_open, color_hits, star_hits, arena_hits, boss_plates;
    wire plate_b_present, heavy_hit, crack_broken, locked, arena, demo_arena;
    assign participating = ~(dead | arrived);
    assign player_active = move_left | move_right | jump_held;
    wire temple_advanced = (PHASE2 != 0) && (level == 3'd2);
    wire sky_advanced = (PHASE2 != 0) && (level == 3'd4);
    reg [9:0] box_x;
    wire [2:0] push_left, push_right, block_box_left, block_box_right;
    wire [2:0] flipped, upper_switch_used;
    wire box_on_socket = temple_advanced && (box_x == 10'd192);
    wire [1:0] plates_pressed = {plate_b_present && heavy_hit,
                                temple_advanced ? box_on_socket : plate_a_hit[0]};

    // A box moves if any pair of the three players pushes it in one direction.
    function two_or_more;
        input [2:0] bits;
        two_or_more = (bits[0] && bits[1]) || (bits[0] && bits[2]) || (bits[1] && bits[2]);
    endfunction

    wire box_moving_r = two_or_more(push_right) && !(|block_box_right) && (box_x < 10'd192);
    wire box_moving_l = two_or_more(push_left) && !(|block_box_left) && (box_x > 10'd128);
    wire box_straining = !box_on_socket && ((|push_right) || (|push_left)) && !box_moving_r && !box_moving_l;
    wire [1:0] box_push_state = box_on_socket ? 2'd3 :
                                ((box_moving_r || box_moving_l) ? 2'd2 :
                                (box_straining ? 2'd1 : 2'd0));

    always @(posedge clk) begin
        if (reset || (frame_tick && (reload_round || !temple_advanced)))
            box_x <= 10'd164;
        else if (frame_tick && world_running) begin
            if (box_moving_r)
                box_x <= box_x + 10'd2;
            else if (box_moving_l)
                box_x <= box_x - 10'd2;
        end
    end

    wire [1:0] boss_hp;
    assign audio_events = {
        shield_break_sfx,     // 15: BOSS SHIELD SHATTER (harmonic arpeggio)
        1'b0,                 // 14: unused
        1'b0,                 // 13: unused
        parry_reflect_sfx,    // 12: P3 PARRY REFLECT (bright deflect chime)
        warp_start,           // 11: WARP
        rule_audio_events[5], // 10: WIN
        rule_audio_events[4], //  9: DEATH
        rule_audio_events[3], //  8: BOSS_HIT
        shield_sfx,           //  7: SHIELD
        crack_sfx,            //  6: CRACK
        door_sfx,             //  5: DOOR / LOCK / BRIDGE
        rule_audio_events[1], //  4: STAR
        emp_sfx,              //  3: EMP JAM
        spring_sfx,           //  2: SPRING
        djump_sfx,            //  1: P1 DOUBLE JUMP
        rule_audio_events[0]  //  0: JUMP
    };
    assign bgm_muted   = bgm_mute_sw ^ soft_mute;
    assign bgm_play    = playing && (warp_progress == 0) && !paused && !bgm_muted;
    assign bgm_boss    = (level == 3'd5) && arena && (boss_hp != 2'd0);
    assign bgm_boss_hp = boss_hp;
    wire [2:0] game_state;
    wire [3:0] stars_total, shake_frames;
    wire [5:0] boss_fx_frames;
    wire [14:0] death_age;
    wire [2:0] spring_now, portal_flash, double_jump_fx, glide_fx;
    reg [2:0] spring_frames;
    reg [3:0] p3_block_timer;
    reg [9:0] p3_block_x, p3_block_y;
    wire p3_shield_fx = (p3_block_timer != 0);

    always @(posedge clk) begin
        if (reset || (frame_tick && reload_round)) begin
            p3_block_timer <= 0;
            p3_block_x <= 0;
            p3_block_y <= 0;
        end else if (frame_tick && world_running) begin
            if (|fire_block) begin
                p3_block_timer <= 4'd14;
                p3_block_x <= fire_block[0] ? projectile_x[9:0] :
                              fire_block[1] ? projectile_x[19:10] : projectile_x[29:20];
                p3_block_y <= fire_block[0] ? projectile_y[9:0] :
                              fire_block[1] ? projectile_y[19:10] : projectile_y[29:20];
            end else if (p3_block_timer != 0) begin
                p3_block_timer <= p3_block_timer - 1'b1;
            end
        end
    end

    // BCD counters also drive the board display. The renderer takes binary values.
    function [7:0] bcd_to_binary;
        input [7:0] value;
        begin
            bcd_to_binary = {1'b0, value[7:4], 3'b0} + {3'b0, value[7:4], 1'b0} +
                            {4'b0, value[3:0]};
        end
    endfunction

    function overlaps_x;
        input [9:0] left, marker_left, marker_right;
        begin
            overlaps_x = (left < marker_right) && (left + WIDTH > marker_left);
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            soft_mute <= 1'b0;
            prev_djump <= 1'b0;
            prev_emp <= 1'b0;
            djump_sfx <= 1'b0;
            spring_sfx <= 1'b0;
            emp_sfx <= 1'b0;
        end else begin
            djump_sfx  <= world_running && double_jump_fx[0] && !prev_djump;
            prev_djump <= reload_round ? 1'b0 : double_jump_fx[0];
            spring_sfx <= frame_tick && world_running && (|spring_now);
            emp_sfx    <= frame_tick && world_running && (|blue_wall_jammed) && !prev_emp;
            if (frame_tick) begin
                prev_emp <= reload_round ? 1'b0 : (|blue_wall_jammed);
                if (mute_pending)
                    soft_mute <= ~soft_mute;
            end
        end
    end

    // 1. Decode controls and hold jump presses until the next frame.
    player_input #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) controls (
        .clk(clk), .reset(reset),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error),
        .pad_n(pad_n), .frame_tick(frame_tick), .clear_jumps(clear_jump_edges),
`ifdef GAME_ETH_PREVIEW
        .pc_keys_down(pc_keys_down), .pc_keys_pressed(pc_keys_pressed),
`endif
        .key_down(), .move_left(move_left), .move_right(move_right),
        .jump_pending(jump_pending), .jump_held(jump_held),
        .retry_pending(retry_pending), .mute_pending(mute_pending), .pause_pending(pause_pending),
        .p3_aim_vertical()
    );

    // 2. Advance room rules and the campaign on frame_tick.
    game_rules #(.INTRO_FRAMES(INTRO_FRAMES)) rules (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .stage_select(stage_select),
        .start(|jump_pending), .retry(retry_pending), .pause_request(pause_pending),
        .p3_center_x(p3_center_x),
        .plates_pressed(plates_pressed), .gate_occupied(|gate_hit),
        .paused(paused), .single_stage_mode(single_stage_mode), .clear_jump_edges(clear_jump_edges),
        .boss_shielded(boss_shielded), .shot_reflected(shot_reflected),
        .projectile_parryable(projectile_parryable), .boss_flash_white(boss_flash_white),
        .lock_hit(|lock_hit), .crack_hit(crack_contact[2]), .exit_hit(exit_hit),
        .color_hits(color_hits), .star_hits(star_hits), .arena_hits(arena_hits),
        .boss_plates(boss_plates), .death_now(death_now), .jump_now(jump_now),
        .projectile_hit_p3(projectile_hit_p3), .fire_block(fire_block),
        .projectile_active(projectile_active), .projectile_x(projectile_x), .projectile_y(projectile_y),
        .arena_y(arena_y),
        .mplat_present(mplat_present), .mplat_run(~mplat_switch | {2{passage_open}}),
        .mplat_home_x(mplat_home_x), .mplat_home_y(mplat_home_y),
        .mplat_max_x(mplat_max_x), .mplat_max_y(mplat_max_y),
        .mplat_x(mplat_x), .mplat_y(mplat_y), .mplat_next_x(mplat_next_x), .mplat_next_y(mplat_next_y),
        .saw_present(saw_present), .saw_home_x(saw_home_x), .saw_home_y(saw_home_y),
        .saw_max_x(saw_max_x), .saw_max_y(saw_max_y), .saw_x(saw_x), .saw_y(saw_y),
        .crumb_present(crumb_present), .crumb_occupied(crumb_occupied),
        .crumb_blocked(crumb_blocked), .crumb_state(crumb_state),
        .turret_present(turret_present), .turret_dir(turret_dir), .turret_x(turret_x), .turret_y(turret_y),
        .p3_shield_ready(p3_shield_ready), .p3_shield_cd(p3_shield_cd),
        .exit_open(exit_open), .warp_progress(warp_progress), .warp_start(warp_start),
        .world_running(world_running),
        .level(level), .game_state(game_state), .arrived(arrived), .color_open(color_open), .stars_taken(stars_taken),
        .crack_broken(crack_broken), .locked(locked), .arena(arena), .demo_arena(demo_arena),
        .title(title), .intro(intro), .playing(playing), .won(won), .passage_open(passage_open),
        .reload_round(reload_round), .level_complete(level_complete),
        .spike_warn(), .spike_up(), .time_bcd(time_bcd), .death_bcd(death_bcd),
        .stars_total(stars_total), .lava_y(lava_y), .boss_x(boss_x),
        .fire_x(), .fire2_x(), .boss_hp(boss_hp),
        .fire_active(), .fire2_active(),
        .boss_fx_frames(boss_fx_frames), .shake_frames(shake_frames), .audio_events(rule_audio_events),
        .crack_sfx(crack_sfx), .shield_sfx(shield_sfx),
        .shield_break_sfx(shield_break_sfx), .parry_reflect_sfx(parry_reflect_sfx)
    );

    // 3. Select the map and the fixed positions of each room.
    level_map #(.PHASE2(PHASE2)) map (
        .level(level), .passage_open(passage_open), .crack_broken(crack_broken),
        .stars_taken(stars_taken), .color_open(color_open), .solid_tiles(solid_tiles),
        .blue_tiles(blue_tiles), .crack_tiles(crack_tiles), .red_tiles(red_tiles),
        .cyan_tiles(cyan_tiles), .gold_tiles(gold_tiles),
        .spawn_x(spawn_x), .spawn_y(spawn_y),
        .plate_a_x(plate_a_x), .plate_a_y(plate_a_y), .plate_b_x(plate_b_x),
        .plate_b_y(plate_b_y), .plate_b_present(plate_b_present),
        .lock_x(lock_x), .lock_y(lock_y), .exit_x(exit_x), .exit_y(exit_y),
        .star_x(star_x), .star_y(star_y),
        .spring_x(spring_x), .spring_y(spring_y),
        .spike_present(spike_present), .spike_x(spike_x), .spike_y(spike_y),
        .blue_wall_present(blue_wall_present), .blue_wall_lethal(blue_wall_lethal),
        .blue_wall_x(blue_wall_x), .blue_wall_y(blue_wall_y), .blue_wall_h(blue_wall_h),
        .crack_present(crack_present), .crack_x(crack_x), .crack_y(crack_y),
        .crack_col_x(crack_col_x), .crack_top_y(crack_top_y), .crack_bot_y(crack_bot_y),
        .portal_a_x(portal_a_x), .portal_a_y(portal_a_y), .portal_b_x(portal_b_x),
        .portal_b_y(portal_b_y), .boss_plate_x(boss_plate_x), .boss_plate_y(boss_plate_y), .arena_y(arena_y),
        .bridge_x(bridge_x), .bridge_y(bridge_y), .bridge_w(bridge_w),
        .mplat_present(mplat_present), .mplat_switch(mplat_switch), .mplat_w(mplat_w),
        .mplat_home_x(mplat_home_x), .mplat_home_y(mplat_home_y),
        .mplat_max_x(mplat_max_x), .mplat_max_y(mplat_max_y),
        .saw_present(saw_present), .saw_home_x(saw_home_x), .saw_home_y(saw_home_y),
        .saw_max_x(saw_max_x), .saw_max_y(saw_max_y),
        .crumb_present(crumb_present), .crumb_x(crumb_x), .crumb_y(crumb_y),
        .turret_present(turret_present), .turret_dir(turret_dir), .turret_x(turret_x), .turret_y(turret_y)
    );

    // 4. Register geometry before the three instances of player_move use it.
    reg [2:0]  step_crumb_solid;
    reg [29:0] step_crumb_x, step_crumb_y;
    reg        step_spring_present;
    always @(posedge clk) begin
        if (reset) begin
            step_crumb_solid    <= 3'd0;
            step_crumb_x        <= 30'd0;
            step_crumb_y        <= 30'd0;
            step_spring_present <= 1'b0;
        end else begin
            step_crumb_solid    <= crumb_solid;
            step_crumb_x        <= crumb_x;
            step_crumb_y        <= crumb_y;
            step_spring_present <= spring_present;
        end
    end

    assign heavy_hit = grounded[2] && participating[2] &&
                       (player_y[29:20] + HEIGHT == plate_b_y) &&
                       (player_x[29:20] + 10'd10 >= plate_b_x) &&
                       (player_x[29:20] + 10'd10 < plate_b_x + 10'd32);

    wire [9:0] p2_center = player_x[19:10] + 10'd10;
    wire [9:0] p2_y = player_y[19:10];
    genvar laser, crumb, player, star, plate, who;
    generate
        for (laser = 0; laser < 2; laser = laser + 1) begin : emp
            wire [9:0] bx = blue_wall_x[laser*10 +: 10];
            wire [9:0] by = blue_wall_y[laser*10 +: 10];
            wire [9:0] bh = blue_wall_h[laser*10 +: 10];
            wire p2_nearby = participating[1] && (p2_center + 10'd16 >= bx) &&
                             (p2_center <= bx + 10'd48) && (p2_y < by + bh) && (p2_y + HEIGHT > by);
            assign blue_wall_jammed[laser] = blue_wall_present[laser] && blue_wall_lethal[laser] && p2_nearby;
        end
        for (crumb = 0; crumb < 3; crumb = crumb + 1) begin : crumble
            wire [9:0] cx = crumb_x[crumb*10 +: 10];
            wire [9:0] cy = crumb_y[crumb*10 +: 10];
            wire [2:0] on_top, inside_brick;
            for (who = 0; who < 3; who = who + 1) begin : candidates
                wire [9:0] y = player_y[who*10 +: 10];
                wire overlaps = participating[who] && overlaps_x(player_x[who*10 +: 10], cx, cx + 10'd32);
                assign on_top[who] = overlaps && grounded[who] &&
                    (flipped[who] ? (y == cy + 10'd16) : (y + HEIGHT == cy));
                assign inside_brick[who] = overlaps && (y < cy + 10'd16) && (y + HEIGHT > cy);
            end
            assign crumb_occupied[crumb] = |on_top;
            assign crumb_blocked[crumb] = |inside_brick;
            assign crumb_solid[crumb] = crumb_present[crumb] && (crumb_state[crumb*2 +: 2] != 2'd2);
        end
    endgenerate
    generate
        for (player = 0; player < 3; player = player + 1) begin : players
            wire [9:0] x = player_x[player*10 +: 10];
            wire [9:0] y = player_y[player*10 +: 10];
            wire [9:0] feet = y + HEIGHT;
            wire [9:0] center = x + 10'd10;
            wire [9:0] own_gate = COLOR_X[player*10 +: 10];
            localparam integer FIRST_OTHER = (player == 0) ? 1 : 0;
            localparam integer SECOND_OTHER = (player == 2) ? 1 : 2;
            wire standing = grounded[player] && participating[player];
            wire use_wind = sky_advanced && (player != 2) &&
                (center >= 10'd192) && (center < 10'd384) && (y >= 10'd128) && (y < 10'd448);
            reg reverse_gravity, reached_upper_switch;
            reg was_on_switch;
            wire lower_switch = (player == 0) && !reverse_gravity && standing && (feet == 10'd448) &&
                                (center >= 10'd12) && (center < 10'd40);
            wire upper_switch = reverse_gravity && standing && (y == 10'd96) &&
                                (center >= 10'd432) && (center < 10'd468);
            wire switch_contact = lower_switch || upper_switch;
            assign flipped[player] = sky_advanced && reverse_gravity;
            assign upper_switch_used[player] = reached_upper_switch;
            always @(posedge clk) begin
                if (reset || (frame_tick && (reload_round || !sky_advanced))) begin
                    reverse_gravity <= 0;
                    reached_upper_switch <= 0;
                    was_on_switch <= 0;
                end else if (frame_tick && world_running) begin
                    was_on_switch <= switch_contact;
                    if (death_now[player])
                        reverse_gravity <= 0;
                    else if (switch_contact && !was_on_switch) begin
                        reverse_gravity <= !reverse_gravity;
                        if (upper_switch)
                            reached_upper_switch <= 1;
                    end
                end
            end

            assign push_right[player] = standing && (feet == 10'd448) && move_right[player] &&
                (x + WIDTH <= box_x) && (x + WIDTH + 10'd5 >= box_x);
            assign push_left[player] = standing && (feet == 10'd448) && move_left[player] &&
                (x >= box_x + 10'd32) && (x <= box_x + 10'd37);
            assign block_box_right[player] = participating[player] && (y < 10'd448) && (feet > 10'd416) &&
                (x >= box_x + 10'd32) && (x < box_x + 10'd34);
            assign block_box_left[player] = participating[player] && (y < 10'd448) && (feet > 10'd416) &&
                (x + WIDTH <= box_x) && (x + WIDTH > box_x - 10'd2);

            wire [299:0] personal_tiles = solid_tiles | crack_tiles |
                                          ((player == 0) ? 300'b0 : red_tiles) |
                                          ((player == 1) ? 300'b0 : (blue_tiles | cyan_tiles)) |
                                          ((player == 2) ? 300'b0 : gold_tiles);

            // Sample gravity-ordered tiles on pixel clock to keep stage decode off movement path.
            wire [299:0] reversed_tiles;
            genvar map_row;
            for (map_row = 0; map_row < 15; map_row = map_row + 1) begin : gravity_rows
                assign reversed_tiles[map_row*20 +: 20] = personal_tiles[(14-map_row)*20 +: 20];
            end
            reg [299:0] step_tiles;
            always @(posedge clk)
                step_tiles <= flipped[player] ? reversed_tiles : personal_tiles;

            // Permanent steel spikes hit all three roles.
            wire [3:0] sk_hit;
            genvar sk;
            for (sk = 0; sk < 4; sk = sk + 1) begin : sk_checks
                wire [9:0] sx = spike_x[sk*10 +: 10];
                wire [9:0] sy = spike_y[sk*10 +: 10];
                assign sk_hit[sk] = spike_present[sk] && (y < sy) && (feet > sy - 10'd14) &&
                                    overlaps_x(x, sx, sx + 10'd32);
            end
            wire spike_hit = |sk_hit;

            // Lethal blue phase laser hit (P2 Phase Spirit immune!).
            wire [1:0] bw_hit;
            genvar bw;
            for (bw = 0; bw < 2; bw = bw + 1) begin : bw_checks
                wire [9:0] bx = blue_wall_x[bw*10 +: 10];
                wire [9:0] by = blue_wall_y[bw*10 +: 10];
                wire [9:0] bh = blue_wall_h[bw*10 +: 10];
                assign bw_hit[bw] = (player != 1) && !blue_wall_jammed[bw] && blue_wall_present[bw] && blue_wall_lethal[bw] &&
                                    (y < by + bh) && (feet > by) &&
                                    overlaps_x(x, bx, bx + 10'd32);
            end
            wire laser_hit = |bw_hit;

            wire lava_hit = (level == 3'd5) && (feet > lava_y);
            wire [1:0] saw_hit;
            genvar blade;
            for (blade = 0; blade < 2; blade = blade + 1) begin : saw_checks
                wire [9:0] sx = saw_x[blade*10 +: 10];
                wire [9:0] sy = saw_y[blade*10 +: 10];
                assign saw_hit[blade] = saw_present[blade] && overlaps_x(x, sx, sx + 10'd20) &&
                                        (y < sy + 10'd20) && (feet > sy);
            end

            wire [2:0] ball_hit;
            genvar shot;
            for (shot = 0; shot < 3; shot = shot + 1) begin : projectile_checks
                wire [9:0] bx = projectile_x[shot*10 +: 10];
                wire [9:0] by = projectile_y[shot*10 +: 10];
                wire contact = projectile_active[shot] && (x < bx + 10'd6) &&
                    (x + WIDTH + 10'd6 > bx) && (y < by + 10'd6) && (feet + 10'd6 > by);
                if (player == 2) begin : shield
                    assign projectile_hit_p3[shot] = contact && participating[2];
                end
                // Parryable low orbs (while Boss shield is down) and reflected orbs never kill heroes.
                assign ball_hit[shot] = contact && !fire_block[shot] &&
                                        !projectile_parryable[shot] && !((shot == 0) && shot_reflected);
            end

            // The lava checkpoint moves to an exposed stair if the lower spawn is submerged.
            wire [9:0] start_x = spawn_x[player*10 +: 10];
            reg [9:0] checkpoint_x, checkpoint_y;
            always @* begin
                checkpoint_x = start_x;
                checkpoint_y = spawn_y;
                if (level == 3'd5) begin
                    if (arena || demo_arena) begin
                        checkpoint_x = 10'd244 + player * 10'd28;
                        checkpoint_y = arena_y - HEIGHT;
                    end else if (!reload_round && (lava_y < 10'd451)) begin
                        if (lava_y >= 10'd419) begin
                            checkpoint_x = 10'd100;
                            checkpoint_y = 10'd392;
                        end else if (lava_y >= 10'd387) begin
                            checkpoint_x = 10'd132;
                            checkpoint_y = 10'd360;
                        end else if (lava_y >= 10'd355) begin
                            checkpoint_x = 10'd164;
                            checkpoint_y = 10'd328;
                        end else if (lava_y >= 10'd323) begin
                            checkpoint_x = 10'd196;
                            checkpoint_y = 10'd296;
                        end else begin
                            checkpoint_x = 10'd228;
                            checkpoint_y = arena_y - HEIGHT;
                        end
                    end
                end
            end

            assign plate_a_hit[player] = standing && (feet == plate_a_y) &&
                                         (center >= plate_a_x) && (center < plate_a_x + 10'd32);
            assign gate_hit[player] = (level == 3'd2) && participating[player] && (y < GATE_BOTTOM) && (feet > GATE_TOP) &&
                                      overlaps_x(x, GATE_LEFT, GATE_RIGHT);
            assign lock_hit[player] = participating[player] && (level != 3'd5) &&
                                      ((level != 3'd4) || ((player == 0) && upper_switch_used[0])) &&
                                      (y < lock_y) && (feet > lock_y - 10'd18) &&
                                      overlaps_x(x, lock_x + 10'd4, lock_x + 10'd28);
            assign exit_hit[player] = participating[player] && (y < exit_y) && (feet > exit_y - 10'd48) &&
                                      overlaps_x(x, exit_x, exit_x + 10'd64);
            assign color_hits[player] = (level == 3'd3) && participating[player] && (feet > 10'd288) &&
                                        (x >= own_gate + 10'd32);
            assign arena_hits[player] = standing && (feet == arena_y) && (center >= 10'd252);
            assign crack_contact[player] = (|crack_present) && !crack_broken && participating[player] &&
                                           (feet > crack_top_y) && (y < crack_bot_y) &&
                                           ((move_right[player] && (x + WIDTH + 10'd5 >= crack_col_x) && (x + WIDTH <= crack_col_x + 10'd2)) ||
                                            (move_left[player]  && (x >= crack_col_x + 10'd30) && (x <= crack_col_x + 10'd37)));

            player_move #(
                .DOUBLE_JUMP(player == 0),
                .WALK_SPEED((player == 0) ? 3 : 2), .WALK_HALF(player == 1),
                .JUMP_SPEED((player == 2) ? 7 : 8),
                .GLIDE(player == 1)
            ) movement (
                .clk(clk), .reset(reset), .frame_tick(frame_tick), .enable(world_running && !arrived[player]), .reload(reload_round),
                .spawn_x(checkpoint_x), .spawn_y(checkpoint_y),
                .move_left(move_left[player]), .move_right(move_right[player]),
                .jump(jump_pending[player]), .jump_held(jump_held[player]),
                .solid_tiles(step_tiles),
                .spring_enabled(step_spring_present), .portals_enabled((level == 3'd4) && locked && (player != 1)),
                .hazard(laser_hit || lava_hit || ((player != 2) && (|ball_hit)) || (|saw_hit)),
                .instant_death(spike_hit || ((player == 2) && (|ball_hit))),
                .inverted(flipped[player]),
                .wind_right(use_wind),
                .box_present(temple_advanced), .box_left(box_x),
                .head_present({2{!flipped[player]}} & {(temple_advanced || (SECOND_OTHER == 2)) && grounded[SECOND_OTHER] &&
                               participating[SECOND_OTHER] && !flipped[SECOND_OTHER],
                               (temple_advanced || (FIRST_OTHER == 2)) && grounded[FIRST_OTHER] &&
                               participating[FIRST_OTHER] && !flipped[FIRST_OTHER]}),
                .mplat_present(step_mplat_present), .mplat_x(mplat_x), .mplat_y(mplat_y), .mplat_w(step_mplat_w),
                .mplat_next_x(step_mplat_next_x), .mplat_next_y(step_mplat_next_y),
                .crumb_present(step_crumb_solid), .crumb_x(step_crumb_x), .crumb_y(step_crumb_y),
                .head_x({player_x[SECOND_OTHER*10 +: 10], player_x[FIRST_OTHER*10 +: 10]}),
                .head_y({player_y[SECOND_OTHER*10 +: 10], player_y[FIRST_OTHER*10 +: 10]}),
                .spring_x(spring_x), .spring_y(spring_y),
                .portal_a_x(portal_a_x), .portal_a_y(portal_a_y), .portal_b_x(portal_b_x), .portal_b_y(portal_b_y),
                .x(player_x[player*10 +: 10]), .y(player_y[player*10 +: 10]),
                .velocity_y(player_velocity_y[player*6 +: 6]), .grounded(grounded[player]), .dead(dead[player]),
                .invulnerable(invulnerable[player]), .death_now(death_now[player]), .jump_now(jump_now[player]),
                .death_frames(death_age[player*5 +: 5]), .spring_now(spring_now[player]),
                .portal_flash(portal_flash[player]), .double_jump_fx(double_jump_fx[player]),
                .glide_fx(glide_fx[player])
            );
        end

        // Role-exclusive three-color stars: 0=Red(P1 only), 1=Cyan(P2 only), 2=Gold(P3 only).
        for (star = 0; star < 3; star = star + 1) begin : collectibles
            wire [9:0] sx = star_x[star*10 +: 10];
            wire [9:0] sy = star_y[star*10 +: 10];
            wire [9:0] x  = player_x[star*10 +: 10];
            wire [9:0] y  = player_y[star*10 +: 10];
            assign star_hits[star] = participating[star] && !death_now[star] &&
                                     overlaps_x(x, sx - 10'd8, sx + 10'd8) &&
                                     (y < sy + 10'd8) && (y + HEIGHT > sy - 10'd8);
        end

        for (plate = 0; plate < 3; plate = plate + 1) begin : arena_plates
            wire [9:0] px = boss_plate_x[plate*10 +: 10];
            wire [9:0] py = boss_plate_y[plate*10 +: 10];
            wire [9:0] center = player_x[plate*10 +: 10] + 10'd10;
            assign boss_plates[plate] = arena && grounded[plate] && participating[plate] &&
                !death_now[plate] && (player_y[plate*10 +: 10] + HEIGHT == py) &&
                (center >= px) && (center < px + 10'd32);
        end
    endgenerate

    // Adapter to game_draw (with 1-pixel-clock register barrier for WNS).
    wire tutorial = (level == 3'd1);
    wire temple = (level == 3'd2);
    wire maze = (level == 3'd3);
    wire sky_city = (level == 3'd4);
    wire lava_stage = (level == 3'd5);
    wire mechanical_gate = temple;
    wire [7:0] minutes_binary = bcd_to_binary(time_bcd[15:8]);
    wire [7:0] seconds_binary = bcd_to_binary(time_bcd[7:0]);
    wire elapsed_over_limit = (minutes_binary > 8'd59);
    wire [5:0] elapsed_min = elapsed_over_limit ? 6'd59 : minutes_binary[5:0];
    wire [5:0] elapsed_sec = elapsed_over_limit ? 6'd59 : seconds_binary[5:0];
    wire draw_passage_open = (mechanical_gate || tutorial || maze) ? passage_open :
                             sky_city ? (locked && crack_broken) :
                             (arena && boss_hp == 0);

    always @(posedge clk) begin
        if (reset || (frame_tick && reload_round))
            spring_frames <= 0;
        else if (frame_tick && world_running) begin
            if (|spring_now)
                spring_frames <= 3'd5;
            else if (spring_frames != 0)
                spring_frames <= spring_frames - 1'b1;
        end
    end

    genvar item;
    wire [29:0] star_left, star_top;
    generate
        for (item = 0; item < 3; item = item + 1) begin : star_boxes
            assign star_left[item*10 +: 10] = star_x[item*10 +: 10] - 10'd8;
            assign star_top[item*10 +: 10] = star_y[item*10 +: 10] - 10'd8;
        end
    endgenerate

    // Single active burst slot: Boss explosion > player death > P3 fireball shatter/parry.
    wire [1:0] recent_death = (death_age[4:0] >= death_age[9:5] && death_age[4:0] >= death_age[14:10]) ? 2'd0 :
                             (death_age[9:5] >= death_age[14:10]) ? 2'd1 : 2'd2;
    wire [4:0] recent_timer = (recent_death == 0) ? death_age[4:0] :
                              (recent_death == 1) ? death_age[9:5] : death_age[14:10];
    wire [9:0] recent_x = (recent_death == 0) ? player_x[9:0] :
                         (recent_death == 1) ? player_x[19:10] : player_x[29:20];
    wire [9:0] recent_y = (recent_death == 0) ? player_y[9:0] :
                         (recent_death == 1) ? player_y[19:10] : player_y[29:20];
    wire boss_explosion = arena && (boss_hp == 0) && (boss_fx_frames != 0);
    wire [3:0] death_timer = (recent_timer > 5'd5) ? recent_timer[3:0] - 4'd5 : 4'd0;
    wire use_shield_burst = !boss_explosion && (death_timer == 4'd0) && (p3_block_timer != 4'd0);
    wire [3:0] blast_timer = boss_explosion ? ({1'b0, boss_fx_frames[5:3]} + 4'd1) :
                             (death_timer != 4'd0) ? death_timer : p3_block_timer;

    // One 8-entry table stores the X/Y offsets of all three 120-degree phases.
    // Signed shifts shrink the orbit as the angular step accelerates.
    function [35:0] orbit_offsets;
        input [2:0] phase;
        begin
            case (phase)
            3'd0: orbit_offsets = 36'b100110110001011010110001000000011110;
            3'd1: orbit_offsets = 36'b100011001000001000100011010101010101;
            3'd2: orbit_offsets = 36'b110001011010110001100110011110000000;
            3'd3: orbit_offsets = 36'b001000011101100011111000010101101011;
            3'd4: orbit_offsets = 36'b011010001111100110001111000000100010;
            3'd5: orbit_offsets = 36'b011101111000111000011101101011101011;
            3'd6: orbit_offsets = 36'b001111100110001111011010100010000000;
            3'd7: orbit_offsets = 36'b111000100011011101001000101011010101;
                default: orbit_offsets = 0;
            endcase
        end
    endfunction

    reg [2:0] orbit_phase;
    reg [1:0] orbit_wait;
    always @(posedge clk) begin
        if (reset || ((warp_progress <= 6'd10) && frame_tick)) begin
            orbit_phase <= 3'd2;
            orbit_wait <= 0;
        end else if (frame_tick && (warp_progress < 6'd37)) begin
            if (warp_progress < 6'd19) begin
                if (orbit_wait == 2'd1) begin
                    orbit_wait <= 0;
                    orbit_phase <= orbit_phase + 3'd1;
                end else begin
                    orbit_wait <= orbit_wait + 1'b1;
                end
            end else if (warp_progress < 6'd29)
                orbit_phase <= orbit_phase + 3'd1;
            else
                orbit_phase <= orbit_phase + 3'd2;
        end
    end

    function [9:0] clip_pose;
        input signed [11:0] coordinate;
        input [9:0] last;
        begin
            if (coordinate < 12'sd0)
                clip_pose = 0;
            else if (coordinate > $signed({2'b00, last}))
                clip_pose = last;
            else
                clip_pose = coordinate[9:0];
        end
    endfunction

    wire [35:0] orbit = orbit_offsets(orbit_phase);
    wire [1:0] orbit_shrink = (warp_progress < 6'd19) ? 2'd0 :
                             (warp_progress < 6'd27) ? 2'd1 :
                             (warp_progress < 6'd33) ? 2'd2 : 2'd3;
    wire [29:0] display_x, display_y, projectile_left, projectile_top;
    wire [2:0] display_dead = dead | {3{(warp_progress >= 6'd38) || won}};
    genvar pose;
    generate
        for (pose = 0; pose < 3; pose = pose + 1) begin : poses
            localparam [9:0] SLOT_X = pose * 22;
            wire signed [11:0] dx = {{6{orbit[pose*12+5]}}, orbit[pose*12 +: 6]};
            wire signed [11:0] dy = {{6{orbit[pose*12+11]}}, orbit[pose*12+6 +: 6]};
            wire signed [11:0] warp_x = $signed({2'b00, exit_x}) + 12'sd22 + (dx >>> orbit_shrink);
            wire signed [11:0] warp_y = $signed({2'b00, exit_y}) - 12'sd32 + (dy >>> orbit_shrink);
            wire spiraling = (warp_progress >= 6'd11) && (warp_progress < 6'd38);
            wire [9:0] rise = (warp_progress >= 6'd10) ? 10'd10 : {4'b0, warp_progress};
            assign display_x[pose*10 +: 10] = spiraling ? clip_pose(warp_x, 10'd620) :
                arrived[pose] ? exit_x + SLOT_X : player_x[pose*10 +: 10];
            assign display_y[pose*10 +: 10] = spiraling ? clip_pose(warp_y, 10'd456) :
                arrived[pose] ? exit_y - 10'd28 - rise : player_y[pose*10 +: 10];
            wire [9:0] shot_x = projectile_x[pose*10 +: 10];
            wire [9:0] shot_y = projectile_y[pose*10 +: 10];
            assign projectile_left[pose*10 +: 10] = shot_x >= 10'd6 ? shot_x - 10'd6 : 10'd0;
            assign projectile_top[pose*10 +: 10] = shot_y >= 10'd6 ? shot_y - 10'd6 : 10'd0;
        end
    endgenerate

    // 1-pixel-clock display pipeline barrier keeps game_core collision/rule logic off game_draw Stage A.
    reg [299:0] d_solid_tiles;
    reg [2:0] d_arrived, d_player_dead, d_grounded, d_projectile_active;
    reg [2:0] d_move_left, d_move_right, d_invulnerable;
    reg d_double_jump;
    reg [29:0] d_player_x, d_player_y, d_projectile_left, d_projectile_top;
    reg [1:0] d_blue_wall_jammed, d_mplat_present, d_saw_present;
    reg [19:0] d_mplat_x, d_mplat_y, d_mplat_w, d_saw_x, d_saw_y;
    reg [2:0] d_crumb_present;
    reg [5:0] d_crumb_state, d_warp_progress;
    reg [29:0] d_crumb_x, d_crumb_y;
    reg d_p3_shield_ready, d_exit_open, d_bridge_present, d_turret_present, d_turret_dir;
    reg [9:0] d_turret_x, d_turret_y, d_bridge_x, d_bridge_y, d_bridge_w;
    reg d_passage_open;
    reg [2:0] d_plate_present, d_plate_pressed, d_plate_heavy;
    reg [5:0] d_plate_color, d_gate_color;
    reg [29:0] d_plate_x, d_plate_y, d_gate_x, d_gate_y, d_gate_h;
    reg [2:0] d_gate_present, d_gate_open;
    reg d_lock_present, d_exit_present;
    reg [9:0] d_lock_x, d_lock_y, d_exit_x, d_exit_y;
    reg [1:0] d_blue_wall_present, d_blue_wall_lethal;
    reg [19:0] d_blue_wall_x, d_blue_wall_y, d_blue_wall_h;
    reg [3:0] d_crack_present;
    reg [39:0] d_crack_x, d_crack_y;
    reg [2:0] d_spring_present, d_spring_bounce;
    reg [2:0] d_star_present;
    reg [29:0] d_star_left, d_star_top;
    reg [3:0] d_spike_present;
    reg [39:0] d_spike_x, d_spike_y;
    reg d_portal_present, d_portal_active, d_portal_flash, d_dark_mode, d_lava_active;
    reg d_box_present, d_grav_sw_present, d_wind_present;
    reg [1:0] d_box_push_state;
    reg [2:0] d_player_grav_inv;
    reg d_p2_gliding, d_p3_shield_fx;
    reg [3:0] d_blast_timer;
    reg [9:0] d_death_x, d_death_y;
    reg [1:0] d_death_pid;
    reg [7:0] d_total_deaths;
    reg [5:0] d_elapsed_min, d_elapsed_sec;
    reg [2:0] d_fball_parryable;
    reg d_fball_reflected, d_boss_shielded;
    reg d_bgm_muted, d_paused, d_single_stage_mode, d_flash_white;

    always @(posedge clk) begin
        d_fball_parryable   <= projectile_parryable;
        d_fball_reflected   <= shot_reflected;
        d_boss_shielded     <= boss_shielded;
        d_bgm_muted         <= bgm_muted;
        d_paused            <= paused;
        d_single_stage_mode <= single_stage_mode;
        d_flash_white       <= boss_flash_white;
        d_arrived           <= arrived;
        d_player_x          <= display_x;
        d_player_y          <= display_y;
        d_player_dead       <= display_dead;
        d_grounded          <= grounded & ~arrived;
        d_move_left         <= move_left & ~arrived;
        d_move_right        <= move_right & ~arrived;
        d_invulnerable      <= invulnerable & ~arrived;
        d_double_jump       <= double_jump_fx[0] && !arrived[0];
        d_blue_wall_jammed  <= blue_wall_jammed;
        d_p3_shield_ready   <= p3_shield_ready || (arena && !boss_shielded && (boss_hp != 2'd0));
        d_mplat_present     <= mplat_present;
        d_mplat_x           <= mplat_x;
        d_mplat_y           <= mplat_y;
        d_mplat_w           <= mplat_w;
        d_saw_present       <= saw_present;
        d_saw_x             <= saw_x;
        d_saw_y             <= saw_y;
        d_crumb_present     <= crumb_present;
        d_crumb_state       <= crumb_state;
        d_crumb_x           <= crumb_x;
        d_crumb_y           <= crumb_y;
        d_turret_present    <= turret_present;
        d_turret_x          <= turret_x;
        d_turret_y          <= turret_y;
        d_turret_dir        <= turret_dir;
        d_projectile_active <= projectile_active;
        d_projectile_left   <= projectile_left;
        d_projectile_top    <= projectile_top;
        d_bridge_present    <= (bridge_w != 0) && passage_open;
        d_bridge_x          <= bridge_x;
        d_bridge_y          <= bridge_y;
        d_bridge_w          <= bridge_w;
        d_exit_open         <= exit_open;
        d_warp_progress     <= warp_progress;
        d_solid_tiles       <= solid_tiles | crack_tiles | red_tiles | cyan_tiles | gold_tiles;
        d_passage_open      <= draw_passage_open;
        // L5 Boss arena displays only the 2 shield-breaker plates: [0]=Red(P1), [1]=Cyan(P2).
        d_plate_present     <= arena ? 3'b011 : {1'b0, plate_b_present, !sky_city && !lava_stage};
        d_plate_pressed     <= arena ? {1'b0, boss_plates[1:0]} : {1'b0, plates_pressed};
        d_plate_heavy       <= arena ? 3'b000 : {1'b0, temple, 1'b0};
        d_plate_color       <= arena ? 6'b001001 : {2'd0, temple ? 2'd3 : 2'd0, (tutorial || maze) ? 2'd1 : 2'd0};
        d_plate_x           <= arena ? boss_plate_x : {10'd0, plate_b_x, plate_a_x};
        d_plate_y           <= arena ? boss_plate_y : {10'd0, plate_b_y, plate_a_y};
        d_gate_present      <= maze ? 3'b111 : {2'b0, mechanical_gate};
        d_gate_open         <= maze ? color_open : {2'b0, passage_open};
        d_gate_color        <= maze ? 6'b111001 : 6'b0;
        d_gate_x            <= maze ? COLOR_X : {20'd0, GATE_LEFT};
        d_gate_y            <= maze ? {10'd288, 10'd288, 10'd288} : {20'd0, GATE_TOP};
        d_gate_h            <= maze ? {10'd160, 10'd160, 10'd160} : {20'd0, GATE_BOTTOM - GATE_TOP};
        d_lock_present      <= !lava_stage;
        d_lock_x            <= lock_x;
        d_lock_y            <= lock_y;
        d_exit_present      <= 1'b1;
        d_exit_x            <= exit_x;
        d_exit_y            <= exit_y;
        d_blue_wall_present <= blue_wall_present;
        d_blue_wall_lethal  <= blue_wall_lethal;
        d_blue_wall_x       <= blue_wall_x;
        d_blue_wall_y       <= blue_wall_y;
        d_blue_wall_h       <= blue_wall_h;
        d_crack_present     <= crack_present;
        d_crack_x           <= crack_x;
        d_crack_y           <= crack_y;
        d_spring_present    <= {2'd0, spring_present};
        d_spring_bounce     <= {2'd0, spring_frames != 0};
        d_star_present      <= ~stars_taken;
        d_star_left         <= star_left;
        d_star_top          <= star_top;
        d_spike_present     <= spike_present;
        d_spike_x           <= spike_x;
        d_spike_y           <= spike_y;
        d_portal_present    <= sky_city;
        d_portal_active     <= locked;
        d_portal_flash      <= |portal_flash;
        d_dark_mode         <= maze;
        d_lava_active       <= lava_stage;
        d_box_present       <= temple_advanced;
        d_box_push_state    <= box_push_state;
        d_grav_sw_present   <= sky_advanced;
        d_player_grav_inv   <= flipped & ~arrived;
        d_wind_present      <= sky_advanced;
        d_p2_gliding        <= glide_fx[1] && !arrived[1];
        d_p3_shield_fx      <= p3_shield_fx;
        d_blast_timer       <= blast_timer;
        d_death_x           <= boss_explosion ? boss_x : (use_shield_burst ? p3_block_x : recent_x + 10'd10);
        d_death_y           <= boss_explosion ? 10'd220 : (use_shield_burst ? p3_block_y : recent_y + 10'd12);
        d_death_pid         <= (boss_explosion || use_shield_burst) ? 2'd2 : recent_death;
        d_total_deaths      <= bcd_to_binary(death_bcd);
        d_elapsed_min       <= elapsed_min;
        d_elapsed_sec       <= elapsed_sec;
    end

    // 5. Draw the current pixel from the registered display inputs.
    game_draw draw (
        .clk(clk), .reset(reset), .frame_tick(frame_tick),
        .pixel_x(pixel_x), .pixel_y(pixel_y), .active_video(active_video),
        .game_state(game_state), .level(level), .arrived(d_arrived), .remaining(9'd0),
        .passage_open(d_passage_open), .locked(locked), .total_stars(stars_total),
        .total_deaths(d_total_deaths), .elapsed_min(d_elapsed_min), .elapsed_sec(d_elapsed_sec),
        .solid_tiles(d_solid_tiles),
        .player_x(d_player_x), .player_y(d_player_y), .move_left(d_move_left), .move_right(d_move_right),
        .grounded(d_grounded), .player_invuln(d_invulnerable), .player_dead(d_player_dead), .p1_djump_used(d_double_jump),
        .death_burst_timer(d_blast_timer), .death_x(d_death_x), .death_y(d_death_y),
        .death_pid(d_death_pid), .shake_timer(shake_frames),
        .plate_present(d_plate_present), .plate_pressed(d_plate_pressed),
        .plate_heavy(d_plate_heavy), .plate_color(d_plate_color),
        .plate_x(d_plate_x), .plate_y(d_plate_y),
        .gate_present(d_gate_present), .gate_open(d_gate_open),
        .gate_color(d_gate_color), .gate_x(d_gate_x), .gate_y(d_gate_y), .gate_h(d_gate_h),
        .bridge_present(d_bridge_present), .bridge_x(d_bridge_x), .bridge_y(d_bridge_y), .bridge_w(d_bridge_w),
        .lock_present(d_lock_present), .lock_x(d_lock_x), .lock_y(d_lock_y),
        .exit_present(d_exit_present), .exit_x(d_exit_x), .exit_y(d_exit_y),
        .blue_wall_present(d_blue_wall_present),
        .blue_wall_x(d_blue_wall_x), .blue_wall_y(d_blue_wall_y), .blue_wall_h(d_blue_wall_h),
        .crack_present(d_crack_present),
        .crack_x(d_crack_x), .crack_y(d_crack_y),
        .spring_present(d_spring_present), .spring_bounce(d_spring_bounce),
        .spring_x({20'd0, spring_x}), .spring_y({20'd0, spring_y}),
        .star_present(d_star_present), .star_x(d_star_left), .star_y(d_star_top),
        .spike_present(d_spike_present), .spike_phase(2'd2),
        .spike_x(d_spike_x), .spike_y(d_spike_y),
        .portal_present(d_portal_present), .portal_flash(d_portal_flash),
        .portal_a_x(portal_a_x), .portal_a_y(portal_a_y - 10'd36),
        .portal_b_x(portal_b_x), .portal_b_y(portal_b_y - 10'd36),
        .dark_mode(d_dark_mode), .lava_active(d_lava_active), .lava_y(lava_y),
        .boss_active(arena && ((boss_hp != 2'd0) || (boss_fx_frames != 6'd0))),
        .boss_x(boss_x - 10'd24), .boss_y(10'd196), .boss_hp(boss_hp),
        .boss_hit_flash((boss_fx_frames != 0) && boss_fx_frames[1]),
        .fball_active(d_projectile_active), .fball_x(d_projectile_left), .fball_y(d_projectile_top),
        .box_present(d_box_present), .box_x(box_x), .box_y(10'd416), .box_push_state(d_box_push_state),
        .grav_sw_present(d_grav_sw_present), .grav_sw_x(10'd14), .grav_sw_y(10'd422),
        .player_grav_inv(d_player_grav_inv),
        .wind_present(d_wind_present), .wind_x(10'd192), .wind_y(10'd128),
        .wind_w(10'd192), .wind_h(10'd320), .wind_dir(2'd0),
        .grav_sw2_present(d_grav_sw_present), .grav_sw2_x(10'd436), .grav_sw2_y(10'd98),
        .blue_wall_lethal(d_blue_wall_lethal),
        .spike_suppressed(4'd0),
        .portal_active(d_portal_active),
        .p2_gliding(d_p2_gliding),
        .p3_shield_fx(d_p3_shield_fx),
        .blue_wall_jammed(d_blue_wall_jammed), .p2_jam_fx(|d_blue_wall_jammed),
        .p3_shield_ready(d_p3_shield_ready),
        .mplat_present(d_mplat_present), .mplat_x(d_mplat_x), .mplat_y(d_mplat_y), .mplat_w(d_mplat_w),
        .saw_present(d_saw_present), .saw_x(d_saw_x), .saw_y(d_saw_y),
        .crumb_present(d_crumb_present), .crumb_state(d_crumb_state), .crumb_x(d_crumb_x), .crumb_y(d_crumb_y),
        .turret_present(d_turret_present), .turret_x(d_turret_x), .turret_y(d_turret_y), .turret_dir(d_turret_dir),
        .exit_open(d_exit_open), .warp_progress(d_warp_progress),
        .fball_parryable(d_fball_parryable),
        .fball_reflected(d_fball_reflected),
        .boss_shielded(d_boss_shielded),
        .bgm_muted(d_bgm_muted),
        .paused(d_paused),
        .single_stage_mode(d_single_stage_mode),
        .flash_white(d_flash_white),
        .rgb(rgb)
    );
endmodule

`default_nettype wire
