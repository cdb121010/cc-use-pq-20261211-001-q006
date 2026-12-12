
`include "hub_codes.vh"

// Branch-scoped maintenance and one-shot trial energization.
// A branch under maintenance admits no new normal grants while its waiting
// tickets are frozen and its existing leases run to contract. A trial uses a
// pre-loaded single-use credential and consumes the same published budgets as
// ordinary supply.
module maintenance_bay (
    input wire        clk,
    input wire        rst_n,

    input wire        apply_config,
    input wire [2:0]  config_opcode,
    input wire [1:0]  config_target,
    input wire [47:0] config_value,
    output reg [3:0]  plan_result,

    input wire [2:0]  command_kind,
    input wire [1:0]  command_station,
    input wire [11:0] command_ticket,
    output reg [3:0]  command_result,

    input wire        maintain_fire,
    input wire        recover_fire,
    input wire        trial_start_fire,
    input wire        trial_end_fire,
    input wire [4:0]  record_kind,
    input wire        record_fire,
    input wire        trip_fire,
    input wire [1:0]  event_station,

    input wire [3:0]  leased,
    input wire [3:0]  isolated,
    input wire [3:0]  trip_due,
    input wire [3:0]  pending,
    input wire [11:0] trunk_used,
    input wire [11:0] west_used,
    input wire [11:0] east_used,
    input wire [11:0] trunk_limit,
    input wire [11:0] west_limit,
    input wire [11:0] east_limit,

    output wire [3:0]  maintenance_mask,
    output wire [3:0]  trial_active,
    output wire [31:0] trial_load,
    output wire [3:0]  trial_due,
    output wire [3:0]  trial_was_on,
    output wire [31:0] trial_remaining_bus,
    output wire [11:0] event_plan_ticket,
    output wire [7:0]  event_plan_power,
    output wire [7:0]  event_plan_span,
    output wire [7:0]  event_remaining,
    output wire [1:0]  frozen_orders,
    output wire [1:0]  zone_drained,
    input wire [1:0]  inspect_station,
    output wire        inspect_maint,
    output wire        inspect_trial,
    output wire        inspect_spent,
    output wire [11:0] inspect_ticket,
    output wire [7:0]  inspect_remaining,
    output wire [7:0]  inspect_power
);
    reg maint [0:1];
    reg [11:0] plan_ticket [0:1];
    reg [7:0] plan_power [0:1];
    reg [7:0] plan_span [0:1];
    reg spent [0:1];
    reg live [0:3];
    reg [7:0] remaining [0:3];
    reg [7:0] trip_remaining [0:3];
    reg trial_tripped [0:3];

    integer zone;
    genvar index;

    wire [1:0] cmd_zone = command_station[1:1];
    wire [1:0] evt_zone = event_station[1:1];
    wire [1:0] plan_zone = config_target[1:1];
    wire [7:0] draw [0:3];

    wire [12:0] trunk_on_trial = {1'b0, trunk_used} + {5'b0, plan_power[cmd_zone]};
    wire [12:0] branch_now = cmd_zone == 1'd0 ? {1'b0, west_used} : {1'b0, east_used};
    wire [12:0] branch_limit = cmd_zone == 1'd0 ? {1'b0, west_limit} : {1'b0, east_limit};
    wire [12:0] branch_on_trial = branch_now + {5'b0, plan_power[cmd_zone]};
    wire budget_fits = trunk_on_trial <= {1'b0, trunk_limit} &&
                       branch_on_trial <= branch_limit;

    generate
        for (index = 0; index < 4; index = index + 1) begin : trial_wiring
            assign trial_active[index] = live[index];
            assign draw[index] = live[index] ? plan_power[index[1]] : 8'd0;
            assign trial_load[index*8 +: 8] = draw[index];
            assign trial_due[index] = live[index] && remaining[index] == 8'd0;
            // Stays set through the audited trip record, which may land a cycle
            // after the protection edge already cleared live.
            assign trial_was_on[index] = live[index] || trial_tripped[index];
            assign trial_remaining_bus[index*8 +: 8] =
                live[index] ? remaining[index] : trip_remaining[index];
            assign maintenance_mask[index] = maint[index[1]];
        end
    endgenerate

    assign event_plan_ticket = plan_ticket[evt_zone];
    assign event_plan_power = plan_power[evt_zone];
    assign event_plan_span = plan_span[evt_zone];
    assign event_remaining = remaining[event_station];

    assign frozen_orders[0] = pending[0] || pending[1];
    assign frozen_orders[1] = pending[2] || pending[3];
    assign zone_drained[0] = !leased[0] && !leased[1];
    assign zone_drained[1] = !leased[2] && !leased[3];

    assign inspect_maint = maint[inspect_station[1]];
    assign inspect_trial = live[inspect_station];
    assign inspect_spent = spent[inspect_station[1]];
    assign inspect_ticket = plan_ticket[inspect_station[1]];
    assign inspect_remaining = remaining[inspect_station];
    assign inspect_power = plan_power[inspect_station[1]];

    // Staged trial plan: nonzero credential, nonzero reduced power and span,
    // upper word reserved. A fresh plan re-arms the single-use credential.
    always @* begin
        plan_result = `RESULT_INVALID;
        if (config_opcode == `CFG_TRIAL) begin
            if (config_value[47:32] == 16'd0 &&
                config_value[11:0] != 12'd0 &&
                config_value[19:12] != 8'd0 &&
                config_value[27:20] != 8'd0)
                plan_result = `RESULT_OK;
        end
    end

    always @* begin
        command_result = `RESULT_OK;
        case (command_kind)
            `CMD_MAINTAIN: begin
                if (maint[cmd_zone])
                    command_result = `RESULT_CLEAN;
            end
            `CMD_RECOVER: begin
                if (!maint[cmd_zone])
                    command_result = `RESULT_CLEAN;
                else if (live[{cmd_zone, 1'b0}] || live[{cmd_zone, 1'b1}])
                    command_result = `RESULT_BUSY;
                else if (spent[cmd_zone] ||
                         isolated[{cmd_zone, 1'b0}] ||
                         isolated[{cmd_zone, 1'b1}] ||
                         trip_due[{cmd_zone, 1'b0}] ||
                         trip_due[{cmd_zone, 1'b1}])
                    command_result = `RESULT_UNSAFE;
            end
            `CMD_TRIAL: begin
                if (!maint[cmd_zone])
                    command_result = `RESULT_INVALID;
                else if (command_ticket == 12'd0)
                    command_result = `RESULT_INVALID;
                else if (live[{cmd_zone, 1'b0}] || live[{cmd_zone, 1'b1}])
                    command_result = `RESULT_BUSY;
                else if (spent[cmd_zone])
                    command_result = `RESULT_SPENT;
                else if (command_ticket != plan_ticket[cmd_zone])
                    command_result = `RESULT_TICKET;
                else if (!zone_drained[cmd_zone])
                    command_result = `RESULT_DRAIN;
                else if (isolated[{cmd_zone, 1'b0}] ||
                         isolated[{cmd_zone, 1'b1}] ||
                         trip_due[{cmd_zone, 1'b0}] ||
                         trip_due[{cmd_zone, 1'b1}])
                    command_result = `RESULT_UNSAFE;
                else if (!budget_fits)
                    command_result = `RESULT_CAPACITY;
            end
            default: command_result = `RESULT_OK;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            for (zone = 0; zone < 2; zone = zone + 1) begin
                maint[zone] <= 1'b0;
                plan_ticket[zone] <= 12'd0;
                plan_power[zone] <= 8'd0;
                plan_span[zone] <= 8'd0;
                spent[zone] <= 1'b0;
            end
            for (zone = 0; zone < 4; zone = zone + 1) begin
                live[zone] <= 1'b0;
                remaining[zone] <= 8'd0;
                trip_remaining[zone] <= 8'd0;
                trial_tripped[zone] <= 1'b0;
            end
        end else begin
            for (zone = 0; zone < 4; zone = zone + 1) begin
                if (live[zone] && remaining[zone] != 8'd0)
                    remaining[zone] <= remaining[zone] - 1'b1;
            end

            if (apply_config && plan_result == `RESULT_OK) begin
                plan_ticket[plan_zone] <= config_value[11:0];
                plan_power[plan_zone] <= config_value[19:12];
                plan_span[plan_zone] <= config_value[27:20];
                spent[plan_zone] <= 1'b0;
            end

            if (maintain_fire)
                maint[evt_zone] <= 1'b1;

            if (recover_fire) begin
                maint[evt_zone] <= 1'b0;
                spent[evt_zone] <= 1'b0;
            end

            if (trial_start_fire) begin
                live[event_station] <= 1'b1;
                remaining[event_station] <= plan_span[evt_zone];
                spent[evt_zone] <= 1'b1;
                trial_tripped[event_station] <= 1'b0;
            end

            if (trial_end_fire) begin
                live[event_station] <= 1'b0;
                remaining[event_station] <= 8'd0;
                trial_tripped[event_station] <= 1'b0;
            end

            if (trip_fire) begin
                if (live[event_station]) begin
                    // Latch the trial context so the ordered trip receipt that
                    // follows the protection edge still names the credential.
                    live[event_station] <= 1'b0;
                    trip_remaining[event_station] <= remaining[event_station];
                    trial_tripped[event_station] <= 1'b1;
                    remaining[event_station] <= 8'd0;
                end
            end

            // The latched context is consumed by its own audited trip record.
            if (record_fire && record_kind == `EV_TRIP)
                trial_tripped[event_station] <= 1'b0;
        end
    end
endmodule
