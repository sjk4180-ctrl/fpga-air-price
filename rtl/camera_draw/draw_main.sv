`timescale 1ns / 1ps

module draw_main #(
    parameter logic [7:0] JUMP_TH_X = 8'd20,
    parameter logic [6:0] JUMP_TH_Y = 7'd20
) (
    input logic clk,
    input logic reset,
    input logic draw_en,
    input logic draw_start,
    input logic pen_seen,
    input logic frame_done,
    input logic canvas_clear,
    input logic [8:0] i_pen_x,
    input logic [7:0] i_pen_y,
    input logic [2:0] i_pen_color,
    input  logic [2:0]  i_bram_rdata,   // bram_re 요청에 대한 이전 칸 색 (BRAM 1클럭 레이턴시)
    output logic [14:0] o_bram_addr,  // 160x120 캔버스 주소 (0 ~ 19199)
    output logic [2:0] o_pen_color,
    output logic [2:0] o_old_color,
    output logic [7:0] o_pen_x,
    output logic [6:0] o_pen_y,
    output logic cell_en,
    output logic bram_re,
    output logic bram_we,
    output logic draw_busy
);

    // [FIX] S_WAIT 추가: bram_re가 레지스터 출력이라 BRAM 데이터는 S_READ 다음다음 클럭에 유효
    //       (기존에는 S_STEP에서 이전 칸의 데이터를 읽어 o_old_color가 1칸 밀렸음)
    typedef enum logic [2:0] {
        S_IDLE,
        S_INIT,
        S_READ,
        S_WAIT,
        S_STEP,
        S_CALC
    } state_t;

    state_t state, next_state;

    // 마지막 캔버스 쓰기와 셀 집계가 끝나면 S_IDLE로 돌아온다.
    assign draw_busy = (state != S_IDLE);

    // 320x240 -> 160x120 좌표 변환 (>> 1)
    logic [7:0] cur_cx;
    logic [6:0] cur_cy;
    assign cur_cx = i_pen_x[8:1];
    assign cur_cy = i_pen_y[7:1];

    // 이전 확정 좌표 및 현재 프레임 목표 좌표
    logic has_prev;
    logic [7:0] pen_x_prev, pen_x_reg;
    logic [6:0] pen_y_prev, pen_y_reg;
    logic [2:0] pen_color_reg;

    // 캔버스 출력 좌표 및 브레젠험 상태 레지스터 (always_ff 전용)
    logic        [ 7:0] canvas_x;
    logic        [ 6:0] canvas_y;
    logic signed [ 9:0] line_x;      // |dx|
    logic signed [ 9:0] line_y;      // |dy|
    logic signed [ 9:0] step_x;      // +1 / -1
    logic signed [ 9:0] step_y;      // +1 / -1
    logic signed [10:0] line_value;  // err = dx - dy (표준 정수 브레젠험)

    // 좌표 튐 판별 및 그리기 가능 조건
    logic        [ 7:0] diff_x;
    logic        [ 6:0] diff_y;
    logic               pen_color_valid;
    logic               can_draw;
    logic               jump_detected;

    assign diff_x          = (cur_cx >= pen_x_prev) ? (cur_cx - pen_x_prev) : (pen_x_prev - cur_cx);
    assign diff_y          = (cur_cy >= pen_y_prev) ? (cur_cy - pen_y_prev) : (pen_y_prev - cur_cy);
    assign pen_color_valid = (i_pen_color >= 3'd1) && (i_pen_color <= 3'd4);  // [FIX] 규칙서: 1~4만 유효
    assign can_draw        = draw_en && draw_start && pen_seen && pen_color_valid;
    assign jump_detected   = (diff_x > JUMP_TH_X) || (diff_y > JUMP_TH_Y);

    // 160x120 캔버스 주소 계산 (y * 160 + x = (y << 7) + (y << 5) + x)
    logic [14:0] calc_addr;
    assign calc_addr = ({8'd0, canvas_y} << 7) + ({8'd0, canvas_y} << 5) + {7'd0, canvas_x};

    // 조합 논리 계산 결과 (always_comb 전용)
    logic signed [9:0] x0_s, y0_s, x1_s, y1_s;
    logic signed [9:0] abs_dx, abs_dy;
    logic signed [11:0] err2;
    logic signed [9:0] raw_x, raw_y;
    logic signed [10:0] calc_err;
    logic        [ 7:0] next_canvas_x;
    logic        [ 6:0] next_canvas_y;
    logic               line_end;

    assign line_end = (canvas_x == pen_x_reg) && (canvas_y == pen_y_reg);

    always_comb begin
        next_state = state;
        x0_s       = signed'({2'b00, pen_x_prev});
        y0_s       = signed'({3'b000, pen_y_prev});
        x1_s       = signed'({2'b00, pen_x_reg});
        y1_s       = signed'({3'b000, pen_y_reg});
        abs_dx     = (x1_s >= x0_s) ? (x1_s - x0_s) : (x0_s - x1_s);
        abs_dy     = (y1_s >= y0_s) ? (y1_s - y0_s) : (y0_s - y1_s);

        // [FIX] 브레젠험 스텝 계산을 표준 전 방향(8 octant) 정수 알고리즘으로 교체
        //   e2 = 2*err
        //   if (e2 > -dy) { err -= dy; x += sx; }
        //   if (e2 <  dx) { err += dx; y += sy; }
        //   기존 식은 수평선/완만한 선에서 y가 목표를 지나쳐 S_CALC 종료 조건에
        //   영원히 도달하지 못하는 문제가 있었음 (예: (50,60)->(60,60))
        err2     = 12'(line_value) <<< 1;
        raw_x    = signed'({2'b00, canvas_x});
        raw_y    = signed'({3'b000, canvas_y});
        calc_err = line_value;

        if (err2 > -12'(line_y)) begin
            calc_err = calc_err - 11'(line_y);
            raw_x    = raw_x + step_x;
        end
        if (err2 < 12'(line_x)) begin
            calc_err = calc_err + 11'(line_x);
            raw_y    = raw_y + step_y;
        end

        // 정상 동작 시 시작~끝 사각형 안에서만 움직이지만, 안전용 클램프 유지
        if (raw_x < 10'sd0) next_canvas_x = 8'd0;
        else if (raw_x > 10'sd159) next_canvas_x = 8'd159;
        else next_canvas_x = raw_x[7:0];

        if (raw_y < 10'sd0) next_canvas_y = 7'd0;
        else if (raw_y > 10'sd119) next_canvas_y = 7'd119;
        else next_canvas_y = raw_y[6:0];

        case (state)
            S_IDLE: begin
                if (can_draw && frame_done && has_prev && !jump_detected) begin
                    next_state = S_INIT;
                end
            end
            S_INIT: begin
                next_state = S_READ;
            end
            S_READ: begin
                next_state = S_WAIT;
            end
            S_WAIT: begin
                next_state = S_STEP;
            end
            S_STEP: begin
                next_state = S_CALC;
            end
            S_CALC: begin
                if (line_end) begin
                    next_state = S_IDLE;
                end else begin
                    next_state = S_READ;
                end
            end
            default: begin
                next_state = S_IDLE;
            end
        endcase
    end

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            state         <= S_IDLE;
            has_prev      <= 1'b0;
            pen_x_prev    <= 8'd0;
            pen_y_prev    <= 7'd0;
            pen_x_reg     <= 8'd0;
            pen_y_reg     <= 7'd0;
            pen_color_reg <= 3'd0;
            canvas_x      <= 8'd0;
            canvas_y      <= 7'd0;
            line_x        <= 10'sd0;
            line_y        <= 10'sd0;
            step_x        <= 10'sd0;
            step_y        <= 10'sd0;
            line_value    <= 11'sd0;
            o_bram_addr   <= 15'd0;
            bram_re       <= 1'b0;
            bram_we       <= 1'b0;
            o_pen_x       <= 8'd0;
            o_pen_y       <= 7'd0;
            o_pen_color   <= 3'd0;
            o_old_color   <= 3'd0;
            cell_en       <= 1'b0;
        end else if (canvas_clear) begin
            state      <= S_IDLE;
            has_prev   <= 1'b0;
            line_value <= 11'sd0;
            bram_re    <= 1'b0;
            bram_we    <= 1'b0;
            cell_en    <= 1'b0;
        end else begin
            state   <= next_state;
            // 기본값: 제어 펄스는 해당 단계에서만 1
            bram_re <= 1'b0;
            bram_we <= 1'b0;
            cell_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (!can_draw) begin
                        has_prev   <= 1'b0;
                        line_value <= 11'sd0;
                    end else if (frame_done) begin
                        pen_color_reg <= i_pen_color;

                        if (!has_prev || jump_detected) begin
                            // 첫 점 / 좌표 튐: 선을 잇지 않고 기준점만 저장
                            pen_x_prev <= cur_cx;
                            pen_y_prev <= cur_cy;
                            pen_x_reg  <= cur_cx;
                            pen_y_reg  <= cur_cy;
                            has_prev   <= 1'b1;
                        end else begin
                            pen_x_reg <= cur_cx;
                            pen_y_reg <= cur_cy;
                            canvas_x  <= pen_x_prev;
                            canvas_y  <= pen_y_prev;
                        end
                    end
                end

                S_INIT: begin
                    line_x     <= abs_dx;
                    line_y     <= abs_dy;
                    step_x     <= (x0_s < x1_s) ? 10'sd1 : -10'sd1;
                    step_y     <= (y0_s < y1_s) ? 10'sd1 : -10'sd1;
                    line_value <= 11'(abs_dx) - 11'(abs_dy);  // [FIX] err0 = dx - dy
                end

                S_READ: begin
                    // 현재 칸 주소로 이전 색 읽기 요청
                    o_bram_addr <= calc_addr;
                    bram_re     <= 1'b1;
                end

                S_WAIT: begin
                    // BRAM이 이번 클럭 끝에 데이터 출력 (1클럭 레이턴시)
                end

                S_STEP: begin
                    // 이전 색(i_bram_rdata) 수신 및 쓰기/카운트 수행
                    o_pen_x     <= canvas_x;
                    o_pen_y     <= canvas_y;
                    o_pen_color <= pen_color_reg;
                    o_old_color <= i_bram_rdata;

                    if (pen_color_reg != 3'd0) begin
                        bram_we <= 1'b1;
                        cell_en <= 1'b1;
                    end
                end

                S_CALC: begin
                    if (line_end) begin
                        pen_x_prev <= pen_x_reg;
                        pen_y_prev <= pen_y_reg;
                    end else begin
                        canvas_x   <= next_canvas_x;
                        canvas_y   <= next_canvas_y;
                        line_value <= calc_err;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
