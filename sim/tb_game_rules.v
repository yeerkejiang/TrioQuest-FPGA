`timescale 1ns / 1ps
module tb_game_rules;
    reg clk = 0, reset = 1, frame_tick = 0;
    reg start = 0, pause_request = 0, lock_hit = 0, crack_hit = 0;
    reg [2:0] stage_select = 0, star_hits = 0, exit_hit = 0, boss_plates = 0;
    reg [2:0] projectile_hit_p3 = 0;
    wire [2:0] projectile_parryable;
    wire shot_reflected;
    wire [2:0] level, game_state, stars_taken, arrived;
    wire title, playing, paused, passage_open, exit_open, boss_shielded, shield_break_sfx;
    wire [5:0] warp_progress;
    wire [1:0] boss_hp;
    always #5 clk = ~clk;

    game_rules #(.INTRO_FRAMES(2)) dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick),
        .stage_select(stage_select), .start(start), .retry(1'b0), .pause_request(pause_request),
        .p3_center_x(10'd410), .plates_pressed(2'b01),
        .gate_occupied(1'b0), .lock_hit(lock_hit), .crack_hit(crack_hit),
        .exit_hit(exit_hit), .color_hits(3'b0), .star_hits(star_hits), .arena_hits(3'b0),
        .boss_plates(boss_plates), .death_now(3'b0), .jump_now(3'b0),
        .mplat_present(2'b0), .mplat_run(2'b0),
        .mplat_home_x(20'b0), .mplat_home_y(20'b0), .mplat_max_x(20'b0), .mplat_max_y(20'b0),
        .saw_present(2'b0), .saw_home_x(20'b0), .saw_home_y(20'b0), .saw_max_x(20'b0), .saw_max_y(20'b0),
        .crumb_present(3'b0), .crumb_occupied(3'b0), .crumb_blocked(3'b0),
        .turret_present(1'b0), .turret_dir(1'b0), .turret_x(10'b0), .turret_y(10'b0),
        .arena_y(10'd288), .projectile_hit_p3(projectile_hit_p3),
        .level(level), .game_state(game_state), .stars_taken(stars_taken), .arrived(arrived),
        .title(title), .playing(playing), .paused(paused), .passage_open(passage_open),
        .exit_open(exit_open), .warp_progress(warp_progress), .boss_hp(boss_hp),
        .boss_shielded(boss_shielded), .shield_break_sfx(shield_break_sfx),
        .projectile_parryable(projectile_parryable), .shot_reflected(shot_reflected)
    );

    task step_frame;
        begin
            @(negedge clk); frame_tick = 1;
            @(negedge clk); frame_tick = 0;
        end
    endtask

    task check;
        input ok;
        input [511:0] message;
        begin
            if (ok !== 1'b1) begin
                $display("FAIL: tb_game_rules %0s", message);
                $finish;
            end
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        check(title && (level == 1), "reset returns to title");
        reset = 0;
        start = 1; step_frame; start = 0;
        check(game_state == 3, "start enters LOAD");
        repeat (3) step_frame;
        check(playing && passage_open && !exit_open, "L1 game starts; exit still locked");

        star_hits = 3'b001; step_frame; star_hits = 0;
        check(stars_taken == 3'b001, "red star latches");
        pause_request = 1; step_frame; pause_request = 0;
        check(paused, "P toggles pause");
        star_hits = 3'b110; step_frame;
        check(stars_taken == 3'b001, "pause freezes star collection");
        pause_request = 1; step_frame; pause_request = 0;
        step_frame; star_hits = 0;
        check(!paused && stars_taken == 3'b111, "unpause resumes star collection");

        lock_hit = 1; crack_hit = 1; step_frame;
        lock_hit = 0; crack_hit = 0;
        check(exit_open, "lock and crack conditions open exit");
        exit_hit = 3'b011; step_frame;
        check(arrived == 3'b011 && warp_progress == 0, "two players cannot finish");
        exit_hit = 3'b100; step_frame; exit_hit = 0;
        check(arrived == 3'b111 && warp_progress == 1, "the third arrival starts warp");
        repeat (48) step_frame;
        check(level == 2 && game_state == 3, "warp completes and loads the next level");

        stage_select = 5;
        step_frame;
        check(level == 2, "one switch sample is insufficient");
        repeat (4) step_frame;
        check(level == 5 && playing && boss_hp == 3 && boss_shielded, "stable stage switch reaches shielded boss");
        boss_plates = 3'b001; step_frame;
        check(boss_shielded, "a single plate cannot break shield");
        boss_plates = 3'b011; step_frame;
        check(!boss_shielded && shield_break_sfx, "P1 and P2 plates break shield");
        boss_plates = 0;
        repeat (20) step_frame;
        check(projectile_parryable == 3'b001, "low projectile becomes parryable");
        projectile_hit_p3 = 3'b001;
        step_frame; projectile_hit_p3 = 0;
        check(shot_reflected && boss_hp == 3, "P3 reflects the low projectile");
        repeat (25) step_frame;
        check(boss_hp == 2 && !shot_reflected, "the returning projectile damages the Boss");
        $display("PASS: tb_game_rules title, pause, exit, progression, shield, parry and boss damage");
        $finish;
    end
endmodule
