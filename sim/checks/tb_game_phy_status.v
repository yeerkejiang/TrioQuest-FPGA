`timescale 1ns / 1ps
`default_nettype none

module tb_game_phy_status;
    localparam [13:0] EXPECTED_READ = 14'b01_10_00001_11111;
    reg eth_clk = 1'b0;
    reg phy_reset_n = 1'b0;
    reg data_drive = 1'b0;
    reg data_value = 1'b1;
    wire mdc, slow_link;
    tri1 mdio;

    game_phy_status dut (
        .eth_clk(eth_clk), .phy_reset_n(phy_reset_n),
        .mdc(mdc), .mdio(mdio), .slow_link(slow_link)
    );
    assign mdio = data_drive ? data_value : 1'bz;
    always #10 eth_clk = ~eth_clk;

    task read_phy;
        input valid_response;
        input [15:0] response;
        input expected_slow;
        integer i;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                @(posedge mdc); #1;
                if (mdio !== 1'b1)
                    $fatal(1, "FAIL: MDIO preamble bit %0d is not high", i);
            end
            for (i = 13; i >= 0; i = i - 1) begin
                @(posedge mdc); #1;
                if (mdio !== EXPECTED_READ[i])
                    $fatal(1, "FAIL: incorrect Clause 22 read header bit %0d", i);
            end
            @(posedge mdc); #1;
            if (mdio !== 1'b1 || dut.drive !== 1'b0)
                $fatal(1, "FAIL: controller did not release MDIO during turnaround");

            @(negedge mdc); #1;
            data_drive = valid_response;
            data_value = 1'b0;
            for (i = 15; i >= 0; i = i - 1) begin
                @(negedge mdc); #1;
                data_value = response[i];
            end
            @(negedge mdc); #1;
            data_drive = 1'b0;
            if (slow_link !== expected_slow)
                $fatal(1, "FAIL: expected slow_link=%b after status=%04x response=%b", expected_slow, response, valid_response);
        end
    endtask

    initial begin
        repeat (5) @(negedge eth_clk);
        if (mdio !== 1'b1 || slow_link !== 1'b0 || mdc !== 1'b0)
            $fatal(1, "FAIL: incorrect outputs during PHY reset");
        phy_reset_n = 1'b1;
        read_phy(1'b1, 16'h1004, 1'b1);
        read_phy(1'b0, 16'h1008, 1'b1);
        read_phy(1'b1, 16'h1008, 1'b0);
        $display("PASS: tb_game_phy_status preamble, register address, turnaround and 10/100 Mbit/s status");
        $finish;
    end

    initial begin
        #300000;
        $fatal(1, "FAIL: tb_game_phy_status timeout");
    end
endmodule

`default_nettype wire
