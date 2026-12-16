`timescale 1ns / 1ps
`default_nettype none

module adkeyboard (
    input wire clk, frame_tick, game_reset,
    input wire ad11p, ad11n, calibrate, capture,
    output wire [2:0] pad_n,
    output wire [5:0] led
);
    wire end_conversion, adc_ready;
    wire [15:0] adc_data;
    reg [11:0] sample = 0;
    reg sample_valid = 0;

    // VAUX11, continuous unipolar sampling, extended settling, 16-sample averaging.
    XADC #(.INIT_40(16'h111b), .INIT_41(16'h30f0), .INIT_42(16'h0800)) adc (
        .DCLK(clk), .RESET(game_reset), .DADDR(7'h1b), .DEN(end_conversion),
        .DI(16'b0), .DWE(1'b0), .CONVST(1'b0), .CONVSTCLK(1'b0),
        .VP(1'b0), .VN(1'b0),
        .VAUXP({4'b0, ad11p, 11'b0}), .VAUXN({4'b0, ad11n, 11'b0}),
        .DO(adc_data), .DRDY(adc_ready), .EOC(end_conversion)
    );

    always @(posedge clk) begin
        if (game_reset) begin
            sample_valid <= 0;
        end else if (adc_ready) begin
            sample <= adc_data[15:4];
            sample_valid <= 1;
        end
    end

    (* ASYNC_REG = "TRUE" *) reg calibrate_meta = 0, calibrate_sync = 0;
    (* ASYNC_REG = "TRUE" *) reg capture_meta = 0, capture_sync = 0;
    reg calibrating = 0;
    reg capture_previous = 0;
    reg capture_stable = 0;
    reg [2:0] recorded = 0;
    reg [11:0] key_sample [0:5];
    reg [11:0] distance, nearest_distance;
    reg [2:0] nearest;
    reg too_close;
    integer index;

    // Record idle, left, right, up, down, then the far-right button.
    // Reject duplicate readings, including a stuck-on or clipped ADC input.
    always @* begin
        nearest = 0;
        nearest_distance = 12'hfff;
        too_close = 0;
        for (index = 0; index < 6; index = index + 1) begin
            distance = (sample >= key_sample[index])
                       ? sample - key_sample[index] : key_sample[index] - sample;
            if (index < recorded) begin
                if (distance < 12'd32)
                    too_close = 1;
                if (distance < nearest_distance) begin
                    nearest_distance = distance;
                    nearest = index[2:0];
                end
            end
        end
    end

    always @(posedge clk) begin
        calibrate_meta <= calibrate;
        calibrate_sync <= calibrate_meta;
        capture_meta <= capture;
        capture_sync <= capture_meta;

        // Preserve the recorded voltages through the normal game reset.
        if (!game_reset && frame_tick) begin
            calibrating <= calibrate_sync;
            capture_previous <= capture_sync;
            if (capture_sync == capture_previous)
                capture_stable <= capture_sync;

            if (calibrate_sync && !calibrating) begin
                recorded <= 0;
            end else if (calibrate_sync && capture_sync && capture_previous &&
                         !capture_stable && sample_valid && recorded < 6 && !too_close) begin
                key_sample[recorded] <= sample;
                recorded <= recorded + 1'b1;
            end
        end
    end

    wire ready = (recorded == 6) && !calibrate_sync && !calibrating &&
                 sample_valid && !game_reset;
    wire recognized = ready && (nearest_distance <= 12'd128);
    wire left = recognized && (nearest == 1);
    wire right = recognized && (nearest == 2);
    wire jump = recognized && (nearest == 3);
    assign pad_n = ~{jump, right, left};
    assign led = calibrating ? ((6'b000001 << recorded) - 1'b1)
                             : {ready, 2'b00, jump, right, left};
endmodule

`default_nettype wire
