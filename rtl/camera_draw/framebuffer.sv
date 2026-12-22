`timescale 1ns / 1ps

// Dual port ram
module framebuffer (
    // write side
    input  logic        wclk,
    input  logic        we,
    input  logic [16:0] waddr,
    input  logic [15:0] wdata,
    // read side
    input  logic        rclk,
    input  logic        oe,
    input  logic [16:0] raddr,
    output logic [15:0] rdata
);
    logic [15:0] mem[0:320*240-1];

    //write 
    always_ff @(posedge wclk) begin
        if (we) begin
            mem[waddr] <= wdata;
        end
    end

    // read
    always_ff @(posedge rclk) begin
        if (oe) begin
            rdata <= mem[raddr];
        end
    end
endmodule
