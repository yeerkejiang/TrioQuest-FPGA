// 负责人 A  同步 PS/2 引脚，检查完整数据帧并报告接收错误。
`timescale 1ns / 1ps
`default_nettype none

module ps2_rx #(
    parameter integer TIMEOUT_CYCLES = 5040  // 约 200 us，为 10 kHz 的 100 us 位周期留出同步与时序余量。
) (
    input wire clk, reset, ps2_clk, ps2_data,
    output reg [7:0] byte_data,
    output reg byte_valid, byte_error
);
    function integer bits_for;
        input integer count;
        integer value;
        begin
            value = count - 1;
            bits_for = 1;
            while (value > 1) begin
                value = value >> 1;
                bits_for = bits_for + 1;
            end
        end
    endfunction

    localparam integer COUNT_BITS = bits_for(TIMEOUT_CYCLES);
    localparam [COUNT_BITS-1:0] TIMEOUT_LIMIT = TIMEOUT_CYCLES - 1;
    (* ASYNC_REG = "TRUE" *) reg [1:0] clock_sync, data_sync;
    reg [7:0] clock_samples, data_samples;
    reg filtered_clock, filtered_data;
    reg previous_clock;
    wire [7:0] next_clock_samples = {clock_samples[6:0], clock_sync[1]};
    wire [7:0] next_data_samples = {data_samples[6:0], data_sync[1]};
    reg [3:0] bit_number;
    reg [7:0] data_shift;
    reg parity_bit;
    reg [COUNT_BITS-1:0] gap_count;

    always @(posedge clk) begin
        if (reset) begin
            clock_sync <= 2'b11;
            data_sync <= 2'b11;
            clock_samples <= 8'hff;
            data_samples <= 8'hff;
            filtered_clock <= 1'b1;
            filtered_data <= 1'b1;
            previous_clock <= 1'b1;
        end else begin
            clock_sync <= {clock_sync[0], ps2_clk};
            data_sync <= {data_sync[0], ps2_data};
            clock_samples <= next_clock_samples;
            data_samples <= next_data_samples;
            if (&next_clock_samples || ~|next_clock_samples)
                filtered_clock <= next_clock_samples[0];
            if (&next_data_samples || ~|next_data_samples)
                filtered_data <= next_data_samples[0];
            previous_clock <= filtered_clock;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            bit_number <= 0;
            data_shift <= 0;
            parity_bit <= 0;
            gap_count <= 0;
            byte_data <= 0;
            byte_valid <= 0;
            byte_error <= 0;
        end else begin
            byte_valid <= 0;
            byte_error <= 0;
            if (previous_clock && !filtered_clock) begin
                gap_count <= 0;
                case (bit_number)
                    0: begin
                        // 空闲数据为高，跳过多余时钟沿，下一次低起始位才进入收帧。
                        if (!filtered_data)
                            bit_number <= 1;
                    end
                    9: begin
                        parity_bit <= filtered_data;
                        bit_number <= 10;
                    end
                    10: begin
                        bit_number <= 0;
                        if (filtered_data && (^{parity_bit, data_shift})) begin
                            byte_data <= data_shift;
                            byte_valid <= 1;
                        end else
                            byte_error <= 1;
                    end
                    default: begin
                        // 先收最低位，右移八次后恢复正常字节顺序。
                        data_shift <= {filtered_data, data_shift[7:1]};
                        bit_number <= bit_number + 1'b1;
                    end
                endcase
            end else if (bit_number != 0) begin
                if (gap_count == TIMEOUT_LIMIT) begin
                    bit_number <= 0;
                    gap_count <= 0;
                    byte_error <= 1;
                end else
                    gap_count <= gap_count + 1'b1;
            end
        end
    end
endmodule

`default_nettype wire
