`timescale 1ns / 1ps
//==============================================================================
// ⑤ judge_v2 : 승자 판정 + 오차 비율 차등 점수 (AIR PRICE)
//   v1(judge.sv)과 판정 규칙/타이밍은 같고, 승점 분배만 차등으로 바뀜
//   - err_pX = |guess_pX - final_value|, 오차가 작은 쪽 승리
//   - winner : 0 판정 없음, 1 P1, 2 P2, 3 공동 승리
//   - 미제출 플레이어 err = ERR_NONE(17'h1FFFF), 패배 처리
//   - 승자만 점수를 받고, 점수는 승자의 오차 비율로 결정 (패자/미제출 0점)
//       오차 0 (정확히 맞힘)          : +3
//       오차 <= final_value * 5%     : +2   (NEAR_PCT 로 조정)
//       그 외 (이겼지만 멀리 빗나감)  : +1
//     공동 승리면 둘 다 오차가 같으므로 같은 점수를 받음
//   - 나눗셈 없이 비교: err*100 <= final_value*NEAR_PCT
//     (상수 곱셈이라 합성 시 shift/add 로 풀림)
//   - pts_p1/p2 : 이번 판에 받은 점수 (0~3), 다음 판정까지 유지
//   - score_p1/p2 : 누적 승점 (255 포화, reset 때만 0)
//   - 지연: judge_start 후 3클럭 뒤 judge_done (100MHz 기준 30ns)
//==============================================================================
module judge_v2 #(
    parameter int NEAR_PCT = 5      // +2 점 기준 오차 비율 (%)
) (
    input  logic        clk,
    input  logic        reset,
    // ⑥ 컨트롤 유닛
    input  logic        judge_start,
    output logic        judge_done,
    // ③ 그림 값 계산
    input  logic [16:0] final_value,
    // ④ UART (PC 예측값)
    input  logic [16:0] guess_p1,
    input  logic [16:0] guess_p2,
    input  logic [ 1:0] guess_valid,
    // ④ UART 로 보낼 결과
    output logic [16:0] err_p1,
    output logic [16:0] err_p2,
    output logic [ 1:0] winner,
    output logic [16:0] o_final_value,
    // v2 추가: 이번 판 획득 점수
    output logic [ 1:0] pts_p1,
    output logic [ 1:0] pts_p2,
    // 누적 승점
    output logic [ 7:0] score_p1,
    output logic [ 7:0] score_p2
);
    localparam logic [16:0] ERR_NONE = 17'h1FFFF;

    localparam logic [1:0] W_NONE = 2'd0;
    localparam logic [1:0] W_P1   = 2'd1;
    localparam logic [1:0] W_P2   = 2'd2;
    localparam logic [1:0] W_TIE  = 2'd3;

    typedef enum logic [1:0] {
        IDLE,
        CALC,   // 오차 계산
        CMP,    // 오차 비교 → 승자, 점수 결정
        DONE    // 승점 누적 + judge_done 펄스
    } state_t;

    state_t state;

    logic [16:0] r_final, r_g1, r_g2;
    logic [ 1:0] r_valid;

    function automatic logic [16:0] abs_diff(input logic [16:0] a,
                                             input logic [16:0] b);
        return (a >= b) ? (a - b) : (b - a);
    endfunction

    // 오차 등급 → 점수 (3/2/1). 17bit * 100 은 24bit 안에 들어감
    function automatic logic [1:0] grade(input logic [16:0] err,
                                         input logic [16:0] fv);
        logic [24:0] lhs, rhs;
        lhs = err * 25'd100;
        rhs = fv  * NEAR_PCT;
        if (err == 17'd0)    return 2'd3;
        else if (lhs <= rhs) return 2'd2;
        else                 return 2'd1;
    endfunction

    // 포화 덧셈
    function automatic logic [7:0] sat_add(input logic [7:0] s, input logic [1:0] p);
        logic [8:0] t;
        t = s + p;
        return t[8] ? 8'hFF : t[7:0];
    endfunction

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            state         <= IDLE;
            r_final       <= '0;
            r_g1          <= '0;
            r_g2          <= '0;
            r_valid       <= '0;
            err_p1        <= '0;
            err_p2        <= '0;
            winner        <= W_NONE;
            o_final_value <= '0;
            pts_p1        <= '0;
            pts_p2        <= '0;
            judge_done    <= 1'b0;
            score_p1      <= '0;
            score_p2      <= '0;
        end else begin
            judge_done <= 1'b0;
            case (state)
                IDLE: begin
                    if (judge_start) begin
                        r_final <= final_value;
                        r_g1    <= guess_p1;
                        r_g2    <= guess_p2;
                        r_valid <= guess_valid;
                        state   <= CALC;
                    end
                end

                CALC: begin
                    err_p1        <= r_valid[0] ? abs_diff(r_g1, r_final) : ERR_NONE;
                    err_p2        <= r_valid[1] ? abs_diff(r_g2, r_final) : ERR_NONE;
                    o_final_value <= r_final;
                    state         <= CMP;
                end

                CMP: begin
                    pts_p1 <= 2'd0;
                    pts_p2 <= 2'd0;
                    case (r_valid)
                        2'b00: winner <= W_NONE;
                        2'b01: begin
                            winner <= W_P1;
                            pts_p1 <= grade(err_p1, r_final);
                        end
                        2'b10: begin
                            winner <= W_P2;
                            pts_p2 <= grade(err_p2, r_final);
                        end
                        default: begin
                            if (err_p1 < err_p2) begin
                                winner <= W_P1;
                                pts_p1 <= grade(err_p1, r_final);
                            end else if (err_p2 < err_p1) begin
                                winner <= W_P2;
                                pts_p2 <= grade(err_p2, r_final);
                            end else begin
                                winner <= W_TIE;
                                pts_p1 <= grade(err_p1, r_final);
                                pts_p2 <= grade(err_p2, r_final);
                            end
                        end
                    endcase
                    state <= DONE;
                end

                DONE: begin
                    score_p1   <= sat_add(score_p1, pts_p1);
                    score_p2   <= sat_add(score_p2, pts_p2);
                    judge_done <= 1'b1;
                    state      <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
