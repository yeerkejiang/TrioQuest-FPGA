// 4-channel NES-inspired chiptune synthesizer with 2nd-order Candy CIFB Delta-Sigma DAC (v5.0 OVERDRIVE).
// Channels: 1) Variable-duty Pulse BGM lead, 2) 4-bit Triangle BGM bass (+ optional core hold hum),
//           3) Hardware-sweep Pulse SFX,     4) 15-bit LFSR Noise (SFX + Boss percussion + 1-LSB TPDF dither).
// Upgrades over v4.1:
//   - 16-bit event_pulse adding VOLLEY (combo-scaled pentatonic rise), BUMPER, SOCKET, OVERDRIVE fanfare.
//   - True pop-free AUD_SD (held high after reset, idling at exact 50% duty cycle with symmetric dither).
//   - 2nd-order noise-shaping Delta-Sigma DAC (NTF = (1 - z^-1)^2) suppressing low-level idle tones.
//   - vol_half input (SW[4]) for headphone-safe -6 dB attenuation.
// Zero DSP, zero BRAM, open-drain AUD_PWM for Nexys A7 4th-order Sallen-Key LPF.
`timescale 1ns / 1ps
`default_nettype none

module pwm_audio (
    input wire        clk, reset, frame_tick,
    input wire [15:0] event_pulse,
    input wire [3:0]  core_combo,
    input wire        core_holding,
    input wire        vol_half,
    input wire        bgm_play,
    input wire        bgm_boss,
    input wire [1:0]  boss_hp,
    output wire       pwm_low,
    output wire       amp_enable
);
    // Ascending priority SFX IDs (higher ID wins on same cycle or interrupts lower SFX).
    localparam [4:0]
        SFX_NONE      = 5'd0,
        SFX_JUMP      = 5'd1,
        SFX_DJUMP     = 5'd2,
        SFX_SPRING    = 5'd3,
        SFX_EMP       = 5'd4,
        SFX_STAR      = 5'd5,
        SFX_DOOR      = 5'd6,
        SFX_CRACK     = 5'd7,
        SFX_SHIELD    = 5'd8,
        SFX_VOLLEY    = 5'd9,
        SFX_BUMPER    = 5'd10,
        SFX_SOCKET    = 5'd11,
        SFX_OVERDRIVE = 5'd12,
        SFX_BOSS      = 5'd13,
        SFX_DEATH     = 5'd14,
        SFX_WIN       = 5'd15,
        SFX_WARP      = 5'd16;

    // 14-bit dividers for 8-tick Pulse lead (f = 3,150,000 / div)
    // and identically 32-tick Triangle bass two octaves lower (f = 787,500 / div).
    localparam [13:0]
        N_RST = 14'd0,
        N_G4  = 14'd8036, N_A4  = 14'd7159, N_BB4 = 14'd6757, N_B4  = 14'd6378,
        N_C5  = 14'd6020, N_D5  = 14'd5363, N_E5  = 14'd4778, N_F5  = 14'd4510,
        N_G5  = 14'd4018, N_A5  = 14'd3580, N_BB5 = 14'd3379, N_B5  = 14'd3189,
        N_C6  = 14'd3010, N_D6  = 14'd2682, N_E6  = 14'd2389, N_G6  = 14'd2009,
        N_GS6 = 14'd1896, N_A6  = 14'd1790, N_B6  = 14'd1595, N_C7  = 14'd1505;

    // Combo-indexed bright pentatonic volley base pitch (C5 -> D5 -> E5 -> G5 -> A5 -> C6 -> D6 -> E6)
    function [13:0] combo_start_div;
        input [3:0] cmb;
        begin
            case (cmb)
                4'd0, 4'd1: combo_start_div = N_C5;
                4'd2:       combo_start_div = N_D5;
                4'd3:       combo_start_div = N_E5;
                4'd4:       combo_start_div = N_G5;
                4'd5:       combo_start_div = N_A5;
                4'd6:       combo_start_div = N_C6;
                4'd7:       combo_start_div = N_D6;
                default:    combo_start_div = N_E6;
            endcase
        end
    endfunction

    // ------------------------------------------------------------------
    // 1) SFX priority encoder, hardware frequency sweep & envelope
    // ------------------------------------------------------------------
    reg [4:0]  sfx, sfx_req;
    reg [5:0]  sfx_age, sfx_dur;
    reg [13:0] sfx_div;
    reg [13:0] sfx_cnt;
    reg [2:0]  sfx_phase;
    reg [1:0]  sfx_duty;      // 0=12.5%, 1=25%, 2=50%
    reg [1:0]  sfx_vol;       // 0=off, 1=quarter, 2=half, 3=full
    reg [1:0]  noise_vol;     // 0=off, 1=quarter, 2=half, 3=full
    reg [11:0] noise_div;
    reg [3:0]  latched_combo;

    always @* begin
        // Major campaign events (WARP/WIN/DEATH/BOSS) stay above mid-tier core SFX;
        // OVERDRIVE/SOCKET/BUMPER/VOLLEY outrank small jump/step sounds for punchy relay feel.
        if (event_pulse[11])      sfx_req = SFX_WARP;
        else if (event_pulse[10]) sfx_req = SFX_WIN;
        else if (event_pulse[9])  sfx_req = SFX_DEATH;
        else if (event_pulse[8])  sfx_req = SFX_BOSS;
        else if (event_pulse[15]) sfx_req = SFX_OVERDRIVE;
        else if (event_pulse[14]) sfx_req = SFX_SOCKET;
        else if (event_pulse[13]) sfx_req = SFX_BUMPER;
        else if (event_pulse[12]) sfx_req = SFX_VOLLEY;
        else if (event_pulse[7])  sfx_req = SFX_SHIELD;
        else if (event_pulse[6])  sfx_req = SFX_CRACK;
        else if (event_pulse[5])  sfx_req = SFX_DOOR;
        else if (event_pulse[4])  sfx_req = SFX_STAR;
        else if (event_pulse[3])  sfx_req = SFX_EMP;
        else if (event_pulse[2])  sfx_req = SFX_SPRING;
        else if (event_pulse[1])  sfx_req = SFX_DJUMP;
        else if (event_pulse[0])  sfx_req = SFX_JUMP;
        else                      sfx_req = SFX_NONE;

        sfx_dur   = 6'd0;
        sfx_duty  = 2'd1;
        sfx_vol   = 2'd0;
        noise_vol = 2'd0;
        noise_div = 12'd400;
        case (sfx)
            SFX_JUMP: begin
                sfx_dur  = 6'd6;
                sfx_duty = 2'd1;
                sfx_vol  = (sfx_age < 6'd4) ? 2'd3 : 2'd2;
            end
            SFX_DJUMP: begin
                sfx_dur  = 6'd8;
                sfx_duty = 2'd0;
                sfx_vol  = (sfx_age < 6'd5) ? 2'd3 : 2'd1;
            end
            SFX_SPRING: begin
                sfx_dur  = 6'd12;
                sfx_duty = 2'd1;
                sfx_vol  = (sfx_age < 6'd8) ? 2'd3 : 2'd2;
            end
            SFX_EMP: begin
                sfx_dur   = 6'd9;
                sfx_duty  = 2'd0;
                sfx_vol   = (sfx_age < 6'd6) ? 2'd2 : 2'd1;
                noise_vol = (sfx_age < 6'd4) ? 2'd1 : 2'd0;
                noise_div = 12'd160;
            end
            SFX_STAR: begin
                sfx_dur  = 6'd13;
                sfx_duty = 2'd1;
                sfx_vol  = (sfx_age < 6'd9) ? 2'd3 : ((sfx_age < 6'd11) ? 2'd2 : 2'd1);
            end
            SFX_DOOR: begin
                sfx_dur  = 6'd14;
                sfx_duty = 2'd2;
                sfx_vol  = (sfx_age < 6'd10) ? 2'd3 : 2'd1;
            end
            SFX_CRACK: begin
                sfx_dur   = 6'd14;
                sfx_duty  = 2'd2;
                sfx_vol   = (sfx_age < 6'd5) ? 2'd2 : 2'd0;
                noise_vol = (sfx_age < 6'd5) ? 2'd3 : ((sfx_age < 6'd10) ? 2'd2 : 2'd1);
                noise_div = 12'd900 + {sfx_age[3:0], 6'd0};
            end
            SFX_SHIELD: begin
                sfx_dur   = 6'd14;
                sfx_duty  = sfx_age[0] ? 2'd0 : 2'd1;
                sfx_vol   = (sfx_age < 6'd5) ? 2'd3 : ((sfx_age < 6'd10) ? 2'd2 : 2'd1);
                noise_vol = (sfx_age < 6'd3) ? 2'd2 : 2'd0;
                noise_div = 12'd120;
            end
            SFX_VOLLEY: begin
                sfx_dur   = 6'd11;
                sfx_duty  = (latched_combo >= 4'd4) ? 2'd0 : 2'd1;
                sfx_vol   = (sfx_age < 6'd6) ? 2'd3 : ((sfx_age < 6'd9) ? 2'd2 : 2'd1);
                noise_vol = (sfx_age < 6'd2) ? 2'd2 : 2'd0;
                noise_div = 12'd200;
            end
            SFX_BUMPER: begin
                sfx_dur   = 6'd12;
                sfx_duty  = sfx_age[0] ? 2'd2 : 2'd1;
                sfx_vol   = (sfx_age < 6'd7) ? 2'd3 : ((sfx_age < 6'd10) ? 2'd2 : 2'd1);
                noise_vol = (sfx_age < 6'd2) ? 2'd1 : 2'd0;
                noise_div = 12'd140;
            end
            SFX_SOCKET: begin
                sfx_dur   = 6'd24;
                sfx_duty  = 2'd1;
                sfx_vol   = (sfx_age < 6'd16) ? 2'd3 : ((sfx_age < 6'd21) ? 2'd2 : 2'd1);
                noise_vol = (sfx_age < 6'd4) ? 2'd1 : 2'd0;
                noise_div = 12'd110;
            end
            SFX_OVERDRIVE: begin
                // Electric rising chord arpeggio + brief shimmer burst
                sfx_dur   = 6'd26;
                sfx_duty  = sfx_age[0] ? 2'd0 : 2'd1;
                sfx_vol   = (sfx_age < 6'd18) ? 2'd3 : ((sfx_age < 6'd23) ? 2'd2 : 2'd1);
                noise_vol = (sfx_age < 6'd7) ? 2'd2 : ((sfx_age < 6'd12) ? 2'd1 : 2'd0);
                noise_div = 12'd96 + {5'd0, sfx_age[4:0], 2'b00};
            end
            SFX_BOSS: begin
                sfx_dur   = 6'd22;
                sfx_duty  = 2'd2;
                sfx_vol   = (sfx_age < 6'd14) ? 2'd3 : 2'd1;
                noise_vol = (sfx_age < 6'd8) ? 2'd3 : ((sfx_age < 6'd16) ? 2'd2 : 2'd1);
                noise_div = 12'd1100 + {sfx_age[4:0], 5'd0};
            end
            SFX_DEATH: begin
                sfx_dur   = 6'd18;
                sfx_duty  = 2'd2;
                sfx_vol   = (sfx_age < 6'd14) ? 2'd3 : 2'd1;
                noise_vol = (sfx_age < 6'd4) ? 2'd2 : 2'd0;
                noise_div = 12'd650;
            end
            SFX_WIN: begin
                sfx_dur  = 6'd56;
                sfx_duty = 2'd1;
                sfx_vol  = (sfx_age < 6'd46) ? 2'd3 : ((sfx_age < 6'd52) ? 2'd2 : 2'd1);
            end
            SFX_WARP: begin
                sfx_dur   = 6'd48;
                sfx_duty  = (sfx_age >= 6'd38) ? 2'd1 : (sfx_age[1] ? 2'd0 : 2'd1);
                sfx_vol   = (sfx_age < 6'd42) ? 2'd3 : ((sfx_age < 6'd46) ? 2'd2 : 2'd1);
                noise_vol = ((sfx_age >= 6'd10) && (sfx_age < 6'd38)) ? 2'd1 : 2'd0;
                noise_div = 12'd320 - {4'd0, sfx_age[5:0], 2'b00};
            end
            default: ;
        endcase
    end

    // Initial SFX divider lookup
    function [13:0] sfx_start_div;
        input [4:0] id;
        input [3:0] cmb;
        begin
            case (id)
                SFX_JUMP:      sfx_start_div = 14'd8400; // ~375 Hz rising
                SFX_DJUMP:     sfx_start_div = N_C5;     // C5 -> high boost
                SFX_SPRING:    sfx_start_div = 14'd11800;// deep boing -> high
                SFX_EMP:       sfx_start_div = 14'd2600; // sci-fi cyan zap
                SFX_STAR:      sfx_start_div = N_E6;     // E6 -> G#6 -> B6
                SFX_DOOR:      sfx_start_div = N_C5;     // C5 -> G5
                SFX_CRACK:     sfx_start_div = 14'd13500;// heavy thud
                SFX_SHIELD:    sfx_start_div = N_B5;     // metallic clang
                SFX_VOLLEY:    sfx_start_div = combo_start_div(cmb);
                SFX_BUMPER:    sfx_start_div = N_G5;     // pinball bright ping
                SFX_SOCKET:    sfx_start_div = N_C5;     // C5->E5->G5->C6 lock chord
                SFX_OVERDRIVE: sfx_start_div = N_C5;     // turbo rising neon arpeggio -> C7
                SFX_BOSS:      sfx_start_div = 14'd14500;// low boss boom
                SFX_DEATH:     sfx_start_div = N_E5;     // 4-step fall
                SFX_WIN:       sfx_start_div = N_C5;     // 6-note fanfare
                SFX_WARP:      sfx_start_div = 14'd13800;// 3-stage quantum suction
                default:       sfx_start_div = 14'd4000;
            endcase
        end
    endfunction

    wire sfx_accept = (sfx_req != SFX_NONE) &&
                      ((sfx_req >= sfx) || ((sfx == SFX_WARP) && (sfx_req == SFX_WIN)));

    always @(posedge clk) begin
        if (reset) begin
            sfx <= SFX_NONE;
            sfx_age <= 0;
            sfx_div <= 14'd4000;
            sfx_cnt <= 0;
            sfx_phase <= 0;
            latched_combo <= 4'd0;
        end else if (sfx_accept) begin
            sfx <= sfx_req;
            sfx_age <= 0;
            sfx_div <= sfx_start_div(sfx_req, core_combo);
            sfx_cnt <= 0;
            sfx_phase <= 0;
            latched_combo <= core_combo;
        end else if (sfx != SFX_NONE) begin
            if (frame_tick) begin
                if (sfx_age + 1'b1 >= sfx_dur) begin
                    sfx <= SFX_NONE;
                    sfx_age <= 0;
                end else begin
                    sfx_age <= sfx_age + 1'b1;
                    case (sfx)
                        SFX_JUMP:   if (sfx_div > 14'd3600) sfx_div <= sfx_div - {4'd0, sfx_div[13:4]};
                        SFX_DJUMP:  if (sfx_div > 14'd2200) sfx_div <= sfx_div - {3'd0, sfx_div[13:3]};
                        SFX_SPRING: if (sfx_div > 14'd2400) sfx_div <= sfx_div - {3'd0, sfx_div[13:3]};
                        SFX_EMP:    sfx_div <= sfx_age[0] ? 14'd2200 : 14'd3100;
                        SFX_STAR: begin
                            if (sfx_age == 6'd3)      sfx_div <= N_GS6;
                            else if (sfx_age == 6'd7) sfx_div <= N_B6;
                        end
                        SFX_DOOR: begin
                            if (sfx_age == 6'd5)      sfx_div <= N_G5;
                        end
                        SFX_CRACK:  if (sfx_div < 14'd15500) sfx_div <= sfx_div + 14'd450;
                        SFX_SHIELD: begin
                            if (sfx_age == 6'd2)      sfx_div <= N_E6;
                            else if (sfx_age == 6'd6) sfx_div <= N_B5;
                            else if (sfx_age == 6'd10) sfx_div <= N_E6;
                        end
                        SFX_VOLLEY: begin
                            // Crisp upward harmonic pop proportional to current combo
                            if (sfx_age < 6'd4 && sfx_div > 14'd1600)
                                sfx_div <= sfx_div - {3'd0, sfx_div[13:3]};
                            else if (sfx_age == 6'd4)
                                sfx_div <= combo_start_div(latched_combo) >> 1; // Octave sparkle
                        end
                        SFX_BUMPER: begin
                            case (sfx_age[1:0])
                                2'd0: sfx_div <= N_D6;
                                2'd1: sfx_div <= N_G6;
                                2'd2: sfx_div <= N_B5;
                                default: sfx_div <= N_G6;
                            endcase
                        end
                        SFX_SOCKET: begin
                            if (sfx_age == 6'd4)       sfx_div <= N_E5;
                            else if (sfx_age == 6'd8)  sfx_div <= N_G5;
                            else if (sfx_age == 6'd12) sfx_div <= N_C6;
                            else if (sfx_age == 6'd16) sfx_div <= N_E6;
                            else if (sfx_age == 6'd20) sfx_div <= N_G6;
                        end
                        SFX_OVERDRIVE: begin
                            case (sfx_age[3:1])
                                3'd0: sfx_div <= N_C5;
                                3'd1: sfx_div <= N_E5;
                                3'd2: sfx_div <= N_G5;
                                3'd3: sfx_div <= N_C6;
                                3'd4: sfx_div <= N_E6;
                                3'd5: sfx_div <= N_G6;
                                3'd6: sfx_div <= N_A6;
                                default: sfx_div <= sfx_age[0] ? N_C7 : N_G6;
                            endcase
                        end
                        SFX_BOSS:   sfx_div <= sfx_age[1] ? 14'd15200 : 14'd11400;
                        SFX_DEATH: begin
                            if (sfx_age == 6'd3)       sfx_div <= N_D5;
                            else if (sfx_age == 6'd7)  sfx_div <= N_C5;
                            else if (sfx_age == 6'd11) sfx_div <= N_A4;
                            else if (sfx_age >= 6'd12 && sfx_div < 14'd14000) sfx_div <= sfx_div + 14'd500;
                        end
                        SFX_WIN: begin
                            if (sfx_age == 6'd7)       sfx_div <= N_E5;
                            else if (sfx_age == 6'd14) sfx_div <= N_G5;
                            else if (sfx_age == 6'd21) sfx_div <= N_C6;
                            else if (sfx_age == 6'd29) sfx_div <= N_G5;
                            else if (sfx_age == 6'd35) sfx_div <= N_C6;
                        end
                        SFX_WARP: begin
                            if (sfx_age < 6'd10)
                                sfx_div <= sfx_age[0] ? 14'd13800 : 14'd12200;
                            else if (sfx_age < 6'd37) begin
                                if (sfx_div > 14'd1500)
                                    sfx_div <= sfx_div - {4'd0, sfx_div[13:4]} - 14'd90;
                            end else if (sfx_age == 6'd37)
                                sfx_div <= N_B6;
                        end
                        default: ;
                    endcase
                end
            end
            if (sfx_cnt >= sfx_div) begin
                sfx_cnt <= 0;
                sfx_phase <= sfx_phase + 3'd1;
            end else
                sfx_cnt <= sfx_cnt + 1'b1;
        end
    end

    // ------------------------------------------------------------------
    // 2) Dual-theme BGM sequencer (Pulse lead + 4-bit Triangle bass)
    // ------------------------------------------------------------------
    reg [4:0]  bgm_step;
    reg [3:0]  bgm_tick;
    reg [13:0] lead_cnt, bass_cnt;
    reg [2:0]  lead_phase;
    reg [4:0]  bass_phase;

    wire bgm_active = bgm_play && (sfx != SFX_WIN) && (sfx != SFX_WARP);
    wire [3:0] step_len = bgm_boss ? ((boss_hp == 2'd1) ? 4'd6 : ((boss_hp == 2'd2) ? 4'd7 : 4'd8))
                                   : 4'd9;

    reg [13:0] lead_div, bass_div;
    always @* begin
        lead_div = N_RST;
        bass_div = N_RST;
        if (bgm_boss) begin
            // 16-step tense D-minor / Phrygian Boss Battle loop
            case (bgm_step[3:0])
                4'd0:    begin lead_div = N_D5;  bass_div = N_D5;  end
                4'd1:    begin lead_div = N_F5;  bass_div = N_D6;  end
                4'd2:    begin lead_div = N_E5;  bass_div = N_D5;  end
                4'd3:    begin lead_div = N_D5;  bass_div = N_D6;  end
                4'd4:    begin lead_div = N_BB4; bass_div = N_BB4; end
                4'd5:    begin lead_div = N_D5;  bass_div = N_BB5; end
                4'd6:    begin lead_div = N_C5;  bass_div = N_BB4; end
                4'd7:    begin lead_div = N_BB4; bass_div = N_BB5; end
                4'd8:    begin lead_div = N_A4;  bass_div = N_A4;  end
                4'd9:    begin lead_div = N_C5;  bass_div = N_A5;  end
                4'd10:   begin lead_div = N_D5;  bass_div = N_A4;  end
                4'd11:   begin lead_div = N_F5;  bass_div = N_A5;  end
                4'd12:   begin lead_div = N_E5;  bass_div = N_G4;  end
                4'd13:   begin lead_div = N_D5;  bass_div = N_A4;  end
                4'd14:   begin lead_div = N_C5;  bass_div = N_C5;  end
                default: begin lead_div = N_A4;  bass_div = N_A4;  end
            endcase
        end else begin
            // 32-step upbeat C-major / A-minor retro adventure loop
            case (bgm_step)
                5'd0:    begin lead_div = N_E5;  bass_div = N_C5; end
                5'd1:    begin lead_div = N_RST; bass_div = N_C5; end
                5'd2:    begin lead_div = N_G5;  bass_div = N_G5; end
                5'd3:    begin lead_div = N_C6;  bass_div = N_G5; end
                5'd4:    begin lead_div = N_RST; bass_div = N_C5; end
                5'd5:    begin lead_div = N_B5;  bass_div = N_E5; end
                5'd6:    begin lead_div = N_A5;  bass_div = N_G5; end
                5'd7:    begin lead_div = N_G5;  bass_div = N_G5; end
                5'd8:    begin lead_div = N_A5;  bass_div = N_F5; end
                5'd9:    begin lead_div = N_RST; bass_div = N_F5; end
                5'd10:   begin lead_div = N_F5;  bass_div = N_C6; end
                5'd11:   begin lead_div = N_A5;  bass_div = N_A5; end
                5'd12:   begin lead_div = N_G5;  bass_div = N_G5; end
                5'd13:   begin lead_div = N_RST; bass_div = N_G5; end
                5'd14:   begin lead_div = N_E5;  bass_div = N_D5; end
                5'd15:   begin lead_div = N_RST; bass_div = N_G4; end
                5'd16:   begin lead_div = N_E5;  bass_div = N_A4; end
                5'd17:   begin lead_div = N_G5;  bass_div = N_A4; end
                5'd18:   begin lead_div = N_A5;  bass_div = N_E5; end
                5'd19:   begin lead_div = N_C6;  bass_div = N_E5; end
                5'd20:   begin lead_div = N_B5;  bass_div = N_F5; end
                5'd21:   begin lead_div = N_A5;  bass_div = N_F5; end
                5'd22:   begin lead_div = N_G5;  bass_div = N_C6; end
                5'd23:   begin lead_div = N_E5;  bass_div = N_A5; end
                5'd24:   begin lead_div = N_F5;  bass_div = N_D5; end
                5'd25:   begin lead_div = N_RST; bass_div = N_D5; end
                5'd26:   begin lead_div = N_D5;  bass_div = N_A5; end
                5'd27:   begin lead_div = N_F5;  bass_div = N_F5; end
                5'd28:   begin lead_div = N_G5;  bass_div = N_G5; end
                5'd29:   begin lead_div = N_G5;  bass_div = N_D5; end
                5'd30:   begin lead_div = N_B5;  bass_div = N_B4; end
                default: begin lead_div = N_RST; bass_div = N_G4; end
            endcase
        end
    end

    // Subtle sci-fi magnetic charge hum when P2 tethers or P3 holds the Energy Core
    reg [12:0] hum_cnt;
    reg [3:0]  hum_phase;
    reg [2:0]  hum_lfo;
    wire [12:0] hum_div = 13'd5200 + {hum_lfo, 8'd0};

    always @(posedge clk) begin
        if (reset) begin
            hum_cnt <= 0;
            hum_phase <= 0;
            hum_lfo <= 0;
        end else if (core_holding) begin
            if (frame_tick)
                hum_lfo <= hum_lfo + 3'd1;
            if (hum_cnt >= hum_div) begin
                hum_cnt <= 0;
                hum_phase <= hum_phase + 4'd1;
            end else
                hum_cnt <= hum_cnt + 1'b1;
        end else begin
            hum_cnt <= 0;
        end
    end

    always @(posedge clk) begin
        if (reset || !bgm_active) begin
            bgm_step <= 0;
            bgm_tick <= 0;
            lead_cnt <= 0;
            bass_cnt <= 0;
            lead_phase <= 0;
            bass_phase <= 0;
        end else begin
            if (frame_tick) begin
                if (bgm_tick + 1'b1 >= step_len) begin
                    bgm_tick <= 0;
                    bgm_step <= bgm_step + 5'd1;
                end else
                    bgm_tick <= bgm_tick + 1'b1;
            end
            if (lead_div != N_RST) begin
                if (lead_cnt >= lead_div) begin
                    lead_cnt <= 0;
                    lead_phase <= lead_phase + 3'd1;
                end else
                    lead_cnt <= lead_cnt + 1'b1;
            end
            if (bass_div != N_RST) begin
                if (bass_cnt >= bass_div) begin
                    bass_cnt <= 0;
                    bass_phase <= bass_phase + 5'd1;
                end else
                    bass_cnt <= bass_cnt + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------------
    // 3) 15-bit NES-style LFSR noise generator + free-running dither LFSR
    // ------------------------------------------------------------------
    reg [14:0] lfsr;
    reg [11:0] noise_cnt;
    reg [14:0] dither_lfsr;
    wire boss_hat = bgm_active && bgm_boss && (noise_vol == 2'd0) &&
                    (bgm_step[0] == 1'b1) && (bgm_tick < 4'd2);
    wire [11:0] eff_noise_div = (noise_vol != 2'd0) ? noise_div : 12'd180;

    always @(posedge clk) begin
        if (reset) begin
            lfsr <= 15'h7fff;
            noise_cnt <= 0;
            dither_lfsr <= 15'h5a3c;
        end else begin
            dither_lfsr <= {dither_lfsr[13:0], dither_lfsr[14] ^ dither_lfsr[13]};
            if ((noise_vol != 2'd0) || boss_hat) begin
                if (noise_cnt >= eff_noise_div) begin
                    noise_cnt <= 0;
                    lfsr <= {lfsr[13:0], lfsr[14] ^ lfsr[13]};
                end else
                    noise_cnt <= noise_cnt + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------------
    // 4) 4-channel linear mixer + ducking + -6 dB vol_half
    //    Signed headroom clamped to [-88, +88] (~69% of FS=128) for
    //    unconditionally stable 2nd-order noise-shaping Delta-Sigma DAC.
    // ------------------------------------------------------------------
    wire sfx_wave = (sfx_duty == 2'd0) ? (sfx_phase == 3'd0) :
                    (sfx_duty == 2'd1) ? (sfx_phase < 3'd2)  :
                                         (sfx_phase < 3'd4);
    wire lead_gate = bgm_active && (lead_div != N_RST) && (bgm_tick + 4'd1 < step_len);
    wire lead_wave = bgm_boss ? (lead_phase == 3'd0) : (lead_phase < 3'd2);
    wire [3:0] tri_val = bass_phase[4] ? ~bass_phase[3:0] : bass_phase[3:0];

    wire duck = (sfx != SFX_NONE);
    wire signed [7:0] lead_amp = !lead_gate ? 8'sd0 :
                                 duck ? 8'sd5 :
                                 (bgm_tick < 4'd3) ? 8'sd15 : ((bgm_tick < 4'd6) ? 8'sd10 : 8'sd6);
    wire signed [7:0] s_lead = lead_wave ? lead_amp : -lead_amp;

    wire signed [7:0] tri_centered = $signed({4'b0000, tri_val}) - 8'sd8;
    wire signed [7:0] s_bass = !(bgm_active && (bass_div != N_RST)) ? 8'sd0 :
                               duck ? tri_centered : (tri_centered <<< 1);

    wire signed [7:0] sfx_amp = (sfx_vol == 2'd3) ? 8'sd34 :
                                (sfx_vol == 2'd2) ? 8'sd20 :
                                (sfx_vol == 2'd1) ? 8'sd10 : 8'sd0;
    wire signed [7:0] s_sfx = (sfx == SFX_NONE) ? 8'sd0 : (sfx_wave ? sfx_amp : -sfx_amp);

    wire signed [7:0] noise_amp = (noise_vol == 2'd3) ? 8'sd26 :
                                  (noise_vol == 2'd2) ? 8'sd16 :
                                  (noise_vol == 2'd1) ? 8'sd8  :
                                  boss_hat            ? 8'sd7  : 8'sd0;
    wire signed [7:0] s_noise = lfsr[0] ? noise_amp : -noise_amp;

    wire [2:0] hum_tri = hum_phase[3] ? ~hum_phase[2:0] : hum_phase[2:0];
    wire signed [7:0] s_hum = core_holding ? ($signed({5'd0, hum_tri}) - 8'sd4) : 8'sd0;

    wire signed [9:0] mix_raw = {{2{s_lead[7]}}, s_lead} + {{2{s_bass[7]}}, s_bass} +
                                {{2{s_sfx[7]}}, s_sfx} + {{2{s_noise[7]}}, s_noise} +
                                {{2{s_hum[7]}}, s_hum};
    wire signed [9:0] mix_att = vol_half ? (mix_raw >>> 1) : mix_raw;
    wire signed [8:0] pcm_clamped = (mix_att < -10'sd88) ? -9'sd88 :
                                    (mix_att >  10'sd88) ?  9'sd88 : mix_att[8:0];

    // Symmetric zero-mean 1-LSB TPDF dither: {-1, 0, 0, +1}
    wire signed [11:0] dither_val = (dither_lfsr[0] && !dither_lfsr[1]) ?  12'sd1 :
                                    (!dither_lfsr[0] && dither_lfsr[1]) ? -12'sd1 : 12'sd0;

    // ------------------------------------------------------------------
    // 5) 2nd-order Candy CIFB Delta-Sigma DAC (NTF = (1 - z^-1)^2)
    //    i1[n] = i1[n-1] + (x[n] + dither) - y[n-1]
    //    i2[n] = i2[n-1] + i1[n]           - y[n-1]
    //    y[n]  = (i2[n] >= 0) ? +128 : -128
    // ------------------------------------------------------------------
    reg signed [11:0] dsm_i1;
    reg signed [11:0] dsm_i2;
    reg               dsm_out;

    wire signed [11:0] fb_y     = dsm_out ? 12'sd128 : -12'sd128;
    wire signed [11:0] x_in     = {{3{pcm_clamped[8]}}, pcm_clamped} + dither_val;
    wire signed [11:0] i1_raw   = dsm_i1 + x_in - fb_y;
    wire signed [11:0] i1_clamp = (i1_raw < -12'sd512) ? -12'sd512 :
                                  (i1_raw >  12'sd511) ?  12'sd511 : i1_raw;
    wire signed [11:0] i2_raw   = dsm_i2 + i1_clamp - fb_y;
    wire signed [11:0] i2_clamp = (i2_raw < -12'sd1024) ? -12'sd1024 :
                                  (i2_raw >  12'sd1023) ?  12'sd1023 : i2_raw;

    always @(posedge clk) begin
        if (reset) begin
            dsm_i1  <= 12'sd0;
            dsm_i2  <= 12'sd0;
            dsm_out <= 1'b0;
        end else begin
            dsm_i1  <= i1_clamp;
            dsm_i2  <= i2_clamp;
            dsm_out <= !i2_clamp[11]; // 1 when i2_clamp >= 0
        end
    end

    // Hold AUD_SD high after reset; idle outputs exact 50% duty cycle to avoid clicks/pops.
    assign amp_enable = !reset;
    assign pwm_low    = !reset && !dsm_out;
endmodule

`default_nettype wire
