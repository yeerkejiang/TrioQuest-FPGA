`timescale 1ns / 1ps
`default_nettype none

// One UDP datagram per 320-pixel row packed in exact 12-bit RGB444 (2 pixels -> 3 bytes = 480 bytes).
// - 100 Mb/s (slow_link=0, mode=2): sends all 240 rows every VGA frame (60 FPS).
// - 10 Mb/s  (slow_link=1, mode=3): 8-pass progressive interlace (30 rows/frame, 7.5 full 320x240 FPS, zero dropped rows).
module vga_udp_tx (
    input wire pixel_clk, pixel_reset, active_video, frame_tick,
    input wire [9:0] x, y,
    input wire [11:0] rgb,
    input wire eth_clk, eth_reset, slow_link,
    output reg [1:0] txd,
    output reg txen
);
    // 480-byte single-port-written row mailbox (320 pixels * 12 bits / 8 bits).
    reg [7:0] row_pixels [0:479];
    reg [15:0] frame_id, row_frame;
    reg [7:0] row_number;
    reg [3:0] even_b;
    reg [7:0] odd_gb;
    reg row_valid, request, acknowledge, slow_frame, slow_row;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_sync, req_sync, speed_sync;

    // 100M: every even scanline (!y[0]); 10M: 1 of every 16 scanlines rotating across 8 frames.
    wire sample_row = slow_frame ? (y[3:0] == {frame_id[2:0], 1'b0}) : !y[0];
    wire [7:0] pair_idx = x[9:2];
    wire [8:0] base_addr = {pair_idx, 1'b0} + {1'b0, pair_idx}; // pair_idx * 3 (0..477)
    wire mailbox_free = (ack_sync[1] == request);

    always @(posedge pixel_clk) begin
        if (pixel_reset) begin
            frame_id <= 16'd0;
            row_frame <= 16'd0;
            row_number <= 8'd0;
            even_b <= 4'd0;
            odd_gb <= 8'd0;
            ack_sync <= 2'b00;
            request <= 1'b0;
            row_valid <= 1'b0;
            slow_frame <= 1'b0;
            slow_row <= 1'b0;
            speed_sync <= 2'b00;
        end else begin
            ack_sync <= {ack_sync[0], acknowledge};
            speed_sync <= {speed_sync[0], slow_link};
            if (frame_tick) begin
                slow_frame <= speed_sync[1];
                frame_id <= frame_id + 16'd1;
            end
            if (active_video && sample_row) begin
                if (x == 10'd0)
                    row_valid <= mailbox_free;
                if ((x == 10'd0 && mailbox_free) || (x != 10'd0 && row_valid)) begin
                    if (x[1:0] == 2'd0) begin
                        row_pixels[base_addr] <= rgb[11:4];
                        even_b <= rgb[3:0];
                    end else if (x[1:0] == 2'd2) begin
                        row_pixels[base_addr + 9'd1] <= {even_b, rgb[11:8]};
                        odd_gb <= rgb[7:0];
                    end else if (x[1:0] == 2'd3) begin
                        row_pixels[base_addr + 9'd2] <= odd_gb;
                    end
                end
                if ((x == 10'd639) && row_valid) begin
                    row_frame <= slow_frame ? {3'b000, frame_id[15:3]} : frame_id;
                    row_number <= y[8:1];
                    slow_row <= slow_frame;
                    request <= !request;
                end
            end
        end
    end

    // Ethernet II + IPv4 (limited broadcast) + UDP port 36768 + "NA7V" + 480B RGB444 payload.
    // Wire bytes: 0..7 preamble+SFD, 8..57 50B headers, 58..537 480B pixels -> last_data_byte = 537.
    localparam [2:0] IDLE = 3'd0, FRAME = 3'd1, FCS = 3'd2, GAP = 3'd3;
    localparam [9:0] LAST_DATA_BYTE = 10'd537;
    reg [2:0] state;
    reg slow_symbol_rate;
    reg [3:0] symbol_divider;
    reg [9:0] byte_index;
    reg [1:0] dibit_index;
    reg [5:0] count;
    reg [31:0] crc;
    reg [7:0] packet_byte;
    reg [7:0] next_byte;
    wire [1:0] dibit = packet_byte[{dibit_index, 1'b0} +: 2];

    function [31:0] crc_dibit;
        input [31:0] previous;
        input [1:0] data;
        reg [31:0] first_bit;
        begin
            first_bit = (previous >> 1) ^ ((previous[0] ^ data[0]) ? 32'hedb88320 : 32'd0);
            crc_dibit = (first_bit >> 1) ^ ((first_bit[0] ^ data[1]) ? 32'hedb88320 : 32'd0);
        end
    endfunction

    function [7:0] header_byte;
        input [5:0] index;
        input is_slow;
        begin
            case (index)
                6'd0:  header_byte = 8'hff;
                6'd1:  header_byte = 8'hff;
                6'd2:  header_byte = 8'hff;
                6'd3:  header_byte = 8'hff;
                6'd4:  header_byte = 8'hff;
                6'd5:  header_byte = 8'hff;
                6'd6:  header_byte = 8'h02;
                6'd7:  header_byte = 8'h00;
                6'd8:  header_byte = 8'h00;
                6'd9:  header_byte = 8'h00;
                6'd10: header_byte = 8'h00;
                6'd11: header_byte = 8'h01;
                6'd12: header_byte = 8'h08;
                6'd13: header_byte = 8'h00;
                6'd14: header_byte = 8'h45;
                6'd15: header_byte = 8'h00;
                6'd16: header_byte = 8'h02; // IP total length = 20 + 8 + 8 + 480 = 516 (0x0204)
                6'd17: header_byte = 8'h04;
                6'd18: header_byte = 8'h00;
                6'd19: header_byte = 8'h00;
                6'd20: header_byte = 8'h40;
                6'd21: header_byte = 8'h00;
                6'd22: header_byte = 8'h40;
                6'd23: header_byte = 8'h11;
                6'd24: header_byte = 8'h41; // IPv4 header checksum = 0x419E
                6'd25: header_byte = 8'h9e;
                6'd26: header_byte = 8'ha9;
                6'd27: header_byte = 8'hfe;
                6'd28: header_byte = 8'h4d;
                6'd29: header_byte = 8'h4d;
                6'd30: header_byte = 8'hff;
                6'd31: header_byte = 8'hff;
                6'd32: header_byte = 8'hff;
                6'd33: header_byte = 8'hff;
                6'd34: header_byte = 8'h8f; // UDP src port 36768
                6'd35: header_byte = 8'ha0;
                6'd36: header_byte = 8'h8f; // UDP dst port 36768
                6'd37: header_byte = 8'ha0;
                6'd38: header_byte = 8'h01; // UDP length = 8 + 8 + 480 = 496 (0x01F0)
                6'd39: header_byte = 8'hf0;
                6'd40: header_byte = 8'h00;
                6'd41: header_byte = 8'h00;
                6'd42: header_byte = 8'h4e; // "NA7V"
                6'd43: header_byte = 8'h41;
                6'd44: header_byte = 8'h37;
                6'd45: header_byte = 8'h56;
                6'd46: header_byte = row_frame[15:8];
                6'd47: header_byte = row_frame[7:0];
                6'd48: header_byte = row_number;
                6'd49: header_byte = is_slow ? 8'd3 : 8'd2; // 2=100M RGB444 320x240, 3=10M RGB444 320x240
                default: header_byte = 8'd0;
            endcase
        end
    endfunction

    wire [9:0] following_byte = byte_index + 10'd1;
    wire [9:0] payload_offset = following_byte - 10'd58;
    always @* begin
        if (following_byte < 10'd7)
            next_byte = 8'h55;
        else if (following_byte == 10'd7)
            next_byte = 8'hd5;
        else if (following_byte < 10'd58)
            next_byte = header_byte(following_byte[5:0] - 6'd8, slow_row);
        else if (following_byte <= LAST_DATA_BYTE)
            next_byte = row_pixels[payload_offset[8:0]];
        else
            next_byte = 8'd0;
    end

    // The PHY samples on the rising edge of the forwarded 50 MHz clock.
    always @(negedge eth_clk) begin
        if (eth_reset) begin
            req_sync <= 2'b00;
            acknowledge <= 1'b0;
            state <= IDLE;
            slow_symbol_rate <= 1'b0;
            symbol_divider <= 4'd0;
            byte_index <= 10'd0;
            dibit_index <= 2'd0;
            count <= 6'd0;
            packet_byte <= 8'd0;
            crc <= 32'd0;
            txd <= 2'b00;
            txen <= 1'b0;
        end else begin
            req_sync <= {req_sync[0], request};
            // At 10 Mb/s each transmitted dibit is held for ten clocks.
            if (symbol_divider != 4'd0) begin
                symbol_divider <= symbol_divider - 4'd1;
            end else begin
                symbol_divider <= slow_symbol_rate ? 4'd9 : 4'd0;
                txd <= 2'b00;
                txen <= 1'b0;
                case (state)
                    IDLE: if (req_sync[1] != acknowledge) begin
                        slow_symbol_rate <= slow_link;
                        symbol_divider <= 4'd0;
                        packet_byte <= 8'h55;
                        byte_index <= 10'd0;
                        dibit_index <= 2'd0;
                        crc <= 32'hffffffff;
                        state <= FRAME;
                    end
                    FRAME: begin
                        txen <= 1'b1;
                        txd <= dibit;
                        if (byte_index >= 10'd8)
                            crc <= crc_dibit(crc, dibit);
                        dibit_index <= dibit_index + 2'd1;
                        if (dibit_index == 2'd3) begin
                            byte_index <= following_byte;
                            packet_byte <= next_byte;
                            if (byte_index == LAST_DATA_BYTE) begin
                                count <= 6'd0;
                                state <= FCS;
                            end
                        end
                    end
                    FCS: begin
                        txen <= 1'b1;
                        txd <= ~crc[1:0];
                        crc <= crc >> 2;
                        count <= count + 6'd1;
                        if (count == 6'd15) begin
                            count <= 6'd0;
                            acknowledge <= req_sync[1];
                            state <= GAP;
                        end
                    end
                    GAP: begin
                        count <= count + 6'd1;
                        if (count == 6'd47)
                            state <= IDLE;
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end
endmodule

`default_nettype wire
