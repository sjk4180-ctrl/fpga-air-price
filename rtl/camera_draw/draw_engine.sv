`timescale 1ns / 1ps

module draw_engine (
    input logic clk,
    input logic reset,
    input logic [8:0] pen_x,
    input logic [7:0] pen_y,
    input logic [2:0] pen_color,
    input logic pen_seen,
    input logic frame_done,
    input logic btn_draw,
    input logic canvas_clear,
    input logic draw_en,
    input logic vga_en,
    input logic [9:0] x_pixel,
    input logic [9:0] y_pixel,
    input logic [15:0] fb_rdata,
    input  logic        img_req,      // [FIX] UART 캔버스 읽기 요청 (기존: 미연결 → z)
    input logic [14:0] img_raddr,
    output logic [16:0] fb_raddr,
    output logic [11:0] o_rgb,
    output logic [59:0] cell_cnt,
    output logic clear_done,
    output logic img_rvalid,  // [FIX] UART 읽기 데이터 유효
    output logic [2:0] img_rdata,
    output logic draw_busy
);
    logic w_draw_start;
    logic [7:0] w_pen_x;
    logic [6:0] w_pen_y;  // [FIX] draw_main o_pen_y 폭(7bit)에 맞춤 (기존 8bit)
    logic [2:0] w_pen_color_1, w_pen_color_2, w_canvas_color, w_bram_rdata;
    logic [2:0] w_vga_canvas_color;
    logic w_bram_we, w_bram_re, w_cell_en;
    logic [14:0] w_bram_addr;

    // [FIX] frame_buffer(320x240) 읽기 주소: 640x480 -> 2배 축소, addr = (y>>1)*320 + (x>>1)
    //       framebuffer는 1클럭 읽기 레이턴시 → fb_rdata는 vga_video_mux에서 _d1로 취급
    logic [ 8:0] fb_x;
    logic [ 7:0] fb_y;
    assign fb_x = x_pixel[9:1];
    assign fb_y = y_pixel[8:1];
    assign fb_raddr = vga_en ? (({9'd0, fb_y} << 8) + ({9'd0, fb_y} << 6) + {8'd0, fb_x}) : 17'd0;

    cell_count u_cell_count (
        .clk           (clk),
        .reset         (reset),
        .canvas_clear  (canvas_clear),
        .i_cell_en     (w_cell_en),
        .i_pen_color   (w_pen_color_2),
        .i_canvas_color(w_canvas_color),
        .o_cell_cnt    (cell_cnt)
    );

    draw_selecter u_draw_selecter (
        .clk        (clk),
        .reset      (reset),
        .draw_en    (draw_en),
        .frame_done (frame_done),
        .i_btn_draw (btn_draw),
        .i_pen_color(pen_color),
        .draw_start (w_draw_start),
        .o_pen_color(w_pen_color_1)
    );

    draw_main u_draw_main (
        .clk         (clk),
        .reset       (reset),
        .draw_en     (draw_en),
        .draw_start  (w_draw_start),
        .pen_seen    (pen_seen),
        .frame_done  (frame_done),
        .canvas_clear(canvas_clear),
        .i_pen_x     (pen_x),
        .i_pen_y     (pen_y),
        .i_pen_color (w_pen_color_1),
        .i_bram_rdata(w_bram_rdata),
        .o_bram_addr (w_bram_addr),
        .o_pen_color (w_pen_color_2),
        .o_old_color (w_canvas_color),
        .o_pen_x     (w_pen_x),
        .o_pen_y     (w_pen_y),
        .cell_en     (w_cell_en),
        .bram_re     (w_bram_re),
        .bram_we     (w_bram_we),
        .draw_busy   (draw_busy)
    );

    draw_reader u_draw_reader (
        .clk(clk),
        .reset(reset),
        .canvas_clear(canvas_clear),
        .clear_done(clear_done),
        .i_draw_addr(w_bram_addr),
        .i_bram_re(w_bram_re),
        .i_bram_we         (w_bram_we),       // [FIX] 오탈자 w_brem_we → w_bram_we (BRAM 쓰기가 안 되던 문제)
        .i_pen_color(w_pen_color_2),
        .o_bram_rdata(w_bram_rdata),
        .i_vga_de(vga_en),
        .i_vga_x(x_pixel),
        .i_vga_y(y_pixel[8:0]),
        .o_vga_canvas_valid(),
        .o_vga_canvas_color(w_vga_canvas_color),
        .i_uart_req(img_req),  // [FIX] 미연결 입력(z) → 포트 연결
        .i_img_raddr(img_raddr),
        .o_img_rvalid(img_rvalid),
        .o_img_rdata(img_rdata)
    );

    vga_video_mux u_vga_video_mux (
        .clk(clk),
        .reset(reset),
        .i_vga_de(vga_en),
        .i_vga_x(x_pixel),
        .i_vga_y(y_pixel),
        .i_pen_seen(pen_seen),
        .i_pen_x(pen_x),
        .i_pen_y(pen_y),
        .i_pen_color      (pen_color),        // [FIX] 커서 색 = 인식된 펜 색 (기존: 마지막으로 칠한 색)
        .i_canvas_color_d2(w_vga_canvas_color),
        .i_fb_rdata_d1(fb_rdata),
        .o_vga_rgb(o_rgb)
    );

endmodule

module draw_selecter (
    input logic clk,
    input logic reset,
    input logic draw_en,
    input logic frame_done,
    input  logic       i_btn_draw,   // 디바운스 처리된 버튼 신호 (Active-High 기준)
    input logic [2:0] i_pen_color,
    output logic draw_start,
    output logic [2:0] o_pen_color
);

    logic btn_prev_q;  // 버튼 토글을 위한 이전 값 기억할 register
    logic draw_active_q;  // 그리기 활성화 변수
    logic color_locked_q;  // 색 잠금 활성화 변수
    logic [2:0] locked_color_q;  // 잠금된 색

    // [FIX] 규칙서: 유효 펜 색은 1~4 (5~7 미사용)
    logic pen_color_valid;
    assign pen_color_valid = (i_pen_color >= 3'd1) && (i_pen_color <= 3'd4);

    logic btn_posedge;
    assign btn_posedge = i_btn_draw & ~btn_prev_q;  // 토글을 위한 장치

    assign draw_start  = draw_en && draw_active_q;
    assign o_pen_color = draw_start ? locked_color_q : 3'd0;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            btn_prev_q <= 1'b0;
            draw_active_q  <= 1'b1;  // [FIX] 규칙서 3장: 리셋 직후 draw_active = 1 (그리기 모드)
            color_locked_q <= 1'b0;
            locked_color_q <= 3'd0;
        end else begin
            btn_prev_q <= i_btn_draw;

            if (!draw_en) begin
                // [FIX] 게임 비활성 구간: 다음 라운드를 그리기 모드로 시작하도록 1로 대기
                draw_active_q  <= 1'b1;
                color_locked_q <= 1'b0;
                locked_color_q <= 3'd0;
            end else if (btn_posedge) begin
                if (!draw_active_q) begin
                    // OFF -> ON 전환: 그리기 활성 및 색상 캡처 대기
                    draw_active_q  <= 1'b1;
                    color_locked_q <= 1'b0;
                    if (pen_color_valid) begin
                        locked_color_q <= i_pen_color;
                        color_locked_q <= 1'b1;
                    end
                end else begin
                    // ON -> OFF 전환: 그리기 종료 및 잠금 해제
                    draw_active_q  <= 1'b0;
                    color_locked_q <= 1'b0;
                    locked_color_q <= 3'd0;
                end
            end else if (draw_active_q && !color_locked_q && frame_done && pen_color_valid) begin
                // 버튼을 누른 시점에 색이 아직 0이었다면, 첫 유효 프레임 색을 잠금
                locked_color_q <= i_pen_color;
                color_locked_q <= 1'b1;
            end
            // 그 외 구간에서는 locked_color_q가 별도 대입 없이 기존 값 유지(잠금)
        end
    end

endmodule

module cell_count #(
    // [ADD] 덮어쓰기 시 이전 색 카운트 처리
    //   0 : 새 색만 +1 (게임 규칙서 4장 / 기존 동작)
    //   1 : 새 색 +1, 이전 색 -1 (구조 설계서 v5 5-3: "덮어 칠하면 이전 색 칸이 줄어든다")
    parameter bit DEC_OLD = 1'b0
) (
    input logic clk,
    input logic reset,
    input logic canvas_clear,
    input logic i_cell_en,  // draw_main S_STEP 유효 펄스
    input logic [2:0] i_pen_color,  // 새로 칠하려는 펜 색
    input logic [2:0] i_canvas_color,  // 쓰기 직전에 읽은 기존 칸 색
    output logic [59:0] o_cell_cnt       // {red_cnt[14:0], green_cnt[14:0], blue_cnt[14:0], yellow_cnt[14:0]}
);

    localparam logic [2:0] BACKGROUND = 3'd0;
    localparam logic [2:0] RED = 3'd1;
    localparam logic [2:0] GREEN = 3'd2;
    localparam logic [2:0] BLUE = 3'd3;
    localparam logic [2:0] MAGENTA = 3'd4;
    localparam logic [14:0] CNT_MAX = 15'h7FFF;

    logic [14:0] cnt[1:4];  // cnt[1]=RED, cnt[2]=GREEN, cnt[3]=BLUE, cnt[4]=MAGENTA
    logic is_valid_pen;
    logic is_color_changed;
    logic do_update;

    assign is_valid_pen     = (i_pen_color >= RED) && (i_pen_color <= MAGENTA);  // [FIX] 5~7 제외
    assign is_color_changed = (i_canvas_color != i_pen_color);
    assign do_update        = i_cell_en && (!canvas_clear) && is_valid_pen && is_color_changed;

    // {RED[59:45], GREEN[44:30], BLUE[29:15], MAGENTA[14:0]}
    assign o_cell_cnt = {cnt[1], cnt[2], cnt[3], cnt[4]};

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            for (int c = 1; c <= 4; c++) cnt[c] <= 15'd0;
        end else if (canvas_clear) begin
            for (int c = 1; c <= 4; c++) cnt[c] <= 15'd0;
        end else if (do_update) begin
            for (int c = 1; c <= 4; c++) begin
                if (i_pen_color == 3'(c)) begin
                    // 새 색 +1 (포화: 15bit 넘침 방지)
                    if (cnt[c] != CNT_MAX) cnt[c] <= cnt[c] + 15'd1;
                end else if (DEC_OLD && (i_canvas_color == 3'(c))) begin
                    // 이전 색 -1 (DEC_OLD=1일 때만, 0 아래로 내려가지 않음)
                    if (cnt[c] != 15'd0) cnt[c] <= cnt[c] - 15'd1;
                end
            end
        end
    end

endmodule


module vga_video_mux (
    input logic clk,
    input logic reset,

    // VGA 스캔 좌표 및 표시 유효 신호 (640x480 기준)
    input logic       i_vga_de,
    input logic [9:0] i_vga_x,   // 0 ~ 639
    input logic [9:0] i_vga_y,   // 0 ~ 479

    // 펜 인식 입력 (320x240 기준 좌표 가정)
    input logic i_pen_seen,
    input logic [8:0] i_pen_x,  // 0 ~ 319
    input logic [7:0] i_pen_y,  // 0 ~ 239
    input logic [2:0] i_pen_color, // 현재 인식된 펜 색 (커서 색상 매핑용)

    // draw_reader (160x120 캔버스) 출력: 좌표 대비 2클럭 지연 (BRAM 1 + 출력 레지스터 1)
    input logic [2:0] i_canvas_color_d2,  // 0 = 빈칸, 1~4 = 칠해진 색
    // [FIX] i_canvas_rgb_d1 포트 삭제 (미연결이었음) → 팔레트를 이 모듈 안에서 변환

    // frame_buffer (배경/카메라) 1클럭 지연 데이터
    // RGB565 [15:0] 기준 -> 상위 4bit씩 취해 12bit RGB로 변환 (블렌딩 없음)
    input logic [15:0] i_fb_rdata_d1,

    // 최종 12비트 VGA RGB 출력 (좌표 대비 3클럭 지연)
    output logic [11:0] o_vga_rgb
);

    localparam logic [11:0] CURSOR_COLOR_DEFAULT = 12'hFFF; // 펜 색 미지정 시 흰색 커서

    // 1. 펜 위치를 640x480 VGA 좌표로 환산 (320x240 -> 640x480은 2배)
    logic [9:0] cursor_vga_x;
    logic [9:0] cursor_vga_y;
    logic [9:0] dx, dy;
    logic        cursor_hit_comb;

    // 2. 캔버스 판별 / 팔레트 (i_canvas_color_d2 기준, 조합)
    logic        canvas_hit_d2;
    logic [11:0] canvas_rgb_d2;

    // 3. frame_buffer RGB565 -> 12bit RGB444 (단순 상위 4비트 선택, 섞기 없음)
    logic [11:0] fb_rgb12_d1;
    logic [11:0] fb_rgb12_d2;

    // 4. 커서 색 결정 (현재 펜 색과 맞추되, 0/5~7이면 기본 커서 색)
    logic [11:0] cursor_rgb_comb;
    logic [11:0] cursor_rgb_d1, cursor_rgb_d2;

    // 5. 지연 동기화 신호 [FIX] 캔버스(2클럭 지연)에 맞춰 모든 경로를 2클럭으로 정렬
    logic vga_de_d1, vga_de_d2;
    logic cursor_hit_d1, cursor_hit_d2;

    assign cursor_vga_x = {i_pen_x, 1'b0};  // pen_x * 2 (0 ~ 638)
    assign cursor_vga_y = {1'b0, i_pen_y, 1'b0};  // pen_y * 2 (0 ~ 478)

    // 절대값 거리 계산 (반지름 2픽셀 십자 커서)
    assign dx = (i_vga_x >= cursor_vga_x) ? (i_vga_x - cursor_vga_x) : (cursor_vga_x - i_vga_x);
    assign dy = (i_vga_y >= cursor_vga_y) ? (i_vga_y - cursor_vga_y) : (cursor_vga_y - i_vga_y);

    assign cursor_hit_comb = i_pen_seen && ((dx <= 10'd2 && dy == 10'd0) || (dy <= 10'd2 && dx == 10'd0));

    // RGB565 {R[15:11], G[10:5], B[4:0]} -> {R[15:12], G[10:7], B[4:1]}
    assign fb_rgb12_d1 = {
        i_fb_rdata_d1[15:12], i_fb_rdata_d1[10:7], i_fb_rdata_d1[4:1]
    };

    // 규칙서 표 1: 3bit 색 코드 → 12bit RGB
    function automatic logic [11:0] color_to_rgb(input logic [2:0] code);
        case (code)
            3'd1:    return 12'hF00;  // 빨강
            3'd2:    return 12'h0F0;  // 초록
            3'd3:    return 12'h00F;  // 파랑
            3'd4:    return 12'hF0F;  // 마젠타
            default: return CURSOR_COLOR_DEFAULT;  // 0, 5~7: 기본(흰색)
        endcase
    endfunction

    assign cursor_rgb_comb = color_to_rgb(i_pen_color);
    assign canvas_hit_d2   = (i_canvas_color_d2 != 3'd0);
    assign canvas_rgb_d2   = color_to_rgb(i_canvas_color_d2);

    // 좌표 기준 신호를 2클럭 지연 (draw_reader 캔버스 출력 지연과 동일)
    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            vga_de_d1     <= 1'b0;
            vga_de_d2     <= 1'b0;
            cursor_hit_d1 <= 1'b0;
            cursor_hit_d2 <= 1'b0;
            cursor_rgb_d1 <= CURSOR_COLOR_DEFAULT;
            cursor_rgb_d2 <= CURSOR_COLOR_DEFAULT;
            fb_rgb12_d2   <= 12'h000;
        end else begin
            vga_de_d1     <= i_vga_de;
            vga_de_d2     <= vga_de_d1;
            cursor_hit_d1 <= cursor_hit_comb;
            cursor_hit_d2 <= cursor_hit_d1;
            cursor_rgb_d1 <= cursor_rgb_comb;
            cursor_rgb_d2 <= cursor_rgb_d1;
            fb_rgb12_d2   <= fb_rgb12_d1;
        end
    end

    // 최종 MUX: 색을 섞지 않고 우선순위대로 선택 (Cursor > Canvas > Frame Buffer)
    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            o_vga_rgb <= 12'h000;
        end else if (!vga_de_d2) begin
            o_vga_rgb <= 12'h000;
        end else if (cursor_hit_d2) begin
            o_vga_rgb <= cursor_rgb_d2;
        end else if (canvas_hit_d2) begin
            o_vga_rgb <= canvas_rgb_d2;
        end else begin
            o_vga_rgb <= fb_rgb12_d2;
        end
    end

endmodule

