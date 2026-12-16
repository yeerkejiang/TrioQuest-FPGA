`timescale 1ns / 1ps
`default_nettype none

module tb_ps2_rx;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg ps2_clk = 1'b1;
    reg ps2_data = 1'b1;
    wire [7:0] byte_data;
    wire byte_valid, byte_error;
    integer received = 0, errors = 0;
    reg [7:0] last_byte = 8'h00;

    ps2_rx #(.TIMEOUT_CYCLES(160)) dut (
        .clk(clk), .reset(reset), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error)
    );
    always #20 clk = ~clk;

    always @(negedge clk) begin
        if (byte_valid) begin
            received = received + 1;
            last_byte = byte_data;
        end
        if (byte_error)
            errors = errors + 1;
    end

    // 缩短 PS/2 位间隔以加快仿真，仍给八拍滤波器留足稳定时间。
    task send_bit;
        input value;
        begin
            ps2_data = value;
            repeat (16) @(negedge clk);
            ps2_clk = 1'b0;
            repeat (16) @(negedge clk);
            ps2_clk = 1'b1;
            repeat (16) @(negedge clk);
        end
    endtask

    task send_frame;
        input [7:0] value;
        input bad_parity;
        input stop_bit;
        integer i;
        begin
            send_bit(1'b0);
            for (i = 0; i < 8; i = i + 1)
                send_bit(value[i]);
            send_bit((~^value) ^ bad_parity);
            send_bit(stop_bit);
            ps2_data = 1'b1;
            repeat (4) @(negedge clk);
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        reset = 1'b0;

        ps2_data = 1'b0;
        repeat (16) @(negedge clk);
        ps2_clk = 1'b0;
        repeat (3) @(negedge clk);
        ps2_clk = 1'b1;
        ps2_data = 1'b1;
        repeat (180) @(negedge clk);
        if (received != 0 || errors != 0)
            $fatal(1, "FAIL: a three-cycle clock glitch was accepted");

        send_frame(8'h1c, 1'b0, 1'b1);
        if (received != 1 || last_byte !== 8'h1c || errors != 0)
            $fatal(1, "FAIL: expected one valid A scan code 1C");
        send_frame(8'h23, 1'b1, 1'b1);
        if (received != 1 || byte_data !== 8'h1c || errors != 1)
            $fatal(1, "FAIL: odd-parity error did not reject the byte");
        send_frame(8'h23, 1'b0, 1'b0);
        if (received != 1 || byte_data !== 8'h1c || errors != 2)
            $fatal(1, "FAIL: stop-bit error did not reject the byte");

        send_bit(1'b0);
        ps2_data = 1'b1;
        repeat (180) @(negedge clk);
        if (received != 1 || errors != 3)
            $fatal(1, "FAIL: the incomplete frame must report a timeout");
        send_frame(8'hf0, 1'b0, 1'b1);
        if (received != 2 || last_byte !== 8'hf0 || errors != 3)
            $fatal(1, "FAIL: receiver did not recover for the next valid frame");
        $display("PASS: tb_ps2_rx valid=%0d errors=%0d, glitch/parity/stop/timeout/recovery", received, errors);
        $finish;
    end
endmodule

`default_nettype wire
