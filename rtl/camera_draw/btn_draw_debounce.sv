`timescale 1ns / 1ps

module btn_draw_debounce (
    input  logic clk,
    input  logic reset,
    input  logic i_btn,
    output logic o_btn
);

    logic [7:0] q_reg;  //8tab shift register SIPO
    logic edge_reg;  //output of 8 input AND gate
    logic debounce;


    logic [$clog2(50)-1:0] counter_reg;
    logic o_1mhz;
    // clock div 100MHz -> 1MHz
    always_ff @(posedge clk, posedge reset) begin
        if (reset) begin
            counter_reg <= 0;
            o_1mhz <= 0;
        end else begin
            if (counter_reg == (50 - 1)) begin
                counter_reg <= 0;
                o_1mhz <= ~o_1mhz;
            end else begin
                counter_reg <= counter_reg + 1;
            end
        end
    end

    // 8bit shift register, SIOP
    always_ff @(posedge o_1mhz, posedge reset) begin
        if (reset) begin
            q_reg <= 8'h00;
        end else begin
            q_reg <= {i_btn, q_reg[7:1]};
        end
    end

    // 8bit input AND gate
    assign debounce = &q_reg;

    // 1clock delay by debounce
    always_ff @(posedge clk, posedge reset) begin
        if (reset) begin
            edge_reg <= 1'b0;
        end else begin
            edge_reg <= debounce;
        end
    end
    // edge dectection 
    assign o_btn = debounce & (~edge_reg);

endmodule
