`timescale 1ns / 1ps

module top_Mini_PJT (
    input  logic        clk,
    input  logic        reset,
    input  logic        btn_start,
    input  logic        btn_draw,

    input  logic        cam_pclk,
    input  logic        cam_href,
    input  logic        cam_vsync,
    input  logic [ 7:0] cam_data,
    output logic        cam_xclk,

    input  logic        RsRx,
    output logic        RsTx,

    output logic        h_sync,
    output logic        v_sync,
    output logic [11:0] rgb,
    output logic [ 3:0] an,
    output logic [ 6:0] seg,
    output logic        dp,
    output logic [15:0] led
);
    logic sys_clk, sys_reset, cam_reset;
    (* ASYNC_REG = "TRUE" *) logic [1:0] sys_reset_sync, cam_reset_sync;
    logic start_pulse;

    logic cam_we;
    logic [16:0] cam_waddr, fb_raddr;
    logic [15:0] cam_wdata, fb_rdata;
    logic [8:0] pen_x;
    logic [7:0] pen_y;
    logic [2:0] pen_color;
    logic pen_seen, frame_done;

    logic canvas_clear, canvas_clear_request, clear_after_link_reset;
    logic clear_done, draw_en, draw_busy;
    logic tick_10ms, coef_gen, calc_start, calc_done;
    logic link_tick_10ms, game_reset, link_timeout, heartbeat_seen, game_active;
    logic [59:0] cell_cnt;
    logic [35:0] color_coefficients;
    logic [5:0] sec;
    logic [6:0] msec;
    logic [2:0] state_code;

    logic pc_start, send_img_start, send_img_done;
    logic [3:0] pc_round_limit;
    logic guess_input_open, guess_done;
    logic send_result_start, send_result_done, judge_start, judge_done;
    logic img_req, img_rvalid;
    logic [14:0] img_raddr;
    logic [2:0] img_rdata;
    logic [16:0] final_value, judged_value, guess_p1, guess_p2, err_p1, err_p2;
    logic [1:0] guess_valid, winner;

    clk_wiz_0 u_clock (
        .clk_in1    (clk),
        .reset      (reset),
        .clk_out_100(sys_clk),
        .clk_out_25 (cam_xclk)
    );

    always_ff @(posedge sys_clk or posedge reset) begin
        if (reset) sys_reset_sync <= 2'b11;
        else       sys_reset_sync <= {sys_reset_sync[0], 1'b0};
    end

    always_ff @(posedge cam_pclk or posedge reset) begin
        if (reset) cam_reset_sync <= 2'b11;
        else       cam_reset_sync <= {cam_reset_sync[0], 1'b0};
    end

    assign sys_reset = sys_reset_sync[1];
    assign cam_reset = cam_reset_sync[1];
    assign game_reset = sys_reset || link_timeout;
    assign game_active = (state_code != 3'd0);
    assign canvas_clear = canvas_clear_request || clear_after_link_reset;

    // Canvas BRAM clears after the game modules leave reset.
    always_ff @(posedge sys_clk or posedge sys_reset) begin
        if (sys_reset)
            clear_after_link_reset <= 1'b0;
        else
            clear_after_link_reset <= link_timeout;
    end

    btn_debounce u_start_button (
        .clk  (sys_clk),
        .reset(sys_reset),
        .i_btn(btn_start),
        .o_btn(start_pulse)
    );

    ov7670_controller u_camera (
        .pclk     (cam_pclk),
        .reset    (cam_reset),
        .cam_href (cam_href),
        .cam_vsync(cam_vsync),
        .cam_data (cam_data),
        .we       (cam_we),
        .waddr    (cam_waddr),
        .wdata    (cam_wdata)
    );

    framebuffer u_framebuffer (
        .wclk (cam_pclk),
        .we   (cam_we),
        .waddr(cam_waddr),
        .wdata(cam_wdata),
        .rclk (sys_clk),
        .oe   (1'b1),
        .raddr(fb_raddr),
        .rdata(fb_rdata)
    );

    pen_detect u_pen_detect (
        .clk       (sys_clk),
        .pclk      (cam_pclk),
        .reset     (sys_reset),
        .pclk_reset(cam_reset),
        .we        (cam_we),
        .waddr     (cam_waddr),
        .wdata     (cam_wdata),
        .pen_x     (pen_x),
        .pen_y     (pen_y),
        .pen_color (pen_color),
        .pen_seen  (pen_seen),
        .frame_done(frame_done)
    );

    top_draw u_draw (
        .clk         (sys_clk),
        .reset       (game_reset),
        .btn_draw    (btn_draw),
        .canvas_clear(canvas_clear),
        .draw_en     (draw_en),
        .clear_done  (clear_done),
        .pen_x       (pen_x),
        .pen_y       (pen_y),
        .pen_color   (pen_color),
        .pen_seen    (pen_seen),
        .frame_done  (frame_done),
        .pclk        (),
        .fb_rdata    (fb_rdata),
        .fb_raddr    (fb_raddr),
        .img_req     (img_req),
        .img_raddr   (img_raddr),
        .img_rvalid  (img_rvalid),
        .img_rdata   (img_rdata),
        .cell_cnt    (cell_cnt),
        .h_sync      (h_sync),
        .v_sync      (v_sync),
        .rgb         (rgb),
        .draw_busy   (draw_busy)
    );

    tickgen_10ms u_tick_10ms (
        .clk      (sys_clk),
        .reset    (game_reset),
        .enable   (draw_en),
        .tick_10ms(tick_10ms)
    );

    tickgen_10ms u_link_tick_10ms (
        .clk      (sys_clk),
        .reset    (sys_reset),
        .enable   (1'b1),
        .tick_10ms(link_tick_10ms)
    );

    pc_link_watchdog u_pc_link_watchdog (
        .clk           (sys_clk),
        .reset         (sys_reset),
        .tick_10ms     (link_tick_10ms),
        .arm           (pc_start && !game_active),
        .game_active   (game_active),
        .heartbeat_seen(heartbeat_seen),
        .link_timeout  (link_timeout)
    );

    Controlunit u_control (
        .clk              (sys_clk),
        .btn_start        (start_pulse),
        .reset            (game_reset),
        .pc_start         (pc_start),
        .pc_round_limit   (pc_round_limit),
        .clear_done       (clear_done),
        .calc_done        (calc_done),
        .send_img_done    (send_img_done),
        .guess_done       (guess_done),
        .judge_done       (judge_done),
        .send_result_done (send_result_done),
        .tick_10ms        (tick_10ms),
        .canvas_clear     (canvas_clear_request),
        .draw_en          (draw_en),
        .coef_gen         (coef_gen),
        .calc_start       (calc_start),
        .send_img_start   (send_img_start),
        .guess_input_open (guess_input_open),
        .judge_start      (judge_start),
        .send_result_start(send_result_start),
        .msec             (msec),
        .sec              (sec),
        .led              (led),
        .draw_busy        (draw_busy),
        .state_code       (state_code)
    );

    value_calc u_value_calc (
        .clk        (sys_clk),
        .reset      (game_reset),
        .cell_cnt   (cell_cnt),
        .coef_gen   (coef_gen),
        .calc_start (calc_start),
        .final_value(final_value),
        .color_coefficients(color_coefficients),
        .calc_done  (calc_done)
    );

    judge_v2 u_judge (
        .clk          (sys_clk),
        .reset        (game_reset),
        .judge_start  (judge_start),
        .judge_done   (judge_done),
        .final_value  (final_value),
        .guess_p1     (guess_p1),
        .guess_p2     (guess_p2),
        .guess_valid  (guess_valid),
        .err_p1       (err_p1),
        .err_p2       (err_p2),
        .winner       (winner),
        .o_final_value(judged_value),
        .pts_p1       (),
        .pts_p2       (),
        .score_p1     (),
        .score_p2     ()
    );

    uart_comm u_uart (
        .clk              (sys_clk),
        .reset            (game_reset),
        .tick_10ms        (link_tick_10ms),
        .pc_start_allowed (!game_active),
        .guess_input_open (guess_input_open),
        .guess_done       (guess_done),
        .heartbeat_seen   (heartbeat_seen),
        .send_img_start   (send_img_start),
        .send_result_start(send_result_start),
        .img_rdata        (img_rdata),
        .color_coefficients(color_coefficients[35:9]),
        .final_value      (judged_value),
        .err_p1           (err_p1),
        .err_p2           (err_p2),
        .winner           (winner),
        .RsRx             (RsRx),
        .img_raddr        (img_raddr),
        .guess_p1         (guess_p1),
        .guess_p2         (guess_p2),
        .guess_valid      (guess_valid),
        .pc_start         (pc_start),
        .pc_round_limit   (pc_round_limit),
        .send_img_done    (send_img_done),
        .send_result_done (send_result_done),
        .RsTx             (RsTx),
        .img_req          (img_req),
        .img_rvalid       (img_rvalid)
    );

    fnd_controller u_fnd (
        .clk       (sys_clk),
        .reset     (game_reset),
        .msec      (msec),
        .sec       (sec),
        .fnd_com   (an),
        .fnd_data  ({dp, seg}),
        .show_time (draw_en),
        .state_code(state_code)
    );
endmodule
