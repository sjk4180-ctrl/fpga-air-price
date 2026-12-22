`timescale 1ns / 1ps



module pen_detect #(
    parameter int MIN_CNT = 30 
) (
    input  logic        clk,       
    input  logic        pclk, 
    input  logic        reset,
    // pclk
    input  logic        we,
    input  logic [16:0] waddr,
    input  logic [15:0] wdata,
    // clk 
    output logic [ 8:0] pen_x,     
    output logic [ 7:0] pen_y,     
    output logic [ 2:0] pen_color, 
    output logic        pen_seen,
    output logic        frame_done,
    input  logic        pclk_reset
);

    // ycbcr_filter -> classify_color
    logic [16:0] ycc_addr;
    logic [13:0] ycc_y, ycc_cb, ycc_cr;

    // classify_color -> noise_filter
    logic [ 2:0] color;
    logic [16:0] c_addr;

    // noise_filter -> pen_locator
    logic        n_we;
    logic        nf_frame_start, nf_frame_done;
    logic [ 8:0] fd_x;
    logic [ 7:0] fd_y;
    logic [ 2:0] fd_color;

    // pen_locator -> cdc_sync
    logic [ 2:0] loc_color;
    logic [ 8:0] loc_x;
    logic [ 7:0] loc_y;
    logic        loc_seen, loc_valid;

    ycbcr_filter u_ycbcr_filter (
        .addr   (waddr),
        .data   (wdata),
        .fd_addr(ycc_addr),
        .fd_y   (ycc_y),
        .fd_cb  (ycc_cb),
        .fd_cr  (ycc_cr)
    );

    classify_color u_classify_color (
        .fd_addr(ycc_addr),
        .fd_y   (ycc_y),
        .fd_cb  (ycc_cb),
        .fd_cr  (ycc_cr),
        .color  (color),
        .c_addr (c_addr)
    );

    noise_filter u_noise_filter (
        .pclk       (pclk),
        .reset      (pclk_reset),
        .we         (we),
        .color      (color),
        .c_addr     (c_addr),
        .n_we       (n_we),
        .n_color    (),
        .n_addr     (),
        .frame_start(nf_frame_start),
        .frame_done (nf_frame_done),
        .fd_x       (fd_x),
        .fd_y       (fd_y),
        .fd_color   (fd_color)
    );

    pen_locator #(
        .MIN_CNT(MIN_CNT)
    ) u_pen_locator (
        .pclk       (pclk),
        .reset      (pclk_reset),
        .n_we       (n_we),
        .frame_start(nf_frame_start),
        .frame_done (nf_frame_done),
        .fd_color   (fd_color),
        .fd_x       (fd_x),
        .fd_y       (fd_y),
        .pen_color  (loc_color),
        .pen_x      (loc_x),
        .pen_y      (loc_y),
        .pen_seen   (loc_seen),
        .pen_valid  (loc_valid)
    );

    cdc_sync u_cdc_sync (
        .clk       (clk),
        .pclk      (pclk),
        .reset     (reset),
        .pclk_reset(pclk_reset),
        .done      (loc_valid),
        .color     (loc_color),
        .x         (loc_x),
        .y         (loc_y),
        .seen      (loc_seen),
        .pen_x     (pen_x),
        .pen_y     (pen_y),
        .pen_color (pen_color),
        .pen_seen  (pen_seen),
        .frame_done(frame_done)
    );

endmodule
