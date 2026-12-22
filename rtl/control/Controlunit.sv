`timescale 1ns / 1ps

module Controlunit (
    input  logic        clk,                // 클록 입력
    input  logic        btn_start,          // FPGA단에서의 시작 버튼 입력
    input  logic        reset,              // FPGA 리셋
    input  logic        pc_start,           // PC 단에서의 시작 버튼 입력
    input  logic [ 3:0] pc_round_limit,     // PC 시작 명령이 지정한 총 라운드 수
    input  logic        clear_done,         // canvas clear 완료 여부 수신
    input  logic        calc_done,          // 값 계산 완료 여부 수신
    input  logic        send_img_done,      // UART 이미지 전송 완료
    input  logic        guess_done,         // PC 예측 제출 마감
    input  logic        judge_done,         // 승자 판정 완료 여부 수신
    input  logic        send_result_done,   // 결과 송신 완료 여부 수신
    input  logic        tick_10ms,          // 10ms 틱 수신
    output logic        canvas_clear,       // 그려진 그림 삭제 신호 송신
    output logic        draw_en,            // 그림 그리기 가능 여부 송신
    output logic        coef_gen,           // 색상 별 랜덤 계수 생성 신호 송신
    output logic        calc_start,         // 값 계산 시작 신호 송신
    output logic        send_img_start,     // UART 이미지 전송 시작
    output logic        guess_input_open,   // 예측값과 마감 명령을 받을 수 있는 구간
    output logic        judge_start,        // 결과 판정 시작 송신
    output logic        send_result_start,  // 결과 송신 시작 송신
    output logic [6:0]  msec,
    output logic [5:0]  sec,
    output logic [15:0] led,                // 현재 라운드 번호만큼 LED 점등
    input  logic        draw_busy,          // 진행 중인 선의 캔버스 쓰기 및 집계가 남아 있음
    output logic [ 2:0] state_code          // DRAW 이외 상태의 FND 표시
);

    typedef enum logic [2:0] {
        IDLE, READY, DRAW, CALC, SEND_IMG, JUDGE, SEND_RESULT, DONE
    } state_t;

    localparam logic [12:0] DRAW_TICKS = 13'd6000;

    state_t state, nxt_state;
    logic [12:0] timecounter;
    logic [3:0] round_count, round_limit;
    logic calc_issued, judge_issued;
    logic btn_start_d, btn_start_pressed;

    assign msec = timecounter % 100;
    assign sec = timecounter / 100;
    assign draw_en = (state == DRAW);
    assign state_code = state;
    assign coef_gen = (state == READY) && canvas_clear;
    assign guess_input_open = (state == JUDGE) && !judge_issued;
    assign led = (16'h0001 << round_count) - 16'd1;
    assign btn_start_pressed = btn_start && !btn_start_d;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            state             <= IDLE;
            timecounter       <= DRAW_TICKS;
            round_count       <= 0;
            round_limit       <= 0;
            calc_issued       <= 1'b0;
            judge_issued      <= 1'b0;
            btn_start_d       <= 1'b0;
            canvas_clear      <= 1'b0;
            calc_start        <= 1'b0;
            send_img_start    <= 1'b0;
            judge_start       <= 1'b0;
            send_result_start <= 1'b0;
        end else begin
            state <= nxt_state;
            btn_start_d <= btn_start;

            // 시작 신호는 한 클럭만 유지한다.
            // Clear at round start and after the last result has finished transmitting.
            canvas_clear      <= ((state != READY) && (nxt_state == READY)) ||
                                 ((state == SEND_RESULT) && (nxt_state == DONE) &&
                                  (round_count == round_limit));
            send_img_start    <= (state == CALC) && (nxt_state == SEND_IMG);
            judge_start       <= guess_input_open && guess_done;
            judge_issued      <= (state == JUDGE) && (judge_issued || guess_done);
            send_result_start <= (state == JUDGE) && (nxt_state == SEND_RESULT);

            // CALC에서 마지막 캔버스 쓰기를 기다린 뒤 계산을 한 번만 요청한다.
            calc_start  <= (state == CALC) && !draw_busy && !calc_issued;
            calc_issued <= (state == CALC) && (calc_issued || !draw_busy);

            if (state == READY && clear_done)
                timecounter <= DRAW_TICKS;
            else if (state == DRAW && tick_10ms && timecounter != 0)
                timecounter <= timecounter - 13'd1;

            if (state == IDLE && nxt_state == READY) begin
                round_count <= 4'd1;
                round_limit <= pc_start ? pc_round_limit : 4'd1;
            end else if (state == DONE && nxt_state != DONE) begin
                round_count <= (nxt_state == READY) ? round_count + 4'd1 : 4'd0;
            end
        end
    end

    always_comb begin
        nxt_state = state;
        case (state)
            IDLE: begin // 게임이 시작되어 있지 않은 상태
                if (btn_start_pressed || pc_start) begin
                    nxt_state = READY;
                end
            end
            READY: begin
                if (clear_done)
                    nxt_state = DRAW;
            end
            DRAW: begin
                if (tick_10ms && timecounter == 13'd1)
                    nxt_state = CALC;
            end
            CALC: begin
                if (calc_issued && calc_done)
                    nxt_state = SEND_IMG;
            end
            SEND_IMG: begin
                if (send_img_done)
                    nxt_state = JUDGE;
            end
            JUDGE: begin
                if (judge_issued && judge_done)
                    nxt_state = SEND_RESULT;
            end
            SEND_RESULT: begin
                if (send_result_done)
                    nxt_state = DONE;
            end
            DONE: begin
                if (round_count < round_limit)
                    nxt_state = READY;
                else if (btn_start_pressed)
                    nxt_state = IDLE;
            end
            default: begin
                nxt_state = IDLE;
            end
        endcase
    end
endmodule

module tickgen_10ms (
    input  logic clk,
    input  logic reset,
    input  logic enable,
    output logic tick_10ms
);
    localparam logic [19:0] LAST_COUNT = 20'd999_999;
    logic [19:0] cntr_10ms;

    assign tick_10ms = enable && (cntr_10ms == LAST_COUNT);

    always_ff @(posedge clk or posedge reset) begin
        if (reset)
            cntr_10ms <= 20'd0;
        else if (!enable || tick_10ms)
            cntr_10ms <= 20'd0;
        else
            cntr_10ms <= cntr_10ms + 20'd1;
    end
endmodule

module pc_link_watchdog #(
    parameter logic [9:0] HEARTBEAT_TICKS = 10'd300,
    parameter logic [9:0] RECONNECT_TICKS = 10'd1000
) (
    input  logic clk,
    input  logic reset,
    input  logic tick_10ms,
    input  logic arm,
    input  logic game_active,
    input  logic heartbeat_seen,
    output logic link_timeout
);
    logic armed, reconnecting;
    logic [9:0] elapsed_ticks;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            armed         <= 1'b0;
            reconnecting  <= 1'b0;
            elapsed_ticks <= 10'd0;
            link_timeout  <= 1'b0;
        end else begin
            link_timeout <= 1'b0;
            if (arm || !game_active) begin
                armed         <= arm;
                reconnecting  <= 1'b0;
                elapsed_ticks <= 10'd0;
            end else if (heartbeat_seen) begin
                armed         <= 1'b1;
                reconnecting  <= 1'b0;
                elapsed_ticks <= 10'd0;
            end else if (armed && tick_10ms) begin
                if (!reconnecting && elapsed_ticks == HEARTBEAT_TICKS - 10'd1) begin
                    reconnecting  <= 1'b1;
                    elapsed_ticks <= 10'd0;
                end else if (reconnecting && elapsed_ticks == RECONNECT_TICKS - 10'd1) begin
                    armed         <= 1'b0;
                    reconnecting  <= 1'b0;
                    elapsed_ticks <= 10'd0;
                    link_timeout  <= 1'b1;
                end else begin
                    elapsed_ticks <= elapsed_ticks + 10'd1;
                end
            end
        end
    end
endmodule
