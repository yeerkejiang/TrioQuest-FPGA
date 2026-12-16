// Frame-step movement with half gravity, one-way supports and per-hero motion.
`timescale 1ns / 1ps
`default_nettype none

module player_move #(
    parameter DOUBLE_JUMP = 0,
    parameter integer WALK_SPEED = 3,
    parameter WALK_HALF = 0,
    parameter integer JUMP_SPEED = 8,
    parameter GLIDE = 0
) (
    input wire clk, reset, frame_tick, enable, reload,
    input wire [9:0] spawn_x, spawn_y,
    input wire move_left, move_right, jump, jump_held,
    input wire [299:0] solid_tiles, // Rows ordered relative to current gravity
    input wire spring_enabled, portals_enabled, hazard, instant_death,
    input wire inverted, wind_right,
    input wire box_present,
    input wire [9:0] box_left,
    input wire [1:0] head_present,
    input wire [19:0] head_x, head_y,
    input wire [1:0] mplat_present,
    input wire [19:0] mplat_x, mplat_y, mplat_w, mplat_next_x, mplat_next_y,
    input wire [2:0] crumb_present,
    input wire [29:0] crumb_x, crumb_y,
    input wire [9:0] spring_x, spring_y, portal_a_x, portal_a_y, portal_b_x, portal_b_y,
    output reg [9:0] x, y,
    output reg signed [5:0] velocity_y,
    output reg grounded,
    output wire dead, invulnerable, death_now, jump_now,
    output reg [4:0] death_frames,
    output wire spring_now, portal_flash,
    output reg double_jump_fx,
    output reg glide_fx
);
    localparam signed [11:0] SCREEN_WIDTH = 12'sd640, SCREEN_HEIGHT = 12'sd480;
    localparam signed [11:0] WIDTH = 12'sd20, HEIGHT = 12'sd24;
    localparam signed [4:0] WALK = WALK_SPEED;
    localparam signed [11:0] JUMP = -JUMP_SPEED, SPRING = -12'sd11, MAX_FALL = 12'sd12;
    localparam signed [11:0] NO_LANDING = 12'sd1023;

    reg signed [11:0] requested_x, next_x, horizontal_x, motion_y, next_y, next_velocity, edge_x;
    reg next_grounded, air_jump_used, spring_launch, key_launch, last_inverted, gliding_now;
    reg walk_phase, gravity_phase;
    reg [2:0] coyote_frames, jump_buffer_frames;
    reg signed [4:0] dx;
    reg signed [11:0] proposed_y, landing_y;
    reg tile_ceiling_hit;
    reg signed [11:0] crumb_left, crumb_top;
    wire signed [11:0] player_left = $signed({2'b00, x});
    wire going_left = requested_x < player_left;
    integer crumb_slot;
    reg falls_outside;
    wire [9:0] physical_y = inverted ? 10'd456 - y : y;
    wire signed [11:0] gravity_y = $signed({2'b00, physical_y});
    wire changed_gravity = inverted != last_inverted;
    wire supported = grounded && !changed_gravity;
    wire ground_jump_available = !changed_gravity && (grounded || coyote_frames != 0);
    wire air_key_launch = jump && DOUBLE_JUMP && !ground_jump_available &&
                          !air_jump_used && !changed_gravity;
    wire signed [11:0] box_x = $signed({2'b00, box_left});
    reg [4:0] portal_wait;
    reg [5:0] protection_frames;
    reg portal_armed;
    wire [9:0] feet = y + 10'd24;
    wire [9:0] center = x + 10'd10;
    wire on_portal_a = portals_enabled && !inverted && supported && (feet == portal_a_y) &&
                       (center >= portal_a_x) && (center < portal_a_x + 10'd24);
    wire on_portal_b = portals_enabled && !inverted && supported && (feet == portal_b_y) &&
                       (center >= portal_b_x) && (center < portal_b_x + 10'd24);
    wire teleport = portal_armed && (portal_wait == 0) && (on_portal_a || on_portal_b);

    assign dead = (death_frames != 0);
    assign invulnerable = (protection_frames != 0);
    assign death_now = enable && !reload && !dead &&
                       (falls_outside || instant_death || (hazard && !invulnerable));
    assign jump_now = enable && !reload && !dead && !death_now && (spring_launch || key_launch);

    assign spring_now = spring_launch && jump_now;
    assign portal_flash = (portal_wait >= 5'd16);

    function solid_at;
        input [299:0] tiles;
        input signed [11:0] px, py;
        reg [8:0] index;
        begin
            index = ({5'd0, py[8:5]} * 9'd20) + {4'd0, px[9:5]};
            if (px < 0 || px >= SCREEN_WIDTH || py < 0 || py >= SCREEN_HEIGHT)
                solid_at = 1'b0;
            else
                solid_at = tiles[index];
        end
    endfunction

    // The actor is narrower than a tile. When only one top corner intersects a
    // tile, moving fully into the other corner's column clears the whole head.
    wire rising = proposed_y < gravity_y;
    wire signed [11:0] edge_y = rising ? proposed_y : proposed_y + HEIGHT - 12'sd1;
    wire signed [11:0] right_pixel = horizontal_x + WIDTH - 12'sd1;
    wire tile_hit_left = solid_at(solid_tiles, horizontal_x, edge_y);
    wire tile_hit_right = solid_at(solid_tiles, right_pixel, edge_y);
    wire signed [11:0] clear_left_tile = (horizontal_x & 12'shfe0) + 12'sd32;
    wire signed [11:0] clear_right_tile = (right_pixel & 12'shfe0) - WIDTH;
    wire shift_right = tile_hit_left && !tile_hit_right && horizontal_x[4:0] >= 5'd29;
    wire shift_left = tile_hit_right && !tile_hit_left && right_pixel[4:0] <= 5'd2;
    wire signed [11:0] corner_x = shift_right ? clear_left_tile : clear_right_tile;
    wire corner_candidate = rising && proposed_y >= 0 && (shift_right || shift_left) &&
                            corner_x >= 0 && corner_x <= SCREEN_WIDTH - WIDTH;
    wire [2:0] corner_crumb_block;
    wire corner_box_block = box_present && !inverted && proposed_y < 12'sd448 &&
                            gravity_y + HEIGHT > 12'sd416 && overlap_x(corner_x, box_x, 12'sd32);
    wire correct_corner = corner_candidate && !corner_box_block && !(|corner_crumb_block);

    function overlap_x;
        input signed [11:0] player_left, support_left, support_width;
        begin
            overlap_x = player_left < support_left + support_width &&
                        player_left + WIDTH > support_left;
        end
    endfunction

    function signed [11:0] landing_surface;
        input present;
        input signed [11:0] support_top;
        input signed [11:0] old_y, target_y;
        input carried;
        begin
            landing_surface = NO_LANDING;
            if (present && ((old_y + HEIGHT <= support_top && target_y + HEIGHT >= support_top)
                            || (carried && target_y + HEIGHT == support_top)))
                landing_surface = support_top;
        end
    endfunction

    function signed [11:0] higher;
        input signed [11:0] a, b;
        begin
            higher = (a < b) ? a : b;
        end
    endfunction

    wire signed [4:0] walk_step = WALK + ((WALK_HALF && walk_phase) ? 5'sd1 : 5'sd0);
    wire [1:0] riding_current, overlaps_next;
    wire [1:0] riding = {riding_current[1] && !riding_current[0], riding_current[0]};
    wire [1:0] carry_vertical = riding & overlaps_next & {2{!key_launch && !spring_launch}};
    wire [5:0] platform_dx, platform_dy;
    wire signed [2:0] carried_dx = riding[0] ? $signed(platform_dx[2:0]) :
                                   riding[1] ? $signed(platform_dx[5:3]) : 3'sd0;
    wire signed [2:0] carried_dy = carry_vertical[0] ? $signed(platform_dy[2:0]) :
                                   carry_vertical[1] ? $signed(platform_dy[5:3]) : 3'sd0;
    wire [23:0] platform_landing, head_landing;
    wire [35:0] crumb_landing, crumb_ceiling;
    genvar slot;
    generate
        for (slot = 0; slot < 2; slot = slot + 1) begin : moving_platform
            wire signed [11:0] left = $signed({2'b0, mplat_x[slot*10 +: 10]});
            wire signed [11:0] top = $signed({2'b0, mplat_y[slot*10 +: 10]});
            wire signed [11:0] width = $signed({2'b0, mplat_w[slot*10 +: 10]});
            wire signed [11:0] next_left = $signed({2'b0, mplat_next_x[slot*10 +: 10]});
            wire signed [11:0] next_top = $signed({2'b0, mplat_next_y[slot*10 +: 10]});
            wire signed [11:0] surface = inverted ? SCREEN_HEIGHT - 12'sd8 - top : top;
            wire signed [11:0] next_surface = inverted ? SCREEN_HEIGHT - 12'sd8 - next_top : next_top;
            // Map/rules guarantee a per-axis displacement of at most 2 px.
            assign platform_dx[slot*3 +: 3] = next_left[2:0] - left[2:0];
            assign platform_dy[slot*3 +: 3] = next_surface[2:0] - surface[2:0];
            assign riding_current[slot] = mplat_present[slot] && supported &&
                gravity_y + HEIGHT == surface && overlap_x($signed({2'b0, x}), left, width);
            assign overlaps_next[slot] = overlap_x(horizontal_x, next_left, width);
            assign platform_landing[slot*12 +: 12] = landing_surface(
                mplat_present[slot] && overlaps_next[slot] && (motion_y >= 0 || carry_vertical[slot]),
                next_surface, gravity_y, proposed_y, carry_vertical[slot]);
        end
        for (slot = 0; slot < 2; slot = slot + 1) begin : teammate_head
            wire signed [11:0] left = $signed({2'b0, head_x[slot*10 +: 10]});
            wire signed [11:0] top = $signed({2'b0, head_y[slot*10 +: 10]});
            assign head_landing[slot*12 +: 12] = landing_surface(
                head_present[slot] && motion_y >= 0 && overlap_x(horizontal_x, left, WIDTH),
                top, gravity_y, proposed_y, 1'b0);
        end
        for (slot = 0; slot < 3; slot = slot + 1) begin : fragile_platform
            wire signed [11:0] left = $signed({2'b0, crumb_x[slot*10 +: 10]});
            wire signed [11:0] top = $signed({2'b0, crumb_y[slot*10 +: 10]});
            wire signed [11:0] surface = inverted ? SCREEN_HEIGHT - 12'sd16 - top : top;
            assign crumb_landing[slot*12 +: 12] = landing_surface(
                crumb_present[slot] && motion_y >= 0 && overlap_x(horizontal_x, left, 12'sd32),
                surface, gravity_y, proposed_y, 1'b0);
            wire signed [11:0] underside = surface + 12'sd16;
            assign crumb_ceiling[slot*12 +: 12] =
                (crumb_present[slot] && proposed_y < gravity_y && gravity_y >= underside &&
                proposed_y <= underside && overlap_x(horizontal_x, left, 12'sd32)) ? underside : 12'd0;
            assign corner_crumb_block[slot] = crumb_present[slot] && proposed_y < underside &&
                gravity_y + HEIGHT > surface && overlap_x(corner_x, left, 12'sd32);
        end
    endgenerate

    wire signed [11:0] first_crumb_ceiling =
        crumb_ceiling[11:0] > crumb_ceiling[23:12] ? crumb_ceiling[11:0] : crumb_ceiling[23:12];
    wire signed [11:0] dynamic_ceiling = first_crumb_ceiling > $signed(crumb_ceiling[35:24]) ?
        first_crumb_ceiling : $signed(crumb_ceiling[35:24]);

    wire signed [11:0] box_landing = landing_surface(
        box_present && !inverted && motion_y >= 0 && overlap_x(horizontal_x, box_x, 12'sd32),
        12'sd416, gravity_y, proposed_y, 1'b0);
    wire signed [11:0] dynamic_landing = higher(
        higher(higher(platform_landing[11:0], platform_landing[23:12]),
               higher(crumb_landing[11:0], crumb_landing[23:12])),
        higher(higher(head_landing[11:0], head_landing[23:12]),
               higher(crumb_landing[35:24], box_landing)));

    always @* begin
        dx = {{2{carried_dx[2]}}, carried_dx};
        if (wind_right)
            dx = dx + 5'sd2;
        if (move_left != move_right)
            dx = move_left ? dx - walk_step : dx + walk_step;
    end

    always @(posedge clk)
        requested_x <= reset ? $signed({2'b00, spawn_x}) : player_left + {{7{dx[4]}}, dx};

    always @* begin
        next_x = requested_x;
        edge_x = requested_x;
        crumb_left = 0;
        crumb_top = 0;
        if (requested_x != player_left) begin
            edge_x = going_left ? next_x : next_x + WIDTH - 12'sd1;
            if (solid_at(solid_tiles, edge_x, gravity_y) ||
                solid_at(solid_tiles, edge_x, gravity_y + HEIGHT - 12'sd1)) begin
                if (going_left)
                    next_x = (edge_x & 12'shfe0) + 12'sd32;
                else
                    next_x = (edge_x & 12'shfe0) - WIDTH;
            end
            if (box_present && y < 10'd448 && feet > 10'd416) begin
                if ($signed({2'b00, x}) + WIDTH <= box_x && next_x + WIDTH > box_x)
                    next_x = box_x - WIDTH;
                else if ($signed({2'b00, x}) >= box_x + 12'sd32 && next_x < box_x + 12'sd32)
                    next_x = box_x + 12'sd32;
            end
            for (crumb_slot = 0; crumb_slot < 3; crumb_slot = crumb_slot + 1) begin
                crumb_left = $signed({2'b0, crumb_x[crumb_slot*10 +: 10]});
                crumb_top = $signed({2'b0, crumb_y[crumb_slot*10 +: 10]});
                if (crumb_present[crumb_slot] &&
                    $signed({2'b0, y}) < crumb_top + 12'sd16 &&
                    $signed({2'b0, y}) + HEIGHT > crumb_top) begin
                    if ($signed({2'b0, x}) + WIDTH <= crumb_left && next_x + WIDTH > crumb_left)
                        next_x = crumb_left - WIDTH;
                    else if ($signed({2'b0, x}) >= crumb_left + 12'sd32 && next_x < crumb_left + 12'sd32)
                        next_x = crumb_left + 12'sd32;
                end
            end
        end else begin
            crumb_slot = 0;
        end
        if (next_x < 0)
            next_x = 0;
        else if (next_x > SCREEN_WIDTH - WIDTH)
            next_x = SCREEN_WIDTH - WIDTH;
    end

    // Each candidate has two pixel cycles to settle before the frame commit.
    always @(posedge clk)
        horizontal_x <= reset ? $signed({2'b00, spawn_x}) : next_x;

    always @* begin
        spring_launch = spring_enabled && supported && (feet == spring_y) &&
                        (horizontal_x + 12'sd10 >= $signed({2'b00, spring_x})) &&
                        (horizontal_x + 12'sd10 < $signed({2'b00, spring_x}) + 12'sd32);
        key_launch = (ground_jump_available && (jump || jump_buffer_frames != 0)) || air_key_launch;
        gliding_now = (GLIDE != 0) && !spring_launch && !key_launch && jump_held &&
                      !supported && !changed_gravity && velocity_y >= 0;
    end

    always @* begin
        if (spring_launch)
            motion_y = SPRING;
        else if (key_launch)
            motion_y = JUMP;
        else if (gliding_now)
            motion_y = 12'sd1;
        else if (changed_gravity || |carry_vertical)
            motion_y = 12'sd0;
        else if (gravity_phase && velocity_y < MAX_FALL)
            motion_y = {{6{velocity_y[5]}}, velocity_y} + 12'sd1;
        else
            motion_y = {{6{velocity_y[5]}}, velocity_y};

        proposed_y = gravity_y + ((gliding_now && glide_fx && !gravity_phase) ? 12'sd0 : motion_y) +
                     {{9{carried_dy[2]}}, carried_dy};
    end

    always @* begin
        next_velocity = motion_y;
        next_y = proposed_y;
        falls_outside = (next_y >= SCREEN_HEIGHT) ||
                        (inverted && next_y > SCREEN_HEIGHT - HEIGHT);
        tile_ceiling_hit = 1'b0;
        if (next_y < 0) begin
            next_y = 0;
            next_velocity = 0;
            tile_ceiling_hit = 1'b1;
        end else if (next_y != gravity_y && (tile_hit_left || tile_hit_right) && !correct_corner) begin
            if (next_y < gravity_y) begin
                next_y = (edge_y & 12'shfe0) + 12'sd32;
                tile_ceiling_hit = 1'b1;
            end else
                next_y = (edge_y & 12'shfe0) - HEIGHT;
            next_velocity = 0;
        end

        if (dynamic_ceiling != 0 && next_y <= dynamic_ceiling && !correct_corner) begin
            next_y = dynamic_ceiling;
            next_velocity = 0;
            tile_ceiling_hit = 1'b1;
        end

        next_grounded = (next_velocity >= 0) &&
                        (solid_at(solid_tiles, horizontal_x, next_y + HEIGHT) ||
                         solid_at(solid_tiles, horizontal_x + WIDTH - 12'sd1, next_y + HEIGHT));
        landing_y = dynamic_landing - HEIGHT;
        if (!tile_ceiling_hit && dynamic_landing != NO_LANDING && landing_y <= next_y) begin
            next_y = landing_y;
            next_grounded = 1'b1;
        end
        if (next_grounded)
            next_velocity = 0;
    end

    always @(posedge clk) begin
        if (reset || (frame_tick && reload)) begin
            x <= spawn_x;
            y <= spawn_y;
            velocity_y <= 0;
            grounded <= 0;
            last_inverted <= 0;
            air_jump_used <= 1;
            death_frames <= 0;
            protection_frames <= 0;
            portal_wait <= 0;
            portal_armed <= 1;
            double_jump_fx <= 0;
            glide_fx <= 0;
            walk_phase <= 0;
            gravity_phase <= 1;
            coyote_frames <= 0;
            jump_buffer_frames <= 0;
        end else if (frame_tick && enable) begin
            last_inverted <= inverted;
            walk_phase <= !walk_phase;
            if (death_now) begin
                death_frames <= 5'd20;
                double_jump_fx <= 0;
                glide_fx <= 0;
                protection_frames <= 0;
                grounded <= 0;
                velocity_y <= 0;
                gravity_phase <= 1;
                coyote_frames <= 0;
                jump_buffer_frames <= 0;
            end else if (dead) begin
                death_frames <= death_frames - 1'b1;
                if (death_frames == 5'd1) begin
                    x <= spawn_x;
                    y <= spawn_y;
                    air_jump_used <= 1;
                    protection_frames <= 6'd60;
                    portal_wait <= 0;
                    portal_armed <= 1;
                end
            end else begin
                if (protection_frames != 0)
                    protection_frames <= protection_frames - 1'b1;
                if (portal_wait != 0)
                    portal_wait <= portal_wait - 1'b1;
                else if (!on_portal_a && !on_portal_b)
                    portal_armed <= 1;

                if (teleport) begin
                    x <= on_portal_a ? portal_b_x + 10'd2 : portal_a_x + 10'd2;
                    y <= (on_portal_a ? portal_b_y : portal_a_y) - 10'd24;
                    grounded <= 1;
                    velocity_y <= 0;
                    air_jump_used <= 0;
                    portal_wait <= 5'd20;
                    double_jump_fx <= 0;
                    glide_fx <= 0;
                    portal_armed <= 0;
                    gravity_phase <= 1;
                    coyote_frames <= 0;
                    jump_buffer_frames <= 0;
                end else begin
                    x <= correct_corner ? corner_x[9:0] : horizontal_x[9:0];
                    y <= inverted ? 10'd456 - next_y[9:0] : next_y[9:0];
                    velocity_y <= next_velocity[5:0];
                    grounded <= next_grounded;
                    glide_fx <= gliding_now && !next_grounded;
                    if (spring_launch || key_launch || changed_gravity || next_grounded)
                        coyote_frames <= 0;
                    else if (supported)
                        coyote_frames <= 3'd5;
                    else if (coyote_frames != 0)
                        coyote_frames <= coyote_frames - 1'b1;
                    if (spring_launch || key_launch || changed_gravity)
                        jump_buffer_frames <= 0;
                    else if (jump)
                        jump_buffer_frames <= 3'd5;
                    else if (jump_buffer_frames != 0 && !(next_grounded && jump_buffer_frames == 1))
                        jump_buffer_frames <= jump_buffer_frames - 1'b1;
                    if (next_grounded || changed_gravity)
                        gravity_phase <= 1;
                    else if (spring_launch || key_launch || (gliding_now && !glide_fx))
                        gravity_phase <= 0;
                    else
                        gravity_phase <= !gravity_phase;
                    if (next_grounded || ground_jump_available || changed_gravity) begin
                        air_jump_used <= 0;
                        double_jump_fx <= 0;
                    end else if (key_launch) begin
                        air_jump_used <= 1;
                        double_jump_fx <= 1;
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
