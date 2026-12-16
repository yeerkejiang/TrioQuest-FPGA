// 负责人 C  像素艺术风格 VGA 前端渲染引擎 v5.1（三色专属星星 + Boss 破盾弹反 + 暂停/静音 HUD + 单关评星）。
// 结构：平衡两级流水（零像素延迟，针对 25.2 MHz 深度优化关键路径）。
//   A 级：按下一像素坐标 (nx, ny)（带震屏偏移）并行预取：
//         1) 地形瓦片 (solid/up/dn) 与门框占位 (in_gate)
//         2) 全部场景交互机关 (16 类：地刺/弹簧/踏板/重力开关/重箱/锁晶石/科幻量子出口门/双向传送门/能量桥/蓝光墙含EMP抑场/三色门/裂砖/移动悬浮平台/塌陷脆砖/脉冲炮塔/风区) -> q_prop_hit/rgb
//         3) 全部前景动态精灵 (量子吸入牵引场与星芒/巡逻电锯/火球/死亡爆裂碎片/3 角色含倒挂镜像、叠罗汉、反重力停泊与 4 级量子坍缩/皇冠/P1 二段跳光环/P2 滑翔翼与 EMP 光环/P3 泰坦护盾就绪与格挡光环/3 颗星星/48x48 熔岩巨像 Boss) -> q_fg_hit/rgb
//         4) L3 手电筒四级圆光圈 (P1 广角斥候视野，q_light)、共享单字模+标题阴影解码器、星空/极光/天体/云层/远山/粒子/通关立绘与评星
//   B 级：并行生成背景+砖石+岩浆+暗化、独立 HUD（含 WARP! 闪烁与倒挂紫边指示）、独立顶栏丝带/Boss 血条与标题/开场/通关覆盖层，
//         彻底消除串行大优先级链，确保 WNS 裕量充裕、零 Latch、零 DSP、零 BRAM。
// 接口冻结文档：v3_接口契约.md + v4_接口契约.md（Verilog-2005）。
`timescale 1ns / 1ps
`default_nettype none

module game_draw (
    input wire        clk,
    input wire        reset,
    input wire        frame_tick,
    input wire [9:0]  pixel_x,
    input wire [9:0]  pixel_y,
    input wire        active_video,

    // 游戏主状态、关卡与统计
    input wire [2:0]  game_state,        // 0=TITLE, 1=STAGE_INTRO, 2=PLAY, 3=LOAD, 4=WIN
    input wire [2:0]  level,             // 1..5
    input wire [2:0]  arrived,
    input wire [8:0]  remaining,
    input wire        passage_open,
    input wire        locked,
    input wire [3:0]  total_stars,       // 0..15
    input wire [7:0]  total_deaths,      // 0..99
    input wire [5:0]  elapsed_min,       // 0..59
    input wire [5:0]  elapsed_sec,       // 0..59

    // 20x15 实心瓦片地图
    input wire [299:0] solid_tiles,

    // 三名角色状态（20x24）
    input wire [29:0] player_x,
    input wire [29:0] player_y,
    input wire [2:0]  move_left,
    input wire [2:0]  move_right,
    input wire [2:0]  grounded,
    input wire [2:0]  player_invuln,
    input wire [2:0]  player_dead,
    input wire        p1_djump_used,

    // 死亡碎片爆炸与震屏特效
    input wire [3:0]  death_burst_timer,
    input wire [9:0]  death_x,
    input wire [9:0]  death_y,
    input wire [1:0]  death_pid,
    input wire [3:0]  shake_timer,

    // 踏板（最多 3 个：A/B/C）
    input wire [2:0]  plate_present,
    input wire [2:0]  plate_pressed,
    input wire [2:0]  plate_heavy,
    input wire [5:0]  plate_color,
    input wire [29:0] plate_x,
    input wire [29:0] plate_y,

    // 机械门 / 三色门（最多 3 扇）
    input wire [2:0]  gate_present,
    input wire [2:0]  gate_open,
    input wire [5:0]  gate_color,
    input wire [29:0] gate_x,
    input wire [29:0] gate_y,
    input wire [29:0] gate_h,

    // 能量桥（最多 1 座）
    input wire        bridge_present,
    input wire [9:0]  bridge_x,
    input wire [9:0]  bridge_y,
    input wire [9:0]  bridge_w,

    // 锁晶石与出口传送门
    input wire        lock_present,
    input wire [9:0]  lock_x,
    input wire [9:0]  lock_y,
    input wire        exit_present,
    input wire [9:0]  exit_x,
    input wire [9:0]  exit_y,

    // 蓝色能量光墙（P2 穿透，最多 2 道）
    input wire [1:0]  blue_wall_present,
    input wire [19:0] blue_wall_x,
    input wire [19:0] blue_wall_y,
    input wire [19:0] blue_wall_h,

    // 可撞碎裂砖（P3 撞碎，最多 4 块 32x32）
    input wire [3:0]  crack_present,
    input wire [39:0] crack_x,
    input wire [39:0] crack_y,

    // 弹簧跳板（最多 3 个）
    input wire [2:0]  spring_present,
    input wire [2:0]  spring_bounce,
    input wire [29:0] spring_x,
    input wire [29:0] spring_y,

    // 本关收集星星（最多 3 颗，16x16）
    input wire [2:0]  star_present,
    input wire [29:0] star_x,
    input wire [29:0] star_y,

    // 周期伸缩地刺（最多 4 组）
    input wire [3:0]  spike_present,
    input wire [1:0]  spike_phase,
    input wire [39:0] spike_x,
    input wire [39:0] spike_y,

    // 双向紫色传送门（1 对 A<->B，每座 24x36）
    input wire        portal_present,
    input wire        portal_flash,
    input wire [9:0]  portal_a_x,
    input wire [9:0]  portal_a_y,
    input wire [9:0]  portal_b_x,
    input wire [9:0]  portal_b_y,

    // L3 手电筒黑暗视野开关
    input wire        dark_mode,

    // L5 岩浆涨潮与熔岩巨像 Boss
    input wire        lava_active,
    input wire [9:0]  lava_y,
    input wire        boss_active,
    input wire [9:0]  boss_x,
    input wire [9:0]  boss_y,
    input wire [1:0]  boss_hp,
    input wire        boss_hit_flash,
    input wire [2:0]  fball_active,
    input wire [29:0] fball_x,
    input wire [29:0] fball_y,

    // ---- v3.0 Phase 2 新增端口（追加在 fball_y 之后、rgb 之前） ----
    // L2 双人合推重箱（32x32，box_x/box_y 为左上角）
    input wire        box_present,
    input wire [9:0]  box_x,
    input wire [9:0]  box_y,
    input wire [1:0]  box_push_state,

    // L4 重力反转开关（24x24，左上角）与各角色倒挂标志
    input wire        grav_sw_present,
    input wire [9:0]  grav_sw_x,
    input wire [9:0]  grav_sw_y,
    input wire [2:0]  player_grav_inv,

    // L4 风区（矩形区域 [wind_x..+wind_w, wind_y..+wind_h]，流动风纹）
    input wire        wind_present,
    input wire [9:0]  wind_x,
    input wire [9:0]  wind_y,
    input wire [9:0]  wind_w,
    input wire [9:0]  wind_h,
    input wire [1:0]  wind_dir,

    // L4 第二枚重力恢复开关（24x24，可选；未用接 0）
    input wire        grav_sw2_present,
    input wire [9:0]  grav_sw2_x,
    input wire [9:0]  grav_sw2_y,

    // ---- v3.5 角色强化与陷阱扩展端口 ----
    input wire [1:0]  blue_wall_lethal,  // 1=致命相位激光(仅P2免疫), 0=普通蓝光墙
    input wire [3:0]  spike_suppressed,  // 1=被P3铁靴踩压缩回的地刺
    input wire        portal_active,     // 1=已通电激活的传送门, 0=未通电休眠态
    input wire        p2_gliding,        // 1=P2 空中展开青色相位光翼缓降
    input wire        p3_shield_fx,      // 1=P3 泰坦重甲金光护盾光环

    // ---- v4.0 协作平衡、新陷阱与终点量子吸入扩展端口 ----
    input wire [1:0]  blue_wall_jammed,  // 1=被 P2 EMP 抑场压制为安全虚影的激光
    input wire        p2_jam_fx,         // 1=P2 周身展开青色 EMP 相位干扰光环
    input wire        p3_shield_ready,   // 1=P3 冷却式泰坦光盾就绪, 0=冷却充能中

    // 往复移动悬浮平台（最多 2 座，[x..x+w-1, y..y+11]）
    input wire [1:0]  mplat_present,
    input wire [19:0] mplat_x,
    input wire [19:0] mplat_y,
    input wire [19:0] mplat_w,

    // 轨道巡逻电锯（最多 2 枚，每枚 20x20）
    input wire [1:0]  saw_present,
    input wire [19:0] saw_x,
    input wire [19:0] saw_y,

    // 踩踏塌陷脆砖（最多 3 组，每组 32x16；state: 0=完整,1=抖动预警,2=塌陷隐藏）
    input wire [2:0]  crumb_present,
    input wire [5:0]  crumb_state,
    input wire [29:0] crumb_x,
    input wire [29:0] crumb_y,

    // 定点脉冲炮塔（最多 1 座，20x18，dir: 0=向右,1=向左）
    input wire        turret_present,
    input wire [9:0]  turret_x,
    input wire [9:0]  turret_y,
    input wire        turret_dir,

    // 科幻量子出口门解锁态与 48 帧三人吸入进度
    input wire        exit_open,         // 1=出口已解锁可吸入, 0=封印待机态
    input wire [5:0]  warp_progress,     // 0=未触发, 1..48=量子牵引吸入进度

    // ---- v5.1 增量端口（Boss 破盾弹反 + 静音/暂停/单关评星/受击闪白） ----
    input wire [2:0]  fball_parryable,   // 对应 fball_active[2:0]: 1=紫金可弹反核心弹, 0=普通火球
    input wire        fball_reflected,   // 1=fball[0] 已被 P3 盾反，正高速飞回命中 Boss
    input wire        boss_shielded,     // 1=Boss 红青能量护罩开启，需 P1+P2 踩板破盾
    input wire        bgm_muted,         // 1=BGM 当前静音, 顶栏 M:BGM 变灰并加删除线
    input wire        paused,            // 1=P 键暂停, 画面压暗并叠加 PAUSED 浮窗
    input wire        single_stage_mode, // 1=SW[2:0] 选关模式 (WIN 显示 XX/03 并按单关评星)
    input wire        flash_white,       // 1=Boss 受击瞬间微闪白

    output reg [11:0] rgb
);
    localparam [9:0] HUD_HEIGHT = 10'd40;
    localparam [9:0] PLAYER_WIDTH = 10'd20, PLAYER_HEIGHT = 10'd24;
    localparam [9:0] H_LAST = 10'd799, V_LAST = 10'd524;

    localparam [2:0]
        ST_TITLE = 3'd0,
        ST_INTRO = 3'd1,
        ST_PLAY  = 3'd2,
        ST_LOAD  = 3'd3,
        ST_WIN   = 3'd4;

    localparam [5:0]
        CH_SPC = 6'd0,
        CH_0 = 6'd1,  CH_1 = 6'd2,  CH_2 = 6'd3,  CH_3 = 6'd4,  CH_4 = 6'd5,
        CH_5 = 6'd6,  CH_6 = 6'd7,  CH_7 = 6'd8,  CH_8 = 6'd9,  CH_9 = 6'd10,
        CH_A = 6'd11, CH_B = 6'd12, CH_C = 6'd13, CH_D = 6'd14, CH_E = 6'd15,
        CH_F = 6'd16, CH_G = 6'd17, CH_H = 6'd18, CH_I = 6'd19, CH_J = 6'd20,
        CH_K = 6'd21, CH_L = 6'd22, CH_M = 6'd23, CH_N = 6'd24, CH_O = 6'd25,
        CH_P = 6'd26, CH_Q = 6'd27, CH_R = 6'd28, CH_S = 6'd29, CH_T = 6'd30,
        CH_U = 6'd31, CH_V = 6'd32, CH_W = 6'd33, CH_X = 6'd34, CH_Y = 6'd35,
        CH_Z = 6'd36,
        CH_EXC = 6'd37, CH_COL = 6'd38, CH_SLH = 6'd39, CH_DSH = 6'd40,
        CH_DOT = 6'd41, CH_PLS = 6'd42;

    wire is_title = (game_state == ST_TITLE);
    wire is_intro = (game_state == ST_INTRO);
    wire is_play  = (game_state == ST_PLAY) || (game_state == ST_LOAD);
    wire is_win   = (game_state == ST_WIN);
    wire [2:0] eff_level = is_title ? 3'd1 : ((level >= 3'd1 && level <= 3'd5) ? level : 3'd1);
    wire is_paused = is_play && paused;

    // ------------------------------------------------------------------
    // 帧级动画与震屏偏移状态
    // ------------------------------------------------------------------
    reg [7:0] anim_frame;
    reg [7:0] cloud_pos;
    reg [2:0] player_facing;

    integer p_idx;
    always @(posedge clk) begin
        if (reset) begin
            anim_frame <= 8'd0;
            cloud_pos <= 8'd0;
            player_facing <= 3'b000;
        end else if (frame_tick) begin
            anim_frame <= anim_frame + 8'd1;
            if (!is_paused) begin
                if (anim_frame[1:0] == 2'b11)
                    cloud_pos <= cloud_pos + 8'd1;
                for (p_idx = 0; p_idx < 3; p_idx = p_idx + 1) begin
                    if (move_left[p_idx] && !move_right[p_idx])
                        player_facing[p_idx] <= 1'b1;
                    else if (move_right[p_idx] && !move_left[p_idx])
                        player_facing[p_idx] <= 1'b0;
                end
            end
        end
    end

    function [11:0] rainbow_rgb;
        input [2:0] idx;
        begin
            case (idx)
                3'd0:    rainbow_rgb = 12'hf45;
                3'd1:    rainbow_rgb = 12'hfa2;
                3'd2:    rainbow_rgb = 12'hfe3;
                3'd3:    rainbow_rgb = 12'h4f8;
                3'd4:    rainbow_rgb = 12'h3ef;
                3'd5:    rainbow_rgb = 12'h69f;
                3'd6:    rainbow_rgb = 12'hc5f;
                default: rainbow_rgb = 12'hf6c;
            endcase
        end
    endfunction

    wire [2:0] shake_amp   = (shake_timer >= 4'd10) ? 3'd4 :
                             (shake_timer >= 4'd6)  ? 3'd3 :
                             (shake_timer >= 4'd3)  ? 3'd2 :
                             (shake_timer != 4'd0)  ? 3'd1 : 3'd0;
    wire       shake_en    = !is_title && !is_win && !is_paused && (shake_amp != 3'd0);
    wire [2:0] shake_mag_x = shake_en ? shake_amp : 3'd0;
    wire [2:0] shake_mag_y = shake_en ? (anim_frame[0] ? shake_amp : {1'b0, shake_amp[2:1]}) : 3'd0;
    wire       shake_x_neg = shake_timer[0] ^ anim_frame[1];
    wire       shake_y_neg = shake_timer[1] ^ anim_frame[0];

    // Shift the view while leaving the HUD above the origin fixed.
    function [9:0] apply_shake;
        input [9:0] coord, origin, limit;
        input [2:0] magnitude;
        input negative;
        reg [9:0] shift, shifted;
        begin
            shift = {7'd0, magnitude};
            shifted = coord + shift;
            if ((magnitude == 3'd0) || (coord < origin))
                apply_shake = coord;
            else if (negative)
                apply_shake = (coord > origin + shift) ? coord - shift : origin;
            else
                apply_shake = (shifted < limit) ? shifted : limit - 10'd1;
        end
    endfunction

    function [9:0] absdiff;
        input [9:0] a, b;
        begin
            absdiff = (a >= b) ? (a - b) : (b - a);
        end
    endfunction

    function [9:0] avg10;
        input [9:0] a, b;
        reg [10:0] sum;
        begin
            sum = {1'b0, a} + {1'b0, b};
            avg10 = sum[10:1];
        end
    endfunction

    function in_rect;
        input [9:0] px, py, x0, y0, x1, y1;
        begin
            in_rect = (px >= x0) && (px < x1) && (py >= y0) && (py < y1);
        end
    endfunction

    function in_chamfer_rect;
        input [9:0] px, py, x0, y0, x1, y1;
        reg corner;
        begin
            corner = ((px == x0) || (px + 10'd1 == x1)) &&
                     ((py == y0) || (py + 10'd1 == y1));
            in_chamfer_rect = in_rect(px, py, x0, y0, x1, y1) && !corner;
        end
    endfunction

    function bayer_on;
        input [2:0] lvl;
        input       x0, y0;
        reg [2:0] thr;
        begin
            case ({y0, x0})
                2'b00: thr = 3'd0;
                2'b01: thr = 3'd2;
                2'b10: thr = 3'd3;
                default: thr = 3'd1;
            endcase
            bayer_on = (lvl > thr);
        end
    endfunction

    function [11:0] dim_half;
        input [11:0] c;
        begin
            dim_half = {1'b0, c[11:9], 1'b0, c[7:5], 1'b0, c[3:1]};
        end
    endfunction

    function [11:0] dim_quarter;
        input [11:0] c;
        begin
            dim_quarter = {2'b00, c[11:10], 2'b00, c[7:6], 2'b00, c[3:2]};
        end
    endfunction

    function [5:0] digit_to_ch;
        input [3:0] d;
        begin
            digit_to_ch = CH_0 + {2'd0, d};
        end
    endfunction

    function [3:0] dec_tens;
        input [7:0] val;
        begin
            if (val >= 8'd90)      dec_tens = 4'd9;
            else if (val >= 8'd80) dec_tens = 4'd8;
            else if (val >= 8'd70) dec_tens = 4'd7;
            else if (val >= 8'd60) dec_tens = 4'd6;
            else if (val >= 8'd50) dec_tens = 4'd5;
            else if (val >= 8'd40) dec_tens = 4'd4;
            else if (val >= 8'd30) dec_tens = 4'd3;
            else if (val >= 8'd20) dec_tens = 4'd2;
            else if (val >= 8'd10) dec_tens = 4'd1;
            else                   dec_tens = 4'd0;
        end
    endfunction

    function [3:0] dec_ones;
        input [7:0] val;
        reg [7:0] rem;
        begin
            if (val >= 8'd99)      rem = 8'd9;
            else if (val >= 8'd90) rem = val - 8'd90;
            else if (val >= 8'd80) rem = val - 8'd80;
            else if (val >= 8'd70) rem = val - 8'd70;
            else if (val >= 8'd60) rem = val - 8'd60;
            else if (val >= 8'd50) rem = val - 8'd50;
            else if (val >= 8'd40) rem = val - 8'd40;
            else if (val >= 8'd30) rem = val - 8'd30;
            else if (val >= 8'd20) rem = val - 8'd20;
            else if (val >= 8'd10) rem = val - 8'd10;
            else                   rem = val;
            dec_ones = rem[3:0];
        end
    endfunction

    function near_r2;
        input [9:0] x, y, cx, cy;
        input [5:0] r2max;
        reg [9:0] dx, dy;
        reg [6:0] s;
        begin
            dx = absdiff(x, cx);
            dy = absdiff(y, cy);
            if ((dx < 10'd6) && (dy < 10'd6)) begin
                s = ({4'd0, dx[2:0]} * {4'd0, dx[2:0]}) + ({4'd0, dy[2:0]} * {4'd0, dy[2:0]});
                near_r2 = (s <= {1'b0, r2max});
            end else begin
                near_r2 = 1'b0;
            end
        end
    endfunction

    function [1:0] cross_star;
        input [9:0] x, y, cx, cy;
        input tw;
        reg [9:0] dx, dy;
        begin
            dx = absdiff(x, cx);
            dy = absdiff(y, cy);
            if ((dx == 10'd0) && (dy == 10'd0))
                cross_star = 2'd3;
            else if (((dx == 10'd0) && (dy == 10'd1)) || ((dy == 10'd0) && (dx == 10'd1)))
                cross_star = 2'd2;
            else if (tw && (((dx == 10'd0) && (dy == 10'd2)) || ((dy == 10'd0) && (dx == 10'd2))))
                cross_star = 2'd1;
            else
                cross_star = 2'd0;
        end
    endfunction

    function [1:0] glow_dot;
        input [9:0] x, y, cx, cy;
        reg [9:0] dx, dy;
        begin
            dx = x + 10'd1 - cx;
            dy = y + 10'd1 - cy;
            if ((dx < 10'd4) && (dy < 10'd4)) begin
                if ((dx >= 10'd1) && (dx <= 10'd2) && (dy >= 10'd1) && (dy <= 10'd2))
                    glow_dot = 2'd2;
                else if (((dx == 10'd0) || (dx == 10'd3)) && ((dy == 10'd0) || (dy == 10'd3)))
                    glow_dot = 2'd0;
                else
                    glow_dot = 2'd1;
            end else begin
                glow_dot = 2'd0;
            end
        end
    endfunction

    function [9:0] fly_x;
        input [2:0] k;
        case (k)
            3'd0: fly_x = 10'd60;  3'd1: fly_x = 10'd168; 3'd2: fly_x = 10'd246;
            3'd3: fly_x = 10'd424; 3'd4: fly_x = 10'd498; default: fly_x = 10'd604;
        endcase
    endfunction
    function [9:0] fly_y;
        input [2:0] k;
        case (k)
            3'd0: fly_y = 10'd372; 3'd1: fly_y = 10'd330; 3'd2: fly_y = 10'd398;
            3'd3: fly_y = 10'd352; 3'd4: fly_y = 10'd404; default: fly_y = 10'd338;
        endcase
    endfunction
    function [9:0] ember_x;
        input [2:0] k;
        case (k)
            3'd0: ember_x = 10'd92;  3'd1: ember_x = 10'd196; 3'd2: ember_x = 10'd298;
            3'd3: ember_x = 10'd386; 3'd4: ember_x = 10'd478; default: ember_x = 10'd566;
        endcase
    endfunction
    function [9:0] conf_x;
        input [3:0] k;
        case (k)
            4'd0:  conf_x = 10'd36;  4'd1:  conf_x = 10'd88;  4'd2:  conf_x = 10'd168; 4'd3:  conf_x = 10'd544;
            4'd4:  conf_x = 10'd596; 4'd5:  conf_x = 10'd470; 4'd6:  conf_x = 10'd22;  4'd7:  conf_x = 10'd252;
            4'd8:  conf_x = 10'd106; 4'd9:  conf_x = 10'd526; 4'd10: conf_x = 10'd388; default: conf_x = 10'd574;
        endcase
    endfunction
    function [8:0] conf_y;
        input [3:0] k;
        case (k)
            4'd0:  conf_y = 9'd66;  4'd1:  conf_y = 9'd296; 4'd2:  conf_y = 9'd412; 4'd3:  conf_y = 9'd86;
            4'd4:  conf_y = 9'd248; 4'd5:  conf_y = 9'd428; 4'd6:  conf_y = 9'd178; 4'd7:  conf_y = 9'd64;
            4'd8:  conf_y = 9'd386; 4'd9:  conf_y = 9'd344; 4'd10: conf_y = 9'd404; default: conf_y = 9'd154;
        endcase
    endfunction
    function [11:0] conf_col;
        input [1:0] k;
        case (k)
            2'd0: conf_col = 12'hfe4; 2'd1: conf_col = 12'h4ef;
            2'd2: conf_col = 12'hf68; default: conf_col = 12'h8f6;
        endcase
    endfunction

    // Fonts, sprite bitmaps and palettes are data tables for the renderer.
    `include "game_draw_assets.vh"

    function [9:0] burst_drop;
        input [3:0] t;
        case (t)
            4'd0, 4'd1, 4'd2, 4'd3: burst_drop = 10'd0;
            4'd4, 4'd5:             burst_drop = 10'd1;
            4'd6, 4'd7:             burst_drop = 10'd3;
            4'd8, 4'd9:             burst_drop = 10'd5;
            4'd10, 4'd11:           burst_drop = 10'd7;
            4'd12, 4'd13:           burst_drop = 10'd10;
            default:                burst_drop = 10'd14;
        endcase
    endfunction

    // ==================================================================
    // A 级：下一像素坐标预取（含全部场景交互机关 + 前景动态精灵 + 文本 + 背景特征）
    // ==================================================================
    wire nx_wrap = (pixel_x == H_LAST);
    wire [9:0] nx = nx_wrap ? 10'd0 : (pixel_x + 10'd1);
    wire [9:0] ny = nx_wrap ? ((pixel_y == V_LAST) ? 10'd0 : (pixel_y + 10'd1)) : pixel_y;

    wire [9:0] snx = apply_shake(nx, 10'd0, 10'd640, shake_mag_x, shake_x_neg);
    wire [9:0] sny = apply_shake(ny, HUD_HEIGHT, 10'd480, shake_mag_y, shake_y_neg);
    wire a_sdither = snx[0] ^ sny[0];
    wire timer_warn_flash = (remaining > 9'd0) && (remaining <= 9'd90) && anim_frame[3];

    // 地形瓦片查表
    wire [8:0] n_idx = ({5'd0, sny[8:5]} * 9'd20) + {4'd0, snx[9:5]};
    wire [8:0] n_idx_up = n_idx - 9'd20;
    wire [8:0] n_idx_dn = n_idx + 9'd20;
    wire a_solid    = !is_title && (n_idx < 9'd300) && solid_tiles[n_idx];
    wire a_solid_up = !is_title && (sny[8:5] != 4'd0) && (n_idx < 9'd300) && solid_tiles[n_idx_up];
    wire a_solid_dn = !is_title && (n_idx_dn < 9'd300) && solid_tiles[n_idx_dn];

    // ------------------------------------------------------------------
    // A.1 并行场景机关预取（10 类互独立计算后树形合并，消除 B 级长链）
    // ------------------------------------------------------------------
    // 1) 裂砖 (4)
    reg pr_crack_hit; reg [11:0] pr_crack_rgb;
    reg [9:0] ac_x, ac_y, ac_dx, ac_dy;
    integer ic;
    always @* begin
        pr_crack_hit = 1'b0; pr_crack_rgb = 12'h000;
        ac_x = 10'd0; ac_y = 10'd0; ac_dx = 10'd0; ac_dy = 10'd0;
        if (!is_title) begin
            for (ic = 0; ic < 4; ic = ic + 1) begin
                if (crack_present[ic]) begin
                    ac_x = crack_x[ic * 10 +: 10];
                    ac_y = crack_y[ic * 10 +: 10];
                    if (in_rect(snx, sny, ac_x, ac_y, ac_x + 10'd32, ac_y + 10'd32)) begin
                        pr_crack_hit = 1'b1;
                        ac_dx = snx - ac_x;
                        ac_dy = sny - ac_y;
                        if ((ac_dx == 10'd0) || (ac_dx == 10'd31) || (ac_dy == 10'd0) || (ac_dy == 10'd31))
                            pr_crack_rgb = 12'h211;
                        else if ((ac_dx == 10'd1) || (ac_dy == 10'd1))
                            pr_crack_rgb = 12'hb84;
                        else if ((ac_dx == 10'd30) || (ac_dy == 10'd30))
                            pr_crack_rgb = 12'h531;
                        else if (((ac_dx >= 10'd14) && (ac_dx <= 10'd17) && (ac_dy >= 10'd12) && (ac_dy <= 10'd26) &&
                                  (absdiff(ac_dx, 10'd15 + {9'd0, ac_dy[2]}) <= 10'd1)) ||
                                 ((ac_dy >= 10'd5)  && (ac_dy <= 10'd15) && (absdiff(ac_dx, ac_dy + 10'd2) <= 10'd1)) ||
                                 ((ac_dy >= 10'd6)  && (ac_dy <= 10'd16) && (absdiff(ac_dx + ac_dy, 10'd31) <= 10'd1)))
                            pr_crack_rgb = ((ac_dx[0] ^ ac_dy[0]) && anim_frame[4]) ? 12'hfc3 : 12'h210;
                        else if ((ac_dx >= 10'd13) && (ac_dx <= 10'd18) && (ac_dy >= 10'd13) && (ac_dy <= 10'd18))
                            pr_crack_rgb = 12'h852;
                        else
                            pr_crack_rgb = ((ac_dx[3] ^ ac_dy[3]) ? 12'h963 : 12'h852);
                    end
                end
            end
        end
    end

    // 2) 机械门 / 三色门 (3) + a_in_gate
    reg pr_gate_hit, a_in_gate; reg [11:0] pr_gate_rgb;
    reg [9:0] ag_x, ag_y, ag_h, ag_dx, ag_dy;
    reg [1:0] ag_col;
    reg [11:0] ag_core, ag_hi, ag_lo;
    integer ig;
    always @* begin
        pr_gate_hit = 1'b0; pr_gate_rgb = 12'h000; a_in_gate = 1'b0;
        ag_x = 10'd0; ag_y = 10'd0; ag_h = 10'd0; ag_dx = 10'd0; ag_dy = 10'd0;
        ag_col = 2'd0; ag_core = 12'h000; ag_hi = 12'h000; ag_lo = 12'h000;
        if (!is_title) begin
            for (ig = 0; ig < 3; ig = ig + 1) begin
                if (gate_present[ig]) begin
                    ag_x = gate_x[ig * 10 +: 10];
                    ag_y = gate_y[ig * 10 +: 10];
                    ag_h = gate_h[ig * 10 +: 10];
                    ag_col = gate_color[ig * 2 +: 2];
                    case (ag_col)
                        2'd1: begin ag_core = 12'hf44; ag_hi = 12'hf87; ag_lo = 12'h712; end
                        2'd2: begin ag_core = 12'h3df; ag_hi = 12'haff; ag_lo = 12'h157; end
                        2'd3: begin ag_core = 12'hfc3; ag_hi = 12'hff8; ag_lo = 12'h751; end
                        default: begin ag_core = 12'hf43; ag_hi = 12'hf85; ag_lo = 12'h446; end
                    endcase

                    if (in_rect(snx, sny, ag_x, ag_y, ag_x + 10'd32, ag_y + ag_h))
                        a_in_gate = 1'b1;

                    if ((ag_y >= 10'd16) && in_rect(snx, sny, (ag_x >= 10'd4 ? ag_x - 10'd4 : 10'd0), ag_y - 10'd16, ag_x + 10'd36, ag_y)) begin
                        pr_gate_hit = 1'b1;
                        ag_dx = snx + 10'd4 - ag_x;
                        ag_dy = sny + 10'd16 - ag_y;
                        if ((ag_dx == 10'd0) || (ag_dx == 10'd39) || (ag_dy == 10'd0) || (ag_dy == 10'd15))
                            pr_gate_rgb = 12'h112;
                        else if (in_rect(ag_dx, ag_dy, 10'd8, 10'd4, 10'd32, 10'd10))
                            pr_gate_rgb = gate_open[ig] ? (locked ? 12'h3f8 : 12'hff5) : ag_core;
                        else if ((ag_dy == 10'd2) && ((ag_dx == 10'd3) || (ag_dx == 10'd36)))
                            pr_gate_rgb = 12'h9ab;
                        else
                            pr_gate_rgb = (ag_dy < 10'd4) ? 12'h568 : 12'h345;
                    end else if (in_rect(snx, sny, ag_x, ag_y, ag_x + 10'd32, ag_y + ag_h)) begin
                        ag_dx = snx - ag_x;
                        ag_dy = sny - ag_y;
                        if (!gate_open[ig]) begin
                            pr_gate_hit = 1'b1;
                            if ((ag_dx == 10'd0) || (ag_dx == 10'd31))
                                pr_gate_rgb = 12'h112;
                            else if ((ag_dy < 10'd12) || (ag_dy + 10'd12 >= ag_h))
                                pr_gate_rgb = (snx[2] ^ sny[2]) ? ((ag_col == 2'd0) ? 12'hf82 : ag_core) : 12'h223;
                            else if ((ag_dx >= 10'd14) && (ag_dx <= 10'd17))
                                pr_gate_rgb = anim_frame[4] ? ag_core : ag_hi;
                            else if (((ag_dx == 10'd4) || (ag_dx == 10'd26)) && (ag_dy[3:0] == 4'd8))
                                pr_gate_rgb = 12'h9ab;
                            else if (((ag_dx == 10'd5) || (ag_dx == 10'd27)) && (ag_dy[3:0] == 4'd9))
                                pr_gate_rgb = 12'h234;
                            else if ((ag_dx == 10'd2) || (ag_dx == 10'd29))
                                pr_gate_rgb = (ag_col == 2'd0) ? 12'h679 : ag_hi;
                            else if (ag_dy[4:0] == 5'd0)
                                pr_gate_rgb = 12'h234;
                            else
                                pr_gate_rgb = ag_lo;
                        end else begin
                            if (ag_dy < 10'd4) begin
                                pr_gate_hit = 1'b1;
                                pr_gate_rgb = locked ? 12'h3c7 : 12'h89a;
                            end else if (((ag_dx <= 10'd1) || (ag_dx >= 10'd30)) &&
                                         !(((sny[3:0] + {anim_frame[2:0], 1'b0}) & 4'd4) == 4'd0)) begin
                                pr_gate_hit = 1'b1;
                                pr_gate_rgb = ((ag_dx == 10'd0) || (ag_dx == 10'd31))
                                            ? (locked ? 12'h4f8 : ((ag_col == 2'd0) ? 12'h5cf : ag_hi))
                                            : (locked ? 12'h284 : 12'h258);
                            end
                        end
                    end else if (in_rect(snx, sny, ag_x, ag_y + ag_h, ag_x + 10'd32, ag_y + ag_h + 10'd6)) begin
                        pr_gate_hit = 1'b1;
                        ag_dx = snx - ag_x;
                        ag_dy = sny - (ag_y + ag_h);
                        if ((ag_dx == 10'd0) || (ag_dx == 10'd31) || (ag_dy == 10'd5))
                            pr_gate_rgb = 12'h112;
                        else if (ag_dy == 10'd0)
                            pr_gate_rgb = 12'h568;
                        else if (((ag_dy == 10'd2) || (ag_dy == 10'd3)) &&
                                 (((ag_dx >= 10'd6) && (ag_dx <= 10'd7)) ||
                                  ((ag_dx >= 10'd15) && (ag_dx <= 10'd16)) ||
                                  ((ag_dx >= 10'd24) && (ag_dx <= 10'd25))))
                            pr_gate_rgb = gate_open[ig] ? (locked ? 12'h3f8 : 12'hff5) : ag_core;
                        else
                            pr_gate_rgb = 12'h345;
                    end
                end
            end
        end
    end

    // 3) 蓝色能量光墙 / 致命相位激光 / P2 EMP 抑场虚影 (2)
    reg pr_bwall_hit; reg [11:0] pr_bwall_rgb;
    reg [9:0] ab_x, ab_y, ab_h, ab_dx, ab_dy;
    reg ab_jam, ab_leth;
    integer ibw;
    always @* begin
        pr_bwall_hit = 1'b0; pr_bwall_rgb = 12'h000;
        ab_x = 10'd0; ab_y = 10'd0; ab_h = 10'd0; ab_dx = 10'd0; ab_dy = 10'd0;
        ab_jam = 1'b0; ab_leth = 1'b0;
        if (!is_title) begin
            for (ibw = 0; ibw < 2; ibw = ibw + 1) begin
                if (blue_wall_present[ibw]) begin
                    ab_x = blue_wall_x[ibw * 10 +: 10];
                    ab_y = blue_wall_y[ibw * 10 +: 10];
                    ab_h = blue_wall_h[ibw * 10 +: 10];
                    ab_jam  = blue_wall_lethal[ibw] && blue_wall_jammed[ibw];
                    ab_leth = blue_wall_lethal[ibw] && !blue_wall_jammed[ibw];
                    if (in_rect(snx, sny, ab_x, ab_y, ab_x + 10'd32, ab_y + ab_h)) begin
                        ab_dx = snx - ab_x;
                        ab_dy = sny - ab_y;
                        if ((ab_dy < 10'd5) || (ab_dy + 10'd5 >= ab_h)) begin
                            pr_bwall_hit = 1'b1;
                            if ((ab_dx == 10'd0) || (ab_dx == 10'd31) || (ab_dy == 10'd0) || (ab_dy + 10'd1 == ab_h))
                                pr_bwall_rgb = 12'h112;
                            else if ((ab_dx >= 10'd6) && (ab_dx <= 10'd25) && ((ab_dy == 10'd2) || (ab_dy + 10'd3 == ab_h)))
                                pr_bwall_rgb = ab_jam ? (anim_frame[3] ? 12'h5fa : 12'h3df)
                                             : (ab_leth ? (anim_frame[3] ? 12'hf38 : 12'hfe4) : 12'h5ef);
                            else
                                pr_bwall_rgb = ab_jam ? 12'h245 : (ab_leth ? 12'h425 : 12'h346);
                        end else if (ab_jam) begin
                            // EMP 抑场安全虚影态：虚线青绿导轨 + 稀疏半透网格（2px 友好）
                            if (((ab_dx == 10'd7) || (ab_dx == 10'd24)) && (sny[2] ^ anim_frame[2])) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = 12'h4fa;
                            end else if ((ab_dx >= 10'd14) && (ab_dx <= 10'd17) && (sny[2] ^ anim_frame[3])) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = 12'h3ca;
                            end else if ((ab_dx > 10'd7) && (ab_dx < 10'd24) &&
                                         (snx[1] ^ sny[1]) && (snx[2] ^ sny[2] ^ anim_frame[2])) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = 12'h278;
                            end
                        end else if (ab_leth) begin
                            if ((ab_dx >= 10'd13) && (ab_dx <= 10'd18)) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = (((sny[4:0] - {anim_frame[3:0], 1'b0}) & 5'd15) < 5'd6) ? 12'hfff : 12'h4ff;
                            end else if ((ab_dx == 10'd11) || (ab_dx == 10'd12) || (ab_dx == 10'd19) || (ab_dx == 10'd20)) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = (sny[2] ^ anim_frame[2]) ? 12'he5f : 12'h2cf;
                            end else if ((ab_dx >= 10'd6) && (ab_dx <= 10'd25) &&
                                         (((sny[3:0] + anim_frame[3:0]) & 4'd7) == 4'd0) && (snx[1] ^ sny[2])) begin
                                pr_bwall_hit = 1'b1;
                                pr_bwall_rgb = 12'hc7f;
                            end
                        end else if ((ab_dx == 10'd4) || (ab_dx == 10'd27)) begin
                            pr_bwall_hit = 1'b1;
                            pr_bwall_rgb = 12'h3df;
                        end else if ((ab_dx >= 10'd14) && (ab_dx <= 10'd17)) begin
                            pr_bwall_hit = 1'b1;
                            pr_bwall_rgb = (((sny[4:0] - {anim_frame[3:0], 1'b0}) & 5'd15) < 5'd5) ? 12'heff : 12'h4ef;
                        end else if ((ab_dx > 10'd4) && (ab_dx < 10'd27) && (snx[1] ^ sny[1])) begin
                            pr_bwall_hit = 1'b1;
                            pr_bwall_rgb = (((sny[3:0] + anim_frame[3:0]) & 4'd7) < 4'd2) ? 12'h8ef : 12'h17b;
                        end
                    end
                end
            end
        end
    end

    // 4) 能量桥与两岸锚墩 (1)
    reg pr_bridge_hit; reg [11:0] pr_bridge_rgb;
    reg [9:0] abr_dx, abr_dy;
    reg [11:0] abr_hi, abr_mid, abr_lo;
    always @* begin
        pr_bridge_hit = 1'b0; pr_bridge_rgb = 12'h000;
        abr_dx = 10'd0; abr_dy = 10'd0; abr_hi = 12'h000; abr_mid = 12'h000; abr_lo = 12'h000;
        if (!is_title && bridge_present &&
            in_rect(snx, sny, (bridge_x >= 10'd6 ? bridge_x - 10'd6 : 10'd0),
                    (bridge_y >= 10'd8 ? bridge_y - 10'd8 : 10'd0),
                    bridge_x + bridge_w + 10'd6, bridge_y + 10'd32)) begin
            if ((snx < bridge_x) || (snx >= bridge_x + bridge_w)) begin
                if ((sny >= bridge_y - 10'd8) && (sny < bridge_y)) begin
                    pr_bridge_hit = 1'b1;
                    if ((sny == bridge_y - 10'd8) || (snx == bridge_x - 10'd6) || (snx == bridge_x + bridge_w + 10'd5))
                        pr_bridge_rgb = 12'h112;
                    else if ((sny >= bridge_y - 10'd5) && (sny <= bridge_y - 10'd3))
                        pr_bridge_rgb = locked ? 12'h3f8 : (passage_open ? 12'h5ef : 12'hf64);
                    else
                        pr_bridge_rgb = 12'h457;
                end
            end else if (passage_open && (sny >= bridge_y)) begin
                if (locked) begin
                    abr_hi = 12'hbfe; abr_mid = 12'h3e8; abr_lo = 12'h174;
                end else if (timer_warn_flash) begin
                    abr_hi = 12'hfe7; abr_mid = 12'hf53; abr_lo = 12'h821;
                end else if ((remaining > 9'd0) && (remaining <= 9'd90)) begin
                    abr_hi = 12'hfe8; abr_mid = 12'hf93; abr_lo = 12'h941;
                end else begin
                    abr_hi = 12'hbff; abr_mid = 12'h4df; abr_lo = 12'h179;
                end
                abr_dy = sny - bridge_y;
                if (abr_dy < 10'd8) begin
                    pr_bridge_hit = 1'b1;
                    if (abr_dy == 10'd0)
                        pr_bridge_rgb = abr_hi;
                    else if (abr_dy < 10'd5)
                        pr_bridge_rgb = ((snx[3:0] == 4'd0) ||
                                         (((snx[5:0] - {anim_frame[4:0], 1'b0}) & 6'h3f) < 6'd3)) ? abr_hi : abr_mid;
                    else
                        pr_bridge_rgb = abr_lo;
                end else if (abr_dy < 10'd28) begin
                    abr_dx = snx - bridge_x;
                    abr_dy = sny - (bridge_y + 10'd8);
                    if ((abr_dx[3:0] == abr_dy[3:0]) || (abr_dx[3:0] == (4'd15 - abr_dy[3:0])) || (abr_dy == 10'd19)) begin
                        pr_bridge_hit = 1'b1;
                        pr_bridge_rgb = abr_lo;
                    end
                end
            end
        end
    end

    // 5) 双向紫色传送门 (2)
    reg pr_portal_hit; reg [11:0] pr_portal_rgb;
    reg [9:0] ap_x, ap_y, ap_dx, ap_dy, ap_dr;
    reg [4:0] ap_rph;
    integer ipo;
    always @* begin
        pr_portal_hit = 1'b0; pr_portal_rgb = 12'h000;
        ap_x = 10'd0; ap_y = 10'd0; ap_dx = 10'd0; ap_dy = 10'd0; ap_dr = 10'd0; ap_rph = 5'd0;
        if (!is_title && portal_present) begin
            for (ipo = 0; ipo < 2; ipo = ipo + 1) begin
                ap_x = (ipo == 0) ? portal_a_x : portal_b_x;
                ap_y = (ipo == 0) ? portal_a_y : portal_b_y;
                if (in_rect(snx, sny, ap_x, ap_y, ap_x + 10'd24, ap_y + 10'd36)) begin
                    ap_dx = absdiff(snx, ap_x + 10'd12);
                    ap_dy = absdiff(sny, ap_y + 10'd18);
                    ap_dr = ap_dx + {1'b0, ap_dx[9:1]} + ap_dy;
                    if (ap_dr <= 10'd18) begin
                        pr_portal_hit = 1'b1;
                        ap_rph = ap_dr[4:0] + anim_frame[4:0];
                        if (!portal_active) begin
                            if (ap_dr >= 10'd16)      pr_portal_rgb = 12'h112;
                            else if (ap_dr >= 10'd14) pr_portal_rgb = 12'h446;
                            else if (ap_dr <= 10'd3)  pr_portal_rgb = anim_frame[5] ? 12'h658 : 12'h436;
                            else                      pr_portal_rgb = (ap_dr[1] ^ snx[1]) ? 12'h324 : 12'h213;
                        end else if (portal_flash)
                            pr_portal_rgb = (ap_dr <= 10'd10) ? 12'hfff : 12'he9f;
                        else if (ap_dr >= 10'd16)
                            pr_portal_rgb = 12'h315;
                        else if (ap_dr >= 10'd14)
                            pr_portal_rgb = 12'hb4f;
                        else if (ap_dr <= 10'd3)
                            pr_portal_rgb = 12'hfcf;
                        else begin
                            case (ap_rph[3:2])
                                2'd0: pr_portal_rgb = 12'he7f;
                                2'd1: pr_portal_rgb = 12'ha3e;
                                2'd2: pr_portal_rgb = 12'h417;
                                default: pr_portal_rgb = 12'h72b;
                            endcase
                        end
                    end
                end
            end
        end
    end

    // 6) 科幻量子跃迁出口门 (1 · 支持封印待机 / 向内坍缩漩涡 / 48 帧超载吸入)
    reg pr_exit_hit; reg [11:0] pr_exit_rgb;
    reg [9:0] ae_dx, ae_dy, ae_ax, ae_ay, ae_oct;
    reg [4:0] ae_rph, ae_spd;
    reg [2:0] ae_swirl;
    wire exit_warping = (warp_progress != 6'd0);
    wire exit_online  = exit_open || exit_warping;
    always @* begin
        pr_exit_hit = 1'b0; pr_exit_rgb = 12'h000;
        ae_dx = 10'd0; ae_dy = 10'd0; ae_ax = 10'd0; ae_ay = 10'd0; ae_oct = 10'd0;
        ae_rph = 5'd0; ae_spd = 5'd0; ae_swirl = 3'd0;
        if (!is_title && exit_present && (exit_y >= 10'd48) &&
            in_rect(snx, sny, exit_x, exit_y - 10'd48, exit_x + 10'd64, exit_y)) begin
            ae_dx = snx - exit_x;
            ae_dy = sny - (exit_y - 10'd48);
            if (((ae_dx + ae_dy) >= 10'd4) && (((10'd63 - ae_dx) + ae_dy) >= 10'd4)) begin
                pr_exit_hit = 1'b1;
                if ((ae_dx == 10'd0) || (ae_dx == 10'd63) || (ae_dy == 10'd0) ||
                    ((ae_dx + ae_dy) == 10'd4) || (((10'd63 - ae_dx) + ae_dy) == 10'd4)) begin
                    pr_exit_rgb = 12'h112;
                end else if ((ae_dx < 10'd9) || (ae_dx >= 10'd55) || (ae_dy < 10'd12)) begin
                    // 门楣三色全息同步指示槽
                    if (in_rect(ae_dx, ae_dy, 10'd16, 10'd3, 10'd24, 10'd9))
                        pr_exit_rgb = arrived[0] ? ((ae_dy == 10'd4) ? 12'hfff : 12'hf54) : 12'h223;
                    else if (in_rect(ae_dx, ae_dy, 10'd28, 10'd3, 10'd36, 10'd9))
                        pr_exit_rgb = arrived[1] ? ((ae_dy == 10'd4) ? 12'hfff : 12'h3df) : 12'h223;
                    else if (in_rect(ae_dx, ae_dy, 10'd40, 10'd3, 10'd48, 10'd9))
                        pr_exit_rgb = arrived[2] ? ((ae_dy == 10'd4) ? 12'hfff : 12'hfc3) : 12'h223;
                    // 双侧科幻能量导管（随解锁与吸入超载逐级提亮）
                    else if ((ae_dy >= 10'd14) && (ae_dy < 10'd45) &&
                             ((ae_dx == 10'd4) || (ae_dx == 10'd5) || (ae_dx == 10'd58) || (ae_dx == 10'd59))) begin
                        if (exit_warping)
                            pr_exit_rgb = (((ae_dy[3:0] + anim_frame[3:0]) & 4'd3) < 4'd2) ? 12'hfff : 12'h4ff;
                        else if (exit_online)
                            pr_exit_rgb = (((ae_dy[3:0] + anim_frame[4:1]) & 4'd7) < 4'd3) ? 12'h9ff : 12'h3bd;
                        else
                            pr_exit_rgb = 12'h235;
                    end else if ((ae_dx == 10'd2) || (ae_dy == 10'd2))
                        pr_exit_rgb = exit_warping ? 12'h8ef : 12'h68a;
                    else if ((ae_dx == 10'd8) || (ae_dx == 10'd55) || (ae_dy == 10'd11))
                        pr_exit_rgb = exit_online ? 12'h279 : 12'h234;
                    else if ((ae_dy >= 10'd12) && (ae_dy[2:0] == 3'd0))
                        pr_exit_rgb = 12'h235;
                    else
                        pr_exit_rgb = 12'h346;
                end else begin
                    // 门心区域 [9..54, 12..47]，核心奇点 (32, 28) == (exit_x+32, exit_y-20)
                    ae_ax = absdiff(ae_dx, 10'd32);
                    ae_ay = absdiff(ae_dy, 10'd28);
                    ae_oct = (ae_ax > ae_ay) ? (ae_ax + {1'b0, ae_ay[9:1]}) : (ae_ay + {1'b0, ae_ax[9:1]});
                    ae_swirl = {(ae_dx < 10'd32), (ae_dy < 10'd28), (ae_ax > ae_ay)};
                    if (!exit_online) begin
                        // 封印待机态：暗蓝科技网格 + 缓行扫描条
                        if (((ae_dy[4:0] - anim_frame[5:1]) & 5'd31) < 5'd2)
                            pr_exit_rgb = 12'h369;
                        else if ((ae_dx[2:0] == 3'd0) || (ae_dy[2:0] == 3'd0))
                            pr_exit_rgb = 12'h224;
                        else
                            pr_exit_rgb = 12'h112;
                    end else if (exit_warping) begin
                        // 超载量子漩涡吸入态
                        if ((warp_progress >= 6'd38) && (warp_progress <= 6'd44)) begin
                            // 奇点星芒跃迁爆闪
                            if ((ae_oct < 10'd14) || (ae_ax <= 10'd2) || (ae_ay <= 10'd2))
                                pr_exit_rgb = 12'hfff;
                            else
                                pr_exit_rgb = 12'h6ff;
                        end else if (warp_progress >= 6'd45) begin
                            // 奇点极速收束闭合
                            if (ae_oct < {2'd0, (6'd49 - warp_progress), 2'b00})
                                pr_exit_rgb = 12'heff;
                            else
                                pr_exit_rgb = 12'h113;
                        end else begin
                            // 高速向内坍缩旋转漩涡（4x 吸力相位）
                            ae_rph = ae_oct[4:0] + {anim_frame[2:0], 2'b00} + {2'b00, ae_swirl};
                            if (ae_oct < 10'd4)
                                pr_exit_rgb = 12'hfff;
                            else begin
                                case (ae_rph[3:2])
                                    2'd0: pr_exit_rgb = 12'heff;
                                    2'd1: pr_exit_rgb = 12'h4ff;
                                    2'd2: pr_exit_rgb = 12'h35c;
                                    default: pr_exit_rgb = 12'h74f;
                                endcase
                            end
                        end
                    end else begin
                        // 解锁在线态：柔和向内收缩的八角螺旋量子漩涡
                        ae_spd = (|arrived) ? {anim_frame[3:0], 1'b0} : anim_frame[4:0];
                        ae_rph = ae_oct[4:0] + ae_spd + {2'b00, ae_swirl};
                        if (ae_oct < 10'd4)
                            pr_exit_rgb = 12'heff;
                        else begin
                            case (ae_rph[3:2])
                                2'd0: pr_exit_rgb = locked ? 12'hcfe : 12'hbff;
                                2'd1: pr_exit_rgb = locked ? 12'h4fa : 12'h4ef;
                                2'd2: pr_exit_rgb = locked ? 12'h165 : 12'h147;
                                default: pr_exit_rgb = locked ? 12'h2a8 : 12'h28c;
                            endcase
                        end
                    end
                end
            end
        end
    end

    // 7) 锁晶石座 (1)
    reg pr_lock_hit; reg [11:0] pr_lock_rgb;
    reg [9:0] al_dx, al_dy, al_rx, al_ry;
    always @* begin
        pr_lock_hit = 1'b0; pr_lock_rgb = 12'h000;
        al_dx = 10'd0; al_dy = 10'd0; al_rx = 10'd0; al_ry = 10'd0;
        if (!is_title && lock_present && (lock_y >= 10'd24) &&
            in_rect(snx, sny, lock_x, lock_y - 10'd24, lock_x + 10'd32, lock_y)) begin
            al_dx = snx - lock_x;
            al_dy = sny - (lock_y - 10'd24);
            if (al_dy >= 10'd16) begin
                if ((al_dx >= 10'd5) && (al_dx < 10'd27)) begin
                    pr_lock_hit = 1'b1;
                    if ((al_dx == 10'd5) || (al_dx == 10'd26) || (al_dy == 10'd16) || (al_dy == 10'd23))
                        pr_lock_rgb = 12'h112;
                    else if (al_dy <= 10'd18)
                        pr_lock_rgb = 12'h78a;
                    else if ((al_dy == 10'd20) && (al_dx[1:0] == 2'd0))
                        pr_lock_rgb = locked ? 12'h3f8 : 12'h345;
                    else
                        pr_lock_rgb = 12'h456;
                end
            end else begin
                al_rx = (al_dx >= 10'd16) ? (al_dx - 10'd16) : (10'd15 - al_dx);
                al_ry = (al_dy >= 10'd8)  ? (al_dy - 10'd8)  : (10'd8 - al_dy);
                if ((al_rx + al_ry) <= 10'd7) begin
                    pr_lock_hit = 1'b1;
                    if ((al_rx + al_ry) == 10'd7)
                        pr_lock_rgb = 12'h112;
                    else if ((al_dx < 10'd16) && (al_dy < 10'd8))
                        pr_lock_rgb = locked ? 12'hdfe : 12'hfe9;
                    else if (al_dx < 10'd16)
                        pr_lock_rgb = locked ? 12'h4f8 : 12'hfa4;
                    else
                        pr_lock_rgb = locked ? 12'h195 : 12'hd52;
                    if ((al_dx == 10'd12) && (al_dy == 10'd4) && (anim_frame[5:4] == 2'd0))
                        pr_lock_rgb = 12'hfff;
                end else if (locked && ((al_rx + al_ry) <= 10'd9) && a_sdither) begin
                    pr_lock_hit = 1'b1;
                    pr_lock_rgb = 12'h4f8;
                end
            end
        end
    end

    // 8) 3 块压力踏板
    reg pr_plate_hit; reg [11:0] pr_plate_rgb;
    reg [9:0] apl_x, apl_y, apl_dx, apl_dy;
    reg [1:0] apl_col;
    reg [11:0] apl_hi, apl_mid, apl_lo, apl_glow;
    integer ipl;
    always @* begin
        pr_plate_hit = 1'b0; pr_plate_rgb = 12'h000;
        apl_x = 10'd0; apl_y = 10'd0; apl_dx = 10'd0; apl_dy = 10'd0; apl_col = 2'd0;
        apl_hi = 12'h000; apl_mid = 12'h000; apl_lo = 12'h000; apl_glow = 12'h000;
        if (!is_title) begin
            for (ipl = 0; ipl < 3; ipl = ipl + 1) begin
                if (plate_present[ipl]) begin
                    apl_x = plate_x[ipl * 10 +: 10];
                    apl_y = plate_y[ipl * 10 +: 10];
                    apl_col = plate_color[ipl * 2 +: 2];
                    if ((apl_y >= 10'd8) && in_rect(snx, sny, apl_x, apl_y - 10'd8, apl_x + 10'd32, apl_y)) begin
                        apl_dx = snx - apl_x;
                        apl_dy = apl_y - sny;
                        case (apl_col)
                            2'd1: begin apl_hi = 12'hf99; apl_mid = 12'hf44; apl_lo = 12'h812; apl_glow = 12'hf66; end
                            2'd2: begin apl_hi = 12'hcff; apl_mid = 12'h3df; apl_lo = 12'h169; apl_glow = 12'h5ef; end
                            2'd3: begin apl_hi = 12'hffa; apl_mid = 12'hfc3; apl_lo = 12'h951; apl_glow = 12'hfe5; end
                            default: begin apl_hi = 12'hfd6; apl_mid = 12'hf82; apl_lo = 12'h931; apl_glow = 12'h5c4; end
                        endcase
                        if (apl_dy <= 10'd2) begin
                            if ((apl_dx >= 10'd1) && (apl_dx < 10'd31)) begin
                                pr_plate_hit = 1'b1;
                                if ((apl_dx == 10'd1) || (apl_dx == 10'd30))
                                    pr_plate_rgb = 12'h112;
                                else if (plate_heavy[ipl] && ((apl_dx[2:0] == 3'd3) || (apl_dx[2:0] == 3'd4)))
                                    pr_plate_rgb = 12'hfc3;
                                else
                                    pr_plate_rgb = plate_heavy[ipl] ? 12'h334 : 12'h456;
                            end
                        end else if (plate_pressed[ipl]) begin
                            if ((apl_dy <= 10'd4) && (apl_dx >= 10'd3) && (apl_dx < 10'd29)) begin
                                pr_plate_hit = 1'b1;
                                pr_plate_rgb = (apl_dy == 10'd4) ? ((apl_col == 2'd0) ? 12'hff7 : apl_hi)
                                                                 : ((apl_col == 2'd0) ? 12'h7e4 : apl_mid);
                            end else if ((apl_dy <= 10'd7) && (apl_dx >= 10'd5) && (apl_dx < 10'd27) && a_sdither) begin
                                pr_plate_hit = 1'b1;
                                pr_plate_rgb = apl_glow;
                            end
                        end else begin
                            if ((apl_dy <= 10'd7) && (apl_dx >= 10'd3) && (apl_dx < 10'd29)) begin
                                pr_plate_hit = 1'b1;
                                if (plate_heavy[ipl] && (apl_dy == 10'd5) && (apl_dx >= 10'd12) && (apl_dx <= 10'd19))
                                    pr_plate_rgb = 12'h112;
                                else
                                    pr_plate_rgb = (apl_dy == 10'd7) ? apl_hi : ((apl_dy == 10'd3) ? apl_lo : apl_mid);
                            end
                        end
                    end
                end
            end
        end
    end

    // 9) 3 组弹簧跳板
    reg pr_spring_hit; reg [11:0] pr_spring_rgb;
    reg [9:0] asp_x, asp_y, asp_h, asp_dx, asp_dy;
    integer isp;
    always @* begin
        pr_spring_hit = 1'b0; pr_spring_rgb = 12'h000;
        asp_x = 10'd0; asp_y = 10'd0; asp_h = 10'd0; asp_dx = 10'd0; asp_dy = 10'd0;
        if (!is_title) begin
            for (isp = 0; isp < 3; isp = isp + 1) begin
                if (spring_present[isp]) begin
                    asp_x = spring_x[isp * 10 +: 10];
                    asp_y = spring_y[isp * 10 +: 10];
                    asp_h = spring_bounce[isp] ? 10'd18 : 10'd10;
                    if ((asp_y >= asp_h) && in_rect(snx, sny, asp_x, asp_y - asp_h, asp_x + 10'd32, asp_y)) begin
                        asp_dx = snx - asp_x;
                        asp_dy = asp_y - sny;
                        if (asp_dy <= 10'd3) begin
                            if ((asp_dx >= 10'd2) && (asp_dx < 10'd30)) begin
                                pr_spring_hit = 1'b1;
                                pr_spring_rgb = ((asp_dx == 10'd2) || (asp_dx == 10'd29)) ? 12'h112 : 12'h456;
                            end
                        end else if (asp_dy >= asp_h - 10'd3) begin
                            if ((asp_dx >= 10'd1) && (asp_dx < 10'd31)) begin
                                pr_spring_hit = 1'b1;
                                if ((asp_dx == 10'd1) || (asp_dx == 10'd30) || (asp_dy == asp_h))
                                    pr_spring_rgb = 12'h112;
                                else if (asp_dy == asp_h - 10'd1)
                                    pr_spring_rgb = (asp_dx[2]) ? 12'hfff : 12'hf54;
                                else
                                    pr_spring_rgb = (asp_dx[2]) ? 12'hfe4 : 12'hc22;
                            end
                        end else if ((asp_dx >= 10'd7) && (asp_dx < 10'd25)) begin
                            if ((asp_dy[1] == 1'b0) || (asp_dx == 10'd7) || (asp_dx == 10'd24) ||
                                ((asp_dy[2] ? (asp_dx == 10'd10 + {7'd0, asp_dy[2:0]}) : (asp_dx == 10'd22 - {7'd0, asp_dy[2:0]})))) begin
                                pr_spring_hit = 1'b1;
                                pr_spring_rgb = (asp_dy[0]) ? 12'hccd : 12'h89a;
                            end
                        end
                    end
                end
            end
        end
    end

    // 10) 4 组周期伸缩地刺
    reg pr_spike_hit; reg [11:0] pr_spike_rgb;
    reg [9:0] ask_x, ask_y, ask_dx, ask_dy;
    reg [3:0] ask_sub, ask_h;
    integer isk;
    always @* begin
        pr_spike_hit = 1'b0; pr_spike_rgb = 12'h000;
        ask_x = 10'd0; ask_y = 10'd0; ask_dx = 10'd0; ask_dy = 10'd0; ask_sub = 4'd0; ask_h = 4'd0;
        if (!is_title) begin
            for (isk = 0; isk < 4; isk = isk + 1) begin
                if (spike_present[isk]) begin
                    ask_x = spike_x[isk * 10 +: 10];
                    ask_y = spike_y[isk * 10 +: 10];
                    if ((ask_y >= 10'd16) && in_rect(snx, sny, ask_x, ask_y - 10'd16, ask_x + 10'd32, ask_y)) begin
                        ask_dx = snx - ask_x;
                        ask_dy = ask_y - sny;
                        ask_sub = (ask_dx[2:0] < 3'd4) ? {1'b0, ask_dx[2:0]} : (4'd7 - {1'b0, ask_dx[2:0]});
                        if (ask_dy <= 10'd3) begin
                            pr_spike_hit = 1'b1;
                            if (spike_suppressed[isk])
                                pr_spike_rgb = (ask_dy == 10'd3) ? 12'hfe4 : 12'h852;
                            else if (spike_phase == 2'd1)
                                pr_spike_rgb = anim_frame[2] ? 12'hf32 : 12'hfe4;
                            else if (spike_phase == 2'd2)
                                pr_spike_rgb = (ask_dy == 10'd3) ? 12'h733 : 12'h323;
                            else
                                pr_spike_rgb = (ask_dy == 10'd3) ? 12'h567 : 12'h234;
                        end else if (!spike_suppressed[isk]) begin
                            ask_h = (spike_phase == 2'd2) ? 4'd14 : ((spike_phase == 2'd1) ? 4'd7 : 4'd4);
                            if ((ask_dy + {5'd0, (4'd3 - ask_sub), 1'b0} + {6'd0, (4'd3 - ask_sub)}) <= {6'd0, ask_h}) begin
                                pr_spike_hit = 1'b1;
                                if (spike_phase == 2'd2)
                                    pr_spike_rgb = (ask_dy >= 10'd11) ? 12'hf33 : ((ask_dx[2:0] < 3'd4) ? 12'heef : 12'h789);
                                else if (spike_phase == 2'd1)
                                    pr_spike_rgb = anim_frame[2] ? 12'hf93 : 12'hfe6;
                                else
                                    pr_spike_rgb = 12'h678;
                            end else if ((spike_phase == 2'd1) && (ask_dy <= 10'd12) && a_sdither && anim_frame[2]) begin
                                pr_spike_hit = 1'b1;
                                pr_spike_rgb = 12'h921;
                            end
                        end
                    end
                end
            end
        end
    end

    // 11) L2 双人合推重箱 (32x32 + 2P 浮雕 + 推箱状态边光与扬尘)
    reg pr_box_hit; reg [11:0] pr_box_rgb;
    reg [9:0] abx_dx, abx_dy, abx_px, abx_py;
    reg [2:0] abx_cx, abx_cy;
    reg abx_2p_on, abx_dust;
    always @* begin
        pr_box_hit = 1'b0; pr_box_rgb = 12'h000;
        abx_dx = 10'd0; abx_dy = 10'd0; abx_px = 10'd0; abx_py = 10'd0;
        abx_cx = 3'd0; abx_cy = 3'd0; abx_2p_on = 1'b0; abx_dust = 1'b0;
        if (!is_title && box_present) begin
            if (in_rect(snx, sny, box_x, box_y, box_x + 10'd32, box_y + 10'd32)) begin
                pr_box_hit = 1'b1;
                abx_dx = snx - box_x;
                abx_dy = sny - box_y;
                if ((abx_dx == 10'd0) || (abx_dx == 10'd31) || (abx_dy == 10'd0) || (abx_dy == 10'd31)) begin
                    if (box_push_state == 2'd3)
                        pr_box_rgb = 12'h4f8;
                    else if (box_push_state == 2'd2)
                        pr_box_rgb = anim_frame[3] ? 12'h5f9 : 12'hfe4;
                    else if (box_push_state == 2'd1)
                        pr_box_rgb = anim_frame[2] ? 12'hfa3 : 12'hf52;
                    else
                        pr_box_rgb = 12'h112;
                end else if ((abx_dx == 10'd1) || (abx_dx == 10'd30) || (abx_dy == 10'd1) || (abx_dy == 10'd30)) begin
                    if (box_push_state >= 2'd2)
                        pr_box_rgb = 12'hbfe;
                    else if (box_push_state == 2'd1)
                        pr_box_rgb = 12'hfc4;
                    else
                        pr_box_rgb = ((abx_dx == 10'd1) || (abx_dy == 10'd1)) ? 12'h987 : 12'h322;
                end else if ((abx_dx < 10'd5) || (abx_dx >= 10'd27) || (abx_dy < 10'd5) || (abx_dy >= 10'd27)) begin
                    if ((((abx_dx == 10'd2) || (abx_dx == 10'd3)) || ((abx_dx == 10'd28) || (abx_dx == 10'd29))) &&
                        (((abx_dy == 10'd2) || (abx_dy == 10'd3)) || ((abx_dy == 10'd28) || (abx_dy == 10'd29))))
                        pr_box_rgb = (box_push_state >= 2'd2) ? 12'hff8 : 12'heca;
                    else if ((abx_dx == 10'd4) || (abx_dx == 10'd27) || (abx_dy == 10'd4) || (abx_dy == 10'd27))
                        pr_box_rgb = 12'h211;
                    else
                        pr_box_rgb = (abx_dy < 10'd4) ? 12'h655 : 12'h544;
                end else if ((abx_dx >= 10'd8) && (abx_dx <= 10'd23) && (abx_dy >= 10'd9) && (abx_dy <= 10'd22)) begin
                    if ((abx_dx == 10'd8) || (abx_dx == 10'd23) || (abx_dy == 10'd9) || (abx_dy == 10'd22)) begin
                        pr_box_rgb = 12'h211;
                    end else if ((abx_dx >= 10'd9) && (abx_dx <= 10'd22) && (abx_dy >= 10'd11) && (abx_dy <= 10'd20)) begin
                        abx_px = abx_dx - 10'd9;
                        abx_py = abx_dy - 10'd11;
                        abx_cx = abx_px[3:1];
                        abx_cy = abx_py[3:1];
                        case (abx_cy)
                            3'd0: abx_2p_on = (abx_cx != 3'd3);
                            3'd1: abx_2p_on = (abx_cx == 3'd2) || (abx_cx == 3'd4) || (abx_cx == 3'd6);
                            3'd2: abx_2p_on = (abx_cx != 3'd3);
                            3'd3: abx_2p_on = (abx_cx == 3'd0) || (abx_cx == 3'd4);
                            default: abx_2p_on = (abx_cx <= 3'd2) || (abx_cx == 3'd4);
                        endcase
                        if (abx_2p_on)
                            pr_box_rgb = (box_push_state >= 2'd2) ? 12'h7fa :
                                         ((box_push_state == 2'd1) ? 12'hfd5 : 12'heba);
                        else
                            pr_box_rgb = 12'h322;
                    end else begin
                        pr_box_rgb = 12'h322;
                    end
                end else if ((absdiff(abx_dx, abx_dy) <= 10'd1) || (absdiff(abx_dx + abx_dy, 10'd31) <= 10'd1)) begin
                    pr_box_rgb = ((abx_dx == abx_dy) || (abx_dx + abx_dy == 10'd31)) ? 12'h975 : 12'h754;
                end else if ((abx_dy == 10'd8) || (abx_dy == 10'd16) || (abx_dy == 10'd23)) begin
                    pr_box_rgb = 12'h421;
                end else begin
                    pr_box_rgb = ((abx_dx[2] ^ abx_dy[3]) ? 12'h853 : 12'h742);
                end
            end else if ((eff_level == 3'd2) && in_rect(snx, sny, 10'd192, 10'd448, 10'd224, 10'd453)) begin
                pr_box_hit = 1'b1;
                if ((snx == 10'd192) || (snx == 10'd223) || (sny == 10'd452))
                    pr_box_rgb = 12'h122;
                else if (sny <= 10'd449)
                    pr_box_rgb = (box_push_state == 2'd3) ? 12'h7fa : (anim_frame[4] ? 12'h5f9 : 12'h2b7);
                else
                    pr_box_rgb = (box_push_state == 2'd3) ? 12'h3d7 : 12'h174;
            end else if ((box_push_state == 2'd2) && (sny >= box_y + 10'd24) && (sny < box_y + 10'd32)) begin
                abx_dust = ((box_x >= 10'd6) && (snx >= box_x - 10'd6) && (snx < box_x) &&
                            (((snx + {8'd0, anim_frame[3:2]} == box_x - 10'd2) ||
                              (snx + {8'd0, anim_frame[3:2]} == box_x - 10'd3)) &&
                             ((sny == box_y + 10'd28) || (sny == box_y + 10'd29)))) ||
                           ((snx >= box_x + 10'd32) && (snx < box_x + 10'd38) &&
                            (((snx == box_x + 10'd33 + {8'd0, anim_frame[3:2]}) ||
                              (snx == box_x + 10'd34 + {8'd0, anim_frame[3:2]})) &&
                             ((sny == box_y + 10'd28) || (sny == box_y + 10'd29))));
                if (abx_dust) begin
                    pr_box_hit = 1'b1;
                    pr_box_rgb = anim_frame[3] ? 12'heda : 12'hb96;
                end
            end
        end
    end

    // 12) L4 重力反转开关 (最多 2 枚 24x24 八角悬浮晶球 + ↑↓ 双箭头)
    reg pr_grav_hit; reg [11:0] pr_grav_rgb;
    reg [9:0] agv_x, agv_y, agv_dx, agv_dy, agv_rx, agv_ry;
    reg agv_en, agv_up, agv_dn, agv_hi_up;
    wire grav_any = |player_grav_inv;
    integer igv;
    always @* begin
        pr_grav_hit = 1'b0; pr_grav_rgb = 12'h000;
        agv_x = 10'd0; agv_y = 10'd0; agv_dx = 10'd0; agv_dy = 10'd0; agv_rx = 10'd0; agv_ry = 10'd0;
        agv_en = 1'b0; agv_up = 1'b0; agv_dn = 1'b0; agv_hi_up = 1'b0;
        if (!is_title) begin
            for (igv = 0; igv < 2; igv = igv + 1) begin
                agv_en = (igv == 0) ? grav_sw_present : grav_sw2_present;
                agv_x  = (igv == 0) ? grav_sw_x       : grav_sw2_x;
                agv_y  = (igv == 0) ? grav_sw_y       : grav_sw2_y;
                if (agv_en && in_rect(snx, sny, agv_x, agv_y, agv_x + 10'd24, agv_y + 10'd24)) begin
                    agv_dx = snx - agv_x;
                    agv_dy = sny - agv_y;
                    agv_rx = (agv_dx >= 10'd12) ? (agv_dx - 10'd12) : (10'd11 - agv_dx);
                    agv_ry = (agv_dy >= 10'd12) ? (agv_dy - 10'd12) : (10'd11 - agv_dy);
                    if ((agv_rx + agv_ry) <= 10'd15) begin
                        pr_grav_hit = 1'b1;
                        agv_hi_up = (igv == 0) ? grav_any : !grav_any;
                        agv_up = (((agv_dy == 10'd5) && ((agv_dx == 10'd8) || (agv_dx == 10'd9))) ||
                                  (((agv_dy == 10'd6) || (agv_dy == 10'd7)) && (agv_dx >= 10'd7) && (agv_dx <= 10'd10)) ||
                                  (((agv_dy == 10'd8) || (agv_dy == 10'd9)) && (agv_dx >= 10'd6) && (agv_dx <= 10'd11)) ||
                                  ((agv_dy >= 10'd10) && (agv_dy <= 10'd17) && ((agv_dx == 10'd8) || (agv_dx == 10'd9))));
                        agv_dn = (((agv_dy >= 10'd6) && (agv_dy <= 10'd13) && ((agv_dx == 10'd14) || (agv_dx == 10'd15))) ||
                                  (((agv_dy == 10'd14) || (agv_dy == 10'd15)) && (agv_dx >= 10'd12) && (agv_dx <= 10'd17)) ||
                                  (((agv_dy == 10'd16) || (agv_dy == 10'd17)) && (agv_dx >= 10'd13) && (agv_dx <= 10'd16)) ||
                                  ((agv_dy == 10'd18) && ((agv_dx == 10'd14) || (agv_dx == 10'd15))));
                        if ((agv_rx == 10'd11) || (agv_ry == 10'd11) || ((agv_rx + agv_ry) == 10'd15))
                            pr_grav_rgb = 12'h112;
                        else if ((agv_rx >= 10'd9) || (agv_ry >= 10'd9) || ((agv_rx + agv_ry) >= 10'd13))
                            pr_grav_rgb = grav_any ? (anim_frame[4] ? 12'hf7f : 12'hd4f)
                                                   : (anim_frame[4] ? 12'h6ff : 12'h3df);
                        else if (agv_up)
                            pr_grav_rgb = agv_hi_up ? 12'hfff : (grav_any ? 12'h84a : 12'h48a);
                        else if (agv_dn)
                            pr_grav_rgb = agv_hi_up ? (grav_any ? 12'h84a : 12'h48a) : 12'hfff;
                        else if ((agv_rx + agv_ry) == 10'd10)
                            pr_grav_rgb = grav_any ? 12'h629 : 12'h268;
                        else
                            pr_grav_rgb = grav_any ? 12'h315 : 12'h135;
                    end
                end
            end
        end
    end

    // 13) L4 风区 (矩形虚线框 + 2px 友好四向流动风纹，避开实心瓦片且位于角色之下)
    reg pr_wind_hit; reg [11:0] pr_wind_rgb;
    reg [9:0] aw_dx, aw_dy;
    reg [3:0] aw_lane;
    reg [5:0] aw_pos;
    always @* begin
        pr_wind_hit = 1'b0; pr_wind_rgb = 12'h000;
        aw_dx = 10'd0; aw_dy = 10'd0; aw_lane = 4'd0; aw_pos = 6'd0;
        if (!is_title && wind_present && !a_solid && (wind_w >= 10'd4) && (wind_h >= 10'd4) &&
            in_rect(snx, sny, wind_x, wind_y, wind_x + wind_w, wind_y + wind_h)) begin
            aw_dx = snx - wind_x;
            aw_dy = sny - wind_y;
            if ((aw_dy < 10'd2) || (aw_dy + 10'd2 >= wind_h)) begin
                if ((aw_dx < 10'd6) || (aw_dx + 10'd6 >= wind_w)) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = 12'h6ef;
                end else if (aw_dx[2] == 1'b0) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = 12'h389;
                end
            end else if ((aw_dx < 10'd2) || (aw_dx + 10'd2 >= wind_w)) begin
                if ((aw_dy < 10'd6) || (aw_dy + 10'd6 >= wind_h)) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = 12'h6ef;
                end else if (aw_dy[2] == 1'b0) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = 12'h389;
                end
            end else begin
                if (!wind_dir[1]) begin
                    aw_lane = aw_dy[3:0];
                    aw_pos = wind_dir[0]
                           ? (6'd63 - aw_dx[5:0] - {anim_frame[4:0], 1'b0} + {aw_dy[5:4], 4'd0})
                           : (aw_dx[5:0] - {anim_frame[4:0], 1'b0} + {aw_dy[5:4], 4'd0});
                end else begin
                    aw_lane = aw_dx[3:0];
                    aw_pos = wind_dir[0]
                           ? (aw_dy[5:0] - {anim_frame[4:0], 1'b0} + {aw_dx[5:4], 4'd0})
                           : (6'd63 - aw_dy[5:0] - {anim_frame[4:0], 1'b0} + {aw_dx[5:4], 4'd0});
                end
                if (((aw_lane == 4'd6) || (aw_lane == 4'd7)) && (aw_pos < 6'd24)) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = (aw_pos >= 6'd20) ? 12'heff :
                                  ((aw_pos >= 6'd10) ? 12'h5df : 12'h279);
                end else if (((aw_lane == 4'd12) || (aw_lane == 4'd13)) && (aw_pos >= 6'd36) && (aw_pos < 6'd48)) begin
                    pr_wind_hit = 1'b1;
                    pr_wind_rgb = (aw_pos >= 6'd44) ? 12'h9ff : 12'h39b;
                end
            end
        end
    end

    // 14) 往复移动悬浮平台 (最多 2 座，实心载体 8px [x..x+w-1, y..y+7] + 底部 5px 推进光焰装饰)
    reg pr_mplat_hit; reg [11:0] pr_mplat_rgb;
    reg [9:0] amp_x, amp_y, amp_w, amp_dx, amp_dy, amp_fl;
    integer imp;
    always @* begin
        pr_mplat_hit = 1'b0; pr_mplat_rgb = 12'h000;
        amp_x = 10'd0; amp_y = 10'd0; amp_w = 10'd0; amp_dx = 10'd0; amp_dy = 10'd0; amp_fl = 10'd0;
        if (!is_title) begin
            for (imp = 0; imp < 2; imp = imp + 1) begin
                if (mplat_present[imp]) begin
                    amp_x = mplat_x[imp * 10 +: 10];
                    amp_y = mplat_y[imp * 10 +: 10];
                    amp_w = mplat_w[imp * 10 +: 10];
                    if ((amp_w >= 10'd24) && in_rect(snx, sny, amp_x, amp_y, amp_x + amp_w, amp_y + 10'd13)) begin
                        amp_dx = snx - amp_x;
                        amp_dy = sny - amp_y;
                        if (amp_dy < 10'd8) begin
                            if (!((amp_dx == 10'd0 || amp_dx + 10'd1 == amp_w) && (amp_dy == 10'd0 || amp_dy == 10'd7))) begin
                                pr_mplat_hit = 1'b1;
                                if ((amp_dx == 10'd0) || (amp_dx + 10'd1 == amp_w) || (amp_dy == 10'd0) || (amp_dy == 10'd7))
                                    pr_mplat_rgb = 12'h112;
                                else if (amp_dy == 10'd1)
                                    pr_mplat_rgb = 12'h9ff;
                                else if (amp_dy == 10'd2)
                                    pr_mplat_rgb = 12'h4cd;
                                else if ((amp_dy == 10'd4) || (amp_dy == 10'd5))
                                    pr_mplat_rgb = (((amp_dx[3:0] - anim_frame[3:0]) & 4'd7) < 4'd3) ? 12'h5ff : 12'h257;
                                else if ((amp_dy == 10'd6) && ((amp_dx == 10'd4) || (amp_dx + 10'd5 == amp_w)))
                                    pr_mplat_rgb = 12'h89a;
                                else
                                    pr_mplat_rgb = 12'h457;
                            end
                        end else begin
                            // 底部左右双磁悬浮推进光焰装饰 (dy = 8..12，非碰撞区)
                            amp_fl = anim_frame[1] ? 10'd12 : 10'd11;
                            if ((amp_dy <= amp_fl) &&
                                (((amp_dx >= 10'd5) && (amp_dx <= 10'd10)) ||
                                 ((amp_dx + 10'd11 >= amp_w) && (amp_dx + 10'd6 <= amp_w)))) begin
                                if ((amp_dy <= 10'd9) ||
                                    ((amp_dx >= 10'd6) && (amp_dx <= 10'd9)) ||
                                    ((amp_dx + 10'd10 >= amp_w) && (amp_dx + 10'd7 <= amp_w))) begin
                                    pr_mplat_hit = 1'b1;
                                    pr_mplat_rgb = (amp_dy == 10'd8) ? 12'hfff :
                                                   ((amp_dy <= 10'd10) ? 12'h5ff : 12'h29d);
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    // 15) 踩踏塌陷脆砖 (最多 3 组，32x16；0=完整龟裂, 1=抖动闪红预警+掉渣, 2=塌陷重构虚影)
    reg pr_crumb_hit; reg [11:0] pr_crumb_rgb;
    reg [9:0] acr_x, acr_y, acr_dx, acr_dy, acr_rx;
    reg [1:0] acr_st;
    integer icr;
    always @* begin
        pr_crumb_hit = 1'b0; pr_crumb_rgb = 12'h000;
        acr_x = 10'd0; acr_y = 10'd0; acr_dx = 10'd0; acr_dy = 10'd0; acr_rx = 10'd0; acr_st = 2'd0;
        if (!is_title) begin
            for (icr = 0; icr < 3; icr = icr + 1) begin
                if (crumb_present[icr]) begin
                    acr_st = crumb_state[icr * 2 +: 2];
                    acr_x = crumb_x[icr * 10 +: 10];
                    acr_y = crumb_y[icr * 10 +: 10];
                    if (acr_st == 2'd2) begin
                        // 已塌陷：绘半透重构虚线轮廓
                        if (in_rect(snx, sny, acr_x, acr_y, acr_x + 10'd32, acr_y + 10'd16)) begin
                            acr_dx = snx - acr_x;
                            acr_dy = sny - acr_y;
                            if (((acr_dx == 10'd0) || (acr_dx == 10'd31) || (acr_dy == 10'd0) || (acr_dy == 10'd15)) &&
                                (snx[1] ^ sny[1])) begin
                                pr_crumb_hit = 1'b1;
                                pr_crumb_rgb = 12'h367;
                            end
                        end
                    end else begin
                        acr_rx = (acr_st == 2'd1) ? (anim_frame[0] ? (acr_x + 10'd1) : ((acr_x > 10'd0) ? (acr_x - 10'd1) : 10'd0)) : acr_x;
                        if (in_rect(snx, sny, acr_rx, acr_y, acr_rx + 10'd32, acr_y + 10'd16)) begin
                            acr_dx = snx - acr_rx;
                            acr_dy = sny - acr_y;
                            pr_crumb_hit = 1'b1;
                            if ((acr_dx == 10'd0) || (acr_dx == 10'd31) || (acr_dy == 10'd0) || (acr_dy == 10'd15))
                                pr_crumb_rgb = (acr_st == 2'd1) ? (anim_frame[2] ? 12'hf32 : 12'hfe4) : 12'h211;
                            else if (((acr_dx == 10'd10) && (acr_dy >= 10'd2) && (acr_dy <= 10'd9)) ||
                                     ((acr_dx == 10'd21) && (acr_dy >= 10'd4) && (acr_dy <= 10'd13)) ||
                                     ((acr_dy == 10'd8)  && (acr_dx >= 10'd10) && (acr_dx <= 10'd21)) ||
                                     ((acr_dx == (10'd6 + acr_dy[3:1])) && (acr_dy >= 10'd9)))
                                pr_crumb_rgb = (acr_st == 2'd1) ? (anim_frame[2] ? 12'hff6 : 12'hf31) : 12'h311;
                            else if ((acr_dy == 10'd1) || (acr_dy == 10'd2))
                                pr_crumb_rgb = (acr_st == 2'd1) ? 12'hf84 : 12'hd95;
                            else if (acr_dy >= 10'd13)
                                pr_crumb_rgb = (acr_st == 2'd1) ? 12'h821 : 12'h632;
                            else
                                pr_crumb_rgb = (acr_st == 2'd1) ? (anim_frame[2] ? 12'hc42 : 12'ha53) : 12'h963;
                        end else if ((acr_st == 2'd1) && in_rect(snx, sny, acr_x + 10'd4, acr_y + 10'd16, acr_x + 10'd28, acr_y + 10'd24)) begin
                            // 抖动掉落碎石渣
                            acr_dx = snx - acr_x;
                            acr_dy = sny - (acr_y + 10'd16);
                            if ((((acr_dx == 10'd7) || (acr_dx == 10'd8))   && (acr_dy[2:0] == anim_frame[2:0])) ||
                                (((acr_dx == 10'd16) || (acr_dx == 10'd17)) && (acr_dy[2:0] == (anim_frame[2:0] ^ 3'd4))) ||
                                (((acr_dx == 10'd24) || (acr_dx == 10'd25)) && (acr_dy[2:0] == (anim_frame[2:0] + 3'd2)))) begin
                                pr_crumb_hit = 1'b1;
                                pr_crumb_rgb = 12'hf94;
                            end
                        end
                    end
                end
            end
        end
    end

    // 16) 定点脉冲炮塔 (1 座，20x18，dir=0 向右 / dir=1 向左)
    reg pr_turret_hit; reg [11:0] pr_turret_rgb;
    reg [9:0] atr_dx, atr_dy;
    always @* begin
        pr_turret_hit = 1'b0; pr_turret_rgb = 12'h000;
        atr_dx = 10'd0; atr_dy = 10'd0;
        if (!is_title && turret_present &&
            in_rect(snx, sny, turret_x, turret_y, turret_x + 10'd20, turret_y + 10'd18)) begin
            atr_dx = turret_dir ? (10'd19 - (snx - turret_x)) : (snx - turret_x);
            atr_dy = sny - turret_y;
            if (atr_dx < 10'd5) begin
                // 后部壁挂装甲座
                pr_turret_hit = 1'b1;
                if ((atr_dx == 10'd0) || (atr_dy == 10'd0) || (atr_dy == 10'd17))
                    pr_turret_rgb = 12'h112;
                else if ((atr_dx == 10'd2) && ((atr_dy == 10'd3) || (atr_dy == 10'd14)))
                    pr_turret_rgb = 12'h9ab;
                else
                    pr_turret_rgb = 12'h345;
            end else if ((atr_dx < 10'd14) && (atr_dy >= 10'd2) && (atr_dy < 10'd16)) begin
                // 炮塔主机箱与充能脉冲核
                pr_turret_hit = 1'b1;
                if ((atr_dx == 10'd5) || (atr_dx == 10'd13) || (atr_dy == 10'd2) || (atr_dy == 10'd15))
                    pr_turret_rgb = 12'h112;
                else if ((atr_dx >= 10'd8) && (atr_dx <= 10'd10) && (atr_dy >= 10'd7) && (atr_dy <= 10'd10))
                    pr_turret_rgb = anim_frame[3] ? 12'hff6 : 12'hf52;
                else if (atr_dy <= 10'd4)
                    pr_turret_rgb = 12'h679;
                else
                    pr_turret_rgb = 12'h457;
            end else if ((atr_dx >= 10'd14) && (atr_dy >= 10'd5) && (atr_dy < 10'd13)) begin
                // 等离子炮管与电磁线圈
                pr_turret_hit = 1'b1;
                if ((atr_dy == 10'd5) || (atr_dy == 10'd12))
                    pr_turret_rgb = 12'h112;
                else if ((atr_dx == 10'd19) && (atr_dy >= 10'd7) && (atr_dy <= 10'd10))
                    pr_turret_rgb = anim_frame[2] ? 12'hfff : 12'hf93;
                else if (atr_dx == 10'd16)
                    pr_turret_rgb = 12'h4ef;
                else if (atr_dy == 10'd6)
                    pr_turret_rgb = 12'h89b;
                else
                    pr_turret_rgb = 12'h568;
            end
        end
    end

    // 16 类机关优先级合并（单级多路选择，风区垫底以不遮挡任何机关与角色）
    reg a_prop_hit;
    reg [11:0] a_prop_rgb;
    always @* begin
        a_prop_hit = 1'b1;
        if (pr_spike_hit)        a_prop_rgb = pr_spike_rgb;
        else if (pr_turret_hit)  a_prop_rgb = pr_turret_rgb;
        else if (pr_spring_hit)  a_prop_rgb = pr_spring_rgb;
        else if (pr_plate_hit)   a_prop_rgb = pr_plate_rgb;
        else if (pr_grav_hit)    a_prop_rgb = pr_grav_rgb;
        else if (pr_box_hit)     a_prop_rgb = pr_box_rgb;
        else if (pr_mplat_hit)   a_prop_rgb = pr_mplat_rgb;
        else if (pr_crumb_hit)   a_prop_rgb = pr_crumb_rgb;
        else if (pr_lock_hit)    a_prop_rgb = pr_lock_rgb;
        else if (pr_exit_hit)    a_prop_rgb = pr_exit_rgb;
        else if (pr_portal_hit)  a_prop_rgb = pr_portal_rgb;
        else if (pr_bridge_hit)  a_prop_rgb = pr_bridge_rgb;
        else if (pr_bwall_hit)   a_prop_rgb = pr_bwall_rgb;
        else if (pr_gate_hit)    a_prop_rgb = pr_gate_rgb;
        else if (pr_crack_hit)   a_prop_rgb = pr_crack_rgb;
        else if (pr_wind_hit)    a_prop_rgb = pr_wind_rgb;
        else begin
            a_prop_hit = 1'b0;
            a_prop_rgb = 12'h000;
        end
    end

    // ------------------------------------------------------------------
    // A.2 三名角色、皇冠、P1 二段跳、L3 手电筒、星星、Boss、火球、死亡碎片
    // ------------------------------------------------------------------
    wire [2:0] a_pl_hit, a_crown_hit, a_crown_gem, a_shadow_hit, a_dock_hit;
    wire [35:0] a_pl_rgb;
    wire [2:0] a_p_light [0:2];

    genvar p;
    generate
        for (p = 0; p < 3; p = p + 1) begin : player_sprites
            wire [9:0] left = player_x[p * 10 +: 10];
            wire [9:0] top  = player_y[p * 10 +: 10];
            wire [9:0] pcx  = left + 10'd10;
            wire [9:0] pcy  = top  + 10'd12;
            wire [9:0] dx   = snx - left;
            wire [9:0] dy   = sny - top;
            wire [9:0] odx  = absdiff(snx, pcx);
            wire [9:0] ody  = absdiff(sny, pcy);
            wire inv = player_grav_inv[p];
            wire visible = !is_title && !player_dead[p] && !(player_invuln[p] && anim_frame[2]) &&
                           (warp_progress < 6'd38);
            wire warp_s1 = (warp_progress >= 6'd1)  && (warp_progress <= 6'd14);
            wire warp_s2 = (warp_progress >= 6'd15) && (warp_progress <= 6'd24);
            wire warp_s3 = (warp_progress >= 6'd25) && (warp_progress <= 6'd32);
            wire warp_s4 = (warp_progress >= 6'd33) && (warp_progress <= 6'd37);
            wire [1:0] pose = (!grounded[p] || exit_warping) ? 2'd2 :
                              ((move_left[p] ^ move_right[p]) && anim_frame[3]) ? 2'd1 : 2'd0;

            // 常规 20x24 采样（常态 + 吸入阶段 1 全息扫描态）
            wire in_full = visible && (!exit_warping || warp_s1) &&
                           in_rect(snx, sny, left, top, left + PLAYER_WIDTH, top + PLAYER_HEIGHT);
            wire [3:0] sx_full = player_facing[p] ? (4'd9 - dx[4:1]) : dx[4:1];
            wire [3:0] sy_full = inv ? (4'd11 - dy[4:1]) : dy[4:1];

            // 吸入阶段 2 量子压缩 10x12 采样（中心对齐，0 乘法器）
            wire in_half = visible && warp_s2 &&
                           (pcx >= 10'd5) && (pcy >= 10'd6) &&
                           in_rect(snx, sny, pcx - 10'd5, pcy - 10'd6, pcx + 10'd5, pcy + 10'd6);
            wire [9:0] hdx = snx - (pcx - 10'd5);
            wire [9:0] hdy = sny - (pcy - 10'd6);
            wire [3:0] sx_half = player_facing[p] ? (4'd9 - hdx[3:0]) : hdx[3:0];
            wire [3:0] sy_half = inv ? (4'd11 - hdy[3:0]) : hdy[3:0];

            wire [3:0] sx = warp_s2 ? sx_half : sx_full;
            wire [3:0] sy = warp_s2 ? sy_half : sy_full;
            wire [2:0] code = (in_full || in_half) ? sprite_pixel(p[1:0], pose, sx, sy) : 3'd0;
            wire [11:0] base_rgb = player_palette(p[1:0], code);
            wire [11:0] role_glow = (p == 0) ? 12'hf65 : ((p == 1) ? 12'h4ff : 12'hfe4);

            // 吸入阶段 2 外围电青能量壳、阶段 3 6x6 量子核、阶段 4 3x3 奇点光粒
            wire s2_rim = visible && warp_s2 && (odx <= 10'd6) && (ody <= 10'd7) &&
                          ((odx == 10'd6) || (ody == 10'd7)) && (snx[0] ^ sny[0] ^ anim_frame[1]);
            wire s3_orb = visible && warp_s3 && ((odx + ody) <= 10'd4);
            wire s4_dot = visible && warp_s4 && (odx <= 10'd1) && (ody <= 10'd1);

            wire [9:0] cy     = sny + {9'd0, anim_frame[5]};
            wire [9:0] cy_inv = (sny >= 10'd1) ? (sny - {9'd0, anim_frame[5]}) : 10'd0;

            assign a_pl_hit[p] = (code != 3'd0) || s2_rim || s3_orb || s4_dot;
            assign a_pl_rgb[p * 12 +: 12] =
                s4_dot ? (((odx == 10'd0) && (ody == 10'd0)) ? 12'hfff : 12'h6ff) :
                s3_orb ? (((odx + ody) <= 10'd2) ? 12'hfff : role_glow) :
                (code != 3'd0) ? (
                    warp_s2 ? ((sny[0] ^ anim_frame[1]) ? 12'hbff : base_rgb) :
                    warp_s1 ? ((sny[1] ^ anim_frame[1]) ? ((code == 3'd1) ? 12'h4ef : 12'h9ff) : base_rgb) :
                    base_rgb
                ) : 12'h5ff;

            // 先到门口等待队友时的反重力全息停泊光环（替代普通脚下黑影）
            assign a_dock_hit[p] = visible && !exit_warping && exit_open && arrived[p] &&
                                   ((sny == top + PLAYER_HEIGHT + 10'd1) || (sny == top + PLAYER_HEIGHT + 10'd2)) &&
                                   (odx <= ((sny == top + PLAYER_HEIGHT + 10'd1) ? 10'd11 : 10'd8)) &&
                                   ((odx >= 10'd5) || (snx[1] ^ anim_frame[2]));

            assign a_shadow_hit[p] = visible && !exit_warping && !(exit_open && arrived[p]) && grounded[p] && (inv ?
                ((top >= 10'd42) && (
                    ((sny + 10'd1 == top) && (snx >= left + 10'd2) && (snx < left + 10'd18)) ||
                    ((sny + 10'd2 == top) && (snx >= left + 10'd5) && (snx < left + 10'd15)))) :
                (((sny == top + PLAYER_HEIGHT) && (snx >= left + 10'd2) && (snx < left + 10'd18)) ||
                 ((sny == top + PLAYER_HEIGHT + 10'd1) && (snx >= left + 10'd5) && (snx < left + 10'd15))));

            assign a_crown_hit[p] = visible && !exit_warping && arrived[p] && (inv ?
                ((top + PLAYER_HEIGHT + 10'd8 < 10'd480) && (sny >= 10'd1)
                 && in_rect(snx, cy_inv, left + 10'd6, top + PLAYER_HEIGHT + 10'd2, left + 10'd14, top + PLAYER_HEIGHT + 10'd7)
                 && (
                     (cy_inv == top + PLAYER_HEIGHT + 10'd2) || (cy_inv == top + PLAYER_HEIGHT + 10'd3) ||
                     (((cy_inv == top + PLAYER_HEIGHT + 10'd4) || (cy_inv == top + PLAYER_HEIGHT + 10'd5)) &&
                      ((snx == left + 10'd6) || (snx == left + 10'd9) || (snx == left + 10'd10) || (snx == left + 10'd13))) ||
                     ((cy_inv == top + PLAYER_HEIGHT + 10'd6) && ((snx == left + 10'd9) || (snx == left + 10'd10)))
                 )) :
                ((top >= 10'd48)
                 && in_rect(snx, cy, left + 10'd6, top - 10'd7, left + 10'd14, top - 10'd2)
                 && (
                     (cy == top - 10'd3) || (cy == top - 10'd4) ||
                     (((cy == top - 10'd5) || (cy == top - 10'd6)) &&
                      ((snx == left + 10'd6) || (snx == left + 10'd9) || (snx == left + 10'd10) || (snx == left + 10'd13))) ||
                     ((cy == top - 10'd7) && ((snx == left + 10'd9) || (snx == left + 10'd10)))
                 )));
            assign a_crown_gem[p] = (inv ? (cy_inv == top + PLAYER_HEIGHT + 10'd3) : (cy == top - 10'd4))
                                  && ((snx == left + 10'd9) || (snx == left + 10'd10));

            // L3 手电筒四级圆光圈：P1 广角斥候视野 (R≈120px) vs P2/P3 标准视野 (R≈78px)
            wire [9:0] ldx = odx;
            wire [9:0] ldy = ody;
            wire in_lbox = dark_mode && !player_dead[p] &&
                           ((p == 0) ? ((ldx < 10'd126) && (ldy < 10'd126))
                                     : ((ldx < 10'd84)  && (ldy < 10'd84)));
            wire [5:0] qx = ldx[6:1];
            wire [5:0] qy = ldy[6:1];
            wire [12:0] lr2 = ({7'd0, qx} * {7'd0, qx}) + ({7'd0, qy} * {7'd0, qy});
            assign a_p_light[p] = !in_lbox ? 3'd0 :
                                  (p == 0) ? (
                                      (lr2 <= 13'd1600) ? 3'd4 :
                                      (lr2 <= 13'd2209) ? 3'd3 :
                                      (lr2 <= 13'd2916) ? 3'd2 :
                                      (lr2 <= 13'd3600) ? 3'd1 : 3'd0
                                  ) : (
                                      (lr2 <= 13'd576)  ? 3'd4 :
                                      (lr2 <= 13'd841)  ? 3'd3 :
                                      (lr2 <= 13'd1156) ? 3'd2 :
                                      (lr2 <= 13'd1521) ? 3'd1 : 3'd0
                                  );
        end
    endgenerate

    wire [2:0] a_light_01 = (a_p_light[0] > a_p_light[1]) ? a_p_light[0] : a_p_light[1];
    wire [2:0] a_light    = (a_light_01 > a_p_light[2])   ? a_light_01   : a_p_light[2];

    wire [9:0] p1x = player_x[9:0];
    wire [9:0] p1y = player_y[9:0];
    wire p1_inv = player_grav_inv[0];
    wire a_djump_hit = !is_title && !exit_warping && p1_djump_used && !grounded[0] && !player_dead[0] && (p1_inv ?
                       ((p1y >= 10'd45) && in_rect(snx, sny, p1x + 10'd3, p1y - 10'd5, p1x + 10'd17, p1y) &&
                        ((sny + 10'd3 >= p1y) || (((snx - p1x) & 10'd1) != {9'd0, anim_frame[2]}))) :
                       (in_rect(snx, sny, p1x + 10'd3, p1y + PLAYER_HEIGHT, p1x + 10'd17, p1y + PLAYER_HEIGHT + 10'd5) &&
                        ((sny < p1y + PLAYER_HEIGHT + 10'd3) || (((snx - p1x) & 10'd1) != {9'd0, anim_frame[2]}))));
    wire [11:0] a_djump_rgb = p1_inv ?
                              ((sny + 10'd1 == p1y) ? 12'hff8 :
                               ((sny + 10'd3 >= p1y) ? 12'hf82 : 12'hf31)) :
                              ((sny == p1y + PLAYER_HEIGHT) ? 12'hff8 :
                               ((sny <= p1y + PLAYER_HEIGHT + 10'd2) ? 12'hf82 : 12'hf31));

    // P2 空中相位光翼特效 + EMP 相位抑场扩散光环
    wire [9:0] p2x = player_x[19:10];
    wire [9:0] p2y = player_y[19:10];
    wire p2_w_l = (p2x >= 10'd6) && in_rect(snx, sny, p2x - 10'd6, p2y + 10'd3, p2x, p2y + 10'd17);
    wire p2_w_r = in_rect(snx, sny, p2x + PLAYER_WIDTH, p2y + 10'd3, p2x + PLAYER_WIDTH + 10'd6, p2y + 10'd17);
    wire [9:0] p2_wdx = p2_w_l ? (p2x - 10'd1 - snx) : (snx - (p2x + PLAYER_WIDTH));
    wire [9:0] p2_wdy = sny - (p2y + 10'd3);
    wire [9:0] p2_wtop = anim_frame[2] ? {1'b0, p2_wdx[9:1]} : p2_wdx;
    wire [9:0] p2_wbot = 10'd13 - {1'b0, p2_wdx[9:1]};
    wire a_p2_wing_hit = !is_title && !exit_warping && p2_gliding && !grounded[1] && !player_dead[1] &&
                         !(player_invuln[1] && anim_frame[2]) &&
                         (p2_w_l || p2_w_r) && (p2_wdy >= p2_wtop) && (p2_wdy <= p2_wbot);
    wire [11:0] a_p2_wing_rgb = (p2_wdx <= 10'd1) ? 12'heff : ((p2_wdx <= 10'd3) ? 12'h4ff : 12'h19d);

    wire [9:0] p2_jdx = absdiff(snx, p2x + 10'd10);
    wire [9:0] p2_jdy = absdiff(sny, p2y + 10'd12);
    wire [9:0] p2_joct = (p2_jdx > p2_jdy) ? (p2_jdx + {1'b0, p2_jdy[9:1]}) : (p2_jdy + {1'b0, p2_jdx[9:1]});
    wire [9:0] p2_jr   = 10'd14 + {7'd0, anim_frame[3:2], 1'b0};
    wire a_p2_jam_hit  = !is_title && !exit_warping && p2_jam_fx && !player_dead[1] &&
                         (p2_jdx <= 10'd22) && (p2_jdy <= 10'd22) &&
                         ((p2_joct == p2_jr) || (p2_joct == p2_jr + 10'd1)) &&
                         ((p2_joct == p2_jr) || (snx[1] ^ sny[1]));
    wire [11:0] a_p2_jam_rgb = (p2_joct == p2_jr) ? 12'h5ff : 12'h3fa;

    // P3 泰坦光盾：p3_shield_fx=格挡爆发金环；p3_shield_ready=冷却就绪双侧金芒括号
    wire [9:0] p3x = player_x[29:20];
    wire [9:0] p3y = player_y[29:20];
    wire [9:0] p3_sdx = absdiff(snx, p3x + 10'd10);
    wire [9:0] p3_sdy = absdiff(sny, p3y + 10'd12);
    wire [9:0] p3_smd = p3_sdx + p3_sdy;
    wire p3_shd_burst = p3_shield_fx &&
                        (p3_sdx <= 10'd16) && (p3_sdy <= 10'd18) &&
                        (p3_smd >= 10'd16) && (p3_smd <= 10'd18) &&
                        ((p3_smd == 10'd17) || (snx[0] ^ sny[0] ^ anim_frame[2]));
    wire p3_shd_rdy   = !p3_shield_fx && p3_shield_ready &&
                        (((p3_sdx == 10'd12) && (p3_sdy <= 10'd7)) ||
                         ((p3_sdx == 10'd11) && (p3_sdy == 10'd8))) &&
                        ((p3_sdy <= 10'd4) || (sny[1] ^ anim_frame[4]));
    wire a_p3_shd_hit = !is_title && !exit_warping && !player_dead[2] &&
                        !(player_invuln[2] && anim_frame[2]) &&
                        (p3_shd_burst || p3_shd_rdy);
    wire [11:0] a_p3_shd_rgb = p3_shd_burst ? ((p3_smd == 10'd17) ? 12'hff9 : 12'hfa2)
                                            : ((p3_sdy <= 10'd2) ? 12'hff9 : 12'hfc3);

    reg a_cstar_hit; reg [11:0] a_cstar_rgb;
    reg [9:0] st_x, st_y, st_dx, st_dy;
    reg [1:0] st_code;
    wire [1:0] star_bob = anim_frame[5] ? anim_frame[4:3] : ~anim_frame[4:3];
    integer si;
    always @* begin
        a_cstar_hit = 1'b0; a_cstar_rgb = 12'h000;
        st_x = 10'd0; st_y = 10'd0; st_dx = 10'd0; st_dy = 10'd0; st_code = 2'd0;
        if (!is_title) begin
            for (si = 0; si < 3; si = si + 1) begin
                if (star_present[si]) begin
                    st_x = star_x[si * 10 +: 10];
                    st_y = star_y[si * 10 +: 10] + {8'd0, star_bob};
                    if (in_rect(snx, sny, st_x, st_y, st_x + 10'd16, st_y + 10'd16)) begin
                        st_dx = snx - st_x;
                        st_dy = sny - st_y;
                        st_code = star_pixel(st_dx[3:1], st_dy[3:1]);
                        if (st_code != 2'd0) begin
                            a_cstar_hit = 1'b1;
                            // 角色专属三色星星: 0=P1红星, 1=P2青星, 2=P3金星
                            if (si == 0) begin
                                if (st_code == 2'd1)      a_cstar_rgb = 12'h611;
                                else if (st_code == 2'd3) a_cstar_rgb = (anim_frame[4:3] == 2'd0) ? 12'hfff : 12'hfba;
                                else                      a_cstar_rgb = 12'hf43;
                            end else if (si == 1) begin
                                if (st_code == 2'd1)      a_cstar_rgb = 12'h146;
                                else if (st_code == 2'd3) a_cstar_rgb = (anim_frame[4:3] == 2'd1) ? 12'hfff : 12'hbff;
                                else                      a_cstar_rgb = 12'h3ef;
                            end else begin
                                if (st_code == 2'd1)      a_cstar_rgb = 12'h741;
                                else if (st_code == 2'd3) a_cstar_rgb = (anim_frame[4:3] == 2'd2) ? 12'hfff : 12'hffa;
                                else                      a_cstar_rgb = 12'hfe3;
                            end
                        end
                    end
                end
            end
        end
    end

    reg a_boss_hit; reg [11:0] a_boss_rgb;
    reg [9:0] b_dx, b_dy;
    reg [4:0] b_col, b_row, b_row_adj, b_hx5;
    reg [3:0] b_hx;
    reg [2:0] b_code;
    wire boss_roar = (|fball_active) || anim_frame[5];
    wire boss_bob  = anim_frame[4];
    always @* begin
        a_boss_hit = 1'b0; a_boss_rgb = 12'h000;
        b_dx = 10'd0; b_dy = 10'd0; b_col = 5'd0; b_row = 5'd0; b_row_adj = 5'd0; b_hx5 = 5'd0; b_hx = 4'd0; b_code = 3'd0;
        if (!is_title && boss_active && in_rect(snx, sny, boss_x, boss_y, boss_x + 10'd48, boss_y + 10'd48)) begin
            b_dx = snx - boss_x;
            b_dy = sny - boss_y;
            b_col = b_dx[5:1];
            b_row = b_dy[5:1];
            b_hx5 = (b_col < 5'd12) ? b_col : (5'd23 - b_col);
            b_hx = b_hx5[3:0];
            if ((b_hx < 4'd4) && (b_row >= 5'd13) && (b_row <= 5'd19))
                b_row_adj = boss_bob ? (b_row + 5'd1) : b_row;
            else
                b_row_adj = b_row;
            b_code = boss_half_pixel(b_hx, b_row_adj, boss_roar);
            if (b_code != 3'd0) begin
                a_boss_hit = 1'b1;
                if (boss_hp == 2'd0)
                    a_boss_rgb = anim_frame[2] ? 12'hfff : (anim_frame[1] ? 12'hfe4 : 12'hf52);
                else
                    a_boss_rgb = boss_palette(b_code, boss_hit_flash, anim_frame[3]);
            end
        end
    end

    reg a_fball_hit; reg [11:0] a_fball_rgb;
    reg [9:0] fb_x, fb_y, fb_dx, fb_dy, fb_md;
    integer fi;
    always @* begin
        a_fball_hit = 1'b0; a_fball_rgb = 12'h000;
        fb_x = 10'd0; fb_y = 10'd0; fb_dx = 10'd0; fb_dy = 10'd0; fb_md = 10'd0;
        if (!is_title) begin
            for (fi = 0; fi < 3; fi = fi + 1) begin
                if (fball_active[fi]) begin
                    fb_x = fball_x[fi * 10 +: 10];
                    fb_y = fball_y[fi * 10 +: 10];
                    fb_dx = absdiff(snx, fb_x + 10'd6);
                    fb_dy = absdiff(sny, fb_y + 10'd6);
                    fb_md = fb_dx + fb_dy;
                    if (fball_reflected && (fi == 0)) begin
                        // v5.1 已被 P3 盾反的金白炽焰弹（高速飞回轰击 Boss）
                        if ((fb_dx <= 10'd11) && (fb_dy <= 10'd11)) begin
                            if (fb_md <= 10'd4)      begin a_fball_hit = 1'b1; a_fball_rgb = 12'hfff; end
                            else if (fb_md <= 10'd7) begin a_fball_hit = 1'b1; a_fball_rgb = anim_frame[1] ? 12'hff9 : 12'hfe3; end
                            else if ((fb_md == 10'd9) || ((fb_dx == 10'd0 || fb_dy == 10'd0) && (fb_md <= 10'd11))) begin
                                a_fball_hit = 1'b1;
                                a_fball_rgb = anim_frame[0] ? 12'hfff : 12'hfa2;
                            end
                        end
                    end else if (fball_parryable[fi]) begin
                        // v5.1 L5 紫金可弹反核心弹（外圈脉冲金环，P3 护盾可直接反弹）
                        if ((fb_dx <= 10'd10) && (fb_dy <= 10'd10)) begin
                            if (fb_md <= 10'd2)      begin a_fball_hit = 1'b1; a_fball_rgb = 12'hfff; end
                            else if (fb_md <= 10'd5) begin a_fball_hit = 1'b1; a_fball_rgb = anim_frame[2] ? 12'hf7f : 12'hc4f; end
                            else if (fb_md <= 10'd7) begin a_fball_hit = 1'b1; a_fball_rgb = 12'h72b; end
                            else if ((fb_md == 10'd9) || ((fb_md == 10'd10) && (snx[0] ^ sny[0] ^ anim_frame[1]))) begin
                                a_fball_hit = 1'b1;
                                a_fball_rgb = anim_frame[1] ? 12'hff9 : 12'hfe3;
                            end
                        end
                    end else if (in_rect(snx, sny, fb_x, fb_y, fb_x + 10'd12, fb_y + 10'd12)) begin
                        if (fb_md <= 10'd7) begin
                            a_fball_hit = 1'b1;
                            if (fb_md <= 10'd2)      a_fball_rgb = 12'hfff;
                            else if (fb_md <= 10'd4) a_fball_rgb = 12'hfe4;
                            else if (fb_md <= 10'd6) a_fball_rgb = anim_frame[2] ? 12'hf82 : 12'hf51;
                            else                     a_fball_rgb = 12'hb21;
                        end
                    end
                end
            end
        end
    end

    // v5.1 Boss 红青双色八角能量护罩（boss_shielded=1 时环绕 Boss，提示 P1 红 + P2 青踩板破盾）
    wire [9:0] bsh_dx = absdiff(snx, boss_x + 10'd24);
    wire [9:0] bsh_dy = absdiff(sny, boss_y + 10'd24);
    wire [9:0] bsh_oct = (bsh_dx > bsh_dy) ? (bsh_dx + {1'b0, bsh_dy[9:1]}) : (bsh_dy + {1'b0, bsh_dx[9:1]});
    wire bsh_rim = (bsh_oct == 10'd30) || (bsh_oct == 10'd31);
    wire bsh_in  = (bsh_oct == 10'd28) && (snx[0] ^ sny[0] ^ anim_frame[3]);
    wire a_bshd_hit = !is_title && boss_active && (boss_hp != 2'd0) && boss_shielded &&
                      (bsh_dx <= 10'd30) && (bsh_dy <= 10'd30) && (bsh_rim || bsh_in);
    wire [11:0] a_bshd_rgb = bsh_rim
                           ? ((snx[2] ^ sny[2] ^ anim_frame[2]) ? 12'hfff :
                              ((snx < boss_x + 10'd24) ? 12'hf54 : 12'h3ef))
                           : ((snx < boss_x + 10'd24) ? 12'ha23 : 12'h27a);

    // v5.1 Boss 破盾弱点瞄准准星（boss_shielded=0 时点亮，提示 P3 盾反回击！）
    wire [9:0] bt_cx = boss_x + 10'd24;
    wire [9:0] bt_cy = (boss_y >= 10'd14) ? (boss_y - 10'd10) : 10'd4;
    wire [9:0] bt_dx = absdiff(snx, bt_cx);
    wire [9:0] bt_dy = absdiff(sny, bt_cy);
    wire [9:0] bt_md = bt_dx + bt_dy;
    wire a_btgt_hit = !is_title && boss_active && (boss_hp != 2'd0) && !boss_shielded &&
                      (bt_dx <= 10'd10) && (bt_dy <= 10'd10) &&
                      ((bt_md == (anim_frame[3] ? 10'd8 : 10'd6)) ||
                       ((bt_dx == 10'd0) && (bt_dy >= 10'd3) && (bt_dy <= 10'd9)) ||
                       ((bt_dy == 10'd0) && (bt_dx >= 10'd3) && (bt_dx <= 10'd9)));
    wire [11:0] a_btgt_rgb = fball_reflected ? 12'hfff : (anim_frame[2] ? 12'hfff : 12'hfe3);

    reg a_burst_hit; reg [11:0] a_burst_rgb;
    wire [3:0] b_t = (death_burst_timer != 4'd0) ? (4'd15 - death_burst_timer + 4'd1) : 4'd0;
    wire [9:0] b_drop = burst_drop(b_t);
    wire [9:0] b_sz = (b_t < 4'd7) ? 10'd4 : ((b_t < 4'd12) ? 10'd3 : 10'd2);
    reg [9:0] bx_i, by_i, bd_x, bd_y;
    reg [11:0] b_c1, b_c2;
    integer bi;
    always @* begin
        a_burst_hit = 1'b0; a_burst_rgb = 12'h000;
        bx_i = 10'd0; by_i = 10'd0; bd_x = 10'd0; bd_y = 10'd0;
        case (death_pid)
            2'd0: begin b_c1 = 12'hf54; b_c2 = 12'hff6; end
            2'd1: begin b_c1 = 12'h3df; b_c2 = 12'hfff; end
            default: begin b_c1 = 12'hfc3; b_c2 = 12'hff9; end
        endcase
        if (!is_title && (death_burst_timer != 4'd0)) begin
            bd_x = {5'd0, b_t, 1'b0};
            bd_y = {6'd0, b_t};
            for (bi = 0; bi < 8; bi = bi + 1) begin
                case (bi)
                    0: begin bx_i = death_x + bd_x;        by_i = death_y + b_drop - bd_x; end
                    1: begin bx_i = death_x - bd_x;        by_i = death_y + b_drop - bd_x; end
                    2: begin bx_i = death_x + bd_x + bd_y; by_i = death_y + b_drop - bd_y; end
                    3: begin bx_i = death_x - bd_x - bd_y; by_i = death_y + b_drop - bd_y; end
                    4: begin bx_i = death_x + bd_x;        by_i = death_y + b_drop + bd_y; end
                    5: begin bx_i = death_x - bd_x;        by_i = death_y + b_drop + bd_y; end
                    6: begin bx_i = death_x + bd_y;        by_i = death_y + b_drop - bd_x - bd_y; end
                    default: begin bx_i = death_x - bd_y;  by_i = death_y + b_drop + bd_x; end
                endcase
                if (in_rect(snx, sny, bx_i, by_i, bx_i + b_sz, by_i + b_sz)) begin
                    a_burst_hit = 1'b1;
                    a_burst_rgb = bi[0] ? b_c2 : b_c1;
                end
            end
        end
    end

    // 轨道巡逻电锯 (最多 2 枚，20x20 旋转红刃锯盘)
    reg a_saw_hit; reg [11:0] a_saw_rgb;
    reg [9:0] asw_x, asw_y, asw_dx, asw_dy, asw_oct;
    reg asw_tooth;
    integer isw;
    always @* begin
        a_saw_hit = 1'b0; a_saw_rgb = 12'h000;
        asw_x = 10'd0; asw_y = 10'd0; asw_dx = 10'd0; asw_dy = 10'd0; asw_oct = 10'd0; asw_tooth = 1'b0;
        if (!is_title) begin
            for (isw = 0; isw < 2; isw = isw + 1) begin
                if (saw_present[isw]) begin
                    asw_x = saw_x[isw * 10 +: 10];
                    asw_y = saw_y[isw * 10 +: 10];
                    if (in_rect(snx, sny, asw_x, asw_y, asw_x + 10'd20, asw_y + 10'd20)) begin
                        asw_dx = absdiff(snx, asw_x + 10'd10);
                        asw_dy = absdiff(sny, asw_y + 10'd10);
                        asw_oct = (asw_dx > asw_dy) ? (asw_dx + {1'b0, asw_dy[9:1]}) : (asw_dy + {1'b0, asw_dx[9:1]});
                        asw_tooth = anim_frame[1]
                                  ? ((absdiff(asw_dx, asw_dy) <= 10'd2) || ((asw_dx + asw_dy) == 10'd10))
                                  : ((asw_dx <= 10'd2) || (asw_dy <= 10'd2));
                        if (asw_oct <= 10'd3) begin
                            a_saw_hit = 1'b1;
                            a_saw_rgb = (asw_oct <= 10'd1) ? 12'hff8 : (anim_frame[2] ? 12'hf32 : 12'hf72);
                        end else if (asw_oct <= 10'd6) begin
                            a_saw_hit = 1'b1;
                            if ((asw_oct == 10'd5) && (asw_dx == 10'd3 || asw_dy == 10'd3))
                                a_saw_rgb = 12'h223;
                            else
                                a_saw_rgb = (asw_oct == 10'd6) ? 12'hbcd : 12'h678;
                        end else if ((asw_oct <= 10'd10) && asw_tooth) begin
                            a_saw_hit = 1'b1;
                            a_saw_rgb = (asw_oct >= 10'd9) ? 12'hf33 : ((asw_oct == 10'd8) ? 12'heef : 12'h9ab);
                        end else if (asw_oct == 10'd7) begin
                            a_saw_hit = 1'b1;
                            a_saw_rgb = 12'h112;
                        end
                    end
                end
            end
        end
    end

    // 科幻量子吸入外溢牵引场：双层向内坍缩引力波环 + 八向吸力射线 + 3 道 7 节点全息牵引光束 + 奇点星芒爆闪
    reg a_warp_hit; reg [11:0] a_warp_rgb;
    reg [9:0] wp_ecx, wp_ecy, wp_dx, wp_dy, wp_oct, wp_r1, wp_r2, wp_flen;
    reg [9:0] wb_px, wb_py, wb_x1, wb_y1, wb_x2, wb_y2, wb_x3, wb_y3, wb_x4, wb_y4, wb_x5, wb_y5, wb_x6, wb_y6, wb_x7, wb_y7;
    reg [11:0] wb_col;
    integer iwb;
    always @* begin
        a_warp_hit = 1'b0; a_warp_rgb = 12'h000;
        wp_ecx = exit_x + 10'd32;
        wp_ecy = (exit_y >= 10'd20) ? (exit_y - 10'd20) : 10'd20;
        wp_dx = absdiff(snx, wp_ecx);
        wp_dy = absdiff(sny, wp_ecy);
        wp_oct = (wp_dx > wp_dy) ? (wp_dx + {1'b0, wp_dy[9:1]}) : (wp_dy + {1'b0, wp_dx[9:1]});
        wp_r1 = 10'd46 - {5'd0, anim_frame[3:0], 1'b0};
        wp_r2 = 10'd36 - {5'd0, (anim_frame[3:0] ^ 4'd8), 1'b0};
        wp_flen = 10'd0;
        wb_px = 10'd0; wb_py = 10'd0;
        wb_x1 = 10'd0; wb_y1 = 10'd0; wb_x2 = 10'd0; wb_y2 = 10'd0;
        wb_x3 = 10'd0; wb_y3 = 10'd0; wb_x4 = 10'd0; wb_y4 = 10'd0;
        wb_x5 = 10'd0; wb_y5 = 10'd0; wb_x6 = 10'd0; wb_y6 = 10'd0;
        wb_x7 = 10'd0; wb_y7 = 10'd0; wb_col = 12'h4ff;

        if (!is_title && exit_present && exit_warping) begin
            // 1) 阶段 38..46：量子奇点星芒跃迁爆闪
            if ((warp_progress >= 6'd38) && (warp_progress <= 6'd46)) begin
                wp_flen = (warp_progress <= 6'd41) ? {1'b0, (warp_progress - 6'd37), 3'b000}
                                                   : {2'b00, (6'd47 - warp_progress), 2'b00};
                if ((wp_dx <= wp_flen) && (wp_dy <= 10'd2)) begin
                    a_warp_hit = 1'b1;
                    a_warp_rgb = (wp_dy == 10'd0) ? 12'hfff : 12'h5ff;
                end else if ((wp_dy <= wp_flen) && (wp_dx <= 10'd2)) begin
                    a_warp_hit = 1'b1;
                    a_warp_rgb = (wp_dx == 10'd0) ? 12'hfff : 12'h5ff;
                end else if ((absdiff(wp_dx, wp_dy) <= 10'd1) && (wp_dx <= {1'b0, wp_flen[9:1]})) begin
                    a_warp_hit = 1'b1;
                    a_warp_rgb = 12'hbff;
                end else if (wp_oct <= {1'b0, wp_flen[9:1]}) begin
                    a_warp_hit = 1'b1;
                    a_warp_rgb = (wp_oct <= {2'd0, wp_flen[9:2]}) ? 12'hfff : 12'h7ff;
                end
            end else if (warp_progress <= 6'd37) begin
                // 2) 阶段 1..37：门周向内坍缩双层引力波环 + 八向放射吸力流线
                if ((wp_dx <= 10'd48) && (wp_dy <= 10'd48)) begin
                    if ((wp_oct == wp_r1) || ((wp_oct == wp_r1 + 10'd1) && (snx[0] ^ sny[0]))) begin
                        a_warp_hit = 1'b1;
                        a_warp_rgb = 12'h5ff;
                    end else if ((wp_oct == wp_r2) && (wp_r2 >= 10'd8)) begin
                        a_warp_hit = 1'b1;
                        a_warp_rgb = 12'hbff;
                    end else if ((wp_oct >= 10'd12) && (wp_oct <= 10'd44) &&
                                 ((wp_dx <= 10'd1) || (wp_dy <= 10'd1) || (absdiff(wp_dx, wp_dy) <= 10'd1)) &&
                                 (((wp_oct[3:0] + anim_frame[3:0]) & 4'd7) < 4'd3)) begin
                        a_warp_hit = 1'b1;
                        a_warp_rgb = (((wp_oct[3:0] + anim_frame[3:0]) & 4'd7) == 4'd0) ? 12'hfff : 12'h4ef;
                    end
                end
                // 3) 3 道全息牵引光束（7 节点移位中点流，由角色中心流向门心奇点）
                for (iwb = 0; iwb < 3; iwb = iwb + 1) begin
                    if (!player_dead[iwb]) begin
                        wb_px = player_x[iwb * 10 +: 10] + 10'd10;
                        wb_py = player_y[iwb * 10 +: 10] + 10'd12;
                        wb_x4 = avg10(wb_px, wp_ecx);
                        wb_y4 = avg10(wb_py, wp_ecy);
                        wb_x2 = avg10(wb_px, wb_x4);
                        wb_y2 = avg10(wb_py, wb_y4);
                        wb_x6 = avg10(wb_x4, wp_ecx);
                        wb_y6 = avg10(wb_y4, wp_ecy);
                        wb_x1 = avg10(wb_px, wb_x2);
                        wb_y1 = avg10(wb_py, wb_y2);
                        wb_x3 = avg10(wb_x2, wb_x4);
                        wb_y3 = avg10(wb_y2, wb_y4);
                        wb_x5 = avg10(wb_x4, wb_x6);
                        wb_y5 = avg10(wb_y4, wb_y6);
                        wb_x7 = avg10(wb_x6, wp_ecx);
                        wb_y7 = avg10(wb_y6, wp_ecy);
                        wb_col = (iwb == 0) ? 12'hf8a : ((iwb == 1) ? 12'h4ff : 12'hfe7);
                        if (((absdiff(snx, wb_x1) <= 10'd1) && (absdiff(sny, wb_y1) <= 10'd1)) ||
                            ((absdiff(snx, wb_x2) <= 10'd1) && (absdiff(sny, wb_y2) <= 10'd1)) ||
                            ((absdiff(snx, wb_x3) <= 10'd1) && (absdiff(sny, wb_y3) <= 10'd1)) ||
                            ((absdiff(snx, wb_x4) <= 10'd1) && (absdiff(sny, wb_y4) <= 10'd1)) ||
                            ((absdiff(snx, wb_x5) <= 10'd1) && (absdiff(sny, wb_y5) <= 10'd1)) ||
                            ((absdiff(snx, wb_x6) <= 10'd1) && (absdiff(sny, wb_y6) <= 10'd1)) ||
                            ((absdiff(snx, wb_x7) <= 10'd1) && (absdiff(sny, wb_y7) <= 10'd1))) begin
                            a_warp_hit = 1'b1;
                            a_warp_rgb = (snx[1] ^ sny[1] ^ anim_frame[1]) ? 12'hfff : wb_col;
                        end
                    end
                end
            end
        end
    end

    reg a_fg_hit;
    reg [11:0] a_fg_rgb;
    always @* begin
        a_fg_hit = 1'b1;
        if (a_warp_hit && (warp_progress >= 6'd38)) a_fg_rgb = a_warp_rgb;
        else if (a_fball_hit)   a_fg_rgb = a_fball_rgb;
        else if (a_saw_hit)     a_fg_rgb = a_saw_rgb;
        else if (a_burst_hit)   a_fg_rgb = a_burst_rgb;
        else if (a_pl_hit[0])   a_fg_rgb = a_pl_rgb[11:0];
        else if (a_pl_hit[1])   a_fg_rgb = a_pl_rgb[23:12];
        else if (a_pl_hit[2])   a_fg_rgb = a_pl_rgb[35:24];
        else if (a_bshd_hit)    a_fg_rgb = a_bshd_rgb;
        else if (a_btgt_hit)    a_fg_rgb = a_btgt_rgb;
        else if (a_warp_hit)    a_fg_rgb = a_warp_rgb;
        else if (|a_dock_hit)   a_fg_rgb = (snx[0] ^ anim_frame[2]) ? 12'heff : 12'h4ff;
        else if (|a_crown_hit)  a_fg_rgb = (|(a_crown_hit & a_crown_gem)) ? 12'hf45 : 12'hfe4;
        else if (a_djump_hit)   a_fg_rgb = a_djump_rgb;
        else if (a_p2_wing_hit) a_fg_rgb = a_p2_wing_rgb;
        else if (a_p2_jam_hit)  a_fg_rgb = a_p2_jam_rgb;
        else if (a_p3_shd_hit)  a_fg_rgb = a_p3_shd_rgb;
        else if (a_cstar_hit)   a_fg_rgb = a_cstar_rgb;
        else if (a_boss_hit)    a_fg_rgb = a_boss_rgb;
        else begin
            a_fg_hit = 1'b0;
            a_fg_rgb = 12'h000;
        end
    end

    // ------------------------------------------------------------------
    // A.3 共享单字模解码器 + 标题阴影解码器
    // ------------------------------------------------------------------
    wire [5:0] timer_digit_ch = (remaining > 9'd300) ? CH_6 :
                                (remaining > 9'd240) ? CH_5 :
                                (remaining > 9'd180) ? CH_4 :
                                (remaining > 9'd120) ? CH_3 :
                                (remaining > 9'd60)  ? CH_2 :
                                (remaining > 9'd0)   ? CH_1 : CH_0;
    wire [5:0] lvl_digit_ch = CH_0 + {3'd0, eff_level};
    wire hud_warp_mode  = exit_warping && is_play;
    wire hud_boss_mode  = boss_active && (boss_hp != 2'd0) && is_play;
    wire hud_timer_mode = bridge_present && !locked && (remaining != 9'd0);

    wire [47:0] status_str = is_paused     ? {CH_P, CH_A, CH_U, CH_S, CH_E, CH_D, CH_SPC, CH_SPC} :
                             hud_warp_mode ? {CH_W, CH_A, CH_R, CH_P, CH_EXC, CH_SPC, CH_SPC, CH_SPC} :
                             hud_boss_mode ? (boss_shielded
                                              ? {CH_S, CH_H, CH_I, CH_E, CH_L, CH_D, CH_SPC, CH_SPC}
                                              : {CH_P, CH_A, CH_R, CH_R, CH_Y, CH_EXC, CH_SPC, CH_SPC}) :
                             locked        ? {CH_L, CH_O, CH_C, CH_K, CH_E, CH_D, CH_SPC, CH_SPC} :
                             passage_open  ? {CH_O, CH_P, CH_E, CH_N, CH_SPC, CH_SPC, CH_SPC, CH_SPC} :
                                             {CH_S, CH_E, CH_A, CH_L, CH_E, CH_D, CH_SPC, CH_SPC};

    reg [47:0] stg_name_a, stg_name_b, stg_hint_a, stg_hint_b;
    always @* begin
        case (eff_level)
            3'd1: begin
                stg_name_a = {CH_M, CH_O, CH_O, CH_N, CH_SPC, CH_R, CH_U, CH_I};
                stg_name_b = {CH_N, CH_S, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                stg_hint_a = {CH_T, CH_E, CH_A, CH_M, CH_SPC, CH_B, CH_R, CH_I};
                stg_hint_b = {CH_D, CH_G, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
            end
            3'd2: begin
                stg_name_a = {CH_S, CH_A, CH_N, CH_D, CH_SPC, CH_T, CH_E, CH_M};
                stg_name_b = {CH_P, CH_L, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                stg_hint_a = {CH_P, CH_U, CH_S, CH_H, CH_SPC, CH_PLS, CH_SPC, CH_L};
                stg_hint_b = {CH_I, CH_F, CH_T, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
            end
            3'd3: begin
                stg_name_a = {CH_S, CH_H, CH_A, CH_D, CH_O, CH_W, CH_SPC, CH_M};
                stg_name_b = {CH_A, CH_Z, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                stg_hint_a = {CH_D, CH_A, CH_R, CH_K, CH_SPC, CH_PLS, CH_SPC, CH_G};
                stg_hint_b = {CH_A, CH_T, CH_E, CH_S, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
            end
            3'd4: begin
                stg_name_a = {CH_SPC, CH_J, CH_A, CH_D, CH_E, CH_SPC, CH_S, CH_K};
                stg_name_b = {CH_Y, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                stg_hint_a = {CH_F, CH_L, CH_I, CH_P, CH_SPC, CH_PLS, CH_SPC, CH_W};
                stg_hint_b = {CH_I, CH_N, CH_D, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
            end
            default: begin
                stg_name_a = {CH_M, CH_A, CH_G, CH_M, CH_A, CH_SPC, CH_C, CH_O};
                stg_name_b = {CH_R, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                stg_hint_a = {CH_B, CH_R, CH_E, CH_A, CH_K, CH_SPC, CH_PLS, CH_SPC};
                stg_hint_b = {CH_P, CH_A, CH_R, CH_R, CH_Y, CH_SPC, CH_SPC, CH_SPC};
            end
        endcase
    end

    wire [5:0] min_t_ch = digit_to_ch(dec_tens({2'd0, elapsed_min}));
    wire [5:0] min_o_ch = digit_to_ch(dec_ones({2'd0, elapsed_min}));
    wire [5:0] sec_t_ch = digit_to_ch(dec_tens({2'd0, elapsed_sec}));
    wire [5:0] sec_o_ch = digit_to_ch(dec_ones({2'd0, elapsed_sec}));
    wire [5:0] st_t_ch  = (total_stars >= 4'd10) ? CH_1 : CH_0;
    wire [5:0] st_o_ch  = (total_stars >= 4'd10) ? digit_to_ch(total_stars - 4'd10) : digit_to_ch(total_stars);
    wire [5:0] dt_t_ch  = digit_to_ch(dec_tens(total_deaths));
    wire [5:0] dt_o_ch  = digit_to_ch(dec_ones(total_deaths));

    reg t_sel_valid, sh_sel_valid, a_txt_hit, a_txt_shad;
    reg [4:0] t_sel_id, a_txt_id;
    reg [9:0] t_sel_ox, t_sel_oy, sh_ox, sh_oy;
    reg [1:0] t_sel_scale;
    reg [47:0] t_sel_str, sh_str;

    always @* begin
        t_sel_valid = 1'b0; t_sel_id = 5'd0; t_sel_ox = 10'd0; t_sel_oy = 10'd0; t_sel_scale = 2'd0; t_sel_str = 48'd0;
        sh_sel_valid = 1'b0; sh_ox = 10'd0; sh_oy = 10'd0; sh_str = 48'd0;

        if (is_title) begin
            if ((ny >= 10'd76) && (ny < 10'd96)) begin
                t_sel_oy = 10'd76; t_sel_scale = 2'd2;
                if ((nx >= 10'd200) && (nx < 10'd392)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd1; t_sel_ox = 10'd200;
                    t_sel_str = {CH_T, CH_R, CH_I, CH_O, CH_SPC, CH_Q, CH_U, CH_E};
                end else if ((nx >= 10'd392) && (nx < 10'd440)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd1; t_sel_ox = 10'd392;
                    t_sel_str = {CH_S, CH_T, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd114) && (ny < 10'd124)) begin
                t_sel_oy = 10'd114; t_sel_scale = 2'd1;
                if ((nx >= 10'd224) && (nx < 10'd320)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd2; t_sel_ox = 10'd224;
                    t_sel_str = {CH_V, CH_5, CH_DOT, CH_1, CH_SPC, CH_DSH, CH_SPC, CH_T};
                end else if ((nx >= 10'd320) && (nx < 10'd416)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd2; t_sel_ox = 10'd320;
                    t_sel_str = {CH_R, CH_I, CH_O, CH_SPC, CH_C, CH_O, CH_O, CH_P};
                end
            end else if ((ny >= 10'd235) && (ny < 10'd245)) begin
                t_sel_oy = 10'd235; t_sel_scale = 2'd1;
                if ((nx >= 10'd152) && (nx < 10'd176)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd3; t_sel_ox = 10'd152;
                    t_sel_str = {CH_P, CH_1, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd308) && (nx < 10'd332)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd4; t_sel_ox = 10'd308;
                    t_sel_str = {CH_P, CH_2, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd464) && (nx < 10'd488)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd5; t_sel_ox = 10'd464;
                    t_sel_str = {CH_P, CH_3, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd255) && (ny < 10'd265)) begin
                t_sel_oy = 10'd255; t_sel_scale = 2'd1;
                if ((nx >= 10'd122) && (nx < 10'd206)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd6; t_sel_ox = 10'd122;
                    t_sel_str = {CH_2, CH_X, CH_SPC, CH_J, CH_U, CH_M, CH_P, CH_SPC};
                end else if ((nx >= 10'd266) && (nx < 10'd362)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd7; t_sel_ox = 10'd266;
                    t_sel_str = {CH_G, CH_L, CH_I, CH_D, CH_E, CH_PLS, CH_E, CH_M};
                end else if ((nx >= 10'd362) && (nx < 10'd374)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd7; t_sel_ox = 10'd362;
                    t_sel_str = {CH_P, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd422) && (nx < 10'd518)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd8; t_sel_ox = 10'd422;
                    t_sel_str = {CH_S, CH_H, CH_D, CH_PLS, CH_B, CH_R, CH_E, CH_A};
                end else if ((nx >= 10'd518) && (nx < 10'd530)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd8; t_sel_ox = 10'd518;
                    t_sel_str = {CH_K, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd272) && (ny < 10'd277)) begin
                t_sel_oy = 10'd272; t_sel_scale = 2'd0;
                if ((nx >= 10'd137) && (nx < 10'd185)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd137;
                    t_sel_str = {CH_F, CH_A, CH_S, CH_T, CH_PLS, CH_H, CH_I, CH_G};
                end else if ((nx >= 10'd185) && (nx < 10'd191)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd185;
                    t_sel_str = {CH_H, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd290) && (nx < 10'd338)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd290;
                    t_sel_str = {CH_A, CH_N, CH_T, CH_I, CH_DSH, CH_L, CH_A, CH_S};
                end else if ((nx >= 10'd338) && (nx < 10'd350)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd338;
                    t_sel_str = {CH_E, CH_R, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd446) && (nx < 10'd494)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd446;
                    t_sel_str = {CH_P, CH_A, CH_R, CH_R, CH_Y, CH_PLS, CH_W, CH_A};
                end else if ((nx >= 10'd494) && (nx < 10'd506)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd494;
                    t_sel_str = {CH_L, CH_L, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd290) && (ny < 10'd300)) begin
                t_sel_oy = 10'd290; t_sel_scale = 2'd1;
                if ((nx >= 10'd134) && (nx < 10'd194)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd9; t_sel_ox = 10'd134;
                    t_sel_str = {CH_A, CH_SPC, CH_D, CH_SPC, CH_W, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd290) && (nx < 10'd350)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd9; t_sel_ox = 10'd290;
                    t_sel_str = {CH_J, CH_SPC, CH_L, CH_SPC, CH_I, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd446) && (nx < 10'd506)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd9; t_sel_ox = 10'd446;
                    t_sel_str = {CH_F, CH_SPC, CH_H, CH_SPC, CH_T, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd376) && (ny < 10'd386)) begin
                t_sel_oy = 10'd376; t_sel_scale = 2'd1;
                if ((nx >= 10'd206) && (nx < 10'd302)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd10; t_sel_ox = 10'd206;
                    t_sel_str = {CH_P, CH_R, CH_E, CH_S, CH_S, CH_SPC, CH_J, CH_U};
                end else if ((nx >= 10'd302) && (nx < 10'd398)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd10; t_sel_ox = 10'd302;
                    t_sel_str = {CH_M, CH_P, CH_SPC, CH_T, CH_O, CH_SPC, CH_S, CH_T};
                end else if ((nx >= 10'd398) && (nx < 10'd434)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd10; t_sel_ox = 10'd398;
                    t_sel_str = {CH_A, CH_R, CH_T, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd412) && (ny < 10'd417)) begin
                t_sel_oy = 10'd412; t_sel_scale = 2'd0;
                if ((nx >= 10'd260) && (nx < 10'd308)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd11; t_sel_ox = 10'd260;
                    t_sel_str = {CH_S, CH_W, CH_2, CH_DSH, CH_0, CH_SPC, CH_T, CH_O};
                end else if ((nx >= 10'd308) && (nx < 10'd356)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd11; t_sel_ox = 10'd308;
                    t_sel_str = {CH_SPC, CH_P, CH_I, CH_C, CH_K, CH_SPC, CH_S, CH_T};
                end else if ((nx >= 10'd356) && (nx < 10'd380)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd11; t_sel_ox = 10'd356;
                    t_sel_str = {CH_A, CH_G, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end else if ((ny >= 10'd424) && (ny < 10'd429)) begin
                t_sel_oy = 10'd424; t_sel_scale = 2'd0;
                if ((nx >= 10'd257) && (nx < 10'd305)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd31; t_sel_ox = 10'd257;
                    t_sel_str = {CH_R, CH_COL, CH_R, CH_E, CH_T, CH_R, CH_Y, CH_SPC};
                end else if ((nx >= 10'd305) && (nx < 10'd353)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd31; t_sel_ox = 10'd305;
                    t_sel_str = {CH_P, CH_COL, CH_P, CH_A, CH_U, CH_S, CH_E, CH_SPC};
                end else if ((nx >= 10'd353) && (nx < 10'd383)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd31; t_sel_ox = 10'd353;
                    t_sel_str = {CH_M, CH_COL, CH_B, CH_G, CH_M, CH_SPC, CH_SPC, CH_SPC};
                end
            end
            if ((ny >= 10'd79) && (ny < 10'd99)) begin
                sh_oy = 10'd79;
                if ((nx >= 10'd203) && (nx < 10'd395)) begin
                    sh_sel_valid = 1'b1; sh_ox = 10'd203;
                    sh_str = {CH_T, CH_R, CH_I, CH_O, CH_SPC, CH_Q, CH_U, CH_E};
                end else if ((nx >= 10'd395) && (nx < 10'd443)) begin
                    sh_sel_valid = 1'b1; sh_ox = 10'd395;
                    sh_str = {CH_S, CH_T, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end
            end
        end else begin
            if ((ny >= 10'd14) && (ny < 10'd24)) begin
                t_sel_oy = 10'd14; t_sel_scale = 2'd1;
                if ((nx >= 10'd16) && (nx < 10'd52)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd12; t_sel_ox = 10'd16;
                    t_sel_str = {CH_L, CH_V, lvl_digit_ch, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd180) && (nx < 10'd204)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd13; t_sel_ox = 10'd180;
                    t_sel_str = {CH_P, CH_1, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd245) && (nx < 10'd269)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd14; t_sel_ox = 10'd245;
                    t_sel_str = {CH_P, CH_2, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd310) && (nx < 10'd334)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd15; t_sel_ox = 10'd310;
                    t_sel_str = {CH_P, CH_3, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if ((nx >= 10'd392) && (nx < 10'd478)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd16; t_sel_ox = 10'd392;
                    t_sel_str = status_str;
                end else if (hud_timer_mode && (nx >= 10'd502) && (nx < 10'd526)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd17; t_sel_ox = 10'd502;
                    t_sel_str = {timer_digit_ch, CH_S, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                end else if (!hud_timer_mode) begin
                    if ((nx >= 10'd563) && (nx < 10'd574)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd18; t_sel_ox = 10'd563;
                        t_sel_str = {plate_present[0] ? CH_A : CH_DSH, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd586) && (nx < 10'd597)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd19; t_sel_ox = 10'd586;
                        t_sel_str = {plate_present[1] ? CH_B : CH_DSH, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd609) && (nx < 10'd620)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd20; t_sel_ox = 10'd609;
                        t_sel_str = {plate_present[2] ? CH_C : CH_DSH, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end
            end else if ((ny >= 10'd45) && (ny < 10'd50)) begin
                t_sel_oy = 10'd45; t_sel_scale = 2'd0;
                if (hud_boss_mode) begin
                    if ((nx >= 10'd188) && (nx < 10'd236)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd21; t_sel_ox = 10'd188;
                        t_sel_str = {CH_B, CH_O, CH_S, CH_S, CH_SPC, CH_H, CH_P, CH_COL};
                    end
                end else begin
                    if ((nx >= 10'd20) && (nx < 10'd56)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd22; t_sel_ox = 10'd20;
                        t_sel_str = {CH_P, CH_1, CH_COL, CH_A, CH_D, CH_W, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd78) && (nx < 10'd114)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd23; t_sel_ox = 10'd78;
                        t_sel_str = {CH_P, CH_2, CH_COL, CH_J, CH_L, CH_I, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd136) && (nx < 10'd172)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd24; t_sel_ox = 10'd136;
                        t_sel_str = {CH_P, CH_3, CH_COL, CH_F, CH_H, CH_T, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd196) && (nx < 10'd238)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd30; t_sel_ox = 10'd196;
                        t_sel_str = {CH_R, CH_COL, CH_R, CH_E, CH_T, CH_R, CH_Y, CH_SPC};
                    end else if ((nx >= 10'd248) && (nx < 10'd278)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd31; t_sel_ox = 10'd248;
                        t_sel_str = {CH_M, CH_COL, CH_B, CH_G, CH_M, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd288) && (nx < 10'd330)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd2; t_sel_ox = 10'd288;
                        t_sel_str = {CH_P, CH_COL, CH_P, CH_A, CH_U, CH_S, CH_E, CH_SPC};
                    end else if ((nx >= 10'd560) && (nx < 10'd608)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd25; t_sel_ox = 10'd560;
                        t_sel_str = stg_name_a;
                    end else if ((nx >= 10'd608) && (nx < 10'd626)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd25; t_sel_ox = 10'd608;
                        t_sel_str = stg_name_b;
                    end
                end
            end else if (is_intro) begin
                if ((ny >= 10'd182) && (ny < 10'd202)) begin
                    if ((nx >= 10'd236) && (nx < 10'd404)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd26; t_sel_ox = 10'd236; t_sel_oy = 10'd182; t_sel_scale = 2'd2;
                        t_sel_str = {CH_S, CH_T, CH_A, CH_G, CH_E, CH_SPC, lvl_digit_ch, CH_SPC};
                    end
                end else if ((ny >= 10'd224) && (ny < 10'd234)) begin
                    t_sel_oy = 10'd224; t_sel_scale = 2'd1;
                    if ((nx >= 10'd254) && (nx < 10'd350)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd254;
                        t_sel_str = stg_name_a;
                    end else if ((nx >= 10'd350) && (nx < 10'd386)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd350;
                        t_sel_str = stg_name_b;
                    end
                end else if ((ny >= 10'd254) && (ny < 10'd264)) begin
                    t_sel_oy = 10'd254; t_sel_scale = 2'd1;
                    if ((nx >= 10'd236) && (nx < 10'd332)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd236;
                        t_sel_str = stg_hint_a;
                    end else if ((nx >= 10'd332) && (nx < 10'd404)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd332;
                        t_sel_str = stg_hint_b;
                    end
                end else if ((ny >= 10'd284) && (ny < 10'd289)) begin
                    t_sel_oy = 10'd284; t_sel_scale = 2'd0;
                    if ((nx >= 10'd290) && (nx < 10'd338)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd29; t_sel_ox = 10'd290;
                        t_sel_str = {CH_G, CH_E, CH_T, CH_SPC, CH_R, CH_E, CH_A, CH_D};
                    end else if ((nx >= 10'd338) && (nx < 10'd350)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd29; t_sel_ox = 10'd338;
                        t_sel_str = {CH_Y, CH_EXC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end
                if ((ny >= 10'd185) && (ny < 10'd205) && (nx >= 10'd239) && (nx < 10'd407)) begin
                    sh_sel_valid = 1'b1; sh_ox = 10'd239; sh_oy = 10'd185;
                    sh_str = {CH_S, CH_T, CH_A, CH_G, CH_E, CH_SPC, lvl_digit_ch, CH_SPC};
                end
            end else if (is_paused) begin
                if ((ny >= 10'd206) && (ny < 10'd226) && (nx >= 10'd248) && (nx < 10'd392)) begin
                    t_sel_valid = 1'b1; t_sel_id = 5'd26; t_sel_ox = 10'd248; t_sel_oy = 10'd206; t_sel_scale = 2'd2;
                    t_sel_str = {CH_P, CH_A, CH_U, CH_S, CH_E, CH_D, CH_SPC, CH_SPC};
                end else if ((ny >= 10'd248) && (ny < 10'd258)) begin
                    t_sel_oy = 10'd248; t_sel_scale = 2'd1;
                    if ((nx >= 10'd224) && (nx < 10'd320)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd224;
                        t_sel_str = {CH_P, CH_COL, CH_R, CH_E, CH_S, CH_U, CH_M, CH_E};
                    end else if ((nx >= 10'd332) && (nx < 10'd416)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd332;
                        t_sel_str = {CH_R, CH_COL, CH_R, CH_E, CH_T, CH_R, CH_Y, CH_SPC};
                    end
                end
                if ((ny >= 10'd209) && (ny < 10'd229) && (nx >= 10'd251) && (nx < 10'd395)) begin
                    sh_sel_valid = 1'b1; sh_ox = 10'd251; sh_oy = 10'd209;
                    sh_str = {CH_P, CH_A, CH_U, CH_S, CH_E, CH_D, CH_SPC, CH_SPC};
                end
            end else if (is_win) begin
                if ((ny >= 10'd124) && (ny < 10'd144)) begin
                    if ((nx >= 10'd224) && (nx < 10'd416)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd26; t_sel_ox = 10'd224; t_sel_oy = 10'd124; t_sel_scale = 2'd2;
                        t_sel_str = {CH_Y, CH_O, CH_U, CH_SPC, CH_W, CH_I, CH_N, CH_EXC};
                    end
                end else if ((ny >= 10'd252) && (ny < 10'd262)) begin
                    t_sel_oy = 10'd252; t_sel_scale = 2'd1;
                    if ((nx >= 10'd194) && (nx < 10'd218)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd3; t_sel_ox = 10'd194;
                        t_sel_str = {CH_P, CH_1, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd308) && (nx < 10'd332)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd4; t_sel_ox = 10'd308;
                        t_sel_str = {CH_P, CH_2, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd422) && (nx < 10'd446)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd5; t_sel_ox = 10'd422;
                        t_sel_str = {CH_P, CH_3, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end else if ((ny >= 10'd284) && (ny < 10'd294)) begin
                    t_sel_oy = 10'd284; t_sel_scale = 2'd1;
                    if ((nx >= 10'd173) && (nx < 10'd221)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd173;
                        t_sel_str = {CH_T, CH_I, CH_M, CH_E, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd291) && (nx < 10'd339)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd291;
                        t_sel_str = {CH_S, CH_T, CH_A, CH_R, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd414) && (nx < 10'd462)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd27; t_sel_ox = 10'd414;
                        t_sel_str = {CH_D, CH_E, CH_A, CH_D, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end else if ((ny >= 10'd304) && (ny < 10'd314)) begin
                    t_sel_oy = 10'd304; t_sel_scale = 2'd1;
                    if ((nx >= 10'd167) && (nx < 10'd227)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd167;
                        t_sel_str = {min_t_ch, min_o_ch, CH_COL, sec_t_ch, sec_o_ch, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd285) && (nx < 10'd345)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd285;
                        t_sel_str = single_stage_mode
                                  ? {st_t_ch, st_o_ch, CH_SLH, CH_0, CH_3, CH_SPC, CH_SPC, CH_SPC}
                                  : {st_t_ch, st_o_ch, CH_SLH, CH_1, CH_5, CH_SPC, CH_SPC, CH_SPC};
                    end else if ((nx >= 10'd426) && (nx < 10'd450)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd28; t_sel_ox = 10'd426;
                        t_sel_str = {dt_t_ch, dt_o_ch, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end else if ((ny >= 10'd344) && (ny < 10'd354)) begin
                    t_sel_oy = 10'd344; t_sel_scale = 2'd1;
                    if ((nx >= 10'd260) && (nx < 10'd356)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd29; t_sel_ox = 10'd260;
                        t_sel_str = {CH_P, CH_R, CH_E, CH_S, CH_S, CH_SPC, CH_J, CH_U};
                    end else if ((nx >= 10'd356) && (nx < 10'd380)) begin
                        t_sel_valid = 1'b1; t_sel_id = 5'd29; t_sel_ox = 10'd356;
                        t_sel_str = {CH_M, CH_P, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC, CH_SPC};
                    end
                end
                if ((ny >= 10'd127) && (ny < 10'd147) && (nx >= 10'd227) && (nx < 10'd419)) begin
                    sh_sel_valid = 1'b1; sh_ox = 10'd227; sh_oy = 10'd127;
                    sh_str = {CH_Y, CH_O, CH_U, CH_SPC, CH_W, CH_I, CH_N, CH_EXC};
                end
            end
        end

        a_txt_hit  = t_sel_valid && text8_hit(nx, ny, t_sel_ox, t_sel_oy, t_sel_scale, t_sel_str);
        a_txt_id   = t_sel_id;
        a_txt_shad = sh_sel_valid && text8_hit(nx, ny, sh_ox, sh_oy, 2'd2, sh_str);
    end

    // ------------------------------------------------------------------
    // A.4 背景特征、极光、粒子、彩纸、标题/通关 4x 立绘与三星评星
    // ------------------------------------------------------------------
    reg [1:0] a_star, a_cloud, a_mtn, a_part, a_ray, a_aurora, a_wstar_code;
    reg [11:0] a_part_rgb, a_conf_rgb, a_port_rgb;
    reg a_conf_hit, a_port_hit, a_wstar_lit;
    reg a_m_core, a_m_halo1, a_m_halo2, a_m_cut, a_m_crater, a_m_shade;

    wire [1:0] win_rating = single_stage_mode
                          ? (((total_stars >= 4'd3) && (total_deaths <= 8'd2)) ? 2'd3 :
                             ((total_stars >= 4'd2) || (total_deaths <= 8'd5)) ? 2'd2 : 2'd1)
                          : (((total_stars >= 4'd12) && (total_deaths <= 8'd5)) ? 2'd3 :
                             ((total_stars >= 4'd6)  || (total_deaths <= 8'd10)) ? 2'd2 : 2'd1);

    reg [9:0] s_dx, s_dy, s_mx, s_t, s_cx, s_cy, c_x1, c_d1, c_d2, c_hw, c_rel, m_top, au_y, f_px, f_py, cf_x, cf_y, w_dx, w_dy, ws_dx, ws_dy;
    reg [10:0] s_r2;
    reg [8:0] s_cut_r2, cf_y9;
    reg [7:0] m_t1, au_t, f_ph, f_tx, f_ty;
    reg [6:0] m_h1, au_w, f_te;
    reg [5:0] m_t2;
    reg [4:0] m_h2;
    reg [3:0] f_sx, cf_t;
    reg [2:0] f_sy, cf_s, w_code;
    reg [1:0] s_cs, f_g, w_pid;
    reg [11:0] f_rgb;
    reg famA, famB, cf_flip;
    integer k;

    always @* begin
        a_star = 2'd0; a_cloud = 2'd0; a_mtn = 2'd0; a_part = 2'd0; a_ray = 2'd0; a_aurora = 2'd0;
        a_part_rgb = 12'h000; a_conf_rgb = 12'h000; a_port_rgb = 12'h000;
        a_conf_hit = 1'b0; a_port_hit = 1'b0; a_wstar_code = 2'd0; a_wstar_lit = 1'b0;
        a_m_core = 1'b0; a_m_halo1 = 1'b0; a_m_halo2 = 1'b0; a_m_cut = 1'b0; a_m_crater = 1'b0; a_m_shade = 1'b0;
        s_dx = 10'd0; s_dy = 10'd0; s_mx = 10'd0; s_t = 10'd0; s_cx = 10'd0; s_cy = 10'd0;
        c_x1 = 10'd0; c_d1 = 10'd0; c_d2 = 10'd0; c_hw = 10'd0; c_rel = 10'd0;
        m_top = 10'd0; au_y = 10'd0; f_px = 10'd0; f_py = 10'd0; cf_x = 10'd0; cf_y = 10'd0;
        w_dx = 10'd0; w_dy = 10'd0; ws_dx = 10'd0; ws_dy = 10'd0;
        s_r2 = 11'd0; s_cut_r2 = 9'd0; cf_y9 = 9'd0;
        m_t1 = 8'd0; au_t = 8'd0; f_ph = 8'd0; f_tx = 8'd0; f_ty = 8'd0;
        m_h1 = 7'd0; au_w = 7'd0; f_te = 7'd0; m_t2 = 6'd0; m_h2 = 5'd0;
        f_sx = 4'd0; cf_t = 4'd0; f_sy = 3'd0; cf_s = 3'd0; w_code = 3'd0;
        s_cs = 2'd0; f_g = 2'd0; w_pid = 2'd0; f_rgb = 12'h000;
        famA = 1'b0; famB = 1'b0; cf_flip = 1'b0;

        if ((sny >= 10'd60) && (sny < 10'd265) && ((snx < 10'd528) || (sny > 10'd140)) &&
            (((snx[5:0] == 6'd11) && (sny[5:0] == 6'd19)) ||
             ((snx[5:0] == 6'd43) && (sny[5:0] == 6'd7))  ||
             ((snx[5:0] == 6'd27) && (sny[5:0] == 6'd49) && snx[6]) ||
             ((snx[5:0] == 6'd55) && (sny[5:0] == 6'd33) && !sny[6])))
            a_star = ((snx[6] ^ sny[6] ^ anim_frame[5]) && (snx[7] ^ anim_frame[4])) ? 2'd2 : 2'd1;
        s_cs = cross_star(snx, sny, 10'd88,  10'd78,  anim_frame[5]) |
               cross_star(snx, sny, 10'd236, 10'd122, !anim_frame[5]) |
               cross_star(snx, sny, 10'd402, 10'd70,  anim_frame[6]) |
               cross_star(snx, sny, 10'd470, 10'd196, !anim_frame[6]) |
               cross_star(snx, sny, 10'd150, 10'd214, anim_frame[4] ^ anim_frame[6]);
        if (s_cs != 2'd0)
            a_star = s_cs;

        if ((eff_level == 3'd4) && (sny >= 10'd62) && (sny < 10'd196)) begin
            au_t = snx[8:1] + anim_frame[7:0];
            au_w = au_t[7] ? au_t[6:0] : ~au_t[6:0];
            au_y = 10'd82 + {4'd0, au_w[6:1]};
            if ((sny >= au_y) && (sny < au_y + 10'd14))           a_aurora = 2'd2;
            else if ((sny >= au_y + 10'd14) && (sny < au_y + 10'd32)) a_aurora = 2'd1;
            else if ((sny >= au_y - 10'd10) && (sny < au_y))      a_aurora = 2'd3;
        end

        s_dx = absdiff(snx, 10'd560);
        s_dy = absdiff(sny, 10'd100);
        if ((s_dx < 10'd26) && (s_dy < 10'd26)) begin
            s_r2 = ({6'd0, s_dx[4:0]} * {6'd0, s_dx[4:0]}) + ({6'd0, s_dy[4:0]} * {6'd0, s_dy[4:0]});
            a_m_core  = (s_r2 <= 11'd361);
            a_m_halo1 = (s_r2 <= 11'd484);
            a_m_halo2 = (s_r2 <= 11'd625);
            s_cx = absdiff(snx, (eff_level == 3'd5) ? 10'd560 : 10'd552);
            s_cy = absdiff(sny, (eff_level == 3'd5) ? 10'd100 : 10'd95);
            if ((s_cx < 10'd16) && (s_cy < 10'd16)) begin
                s_cut_r2 = ({5'd0, s_cx[3:0]} * {5'd0, s_cx[3:0]}) + ({5'd0, s_cy[3:0]} * {5'd0, s_cy[3:0]});
                a_m_cut = (s_cut_r2 <= 9'd225);
            end
            a_m_crater = near_r2(snx, sny, 10'd566, 10'd108, 6'd20) || near_r2(snx, sny, 10'd551, 10'd94, 6'd12) ||
                         near_r2(snx, sny, 10'd569, 10'd91, 6'd5)   || near_r2(snx, sny, 10'd554, 10'd111, 6'd6);
            a_m_shade = (s_r2 > 11'd250) && (({1'b0, snx} + {1'b0, sny}) > 11'd660);
        end

        if ((sny >= 10'd140) && (sny < 10'd156)) begin
            c_x1 = snx + {2'd0, cloud_pos};
            c_rel = sny - 10'd140;
            c_hw = (c_rel < 10'd2) ? 10'd12 : (c_rel < 10'd4) ? 10'd24 : (c_rel < 10'd8) ? 10'd36 :
                   (c_rel < 10'd12) ? 10'd46 : (c_rel < 10'd14) ? 10'd40 : 10'd28;
            c_d1 = absdiff({2'd0, c_x1[7:0]}, 10'd100);
            c_d2 = absdiff({2'd0, c_x1[7:0]}, 10'd206);
            if (c_d1 < c_hw)                                    a_cloud = (c_rel < 10'd5) ? 2'd2 : 2'd1;
            else if ((c_rel >= 10'd6) && (c_d2 < {1'b0, c_hw[9:1]})) a_cloud = (c_rel < 10'd9) ? 2'd2 : 2'd1;
        end else if ((sny >= 10'd214) && (sny < 10'd224)) begin
            c_x1 = snx + {3'd0, cloud_pos[7:1]};
            c_rel = sny - 10'd214;
            c_hw = (c_rel < 10'd3) ? 10'd14 : ((c_rel < 10'd7) ? 10'd28 : 10'd18);
            c_d1 = absdiff({3'd0, c_x1[6:0]}, 10'd64);
            if (c_d1 < c_hw)
                a_cloud = 2'd3;
        end

        if ((sny >= 10'd276) && (sny < 10'd448)) begin
            m_t1 = snx[7:0] + 8'd40;
            m_h1 = m_t1[7] ? m_t1[6:0] : ~m_t1[6:0];
            m_t2 = snx[5:0] + 6'd63;
            m_h2 = m_t2[5] ? m_t2[4:0] : ~m_t2[4:0];
            m_top = 10'd276 + {4'd0, m_h1[6:1]} + {6'd0, m_h2[4:1]};
            if (sny >= m_top) begin
                if ((m_h1 < 7'd10) && (sny < m_top + 10'd5)) a_mtn = 2'd3;
                else if (m_t1[7] && (sny < m_top + 10'd2))   a_mtn = 2'd2;
                else                                         a_mtn = 2'd1;
            end
        end

        for (k = 0; k < 6; k = k + 1) begin
            f_ph = k[7:0] * 8'd37;
            if (eff_level == 3'd5) begin
                f_te = anim_frame[6:0] + f_ph[6:0];
                f_py = 10'd470 - {3'd0, f_te};
                f_px = ember_x(k[2:0]) + {8'd0, (f_te[4] ? f_te[3:2] : ~f_te[3:2])};
                f_g = glow_dot(snx, sny, f_px, f_py);
                if (f_te >= 7'd96)
                    f_g = (f_g == 2'd2) ? 2'd1 : 2'd0;
                f_rgb = (f_te < 7'd40) ? ((f_g == 2'd2) ? 12'hfd4 : 12'hf83) :
                        (f_te < 7'd80) ? ((f_g == 2'd2) ? 12'hf83 : 12'hc41) : 12'hc41;
            end else begin
                f_tx = anim_frame + f_ph;
                f_sx = f_tx[7] ? f_tx[6:3] : ~f_tx[6:3];
                f_ty = {anim_frame[6:0], 1'b0} + f_ph + 8'd64;
                f_sy = f_ty[7] ? f_ty[6:4] : ~f_ty[6:4];
                f_px = fly_x(k[2:0]) + {6'd0, f_sx};
                f_py = fly_y(k[2:0]) + {7'd0, f_sy};
                f_g = ((anim_frame[7:5] + k[2:0]) != 3'd0) ? glow_dot(snx, sny, f_px, f_py) : 2'd0;
                case (eff_level)
                    3'd2: f_rgb = (f_g == 2'd2) ? 12'hffc : 12'ha85;
                    3'd3: f_rgb = (f_g == 2'd2) ? 12'hc8f : 12'h63a;
                    3'd4: f_rgb = (f_g == 2'd2) ? 12'h7ff : 12'h3b9;
                    default: f_rgb = (f_g == 2'd2) ? 12'hdf6 : 12'h6a4;
                endcase
            end
            if (f_g > a_part) begin
                a_part = f_g;
                a_part_rgb = f_rgb;
            end
        end

        if (is_title) begin
            if (in_rect(nx, ny, 10'd144, 10'd174, 10'd184, 10'd222) ||
                in_rect(nx, ny, 10'd300, 10'd174, 10'd340, 10'd222) ||
                in_rect(nx, ny, 10'd456, 10'd174, 10'd496, 10'd222)) begin
                if (nx < 10'd240)      begin w_pid = 2'd0; w_dx = nx - 10'd144; end
                else if (nx < 10'd400) begin w_pid = 2'd1; w_dx = nx - 10'd300; end
                else                   begin w_pid = 2'd2; w_dx = nx - 10'd456; end
                w_dy = ny - 10'd174;
                w_code = sprite_pixel(w_pid, anim_frame[5] ? 2'd1 : 2'd0, w_dx[5:2], w_dy[5:2]);
                a_port_hit = (w_code != 3'd0);
                a_port_rgb = player_palette(w_pid, w_code);
            end
        end else if (is_win) begin
            if ((ny >= 10'd58) && (ny < 10'd440)) begin
                s_dx = absdiff(nx, 10'd320);
                s_dy = absdiff(ny, 10'd235);
                s_mx = (s_dx > s_dy) ? s_dx : s_dy;
                famA = (s_dy <= {3'd0, s_dx[9:3]}) || (s_dx <= {3'd0, s_dy[9:3]}) ||
                       (absdiff(s_dx, s_dy) <= {4'd0, s_mx[9:4]});
                s_t = {2'd0, s_dx[9:2]} + {3'd0, s_dx[9:3]} + {5'd0, s_dx[9:5]};
                famB = (absdiff(s_dy, s_t) <= {4'd0, s_mx[9:4]});
                s_t = {2'd0, s_dy[9:2]} + {3'd0, s_dy[9:3]} + {5'd0, s_dy[9:5]};
                famB = famB || (absdiff(s_dx, s_t) <= {4'd0, s_mx[9:4]});
                a_ray = {famB, famA};
            end
            for (k = 0; k < 12; k = k + 1) begin
                cf_y9 = conf_y(k[3:0]) + {anim_frame, 1'b0};
                cf_y = {1'b0, cf_y9};
                cf_t = anim_frame[5:2] + (k[3:0] * 4'd3);
                cf_s = cf_t[3] ? cf_t[2:0] : ~cf_t[2:0];
                cf_x = conf_x(k[3:0]) + {7'd0, cf_s};
                cf_flip = anim_frame[2] ^ k[0];
                if ((cf_y >= 10'd58) && (nx >= cf_x) && (nx < cf_x + (cf_flip ? 10'd2 : 10'd3)) &&
                    (ny >= cf_y) && (ny < cf_y + (cf_flip ? 10'd3 : 10'd2))) begin
                    a_conf_hit = 1'b1;
                    a_conf_rgb = conf_col(k[1:0]);
                end
            end
            if ((ny >= 10'd152) && (ny < 10'd184)) begin
                ws_dy = ny - 10'd152;
                if ((nx >= 10'd240) && (nx < 10'd272)) begin
                    ws_dx = nx - 10'd240; a_wstar_code = star_pixel(ws_dx[4:2], ws_dy[4:2]); a_wstar_lit = (win_rating >= 2'd1);
                end else if ((nx >= 10'd304) && (nx < 10'd336)) begin
                    ws_dx = nx - 10'd304; a_wstar_code = star_pixel(ws_dx[4:2], ws_dy[4:2]); a_wstar_lit = (win_rating >= 2'd2);
                end else if ((nx >= 10'd368) && (nx < 10'd400)) begin
                    ws_dx = nx - 10'd368; a_wstar_code = star_pixel(ws_dx[4:2], ws_dy[4:2]); a_wstar_lit = (win_rating >= 2'd3);
                end
            end
            if (in_rect(nx, ny, 10'd186, 10'd196, 10'd226, 10'd244) ||
                in_rect(nx, ny, 10'd300, 10'd196, 10'd340, 10'd244) ||
                in_rect(nx, ny, 10'd414, 10'd196, 10'd454, 10'd244)) begin
                if (nx < 10'd260)      begin w_pid = 2'd0; w_dx = nx - 10'd186; end
                else if (nx < 10'd370) begin w_pid = 2'd1; w_dx = nx - 10'd300; end
                else                   begin w_pid = 2'd2; w_dx = nx - 10'd414; end
                w_dy = ny - 10'd196;
                w_code = sprite_pixel(w_pid, anim_frame[4] ? 2'd2 : 2'd0, w_dx[5:2], w_dy[5:2]);
                a_port_hit = (w_code != 3'd0);
                a_port_rgb = player_palette(w_pid, w_code);
            end
        end
    end

    // ---- A 级流水寄存器
    reg q_solid, q_solid_up, q_solid_dn, q_in_gate;
    reg q_prop_hit, q_fg_hit, q_shadow;
    reg [11:0] q_prop_rgb, q_fg_rgb;
    reg [2:0] q_light;
    reg q_txt_hit, q_txt_shad;
    reg [4:0] q_txt_id;
    reg [1:0] q_star, q_cloud, q_mtn, q_part, q_ray, q_aurora, q_wstar_code;
    reg q_wstar_lit;
    reg [11:0] q_part_rgb, q_conf_rgb, q_port_rgb;
    reg q_conf_hit, q_port_hit;
    reg q_m_core, q_m_halo1, q_m_halo2, q_m_cut, q_m_crater, q_m_shade;

    always @(posedge clk) begin
        if (reset) begin
            q_solid <= 1'b0; q_solid_up <= 1'b0; q_solid_dn <= 1'b0; q_in_gate <= 1'b0;
            q_prop_hit <= 1'b0; q_prop_rgb <= 12'h000;
            q_fg_hit <= 1'b0; q_fg_rgb <= 12'h000; q_shadow <= 1'b0;
            q_light <= 3'd4;
            q_txt_hit <= 1'b0; q_txt_shad <= 1'b0; q_txt_id <= 5'd0;
            q_star <= 2'd0; q_cloud <= 2'd0; q_mtn <= 2'd0; q_part <= 2'd0;
            q_ray <= 2'd0; q_aurora <= 2'd0; q_wstar_code <= 2'd0; q_wstar_lit <= 1'b0;
            q_part_rgb <= 12'h000; q_conf_rgb <= 12'h000; q_port_rgb <= 12'h000;
            q_conf_hit <= 1'b0; q_port_hit <= 1'b0;
            q_m_core <= 1'b0; q_m_halo1 <= 1'b0; q_m_halo2 <= 1'b0;
            q_m_cut <= 1'b0; q_m_crater <= 1'b0; q_m_shade <= 1'b0;
        end else begin
            q_solid <= a_solid; q_solid_up <= a_solid_up; q_solid_dn <= a_solid_dn; q_in_gate <= a_in_gate;
            q_prop_hit <= a_prop_hit; q_prop_rgb <= a_prop_rgb;
            q_fg_hit <= a_fg_hit; q_fg_rgb <= a_fg_rgb; q_shadow <= |a_shadow_hit;
            q_light <= a_light;
            q_txt_hit <= a_txt_hit; q_txt_shad <= a_txt_shad; q_txt_id <= a_txt_id;
            q_star <= a_star; q_cloud <= a_cloud; q_mtn <= a_mtn; q_part <= a_part;
            q_ray <= a_ray; q_aurora <= a_aurora; q_wstar_code <= a_wstar_code; q_wstar_lit <= a_wstar_lit;
            q_part_rgb <= a_part_rgb; q_conf_rgb <= a_conf_rgb; q_port_rgb <= a_port_rgb;
            q_conf_hit <= a_conf_hit; q_port_hit <= a_port_hit;
            q_m_core <= a_m_core; q_m_halo1 <= a_m_halo1; q_m_halo2 <= a_m_halo2;
            q_m_cut <= a_m_cut; q_m_crater <= a_m_crater; q_m_shade <= a_m_shade;
        end
    end

    // ==================================================================
    // B 级：并行像素合成（游玩背景 / 独立 HUD / 独立顶栏丝带 / 覆盖层）
    // ==================================================================
    wire [9:0] spx = apply_shake(pixel_x, 10'd0, 10'd640, shake_mag_x, shake_x_neg);
    wire [9:0] spy = apply_shake(pixel_y, HUD_HEIGHT, 10'd480, shake_mag_y, shake_y_neg);

    wire [4:0] tile_col = spx[9:5];
    wire [3:0] tex_x = spx[4:1];
    wire [3:0] tex_y = spy[4:1];
    wire dither  = pixel_x[0] ^ pixel_y[0];
    wire sdither = spx[0] ^ spy[0];
    wire hud_area = !is_title && (pixel_y < HUD_HEIGHT);
    wire rib_area = !is_title && (pixel_y >= 10'd40) && (pixel_y < 10'd56);
    wire pit_area = !is_title && (spy >= 10'd448) && !q_solid;
    wire br_gap   = !is_title && bridge_present && in_rect(spx, spy, bridge_x, bridge_y, bridge_x + bridge_w, bridge_y + 10'd32);

    reg [2:0] timer_lit_segs;
    always @* begin
        if (locked)                  timer_lit_segs = 3'd7;
        else if (remaining > 9'd315) timer_lit_segs = 3'd7;
        else if (remaining > 9'd270) timer_lit_segs = 3'd6;
        else if (remaining > 9'd225) timer_lit_segs = 3'd5;
        else if (remaining > 9'd180) timer_lit_segs = 3'd4;
        else if (remaining > 9'd135) timer_lit_segs = 3'd3;
        else if (remaining > 9'd90)  timer_lit_segs = 3'd2;
        else if (remaining > 9'd45)  timer_lit_segs = 3'd1;
        else                         timer_lit_segs = 3'd0;
    end

    // 5 套关卡主题配色
    reg [11:0] c_sky0, c_sky1, c_sky2, c_sky3, c_sky4;
    reg [11:0] c_star_dim, c_star, c_star_hi;
    reg [11:0] c_moon, c_moon_shade, c_moon_crater, c_halo1, c_halo2;
    reg [11:0] c_cloud, c_cloud_hi, c_mtn, c_mtn_rim, c_peak;
    reg [11:0] c_ruin, c_win_lit, c_win_dark, c_fog;
    reg [11:0] c_top_hi, c_top_mid, c_top_lo;
    reg [11:0] c_stone_hi, c_stone_mid, c_stone_alt, c_stone_lo, c_mortar;
    reg [11:0] c_accent;
    always @* begin
        case (eff_level)
            3'd2: begin
                c_sky0 = 12'h213; c_sky1 = 12'h224; c_sky2 = 12'h325; c_sky3 = 12'h435; c_sky4 = 12'h643;
                c_star_dim = 12'h435; c_star = 12'hca8; c_star_hi = 12'hffd;
                c_moon = 12'hfd8; c_moon_shade = 12'hdb6; c_moon_crater = 12'hec7; c_halo1 = 12'h654; c_halo2 = 12'h434;
                c_cloud = 12'h435; c_cloud_hi = 12'h757; c_mtn = 12'h324; c_mtn_rim = 12'h646; c_peak = 12'hc97;
                c_ruin = 12'h212; c_win_lit = 12'hfc6; c_win_dark = 12'h323; c_fog = 12'h534;
                c_top_hi = 12'hdb5; c_top_mid = 12'ha73; c_top_lo = 12'h642;
                c_stone_hi = 12'h765; c_stone_mid = 12'h654; c_stone_alt = 12'h544; c_stone_lo = 12'h433; c_mortar = 12'h212;
                c_accent = 12'hfda;
            end
            3'd3: begin
                c_sky0 = 12'h001; c_sky1 = 12'h102; c_sky2 = 12'h113; c_sky3 = 12'h213; c_sky4 = 12'h214;
                c_star_dim = 12'h325; c_star = 12'h86b; c_star_hi = 12'hecf;
                c_moon = 12'hc9f; c_moon_shade = 12'h86b; c_moon_crater = 12'ha7d; c_halo1 = 12'h426; c_halo2 = 12'h214;
                c_cloud = 12'h214; c_cloud_hi = 12'h326; c_mtn = 12'h113; c_mtn_rim = 12'h427; c_peak = 12'h96c;
                c_ruin = 12'h102; c_win_lit = 12'hb5f; c_win_dark = 12'h213; c_fog = 12'h214;
                c_top_hi = 12'h95d; c_top_mid = 12'h63a; c_top_lo = 12'h316;
                c_stone_hi = 12'h436; c_stone_mid = 12'h325; c_stone_alt = 12'h324; c_stone_lo = 12'h213; c_mortar = 12'h102;
                c_accent = 12'hc8f;
            end
            3'd4: begin
                c_sky0 = 12'h012; c_sky1 = 12'h023; c_sky2 = 12'h134; c_sky3 = 12'h145; c_sky4 = 12'h256;
                c_star_dim = 12'h367; c_star = 12'h7de; c_star_hi = 12'heff;
                c_moon = 12'hbfe; c_moon_shade = 12'h7cb; c_moon_crater = 12'h9dc; c_halo1 = 12'h266; c_halo2 = 12'h145;
                c_cloud = 12'h256; c_cloud_hi = 12'h489; c_mtn = 12'h134; c_mtn_rim = 12'h378; c_peak = 12'h8de;
                c_ruin = 12'h123; c_win_lit = 12'h6fe; c_win_dark = 12'h234; c_fog = 12'h256;
                c_top_hi = 12'h5ed; c_top_mid = 12'h2b9; c_top_lo = 12'h166;
                c_stone_hi = 12'h689; c_stone_mid = 12'h568; c_stone_alt = 12'h467; c_stone_lo = 12'h346; c_mortar = 12'h234;
                c_accent = 12'h6fe;
            end
            3'd5: begin
                c_sky0 = 12'h101; c_sky1 = 12'h201; c_sky2 = 12'h311; c_sky3 = 12'h511; c_sky4 = 12'h821;
                c_star_dim = 12'h422; c_star = 12'hf95; c_star_hi = 12'hffc;
                c_moon = 12'hf63; c_moon_shade = 12'hc42; c_moon_crater = 12'hd52; c_halo1 = 12'h832; c_halo2 = 12'h522;
                c_cloud = 12'h312; c_cloud_hi = 12'h523; c_mtn = 12'h211; c_mtn_rim = 12'h733; c_peak = 12'hf62;
                c_ruin = 12'h101; c_win_lit = 12'hf73; c_win_dark = 12'h211; c_fog = 12'h511;
                c_top_hi = 12'h89b; c_top_mid = 12'h568; c_top_lo = 12'h335;
                c_stone_hi = 12'h435; c_stone_mid = 12'h324; c_stone_alt = 12'h323; c_stone_lo = 12'h212; c_mortar = 12'h101;
                c_accent = 12'hfb8;
            end
            default: begin
                c_sky0 = 12'h113; c_sky1 = 12'h124; c_sky2 = 12'h225; c_sky3 = 12'h236; c_sky4 = 12'h346;
                c_star_dim = 12'h568; c_star = 12'h9bd; c_star_hi = 12'heff;
                c_moon = 12'hdef; c_moon_shade = 12'h9bc; c_moon_crater = 12'hbcd; c_halo1 = 12'h346; c_halo2 = 12'h235;
                c_cloud = 12'h235; c_cloud_hi = 12'h357; c_mtn = 12'h224; c_mtn_rim = 12'h347; c_peak = 12'h9ab;
                c_ruin = 12'h113; c_win_lit = 12'hda4; c_win_dark = 12'h224; c_fog = 12'h235;
                c_top_hi = 12'h5c6; c_top_mid = 12'h394; c_top_lo = 12'h153;
                c_stone_hi = 12'h568; c_stone_mid = 12'h456; c_stone_alt = 12'h446; c_stone_lo = 12'h335; c_mortar = 12'h223;
                c_accent = 12'h9de;
            end
        endcase
    end

    // ---- B.1 独立游玩场层（背景 -> 砖石 -> 机关(q_prop) -> 精灵(q_fg) -> 岩浆 -> 手电筒）
    reg [11:0] play_rgb, sky_rgb, tile_rgb;
    reg [9:0] z_rel, lv_wave, lv_rel;
    reg [2:0] hsh, lb;
    reg brick_mortar, brick_hi, brick_lo, brick_alt, brick_crack, top_moss, moss_drip;
    reg ruin_here, window_here, window_lit, tile_hit;

    always @* begin
        z_rel = 10'd0; lv_wave = 10'd0; lv_rel = 10'd0;
        hsh = 3'd0; lb = 3'd0;
        brick_mortar = 1'b0; brick_hi = 1'b0; brick_lo = 1'b0; brick_alt = 1'b0; brick_crack = 1'b0;
        top_moss = 1'b0; moss_drip = 1'b0; ruin_here = 1'b0; window_here = 1'b0; window_lit = 1'b0;

        // 天空与远景
        if (spy < 10'd88)        sky_rgb = c_sky0;
        else if (spy < 10'd112) begin z_rel = spy - 10'd88;  sky_rgb = bayer_on(3'd1 + {1'b0, z_rel[4:3]}, spx[0], spy[0]) ? c_sky1 : c_sky0; end
        else if (spy < 10'd178)  sky_rgb = c_sky1;
        else if (spy < 10'd202) begin z_rel = spy - 10'd178; sky_rgb = bayer_on(3'd1 + {1'b0, z_rel[4:3]}, spx[0], spy[0]) ? c_sky2 : c_sky1; end
        else if (spy < 10'd268)  sky_rgb = c_sky2;
        else if (spy < 10'd292) begin z_rel = spy - 10'd268; sky_rgb = bayer_on(3'd1 + {1'b0, z_rel[4:3]}, spx[0], spy[0]) ? c_sky3 : c_sky2; end
        else if (spy < 10'd338)  sky_rgb = c_sky3;
        else if (spy < 10'd362) begin z_rel = spy - 10'd338; sky_rgb = bayer_on(3'd1 + {1'b0, z_rel[4:3]}, spx[0], spy[0]) ? c_sky4 : c_sky3; end
        else                     sky_rgb = c_sky4;

        if ((q_aurora == 2'd2) && sdither)                         sky_rgb = 12'h3eb;
        else if ((q_aurora == 2'd1) && bayer_on(3'd1, spx[0], spy[0])) sky_rgb = 12'h29a;
        else if ((q_aurora == 2'd3) && bayer_on(3'd1, spx[0], spy[0])) sky_rgb = 12'h65c;

        if (q_star == 2'd3)      sky_rgb = c_star_hi;
        else if (q_star == 2'd2) sky_rgb = c_star;
        else if (q_star == 2'd1) sky_rgb = c_star_dim;

        if (q_m_core) begin
            if ((eff_level == 3'd1) && q_m_cut)                            sky_rgb = sky_rgb;
            else if ((eff_level == 3'd5) && q_m_cut)                       sky_rgb = 12'h101;
            else if ((eff_level != 3'd1) && (eff_level != 3'd5) && q_m_crater) sky_rgb = c_moon_crater;
            else if (q_m_shade)                                            sky_rgb = c_moon_shade;
            else                                                           sky_rgb = c_moon;
        end else if (q_m_halo1 && sdither)                                 sky_rgb = c_halo1;
        else if (q_m_halo2 && bayer_on(3'd1, spx[0], spy[0]))              sky_rgb = c_halo2;

        if (q_cloud == 2'd2)                   sky_rgb = c_cloud_hi;
        else if (q_cloud == 2'd1)              sky_rgb = c_cloud;
        else if ((q_cloud == 2'd3) && sdither) sky_rgb = c_cloud;

        if (q_mtn == 2'd3)      sky_rgb = c_peak;
        else if (q_mtn == 2'd2) sky_rgb = c_mtn_rim;
        else if (q_mtn == 2'd1) sky_rgb = c_mtn;

        if ((spy >= 10'd306) && (spy < 10'd448)) begin
            ruin_here = (spy >= 10'd368)
                     || ((spy >= 10'd363) && (spx[3:0] < 4'd5))
                     || (((spx[6:4] == 3'd1) || (spx[6:4] == 3'd5)) && (spy >= 10'd320))
                     || (((spx[6:4] == 3'd1) || (spx[6:4] == 3'd5)) && (spy >= 10'd313) &&
                         ((spx[3:0] < 4'd3) || ((spx[3:0] >= 4'd6) && (spx[3:0] < 4'd10)) || (spx[3:0] >= 4'd13)))
                     || (((spx[6:3] == 4'd6) || (spx[6:3] == 4'd7)) && (spy >= 10'd344));
            window_here = (((spx[6:3] == 4'd2) || (spx[6:3] == 4'ha)) &&
                           (spy >= 10'd336) && (spy < 10'd350) &&
                           ((spx[2:1] == 2'd1) || (spx[2:1] == 2'd2)) &&
                           !((spy == 10'd336) && ((spx[2:0] == 3'd2) || (spx[2:0] == 3'd5))))
                       || ((spx[5:3] == 3'd5) && (spy >= 10'd386) && (spy < 10'd396) &&
                           ((spx[2:1] == 2'd1) || (spx[2:1] == 2'd2)));
            window_lit = spx[7] ^ spx[9] ^ (spy >= 10'd380);
            if (ruin_here)
                sky_rgb = window_here ? (window_lit ? c_win_lit : c_win_dark) : c_ruin;
        end
        if ((spy >= 10'd410) && (spy < 10'd448)) begin
            if ((spy >= 10'd430) ? sdither : bayer_on(3'd1, spx[0], spy[0]))
                sky_rgb = c_fog;
        end

        // 瓦片/坑洞/草丛（并行算 tile_hit + tile_rgb）
        tile_hit = 1'b0;
        tile_rgb = 12'h000;
        if (is_title && (spy >= 10'd448)) begin
            tile_hit = 1'b1;
            if (spy < 10'd454)
                tile_rgb = (spy == 10'd448) ? 12'h5c6 : ((spy < 10'd452) ? 12'h394 : 12'h153);
            else
                tile_rgb = ((tex_y == 4'd7) || (tex_y == 4'd15) || ((tex_y < 4'd7) && (tex_x == 4'd0)) || ((tex_y >= 4'd8) && (tex_x == 4'd8)))
                         ? 12'h223 : 12'h456;
        end else if (!is_title) begin
            if (pit_area || br_gap) begin
                tile_hit = 1'b1;
                tile_rgb = 12'h001;
                if (spy >= 10'd470) begin
                    if (((spx[3:0] < 4'd8) ? spx[3:0] : (4'd15 - spx[3:0])) >= (10'd479 - spy))
                        tile_rgb = (eff_level == 3'd5)
                                 ? ((spy <= 10'd473 || anim_frame[4]) ? 12'hf83 : 12'hc31)
                                 : ((spy <= 10'd473) ? 12'hf53 : 12'h922);
                end else if (spy >= 10'd464) begin
                    if (sdither)
                        tile_rgb = (eff_level == 3'd5) ? (anim_frame[3] ? 12'h521 : 12'h411) : 12'h212;
                end else if ((spy >= 10'd458) && bayer_on(3'd1, spx[0], spy[0])) begin
                    tile_rgb = (eff_level == 3'd5) ? 12'h301 : 12'h101;
                end
                if (br_gap && !passage_open &&
                    (spy >= bridge_y + 10'd1) && (spy < bridge_y + 10'd4) &&
                    ((spx[3:0] - {anim_frame[4:2], 1'b0}) < 4'd8))
                    tile_rgb = 12'h257;
            end else if (q_solid && !q_in_gate) begin
                tile_hit = 1'b1;
                top_moss = !q_solid_up &&
                           ((tex_y < 4'd3) ||
                            ((tex_y == 4'd3) && ((tex_x == 4'd2) || (tex_x == 4'd7) || (tex_x == 4'd13))));
                moss_drip = !q_solid_up && (tex_y == 4'd4) && (tex_x == 4'd7) && tile_col[0];
                if (top_moss) begin
                    if (tex_y == 4'd0)                     tile_rgb = c_top_hi;
                    else if ((tex_y == 4'd1) || (tex_y == 4'd2)) tile_rgb = c_top_mid;
                    else                                   tile_rgb = c_top_lo;
                end else if (moss_drip) begin
                    tile_rgb = c_top_lo;
                end else begin
                    brick_mortar = (tex_y == 4'd7) || (tex_y == 4'd15) ||
                                   ((tex_y < 4'd7) && (tex_x == 4'd0)) ||
                                   ((tex_y >= 4'd8) && (tex_x == 4'd8));
                    brick_hi = !brick_mortar &&
                               ((((tex_y == 4'd1) || (tex_y == 4'd8)) && (tex_x != 4'd15)) ||
                                ((tex_y < 4'd7) && (tex_x == 4'd1)) ||
                                ((tex_y >= 4'd8) && (tex_x == 4'd9)));
                    brick_lo = !brick_mortar &&
                               ((tex_y == 4'd6) || (tex_y == 4'd14) ||
                                ((tex_y < 4'd7) && (tex_x == 4'd15)) ||
                                ((tex_y >= 4'd8) && (tex_x == 4'd7)));
                    lb = tile_col[2:0] + {2'd0, (tex_x >= 4'd8)};
                    brick_alt = (tex_y < 4'd7) ? ((tile_col[2:0] == 3'd2) || (tile_col[2:0] == 3'd5))
                                               : ((lb == 3'd1) || (lb == 3'd6));
                    brick_crack = (tile_col[2:0] == 3'd6) &&
                                  (((tex_y == 4'd2) && (tex_x == 4'd5)) ||
                                   ((tex_y == 4'd3) && ((tex_x == 4'd5) || (tex_x == 4'd6))) ||
                                   ((tex_y == 4'd4) && (tex_x == 4'd6)) ||
                                   ((tex_y == 4'd5) && (tex_x == 4'd7)));
                    if (brick_mortar || brick_crack) tile_rgb = ((eff_level == 3'd5) && brick_crack) ? 12'hc41 : c_mortar;
                    else if (brick_hi)               tile_rgb = c_stone_hi;
                    else if (brick_lo)               tile_rgb = c_stone_lo;
                    else                             tile_rgb = brick_alt ? c_stone_alt : c_stone_mid;
                end
            end else if (!q_solid && q_solid_dn && (spy[4:0] >= 5'd29) && !q_in_gate && !br_gap) begin
                hsh = spx[2:0] ^ spx[5:3];
                if ((spy[4:0] == 5'd31) && ((hsh == 3'd1) || (hsh == 3'd4) || (hsh == 3'd6))) begin
                    tile_hit = 1'b1; tile_rgb = c_top_mid;
                end else if ((spy[4:0] == 5'd30) && (hsh == 3'd4) && (eff_level != 3'd5)) begin
                    tile_hit = 1'b1; tile_rgb = c_top_hi;
                end
                if ((eff_level == 3'd1) && (spx[6:0] >= 7'd44) && (spx[6:0] <= 7'd46)) begin
                    if ((spy[4:0] == 5'd31) && (spx[6:0] == 7'd45)) begin
                        tile_hit = 1'b1; tile_rgb = c_top_mid;
                    end else if (spy[4:0] == 5'd30) begin
                        tile_hit = 1'b1; tile_rgb = (spx[6:0] == 7'd45) ? 12'hfe5 : 12'hf8b;
                    end else if ((spy[4:0] == 5'd29) && (spx[6:0] == 7'd45)) begin
                        tile_hit = 1'b1; tile_rgb = 12'hf8b;
                    end
                end
            end
        end

        // 浅层合并：天空 -> 瓦片 -> 机关(q_prop) -> 粒子 -> 投影 -> 动态精灵(q_fg) -> 涨潮岩浆 -> L3 手电筒
        play_rgb = tile_hit ? tile_rgb : sky_rgb;
        if (!is_title && q_prop_hit)
            play_rgb = q_prop_rgb;
        if (!is_title) begin
            if ((q_part == 2'd2) || ((q_part == 2'd1) && sdither))
                play_rgb = q_part_rgb;
            if (q_shadow)
                play_rgb = dim_half(play_rgb);
            if (q_fg_hit)
                play_rgb = q_fg_rgb;
            if (lava_active && (lava_y < 10'd480)) begin
                lv_wave = ((spx[4:2] + anim_frame[4:2]) & 3'd4) ? 10'd0 : 10'd2;
                if (spy + lv_wave >= lava_y) begin
                    lv_rel = (spy + lv_wave) - lava_y;
                    if (lv_rel < 10'd2)
                        play_rgb = 12'hff9;
                    else if (lv_rel < 10'd4)
                        play_rgb = ((spx[3] ^ anim_frame[3])) ? 12'hfe4 : 12'hf92;
                    else if (lv_rel < 10'd10)
                        play_rgb = (((spx[4:2] + spy[2:0] + anim_frame[4:2]) & 3'd3) < 3'd2) ? 12'hf71 : 12'he41;
                    else if ((((spx[5:1] + {1'b0, spy[4:1]} + anim_frame[5:1]) & 5'd15) < 5'd3) &&
                             (((spy[3:0] + spx[5:2] - anim_frame[4:1]) & 4'd7) < 4'd2))
                        play_rgb = 12'hfa3;
                    else
                        play_rgb = ((((spx[5:2] + {1'b0, spy[3:1]} + anim_frame[5:2]) & 4'd7) < 4'd4) ^ spy[3]) ? 12'hb21 : 12'h811;
                end
            end
            if (dark_mode && is_play) begin
                case (q_light)
                    3'd4: play_rgb = play_rgb;
                    3'd3: play_rgb = dither ? play_rgb : dim_half(play_rgb);
                    3'd2: play_rgb = dim_half(play_rgb);
                    3'd1: play_rgb = dither ? dim_quarter(play_rgb) : 12'h001;
                    default: play_rgb = 12'h001;
                endcase
            end
        end
    end

    // ---- B.2 独立顶部 HUD 层（与游玩场完全并行，零串行依赖）
    reg [11:0] hud_rgb;
    reg [9:0] h_dx, h_dy, h_rx, h_ry, h_seg;
    reg [2:0] h_sidx;
    integer ih;
    always @* begin
        h_dx = 10'd0; h_dy = 10'd0; h_rx = 10'd0; h_ry = 10'd0; h_seg = 10'd0; h_sidx = 3'd0;
        if (pixel_y == 10'd38)                  hud_rgb = 12'h358;
        else if (pixel_y == 10'd39)             hud_rgb = 12'h001;
        else if (pixel_y == 10'd1)              hud_rgb = 12'h235;
        else if ((pixel_y >= 10'd34) && dither) hud_rgb = 12'h123;
        else                                    hud_rgb = 12'h112;

        if (in_chamfer_rect(pixel_x, pixel_y, 10'd8,   10'd5, 10'd148, 10'd34) ||
            in_chamfer_rect(pixel_x, pixel_y, 10'd154, 10'd5, 10'd356, 10'd34) ||
            in_chamfer_rect(pixel_x, pixel_y, 10'd362, 10'd5, 10'd486, 10'd34) ||
            in_chamfer_rect(pixel_x, pixel_y, 10'd492, 10'd5, 10'd632, 10'd34)) begin
            if ((pixel_y == 10'd5) || (pixel_y == 10'd33) ||
                (pixel_x == 10'd8)   || (pixel_x == 10'd147) ||
                (pixel_x == 10'd154) || (pixel_x == 10'd355) ||
                (pixel_x == 10'd362) || (pixel_x == 10'd485) ||
                (pixel_x == 10'd492) || (pixel_x == 10'd631))
                hud_rgb = 12'h358;
            else if (pixel_y == 10'd6)  hud_rgb = 12'h246;
            else if (pixel_y <= 10'd8)  hud_rgb = 12'h124;
            else if (pixel_y >= 10'd30) hud_rgb = 12'h112;
            else                        hud_rgb = 12'h123;
        end

        if (q_txt_hit && (q_txt_id == 5'd12))
            hud_rgb = 12'heef;
        h_ry = absdiff(pixel_y, 10'd19);
        if (h_ry <= 10'd5) begin
            for (ih = 0; ih < 5; ih = ih + 1) begin
                h_rx = absdiff(pixel_x, 10'd68 + {3'd0, ih[2:0], 4'd0});
                if ((h_rx + h_ry) <= 10'd5) begin
                    if ((h_rx + h_ry) == 10'd5)          hud_rgb = 12'h112;
                    else if (is_win)                     hud_rgb = 12'hfe4;
                    else if (eff_level > (ih[2:0] + 3'd1)) hud_rgb = 12'h4e8;
                    else if (eff_level == (ih[2:0] + 3'd1)) hud_rgb = (ih == 4) ? 12'hf74 : 12'h6ef;
                    else                                 hud_rgb = 12'h345;
                end
            end
        end

        if (in_chamfer_rect(pixel_x, pixel_y, 10'd160, 10'd8, 10'd219, 10'd31)) begin
            hud_rgb = arrived[0]
                    ? (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd160) || (pixel_x == 10'd218)) ? 12'hfa7 : 12'h822)
                    : (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd160) || (pixel_x == 10'd218)) ? 12'h446 : 12'h124);
            if (player_grav_inv[0] && (pixel_y == 10'd8))                    hud_rgb = 12'he5f;
            if (in_rect(pixel_x, pixel_y, 10'd165, 10'd14, 10'd175, 10'd24)) hud_rgb = (pixel_y == 10'd14) ? 12'hfa7 : 12'hf54;
            if (q_txt_hit && (q_txt_id == 5'd13))                            hud_rgb = arrived[0] ? 12'hfff : 12'hbbc;
            if (in_rect(pixel_x, pixel_y, 10'd208, 10'd16, 10'd215, 10'd23)) hud_rgb = arrived[0] ? 12'hff6 : 12'h345;
        end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd225, 10'd8, 10'd284, 10'd31)) begin
            hud_rgb = arrived[1]
                    ? (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd225) || (pixel_x == 10'd283)) ? 12'haff : 12'h157)
                    : (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd225) || (pixel_x == 10'd283)) ? 12'h446 : 12'h124);
            if (player_grav_inv[1] && (pixel_y == 10'd8))                    hud_rgb = 12'he5f;
            if (in_rect(pixel_x, pixel_y, 10'd230, 10'd14, 10'd240, 10'd24)) hud_rgb = (pixel_y == 10'd14) ? 12'haff : 12'h3df;
            if (q_txt_hit && (q_txt_id == 5'd14))                            hud_rgb = arrived[1] ? 12'hfff : 12'hbbc;
            if (in_rect(pixel_x, pixel_y, 10'd273, 10'd16, 10'd280, 10'd23)) hud_rgb = arrived[1] ? 12'hff6 : 12'h345;
        end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd290, 10'd8, 10'd349, 10'd31)) begin
            hud_rgb = arrived[2]
                    ? (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd290) || (pixel_x == 10'd348)) ? 12'hff9 : 12'h751)
                    : (((pixel_y == 10'd8) || (pixel_y == 10'd30) || (pixel_x == 10'd290) || (pixel_x == 10'd348)) ? 12'h446 : 12'h124);
            if (player_grav_inv[2] && (pixel_y == 10'd8))                    hud_rgb = 12'he5f;
            if (in_rect(pixel_x, pixel_y, 10'd295, 10'd14, 10'd305, 10'd24)) hud_rgb = (pixel_y == 10'd14) ? 12'hff9 : 12'hfc3;
            if (q_txt_hit && (q_txt_id == 5'd15))                            hud_rgb = arrived[2] ? 12'hfff : 12'hbbc;
            if (in_rect(pixel_x, pixel_y, 10'd338, 10'd16, 10'd345, 10'd23)) hud_rgb = arrived[2] ? 12'hff6 : 12'h345;
        end

        if (in_rect(pixel_x, pixel_y, 10'd372, 10'd12, 10'd384, 10'd26)) begin
            h_dx = pixel_x - 10'd372;
            h_dy = pixel_y - 10'd12;
            if ((h_dy < 10'd6) &&
                ((((h_dx == 10'd2) || (h_dx == 10'd3)) && (h_dy >= ((passage_open && !locked) ? 10'd0 : 10'd2))) ||
                 (((h_dx == 10'd8) || (h_dx == 10'd9)) && (h_dy >= 10'd2)) ||
                 (((h_dy == ((passage_open && !locked) ? 10'd0 : 10'd2)) ||
                   (h_dy == ((passage_open && !locked) ? 10'd1 : 10'd3))) &&
                  (h_dx >= 10'd2) && (h_dx <= 10'd9))))
                hud_rgb = hud_warp_mode ? (anim_frame[2] ? 12'hfff : 12'h4ff) :
                          (hud_boss_mode ? 12'hf62 : (locked ? 12'h4f8 : (passage_open ? 12'hff5 : 12'h9ab)));
            if (h_dy >= 10'd6)
                hud_rgb = ((h_dx == 10'd5 || h_dx == 10'd6) && (h_dy >= 10'd8) && (h_dy <= 10'd10))
                        ? 12'h112
                        : (hud_warp_mode ? 12'h4ff : (hud_boss_mode ? 12'hf32 : (locked ? 12'h3d7 : (passage_open ? 12'hfb3 : 12'hf54))));
        end
        if (q_txt_hit && (q_txt_id == 5'd16))
            hud_rgb = is_paused ? 12'hfe4 :
                      (hud_warp_mode ? (anim_frame[2] ? 12'hfff : 12'h5ff) :
                       (hud_boss_mode ? (boss_shielded ? 12'hc8f : (anim_frame[2] ? 12'hfff : 12'hfe3)) :
                        (locked ? 12'h4f8 : (passage_open ? 12'hff6 : 12'hf65))));

        if (hud_timer_mode) begin
            if (q_txt_hit && (q_txt_id == 5'd17))
                hud_rgb = (remaining <= 9'd90) ? 12'hf84 : 12'h7ef;
            if (in_rect(pixel_x, pixel_y, 10'd538, 10'd12, 10'd624, 10'd26)) begin
                h_seg = pixel_x - 10'd538;
                h_sidx = h_seg[5:3];
                if ((h_seg < 10'd64) && (h_seg[2:0] < 3'd6)) begin
                    if (h_sidx <= timer_lit_segs)
                        hud_rgb = timer_warn_flash ? 12'hf43 : ((remaining <= 9'd90) ? 12'hf93 : 12'h4ef);
                    else
                        hud_rgb = 12'h234;
                end
            end
        end else begin
            if (h_ry <= 10'd5) begin
                for (ih = 0; ih < 3; ih = ih + 1) begin
                    h_rx = absdiff(pixel_x, 10'd508 + {4'd0, ih[1:0], 4'd0});
                    if ((h_rx + h_ry) <= 10'd4)
                        hud_rgb = !star_present[ih]
                                ? (((h_rx + h_ry) == 10'd0) ? 12'hfff :
                                   ((ih == 0) ? 12'hf43 : ((ih == 1) ? 12'h3ef : 12'hfe3)))
                                : (((h_rx + h_ry) == 10'd4)
                                   ? ((ih == 0) ? 12'h622 : ((ih == 1) ? 12'h256 : 12'h652))
                                   : 12'h223);
                end
            end
            if (in_chamfer_rect(pixel_x, pixel_y, 10'd558, 10'd9, 10'd578, 10'd30)) begin
                hud_rgb = plate_present[0] ? (plate_pressed[0] ? 12'h582 : 12'h234) : 12'h123;
                if (q_txt_hit && (q_txt_id == 5'd18))
                    hud_rgb = plate_present[0] ? (plate_pressed[0] ? 12'hff6 : 12'h678) : 12'h345;
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd581, 10'd9, 10'd601, 10'd30)) begin
                hud_rgb = plate_present[1] ? (plate_pressed[1] ? 12'h582 : 12'h234) : 12'h123;
                if (q_txt_hit && (q_txt_id == 5'd19))
                    hud_rgb = plate_present[1] ? (plate_pressed[1] ? 12'hff6 : 12'h678) : 12'h345;
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd604, 10'd9, 10'd624, 10'd30)) begin
                hud_rgb = plate_present[2] ? (plate_pressed[2] ? 12'h582 : 12'h234) : 12'h123;
                if (q_txt_hit && (q_txt_id == 5'd20))
                    hud_rgb = plate_present[2] ? (plate_pressed[2] ? 12'hff6 : 12'h678) : 12'h345;
            end
        end
    end

    // ---- B.3 独立顶栏丝带 / Boss 血条层（y = 40..55，完全并行）
    reg rib_hit;
    reg [11:0] rib_rgb;
    always @* begin
        rib_hit = 1'b0;
        rib_rgb = 12'h000;
        if (rib_area) begin
            if (hud_boss_mode) begin
                if (in_chamfer_rect(pixel_x, pixel_y, 10'd176, 10'd41, 10'd464, 10'd55)) begin
                    rib_hit = 1'b1;
                    if ((pixel_y == 10'd41) || (pixel_y == 10'd54) || (pixel_x == 10'd176) || (pixel_x == 10'd463))
                        rib_rgb = boss_hit_flash ? 12'hfff : 12'hf62;
                    else
                        rib_rgb = 12'h101;
                    if (q_txt_hit && (q_txt_id == 5'd21))
                        rib_rgb = 12'hfe4;
                    if ((pixel_y >= 10'd44) && (pixel_y < 10'd52)) begin
                        if ((pixel_x >= 10'd244) && (pixel_x < 10'd310))
                            rib_rgb = (boss_hp >= 2'd1) ? (boss_hit_flash ? 12'hfff : ((pixel_y < 10'd47) ? 12'hfa4 : 12'hf32)) : 12'h212;
                        else if ((pixel_x >= 10'd316) && (pixel_x < 10'd382))
                            rib_rgb = (boss_hp >= 2'd2) ? (boss_hit_flash ? 12'hfff : ((pixel_y < 10'd47) ? 12'hfa4 : 12'hf32)) : 12'h212;
                        else if ((pixel_x >= 10'd388) && (pixel_x < 10'd454))
                            rib_rgb = (boss_hp >= 2'd3) ? (boss_hit_flash ? 12'hfff : ((pixel_y < 10'd47) ? 12'hfa4 : 12'hf32)) : 12'h212;
                    end
                end
            end else begin
                if (pixel_y < 10'd54)       begin rib_hit = 1'b1; rib_rgb = 12'h112; end
                else if (pixel_y == 10'd54) begin rib_hit = 1'b1; rib_rgb = 12'h235; end
                else if (dither)            begin rib_hit = 1'b1; rib_rgb = 12'h001; end

                if ((pixel_y >= 10'd45) && (pixel_y < 10'd50)) begin
                    if ((pixel_x >= 10'd12) && (pixel_x < 10'd16))  rib_rgb = (pixel_y == 10'd45) ? 12'hfa7 : 12'hf54;
                    if ((pixel_x >= 10'd70) && (pixel_x < 10'd74))  rib_rgb = (pixel_y == 10'd45) ? 12'haff : 12'h3df;
                    if ((pixel_x >= 10'd128) && (pixel_x < 10'd132)) rib_rgb = (pixel_y == 10'd45) ? 12'hff9 : 12'hfc3;
                end
                if (in_chamfer_rect(pixel_x, pixel_y, 10'd552, 10'd42, 10'd632, 10'd53)) begin
                    if ((pixel_y == 10'd42) || (pixel_y == 10'd52) || (pixel_x == 10'd552) || (pixel_x == 10'd631))
                        rib_rgb = c_accent;
                    else
                        rib_rgb = 12'h123;
                end
                if (q_txt_hit) begin
                    if (q_txt_id == 5'd22) rib_rgb = 12'hfb9;
                    if (q_txt_id == 5'd23) rib_rgb = 12'h9ef;
                    if (q_txt_id == 5'd24) rib_rgb = 12'hfe8;
                    if (q_txt_id == 5'd25) rib_rgb = c_accent;
                    if (q_txt_id == 5'd30) rib_rgb = 12'h9cd;
                    if (q_txt_id == 5'd31) rib_rgb = bgm_muted ? 12'h456 : 12'h7ea;
                    if (q_txt_id == 5'd2)  rib_rgb = is_paused ? 12'hfe4 : 12'h8bc;
                end
                if (bgm_muted && (pixel_y == 10'd47) && (pixel_x >= 10'd247) && (pixel_x < 10'd278))
                    rib_rgb = 12'hf55;
                if ((pixel_x == 10'd184) && (pixel_y >= 10'd44) && (pixel_y < 10'd51))
                    rib_rgb = 12'h346;
            end
        end
    end

    // ---- B.4 独立覆盖层（TITLE / STAGE_INTRO / WIN 卡牌，与游玩场并行）
    reg ov_hit;
    reg [11:0] ov_rgb;
    reg [9:0] o_dx, o_dy, o_rx, o_ry;
    reg trophy_px, ray_br, ray_dm;
    reg [1:0] gem_cs;

    always @* begin
        ov_hit = 1'b0; ov_rgb = 12'h000;
        o_dx = 10'd0; o_dy = 10'd0; o_rx = 10'd0; o_ry = 10'd0;
        trophy_px = 1'b0; ray_br = 1'b0; ray_dm = 1'b0; gem_cs = 2'd0;

        if (is_title) begin
            if (in_chamfer_rect(pixel_x, pixel_y, 10'd152, 10'd56, 10'd488, 10'd138)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd154) || (pixel_x >= 10'd485) || (pixel_y <= 10'd58) || (pixel_y >= 10'd135))
                    ov_rgb = 12'hfe4;
                else if ((pixel_x == 10'd155) || (pixel_x == 10'd484) || (pixel_y == 10'd59) || (pixel_y == 10'd134))
                    ov_rgb = 12'h841;
                else
                    ov_rgb = pixel_y[1] ? 12'h113 : 12'h124;
                // v5.1 标题横幅左右三色星徽 (176,97) & (464,97)
                o_rx = absdiff(pixel_x, (pixel_x < 10'd320) ? 10'd176 : 10'd464);
                o_ry = absdiff(pixel_y, 10'd97);
                if ((o_rx + o_ry) <= 10'd6)
                    ov_rgb = ((o_rx + o_ry) <= 10'd2) ? 12'hfff :
                             ((pixel_y < 10'd96) ? 12'hf43 : ((pixel_x < ((pixel_x < 10'd320) ? 10'd176 : 10'd464)) ? 12'h3ef : 12'hfe3));
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd104, 10'd156, 10'd224, 10'd316)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd105) || (pixel_x >= 10'd222) || (pixel_y <= 10'd157) || (pixel_y >= 10'd314))
                    ov_rgb = 12'hf54;
                else
                    ov_rgb = (pixel_y >= 10'd228) ? 12'h212 : 12'h113;
                // P1 技能微徽章：双跳向上双箭羽 (206..215, 162..171)
                if (in_rect(pixel_x, pixel_y, 10'd206, 10'd162, 10'd215, 10'd171)) begin
                    o_dx = pixel_x - 10'd206; o_dy = pixel_y - 10'd162;
                    if (((o_dy < 10'd5) && (absdiff(o_dx, 10'd4) == o_dy)) ||
                        ((o_dy >= 10'd4) && (absdiff(o_dx, 10'd4) == (o_dy - 10'd4))))
                        ov_rgb = (o_dy < 10'd4) ? 12'hff6 : 12'hf84;
                end
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd260, 10'd156, 10'd380, 10'd316)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd261) || (pixel_x >= 10'd378) || (pixel_y <= 10'd157) || (pixel_y >= 10'd314))
                    ov_rgb = 12'h3df;
                else
                    ov_rgb = (pixel_y >= 10'd228) ? 12'h123 : 12'h113;
                // P2 技能微徽章：青色相位翼 + EMP 脉冲核 (362..371, 162..171)
                if (in_rect(pixel_x, pixel_y, 10'd362, 10'd162, 10'd371, 10'd171)) begin
                    o_dx = pixel_x - 10'd362; o_dy = pixel_y - 10'd162;
                    o_rx = absdiff(o_dx, 10'd4); o_ry = absdiff(o_dy, 10'd4);
                    if ((o_rx + o_ry) <= 10'd1)
                        ov_rgb = 12'hfff;
                    else if ((o_rx + o_ry) == 10'd4)
                        ov_rgb = 12'h4ff;
                    else if ((o_dy == 10'd3) || (o_dy == 10'd4))
                        ov_rgb = 12'h7ef;
                end
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd416, 10'd156, 10'd536, 10'd316)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd417) || (pixel_x >= 10'd534) || (pixel_y <= 10'd157) || (pixel_y >= 10'd314))
                    ov_rgb = 12'hfc3;
                else
                    ov_rgb = (pixel_y >= 10'd228) ? 12'h221 : 12'h113;
                // P3 技能微徽章：黄金泰坦护盾徽 (518..527, 162..171)
                if (in_rect(pixel_x, pixel_y, 10'd518, 10'd162, 10'd527, 10'd171)) begin
                    o_dx = pixel_x - 10'd518; o_dy = pixel_y - 10'd162;
                    o_rx = absdiff(o_dx, 10'd4);
                    if ((o_dy == 10'd0 && o_rx <= 10'd3) ||
                        (o_dy >= 10'd1 && o_dy <= 10'd4 && o_rx == 10'd4) ||
                        (o_dy >= 10'd5 && o_rx + o_dy == 10'd8))
                        ov_rgb = 12'hff9;
                    else if ((o_dy >= 10'd1 && o_dy <= 10'd4 && o_rx < 10'd4) ||
                             (o_dy >= 10'd5 && o_rx + o_dy < 10'd8))
                        ov_rgb = (o_dx == 10'd4 || o_dy == 10'd3) ? 12'hfff : 12'hd92;
                end
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd180, 10'd362, 10'd460, 10'd400)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd181) || (pixel_x >= 10'd458) || (pixel_y <= 10'd363) || (pixel_y >= 10'd398))
                    ov_rgb = anim_frame[4] ? 12'hfe4 : 12'h58a;
                else
                    ov_rgb = 12'h124;
            end

            if (q_port_hit) begin ov_hit = 1'b1; ov_rgb = q_port_rgb; end
            if (q_txt_shad) begin ov_hit = 1'b1; ov_rgb = 12'h411; end
            if (q_txt_hit) begin
                ov_hit = 1'b1;
                case (q_txt_id)
                    5'd1:  ov_rgb = (((pixel_x + pixel_y - {anim_frame, 2'b00}) & 10'd127) < 10'd8) ? 12'hfff :
                                    ((pixel_y < 10'd86) ? 12'hfe5 : 12'hf93);
                    5'd2:  ov_rgb = rainbow_rgb(anim_frame[4:2] + pixel_x[5:3]);
                    5'd3:  ov_rgb = 12'hfa7;
                    5'd4:  ov_rgb = 12'haff;
                    5'd5:  ov_rgb = 12'hff9;
                    5'd6:  ov_rgb = 12'hff6;
                    5'd7:  ov_rgb = 12'h7ff;
                    5'd8:  ov_rgb = 12'hfe4;
                    5'd9:  ov_rgb = 12'h9bc;
                    5'd10: ov_rgb = anim_frame[4] ? 12'hfff : 12'hfe5;
                    5'd30: ov_rgb = 12'habc;
                    5'd31: ov_rgb = 12'h7cd;
                    default: ov_rgb = 12'h89b;
                endcase
            end
        end else if (is_intro && !hud_area) begin
            if (in_chamfer_rect(pixel_x, pixel_y, 10'd148, 10'd158, 10'd492, 10'd310)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd150) || (pixel_x >= 10'd489) || (pixel_y <= 10'd160) || (pixel_y >= 10'd307))
                    ov_rgb = c_accent;
                else if ((pixel_x <= 10'd152) || (pixel_x >= 10'd487) || (pixel_y <= 10'd162) || (pixel_y >= 10'd305))
                    ov_rgb = 12'h346;
                else
                    ov_rgb = pixel_y[1] ? 12'h113 : 12'h124;

                if ((pixel_y == 10'd244) && (pixel_x >= 10'd192) && (pixel_x < 10'd448))
                    ov_rgb = 12'h358;
                if (q_txt_shad)
                    ov_rgb = 12'h411;
                if (q_txt_hit) begin
                    if (q_txt_id == 5'd26)      ov_rgb = (pixel_y < 10'd192) ? 12'hfff : c_accent;
                    else if (q_txt_id == 5'd27) ov_rgb = 12'hfe4;
                    else if (q_txt_id == 5'd28) ov_rgb = 12'h8ef;
                    else if (q_txt_id == 5'd29) ov_rgb = anim_frame[3] ? 12'hfff : 12'h9ab;
                end
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd154, 10'd164, 10'd498, 10'd316)) begin
                ov_hit = 1'b1; ov_rgb = 12'h001;
            end
        end else if (is_paused && !hud_area) begin
            if (in_chamfer_rect(pixel_x, pixel_y, 10'd196, 10'd186, 10'd444, 10'd278)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd198) || (pixel_x >= 10'd441) || (pixel_y <= 10'd188) || (pixel_y >= 10'd275))
                    ov_rgb = anim_frame[4] ? 12'hfe4 : 12'h4ff;
                else if ((pixel_x == 10'd199) || (pixel_x == 10'd440) || (pixel_y == 10'd189) || (pixel_y == 10'd274))
                    ov_rgb = 12'h346;
                else
                    ov_rgb = pixel_y[1] ? 12'h113 : 12'h124;
                if ((pixel_y == 10'd238) && (pixel_x >= 10'd220) && (pixel_x < 10'd420))
                    ov_rgb = 12'h358;
                if (q_txt_shad)
                    ov_rgb = 12'h411;
                if (q_txt_hit) begin
                    if (q_txt_id == 5'd26)      ov_rgb = (pixel_y < 10'd216) ? 12'hfff : 12'hfe4;
                    else if (q_txt_id == 5'd27) ov_rgb = 12'h5ff;
                    else if (q_txt_id == 5'd28) ov_rgb = 12'hfa7;
                end
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd202, 10'd192, 10'd450, 10'd284)) begin
                ov_hit = 1'b1; ov_rgb = 12'h001;
            end
        end else if (is_win && !hud_area) begin
            ray_br = anim_frame[5] ? q_ray[1] : q_ray[0];
            ray_dm = anim_frame[5] ? q_ray[0] : q_ray[1];
            if (ray_br && dither)                                     begin ov_hit = 1'b1; ov_rgb = 12'h653; end
            else if (ray_dm && bayer_on(3'd1, pixel_x[0], pixel_y[0])) begin ov_hit = 1'b1; ov_rgb = 12'h432; end
            if (q_conf_hit)                                           begin ov_hit = 1'b1; ov_rgb = q_conf_rgb; end

            if (in_chamfer_rect(pixel_x, pixel_y, 10'd120, 10'd84, 10'd520, 10'd384)) begin
                ov_hit = 1'b1;
                if ((pixel_x <= 10'd122) || (pixel_x >= 10'd517) || (pixel_y <= 10'd86) || (pixel_y >= 10'd381))
                    ov_rgb = 12'hfe4;
                else if ((pixel_x <= 10'd125) || (pixel_x >= 10'd514) || (pixel_y <= 10'd89) || (pixel_y >= 10'd378))
                    ov_rgb = 12'hb62;
                else if ((pixel_x == 10'd126) || (pixel_x == 10'd513) || (pixel_y == 10'd90) || (pixel_y == 10'd377))
                    ov_rgb = 12'h358;
                else if (pixel_y < 10'd120)
                    ov_rgb = pixel_y[1] ? 12'h124 : 12'h135;
                else
                    ov_rgb = pixel_y[1] ? 12'h113 : 12'h124;

                o_rx = absdiff(pixel_x, (pixel_x < 10'd320) ? 10'd135 : 10'd504);
                o_ry = absdiff(pixel_y, (pixel_y < 10'd234) ? 10'd99  : 10'd368);
                if ((o_rx + o_ry) <= 10'd3) begin
                    if ((o_rx + o_ry) == 10'd3)      ov_rgb = 12'h112;
                    else if ((o_rx + o_ry) == 10'd0) ov_rgb = 12'hfff;
                    else                             ov_rgb = (pixel_x < 10'd320) ? ((pixel_y < 10'd234) ? 12'hf54 : 12'hfc3)
                                                                                  : ((pixel_y < 10'd234) ? 12'h3df : 12'h4e8);
                end

                if (in_rect(pixel_x, pixel_y, 10'd306, 10'd96, 10'd334, 10'd114)) begin
                    o_dx = pixel_x - 10'd306;
                    o_dy = pixel_y - 10'd96;
                    trophy_px = (o_dy >= 10'd12) ||
                                ((o_dy >= 10'd6) && ((o_dx < 10'd6) || ((o_dx >= 10'd11) && (o_dx < 10'd17)) || (o_dx >= 10'd22))) ||
                                ((o_dy < 10'd6)  && ((o_dx < 10'd4) || ((o_dx >= 10'd12) && (o_dx < 10'd16)) || (o_dx >= 10'd24)));
                    if (trophy_px) begin
                        ov_rgb = (o_dy >= 10'd16) ? 12'hd82 : ((o_dx < 10'd2) ? 12'hffa : 12'hfe4);
                        if ((o_dy >= 10'd13) && (o_dy <= 10'd14)) begin
                            if ((o_dx == 10'd5)  || (o_dx == 10'd6))  ov_rgb = 12'hf54;
                            if ((o_dx == 10'd13) || (o_dx == 10'd14)) ov_rgb = 12'h3df;
                            if ((o_dx == 10'd21) || (o_dx == 10'd22)) ov_rgb = 12'hfc3;
                        end
                    end
                end
                gem_cs = cross_star(pixel_x, pixel_y, 10'd294, 10'd101, anim_frame[4]) |
                         cross_star(pixel_x, pixel_y, 10'd346, 10'd101, !anim_frame[4]);
                if (gem_cs == 2'd3)      ov_rgb = 12'hfff;
                else if (gem_cs != 2'd0) ov_rgb = 12'hfe8;

                if (q_txt_shad)
                    ov_rgb = 12'h521;
                if (q_txt_hit && (q_txt_id == 5'd26)) begin
                    if (((pixel_x + pixel_y - {anim_frame, 2'b00}) & 10'd127) < 10'd8)
                        ov_rgb = 12'hfff;
                    else
                        ov_rgb = (pixel_y < 10'd134) ? 12'hfe5 : 12'hfb4;
                end

                if (q_wstar_code != 2'd0) begin
                    if (q_wstar_lit)
                        ov_rgb = (q_wstar_code == 2'd3) ? 12'hfff : ((q_wstar_code == 2'd2) ? 12'hfe4 : 12'h951);
                    else
                        ov_rgb = (q_wstar_code == 2'd1) ? 12'h112 : 12'h234;
                end

                if (in_chamfer_rect(pixel_x, pixel_y, 10'd172, 10'd190, 10'd240, 10'd268) ||
                    in_chamfer_rect(pixel_x, pixel_y, 10'd286, 10'd190, 10'd354, 10'd268) ||
                    in_chamfer_rect(pixel_x, pixel_y, 10'd400, 10'd190, 10'd468, 10'd268)) begin
                    if ((pixel_y == 10'd190) || (pixel_y == 10'd267) ||
                        (pixel_x == 10'd172) || (pixel_x == 10'd239) ||
                        (pixel_x == 10'd286) || (pixel_x == 10'd353) ||
                        (pixel_x == 10'd400) || (pixel_x == 10'd467))
                        ov_rgb = 12'h68b;
                    else if (pixel_y >= 10'd246)
                        ov_rgb = 12'h135;
                    else
                        ov_rgb = 12'h124;

                    if (q_port_hit)                         ov_rgb = q_port_rgb;
                    if (q_txt_hit && (q_txt_id == 5'd3))    ov_rgb = 12'hfa7;
                    if (q_txt_hit && (q_txt_id == 5'd4))    ov_rgb = 12'haff;
                    if (q_txt_hit && (q_txt_id == 5'd5))    ov_rgb = 12'hff9;
                end

                if (in_chamfer_rect(pixel_x, pixel_y, 10'd142, 10'd276, 10'd498, 10'd328)) begin
                    if ((pixel_y == 10'd276) || (pixel_y == 10'd327) || (pixel_x == 10'd142) || (pixel_x == 10'd497))
                        ov_rgb = 12'h358;
                    else if ((pixel_x == 10'd252) || (pixel_x == 10'd378))
                        ov_rgb = 12'h235;
                    else
                        ov_rgb = 12'h112;
                    if (q_txt_hit && (q_txt_id == 5'd27)) ov_rgb = 12'h7ef;
                    if (q_txt_hit && (q_txt_id == 5'd28)) ov_rgb = 12'hfe5;
                end

                if (q_txt_hit && (q_txt_id == 5'd29))
                    ov_rgb = anim_frame[4] ? 12'hdef : 12'h679;
            end else if (in_chamfer_rect(pixel_x, pixel_y, 10'd126, 10'd90, 10'd526, 10'd390)) begin
                ov_hit = 1'b1; ov_rgb = 12'h001;
            end
        end
    end

    // ---- B.5 顶层 4 选 1 终级合成（含暂停压暗与 OVERDRIVE/Boss 破防微闪白）
    wire [11:0] play_out_rgb = (flash_white && is_play)
                             ? {1'b1, play_rgb[11:9], 1'b1, play_rgb[7:5], 1'b1, play_rgb[3:1]}
                             : play_rgb;
    always @* begin
        if (!active_video)
            rgb = 12'h000;
        else if (hud_area)
            rgb = hud_rgb;
        else if (ov_hit)
            rgb = ov_rgb;
        else if (rib_hit && is_play && !is_paused)
            rgb = rib_rgb;
        else if (rib_hit && (is_intro || is_win || is_paused))
            rgb = dim_half(rib_rgb);
        else if (is_intro || is_win || is_paused)
            rgb = dim_half(play_rgb);
        else
            rgb = play_out_rgb;
    end
endmodule

`default_nettype wire
