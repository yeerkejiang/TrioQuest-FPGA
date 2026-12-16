// 负责人 A  集成板级时钟、PS/2、JA 三键、音频、以太网预览与 VGA 输出。
`timescale 1ns / 1ps
`default_nettype none

module game_top (
    input wire CLK100MHZ, CPU_RESETN, PS2_CLK, PS2_DATA,
    input wire [3:1] JA,
    input wire [4:0] SW,
    output wire CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0] AN,
    output wire AUD_PWM, AUD_SD,
    output wire [3:0] VGA_R, VGA_G, VGA_B,
    output wire VGA_HS, VGA_VS
`ifdef GAME_ADKEYBOARD
    , input wire AD11P, AD11N, SW15, BTNC,
    output wire [5:0] LED
`else
    , output wire [15:0] LED
`endif
`ifdef GAME_ETH_PREVIEW
    , input wire UART_TXD_IN,
    output wire ETH_REFCLK, ETH_RSTN, ETH_TXEN,
    output wire [1:0] ETH_TXD,
    output wire ETH_MDC,
    inout wire ETH_MDIO
`endif
);
    wire pixel_clk, reset;
`ifdef GAME_VGA_KEYBOARD_DEBUG
    (* MARK_DEBUG = "TRUE" *)
`endif
    wire [7:0] byte_data;
`ifdef GAME_VGA_KEYBOARD_DEBUG
    (* MARK_DEBUG = "TRUE" *)
`endif
    wire byte_valid, byte_error;
    wire [9:0] pixel_x, pixel_y;
    wire active_video, hsync, vsync, frame_tick;
    wire [11:0] rgb;
    (* ASYNC_REG = "TRUE" *) reg [4:0] sw_meta, sw_sync;
    wire [15:0] time_bcd;
    wire [7:0] death_bcd;
    wire [15:0] audio_events;
    wire [2:0] level, stars_taken, player_active;
    wire paused, bgm_muted, boss_shielded, shot_reflected;
    wire bgm_play, bgm_boss;
    wire [1:0] bgm_boss_hp;
    wire pwm_low;

    always @(posedge pixel_clk) begin
        if (reset) begin
            sw_meta <= 0;
            sw_sync <= 0;
        end else begin
            sw_meta <= SW;
            sw_sync <= sw_meta;
        end
    end

    seven_seg display (
        .clk(pixel_clk), .reset(reset), .time_bcd(time_bcd), .death_bcd(death_bcd),
        .segments_n({CA, CB, CC, CD, CE, CF, CG}), .point_n(DP), .an_n(AN)
    );

    pwm_audio audio (
        .clk(pixel_clk), .reset(reset), .frame_tick(frame_tick),
        .event_pulse(audio_events), .core_combo(4'd0),
        .core_holding(1'b0), .vol_half(sw_sync[4]),
        .bgm_play(bgm_play), .bgm_boss(bgm_boss), .boss_hp(bgm_boss_hp),
        .pwm_low(pwm_low), .amp_enable(AUD_SD)
    );
    assign AUD_PWM = pwm_low ? 1'b0 : 1'bz;
    (* IOB = "TRUE" *) reg [11:0] video_rgb;
    (* IOB = "TRUE" *) reg video_hsync, video_vsync;

    pixel_clock_reset board_clock (
        .clk100(CLK100MHZ), .reset_n(CPU_RESETN), .pixel_clk(pixel_clk), .reset(reset)
    );

    ps2_rx keyboard (
        .clk(pixel_clk), .reset(reset), .ps2_clk(PS2_CLK), .ps2_data(PS2_DATA),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error)
    );

    vga_timing timing (
        .pixel_clk(pixel_clk), .reset(reset), .pixel_x(pixel_x), .pixel_y(pixel_y),
        .active_video(active_video), .hsync(hsync), .vsync(vsync), .frame_tick(frame_tick)
    );

`ifdef GAME_ETH_PREVIEW
    wire [11:0] pc_keys_down, pc_keys_pressed;
    pc_keyboard_uart pc_keyboard (
        .clk(pixel_clk), .reset(reset), .rx(UART_TXD_IN),
        .keys_down(pc_keys_down), .keys_pressed(pc_keys_pressed)
    );
`endif

    wire [2:0] game_pad_n;
`ifdef GAME_ADKEYBOARD
    wire [2:0] analog_pad_n;
    adkeyboard analog_pad (
        .clk(pixel_clk), .frame_tick(frame_tick), .game_reset(reset),
        .ad11p(AD11P), .ad11n(AD11N), .calibrate(SW15), .capture(BTNC),
        .pad_n(analog_pad_n), .led(LED)
    );
    assign game_pad_n = JA & analog_pad_n;
`else
    assign game_pad_n = JA;
`endif

    game_core core (
        .clk(pixel_clk), .reset(reset), .frame_tick(frame_tick),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error),
`ifdef GAME_ETH_PREVIEW
        .pc_keys_down(pc_keys_down), .pc_keys_pressed(pc_keys_pressed),
`endif
        .pad_n(game_pad_n), .stage_select(sw_sync[2:0]), .bgm_mute_sw(sw_sync[3]),
        .pixel_x(pixel_x), .pixel_y(pixel_y),
        .active_video(active_video), .rgb(rgb), .time_bcd(time_bcd),
        .death_bcd(death_bcd), .audio_events(audio_events),
        .bgm_play(bgm_play), .bgm_boss(bgm_boss), .bgm_boss_hp(bgm_boss_hp),
        .level(level), .stars_taken(stars_taken), .paused(paused),
        .bgm_muted(bgm_muted), .boss_shielded(boss_shielded), .shot_reflected(shot_reflected),
        .player_active(player_active)
    );

`ifdef GAME_ETH_PREVIEW
    wire eth_clk, eth_reset, slow_link;
    game_eth_clock ethernet_clock (
        .clk100(CLK100MHZ), .pixel_reset(reset), .eth_clk(eth_clk),
        .eth_reset(eth_reset), .phy_refclk(ETH_REFCLK), .phy_reset_n(ETH_RSTN)
    );
    game_phy_status phy_status (
        .eth_clk(eth_clk), .phy_reset_n(ETH_RSTN), .mdc(ETH_MDC),
        .mdio(ETH_MDIO), .slow_link(slow_link)
    );
    // Match the RGB output register with one pixel of coordinate/control delay.
    // This keeps the renderer's long color path out of the RMII row RAM input.
    reg [9:0] preview_x, preview_y;
    reg preview_active, preview_frame_tick;
    // The Ethernet copy drives fabric. Keep the VGA registers dedicated to OLOGIC.
    (* DONT_TOUCH = "TRUE" *) reg [11:0] preview_rgb;
    always @(posedge pixel_clk) begin
        preview_rgb <= reset ? 12'h000 : rgb;
        preview_x <= pixel_x;
        preview_y <= pixel_y;
        preview_active <= active_video;
        preview_frame_tick <= frame_tick;
    end

    vga_udp_tx ethernet_preview (
        .pixel_clk(pixel_clk), .pixel_reset(reset), .active_video(preview_active),
        .frame_tick(preview_frame_tick), .x(preview_x), .y(preview_y), .rgb(preview_rgb),
        .eth_clk(eth_clk), .eth_reset(eth_reset), .slow_link(slow_link), .txd(ETH_TXD), .txen(ETH_TXEN)
    );
`endif

    // The reset is sampled with RGB and sync so each pad can use OLOGIC.
    always @(posedge pixel_clk) begin
        video_rgb <= reset ? 12'h000 : rgb;
        video_hsync <= reset || hsync;
        video_vsync <= reset || vsync;
    end

    assign {VGA_R, VGA_G, VGA_B} = video_rgb;
    assign VGA_HS = video_hsync;
    assign VGA_VS = video_vsync;

`ifndef GAME_ADKEYBOARD
    reg [2:0] ps2_blink;
    reg ps2_error_latched;
    reg [5:0] diag_frame;
    wire link_10m;
`ifdef GAME_ETH_PREVIEW
    (* ASYNC_REG = "TRUE" *) reg [1:0] slow_link_sync;
    always @(posedge pixel_clk)
        slow_link_sync <= reset ? 2'b00 : {slow_link_sync[0], slow_link};
    assign link_10m = slow_link_sync[1];
`else
    assign link_10m = 1'b0;
`endif

    always @(posedge pixel_clk) begin
        if (reset) begin
            ps2_blink <= 0;
            ps2_error_latched <= 0;
            diag_frame <= 0;
        end else begin
            if (byte_valid)
                ps2_blink <= 3'd7;
            else if (frame_tick && ps2_blink != 0)
                ps2_blink <= ps2_blink - 1'b1;
            if (byte_error)
                ps2_error_latched <= 1;
            if (frame_tick)
                diag_frame <= diag_frame + 1'b1;
        end
    end

    // [15:0] heartbeat, boss_shielded, shot_reflected, half_vol, 10M_link, pause, mute, 0,
    //        three exclusive stars_taken (gold/cyan/red), three active controls, PS/2 error, PS/2 activity.
    assign LED = {diag_frame[5], boss_shielded, shot_reflected, sw_sync[4],
                  link_10m, paused, bgm_muted, 1'b0,
                  stars_taken, player_active, ps2_error_latched, (ps2_blink != 0)};
`endif
endmodule

`default_nettype wire
