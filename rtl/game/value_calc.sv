
module value_calc (
    input logic clk,
    input logic reset,
    input logic [59:0] cell_cnt,  // 색별 칸수 15bit x 4 
    input logic coef_gen,  // 1클럭 pulse: round 마다 계수 새로 뽑기
    input logic calc_start,  // 1클럭 pulse: 계산 시작  

    output logic [16:0] final_value,  // 정답 가격
    output logic [35:0] color_coefficients,
    output logic        calc_done     // 1클럭 pulse: 계산 끝
);
    localparam logic [8:0] COEF_A = 9'd10;  // 계수 후보 
    localparam logic [8:0] COEF_B = 9'd30;
    localparam logic [8:0] COEF_C = 9'd55;
    localparam logic [8:0] COEF_D = 9'd75;
    localparam logic [16:0] MAX_VALUE = 17'd99990;  // 가격 상한값 


    // 1) 난수 생성

    // linear feedback shift register(난수 발생기)
    logic [15:0] lfsr;
    logic        lfsr_fb;  // lfsr의 다음 새 비트 

    assign lfsr_fb = lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10];

    always @(posedge clk, posedge reset) begin
        if (reset) begin
            lfsr <= 16'h1357;  // 아무 random값 가능 
        end else begin
            lfsr <= {lfsr[14:0], lfsr_fb};  //left shift
        end
    end

    // 색마다 번호 
    logic [1:0] sel0, sel1, sel2, sel3;
    assign sel0 = lfsr[1:0];
    assign sel1 = lfsr[5:4];
    assign sel2 = lfsr[9:8];
    assign sel3 = lfsr[13:12];

    logic [8:0] coef0, coef1, coef2, coef3;
    assign color_coefficients = {coef3, coef2, coef1, coef0};  // 빨강, 초록, 파랑, 마젠타

    always_ff @(posedge clk, posedge reset) begin
        if (reset) begin
            coef0 <= COEF_A;
            coef1 <= COEF_B;
            coef2 <= COEF_C;
            coef3 <= COEF_D;
        end else if (coef_gen) begin
            case (sel0)
                2'd0:    coef0 <= COEF_A;
                2'd1:    coef0 <= COEF_B;
                2'd2:    coef0 <= COEF_C;
                2'd3:    coef0 <= COEF_D;
                default: coef0 <= COEF_A;
            endcase
            case (sel1)
                2'd0:    coef1 <= COEF_A;
                2'd1:    coef1 <= COEF_B;
                2'd2:    coef1 <= COEF_C;
                2'd3:    coef1 <= COEF_D;
                default: coef1 <= COEF_B;
            endcase
            case (sel2)
                2'd0:    coef2 <= COEF_A;
                2'd1:    coef2 <= COEF_B;
                2'd2:    coef2 <= COEF_C;
                2'd3:    coef2 <= COEF_D;
                default: coef2 <= COEF_C;
            endcase
            case (sel3)
                2'd0:    coef3 <= COEF_A;
                2'd1:    coef3 <= COEF_B;
                2'd2:    coef3 <= COEF_C;
                2'd3:    coef3 <= COEF_D;
                default: coef3 <= COEF_D;
            endcase
        end
    end

    //3) 계산 단계1: calc_start시 곱셈 4개 저장 
    //  칸 수 15bit x 계수 9bit 

    logic [14:0] cnt0, cnt1, cnt2, cnt3;

    assign cnt0 = cell_cnt[14:0];  //19200<2^15(32768)
    assign cnt1 = cell_cnt[29:15];
    assign cnt2 = cell_cnt[44:30];
    assign cnt3 = cell_cnt[59:45];

    logic [23:0] mul0, mul1, mul2, mul3;
    logic mul_done;

    always_ff @(posedge clk, posedge reset) begin
        if (reset) begin
            mul0 <= 0;
            mul1 <= 0;
            mul2 <= 0;
            mul3 <= 0;
            mul_done <= 1'b0;
        end else begin
            mul_done <= calc_start;
            if (calc_start) begin
                mul0 <= cnt0 * coef0;  // 픽셀수 x 계수
                mul1 <= cnt1 * coef1;
                mul2 <= cnt2 * coef2;
                mul3 <= cnt3 * coef3;
            end
        end
    end

    // 4) 계산단계2 
    logic [25:0] sum;

    assign sum = mul0 + mul1 + mul2 + mul3;

    always_ff @(posedge clk, posedge reset) begin
        if (reset) begin
            final_value <= 0;
            calc_done   <= 1'b0;
        end else begin
            if (mul_done) begin
                if (sum > MAX_VALUE) begin
                    final_value <= MAX_VALUE;
                    calc_done   <= 1'b1;
                end else begin
                    final_value <= sum[16:0];
                    calc_done   <= 1'b1;
                end
            end else begin
                calc_done <= 1'b0;
            end
        end
    end

endmodule
