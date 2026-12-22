`timescale 1ns / 1ps

module top_ov7670 (
    input  logic        clk,
    input  logic        reset,
    // cam side
    output logic        clk_25,
    input  logic        cam_clk,
    input  logic        cam_href,
    input  logic        cam_vsync,
    input  logic [ 7:0] cam_data,
    output logic        h_sync,
    output logic        v_sync,
    output logic [11:0] rgb
);

    logic        clk_100;
    logic        de;
    logic [ 9:0] x_pixel;
    logic [ 9:0] y_pixel;
    logic        w_h_sync;
    logic        w_v_sync;
    logic [11:0] w_rgb;
    logic [16:0] raddr;
    logic [15:0] rdata;
    logic        cam_we;
    logic [16:0] cam_waddr;
    logic [15:0] cam_wdata;

    clk_wiz_0 u_oc7670_clk_gen (
        // Clock out ports
        .clk_out_100(clk_100),  // output clk_out_100
        .clk_out_25 (clk_25),   // output clk_out_25
        // Status and control signals
        .reset      (reset),    // input reset
        // Clock in ports
        .clk_in1    (clk)
    );  // input clk_in1

    VGA_Decoder u_vga_decoder (
        .clk    (clk_100),
        .reset  (reset),
        .h_sync (w_h_sync),
        .v_sync (w_v_sync),
        .pclk   (),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .de     (de)
    );

    framebuffer_reader u_framebuffer_reader (
        .clk    (clk_100),
        .reset  (reset),
        .de     (de),
        .x_pixel(x_pixel),
        .y_pixel(y_pixel),
        .addr   (raddr),
        .data   (rdata),
        .o_rgb  (w_rgb)
    );

    framebuffer u_framebuffer (
        // write side
        .wclk (cam_clk),
        .we   (cam_we),
        .waddr(cam_waddr),
        .wdata(cam_wdata),
        // read side
        .rclk (clk_100),
        .oe   (1'b1),
        .raddr(raddr),
        .rdata(rdata)
    );

    ov7670_controller u_ov7670_controller (
        .pclk     (cam_clk),
        .reset    (reset),
        .cam_href (cam_href),
        .cam_vsync(cam_vsync),
        .cam_data (cam_data),
        .we       (cam_we),
        .waddr    (cam_waddr),
        .wdata    (cam_wdata)
    );

    pipe u_pipe (
        .clk     (clk_100),
        .reset   (reset),
        .i_h_sync(w_h_sync),
        .i_v_sync(w_v_sync),
        .i_rgb   (w_rgb),
        .o_h_sync(h_sync),
        .o_v_sync(v_sync),
        .o_rgb   (rgb)
    );
endmodule
