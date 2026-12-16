`timescale 1ns / 1ps
`default_nettype none

module tb_game_draw;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg active_video = 1'b1;
    reg [9:0] pixel_x = 10'd0, pixel_y = 10'd0;
    reg [2:0] game_state = 3'd0;
    reg [2:0] level = 3'd1;
    reg [299:0] solid_tiles = 300'd0;
    reg [29:0] player_x = {10'd176, 10'd120, 10'd120};
    reg [29:0] player_y = {10'd424, 10'd424, 10'd400};
    reg [2:0] star_present = 3'b000;
    reg [29:0] star_x = {10'd450, 10'd350, 10'd260};
    reg [29:0] star_y = {3{10'd250}};
    reg [3:0] total_stars = 4'd0;
    reg [7:0] total_deaths = 8'd0;
    reg boss_active = 1'b0;
    reg boss_shielded = 1'b0;
    reg [2:0] fball_active = 3'b000;
    reg [2:0] fball_parryable = 3'b000;
    reg fball_reflected = 1'b0;
    reg paused = 1'b0;
    wire [11:0] rgb;
    integer checks = 0;

    always #20 clk = ~clk;

    game_draw dut (
        .clk(clk), .reset(reset), .frame_tick(1'd0),
        .pixel_x(pixel_x), .pixel_y(pixel_y), .active_video(active_video),
        .game_state(game_state), .level(level), .arrived(3'd0),
        .remaining(9'd0), .passage_open(1'd0), .locked(1'd0),
        .total_stars(total_stars), .total_deaths(total_deaths), .elapsed_min(6'd0),
        .elapsed_sec(6'd0), .solid_tiles(solid_tiles), .player_x(player_x),
        .player_y(player_y), .move_left(3'd0), .move_right(3'd0),
        .grounded(3'b111), .player_invuln(3'd0), .player_dead(3'd0),
        .p1_djump_used(1'd0), .death_burst_timer(4'd0), .death_x(10'd0),
        .death_y(10'd0), .death_pid(2'd0), .shake_timer(4'd0),
        .plate_present(3'd0), .plate_pressed(3'd0), .plate_heavy(3'd0),
        .plate_color(6'd0), .plate_x(30'd0), .plate_y(30'd0),
        .gate_present(3'd0), .gate_open(3'd0), .gate_color(6'd0),
        .gate_x(30'd0), .gate_y(30'd0), .gate_h(30'd0),
        .bridge_present(1'd0), .bridge_x(10'd0), .bridge_y(10'd0),
        .bridge_w(10'd0), .lock_present(1'd0), .lock_x(10'd0),
        .lock_y(10'd0), .exit_present(1'd0), .exit_x(10'd0),
        .exit_y(10'd0), .blue_wall_present(2'd0), .blue_wall_x(20'd0),
        .blue_wall_y(20'd0), .blue_wall_h(20'd0), .crack_present(4'd0),
        .crack_x(40'd0), .crack_y(40'd0), .spring_present(3'd0),
        .spring_bounce(3'd0), .spring_x(30'd0), .spring_y(30'd0),
        .star_present(star_present), .star_x(star_x), .star_y(star_y),
        .spike_present(4'd0), .spike_phase(2'd0), .spike_x(40'd0),
        .spike_y(40'd0), .portal_present(1'd0), .portal_flash(1'd0),
        .portal_a_x(10'd0), .portal_a_y(10'd0), .portal_b_x(10'd0),
        .portal_b_y(10'd0), .dark_mode(1'd0), .lava_active(1'd0),
        .lava_y(10'd0), .boss_active(boss_active), .boss_x(10'd296),
        .boss_y(10'd100), .boss_hp(2'd2), .boss_hit_flash(1'd0),
        .fball_active(fball_active), .fball_x({20'd0, 10'd200}), .fball_y({20'd0, 10'd200}),
        .box_present(1'd0), .box_x(10'd0), .box_y(10'd0),
        .box_push_state(2'd0), .grav_sw_present(1'd0), .grav_sw_x(10'd0),
        .grav_sw_y(10'd0), .player_grav_inv(3'd0), .wind_present(1'd0),
        .wind_x(10'd0), .wind_y(10'd0), .wind_w(10'd0),
        .wind_h(10'd0), .wind_dir(2'd0), .grav_sw2_present(1'd0),
        .grav_sw2_x(10'd0), .grav_sw2_y(10'd0), .blue_wall_lethal(2'd0),
        .spike_suppressed(4'd0), .portal_active(1'd0), .p2_gliding(1'd0),
        .p3_shield_fx(1'd0), .blue_wall_jammed(2'd0), .p2_jam_fx(1'd0),
        .p3_shield_ready(1'd0), .mplat_present(2'd0), .mplat_x(20'd0),
        .mplat_y(20'd0), .mplat_w(20'd0), .saw_present(2'd0),
        .saw_x(20'd0), .saw_y(20'd0), .crumb_present(3'd0),
        .crumb_state(6'd0), .crumb_x(30'd0), .crumb_y(30'd0),
        .turret_present(1'd0), .turret_x(10'd0), .turret_y(10'd0),
        .turret_dir(1'd0), .exit_open(1'd0), .warp_progress(6'd0),
        .fball_parryable(fball_parryable), .fball_reflected(fball_reflected), .boss_shielded(boss_shielded),
        .bgm_muted(1'd0), .paused(paused), .single_stage_mode(1'd0),
        .flash_white(1'd0), .rgb(rgb)
    );

    // A 级在 x-1 拍预取，当前 x 拍的 B 级颜色由 rgb 给出。
    task check_pixel;
        input [9:0] x, y;
        input [11:0] expected;
        input [8*32-1:0] label;
        begin
            @(negedge clk);
            pixel_x = x - 10'd1;
            pixel_y = y;
            @(posedge clk);
            pixel_x <= x;
            #1;
            if (rgb !== expected)
                $fatal(1, "FAIL: tb_game_draw %0s x=%0d y=%0d expected=%03h got=%03h", label, x, y, expected, rgb);
            checks = checks + 1;
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset = 1'b0;
        check_pixel(152, 60, 12'hfe4, "title border");
        check_pixel(104, 200, 12'hf54, "title red card");
        check_pixel(260, 200, 12'h3df, "title cyan card");
        check_pixel(416, 200, 12'hfc3, "title gold card");

        game_state = 3'd2;
        solid_tiles[280 +: 20] = 20'hfffff;
        check_pixel(100, 448, 12'h5c6, "stage one ground");
        check_pixel(130, 414, 12'hf54, "P1");
        check_pixel(130, 440, 12'h3df, "P2");
        check_pixel(186, 436, 12'hfc3, "P3");
        active_video = 1'b0;
        check_pixel(130, 414, 12'h000, "VGA blanking");
        active_video = 1'b1;

        star_present = 3'b111;
        check_pixel(268, 259, 12'hf43, "red star");
        check_pixel(358, 259, 12'h3ef, "cyan star");
        check_pixel(458, 259, 12'hfe3, "gold star");
        check_pixel(508, 19, 12'h223, "red HUD before pickup");
        star_present = 3'b110;
        check_pixel(508, 19, 12'hfff, "red HUD after pickup");
        check_pixel(524, 19, 12'h223, "cyan HUD stays unlit");
        paused = 1'b1;
        check_pixel(230, 186, 12'h4ff, "pause overlay");
        check_pixel(130, 414, 12'h722, "pause darkens player area");
        paused = 1'b0;
        star_present = 3'b000;

        level = 3'd5;
        boss_active = 1'b1;
        boss_shielded = 1'b1;
        check_pixel(291, 122, 12'hf54, "boss red shield");
        check_pixel(349, 126, 12'h3ef, "boss cyan shield");
        boss_shielded = 1'b0;
        check_pixel(326, 90, 12'hfe3, "boss opening reticle");
        fball_active = 3'b001;
        check_pixel(210, 206, 12'hfe4, "ordinary fireball");
        fball_parryable = 3'b001;
        check_pixel(210, 206, 12'hc4f, "parryable fireball");
        fball_reflected = 1'b1;
        check_pixel(210, 206, 12'hfff, "reflected fireball");

        game_state = 3'd4;
        total_stars = 4'd14;
        total_deaths = 8'd2;
        check_pixel(120, 200, 12'hfe4, "win card");
        check_pixel(384, 164, 12'hfe4, "third rating star lit");
        total_stars = 4'd2;
        total_deaths = 8'd25;
        check_pixel(384, 164, 12'h234, "third rating star unlit");

        $display("PASS: tb_game_draw %0d pixels, title, players, stars, HUD, blanking, boss and win", checks);
        $finish;
    end
endmodule

`default_nettype wire
