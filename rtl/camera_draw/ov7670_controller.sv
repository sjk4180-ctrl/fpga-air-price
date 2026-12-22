`timescale 1ns / 1ps

module ov7670_controller (
    input  logic        pclk,
    input  logic        reset,
    input  logic        cam_href,
    input  logic        cam_vsync,
    input  logic [ 7:0] cam_data,
    output logic        we,
    output logic [16:0] waddr,
    output logic [15:0] wdata
);

    localparam logic [16:0] FRAME_PIXELS = 17'd76800;
    logic have_high_byte;
    logic [7:0] high_byte;
    logic [16:0] next_addr;

    always_ff @(posedge pclk or posedge reset) begin
        if (reset) begin
            have_high_byte <= 1'b0;
            high_byte      <= 8'd0;
            next_addr      <= 17'd0;
            we             <= 1'b0;
            waddr          <= 17'd0;
            wdata          <= 16'd0;
        end else begin
            we <= 1'b0;
            if (cam_vsync) begin
                have_high_byte <= 1'b0;
                next_addr      <= 17'd0;
            end else if (!cam_href) begin
                have_high_byte <= 1'b0;
            end else if (!have_high_byte) begin
                high_byte      <= cam_data;
                have_high_byte <= 1'b1;
            end else begin
                have_high_byte <= 1'b0;
                if (next_addr < FRAME_PIXELS) begin
                    wdata     <= {high_byte, cam_data};
                    waddr     <= next_addr;
                    we        <= 1'b1;
                    next_addr <= next_addr + 17'd1;
                end
            end
        end
    end

endmodule
