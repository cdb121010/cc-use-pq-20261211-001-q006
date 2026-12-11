
module event_fifo #(
    parameter ADDRESS_BITS = 3,
    parameter BODY_WIDTH = 108
) (
    input wire                   clk,
    input wire                   rst_n,
    input wire                   record_valid,
    output wire                  record_ready,
    input wire [BODY_WIDTH-1:0]  record_body,

    output wire                  event_valid,
    input wire                   event_ready,
    output wire [BODY_WIDTH-1:0] event_body,
    output wire [15:0]           event_sequence,
    output wire [31:0]           event_tick,

    output reg [ADDRESS_BITS:0]  count,
    output reg [ADDRESS_BITS:0]  high_water,
    output reg [15:0]           full_cycles,
    output wire [15:0]          next_sequence
);
    localparam DEPTH = 1 << ADDRESS_BITS;
    localparam WORD_BITS = BODY_WIDTH + 48;
    reg [WORD_BITS-1:0] words [0:DEPTH-1];
    reg [ADDRESS_BITS-1:0] head;
    reg [ADDRESS_BITS-1:0] tail;
    reg [15:0] sequence_number;
    reg [31:0] tick;
    reg [ADDRESS_BITS:0] next_count;

    wire pop = event_ready && event_valid;
    wire push = record_valid && record_ready;

    assign event_valid = rst_n && count != 0;
    assign record_ready = rst_n && (count < DEPTH || pop);
    assign {event_sequence, event_tick, event_body} =
        event_valid ? words[head] : {WORD_BITS{1'b0}};
    assign next_sequence = sequence_number;

    always @* begin
        case ({push, pop})
            2'b10: next_count = count + 1'b1;
            2'b01: next_count = count - 1'b1;
            default: next_count = count;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            head <= 0;
            tail <= 0;
            count <= 0;
            high_water <= 0;
            full_cycles <= 16'd0;
            sequence_number <= 16'd0;
            tick <= 32'd0;
        end else begin
            tick <= tick + 1'b1;
            count <= next_count;
            if (next_count > high_water)
                high_water <= next_count;
            if (count == DEPTH && !pop && full_cycles != 16'hffff)
                full_cycles <= full_cycles + 1'b1;

            if (push) begin
                words[tail] <= {sequence_number, tick, record_body};
                tail <= tail + 1'b1;
                sequence_number <= sequence_number + 1'b1;
            end
            if (pop)
                head <= head + 1'b1;
        end
    end
endmodule

