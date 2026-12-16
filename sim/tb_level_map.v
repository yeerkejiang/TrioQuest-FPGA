`timescale 1ns / 1ps
module tb_level_map;
    reg [2:0] level = 0;
    reg passage_open = 0, crack_broken = 0;
    wire [299:0] solid_tiles, crack_tiles;
    wire [29:0] star_x, star_y, spawn_x, boss_plate_x, boss_plate_y;
    wire [9:0] exit_y;
    wire [1:0] blue_wall_lethal, mplat_present;
    wire turret_present;
    integer stage;

    level_map dut (
        .level(level), .passage_open(passage_open), .crack_broken(crack_broken),
        .stars_taken(3'b0), .color_open(3'b0),
        .solid_tiles(solid_tiles), .crack_tiles(crack_tiles), .star_x(star_x), .star_y(star_y),
        .spawn_x(spawn_x), .exit_y(exit_y), .blue_wall_lethal(blue_wall_lethal),
        .mplat_present(mplat_present), .turret_present(turret_present),
        .boss_plate_x(boss_plate_x), .boss_plate_y(boss_plate_y)
    );
    task check;
        input ok;
        input [511:0] message;
        begin
            if (ok !== 1'b1) begin
                $display("FAIL: tb_level_map L%0d %0s", level, message);
                $finish;
            end
        end
    endtask

    initial begin
        level = 1; #10;
        check(solid_tiles[289 +: 4] == 0 && crack_tiles[215] && blue_wall_lethal == 2'b11, "L1 bridge initially missing");
        check(star_x == {10'd496, 10'd144, 10'd256}, "L1 stars are stored in Gold/Cyan/Red order");
        passage_open = 1; crack_broken = 1; #10;
        check(solid_tiles[289 +: 4] == 4'hf && crack_tiles == 0, "bridge and broken wall update geometry");
        passage_open = 0; crack_broken = 0;
        for (stage = 2; stage <= 5; stage = stage + 1) begin
            level = stage; #10;
            check((^solid_tiles !== 1'bx) && (star_x != 0) && (star_y != 0), "map and stars valid");
            case (stage)
                2: check(mplat_present == 2'b11, "L2 has two moving platforms");
                3: check(turret_present, "L3 has a turret");
                4: check(star_y[9:0] == 10'd116, "L4 red star is at the inverted ceiling");
                5: check(spawn_x[9:0] == 10'd16 && exit_y == 10'd288 &&
                         boss_plate_x[9:0] == 10'd328 && boss_plate_y[19:10] == 10'd288,
                         "L5 spawn, exit and Boss plates");
            endcase
        end
        $display("PASS: tb_level_map five maps and L1 changes");
        $finish;
    end
endmodule
