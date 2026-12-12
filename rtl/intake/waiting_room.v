
`include "hub_codes.vh"

module waiting_room (
    input wire         clk,
    input wire         rst_n,
    input wire         submit,
    input wire         remove,
    input wire [1:0]   change_station,
    input wire [11:0]  new_ticket,
    input wire [7:0]   new_patience,
    input wire [7:0]   new_epoch,
    input wire [40:0]  new_profile,

    input wire [1:0]   command_station,
    input wire [11:0]  command_ticket,
    input wire [7:0]   command_patience,
    input wire [3:0]   leased,
    input wire [3:0]   isolated,
    input wire [3:0]   frozen_mask,
    output reg [3:0]   submission_result,
    output reg [3:0]   cancellation_result,

    input wire [1:0]   inspect_station,
    output wire        inspect_pending,
    output wire [11:0] inspect_ticket,
    output wire [7:0]  inspect_age,
    output wire [7:0]  inspect_patience,
    output wire [7:0]  inspect_epoch,
    output wire [40:0] inspect_profile,

    output wire [11:0] event_ticket,
    output wire [7:0]  event_epoch,
    output wire [7:0]  event_age,
    output wire [40:0] event_profile,

    output reg [3:0]   pending,
    output wire [3:0]  expired,
    output wire [3:0]  priority_job,
    output wire [31:0] ages,
    output wire [31:0] surge_costs
);

    reg [11:0] ticket [0:3];
    reg [7:0] age [0:3];
    reg [7:0] patience [0:3];
    reg [7:0] epoch [0:3];
    reg [40:0] profile [0:3];

    integer station;
    genvar index;

    assign inspect_pending = pending[inspect_station];
    assign inspect_ticket = inspect_pending ? ticket[inspect_station] : 12'd0;
    assign inspect_age = inspect_pending ? age[inspect_station] : 8'd0;
    assign inspect_patience = inspect_pending ? patience[inspect_station] : 8'd0;
    assign inspect_epoch = inspect_pending ? epoch[inspect_station] : 8'd0;
    assign inspect_profile = inspect_pending ? profile[inspect_station] : 41'd0;

    assign event_ticket = pending[change_station] ? ticket[change_station] : 12'd0;
    assign event_epoch = pending[change_station] ? epoch[change_station] : 8'd0;
    assign event_age = pending[change_station] ? age[change_station] : 8'd0;
    assign event_profile = pending[change_station] ? profile[change_station] : 41'd0;

    generate
        for (index = 0; index < 4; index = index + 1) begin : waiting_summary
            assign expired[index] = pending[index] && age[index] >= patience[index];
            assign priority_job[index] = pending[index] && profile[index][40];
            assign ages[index*8 +: 8] = age[index];
            assign surge_costs[index*8 +: 8] = profile[index][7:0];
        end
    endgenerate

    always @* begin
        submission_result = `RESULT_OK;
        if (command_ticket == 0 || command_patience == 0)
            submission_result = `RESULT_INVALID;
        // A protection lock closes intake; maintenance alone still accepts orders.
        else if (isolated[command_station])
            submission_result = `RESULT_OFFLINE;
        else if (pending[command_station] || leased[command_station])
            submission_result = `RESULT_BUSY;
    end

    always @* begin
        cancellation_result = `RESULT_OK;
        if (!pending[command_station])
            cancellation_result = `RESULT_MISSING;
        else if (ticket[command_station] != command_ticket)
            cancellation_result = `RESULT_TICKET;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            pending <= 4'b0000;
            for (station = 0; station < 4; station = station + 1) begin
                ticket[station] <= 12'd0;
                age[station] <= 8'd0;
                patience[station] <= 8'd0;
                epoch[station] <= 8'd0;
                profile[station] <= 41'd0;
            end
        end else begin
            for (station = 0; station < 4; station = station + 1) begin
                // Maintenance freezes the patience budget: held orders neither
                // age nor expire while their branch is under maintenance.
                if (pending[station] && !frozen_mask[station] &&
                    age[station] < patience[station])
                    age[station] <= age[station] + 1'b1;
            end

            if (remove) begin
                pending[change_station] <= 1'b0;
                age[change_station] <= 8'd0;
            end

            if (submit) begin
                pending[change_station] <= 1'b1;
                ticket[change_station] <= new_ticket;
                age[change_station] <= 8'd0;
                patience[change_station] <= new_patience;
                epoch[change_station] <= new_epoch;
                profile[change_station] <= new_profile;
            end
        end
    end
endmodule


