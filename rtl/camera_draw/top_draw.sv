`timescale 1ns / 1ps
module top_draw (
    input  logic        clk,
    input  logic        reset,
    input  logic        btn_draw,
    // 6번. 컨트롤 유닛
    input  logic        canvas_clear,
    input  logic        draw_en,
    output logic        clear_done,
    // 1번. 펜인식
    input  logic [ 8:0] pen_x,
    input  logic [ 7:0] pen_y,
    input  logic [ 2:0] pen_color,
    input  logic        pen_seen,
    input  logic        frame_done,
    // frame_buffer 
    output logic        pclk,
    input  logic [15:0] fb_rdata,
    output logic [16:0] fb_raddr,
    // uart
    input  logic        img_req,     // [ADD] UART 캔버스 읽기 요청 (1클럭)
    input  logic [14:0] img_raddr,
    output logic        img_rvalid,  // [ADD] img_rdata 유효
    output logic [ 2:0] img_rdata,
    // 3번. 그림 값 계산
    output logic [59:0] cell_cnt,
    // VGA 모니터 용 
    output logic        h_sync,
    output logic        v_sync,
    output logic [11:0] rgb,
    output logic        draw_busy
);
    logic w_btn_draw, w_vga_en;
    logic [9:0] w_x_pixel, w_y_pixel;
    logic w_h_sync, w_v_sync;
    logic [11:0] w_rgb;

    btn_draw_debounce u_btn_draw (
        .clk  (clk),
        .reset(reset),
        .i_btn(btn_draw),
        .o_btn(w_btn_draw)
    );

    draw_engine u_draw_engine (
        .clk(clk),
        .reset(reset),
        .pen_x(pen_x),
        .pen_y(pen_y),
        .pen_color(pen_color),
        .pen_seen(pen_seen),
        .frame_done(frame_done),
        .btn_draw(w_btn_draw),
        .canvas_clear(canvas_clear),
        .draw_en(draw_en),
        .vga_en(w_vga_en),
        .x_pixel(w_x_pixel),
        .y_pixel(w_y_pixel),
        .fb_rdata(fb_rdata),
        .img_req(img_req),
        .img_raddr(img_raddr),
        .fb_raddr(fb_raddr),
        .o_rgb(w_rgb),
        .cell_cnt(cell_cnt),
        .clear_done(clear_done),
        .img_rvalid(img_rvalid),
        .img_rdata(img_rdata),
        .draw_busy(draw_busy)
    );

    VGA_Decoder u_vga_decoder (
        .clk(clk),
        .reset(reset),
        .h_sync(w_h_sync),
        .v_sync(w_v_sync),
        .pclk(pclk),
        .x_pixel(w_x_pixel),
        .y_pixel(w_y_pixel),
        .de(w_vga_en)
    );

    pipe u_pipe (
        .clk(clk),
        .reset(reset),
        .i_h_sync(w_h_sync),
        .i_v_sync(w_v_sync),
        .i_rgb(w_rgb),
        .o_h_sync(h_sync),
        .o_v_sync(v_sync),
        .o_rgb(rgb)
    );
endmodule

