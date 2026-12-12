
`include "hub_codes.vh"

module lease_bank (
    input wire         clk,
    input wire         rst_n,

    input wire         grant,
    input wire         settle,
    input wire         release_lease,
    input wire [1:0]   change_station,
    input wire [11:0]  grant_ticket,
    input wire [7:0]   grant_epoch,
    input wire [40:0]  grant_profile,

    input wire [1:0]   command_station,
    input wire [11:0]  command_ticket,
    output reg [3:0]   completion_result,

    input wire [1:0]   inspect_station,
    output wire [1:0]  inspect_phase,
    output wire [11:0] inspect_ticket,
    output wire [7:0]  inspect_epoch,
    output wire [7:0]  inspect_remaining,
    output wire [7:0]  inspect_reserved,

    output wire [1:0]  event_phase,
    output wire [11:0] event_ticket,
    output wire [7:0]  event_epoch,
    output wire [7:0]  event_gap,
    output wire [39:0] event_contract,
    input wire [31:0]  trial_load,
    output wire [3:0]  leased,
    output wire [3:0]  settle_due,
    output wire [3:0]  deadline,
    output wire [31:0] station_cost,
    output wire [11:0] trunk_used,
    output wire [11:0] west_used,
    output wire [11:0] east_used
);
    reg [1:0] phase [0:3];
    reg [7:0] remaining [0:3];
    reg [11:0] ticket [0:3];
    reg [7:0] epoch [0:3];
    reg [7:0] surge [0:3];
    reg [7:0] steady [0:3];
    reg [7:0] service_ticks [0:3];
    reg [7:0] gap [0:3];

    wire [7:0] cost [0:3];
    integer station;
    genvar index;

    assign inspect_phase = phase[inspect_station];
    assign inspect_ticket = leased[inspect_station] ? ticket[inspect_station] : 12'd0;
    assign inspect_epoch = leased[inspect_station] ? epoch[inspect_station] : 8'd0;
    assign inspect_remaining = remaining[inspect_station];
    assign inspect_reserved = cost[inspect_station];

    assign event_phase = phase[change_station];
    assign event_ticket = leased[change_station] ? ticket[change_station] : 12'd0;
    assign event_epoch = leased[change_station] ? epoch[change_station] : 8'd0;
    assign event_gap = gap[change_station];
    assign event_contract = leased[change_station] ?
        {gap[change_station], remaining[change_station], service_ticks[change_station],
         steady[change_station], surge[change_station]} : 40'd0;

    assign west_used = {4'b0, cost[0]} + {4'b0, cost[1]};
    assign east_used = {4'b0, cost[2]} + {4'b0, cost[3]};
    assign trunk_used = west_used + east_used;

    generate
        for (index = 0; index < 4; index = index + 1) begin : station_lease
            wire starting = phase[index] == `RUN_STARTING;
            wire running = phase[index] == `RUN_STEADY;
            wire elapsed = remaining[index] == 0;

            assign station_cost[index*8 +: 8] = cost[index];
            assign leased[index] = starting || running;
            assign settle_due[index] = starting && elapsed;
            assign deadline[index] = running && elapsed;
            // A gate may already be off. Reserved power changes on its audited transition.
            // Maintenance trials are separate permits but share the same ledger budgets.
            assign cost[index] = starting ? surge[index] :
                                 running ? steady[index] :
                                 trial_load[index*8 +: 8];
        end
    endgenerate

    always @* begin
        completion_result = `RESULT_OK;
        if (!leased[command_station])
            completion_result = `RESULT_MISSING;
        else if (ticket[command_station] != command_ticket)
            completion_result = `RESULT_TICKET;
        else if (phase[command_station] == `RUN_STARTING)
            completion_result = `RESULT_EARLY;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            for (station = 0; station < 4; station = station + 1) begin
                phase[station] <= `RUN_IDLE;
                remaining[station] <= 8'd0;
                ticket[station] <= 12'd0;
                epoch[station] <= 8'd0;
                surge[station] <= 8'd0;
                steady[station] <= 8'd0;
                service_ticks[station] <= 8'd0;
                gap[station] <= 8'd0;
            end
        end else begin
            for (station = 0; station < 4; station = station + 1) begin
                if (leased[station] && remaining[station] != 0)
                    remaining[station] <= remaining[station] - 1'b1;
            end

            if (grant) begin
                phase[change_station] <= `RUN_STARTING;
                ticket[change_station] <= grant_ticket;
                epoch[change_station] <= grant_epoch;
                surge[change_station] <= grant_profile[7:0];
                steady[change_station] <= grant_profile[15:8];
                remaining[change_station] <= grant_profile[23:16];
                service_ticks[change_station] <= grant_profile[31:24];
                gap[change_station] <= grant_profile[39:32];
            end

            if (settle) begin
                phase[change_station] <= `RUN_STEADY;
                remaining[change_station] <= service_ticks[change_station];
            end

            if (release_lease) begin
                phase[change_station] <= `RUN_IDLE;
                remaining[change_station] <= 8'd0;
            end
        end
    end
endmodule



