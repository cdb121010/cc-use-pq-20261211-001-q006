
`include "hub_codes.vh"

module power_selector (
    input wire         clk,
    input wire         rst_n,
    input wire [3:0]   pending,
    input wire [3:0]   expired,
    input wire [3:0]   isolated,
    input wire [3:0]   cooling,
    input wire [3:0]   maintenance,
    input wire [3:0]   priority_job,
    input wire [31:0]  ages,
    input wire [31:0]  surge_costs,
    input wire [11:0]  trunk_limit,
    input wire [11:0]  west_limit,
    input wire [11:0]  east_limit,
    input wire [11:0]  trunk_used,
    input wire [11:0]  west_used,
    input wire [11:0]  east_used,
    input wire         grant,
    input wire [1:0]   granted_station,
    output reg         candidate_valid,
    output reg [1:0]   candidate_station,
    output wire [11:0] waiting_reasons,
    output wire [3:0]  eligible
);

    localparam [7:0] PROMOTION_AGE = 8'd8;
    reg [1:0] head;
    wire [3:0] promoted;
    wire [3:0] preferred;
    wire [3:0] contender;
    wire [3:0] candidate_order;
    wire [3:0] promoted_eligible;

    genvar station;
    generate
        for (station = 0; station < 4; station = station + 1) begin : headroom
            wire [7:0] surge = surge_costs[station*8 +: 8];
            wire [7:0] age = ages[station*8 +: 8];
            wire [11:0] branch_limit = station < 2 ? west_limit : east_limit;
            wire [11:0] branch_used = station < 2 ? west_used : east_used;
            wire [12:0] trunk_on_start = {1'b0, trunk_used} + {5'b0, surge};
            wire [12:0] branch_on_start = {1'b0, branch_used} + {5'b0, surge};
            wire trunk_fits = trunk_on_start <= {1'b0, trunk_limit};
            wire branch_fits = branch_on_start <= {1'b0, branch_limit};
            reg [2:0] reason;

            always @* begin
                if (!pending[station])
                    reason = `WAIT_EMPTY;
                else if (maintenance[station])
                    reason = `WAIT_MAINT;
                else if (isolated[station] || cooling[station])
                    reason = `WAIT_HOLD;
                else if (expired[station])
                    reason = `WAIT_EXPIRED;
                else if (!trunk_fits)
                    reason = `WAIT_TRUNK;
                else if (!branch_fits)
                    reason = `WAIT_BRANCH;
                else
                    reason = `WAIT_READY;
            end

            assign eligible[station] = reason == `WAIT_READY;
            assign waiting_reasons[station*3 +: 3] = reason;
            assign promoted[station] = age >= PROMOTION_AGE;
        end
    endgenerate

    assign preferred = eligible & priority_job;
    assign promoted_eligible = eligible & promoted;
    assign contender = (|promoted_eligible) ? promoted_eligible :
                       (|preferred) ? preferred : eligible;
    assign candidate_order = {contender, contender} >> head;

    always @* begin
        candidate_valid = 1'b1;
        candidate_station = head;
        if (candidate_order[0])
            candidate_station = head;
        else if (candidate_order[1])
            candidate_station = head + 2'd1;
        else if (candidate_order[2])
            candidate_station = head + 2'd2;
        else if (candidate_order[3])
            candidate_station = head + 2'd3;
        else
            candidate_valid = 1'b0;
    end

    always @(posedge clk) begin
        if (!rst_n)
            head <= 2'd0;
        else if (grant)
            head <= granted_station + 2'd1;
    end
endmodule

