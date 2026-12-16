`timescale 1ns / 1ps
`default_nettype none

module tb_pwm_audio;
    reg clk = 1'b0;
    reg reset = 1'b1;
    reg frame_tick = 1'b0;
    reg [15:0] event_pulse = 16'd0;
    reg vol_half = 1'b0;
    wire pwm_low, amp_enable;
    integer i, samples_low = 0;
    reg signed [9:0] volume_full;

    pwm_audio dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .event_pulse(event_pulse),
        .core_combo(4'd0), .core_holding(1'b0), .vol_half(vol_half),
        .bgm_play(1'b0), .bgm_boss(1'b0), .boss_hp(2'd3),
        .pwm_low(pwm_low), .amp_enable(amp_enable)
    );
    always #20 clk = ~clk;

    task play_event;
        input [15:0] mask;
        begin
            @(negedge clk); event_pulse = mask;
            @(negedge clk); event_pulse = 16'd0;
        end
    endtask

    task advance_frame;
        begin
            @(negedge clk); frame_tick = 1'b1;
            @(negedge clk); frame_tick = 1'b0;
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        if (amp_enable !== 1'b0 || pwm_low !== 1'b0)
            $fatal(1, "FAIL: reset must disable the amplifier and release PWM");
        reset = 1'b0;
        for (i = 0; i < 4096; i = i + 1) begin
            @(negedge clk);
            if (amp_enable !== 1'b1 || ^pwm_low === 1'bx)
                $fatal(1, "FAIL: invalid output during silence");
            if (pwm_low)
                samples_low = samples_low + 1;
        end
        if (samples_low < 2000 || samples_low > 2096)
            $fatal(1, "FAIL: silence is not centered around 50%% (%0d/4096)", samples_low);

        play_event(16'h0001);
        if (dut.sfx !== 5'd1 || dut.sfx_age !== 6'd0)
            $fatal(1, "FAIL: jump sound must begin at age zero");
        advance_frame;
        if (dut.sfx_age !== 6'd1)
            $fatal(1, "FAIL: one frame pulse must advance sound age once");
        play_event(16'h0011);
        if (dut.sfx !== 5'd5 || dut.sfx_age !== 6'd0)
            $fatal(1, "FAIL: simultaneous star and jump must select the star sound");
        #1;
        volume_full = dut.mix_att;
        if (volume_full == 0)
            $fatal(1, "FAIL: the active star produces no signal");
        vol_half = 1'b1;
        #1;
        if (dut.mix_att !== (volume_full >>> 1))
            $fatal(1, "FAIL: half-volume switch must halve the signed sample");
        play_event(16'h0001);
        if (dut.sfx !== 5'd5)
            $fatal(1, "FAIL: a jump must not interrupt an active star sound");
        repeat (13) advance_frame;
        if (dut.sfx !== 5'd0 || amp_enable !== 1'b1)
            $fatal(1, "FAIL: star effect did not end after 13 frame ticks");
        $display("PASS: tb_pwm_audio idle=%0d/4096, sound priority, frame duration and half volume", samples_low);
        $finish;
    end
endmodule

`default_nettype wire
