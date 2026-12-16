`timescale 1ns / 1ps
`default_nettype none

module tb_seven_seg;
    localparam integer DIGIT_CYCLES = 80;
    reg clk = 1'b0;
    reg reset = 1'b1;
    wire [6:0] segments_n;
    wire point_n;
    wire [7:0] an_n;
    reg [6:0] glyph [0:7];
    reg [7:0] expected_an;
    integer digit, cycle;

    seven_seg #(.CYCLES_PER_DIGIT(DIGIT_CYCLES)) dut (
        .clk(clk), .reset(reset), .time_bcd(16'h0123), .death_bcd(8'h45),
        .segments_n(segments_n), .point_n(point_n), .an_n(an_n)
    );
    always #20 clk = ~clk;

    initial begin
        // 从最右位 AN0 向左读，显示内容为 01.23 d.45。
        glyph[0] = 7'b0100100;
        glyph[1] = 7'b1001100;
        glyph[2] = 7'b1000010;
        glyph[3] = 7'b1111111;
        glyph[4] = 7'b0000110;
        glyph[5] = 7'b0010010;
        glyph[6] = 7'b1001111;
        glyph[7] = 7'b0000001;

        @(negedge clk);
        if (an_n !== 8'hff || point_n !== 1'b1)
            $fatal(1, "FAIL: reset must turn off all digits and the decimal point");
        reset = 1'b0;
        #1;
        for (digit = 0; digit < 8; digit = digit + 1) begin
            for (cycle = 0; cycle < DIGIT_CYCLES; cycle = cycle + 1) begin
                expected_an = (cycle < 64) ? 8'hff : ~(8'b1 << digit);
                if (an_n !== expected_an)
                    $fatal(1, "FAIL: wrong anode activation, digit=%0d count=%0d", digit, cycle);
                if (cycle >= 64 &&
                    (segments_n !== glyph[digit] || point_n !== ((digit != 2) && (digit != 6))))
                    $fatal(1, "FAIL: wrong glyph/point on digit %0d", digit);
                if (digit > 0 && cycle <= 32 && segments_n !== glyph[digit-1])
                    $fatal(1, "FAIL: old glyph changed too early during blanking");
                @(negedge clk);
            end
        end
        if (an_n !== 8'hff || dut.digit !== 3'd0)
            $fatal(1, "FAIL: scan did not restart at AN0");
        $display("PASS: tb_seven_seg all eight glyphs, two points, 64-cycle blanking and wraparound");
        $finish;
    end
endmodule

`default_nettype wire
