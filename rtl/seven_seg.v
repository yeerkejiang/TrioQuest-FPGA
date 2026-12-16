// Active-low Nexys A7 display: MM.SS  d.XX. One refresh every millisecond.
`timescale 1ns / 1ps
`default_nettype none

module seven_seg #(
    parameter integer CYCLES_PER_DIGIT = 3150
) (
    input wire clk, reset,
    input wire [15:0] time_bcd,
    input wire [7:0] death_bcd,
    output reg [6:0] segments_n,
    output reg point_n,
    output reg [7:0] an_n
);
    function integer counter_bits;
        input integer count;
        integer n;
        begin
            counter_bits = 1;
            for (n = count - 1; n > 1; n = n >> 1)
                counter_bits = counter_bits + 1;
        end
    endfunction

    localparam COUNT_BITS = counter_bits(CYCLES_PER_DIGIT);
    localparam [COUNT_BITS-1:0] COUNT_LAST = CYCLES_PER_DIGIT - 1;
    localparam integer BLANK_CYCLES = CYCLES_PER_DIGIT > 64 ? 64 : 1;
    reg [COUNT_BITS-1:0] count;
    reg [2:0] digit, display_digit;
    reg [3:0] value;

    always @(posedge clk) begin
        if (reset) begin
            count <= 0;
            digit <= 0;
            display_digit <= 0;
        end else if (count == COUNT_LAST) begin
            count <= 0;
            digit <= digit + 1'b1;
        end else begin
            count <= count + 1'b1;
            // Leave the old segments stable while the old PNP anode turns off.
            if (count == BLANK_CYCLES / 2)
                display_digit <= digit;
        end
    end

    always @* begin
        case (display_digit)
            3'd0: value = death_bcd[3:0];
            3'd1: value = death_bcd[7:4];
            3'd2: value = 4'd10;
            3'd3: value = 4'd15;
            3'd4: value = time_bcd[3:0];
            3'd5: value = time_bcd[7:4];
            3'd6: value = time_bcd[11:8];
            default: value = time_bcd[15:12];
        endcase
        case (value)
            4'd0: segments_n = 7'b0000001;
            4'd1: segments_n = 7'b1001111;
            4'd2: segments_n = 7'b0010010;
            4'd3: segments_n = 7'b0000110;
            4'd4: segments_n = 7'b1001100;
            4'd5: segments_n = 7'b0100100;
            4'd6: segments_n = 7'b0100000;
            4'd7: segments_n = 7'b0001111;
            4'd8: segments_n = 7'b0000000;
            4'd9: segments_n = 7'b0000100;
            4'd10: segments_n = 7'b1000010;
            default: segments_n = 7'b1111111;
        endcase
        point_n = reset || ((display_digit != 3'd2) && (display_digit != 3'd6));
        an_n = (reset || (count < BLANK_CYCLES)) ? 8'hff : ~(8'b1 << digit);
    end
endmodule

`default_nettype wire
