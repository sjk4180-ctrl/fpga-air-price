`timescale 1ns / 1ps

module draw_reader (
    input  logic clk,           // 100 MHz
    input  logic reset,
    input  logic canvas_clear,
    output logic clear_done,

    // draw_main (Port A: RMW / Write)
    input  logic [14:0] i_draw_addr,
    input  logic        i_bram_re,
    input  logic        i_bram_we,
    input  logic [ 2:0] i_pen_color,
    output logic [ 2:0] o_bram_rdata,

    // VGA 스캔 (Port B Read 1)
    input  logic       i_vga_de,
    input  logic [9:0] i_vga_x,             // 0 ~ 639
    input  logic [8:0] i_vga_y,             // 0 ~ 479
    output logic       o_vga_canvas_valid,
    output logic [2:0] o_vga_canvas_color,

    // UART 읽기 (Port B Read 2)
    input  logic        i_uart_req,    // 1클럭 읽기 요청
    input  logic [14:0] i_img_raddr,   // 0 ~ 19,199
    output logic        o_img_rvalid,
    output logic [ 2:0] o_img_rdata
);

    // 1. VGA 좌표 -> 160x120 캔버스 주소 (640x480 전체 4x4 확대 기준)

    logic [ 7:0] vga_cx;
    logic [ 6:0] vga_cy;
    logic [14:0] vga_addr;
    logic        vga_in_range;

    assign vga_cx = i_vga_x[9:2];  // 0 ~ 159
    assign vga_cy = i_vga_y[8:2];  // 0 ~ 119
    assign vga_in_range = i_vga_de && (i_vga_x < 10'd640) && (i_vga_y < 9'd480);
    assign vga_addr     = ({8'd0, vga_cy} << 7) + ({8'd0, vga_cy} << 5) + {7'd0, vga_cx};

    // 2. Port B 중재 (UART 우선, 평상시 VGA 읽기)

    logic        port_b_en;
    logic [14:0] port_b_addr;
    logic [ 2:0] port_b_dout;

    logic        uart_rd_d1;
    logic        vga_rd_d1;

    always_comb begin
        if (i_uart_req) begin
            port_b_en   = 1'b1;
            port_b_addr = i_img_raddr;
        end else begin
            port_b_en   = vga_in_range;
            port_b_addr = vga_addr;
        end
    end

    // 3. canvas_clear 시 0 ~ 19,199 순차 초기화 (clear_done 1클럭)
    logic        clearing_q;
    logic [14:0] clear_addr_q;
    logic        canvas_clear_q;  // [FIX] 상승 에지 검출용 (레벨로 유지돼도 1번만 지우기)

    logic        port_a_en;
    logic        port_a_we;
    logic [14:0] port_a_addr;
    logic [ 2:0] port_a_din;
    logic [ 2:0] port_a_dout;

    assign port_a_en   = clearing_q ? 1'b1 : (i_bram_re || i_bram_we);
    assign port_a_we   = clearing_q ? 1'b1 : i_bram_we;
    assign port_a_addr = clearing_q ? clear_addr_q : i_draw_addr;
    assign port_a_din  = clearing_q ? 3'd0 : i_pen_color;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            clearing_q   <= 1'b0;
            clear_addr_q <= 15'd0;
            clear_done   <= 1'b0;
            canvas_clear_q <= 1'b0;
            uart_rd_d1   <= 1'b0;
            vga_rd_d1    <= 1'b0;
            o_img_rvalid <= 1'b0;
            o_img_rdata  <= 3'd0;
            o_vga_canvas_valid <= 1'b0;
            o_vga_canvas_color <= 3'd0;
        end else begin
            clear_done <= 1'b0;
            canvas_clear_q <= canvas_clear;

            // 클리어 시작/진행 ([FIX] canvas_clear 상승 에지에서 시작)
            if (canvas_clear && !canvas_clear_q && !clearing_q) begin
                clearing_q   <= 1'b1;
                clear_addr_q <= 15'd0;
            end else if (clearing_q) begin
                if (clear_addr_q == 15'd19199) begin
                    clearing_q   <= 1'b0;
                    clear_addr_q <= 15'd0;
                    clear_done   <= 1'b1;
                end else begin
                    clear_addr_q <= clear_addr_q + 15'd1;
                end
            end

            // Port B 1클럭 지연 파이프라인
            uart_rd_d1 <= i_uart_req;
            vga_rd_d1 <= (!i_uart_req) && vga_in_range;

            o_img_rvalid <= uart_rd_d1;
            if (uart_rd_d1) begin
                o_img_rdata <= port_b_dout;
            end

            o_vga_canvas_valid <= vga_rd_d1;
            if (vga_rd_d1) begin
                o_vga_canvas_color <= port_b_dout;
            end
        end
    end

    // Port A 읽기는 1클럭 뒤 o_bram_rdata로 전달
    assign o_bram_rdata = port_a_dout;

    // 4. True Dual Port BRAM (19,200 x 3-bit, 100MHz, 1-cycle latency)
    // 실제 Vivado 프로젝트에서는 xpm_memory_tdpram 또는 Block Memory Generator IP로 교체
    logic [2:0] canvas_mem[0:19199];

    // [ADD] 전원 투입 시 캔버스 = 빈칸(0). Vivado는 initial 블록을 BRAM 초기값으로 합성하며,
    //       시뮬레이션에서 X가 VGA/카운트로 퍼지는 것을 막는다.
    initial begin
        for (int i = 0; i < 19200; i++) canvas_mem[i] = 3'd0;
    end

    always_ff @(posedge clk) begin
        if (port_a_en) begin
            if (port_a_we) begin
                canvas_mem[port_a_addr] <= port_a_din;
            end
            port_a_dout <= canvas_mem[port_a_addr];
        end
    end

    always_ff @(posedge clk) begin
        if (port_b_en) begin
            port_b_dout <= canvas_mem[port_b_addr];
        end
    end

endmodule
