// 负责人 A：用板载 LED0 到 LED5 显示键盘六个游戏键的按住状态。
`timescale 1ns / 1ps
`default_nettype none

module kbd_test_top (
    input  wire       CLK100MHZ,
    input  wire       CPU_RESETN,
    input  wire       PS2_CLK,
    input  wire       PS2_DATA,
    output wire [5:0] LED
);
    wire pixel_clk;
    wire reset;
    wire [7:0] byte_data;
    wire byte_valid;
    wire byte_error;
    wire [5:0] key_down;

    pixel_clock_reset board_clock (
        .clk100(CLK100MHZ), .reset_n(CPU_RESETN),
        .pixel_clk(pixel_clk), .reset(reset)
    );

    ps2_rx keyboard (
        .clk(pixel_clk), .reset(reset),
        .ps2_clk(PS2_CLK), .ps2_data(PS2_DATA),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error)
    );

    // 调试版只观察键盘状态，三键手柄保持未按下。
    player_input controls (
        .clk(pixel_clk), .reset(reset),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error),
        .pad_n(3'b111), .frame_tick(1'b0), .clear_jumps(1'b0),
        .key_down(key_down), .move_left(), .move_right(), .jump_pending(), .jump_held(),
        .retry_pending(), .mute_pending()
    );

    // LED0 至 LED5 依次对应 A、D、W、J、L、I。复位时全部灭。
    assign LED = reset ? 6'b000000 : key_down;
endmodule

`default_nettype wire
