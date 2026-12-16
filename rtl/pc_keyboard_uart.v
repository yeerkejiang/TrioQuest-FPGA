`timescale 1ns / 1ps
`default_nettype none

// USB-UART from the PC: 10xxxxxx reports P1/P2, 11xxxxxx reports {P,M,R,T,H,F}.
// Each group expires independently if the sender stops refreshing it.
module pc_keyboard_uart #(
    parameter integer CLOCKS_PER_BIT = 219,
    parameter integer TIMEOUT_CLOCKS = 6300000
) (
    input wire clk, reset, rx,
    output reg [11:0] keys_down,
    output reg [11:0] keys_pressed
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rx_sync;
    reg [1:0] state;
    reg [$clog2(CLOCKS_PER_BIT)-1:0] clocks_left;
    reg [2:0] bit_index;
    reg [7:0] message;
    reg [$clog2(TIMEOUT_CLOCKS+1)-1:0] timeout_left, p3_timeout_left;

    always @(posedge clk) begin
        if (reset) begin
            rx_sync <= 2'b11;
            state <= IDLE;
            clocks_left <= 0;
            bit_index <= 0;
            message <= 0;
            timeout_left <= 0;
            p3_timeout_left <= 0;
            keys_down <= 0;
            keys_pressed <= 0;
        end else begin
            rx_sync <= {rx_sync[0], rx};
            keys_pressed <= 0;
            if (timeout_left != 0)
                timeout_left <= timeout_left - 1'b1;
            else
                keys_down[5:0] <= 0;
            if (p3_timeout_left != 0)
                p3_timeout_left <= p3_timeout_left - 1'b1;
            else
                keys_down[11:6] <= 0;

            if (state == IDLE) begin
                if (!rx_sync[1]) begin
                    clocks_left <= CLOCKS_PER_BIT / 2 - 1;
                    state <= START;
                end
            end else if (clocks_left != 0) begin
                clocks_left <= clocks_left - 1'b1;
            end else begin
                clocks_left <= CLOCKS_PER_BIT - 1;
                case (state)
                    START: begin
                        state <= rx_sync[1] ? IDLE : DATA;
                        bit_index <= 0;
                    end
                    DATA: begin
                        message[bit_index] <= rx_sync[1];
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 7)
                            state <= STOP;
                    end
                    STOP: begin
                        state <= IDLE;
                        if (rx_sync[1] && message[7:6] == 2'b10) begin
                            timeout_left <= TIMEOUT_CLOCKS;
                            keys_pressed[5:0] <= message[5:0] & ~keys_down[5:0];
                            keys_down[5:0] <= message[5:0];
                        end else if (rx_sync[1] && message[7:6] == 2'b11) begin
                            p3_timeout_left <= TIMEOUT_CLOCKS;
                            keys_pressed[11:6] <= message[5:0] & ~keys_down[11:6];
                            keys_down[11:6] <= message[5:0];
                        end
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end
endmodule

`default_nettype wire
