`timescale 1ns / 1ps

module btn_debounce #(
    parameter integer STABLE_CYCLES = 2000000  // 20 ms at 100 MHz
) (
    input clk,
    input reset,
    input i_btn,
    output reg o_btn
);
    localparam integer COUNT_WIDTH = (STABLE_CYCLES > 1) ? $clog2(STABLE_CYCLES) : 1;
    localparam [COUNT_WIDTH-1:0] LAST_COUNT = STABLE_CYCLES - 1;

    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_sync;
    reg debounced_btn;
    reg [COUNT_WIDTH-1:0] stable_count;

    always @(posedge clk or posedge reset) begin
        if (reset)
            btn_sync <= 2'b00;
        else
            btn_sync <= {btn_sync[0], i_btn};
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            debounced_btn <= 1'b0;
            stable_count  <= {COUNT_WIDTH{1'b0}};
            o_btn         <= 1'b0;
        end else begin
            o_btn <= 1'b0;
            if (btn_sync[1] == debounced_btn) begin
                stable_count <= {COUNT_WIDTH{1'b0}};
            end else if (stable_count == LAST_COUNT) begin
                debounced_btn <= btn_sync[1];
                stable_count  <= {COUNT_WIDTH{1'b0}};
                // Require a stable release before accepting another press.
                o_btn <= btn_sync[1];
            end else begin
                stable_count <= stable_count + 1'b1;
            end
        end
    end
endmodule
