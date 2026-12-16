// 负责人 B  逐帧检查位置、墙和天花板碰撞、落地、掉坑、叠罗汉、重箱、风区与倒挂重力（v3.0 Final Unified）。
`timescale 1ns / 1ps
`default_nettype none

module tb_player_move;
    reg clk = 1'b0;
    reg reset = 1'b1, frame_tick = 1'b0, enable = 1'b1, reload = 1'b0;
    reg move_left = 1'b0, move_right = 1'b0, jump = 1'b0, jump_held = 1'b0;
    reg [9:0] spawn_x = 10'd80, spawn_y = 10'd424;
    reg [299:0] solid_tiles;
    wire [9:0] x, y;
    wire signed [5:0] velocity_y;
    wire grounded, dead, invulnerable, death_now, jump_now, glide_fx, double_jump_fx;
    wire [9:0] gx, gy, tx, ty;
    wire signed [5:0] gv, tv;
    wire gg, g_fx, tg, titan_dead;
    wire [4:0] death_frames;
    reg spring_enabled = 0, portals_enabled = 0, hazard = 0, instant_death = 0;
    reg inverted = 0, wind_right = 0, box_present = 0;
    reg [9:0] box_left = 10'd0;
    reg [1:0] head_present = 2'd0;
    reg [19:0] head_x = 20'd0, head_y = 20'd0;
    reg [1:0] mplat_present = 0;
    reg [19:0] mplat_x = 0, mplat_y = 0, mplat_w = 0;
    reg [19:0] mplat_next_x = 0, mplat_next_y = 0;
    reg [2:0] crumb_present = 0;
    reg [29:0] crumb_x = 0, crumb_y = 0;
    integer checks = 0;
    integer min_titan_y, glide_start_y, glide_start_x;
    integer frame;
    integer expected_x, expected_y, expected_velocity;

    always #19.841 clk = ~clk;

    player_move #(.DOUBLE_JUMP(1), .WALK_SPEED(3)) dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .enable(enable), .reload(reload),
        .spawn_x(spawn_x), .spawn_y(spawn_y), .move_left(move_left), .move_right(move_right),
        .jump(jump), .jump_held(jump_held), .solid_tiles(solid_tiles), .x(x), .y(y),
        .velocity_y(velocity_y), .grounded(grounded),
        .inverted(inverted), .wind_right(wind_right), .box_present(box_present), .box_left(box_left),
        .head_present(head_present), .head_x(head_x), .head_y(head_y),
        .mplat_present(mplat_present), .mplat_x(mplat_x), .mplat_y(mplat_y), .mplat_w(mplat_w),
        .mplat_next_x(mplat_next_x), .mplat_next_y(mplat_next_y),
        .crumb_present(crumb_present), .crumb_x(crumb_x), .crumb_y(crumb_y),
        .spring_enabled(spring_enabled), .portals_enabled(portals_enabled), .hazard(hazard), .instant_death(instant_death),
        .spring_x(10'd192), .spring_y(10'd448), .portal_a_x(10'd96), .portal_a_y(10'd448),
        .portal_b_x(10'd480), .portal_b_y(10'd448),
        .dead(dead), .invulnerable(invulnerable), .death_now(death_now),
        .jump_now(jump_now), .death_frames(death_frames),
        .spring_now(), .portal_flash(), .double_jump_fx(double_jump_fx), .glide_fx(glide_fx)
    );

    player_move #(.WALK_SPEED(2), .WALK_HALF(1), .GLIDE(1)) dut_glide (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .enable(enable), .reload(reload),
        .spawn_x(spawn_x), .spawn_y(spawn_y), .move_left(move_left), .move_right(move_right),
        .jump(jump), .jump_held(jump_held), .solid_tiles(solid_tiles), .x(gx), .y(gy),
        .velocity_y(gv), .grounded(gg),
        .inverted(inverted), .wind_right(wind_right), .box_present(box_present), .box_left(box_left),
        .head_present(head_present), .head_x(head_x), .head_y(head_y),
        .mplat_present(2'b0), .mplat_x(20'b0), .mplat_y(20'b0), .mplat_w(20'b0),
        .mplat_next_x(20'b0), .mplat_next_y(20'b0),
        .crumb_present(3'b0), .crumb_x(30'b0), .crumb_y(30'b0),
        .spring_enabled(1'b0), .portals_enabled(1'b0), .hazard(1'b0), .instant_death(1'b0),
        .spring_x(10'd0), .spring_y(10'd0), .portal_a_x(10'd0), .portal_a_y(10'd0),
        .portal_b_x(10'd0), .portal_b_y(10'd0),
        .dead(), .invulnerable(), .death_now(), .jump_now(), .death_frames(),
        .spring_now(), .portal_flash(), .double_jump_fx(), .glide_fx(g_fx)
    );

    player_move #(.WALK_SPEED(2), .JUMP_SPEED(7)) dut_titan (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .enable(enable), .reload(reload),
        .spawn_x(spawn_x), .spawn_y(spawn_y), .move_left(move_left), .move_right(move_right),
        .jump(jump), .jump_held(jump_held), .solid_tiles(solid_tiles), .x(tx), .y(ty),
        .velocity_y(tv), .grounded(tg),
        .inverted(1'b0), .wind_right(1'b0), .box_present(1'b0), .box_left(10'd0),
        .head_present(2'b00), .head_x(20'd0), .head_y(20'd0),
        .mplat_present(2'b0), .mplat_x(20'b0), .mplat_y(20'b0), .mplat_w(20'b0),
        .mplat_next_x(20'b0), .mplat_next_y(20'b0),
        .crumb_present(3'b0), .crumb_x(30'b0), .crumb_y(30'b0),
        .spring_enabled(1'b0), .portals_enabled(1'b0), .hazard(1'b0), .instant_death(1'b0),
        .spring_x(10'd0), .spring_y(10'd0), .portal_a_x(10'd0), .portal_a_y(10'd0),
        .portal_b_x(10'd0), .portal_b_y(10'd0),
        .dead(titan_dead), .invulnerable(), .death_now(), .jump_now(), .death_frames(),
        .spring_now(), .portal_flash(), .double_jump_fx(), .glide_fx()
    );

    task step_frame;
        begin
            // Allow the pixel-domain horizontal stage to settle before the frame enable.
            repeat (2) @(negedge clk);
            frame_tick = 1'b1;
            @(negedge clk);
            frame_tick = 1'b0;
        end
    endtask

    task verify_pose;
        input [9:0] want_x, want_y;
        input signed [5:0] want_velocity;
        input want_grounded;
        input [8*56-1:0] label;
        begin
            if (x !== want_x || y !== want_y || velocity_y !== want_velocity ||
                grounded !== want_grounded) begin
                $display("FAIL: tb_player_move %0s expected=(%0d,%0d,%0d,%b) actual=(%0d,%0d,%0d,%b)",
                         label, want_x, want_y, want_velocity, want_grounded,
                         x, y, velocity_y, grounded);
                $finish;
            end
            checks = checks + 1;
        end
    endtask

    task check;
        input ok;
        input [511:0] label;
        begin
            if (ok !== 1'b1) begin
                $display("FAIL: tb_player_move %0s x=%0d y=%0d v=%0d", label, x, y, velocity_y);
                $finish;
            end
            checks = checks + 1;
        end
    endtask

    initial begin
        if ($test$plusargs("trace")) begin
            $dumpfile("player_move.vcd");
            $dumpvars(0, frame_tick, enable, reload, move_left, move_right, jump,
                      x, y, velocity_y, grounded);
        end
        solid_tiles = 300'd0;
        solid_tiles[280 +: 20] = 20'hFFFFF;
        solid_tiles[12 * 20 + 5] = 1'b1;
        solid_tiles[13 * 20 + 5] = 1'b1;

        @(negedge clk);
        verify_pose(80, 424, 0, 0, "reset");
        reset = 0;
        move_right = 1;
        repeat (5) @(negedge clk);
        verify_pose(80, 424, 0, 0, "hold without frame_tick");
        enable = 0;
        step_frame;
        verify_pose(80, 424, 0, 0, "hold when disabled");
        enable = 1;
        move_right = 0;
        step_frame;
        verify_pose(80, 424, 0, 1, "ground detected");

        move_right = 1;
        for (frame = 1; frame <= 20; frame = frame + 1) begin
            step_frame;
            expected_x = 80 + 3 * frame;
            if (expected_x > 140)
                expected_x = 140;
            verify_pose(expected_x, 424, 0, 1, "walk against rightward wall");
        end
        $display("S2-01 rightward wall expected_x=140 actual_x=%0d", x);

        move_left = 1;
        step_frame;
        verify_pose(140, 424, 0, 1, "both directions cancel");
        move_right = 0;
        step_frame;
        verify_pose(137, 424, 0, 1, "walk away from wall");
        move_left = 0;

        jump = 1;
        step_frame;
        verify_pose(137, 416, -8, 0, "jump impulse");
        jump = 0;
        expected_y = 416;
        expected_velocity = -8;
        for (frame = 2; frame <= 34; frame = frame + 1) begin
            if (frame % 2 == 1)
                expected_velocity = expected_velocity + 1;
            expected_y = expected_y + expected_velocity;
            step_frame;
            if (frame < 34)
                verify_pose(137, expected_y, expected_velocity, 0, "half-gravity jump trajectory");
            else
                verify_pose(137, 424, 0, 1, "land on ground");
        end
        $display("S2-02 jump landing expected_y=424 actual_y=%0d velocity=%0d grounded=%b",
                 y, velocity_y, grounded);

        spawn_x = 200;
        enable = 0;
        reload = 1;
        @(negedge clk);
        verify_pose(137, 424, 0, 1, "reload waits for frame_tick");
        step_frame;
        verify_pose(200, 424, 0, 0, "reload takes priority when disabled");
        reload = 0;
        enable = 1;
        move_left = 1;
        repeat (13) step_frame;
        verify_pose(192, 424, 0, 1, "walk against leftward wall");
        move_left = 0;
        $display("S2-03 leftward wall expected_x=192 actual_x=%0d", x);

        // 在出生点上方放一行顶板，起跳时应贴住下沿。
        solid_tiles[12 * 20 + 6] = 1'b1;
        spawn_x = 196;
        reload = 1;
        step_frame;
        reload = 0;
        step_frame;
        jump = 1;
        step_frame;
        jump = 0;
        step_frame;
        verify_pose(196, 416, 0, 0, "head bumps ceiling");

        // 地面在第 10、11 列断开，走到坑中央再等待下落。
        solid_tiles[12 * 20 + 6] = 1'b0;
        solid_tiles[14 * 20 + 10] = 1'b0;
        solid_tiles[14 * 20 + 11] = 1'b0;
        spawn_x = 300;
        reload = 1;
        step_frame;
        reload = 0;
        move_right = 1;
        repeat (8) step_frame;
        verify_pose(324, 426, 1, 0, "fall into pit");
        move_right = 0;
        repeat (20) step_frame;
        check(dead && !grounded && !death_now, "fall emits one death event and waits for respawn");
        while (dead) step_frame;
        check(invulnerable, "respawn grants temporary invulnerability");
        verify_pose(300, 424, 0, 0, "pit respawn at own spawn and stops falling");
        $display("S2-04 pit respawn expected=(300,424,0,0) actual=(%0d,%0d,%0d,%b)",
                 x, y, velocity_y, grounded);

        spawn_x = 619;
        reset = 1;
        @(negedge clk);
        verify_pose(619, 424, 0, 0, "reset works apart from frame_tick");
        reset = 0;
        move_right = 1;
        step_frame;
        verify_pose(620, 424, 0, 1, "right screen clamp");
        spawn_x = 2;
        move_right = 0;
        move_left = 1;
        reload = 1;
        step_frame;
        reload = 0;
        step_frame;
        verify_pose(0, 424, 0, 1, "left screen clamp");

        move_left = 0;
        solid_tiles = 300'b0;
        solid_tiles[280 +: 20] = 20'hfffff;
        spawn_x = 200; reload = 1; step_frame; reload = 0;
        spring_enabled = 1;
        step_frame; step_frame;
        verify_pose(200, 413, -11, 0, "spring uses v4 impulse");
        repeat (5) step_frame;
        jump = 1; step_frame;
        check(velocity_y == -8, "first aerial press gives second jump");
        jump = 0; step_frame;
        jump = 1; step_frame;
        check(velocity_y == -7, "second aerial press does not give a third jump");
        jump = 0; spring_enabled = 0;

        spawn_x = 100; portals_enabled = 1; reload = 1; step_frame; reload = 0;
        step_frame; step_frame;
        verify_pose(482, 424, 0, 1, "portal A to B aligns feet");
        repeat (22) step_frame;
        verify_pose(482, 424, 0, 1, "standing in exit cannot loop after cooldown");
        move_right = 1; repeat (5) step_frame; move_right = 0; step_frame;
        move_left = 1; repeat (3) step_frame; move_left = 0;
        verify_pose(98, 424, 0, 1, "after leaving portal, entering B returns to A");

        portals_enabled = 0; hazard = 1; step_frame;
        check(dead && death_frames == 20, "hazard begins a 20-frame death animation");
        repeat (20) step_frame;
        check(!dead && invulnerable && x == spawn_x, "per-player checkpoint respawn");
        repeat (59) step_frame;
        check(!dead && invulnerable, "hazard ignored during active immunity");
        step_frame;
        check(!invulnerable && !dead, "immunity expires at exactly 60 frames");
        step_frame;
        check(dead, "hazard detected again after immunity expires");
        hazard = 0;
        repeat (20) step_frame;
        check(invulnerable, "hard hazard test starts with respawn immunity");
        instant_death = 1; step_frame; instant_death = 0;
        check(dead, "hard hazard kills even during respawn immunity");

        // Phase 2 unit checks: head-stack, heavy box, wind_right, inverted ceiling
        hazard = 0;
        solid_tiles = 300'b0;
        solid_tiles[280 +: 20] = 20'hfffff;
        head_present = 2'b01; head_x = {10'd0, 10'd160}; head_y = {10'd0, 10'd424};
        spawn_x = 10'd160; spawn_y = 10'd424; reload = 1; step_frame; reload = 0;
        step_frame; jump = 1; step_frame; jump = 0;
        repeat (35) step_frame;
        verify_pose(160, 400, 0, 1, "head-stacking lands on teammate head");
        head_present = 2'b00;

        box_present = 1; box_left = 10'd192;
        spawn_x = 10'd164; reload = 1; step_frame; reload = 0;
        move_right = 1; repeat (4) step_frame; move_right = 0;
        verify_pose(172, 424, 0, 1, "heavy crate blocks rightward walk");
        jump = 1; step_frame; jump = 0;
        move_right = 1; repeat (12) step_frame; move_right = 0;
        repeat (28) step_frame;
        check(y == 392 && grounded && x >= 192 && x < 224, "player stands cleanly on heavy crate");
        box_present = 0;

        wind_right = 1; spawn_x = 10'd220; reload = 1; step_frame; reload = 0;
        step_frame;
        verify_pose(222, 424, 0, 1, "wind drifts idle player +2px/frame");
        wind_right = 0;

        // Inverted gravity: row 12 in reversed_tiles corresponds to physical Row 2 ceiling (y=96)
        solid_tiles = 300'b0;
        solid_tiles[12 * 20 +: 20] = 20'hfffff;
        spawn_x = 10'd200; spawn_y = 10'd200; reload = 1; step_frame; reload = 0;
        inverted = 1;
        repeat (25) step_frame;
        check(y == 96 && grounded, "inverted gravity adheres cleanly to Row 2 ceiling");
        jump = 1; step_frame; jump = 0;
        check(y == 104 && !grounded, "inverted jump launches downward away from ceiling");
        inverted = 0;

        // Exact P1/P2/P3 walking cadence.
        solid_tiles = 300'b0;
        solid_tiles[280 +: 20] = 20'hfffff;
        spawn_x = 10'd80; spawn_y = 10'd424; reload = 1; step_frame; reload = 0;
        step_frame;
        move_right = 1;
        step_frame;
        check(x == 83 && gx == 83 && tx == 82, "walk steps P1 3, P2 3, P3 2");
        step_frame;
        check(x == 86 && gx == 85 && tx == 84, "walk steps P1 3, P2 2, P3 2");
        move_right = 0;

        jump = 1; step_frame; jump = 0;
        min_titan_y = ty;
        repeat (33) begin
            step_frame;
            if (ty < min_titan_y)
                min_titan_y = ty;
        end
        check(min_titan_y == 368 && tg && ty == 424, "Titan rises 56 pixels and lands");

        jump = 1; step_frame; jump = 0; repeat (15) step_frame;
        check(y == 352, "Scout reaches the 72-pixel single-jump apex");
        jump = 1; step_frame; jump = 0; repeat (15) step_frame;
        check(y == 280 && double_jump_fx, "Scout reaches 144 pixels after a timed double-jump");

        // One 32-pixel riser, then a separate 64-pixel riser.
        solid_tiles[13 * 20 + 5] = 1'b1;
        spawn_x = 10'd138; reload = 1; step_frame; reload = 0;
        step_frame;
        move_right = 1; jump = 1; step_frame; jump = 0;
        repeat (19) step_frame; move_right = 0;
        repeat (15) step_frame;
        check(ty == 392 && tg && tx + 20 > 160, "Titan climbs a 32-pixel step");
        solid_tiles[12 * 20 + 5] = 1'b1;
        reload = 1; step_frame; reload = 0; step_frame;
        move_right = 1; jump = 1; step_frame; jump = 0;
        repeat (24) step_frame; move_right = 0;
        repeat (8) step_frame;
        check(ty == 424 && tg && tx == 140, "Titan cannot climb a 64-pixel step");
        check(y == 360 && grounded && x + 20 > 160, "Scout climbs a 64-pixel step");

        // Titan is already standing on the last possible near-bank pixel.
        solid_tiles = 300'b0;
        solid_tiles[280 +: 20] = 20'hfffff;
        solid_tiles[290 +: 3] = 3'b0;
        spawn_x = 10'd319; reload = 1; step_frame; reload = 0; step_frame;
        move_right = 1; jump = 1; step_frame; jump = 0;
        repeat (36) step_frame; move_right = 0;
        check(titan_dead, "Titan cannot clear a 96-pixel pit");

        // The P2 glide holds +1 velocity and displaces only every other frame.
        solid_tiles[290 +: 6] = 6'b0;
        reload = 1; step_frame; reload = 0; step_frame;
        move_right = 1; jump = 1; jump_held = 1; step_frame; jump = 0;
        repeat (17) step_frame;
        check(gv == 6'sd1 && g_fx && !gg, "phase glide starts at the jump apex");
        glide_start_y = gy;
        glide_start_x = gx;
        repeat (64) step_frame;
        check(gv == 6'sd1 && g_fx && !gg && gy == glide_start_y + 32,
              "P2 glides for over one second at 0.5 px/frame");
        check(gx == glide_start_x + 160 && gx > 512, "P2 glide crosses a 192-pixel pit");
        jump_held = 0;
        repeat (4) step_frame;
        check(gv > 6'sd1 && !g_fx, "releasing jump restores half gravity");
        move_right = 0;
        repeat (20) step_frame;
        check(gg && gy == 424, "P2 lands on the far bank of the 192-pixel pit");

        // Platform riders follow both horizontal and vertical updates.
        solid_tiles = 300'b0;
        spawn_x = 10'd139; spawn_y = 10'd424;
        mplat_present = 2'b01; mplat_w = 20'd64;
        mplat_x = 20'd100; mplat_next_x = 20'd100;
        mplat_y = 20'd448; mplat_next_y = 20'd448;
        reload = 1; step_frame; reload = 0; step_frame;
        verify_pose(139, 424, 0, 1, "stationary moving-platform support");
        mplat_next_x = 20'd102; step_frame; mplat_x = mplat_next_x;
        verify_pose(141, 424, 0, 1, "horizontal platform carries by two pixels");
        mplat_next_y = 20'd446; step_frame; mplat_y = mplat_next_y;
        verify_pose(141, 422, 0, 1, "rising platform carries by two pixels");
        mplat_next_y = 20'd448; step_frame; mplat_y = mplat_next_y;
        verify_pose(141, 424, 0, 1, "descending platform carries by two pixels");
        mplat_next_x = 20'd100; step_frame; mplat_x = mplat_next_x;
        solid_tiles[13 * 20 + 5] = 1'b1;
        mplat_next_x = 20'd102; step_frame; mplat_x = mplat_next_x;
        verify_pose(140, 424, 0, 1, "platform carry cannot penetrate a solid wall");
        jump = 1; mplat_next_y = 20'd450; step_frame; jump = 0; mplat_y = mplat_next_y;
        check(y == 416 && !grounded, "a platform rider can jump free of a descending platform");

        // A warning brick stays collidable. Core clears the solid mask on collapse.
        solid_tiles = 300'b0;
        mplat_present = 0;
        crumb_present = 3'b001;
        crumb_x = 30'd128; crumb_y = 30'd448;
        reload = 1; step_frame; reload = 0; step_frame;
        verify_pose(139, 424, 0, 1, "crumb supports a player while solid");
        crumb_present = 0;
        step_frame;
        verify_pose(139, 425, 1, 0, "collapsed crumb releases the player");
        crumb_present = 3'b001;
        reload = 1; step_frame; reload = 0; step_frame;
        verify_pose(139, 424, 0, 1, "restored crumb supports the player again");

        solid_tiles[280 +: 20] = 20'hfffff;
        crumb_y = 30'd400;
        reload = 1; step_frame; reload = 0; step_frame;
        jump = 1; step_frame; jump = 0; step_frame;
        verify_pose(139, 416, 0, 0, "solid crumb stops ascent at its underside");
        spawn_x = 10'd105; spawn_y = 10'd400;
        reload = 1; step_frame; reload = 0;
        move_right = 1; repeat (2) step_frame; move_right = 0;
        check(x == 108 && y < 416, "solid crumb blocks horizontal entry");

        // Inverting a platform makes its world-space underside the standing face.
        solid_tiles = 300'b0; crumb_present = 0;
        mplat_present = 2'b01;
        mplat_x = 20'd100; mplat_next_x = 20'd100;
        mplat_y = 20'd100; mplat_next_y = 20'd100;
        spawn_x = 10'd112; spawn_y = 10'd108; inverted = 1;
        reload = 1; step_frame; reload = 0; repeat (2) step_frame;
        verify_pose(112, 108, 0, 1, "inverted platform supports its underside");
        mplat_next_y = 20'd102; step_frame; mplat_y = mplat_next_y;
        verify_pose(112, 110, 0, 1, "inverted platform carries along the physical Y axis");

        // A walk-off grants exactly five subsequent frames to use the ground jump.
        inverted = 0; mplat_present = 0; solid_tiles = 300'b0;
        solid_tiles[14 * 20 + 9] = 1'b1;
        spawn_x = 10'd319; spawn_y = 10'd424;
        reload = 1; step_frame; reload = 0; step_frame;
        move_right = 1; step_frame; move_right = 0;
        check(!grounded && !tg, "stepping off the ledge starts coyote time");
        repeat (4) step_frame;
        jump = 1; step_frame; jump = 0;
        check(velocity_y == -8 && !double_jump_fx && tv == -7 && !tg,
              "fifth airborne frame still accepts a ground jump even for Titan");
        step_frame;
        jump = 1; step_frame; jump = 0;
        check(double_jump_fx && velocity_y == -8, "coyote jump preserves Scout's aerial jump");

        reload = 1; step_frame; reload = 0; step_frame;
        move_right = 1; step_frame; move_right = 0;
        repeat (5) step_frame;
        jump = 1; step_frame; jump = 0;
        check(ty > 424 && !tg, "Titan cannot ground-jump on the sixth airborne frame");
        check(double_jump_fx, "Scout uses its aerial jump once coyote time has expired");

        // Landing on the last buffer frame still makes the jump on the following frame.
        solid_tiles[280 +: 20] = 20'hfffff;
        spawn_x = 10'd80; spawn_y = 10'd412;
        reload = 1; step_frame; reload = 0;
        jump = 1; step_frame; jump = 0;
        repeat (4) step_frame;
        check(!grounded, "early jump remains buffered during descent");
        step_frame;
        check(grounded && tg, "ground contact is resolved before the buffered jump");
        step_frame;
        check(velocity_y == -8 && !double_jump_fx && ty == 417 && !tg,
              "buffered press releases both ground jumps the frame after landing");
        spawn_y = 10'd408;
        reload = 1; step_frame; reload = 0;
        jump = 1; step_frame; jump = 0;
        repeat (12) step_frame;
        check(grounded && tg && ty == 424, "an expired jump buffer does not launch on landing");

        // Either top corner can slide out from a tile for at most three pixels.
        spawn_y = 10'd424;
        solid_tiles[12 * 20 + 5] = 1'b1;
        spawn_x = 10'd142;
        reload = 1; step_frame; reload = 0; step_frame;
        jump = 1; step_frame; jump = 0; step_frame;
        verify_pose(140, 408, -8, 0, "two-pixel right corner correction keeps upward velocity");
        spawn_x = 10'd189;
        reload = 1; step_frame; reload = 0; step_frame;
        jump = 1; step_frame; jump = 0; step_frame;
        verify_pose(192, 408, -8, 0, "three-pixel left corner correction keeps upward velocity");
        spawn_x = 10'd144;
        reload = 1; step_frame; reload = 0; step_frame;
        jump = 1; step_frame; jump = 0; step_frame;
        verify_pose(144, 416, 0, 0, "four-pixel overlap still hits the ceiling");

        $display("PASS: tb_player_move checks=%0d", checks);
        $finish;
    end
endmodule

`default_nettype wire
