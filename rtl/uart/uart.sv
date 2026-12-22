`timescale 1ns / 1ps

module uart_comm(
    input logic clk,
    input logic reset,
    input logic tick_10ms,
    input logic pc_start_allowed,
    input logic guess_input_open,
    input logic send_img_start,
    input logic send_result_start,
    input logic [2:0] img_rdata,
    input logic [26:0] color_coefficients,
    input logic [16:0] final_value,
    input logic [16:0] err_p1,
    input logic [16:0] err_p2,
    input logic [1:0] winner,
    input logic RsRx,
    output logic [14:0] img_raddr,
    output logic [16:0] guess_p1,
    output logic [16:0] guess_p2,
    output logic [1:0] guess_valid,
    output logic pc_start,
    output logic [3:0] pc_round_limit,
    output logic guess_done,
    output logic heartbeat_seen,
    output logic send_img_done,
    output logic send_result_done,
    output logic RsTx,
    output logic img_req,
    input logic img_rvalid
    );
    // TX Controller <-> Image TX
logic       img_start;
logic       img_ready;
logic [7:0] img_data;
logic       img_valid;
logic       img_last;
// TX Controller <-> Result TX
logic       result_start;
logic       result_ready;
logic [7:0] result_data;
logic       result_valid;
logic       result_last;
// CMD Decoder -> TX Controller
logic       ack_req;
logic [7:0] ack_cmd;
// TX Controller <-> UART TX
logic [7:0] tx_data;
logic       tx_valid;
logic       tx_ready;
logic       tx_done;
// UART RX -> CMD Decoder
logic [7:0] rx_data;
logic       rx_valid;
logic       rx_error;
uart_controller U_TX_CONTROLLER (
    // Common
    .clk               (clk),
    .reset               (reset),

    // Control Unit
    .send_img_start    (send_img_start),
    .send_result_start (send_result_start),
    .send_img_done     (send_img_done),
    .send_result_done  (send_result_done),

    // Image TX
    .img_start         (img_start),
    .img_ready         (img_ready),
    .img_data          (img_data),
    .img_valid         (img_valid),
    .img_last          (img_last),

    // Result TX
    .result_start      (result_start),
    .result_ready      (result_ready),
    .result_data       (result_data),
    .result_valid      (result_valid),
    .result_last       (result_last),

    // CMD Decoder
    .ack_req           (ack_req),
    .ack_cmd           (ack_cmd),

    // UART TX
    .tx_data           (tx_data),
    .tx_valid          (tx_valid),
    .tx_ready          (tx_ready),
    .tx_done           (tx_done)
);
img_tx U_IMG_TX (
    // Common
    .clk       (clk),
    .reset       (reset),

    // Draw Engine
    .img_rdata (img_rdata),
    .img_raddr (img_raddr),
    .img_req   (img_req),
    .img_rvalid(img_rvalid),
    .color_coefficients(color_coefficients),

    // TX Controller
    .img_start (img_start),
    .img_ready (img_ready),
    .img_data  (img_data),
    .img_valid (img_valid),
    .img_last  (img_last)
);
result_tx U_RESULT_TX (
    // Common
    .clk          (clk),
    .reset          (reset),

    // Judge
    .final_value  (final_value),
    .err_p1       (err_p1),
    .err_p2       (err_p2),
    .winner       (winner),

    // TX Controller
    .result_start (result_start),
    .result_ready (result_ready),
    .result_data  (result_data),
    .result_valid (result_valid),
    .result_last  (result_last)
);
cmd_decoder U_CMD_DECODER (
    // Common
    .clk            (clk),
    .reset            (reset),

    // Control Unit
    .send_img_start (send_img_start),
    .tick_10ms      (tick_10ms),
    .pc_start_allowed(pc_start_allowed),
    .guess_input_open(guess_input_open),
    .pc_start       (pc_start),
    .pc_round_limit (pc_round_limit),
    .guess_done     (guess_done),
    .heartbeat_seen (heartbeat_seen),

    // Judge
    .guess_p1       (guess_p1),
    .guess_p2       (guess_p2),

    // Judge
    .guess_valid    (guess_valid),

    // UART RX
    .rx_data        (rx_data),
    .rx_valid       (rx_valid),
    .rx_error       (rx_error),

    // TX Controller
    .ack_req        (ack_req),
    .ack_cmd        (ack_cmd)
);

   uart_tx U_UART_TX (
    // Common
    .clk      (clk),
    .reset      (reset),

    // TX Controller
    .tx_data  (tx_data),
    .tx_valid (tx_valid),
    .tx_ready (tx_ready),
    .tx_done  (tx_done),

    // PC
    .RsTx     (RsTx)
);
uart_rx U_UART_RX (
    // Common
    .clk      (clk),
    .reset      (reset),

    // PC
    .RsRx     (RsRx),

    // CMD Decoder
    .rx_data  (rx_data),
    .rx_valid (rx_valid),
    .rx_error (rx_error)
);

endmodule

module uart_controller(
    input logic clk,
    input logic reset,
    //외부 모듈 입력
    //control unit
    input logic send_img_start,
    input logic send_result_start,
    output logic send_img_done,
    output logic send_result_done,
    // 내부 모듈 입력
    // img tx
    input logic [7:0] img_data,
    input logic img_valid,
    input logic img_last,
    output logic img_start,
    output logic img_ready,
    // result tx
    input logic [7:0] result_data,
    input logic result_valid,
    input logic result_last,
    output logic result_start,
    output logic result_ready,
    // cmd decoder
    input logic ack_req,
    input logic [7:0] ack_cmd,
    // uart_tx
    input logic tx_ready,
    input logic tx_done,
    output logic [7:0] tx_data,
    output logic tx_valid
);
typedef enum logic [3:0] {
    IDLE = 0,
    IMG_START,
    IMG_TX,
    IMG_WAIT_DONE,
    IMG_DONE, 
    RESULT_START,
    RESULT_TX,
    RESULT_WAIT_DONE,
    RESULT_DONE,
    ACK_TX,
    ACK_WAIT_DONE
} uart_state_t;
uart_state_t state;

logic [2:0] ack_byte_cnt;
logic ack_pending, img_pending, result_pending;
logic ack_last;
logic [7:0] ack_pending_cmd, ack_cmd_reg;

localparam ACK_LAST_IDX = 3'd4;
// PC -> FPGA
localparam logic [7:0] CMD_START    = 8'h01;
localparam logic [7:0] CMD_GUESS_P1 = 8'h02;
localparam logic [7:0] CMD_GUESS_P2 = 8'h03;

// FPGA -> PC
localparam logic [7:0] CMD_IMAGE    = 8'h10;
localparam logic [7:0] CMD_RESULT   = 8'h11;

// ACK
localparam logic [7:0] ACK_START    = 8'h81;
localparam logic [7:0] ACK_GUESS_P1 = 8'h82;
localparam logic [7:0] ACK_GUESS_P2 = 8'h83;

localparam logic [7:0] CMD_NACK     = 8'hFF;
assign ack_last = (ack_byte_cnt == ACK_LAST_IDX);

always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        img_pending <= 1'b0;
        result_pending <= 1'b0;
        ack_pending <= 1'b0;
        ack_byte_cnt <= 3'd0;
        ack_pending_cmd <= 8'd0;
        ack_cmd_reg <= 8'd0;
    end else begin
        case(state)
            IDLE: begin
            if(ack_pending) begin
                ack_pending  <= 1'b0;
                ack_byte_cnt <= 3'd0;
                ack_cmd_reg  <= ack_pending_cmd;
                state        <= ACK_TX;

            end else if(img_pending) begin
                img_pending <= 1'b0;
                state       <= IMG_START;

            end else if(result_pending) begin
                result_pending <= 1'b0;
                state          <= RESULT_START;
            end
        end
            IMG_START: begin
                state <= IMG_TX;
            end
            IMG_TX: begin
                if(img_valid && img_ready && img_last) begin
                    state <= IMG_WAIT_DONE;
                end   
            end
            IMG_WAIT_DONE: begin
                if(tx_done) begin
                    state <= IMG_DONE;
                end
            end
            IMG_DONE: begin
                state <= IDLE;
            end
            RESULT_START: begin
                state <= RESULT_TX;
            end 
            RESULT_TX: begin
                if(result_valid && result_ready && result_last) begin
                    state <= RESULT_WAIT_DONE;
                end
            end
            RESULT_WAIT_DONE: begin
                if(tx_done) begin
                    state <= RESULT_DONE;
                end
            end
            RESULT_DONE: begin
                state <= IDLE;
            end
            ACK_TX: begin
                if(tx_valid && tx_ready) begin
                    if(ack_byte_cnt == 3'd4) begin
                        state <= ACK_WAIT_DONE;
                    end else begin
                    ack_byte_cnt <= ack_byte_cnt + 1;
                end
                end
                
            end
            ACK_WAIT_DONE: begin
                if(tx_done) begin
                    state <= IDLE;
                end
            end
            
            default: state <= IDLE;
        endcase
        if(send_img_start) begin
            img_pending <= 1'b1;
        end
        if(send_result_start) begin
            result_pending <= 1'b1;
        end
        if(ack_req) begin
            ack_pending <= 1'b1;
            ack_pending_cmd <= ack_cmd;
        end
    end
end

always_comb begin
    img_start = 1'b0;
    img_ready = 1'b0;
    result_start = 1'b0;
    result_ready = 1'b0;
    tx_data = 8'd0;
    tx_valid = 1'b0;
    send_img_done = 1'b0;
    send_result_done = 1'b0;
    case(state)
    IMG_START: begin
        img_start = 1'b1;
    end
    IMG_TX: begin
        tx_data = img_data;
        tx_valid = img_valid;
        img_ready = tx_ready;
    end
    IMG_DONE: begin
    send_img_done = 1'b1;
    end
    RESULT_START: begin
        result_start = 1'b1;
    end
    RESULT_TX: begin
        tx_data = result_data;
        tx_valid = result_valid;
        result_ready = tx_ready;
    end
    RESULT_DONE: begin
        send_result_done = 1'b1;
    end
    ACK_TX: begin
    tx_valid = 1'b1;

    case (ack_byte_cnt)
        3'd0: tx_data = 8'hAA;
        3'd1: tx_data = ack_cmd_reg;
        3'd2: tx_data = 8'h00;
        3'd3: tx_data = 8'h00;

        3'd4: tx_data = ack_cmd_reg
                        ^ 8'h00
                        ^ 8'h00;

        default: begin
            tx_data  = 8'd0;
            tx_valid = 1'b0;
        end
    endcase
end
    
    default: begin
    end
    endcase
end

endmodule

module img_tx (
    input logic clk,
    input logic reset,
    // draw engine
    input logic [2:0] img_rdata,
    output logic [14:0] img_raddr,
    input logic [26:0] color_coefficients,
    // tx controller
    input logic img_start,
    input logic img_ready,
    output logic [7:0] img_data,
    output logic img_valid,
    output logic img_last,
    output logic img_req,
    input logic img_rvalid
);
    logic [14:0] addr_cnt;
    logic [2:0] pixel_0,pixel_1;
    logic [2:0] tx_pixel_color;
    logic [7:0] packed_data;
    logic [13:0] byte_cnt;
    logic [7:0] checksum;
    logic [47:0] coefficient_bytes;
    logic [2:0] coefficient_index;
    localparam logic [7:0]  SOF         = 8'hAA;
    localparam logic [7:0]  CMD_IMAGE   = 8'h10;
    localparam logic [15:0] IMAGE_BYTES = 16'd9600;
    localparam logic [15:0] COEFFICIENT_BYTES = 16'd6;
    localparam logic [15:0] PAYLOAD_LEN = IMAGE_BYTES + COEFFICIENT_BYTES;

    localparam logic [13:0] LAST_PIXEL_BYTE = IMAGE_BYTES[13:0] - 14'd1;
    localparam logic [2:0] LAST_COEFFICIENT_BYTE = COEFFICIENT_BYTES[2:0] - 3'd1;
    typedef enum logic [3:0] {
        IDLE,
        // header
        SEND_SOF,
        SEND_CMD,
        SEND_LEN_H,
        SEND_LEN_L,

        // payload
        READ_PIXEL_0,
        SAVE_PIXEL_0,
        READ_PIXEL_1,
        SAVE_PIXEL_1,
        SEND_PIXEL,
        SEND_COEFFICIENT,

        //checksum
        SEND_CHECKSUM
    } state_t;

    state_t state;
    assign tx_pixel_color = (img_rdata == 3'd4) ? 3'd0 : img_rdata;
    assign packed_data = {1'b0, pixel_0, 1'b0, pixel_1};
    assign img_raddr = addr_cnt;
    assign img_req = (state == READ_PIXEL_0) || (state == READ_PIXEL_1);
always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        addr_cnt <= 15'd0;
        byte_cnt <= 14'd0;
        pixel_0 <= 3'd0;
        pixel_1 <= 3'd0;
        checksum <= 8'd0;
        coefficient_bytes <= 48'd0;
        coefficient_index <= 3'd0;
    end else begin
        case(state)
        IDLE: begin
            if(img_start) begin
                addr_cnt <= 15'd0;
                byte_cnt <= 14'd0;
                checksum <= 8'd0;
                coefficient_bytes <= {
                    7'd0, color_coefficients[26:18],
                    7'd0, color_coefficients[17:9],
                    7'd0, color_coefficients[8:0]
                };
                coefficient_index <= 3'd0;
                state <= SEND_SOF;
            end
        end
        SEND_SOF: begin
            if(img_valid && img_ready) begin
                state <= SEND_CMD;
            end
        end
        SEND_CMD: begin
            if(img_valid && img_ready) begin
                checksum <= checksum ^ img_data;
                state <= SEND_LEN_H;
            end
        end
        SEND_LEN_H: begin
            if(img_valid && img_ready) begin
                checksum <= checksum ^ img_data;
                state <= SEND_LEN_L;

            end
        end
        SEND_LEN_L: begin
            if(img_valid && img_ready) begin
                checksum <= checksum ^ img_data;
                state <= READ_PIXEL_0;

            end
        end
        READ_PIXEL_0: begin 
            state <= SAVE_PIXEL_0;
        end
        SAVE_PIXEL_0: begin
            if (img_rvalid) begin
                pixel_0 <= tx_pixel_color;
                addr_cnt <= addr_cnt + 1;
                state <= READ_PIXEL_1;
            end
        end
        READ_PIXEL_1: begin
            state <= SAVE_PIXEL_1;
        end
        SAVE_PIXEL_1: begin
            if (img_rvalid) begin
                pixel_1 <= tx_pixel_color;
                state <= SEND_PIXEL;
            end
        end
        SEND_PIXEL: begin
            if(img_valid && img_ready) begin
                checksum <= checksum ^ packed_data;
                if(byte_cnt == LAST_PIXEL_BYTE) begin
                    state <= SEND_COEFFICIENT;
                end else begin
                    byte_cnt <= byte_cnt + 1;
                    addr_cnt <= addr_cnt + 1;
                    state <= READ_PIXEL_0;
                end
            end
        end
        SEND_COEFFICIENT: begin
            if (img_valid && img_ready) begin
                checksum <= checksum ^ img_data;
                if (coefficient_index == LAST_COEFFICIENT_BYTE) begin
                    state <= SEND_CHECKSUM;
                end else begin
                    coefficient_index <= coefficient_index + 3'd1;
                    coefficient_bytes <= coefficient_bytes << 8;
                end
            end
        end
        SEND_CHECKSUM: begin
            if(img_valid && img_ready) begin
                state <= IDLE;
            end
        end
        default: state <= IDLE;
        endcase
    end
end

always_comb begin
    img_data = 8'd0;
    img_valid = 1'b0;
    img_last = 1'b0;

    case(state)
    SEND_SOF: begin
        img_data = SOF;
        img_valid = 1'b1;
    end
    SEND_CMD: begin
        img_data = CMD_IMAGE;
        img_valid = 1'b1;
    end
    SEND_LEN_H: begin
        img_data = PAYLOAD_LEN[15:8];
        img_valid = 1'b1;
    end
    SEND_LEN_L: begin
        img_data = PAYLOAD_LEN[7:0];
        img_valid = 1'b1; 
    end
    SEND_PIXEL: begin
        img_data = packed_data;
        img_valid = 1'b1;
    end
    SEND_COEFFICIENT: begin
        img_data = coefficient_bytes[47:40];
        img_valid = 1'b1;
    end
    SEND_CHECKSUM: begin
        img_data = checksum;
        img_valid = 1'b1;
        img_last = 1'b1;
    end
    default: begin
    end
    endcase

end
endmodule

module result_tx(
    input logic clk,
    input logic reset,
    // judge
    input logic [16:0] final_value,
    input logic [16:0] err_p1,
    input logic [16:0] err_p2,
    input logic [1:0] winner,
    // tx controller
    input logic result_start,
    input logic result_ready,
    output logic [7:0] result_data,
    output logic result_valid,
    output logic result_last
    
);
typedef enum logic [2:0] {
    IDLE,
    // header
    SEND_SOF,
    SEND_CMD,
    SEND_LEN_H,
    SEND_LEN_L,
    // payload
    SEND_PAYLOAD,
    // checksum
    SEND_CHECKSUM
}state_t;

state_t state;

localparam logic [7:0]  SOF         = 8'hAA;
localparam logic [7:0]  CMD_RESULT  = 8'h11;
localparam logic [15:0] PAYLOAD_LEN = 16'd10;
localparam logic [3:0]  LAST_BYTE   = 4'd9;

logic [16:0] final_value_reg;
logic [16:0] err_p1_reg;
logic [16:0] err_p2_reg;
logic [1:0]  winner_reg;

logic [3:0] byte_cnt;
logic [7:0] checksum;
always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        final_value_reg <= 17'd0;
        err_p1_reg <= 17'b0;
        err_p2_reg <= 17'b0;
        winner_reg <= 2'd0;
        byte_cnt <= 4'd0;
        checksum <= 8'd0;
    end else begin
        case(state)
        IDLE: begin
            if(result_start) begin
                final_value_reg <= final_value;
                err_p1_reg <= err_p1;
                err_p2_reg <= err_p2;
                winner_reg <= winner;
                byte_cnt <= 4'd0;
                checksum <= 8'd0;
                state <= SEND_SOF;
            end
        end
        SEND_SOF: begin
            if(result_valid && result_ready) begin
                state <= SEND_CMD;
            end
        end
        SEND_CMD: begin
            if(result_valid && result_ready) begin
                checksum <= checksum ^ result_data;
                state <= SEND_LEN_H;
            end
        end
        SEND_LEN_H: begin
            if(result_valid && result_ready) begin
                checksum <= checksum ^ result_data;
                state <= SEND_LEN_L;
            end
        end
        SEND_LEN_L: begin
            if(result_valid && result_ready) begin
                checksum <= checksum ^ result_data;
                state <= SEND_PAYLOAD;
            end
        end
        SEND_PAYLOAD: begin
            if(result_valid && result_ready) begin
                checksum <= checksum ^ result_data;
                if(byte_cnt == LAST_BYTE) begin
                    state <= SEND_CHECKSUM;
                end else begin
                    byte_cnt <= byte_cnt + 1;
                end
            end
        end
        SEND_CHECKSUM: begin
             if(result_valid && result_ready) begin
                state <= IDLE;
             end
        end
        
        default: begin
            state <= IDLE;
        end
        endcase
    end
end
always_comb begin
    result_data = 8'd0;
    result_valid = 1'b0;
    result_last = 1'b0;
    case(state)
    SEND_SOF: begin
        result_data = SOF;
        result_valid = 1'b1;
    end
    SEND_CMD: begin
        result_data = CMD_RESULT;
        result_valid = 1'b1;
    end

    SEND_LEN_H: begin
        result_data = PAYLOAD_LEN[15:8];
        result_valid = 1'b1;
    end
    SEND_LEN_L: begin
        result_data = PAYLOAD_LEN[7:0];
        result_valid = 1'b1;
    end
    SEND_PAYLOAD: begin
        result_valid = 1'b1;
        case(byte_cnt)
        // final value
        4'd0: result_data = {7'b0, final_value_reg[16]};
        4'd1: result_data = final_value_reg[15:8];
        4'd2: result_data = final_value_reg[7:0];

        // player 1 error
        4'd3: result_data = {7'b0, err_p1_reg[16]};
        4'd4: result_data = err_p1_reg[15:8];
        4'd5: result_data = err_p1_reg[7:0];

        // player 2 error
        4'd6: result_data = {7'b0, err_p2_reg[16]};
        4'd7: result_data = err_p2_reg[15:8];
        4'd8: result_data = err_p2_reg[7:0];

        // winner
        4'd9: result_data = {6'b0, winner_reg};
        default: begin
            result_data = 8'd0;
            result_valid = 1'b0;
        end
        endcase
    end
    SEND_CHECKSUM: begin
        result_data = checksum;
        result_valid = 1'b1;
        result_last = 1'b1;
    end
    default: begin

    end
    endcase
end
endmodule

module cmd_decoder(
    input logic clk,
    input logic reset,
    //judge
    output logic [16:0] guess_p1,
    output logic [16:0] guess_p2,
    output logic [1:0] guess_valid,
    // control unit
    input logic send_img_start,
    input logic tick_10ms,
    input logic pc_start_allowed,
    input logic guess_input_open,
    output logic pc_start,
    output logic [3:0] pc_round_limit,
    output logic guess_done,
    output logic heartbeat_seen,
    
    // uart rx
    input logic [7:0] rx_data,
    input logic rx_valid,
    input logic rx_error,
    // tx controller
    output logic ack_req,
    output logic [7:0] ack_cmd
);
localparam logic [7:0] SOF          = 8'hAA;

localparam logic [7:0] CMD_START    = 8'h01;
localparam logic [7:0] CMD_GUESS_P1 = 8'h02;
localparam logic [7:0] CMD_GUESS_P2 = 8'h03;
localparam logic [7:0] CMD_HEARTBEAT = 8'h04;
localparam logic [7:0] CMD_GUESS_DONE = 8'h05;

localparam logic [7:0] ACK_START    = 8'h81;
localparam logic [7:0] ACK_GUESS_P1 = 8'h82;
localparam logic [7:0] ACK_GUESS_P2 = 8'h83;
localparam logic [7:0] ACK_HEARTBEAT = 8'h84;
localparam logic [7:0] ACK_GUESS_DONE = 8'h85;
localparam logic [7:0] CMD_NACK     = 8'hFF;

typedef enum logic [2:0] {
    IDLE,
    RECV_CMD,
    RECV_LEN_H,
    RECV_LEN_L,
    RECV_PAYLOAD,
    RECV_CHECKSUM,
    EXEC_CMD,
    ERROR
} state_t;
state_t state;

logic [7:0]  cmd_reg;
logic [15:0] len_reg;

logic [15:0]  byte_cnt;

logic [16:0] guess_temp;
logic [3:0] start_rounds;
logic [7:0]  checksum;
logic cmd_valid;
logic len_valid;
logic checksum_match;
logic packet_error;
logic [3:0] rx_gap_ticks;

always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        cmd_reg <= 8'd0;
        len_reg <= 16'd0;
        byte_cnt <= 16'd0;
        guess_temp <= 17'd0;
        start_rounds <= 4'd0;
        checksum <= 8'd0;
        packet_error <= 1'b0;
        pc_start <= 1'b0;
        pc_round_limit <= 4'd0;
        guess_done <= 1'b0;
        heartbeat_seen <= 1'b0;
        rx_gap_ticks <= 4'd0;
        guess_p1 <= 17'd0;
        guess_p2 <= 17'd0;
        guess_valid <= 2'b00;

        ack_req <= 1'b0;
        ack_cmd <= 8'd0;
    end else begin
        pc_start <= 1'b0;
        guess_done <= 1'b0;
        heartbeat_seen <= 1'b0;
        ack_req <= 1'b0;
        if (rx_valid || state == IDLE || state == ERROR || state == EXEC_CMD)
            rx_gap_ticks <= 4'd0;
        else if (tick_10ms)
            rx_gap_ticks <= rx_gap_ticks + 4'd1;

        if(rx_error && state != IDLE && state != ERROR && state != EXEC_CMD) begin
            state <= ERROR;
        end else if (tick_10ms && !rx_valid && rx_gap_ticks == 4'd9 &&
                     state != IDLE && state != ERROR && state != EXEC_CMD) begin
            // Release a partial packet before a reconnect heartbeat arrives.
            state <= IDLE;
        end else begin
        case(state)
        IDLE: begin
            if(rx_valid && rx_data == SOF) begin
                cmd_reg <= 8'd0;
                len_reg <= 16'd0;
                byte_cnt <= 16'd0;
                guess_temp <= 17'd0;
                checksum <= 8'd0;
                packet_error <= 1'b0;
                state <= RECV_CMD;
            end
        end
        RECV_CMD: begin
            if(rx_valid) begin
                cmd_reg <= rx_data;
                checksum <= checksum ^ rx_data;
                state <= RECV_LEN_H;
            end
        end
        RECV_LEN_H: begin
            if(rx_valid) begin
                len_reg[15:8] <= rx_data;
                checksum <= checksum ^ rx_data;
                state <= RECV_LEN_L;
            end
        end
        RECV_LEN_L: begin
            if(rx_valid) begin
                len_reg[7:0] <= rx_data;
                checksum <= checksum ^ rx_data;
                if(!cmd_valid || !len_valid) begin
                    state <= ERROR;
                end else if({len_reg[15:8], rx_data} == 16'd0) begin
                    state <= RECV_CHECKSUM;
                end else begin
                    byte_cnt <= 16'd0;
                    state <= RECV_PAYLOAD;
                end
            end 
        end
        RECV_PAYLOAD: begin
            if(rx_valid) begin
                checksum <= checksum ^ rx_data;

                if(!packet_error) begin
                    if (cmd_reg == CMD_START) begin
                        start_rounds <= rx_data[3:0];
                        packet_error <= (rx_data[7:4] != 4'd0) || (rx_data[3:0] == 4'd0);
                    end else if((byte_cnt == 16'd0) &&
                       (rx_data[7:1] != 7'd0)) begin
                        packet_error <= 1'b1;
                    end else begin
                        case(byte_cnt)
                            16'd0: guess_temp[16] <= rx_data[0];
                            16'd1: guess_temp[15:8] <= rx_data;
                            16'd2: guess_temp[7:0] <= rx_data;
                            default: begin
                            end
                        endcase
                    end
                end

                if(byte_cnt == (len_reg - 16'd1)) begin
                    state <= RECV_CHECKSUM;
                end else begin
                    byte_cnt <= byte_cnt + 16'd1;
                end
            end
        end
        RECV_CHECKSUM: begin
            if(rx_valid) begin
                if(checksum_match && !packet_error) begin
                    state <= EXEC_CMD;
                end else begin
                    state <= ERROR;
                end
            end
        end
        EXEC_CMD: begin
            ack_req <= 1'b1;
            ack_cmd <= CMD_NACK;
            case(cmd_reg)
                CMD_START: begin
                    if (pc_start_allowed) begin
                        pc_start <= 1'b1;
                        // A legacy START without a payload starts a one-round game.
                        pc_round_limit <= (len_reg == 16'd0) ? 4'd1 : start_rounds;
                        ack_cmd <= ACK_START;
                    end
                end
                CMD_GUESS_P1: begin
                    if (guess_input_open) begin
                        guess_p1 <= guess_temp;
                        guess_valid[0] <= 1'b1;
                        ack_cmd <= ACK_GUESS_P1;
                    end
                end
                CMD_GUESS_P2: begin
                    if (guess_input_open) begin
                        guess_p2 <= guess_temp;
                        guess_valid[1] <= 1'b1;
                        ack_cmd <= ACK_GUESS_P2;
                    end
                end
                CMD_HEARTBEAT: begin
                    heartbeat_seen <= 1'b1;
                    ack_cmd <= ACK_HEARTBEAT;
                end
                CMD_GUESS_DONE: begin
                    if (guess_input_open) begin
                        guess_done <= 1'b1;
                        ack_cmd <= ACK_GUESS_DONE;
                    end
                end
                default: begin
                end
            endcase
            state <= IDLE;
        end
        ERROR: begin
            ack_req <= 1'b1;
            ack_cmd <= CMD_NACK;
            state <= IDLE;
        end
        default: begin
            state <= IDLE;
        end
        endcase
        end
        if(send_img_start) begin
            guess_valid <= 2'b00;
        end
        
    end
end
always_comb begin
    cmd_valid = 1'b0;
    len_valid = 1'b0;
    case(cmd_reg)
        CMD_START: begin
            cmd_valid = 1'b1;
            len_valid = ({len_reg[15:8], rx_data} <= 16'd1);
        end
        CMD_HEARTBEAT, CMD_GUESS_DONE: begin
            cmd_valid = 1'b1;
            len_valid = ({len_reg[15:8], rx_data} == 16'd0);
        end
        CMD_GUESS_P1, CMD_GUESS_P2: begin
            cmd_valid =1'b1;
            len_valid = ({len_reg[15:8], rx_data} == 16'd3);
        end

        default: begin
            cmd_valid = 1'b0;
            len_valid = 1'b0;
        end
    endcase
end
assign checksum_match = (checksum == rx_data);

endmodule

module uart_tx(
    input logic clk,
    input logic reset,
    // tx controller
    input logic [7:0] tx_data,
    input logic tx_valid,
    output logic tx_ready,
    output logic tx_done,
    // pc
    output logic RsTx
);
localparam CLK_FREQ  = 100_000_000;
localparam BAUD_RATE = 115_200;

localparam BAUD_CNT_MAX =
    (CLK_FREQ / BAUD_RATE) - 1;
logic [9:0] baud_cnt;
logic [2:0] bit_cnt;
logic [7:0] tx_shift_reg;
logic       baud_tick;

typedef enum logic [1:0] {
    IDLE,
    START_BIT,
    DATA_BIT,
    STOP_BIT
} state_t;

state_t state;
assign baud_tick = (baud_cnt == BAUD_CNT_MAX);

always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        baud_cnt <= 10'd0;
        bit_cnt <= 3'd0;
        tx_shift_reg <= 8'd0;
        tx_done <= 1'b0;
    end else begin
        tx_done <= 1'b0;
        case(state)
            IDLE: begin 
                baud_cnt <= 10'd0;
                bit_cnt <= 3'd0;
                if(tx_valid && tx_ready) begin
                    tx_shift_reg <= tx_data;
                    state <= START_BIT;
                end
            end
            START_BIT: begin
                if(baud_tick) begin
                    baud_cnt <= 10'd0;
                    state <= DATA_BIT;
                end else begin
                    baud_cnt <= baud_cnt + 1;
                end
            end
            DATA_BIT: begin
                if(baud_tick) begin
                    baud_cnt <= 10'd0;
                    if(bit_cnt == 3'd7) begin
                        bit_cnt <= 3'd0;
                        state <= STOP_BIT;
                    end else begin
                        bit_cnt <= bit_cnt + 1;
                        tx_shift_reg <= tx_shift_reg >> 1;
                    end
                end else begin
                    baud_cnt <= baud_cnt + 1;
                end
            end
            STOP_BIT: begin
                if(baud_tick) begin
                    baud_cnt <= 10'd0;
                    tx_done <= 1'b1;
                    state <= IDLE;
                end else begin
                    baud_cnt <= baud_cnt  +1;
                end
            end
            default: begin
            state <= IDLE;
            end
        endcase
    end
end

assign tx_ready = (state == IDLE) && !reset;

always_comb begin
    RsTx = 1'b1;
    case(state)
    IDLE: begin
        RsTx = 1'b1;
    end
    START_BIT: begin
        RsTx = 1'b0;
    end
    DATA_BIT: begin
        RsTx = tx_shift_reg[0];
    end
    STOP_BIT: begin
        RsTx = 1'b1;
    end
    default: begin
        RsTx = 1'b1;
    end
    endcase
end
endmodule

module uart_rx(
    input logic clk,
    input logic reset,
    // pc 
    input logic RsRx,
    // cmd decoder
    output logic [7:0] rx_data,
    output logic rx_valid,
    output logic rx_error
);
localparam CLK_FREQ  = 100_000_000;
localparam BAUD_RATE = 115_200;

localparam BAUD_CNT_MAX =
    (CLK_FREQ / BAUD_RATE) - 1;

localparam HALF_BAUD_CNT_MAX =
    (CLK_FREQ / BAUD_RATE / 2) - 1;


typedef enum logic [1:0] {
    IDLE,
    START_BIT,
    DATA_BIT,
    STOP_BIT
} state_t;

state_t state;

logic rx_sync_1, rx_sync_2;
logic [9:0] baud_cnt;
logic [2:0] bit_cnt;
logic [7:0] rx_shift_reg;

logic sample_tick;

always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        rx_sync_1 <= 1'b1;
        rx_sync_2 <= 1'b1;
    end else begin
        rx_sync_1 <= RsRx;
        rx_sync_2 <= rx_sync_1;
    end
end

always_ff @(posedge clk, posedge reset) begin
    if(reset) begin
        state <= IDLE;
        baud_cnt <= 10'd0;
        bit_cnt <= 3'd0;
        rx_shift_reg <= 8'd0;

        rx_data <= 8'd0;
        rx_valid <= 1'b0;
        rx_error <= 1'b0;
    end else begin
        rx_valid <= 1'b0;
        rx_error <= 1'b0;
        case(state)
        IDLE: begin
            baud_cnt <= 10'd0;
            bit_cnt <= 3'd0;
            if(rx_sync_2 == 1'b0) begin
                rx_shift_reg <= 8'd0;
                state <= START_BIT;
            end
        end
        START_BIT: begin
            if(sample_tick) begin
                baud_cnt <= 10'd0;
                if(rx_sync_2 == 1'b0) begin
                    state <= DATA_BIT;
                end else begin
                    rx_error <= 1'b1;
                    state <= IDLE;
                end
            end else begin
                baud_cnt <= baud_cnt + 1;
            end
        end
        DATA_BIT: begin
            if(sample_tick) begin
                baud_cnt <= 10'd0;
                rx_shift_reg <= { rx_sync_2, rx_shift_reg[7:1]};
                if(bit_cnt == 3'd7) begin
                    bit_cnt <= 3'd0;
                    state <= STOP_BIT;
                end else begin
                    bit_cnt <= bit_cnt + 1;
            end
            end else begin
                baud_cnt <= baud_cnt + 1;
            end
        end
        STOP_BIT: begin
            if(sample_tick) begin
                baud_cnt <= 10'd0;
                if(rx_sync_2 == 1'b1) begin
                    rx_data <= rx_shift_reg;
                    rx_valid <= 1'b1;
                end else begin
                    rx_error <= 1'b1;
                
            end
            state <= IDLE;
        end else begin
            baud_cnt <= baud_cnt + 1;
        end
    end
        default: begin
            state <= IDLE;
        end
        endcase
    end
end

always_comb begin
    sample_tick = 1'b0;
    case(state)
    START_BIT: begin
        sample_tick = (baud_cnt == HALF_BAUD_CNT_MAX);
    end
    DATA_BIT, STOP_BIT: begin
        sample_tick = (baud_cnt == BAUD_CNT_MAX);
    end
    default: begin
        sample_tick = 1'b0;
    end
    endcase
end
endmodule
