`timescale 1ns / 1ps
`default_nettype none

module tb_game_eth_clock;
    reg clk100 = 1'b0;
    reg pixel_reset = 1'b1;
    wire eth_clk, eth_reset, phy_refclk, phy_reset_n;
    realtime locked_at, phy_delay, first_edge, phy_period;

    game_eth_clock dut (
        .clk100(clk100), .pixel_reset(pixel_reset),
        .eth_clk(eth_clk), .eth_reset(eth_reset),
        .phy_refclk(phy_refclk), .phy_reset_n(phy_reset_n)
    );
    always #5 clk100 = ~clk100;

    task release_tx_reset;
        begin
            pixel_reset = 1'b0;
            @(negedge eth_clk); #0.001;
            if (eth_reset !== 1'b1)
                $fatal(1, "FAIL: TX reset must hold through the first falling edge");
            @(negedge eth_clk); #0.001;
            if (eth_reset !== 1'b0)
                $fatal(1, "FAIL: TX reset did not release on the second falling edge");
        end
    endtask

    initial begin
        wait (dut.locked === 1'b1);
        locked_at = $realtime;
        if (phy_reset_n !== 1'b0 || eth_reset !== 1'b1)
            $fatal(1, "FAIL: PHY and TX must start in reset");

        @(posedge phy_refclk); first_edge = $realtime;
        @(posedge phy_refclk); phy_period = $realtime - first_edge;
        if (phy_period < 19.99 || phy_period > 20.01)
            $fatal(1, "FAIL: expected 50 MHz forwarded clock, got %0.3f ns", phy_period);
        @(posedge phy_reset_n);
        phy_delay = $realtime - locked_at;
        if (phy_delay < 1310700 || phy_delay > 1310740)
            $fatal(1, "FAIL: expected 65536 clocks of PHY reset after lock, got %0.3f ns", phy_delay);
        if (eth_reset !== 1'b1)
            $fatal(1, "FAIL: TX must still follow pixel_reset after PHY release");

        @(posedge eth_clk); #2;
        release_tx_reset;
        @(posedge eth_clk); #2;
        pixel_reset = 1'b1;
        #0.001;
        if (eth_reset !== 1'b1 || phy_reset_n !== 1'b1)
            $fatal(1, "FAIL: game reset must assert TX reset while keeping the PHY powered");
        @(posedge eth_clk); #2;
        release_tx_reset;
        $display("PASS: tb_game_eth_clock period=%0.3f ns, PHY startup delay=%0.3f ns and TX reset sync", phy_period, phy_delay);
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "FAIL: tb_game_eth_clock startup timeout");
    end
endmodule

`default_nettype wire
