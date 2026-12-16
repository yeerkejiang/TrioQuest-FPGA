`timescale 1ns/1ps

module tb_adkeyboard;
    reg clk = 0;
    always #5 clk = ~clk;
    reg game_reset = 0;
    reg calibrate = 0;
    reg capture = 0;
    reg [11:0] reading = 0;
    wire [2:0] pad_n;
    wire [5:0] led;

    adkeyboard dut (
        .clk(clk), .frame_tick(1'b1), .game_reset(game_reset),
        .ad11p(1'b0), .ad11n(1'b0), .calibrate(calibrate), .capture(capture),
        .pad_n(pad_n), .led(led)
    );

    task wait_ticks;
        begin
            repeat (8) @(negedge clk);
        end
    endtask

    task record;
        input [11:0] value;
        input [5:0] expected_led;
        begin
            reading = value;
            wait_ticks;
            capture = 1;
            wait_ticks;
            if (led !== expected_led || pad_n !== 3'b111)
                $fatal(1, "Calibration expected LED %b, got %b", expected_led, led);
            capture = 0;
            wait_ticks;
        end
    endtask

    task check_play;
        input [11:0] value;
        input [2:0] expected_pad;
        begin
            reading = value;
            wait_ticks;
            if (pad_n !== expected_pad || led[5] !== 1'b1)
                $fatal(1, "Code %d expected pad %b, got %b", value, expected_pad, pad_n);
        end
    endtask

    initial begin
        force dut.adc_ready = 1'b1;
        force dut.adc_data = {reading, 4'b0};
        wait_ticks;
        if (pad_n !== 3'b111 || led !== 0)
            $fatal(1, "Uncalibrated input must be neutral");

        calibrate = 1;
        wait_ticks;
        record(3200, 6'b000001);
        record(3208, 6'b000001);
        record(1100, 6'b000011);
        record(2000, 6'b000111);
        record(0,    6'b001111);
        record(2530, 6'b011111);
        record(700,  6'b111111);
        calibrate = 0;
        wait_ticks;
        check_play(3200, 3'b111);
        check_play(1108, 3'b110);
        check_play(1994, 3'b101);
        check_play(3,    3'b011);
        check_play(2535, 3'b111);
        check_play(704,  3'b111);
        check_play(1500, 3'b111);

        game_reset = 1;
        wait_ticks;
        if (pad_n !== 3'b111)
            $fatal(1, "Reset must release inputs");
        game_reset = 0;
        check_play(1100, 3'b110);
        calibrate = 1;
        wait_ticks;
        if (led !== 0 || pad_n !== 3'b111)
            $fatal(1, "Recalibration must clear progress and release inputs");
        $display("PASS: tb_adkeyboard ADKeyboard calibration, duplicate rejection, mapping, reset, and recalibration");
        $finish;
    end
endmodule

