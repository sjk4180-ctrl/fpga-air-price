`timescale 1ns / 1ps

module ycbcr_filter (
    input  logic [16:0] addr,
    input  logic [15:0] data,
    output logic [16:0] fd_addr,
    output logic [13:0] fd_y,
    output logic [13:0] fd_cb,
    output logic [13:0] fd_cr
);
    logic [5:0] r6;
    logic [5:0] g6;
    logic [5:0] b6;

    assign r6 = {data[15:11], data[15]};  //bit extension
    assign g6 = {data[10:5]};
    assign b6 = {data[4:0], data[4]};  //bit extension


    assign fd_addr = addr;

    assign fd_y = 77 * r6 + 150 * g6 + 29 * b6;
    assign fd_cb = 8192 - r6 * 43 - g6 * 85 + b6 * 128;
    assign fd_cr = 8192 + r6 * 128 - g6 * 107 - b6 * 21;


endmodule


module classify_color (
    input  logic [16:0] fd_addr,
    input  logic [13:0] fd_y,
    input  logic [13:0] fd_cb,
    input  logic [13:0] fd_cr,
    output logic [ 2:0] color,
    output logic [16:0] c_addr
);
    typedef enum logic [2:0] {
        NONE = 3'd0,
        RED,
        GREEN,
        BLUE,
        MAGENTA
    } color_id;

    assign c_addr = fd_addr;


    int d_cb, d_cr, luma;
    logic is_red, is_blue, is_green, is_magenta;

    assign d_cb = 8192 - int'(fd_cb);
    assign d_cr = 8192 - int'(fd_cr);
    assign luma = int'(fd_y);



    assign is_red    = (fd_cb < 14'd8300) &&   
                (fd_cr > 14'd9400) &&   
                (fd_y  > 14'd2000);


    assign is_blue = (fd_cb > 14'd8700) &&   
                 (fd_cr < 14'd7600) &&  
                 (fd_y  > 14'd2500);


    assign is_green = (fd_cb < 14'd8500) &&    
                  (fd_cb > 14'd7500) &&    
                  (d_cr  > 600)      &&   
                  (d_cr * 16 > luma) &&    
                  (fd_y  > 14'd2500);


    // assign is_magenta = (fd_cb > 14'd9500) && (fd_cr > 14'd9500);

    assign color = is_red    ? RED    :
                   is_blue   ? BLUE   :
                   is_green  ? GREEN     :
                //    is_magenta ? MAGENTA:
                               NONE;

endmodule
