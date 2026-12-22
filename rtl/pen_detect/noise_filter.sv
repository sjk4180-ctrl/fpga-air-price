`timescale 1ns / 1ps


module noise_filter #(
    parameter int MIN_SAME = 6  
) (
    input logic pclk,
    input logic reset,
    input logic we,
    input logic [2:0] color,
    input logic [16:0] c_addr,
    output logic n_we,  
    output logic [2:0] n_color,
    output logic [16:0] n_addr,
    output logic frame_start, 
    output logic frame_done, 
    output logic [8:0] fd_x,
    output logic [7:0] fd_y,
    output logic [2:0] fd_color
);
    localparam int W = 320;
    localparam int H = 240;

    logic [8:0] x_cnt, cur_x;
    logic [7:0] y_cnt, cur_y;

    assign cur_x = (c_addr == 17'd0) ? 9'd0 : x_cnt;
    assign cur_y = (c_addr == 17'd0) ? 8'd0 : y_cnt;

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            x_cnt <= 9'd0;
            y_cnt <= 8'd0;
        end else if (we) begin
            if (cur_x == W - 1) begin
                x_cnt <= 9'd0;
                y_cnt <= (cur_y == H - 1) ? 8'd0 : cur_y + 8'd1;
            end else begin
                x_cnt <= cur_x + 9'd1;
                y_cnt <= cur_y;
            end
        end
    end


    logic [2:0] line_1[0:W-1];  // y-1 line
    logic [2:0] line_2[0:W-1];  // y-2 line
    logic [2:0] top_px, mid_px;

    assign top_px = line_2[cur_x];  // (x, y-2)
    assign mid_px = line_1[cur_x];  // (x, y-1)

    always_ff @(posedge pclk) begin
        if (we) begin
            line_2[cur_x] <= mid_px;
            line_1[cur_x] <= color;
        end
    end


    logic [2:0] w_top                           [0:2];  // y-2 
    logic [2:0] w_mid                           [0:2];  // y-1 
    logic [2:0] w_bot                           [0:2];  // y   
    logic       win_valid;
    logic [8:0] c_x;  
    logic [7:0] c_y;

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            for (int i = 0; i < 3; i++) begin
                w_top[i] <= 3'd0;
                w_mid[i] <= 3'd0;
                w_bot[i] <= 3'd0;
            end
            win_valid <= 1'b0;
            c_x       <= 9'd0;
            c_y       <= 8'd0;
        end else begin
            win_valid <= 1'b0;
            if (we) begin
                w_top[0]  <= w_top[1];
                w_top[1]  <= w_top[2];
                w_top[2]  <= top_px;
                w_mid[0]  <= w_mid[1];
                w_mid[1]  <= w_mid[2];
                w_mid[2]  <= mid_px;
                w_bot[0]  <= w_bot[1];
                w_bot[1]  <= w_bot[2];
                w_bot[2]  <= color;


                win_valid <= (cur_x >= 2) && (cur_y >= 2);
                c_x       <= cur_x - 9'd1;
                c_y       <= cur_y - 8'd1;
            end
        end
    end


    logic [3:0] c_cnt[1:4];
    logic [2:0] mode_color;

    always_comb begin
        for (int j = 1; j < 5; j++) begin
            c_cnt[j] = 4'd0;
            for (int i = 0; i < 3; i++) begin
                if (w_top[i] == j) c_cnt[j] = c_cnt[j] + 4'd1;
                if (w_mid[i] == j) c_cnt[j] = c_cnt[j] + 4'd1;
                if (w_bot[i] == j) c_cnt[j] = c_cnt[j] + 4'd1;
            end
        end
    end

    always_comb begin
        mode_color = 3'd0;
        for (int k = 1; k < 5; k++) begin
            if (c_cnt[k] >= MIN_SAME) mode_color = k[2:0];
        end
    end



    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            n_we        <= 1'b0;
            n_color     <= 3'd0;
            n_addr      <= 17'd0;
            fd_x        <= 9'd0;
            fd_y        <= 8'd0;
            frame_start <= 1'b0;
            frame_done  <= 1'b0;
        end else begin
            n_we        <= win_valid;
            frame_start <= win_valid && (c_x == 9'd1) && (c_y == 8'd1);
            frame_done  <= win_valid && (c_x == W - 2) && (c_y == H - 2);
            if (win_valid) begin
                n_color <= mode_color;
                n_addr  <= c_y * 17'd320 + c_x;  
                fd_x    <= c_x;
                fd_y    <= c_y;
            end
        end
    end

    assign fd_color = n_color;

endmodule



module pen_locator #(
    parameter int MIN_CNT = 30  
) (
    input logic pclk,
    input logic reset,
    input logic n_we,  
    input logic frame_start,  
    input logic frame_done, 
    input logic [2:0] fd_color, 
    input logic [8:0] fd_x,
    input logic [7:0] fd_y,
    output logic [2:0] pen_color,  
    output logic [8:0] pen_x,  
    output logic [7:0] pen_y,
    output logic pen_seen,  
    output logic pen_valid  
);



    logic [4:0] cx;
    logic [3:0] cy;
    logic       cell_first;  
    logic [8:0] cell_cnt[1:4][0:19];
    logic [8:0] cell_nxt[1:4];
    logic [8:0] cur_cnt;     

    logic [2:0] best_color;
    logic [8:0] best_cnt;
    logic [4:0] best_cx;
    logic [3:0] best_cy;

    assign cx = fd_x[8:4];
    assign cy = fd_y[7:4];
    assign cell_first = (fd_x == 9'd1 || fd_x[3:0] == 4'd0) &&
                        (fd_y == 8'd1 || fd_y[3:0] == 4'd0);

    always_comb begin
        cur_cnt = 9'd0;
        for (int k = 1; k < 5; k++) begin
            cell_nxt[k] = (cell_first ? 9'd0 : cell_cnt[k][cx]) + 9'(fd_color == k);
            if (fd_color == k) cur_cnt = cell_nxt[k];
        end
    end

    always_ff @(posedge pclk) begin
        if (n_we) begin
            for (int k = 1; k < 5; k++) cell_cnt[k][cx] <= cell_nxt[k];
        end
    end

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            best_color <= 3'd0;
            best_cnt   <= 9'd0;
            best_cx    <= 5'd0;
            best_cy    <= 4'd0;
        end else if (n_we && (frame_start || cur_cnt > best_cnt)) begin
            best_color <= fd_color;
            best_cnt   <= cur_cnt;
            best_cx    <= cx;
            best_cy    <= cy;
        end
    end



    logic [ 2:0] ref_color;  
    logic [ 4:0] ref_cx;
    logic [ 3:0] ref_cy;
    logic        in_win;
    logic        use_avg;    
    logic [16:0] w_cnt;
    logic [23:0] x_sum, y_sum;
    logic        calc_start;  

    function automatic logic near(input int a, input int b, input int d);
        near = (a <= b + d) && (b <= a + d);
    endfunction

    assign in_win  = (fd_color != 3'd0) && (fd_color == ref_color) &&
                     near(cx, ref_cx, 2) && near(cy, ref_cy, 2);
    assign use_avg = (best_color == ref_color) && (w_cnt >= MIN_CNT) &&
                     near(best_cx, ref_cx, 1) && near(best_cy, ref_cy, 1);

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            w_cnt      <= 17'd0;
            x_sum      <= 24'd0;
            y_sum      <= 24'd0;
            calc_start <= 1'b0;
        end else begin
            calc_start <= n_we && frame_done;
            if (n_we) begin
                if (frame_start) begin


                    w_cnt <= in_win ? 17'd1 : 17'd0;
                    x_sum <= in_win ? fd_x : 24'd0;
                    y_sum <= in_win ? fd_y : 24'd0;
                end else if (in_win) begin
                    w_cnt <= w_cnt + 17'd1;
                    x_sum <= x_sum + fd_x;
                    y_sum <= y_sum + fd_y;
                end
            end
        end
    end



    logic        busy;
    logic [ 3:0] step;
    logic [ 2:0] color_r;
    logic [24:0] divisor;  // 픽셀 수 << (남은 비트 번호)
    logic [24:0] x_rem, y_rem;
    logic [8:0] x_quo, y_quo;
    logic x_ge, y_ge;

    assign x_ge = (x_rem >= divisor);
    assign y_ge = (y_rem >= divisor);

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            busy      <= 1'b0;
            step      <= 4'd0;
            color_r   <= 3'd0;
            divisor   <= 25'd0;
            x_rem     <= 25'd0;
            y_rem     <= 25'd0;
            x_quo     <= 9'd0;
            y_quo     <= 9'd0;
            pen_color <= 3'd0;
            pen_x     <= 9'd0;
            pen_y     <= 8'd0;
            pen_seen  <= 1'b0;
            pen_valid <= 1'b0;
            ref_color <= 3'd0;
            ref_cx    <= 5'd0;
            ref_cy    <= 4'd0;
        end else begin
            pen_valid <= 1'b0;
            if (calc_start) begin
                if (best_cnt != 9'd0 && best_cnt >= MIN_CNT) begin
                    ref_color <= best_color;
                    ref_cx    <= best_cx;
                    ref_cy    <= best_cy;
                    if (use_avg) begin
                        busy    <= 1'b1;
                        step    <= 4'd0;
                        color_r <= best_color;
                        divisor <= {w_cnt, 8'd0};
                        x_rem   <= {1'b0, x_sum};
                        y_rem   <= {1'b0, y_sum};
                    end else begin
                        pen_color <= best_color;
                        pen_x     <= {best_cx, 4'd8};
                        pen_y     <= {best_cy, 4'd8};
                        pen_seen  <= 1'b1;
                        pen_valid <= 1'b1;
                    end
                end else begin
                    ref_color <= 3'd0;
                    pen_color <= 3'd0;
                    pen_seen  <= 1'b0;
                    pen_valid <= 1'b1;
                end
            end else if (busy) begin
                if (step == 4'd9) begin
                    busy      <= 1'b0;
                    pen_color <= color_r;
                    pen_x     <= x_quo;
                    pen_y     <= y_quo[7:0];
                    pen_seen  <= 1'b1;
                    pen_valid <= 1'b1;
                end else begin
                    step    <= step + 4'd1;
                    divisor <= divisor >> 1;
                    x_quo   <= {x_quo[7:0], x_ge};
                    y_quo   <= {y_quo[7:0], y_ge};
                    if (x_ge) x_rem <= x_rem - divisor;
                    if (y_ge) y_rem <= y_rem - divisor;
                end
            end
        end
    end

endmodule




module cdc_sync (
    input  logic       clk,
    input  logic       pclk,
    input  logic       reset,
    input  logic       pclk_reset,
    // pclk
    input  logic       done,       
    input  logic [2:0] color,
    input  logic [8:0] x,
    input  logic [7:0] y,
    input  logic       seen,
    // clk 
    output logic [8:0] pen_x,
    output logic [7:0] pen_y,
    output logic [2:0] pen_color,
    output logic       pen_seen,
    output logic       frame_done  
);



    logic [20:0] data_hold;  // {seen, color, y, x}
    logic        toggle;

    always_ff @(posedge pclk or posedge pclk_reset) begin
        if (pclk_reset) begin
            data_hold <= 21'd0;
            toggle    <= 1'b0;
        end else if (done) begin
            data_hold <= {seen, color, y, x};
            toggle    <= ~toggle;
        end
    end



    (* ASYNC_REG = "TRUE" *) logic [1:0] sync_ff;
    logic toggle_d;
    logic update;

    assign update = sync_ff[1] ^ toggle_d;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            sync_ff  <= 2'b00;
            toggle_d <= 1'b0;
        end else begin
            sync_ff  <= {sync_ff[0], toggle};
            toggle_d <= sync_ff[1];
        end
    end



    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            {pen_seen, pen_color, pen_y, pen_x} <= 21'd0;
            frame_done                          <= 1'b0;
        end else begin
            frame_done <= update;
            if (update) {pen_seen, pen_color, pen_y, pen_x} <= data_hold;
        end
    end

endmodule
