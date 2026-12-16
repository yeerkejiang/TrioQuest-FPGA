`timescale 1ns / 1ps
`default_nettype none

module tb_pixel_clock_reset;
    reg clk100 = 1'b0;
    reg reset_n = 1'b0;
    wire pixel_clk, reset;
    realtime first_edge, pixel_period;

    pixel_clock_reset dut (
        .clk100(clk100), .reset_n(reset_n), .pixel_clk(pixel_clk), .reset(reset)
    );
    always #5 clk100 = ~clk100;

    task check_lock_and_release;
        begin
            wait (dut.clock_locked === 1'b1);
            #0.001;
            if (reset !== 1'b1)
                $fatal(1, "FAIL: reset must stay high at the lock transition");
            @(posedge pixel_clk); #0.001;
            if (reset !== 1'b1)
                $fatal(1, "FAIL: one pixel clock is insufficient to release reset");
            @(posedge pixel_clk); #0.001;
            if (reset !== 1'b0)
                $fatal(1, "FAIL: reset must release on the second pixel clock");
        end
    endtask

    initial begin
        #1000;
        if (reset !== 1'b1 || dut.clock_locked !== 1'b0)
            $fatal(1, "FAIL: external reset must hold the pixel clock domain in reset");
        reset_n = 1'b1;
        check_lock_and_release;

        @(posedge pixel_clk); first_edge = $realtime;
        @(posedge pixel_clk); pixel_period = $realtime - first_edge;
        if (pixel_period < 39.65 || pixel_period > 39.72)
            $fatal(1, "FAIL: expected 25.2 MHz, period=%0.3f ns", pixel_period);

        @(negedge pixel_clk); #2;
        reset_n = 1'b0;
        #0.001;
        if (reset !== 1'b1)
            $fatal(1, "FAIL: external reset must assert before the next pixel edge");
        #1000;
        reset_n = 1'b1;
        check_lock_and_release;
        $display("PASS: tb_pixel_clock_reset period=%0.3f ns, lock, two-edge release and reset retry", pixel_period);
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "FAIL: tb_pixel_clock_reset timeout waiting for MMCM lock");
    end
endmodule

`default_nettype wire
