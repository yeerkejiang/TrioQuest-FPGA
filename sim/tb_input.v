// 负责人 A：验证 PS/2 接收、多人按键、跳跃锁存和手柄消抖。
`timescale 1ns / 1ps
`default_nettype none

module tb_input;
    localparam [7:0] A = 8'h1C, D = 8'h23, W = 8'h1D;
    localparam [7:0] J = 8'h3B, L = 8'h4B, I = 8'h43;
    localparam [7:0] F = 8'h2B, H = 8'h33, T = 8'h2C;
    localparam [7:0] R_KEY = 8'h2D, M_KEY = 8'h3A;
    localparam [7:0] P_KEY = 8'h4D, ESC_KEY = 8'h76;
    localparam [7:0] ARROW_LEFT = 8'h6B, ARROW_RIGHT = 8'h74, ARROW_UP = 8'h75;
    localparam [7:0] BREAK_CODE = 8'hF0, EXTENDED_CODE = 8'hE0;
    localparam integer DEBOUNCE_CYCLES = 201600;
    localparam integer PREFIX_TIMEOUT_CYCLES = 504000; // 对照 20 ms 门限检查 E0 是否过早或过晚失效。
    localparam integer RX_TIMEOUT_CYCLES = 5040; // 与 200 us 默认值一致，停钟检查卡在门限两侧。

    reg clk = 1'b0;
    reg reset = 1'b1;
    reg ps2_clk = 1'b1;
    reg ps2_data = 1'b1;
    reg [2:0] pad_n = 3'b111;
    reg frame_tick = 1'b0;
    reg clear_jumps = 1'b0;
    reg direct_mode = 1'b0;
    reg [7:0] direct_data = 8'h00;
    reg direct_valid = 1'b0;

    wire [7:0] byte_data;
    wire byte_valid, byte_error;
    wire [5:0] key_down;
    wire [2:0] move_left, move_right, jump_pending, jump_held;
    wire retry_pending, mute_pending, pause_pending, p3_aim_vertical;
`ifdef GAME_ETH_PREVIEW
    localparam integer UART_CLOCKS_PER_BIT = 219, UART_TIMEOUT_CLOCKS = 10000;
    reg uart_rx = 1'b1;
    wire [11:0] pc_keys_down, pc_keys_pressed;
    integer uart_pauses = 0;
    pc_keyboard_uart #(.TIMEOUT_CLOCKS(UART_TIMEOUT_CLOCKS)) uart (
        .clk(clk), .reset(reset), .rx(uart_rx),
        .keys_down(pc_keys_down), .keys_pressed(pc_keys_pressed)
    );
    always @(posedge clk)
        if (pc_keys_pressed[11])
            uart_pauses = uart_pauses + 1;
`endif

    integer checks = 0;
    integer failures = 0;
    integer received = 0;
    integer rx_errors = 0;
    integer jumps_p1 = 0;
    integer jumps_p2 = 0;
    integer jumps_p3 = 0;
    integer received_before, errors_before, jumps_before;
    reg [7:0] last_byte = 8'h00;

    always #19.841 clk = ~clk;

    ps2_rx receiver (
        .clk(clk), .reset(reset), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_error(byte_error)
    );

    player_input inputs (
        .clk(clk), .reset(reset),
        .byte_data(direct_mode ? direct_data : byte_data),
        .byte_valid(direct_mode ? direct_valid : byte_valid),
        .byte_error(!direct_mode && byte_error),
        .pad_n(pad_n), .frame_tick(frame_tick), .clear_jumps(clear_jumps),
`ifdef GAME_ETH_PREVIEW
        .pc_keys_down(pc_keys_down), .pc_keys_pressed(pc_keys_pressed),
`endif
        .key_down(key_down), .move_left(move_left), .move_right(move_right),
        .jump_pending(jump_pending), .jump_held(jump_held),
        .retry_pending(retry_pending), .mute_pending(mute_pending), .pause_pending(pause_pending),
        .p3_aim_vertical(p3_aim_vertical)
    );

    // 记录下游在帧使能拍看到的旧值，随后再观察接收器写出的新状态。
    always @(posedge clk) begin
        if (frame_tick && !reset && !clear_jumps) begin
            if (jump_pending[0]) jumps_p1 = jumps_p1 + 1;
            if (jump_pending[1]) jumps_p2 = jumps_p2 + 1;
            if (jump_pending[2]) jumps_p3 = jumps_p3 + 1;
        end
        #1;
        if (byte_valid) begin
            received = received + 1;
            last_byte = byte_data;
        end
        if (byte_error)
            rx_errors = rx_errors + 1;
    end

    task check;
        input condition;
        input [8*100-1:0] label_text;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                failures = failures + 1;
                $display("FAIL: %0s keys=%06b left=%03b right=%03b jump=%03b rx=%0d errors=%0d",
                         label_text, key_down, move_left, move_right, jump_pending, received, rx_errors);
            end
        end
    endtask

`ifdef GAME_ETH_PREVIEW
    task send_uart;
        input [7:0] data;
        input good_stop;
        integer bit_index;
        begin
            uart_rx = 1'b0;
            wait_clocks(UART_CLOCKS_PER_BIT);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                uart_rx = data[bit_index];
                wait_clocks(UART_CLOCKS_PER_BIT);
            end
            uart_rx = good_stop;
            wait_clocks(UART_CLOCKS_PER_BIT);
            uart_rx = 1'b1;
            wait_clocks(UART_CLOCKS_PER_BIT);
        end
    endtask
`endif

    task wait_clocks;
        input integer cycles;
        begin
            repeat (cycles) @(negedge clk);
        end
    endtask

    task reset_inputs;
        begin
            reset = 1'b1;
            wait_clocks(5);
            reset = 1'b0;
            wait_clocks(5);
        end
    endtask

    // 每位共 1008 个像素时钟，约 40 us，数据在 PS/2 下降沿前稳定。
    task send_bit;
        input bit_value;
        begin
            ps2_data = bit_value;
            wait_clocks(252);
            ps2_clk = 1'b0;
            wait_clocks(504);
            ps2_clk = 1'b1;
            wait_clocks(252);
        end
    endtask

    task send_frame;
        input [7:0] value;
        input start_value;
        input parity_value;
        input stop_value;
        integer bit_index;
        begin
            send_bit(start_value);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                send_bit(value[bit_index]);
            send_bit(parity_value);
            send_bit(stop_value);
            ps2_data = 1'b1;
            wait_clocks(16);
        end
    endtask

    task send_byte;
        input [7:0] value;
        begin
            send_frame(value, 1'b0, ~^value, 1'b1);
        end
    endtask

    // 每位精确 100 us，起始相位使同步后至少一段跨过 2520 拍的旧门限。
    task send_slow_byte;
        input [7:0] value;
        reg [10:0] packet;
        integer bit_index;
        begin
            packet = {1'b1, ~^value, value, 1'b0};
            @(negedge clk);
            #16;
            for (bit_index = 0; bit_index < 11; bit_index = bit_index + 1) begin
                ps2_data = packet[bit_index];
                #25000 ps2_clk = 1'b0;
                #50000 ps2_clk = 1'b1;
                #25000;
            end
            wait_clocks(16);
        end
    endtask

    task send_direct;
        input [7:0] value;
        begin
            direct_data = value;
            direct_valid = 1'b1;
            wait_clocks(1);
            direct_valid = 1'b0;
            wait_clocks(1);
        end
    endtask

    task game_frame;
        begin
            frame_tick = 1'b1;
            wait_clocks(1);
            frame_tick = 1'b0;
            wait_clocks(1);
        end
    endtask

    initial begin
        if ($test$plusargs("trace")) begin
            $dumpfile("input.vcd");
            $dumpvars(0, ps2_clk, ps2_data, byte_data, byte_valid, byte_error,
                      key_down, move_left, move_right, pad_n, frame_tick,
                      clear_jumps, reset, jump_pending);
        end

        // 用 10 kHz 的完整帧检查接收余量，选非游戏键以免影响后续按键状态。
        reset_inputs;
        received_before = received;
        errors_before = rx_errors;
        send_slow_byte(8'h5a);
        check(received == received_before + 1 && last_byte === 8'h5a && rx_errors == errors_before,
              "T1-01 10 kHz frame receives one byte without error");
        $display("T1-01 10kHz valid=%0d errors=%0d last=%02h",
                 received - received_before, rx_errors - errors_before, last_byte);

        // F0 后的空闲和下一帧传输合计超过 2 ms，确认松键仍按 break 解释。
        reset_inputs;
        send_byte(A);
        check(key_down[0] === 1'b1, "T2-01 A is held before delayed break");
        send_byte(BREAK_CODE);
        wait_clocks(39060); // 约 1.55 ms 空闲，后续用 10 kHz 发送完整键码。
        errors_before = rx_errors;
        send_slow_byte(A);
        check(key_down[0] === 1'b0 && last_byte === A && rx_errors == errors_before,
              "T2-01 delayed F0 releases A");
        $display("T2-01 gap_clocks=39060 A_held_after_break=%b rx_errors=%0d", key_down[0], rx_errors - errors_before);

        // 空闲数据为高，多出的时钟沿不能占用起始位，也不能清掉已收到的 F0。
        reset_inputs;
        received_before = received;
        errors_before = rx_errors;
        send_bit(1'b1);
        send_byte(A);
        check(received == received_before + 1 && rx_errors == errors_before && key_down[0] === 1'b1,
              "idle-high clock edge before make is ignored");
        send_byte(J);
        send_byte(BREAK_CODE);
        send_bit(1'b1);
        send_byte(A);
        $display("BACKEND-PS2 bytes=%0d errors=%0d keys=%06b last=%02h",
                 received - received_before, rx_errors - errors_before, key_down, last_byte);
        check(received == received_before + 4 && rx_errors == errors_before &&
              key_down === 6'b001000 && last_byte === A, "idle-high clock edge preserves F0 and the other player's key");

        reset_inputs;
        send_byte(A);
        check(key_down === 6'b000001 && last_byte === A, "S1-01 A make on real PS/2 pins");
        send_byte(J);
        send_byte(W);
        send_byte(I);
        send_byte(D);
        send_byte(L);
        check(key_down === 6'b111111, "S1-01 six independent held keys");
        check(move_left === 3'b000 && move_right === 3'b000, "S1-01 opposing directions cancel for each player");
        check(jump_pending === 3'b011, "S1-01 simultaneous jumps are independent");
        send_byte(BREAK_CODE);
        send_byte(D);
        send_byte(BREAK_CODE);
        send_byte(J);
        check(key_down === 6'b110101, "S1-01 F0 clears only the matching key");
        check(move_left === 3'b001 && move_right === 3'b010, "S1-01 other keys remain active");
        $display("S1-01 keys expected=110101 actual=%06b left=%03b right=%03b", key_down, move_left, move_right);

        // 扩展字节故意使用和游戏键相同的尾字节，便于检查前缀隔离。
        send_byte(EXTENDED_CODE);
        send_byte(D);
        send_byte(EXTENDED_CODE);
        send_byte(BREAK_CODE);
        send_byte(A);
        check(key_down === 6'b110101, "S1-02 E0 make and E0 F0 break do not change ordinary keys");
        game_frame;
        check(jump_pending === 3'b000 && jumps_p1 == 1 && jumps_p2 == 1,
              "S1-03 one frame consumes both pending events");
        send_byte(W);
        send_byte(I);
        game_frame;
        check(jump_pending === 3'b000 && jumps_p1 == 1 && jumps_p2 == 1,
              "S1-03 typematic repeat does not create a second jump");
        $display("S1-03 repeat jump totals expected=1,1 actual=%0d,%0d", jumps_p1, jumps_p2);

        // 针对奇校验、停止位、起始位和半帧超时，检查接收恢复。
        reset_inputs;
        received_before = received;
        errors_before = rx_errors;
        send_frame(W, 1'b0, ^W, 1'b1);
        check(received == received_before && rx_errors > errors_before && key_down === 6'b000000,
              "S1-04 bad parity rejected and flagged");
        errors_before = rx_errors;
        send_frame(I, 1'b0, ~^I, 1'b0);
        check(received == received_before && rx_errors > errors_before && jump_pending === 3'b000,
              "S1-04 bad stop rejected and flagged");
        send_frame(8'hFF, 1'b1, 1'b1, 1'b1);
        check(received == received_before, "S1-04 high start produces no valid byte");
        wait_clocks(RX_TIMEOUT_CYCLES + 16);
        errors_before = rx_errors;
        send_bit(1'b0);
        send_bit(1'b1);
        // send_bit 已在最后一个下降沿后走了 756 拍，再检查 200 us 前后各一次。
        wait_clocks(RX_TIMEOUT_CYCLES - 800);
        check(received == received_before && rx_errors == errors_before, "T1-02 partial frame has not timed out below 200 us");
        $display("T1-02 below_200us errors=%0d", rx_errors - errors_before);
        wait_clocks(100);
        check(received == received_before && rx_errors == errors_before + 1, "T1-02 partial frame times out once above 200 us");
        send_byte(J);
        check(last_byte === J && received == received_before + 1 && key_down === 6'b001000,
              "S1-04 next complete frame is decoded");
        $display("T1-02 above_200us errors=%0d recovery=%02h", rx_errors - errors_before, last_byte);
        $display("S1-04 recovery byte expected=%02h actual=%02h", J, last_byte);

        send_byte(BREAK_CODE);
        send_frame(A, 1'b0, ^A, 1'b1);
        send_byte(A);
        check(key_down === 6'b001001, "S1-05 RX error clears a dangling F0");
        // send_byte 返回时已过约 770 拍，在 20 ms 前后各查一次，防止位宽截断或提前清除。
        send_byte(EXTENDED_CODE);
        wait_clocks(PREFIX_TIMEOUT_CYCLES - 800);
        check(inputs.extended_pending === 1'b1, "T2-02 prefix is still active just below 20 ms");
        $display("T2-02 below_20ms pending=%b bits=%0d limit=%0d",
                 inputs.extended_pending, inputs.PREFIX_BITS, inputs.PREFIX_LIMIT);
        wait_clocks(100);
        check(inputs.extended_pending === 1'b0, "T2-02 prefix expires just above 20 ms");
        check(inputs.PREFIX_BITS == 19 && inputs.PREFIX_LIMIT == 503999, "T2-02 full prefix limit fits in 19 bits");
        $display("T2-02 above_20ms pending=%b", inputs.extended_pending);
        send_byte(D);
        check(key_down === 6'b001011, "S1-05 dangling E0 expires");
        send_byte(W);
        send_byte(BREAK_CODE);
        reset_inputs;
        check(key_down === 6'b000000 && jump_pending === 3'b000, "S1-06 reset clears held keys and pending jumps");
        send_byte(L);
        check(key_down === 6'b010000, "S1-06 reset clears the unfinished prefix");

        // 一次 W 按下和松开都发生在两次游戏更新之间。
        jumps_before = jumps_p1;
        game_frame;
        send_byte(W);
        send_byte(BREAK_CODE);
        send_byte(W);
        check(key_down[2] === 1'b0 && jump_pending[0] === 1'b1,
              "S1-07 short press stays pending after release");
        game_frame;
        game_frame;
        check(jumps_p1 == jumps_before + 1 && jump_pending[0] === 1'b0, "S1-07 short press reaches exactly one frame");
        $display("S1-07 frame-gap jump count expected=1 actual=%0d", jumps_p1 - jumps_before);

        // 字节直送仅用于将新的 W 和帧使能精确对齐，验证旧事件和新事件都能交付。
        reset_inputs;
        direct_mode = 1'b1;
        send_direct(W);
        send_direct(BREAK_CODE);
        send_direct(W);
        jumps_before = jumps_p1;
        direct_data = W;
        direct_valid = 1'b1;
        frame_tick = 1'b1;
        wait_clocks(1);
        direct_valid = 1'b0;
        frame_tick = 1'b0;
        check(jumps_p1 == jumps_before + 1 && jump_pending[0] === 1'b1,
              "S1-08 new press set wins when the old event is consumed on the same edge");
        wait_clocks(1);
        game_frame;
        check(jumps_p1 == jumps_before + 2 && jump_pending[0] === 1'b0, "S1-08 the new event reaches the next frame");
        send_direct(I);
        check(jump_pending[1] === 1'b1 && key_down[5] === 1'b1, "S1-08 I event before clear");
        clear_jumps = 1'b1;
        wait_clocks(1);
        clear_jumps = 1'b0;
        send_direct(I);
        check(jump_pending === 3'b000 && key_down[5] === 1'b1,
              "S1-08 level clear removes events while preserving held-key state");
        $display("S1-08 coincident press jump count expected=2 actual=%0d", jumps_p1 - jumps_before);

        direct_mode = 1'b0;
        reset_inputs;
        jumps_before = jumps_p3;
        pad_n = 3'b010;
        wait_clocks(30);
        pad_n = 3'b111;
        wait_clocks(20);
        pad_n = 3'b010;
        wait_clocks(DEBOUNCE_CYCLES - 8);
        check(move_left[2] === 1'b0 && jump_pending[2] === 1'b0, "S1-09 bounce and sub-threshold press ignored");
        wait_clocks(16);
        check(move_left[2] === 1'b1 && jump_pending[2] === 1'b1, "S1-09 stable left and jump accepted after about 8 ms");
        game_frame;
        check(jumps_p3 == jumps_before + 1, "S1-09 genuine hand controller press produces one jump");

        pad_n = 3'b000;
        wait_clocks(DEBOUNCE_CYCLES + 8);
        check(move_left[2] === 1'b0 && move_right[2] === 1'b0 && jump_pending[2] === 1'b0,
              "S1-09 opposite hand controller directions cancel and held jump stays consumed");
        pad_n = 3'b101;
        wait_clocks(DEBOUNCE_CYCLES - 8);
        check(move_right[2] === 1'b0, "S1-09 short release of left and jump is ignored");
        pad_n = 3'b000;
        wait_clocks(16);
        check(move_right[2] === 1'b0 && jump_pending[2] === 1'b0, "S1-09 bounce release and repress produces no jump");
        pad_n = 3'b101;
        wait_clocks(DEBOUNCE_CYCLES + 8);
        check(move_right[2] === 1'b1 && move_left[2] === 1'b0, "S1-09 stable release leaves right active");
        pad_n = 3'b001;
        wait_clocks(DEBOUNCE_CYCLES + 8);
        game_frame;
        check(jumps_p3 == jumps_before + 2 && jump_pending[2] === 1'b0,
              "S1-09 jump is rearmed after a stable release");
        $display("S1-09 hand controller jump count expected=2 actual=%0d threshold_clocks=%0d", jumps_p3 - jumps_before, DEBOUNCE_CYCLES);

        // 从空 pending 开始，让两个 task 在同一拍送出 W make 和帧使能。
        direct_mode = 1'b1;
        pad_n = 3'b111;
        reset_inputs;
        jumps_before = jumps_p1;
        fork
            send_direct(W);
            game_frame;
        join
        check(jumps_p1 == jumps_before && jump_pending === 3'b001,
              "T3-01 same-edge keyboard make is queued, not consumed yet");
        game_frame;
        check(jumps_p1 == jumps_before + 1 && jump_pending === 3'b000,
              "T3-01 next tick consumes keyboard jump");
        game_frame;
        check(jumps_p1 == jumps_before + 1, "T3-01 keyboard jump is not repeated");
        $display("T3-01 keyboard edge total=%0d", jumps_p1 - jumps_before);

        // 手柄先消抖，在第三键即将确认的上升沿对齐帧使能。
        direct_mode = 1'b0;
        reset_inputs;
        jumps_before = jumps_p3;
        pad_n = 3'b011;
        wait (inputs.pad_change[2] === 1'b1);
        @(negedge clk);
        game_frame;
        check(jumps_p3 == jumps_before && jump_pending === 3'b100,
              "T3-02 same-edge controller press is queued, not consumed yet");
        game_frame;
        check(jumps_p3 == jumps_before + 1 && jump_pending === 3'b000,
              "T3-02 next tick consumes controller jump");
        game_frame;
        check(jumps_p3 == jumps_before + 1, "T3-02 controller jump is not repeated");
        $display("T3-02 controller edge total=%0d", jumps_p3 - jumps_before);

        // v3.5: verify PS/2 P3 keys F (left), H (right), T (jump) and jump_held.
        pad_n = 3'b111;
        reset_inputs;
        jumps_before = jumps_p3;
        send_byte(F);
        send_byte(T);
        check(move_left[2] === 1'b1 && move_right[2] === 1'b0 && jump_pending[2] === 1'b1 && jump_held[2] === 1'b1,
              "V35-01 PS/2 F and T drive P3 left, jump_pending and jump_held");
        send_byte(H);
        check(move_left[2] === 1'b0 && move_right[2] === 1'b0 && p3_aim_vertical,
              "V35-02 PS/2 F+H cancel opposing P3 directions and select vertical aim");
        send_byte(BREAK_CODE); send_byte(F);
        check(move_right[2] === 1'b1 && move_left[2] === 1'b0,
              "V35-03 releasing F leaves H active for P3 right");
        game_frame;
        check(jumps_p3 == jumps_before + 1 && jump_pending[2] === 1'b0 && jump_held[2] === 1'b1,
              "V35-04 T jump consumed once while jump_held remains active");
        send_byte(BREAK_CODE); send_byte(T);
        send_byte(BREAK_CODE); send_byte(H);
        check(move_right[2] === 1'b0 && jump_held[2] === 1'b0,
              "V35-05 releasing H and T clears P3 move and jump_held");

        // v4.1: verify PS/2 R (retry) and M (mute toggle) 1-frame edge latches.
        send_byte(R_KEY);
        send_byte(M_KEY);
        check(retry_pending === 1'b1 && mute_pending === 1'b1,
              "V41-01 PS/2 R and M latch retry_pending and mute_pending");
        game_frame;
        check(retry_pending === 1'b0 && mute_pending === 1'b0,
              "V41-02 frame_tick consumes R and M pending latches");
        send_byte(R_KEY);
        send_byte(M_KEY);
        check(retry_pending === 1'b0 && mute_pending === 1'b0,
              "V41-03 typematic repeat while held does not re-trigger R or M");
        send_byte(BREAK_CODE); send_byte(R_KEY);
        send_byte(BREAK_CODE); send_byte(M_KEY);
        send_byte(R_KEY);
        send_byte(M_KEY);
        clear_jumps = 1'b1;
        wait_clocks(1);
        clear_jumps = 1'b0;
        check(retry_pending === 1'b0 && mute_pending === 1'b1,
              "V41-04 clear_jumps clears retry_pending while keeping mute_pending across transitions");
        game_frame;
        check(mute_pending === 1'b0, "V41-05 mute_pending consumed on next frame");

        // The clock filter rejects seven consecutive samples but accepts eight.
        reset_inputs;
        errors_before = rx_errors;
        received_before = received;
        ps2_data = 1'b0;
        wait_clocks(16);
        ps2_clk = 1'b0; wait_clocks(7); ps2_clk = 1'b1;
        wait_clocks(16);
        check(receiver.bit_number == 0, "V50-01 seven-clock low glitch is rejected");
        ps2_clk = 1'b0; wait_clocks(8); ps2_clk = 1'b1;
        wait_clocks(16);
        check(receiver.bit_number == 1, "V50-02 eight-clock low is accepted");
        ps2_data = 1'b1;
        reset_inputs;
        // A transient wrong data value around a real clock edge must not change the data.
        send_bit(1'b0);
        ps2_data = A[0]; wait_clocks(252);
        ps2_clk = 1'b0; wait_clocks(4);
        ps2_data = ~A[0]; wait_clocks(7); ps2_data = A[0];
        wait_clocks(493); ps2_clk = 1'b1; wait_clocks(252);
        send_bit(A[1]); send_bit(A[2]); send_bit(A[3]); send_bit(A[4]);
        send_bit(A[5]); send_bit(A[6]); send_bit(A[7]);
        send_bit(~^A); send_bit(1'b1);
        check(received == received_before + 1 && last_byte == A && rx_errors == errors_before,
              "V50-03 seven-clock data glitch spanning a valid edge preserves the byte");

        send_byte(ARROW_LEFT);
        check(!move_left[1], "V50-04 bare arrow tail is not a P2 key");
        send_byte(EXTENDED_CODE); send_byte(ARROW_LEFT);
        check(move_left == 3'b011, "V50-05 E0 left adds P2 while A still holds P1 left");
        send_byte(J);
        send_byte(EXTENDED_CODE); send_byte(BREAK_CODE); send_byte(ARROW_LEFT);
        check(move_left[1], "V50-06 arrow release leaves P2 letter held");
        send_byte(BREAK_CODE); send_byte(J);
        send_byte(EXTENDED_CODE); send_byte(ARROW_RIGHT);
        check(move_right[1] && !move_left[1], "V50-07 E0 right routes to P2");
        send_byte(EXTENDED_CODE); send_byte(ARROW_UP);
        check(jump_pending == 3'b010 && jump_held == 3'b010, "V50-08 E0 up latches P2 jump");
        game_frame;
        send_byte(EXTENDED_CODE); send_byte(ARROW_UP);
        check(jump_pending == 0 && jump_held == 3'b010, "V50-09 arrow typematic is ignored");
        send_byte(EXTENDED_CODE); send_byte(BREAK_CODE); send_byte(ARROW_UP);
        check(!jump_held[1], "V50-10 extended break rearms P2 jump");

        send_byte(F); send_byte(T); send_byte(ESC_KEY);
        check(key_down == 0 && !move_left[2] && !jump_held[2] && jump_pending == 0,
              "V50-11 Esc clears held and pending PS/2 movement");
        send_byte(BREAK_CODE); send_byte(R_KEY);
        send_byte(D); send_byte(H); send_byte(R_KEY);
        check(key_down == 0 && !move_right[2] && retry_pending, "V50-12 R clears both player key groups and retries");

        send_byte(P_KEY);
        check(pause_pending, "V50-13 P latches pause");
        game_frame;
        send_byte(P_KEY);
        check(!pause_pending, "V50-14 holding P cannot re-toggle pause");
        send_byte(BREAK_CODE); send_byte(P_KEY); send_byte(P_KEY);
        check(pause_pending, "V50-15 releasing P rearms pause");

`ifdef GAME_ETH_PREVIEW
        reset_inputs;
        send_uart(8'h81, 1'b1);
        send_uart(8'hff, 1'b1);
        check(pc_keys_down == 12'hfc1 && pause_pending && uart_pauses == 1,
              "V50-16 UART decodes all 12 bits and pause edge");
        game_frame;
        send_uart(8'hff, 1'b1);
        check(!pause_pending && uart_pauses == 1, "V50-17 a UART held P refresh is not a new edge");
        send_uart(8'hdf, 1'b1);
        check(pc_keys_down[11:6] == 6'h1f, "V50-18 legacy Byte 1 holds other keys and releases P");
        send_uart(8'he0, 1'b0);
        check(pc_keys_down[11:6] == 6'h1f && uart_pauses == 1, "V50-19 UART framing error cannot change keys");
        send_uart(8'he0, 1'b1);
        check(pc_keys_down[11:6] == 6'h20 && pause_pending && uart_pauses == 2,
              "V50-20 valid E0 packet rearms pause");
        wait_clocks(UART_TIMEOUT_CLOCKS);
        check(pc_keys_down == 0, "V50-21 lost UART sender releases both groups including P");
        send_byte(F);
        send_uart(8'hc2, 1'b1);
        check(p3_aim_vertical && !move_left[2] && !move_right[2],
              "V50-22 PS/2 F plus UART H select vertical aim without moving");
        send_uart(8'hc0, 1'b1);
        check(!p3_aim_vertical && move_left[2], "V50-23 releasing UART H restores PS/2 left");
`endif

        if (failures == 0)
            $display("PASS: tb_input checks=%0d", checks);
        else
            $display("FAIL: tb_input failures=%0d checks=%0d", failures, checks);
        $finish;
    end

    initial begin
        #200000000;
        $display("FAIL: tb_input watchdog");
        $finish;
    end
endmodule

`default_nettype wire
