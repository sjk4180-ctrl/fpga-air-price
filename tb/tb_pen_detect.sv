`timescale 1ns / 1ps

// pen_detect 테스트벤치
// - 카메라처럼 320x240 RGB565 프레임을 픽셀 2클럭에 1개씩 넣고, 펜 위치·색 검출 결과를 확인합니다.
// - 회색 배경 위에 30x30 색 사각형(펜)을 놓고, 같은 위치를 2프레임씩 보냅니다.
//   1번째 프레임: 16x16 셀 중심 좌표 / 2번째 프레임부터: 펜 픽셀의 평균(무게중심) 좌표
// - 3x3 소금 노이즈(점 1개짜리 빨간 픽셀)를 흩뿌려 noise_filter가 걸러내는지도 확인합니다.

module tb_pen_detect ();

    localparam int W = 320, H = 240;
    // RGB565 색 (classify_color 기준을 통과하는 값)
    localparam logic [15:0] BG    = {5'd20, 6'd40, 5'd20};  // 회색 배경 -> NONE
    localparam logic [15:0] RED   = {5'd31, 6'd0,  5'd0};
    localparam logic [15:0] GREEN = {5'd5,  6'd40, 5'd15};
    localparam logic [15:0] BLUE  = {5'd8,  6'd20, 5'd31};

    logic clk = 0, pclk = 0, reset = 1, pclk_reset = 1;
    logic        we;
    logic [16:0] waddr;
    logic [15:0] wdata;
    logic [8:0]  pen_x;
    logic [7:0]  pen_y;
    logic [2:0]  pen_color;
    logic        pen_seen, frame_done;
    int          errors = 0;

    always #5  clk  = ~clk;   // 100 MHz
    always #20 pclk = ~pclk;  // 25 MHz

    pen_detect dut (.*);

    function automatic logic [15:0] pixel(input int x, y, input logic [15:0] col, input int cx, cy, input bit noise);
        if (col != 16'h0 && x >= cx - 15 && x < cx + 15 && y >= cy - 15 && y < cy + 15) return col;
        if (noise && ((x * 7 + y * 13) % 97 == 0)) return RED;  // 흩어진 점 노이즈
        return BG;
    endfunction

    task automatic send_frame(input logic [15:0] col, input int cx, cy, input bit noise);
        for (int y = 0; y < H; y++) begin
            for (int x = 0; x < W; x++) begin
                @(posedge pclk);
                we    <= 1'b1;
                waddr <= y * W + x;
                wdata <= pixel(x, y, col, cx, cy, noise);
                @(posedge pclk);
                we    <= 1'b0;
            end
        end
        repeat (200) @(posedge pclk);  // vsync 구간
    endtask

    task automatic check(input string name, input logic [15:0] col, input logic [2:0] exp_color,
                         input int cx, cy, input int tol, input bit exp_seen);
        @(posedge clk);
        wait (frame_done);
        @(posedge clk);
        if (!exp_seen) begin
            if (pen_seen) begin
                $display("FAIL [%s] pen_seen=1 (expected no pen)", name); errors++;
            end else $display("PASS [%s] no pen detected", name);
        end else if (!pen_seen || pen_color != exp_color ||
                     pen_x > cx + tol || pen_x + tol < cx || pen_y > cy + tol || pen_y + tol < cy) begin
            $display("FAIL [%s] seen=%0d color=%0d (exp %0d) x=%0d y=%0d (exp %0d,%0d)",
                     name, pen_seen, pen_color, exp_color, pen_x, pen_y, cx, cy);
            errors++;
        end else
            $display("PASS [%s] color=%0d x=%0d y=%0d (expected %0d,%0d)", name, pen_color, pen_x, pen_y, cx, cy);
    endtask

    // 프레임 하나를 보내면서 그 프레임의 결과를 확인
    task automatic frame(input string name, input logic [15:0] col, input logic [2:0] exp_color,
                         input int cx, cy, input int tol, input bit exp_seen, input bit noise);
        fork
            send_frame(col, cx, cy, noise);
            check(name, col, exp_color, cx, cy, tol, exp_seen);
        join
    endtask

    initial begin
        we = 0; waddr = 0; wdata = 0;
        repeat (5) @(posedge pclk);
        reset = 0; pclk_reset = 0;
        repeat (5) @(posedge pclk);

        frame("RED  1st frame (cell center)", RED,   3'd1, 200, 120, 8, 1, 0);
        frame("RED  2nd frame (centroid)   ", RED,   3'd1, 200, 120, 2, 1, 0);
        frame("RED  moved + noise          ", RED,   3'd1, 205, 125, 8, 1, 1);
        frame("RED  moved + noise (avg)    ", RED,   3'd1, 205, 125, 2, 1, 1);
        frame("BLUE 1st frame              ", BLUE,  3'd3,  60,  50, 8, 1, 0);
        frame("BLUE centroid               ", BLUE,  3'd3,  60,  50, 2, 1, 0);
        frame("GREEN 1st frame             ", GREEN, 3'd2, 280, 200, 8, 1, 0);
        frame("GREEN centroid              ", GREEN, 3'd2, 280, 200, 2, 1, 0);
        frame("noise only (no pen)         ", 16'h0, 3'd0,   0,   0, 0, 0, 1);

        if (errors == 0) $display("ALL PASS");
        else $display("%0d ERROR(S)", errors);
        $finish;
    end

endmodule
