`timescale 1ns / 1ps
module tb_kbd_test_top;
    reg clk100 = 0, reset_n = 0, ps2_clk = 1, ps2_data = 1;
    wire [5:0] led;
    always #5 clk100 = ~clk100;

    kbd_test_top dut (
        .CLK100MHZ(clk100), .CPU_RESETN(reset_n),
        .PS2_CLK(ps2_clk), .PS2_DATA(ps2_data), .LED(led)
    );
    task send_bit;
        input value;
        begin
            ps2_data = value;
            #20000 ps2_clk = 0;
            #30000 ps2_clk = 1;
            #20000;
        end
    endtask
    task send_byte;
        input [7:0] value;
        integer bit_index;
        begin
            send_bit(0);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                send_bit(value[bit_index]);
            send_bit(~^value);
            send_bit(1);
        end
    endtask
    task check;
        input [5:0] expected;
        begin
            if (led !== expected) begin
                $display("FAIL: tb_kbd_test_top expected=%b actual=%b", expected, led);
                $finish;
            end
        end
    endtask
    initial begin
        #300; check(0);
        reset_n = 1;
        wait (dut.reset === 0);
        send_byte(8'h23);
        send_byte(8'h3b);
        check(6'b001010);
        send_byte(8'hf0);
        send_byte(8'h23);
        check(6'b001000);
        $display("PASS: tb_kbd_test_top D/J LEDs and D release");
        $finish;
    end
    initial begin
        #4000000;
        $display("FAIL: tb_kbd_test_top timeout");
        $finish;
    end
endmodule

