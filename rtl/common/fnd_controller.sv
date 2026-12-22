`timescale 1ns / 1ps

module fnd_controller #(
    parameter MSEC_WIDTH = 7,
              SEC_WIDTH  = 6
) (
    input  logic                  clk,
    input  logic                  reset,
    input  logic [MSEC_WIDTH-1:0] msec,
    input  logic [ SEC_WIDTH-1:0] sec,
    output logic [           3:0] fnd_com,
    output logic [           7:0] fnd_data,
    input  logic                  show_time,
    input  logic [           2:0] state_code
);
    localparam logic [14:0] SCAN_LAST = 15'd24999;
    logic [14:0] scan_counter;
    logic [1:0] digit_sel;
    logic [3:0] digit, msec_ones, msec_tens, sec_ones, sec_tens;
    logic [7:0] segments;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            scan_counter <= 15'd0;
            digit_sel    <= 2'd0;
        end else if (scan_counter == SCAN_LAST) begin
            scan_counter <= 15'd0;
            digit_sel    <= digit_sel + 2'd1;
        end else begin
            scan_counter <= scan_counter + 15'd1;
        end
    end

    digit_spliter #(.BIT_WIDTH(MSEC_WIDTH)) u_msec_digits (
        .ds_in   (msec),
        .digit_1 (msec_ones),
        .digit_10(msec_tens)
    );

    digit_spliter #(.BIT_WIDTH(SEC_WIDTH)) u_sec_digits (
        .ds_in   (sec),
        .digit_1 (sec_ones),
        .digit_10(sec_tens)
    );

    always_comb begin
        fnd_com = ~(4'b0001 << digit_sel);
        case (digit_sel)
            2'd0: digit = msec_ones;
            2'd1: digit = msec_tens;
            2'd2: digit = sec_ones;
            2'd3: digit = sec_tens;
            default: digit = 4'd0;
        endcase

        if (!show_time) begin
            digit = {1'b0, state_code};
            if (digit_sel != 2'd0)
                fnd_com = 4'b1111;
        end
    end

    bcd u_segments (
        .bcd_in (digit),
        .bcd_out(segments)
    );

    // Active-low decimal point on the seconds ones digit.
    assign fnd_data = {!(show_time && digit_sel == 2'd2), segments[6:0]};
endmodule

module digit_spliter #(
    parameter BIT_WIDTH = 7
) (
    input  logic [BIT_WIDTH-1:0] ds_in,
    output logic [          3:0] digit_1,
    output logic [          3:0] digit_10
);
    assign digit_1  = ds_in % 10;
    assign digit_10 = (ds_in / 10) % 10;
endmodule

module bcd (
    input  logic [3:0] bcd_in,
    output logic [7:0] bcd_out
);
    always_comb begin
        case (bcd_in)
            4'h0: bcd_out = 8'hc0;
            4'h1: bcd_out = 8'hf9;
            4'h2: bcd_out = 8'ha4;
            4'h3: bcd_out = 8'hb0;
            4'h4: bcd_out = 8'h99;
            4'h5: bcd_out = 8'h92;
            4'h6: bcd_out = 8'h82;
            4'h7: bcd_out = 8'hf8;
            4'h8: bcd_out = 8'h80;
            4'h9: bcd_out = 8'h90;
            4'ha: bcd_out = 8'h88;
            4'hb: bcd_out = 8'h83;
            4'hc: bcd_out = 8'hc6;
            4'hd: bcd_out = 8'ha1;
            4'he: bcd_out = 8'h7f;
            4'hf: bcd_out = 8'hff;
        endcase
    end
endmodule
