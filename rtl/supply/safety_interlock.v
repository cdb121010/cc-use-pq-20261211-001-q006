
module safety_interlock (
    input wire         clk,
    input wire         rst_n,
    input wire [3:0]   fault,
    input wire [3:0]   leased,
    input wire [3:0]   deadline,
    input wire         trip_recorded,
    input wire         rearm,
    input wire         release_lease,
    input wire [1:0]   change_station,
    input wire [7:0]   required_gap,
    input wire [3:0]   trial_permit,
    output wire [3:0]  isolated,
    output wire [3:0]  cooling,
    output wire [3:0]  switch_enable,
    output wire [3:0]  trip_due,
    output wire [3:0]  rearm_ready,
    output wire [3:0]  synchronized_fault,
    output reg [3:0]   locked,
    output wire [7:0]  quiet_cycles,
    output wire [31:0] gap_remaining
);
    reg [3:0] fault_meta;
    reg [3:0] fault_sync;
    reg [3:0] unreported;
    reg [1:0] quiet [0:3];
    reg [7:0] gap [0:3];

    integer station;
    genvar index;

    assign synchronized_fault = fault_sync;
    assign isolated = fault_sync | locked;
    assign trip_due = unreported;
    // Raw protection level cuts ordinary and maintenance permits alike, ahead
    // of the synchronized capture that owns the ledger release.
    assign switch_enable = (leased | trial_permit) & ~fault & ~isolated &
                           ~deadline & {4{rst_n}};

    generate
        for (index = 0; index < 4; index = index + 1) begin : safety_status
            assign cooling[index] = gap[index] != 8'd0;
            assign rearm_ready[index] = locked[index] &&
                                        !unreported[index] &&
                                        !fault_sync[index] &&
                                        quiet[index] == 2'd3;
            assign quiet_cycles[index*2 +: 2] = quiet[index];
            assign gap_remaining[index*8 +: 8] = gap[index];
        end
    endgenerate

    // Inputs must remain high through the two synchronizer samples.
    // The raw level gates the physical permit even before that capture.
    always @(posedge clk) begin
        if (!rst_n) begin
            fault_meta <= 4'b0000;
            fault_sync <= 4'b0000;
        end else begin
            fault_meta <= fault;
            fault_sync <= fault_meta;
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            locked <= 4'b0000;
            unreported <= 4'b0000;
            for (station = 0; station < 4; station = station + 1) begin
                quiet[station] <= 2'd0;
                gap[station] <= 8'd0;
            end
        end else begin
            for (station = 0; station < 4; station = station + 1) begin
                if (fault_sync[station])
                    quiet[station] <= 2'd0;
                else if (quiet[station] != 2'd3)
                    quiet[station] <= quiet[station] + 1'b1;

                if (gap[station] != 8'd0)
                    gap[station] <= gap[station] - 1'b1;

                if (fault_sync[station] && !locked[station]) begin
                    locked[station] <= 1'b1;
                    unreported[station] <= 1'b1;
                end
            end

            if (trip_recorded)
                unreported[change_station] <= 1'b0;

            if (rearm)
                locked[change_station] <= 1'b0;

            if (release_lease)
                gap[change_station] <= required_gap;
        end
    end
endmodule


