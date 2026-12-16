// A moving platform or saw moves one step along its active axes.
`timescale 1ns / 1ps
`default_nettype none

module game_hazard_track #(
    parameter [9:0] STEP = 10'd1
) (
    input wire clk, load, frame_tick, advance,
    input wire [9:0] min_x, min_y, max_x, max_y,
    output reg [9:0] x, y,
    output wire [9:0] next_x, next_y
);
    reg forward;
    wire [10:0] up_x = {1'b0, x} + {1'b0, STEP};
    wire [10:0] up_y = {1'b0, y} + {1'b0, STEP};
    wire [10:0] min_step_x = {1'b0, min_x} + {1'b0, STEP};
    wire [10:0] min_step_y = {1'b0, min_y} + {1'b0, STEP};
    wire [9:0] toward_high_x = (up_x >= {1'b0, max_x}) ? max_x : up_x[9:0];
    wire [9:0] toward_high_y = (up_y >= {1'b0, max_y}) ? max_y : up_y[9:0];
    wire [9:0] toward_low_x = ({1'b0, x} <= min_step_x) ? min_x : x - STEP;
    wire [9:0] toward_low_y = ({1'b0, y} <= min_step_y) ? min_y : y - STEP;
    assign next_x = !advance ? x : (forward ? toward_high_x : toward_low_x);
    assign next_y = !advance ? y : (forward ? toward_high_y : toward_low_y);

    always @(posedge clk) begin
        if (load) begin
            x <= min_x;
            y <= min_y;
            forward <= 1;
        end else if (frame_tick && advance) begin
            x <= next_x;
            y <= next_y;
            if (forward && next_x == max_x && next_y == max_y)
                forward <= 0;
            else if (!forward && next_x == min_x && next_y == min_y)
                forward <= 1;
        end
    end
endmodule

`default_nettype wire
