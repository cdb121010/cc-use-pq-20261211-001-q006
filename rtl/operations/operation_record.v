
`include "hub_codes.vh"

module operation_record (
    input wire         fire,
    input wire [4:0]   kind,
    input wire [1:0]   station,
    input wire [11:0]  command_ticket,
    input wire [7:0]   command_patience,
    input wire [47:0]  config_data,
    input wire [3:0]   config_result,
    input wire [3:0]   submission_result,
    input wire [3:0]   cancellation_result,
    input wire [3:0]   completion_result,
    input wire [3:0]   maintenance_result,
    input wire [3:0]   plan_result,

    input wire [7:0]   epoch,
    input wire [40:0] request_profile,
    input wire         station_isolated,
    input wire         rearm_ready,
    input wire [1:0]   quiet,
    input wire         waiting,
    input wire [11:0]  waiting_ticket,
    input wire [7:0]  waiting_epoch,
    input wire [7:0]  waiting_age,
    input wire [40:0] waiting_profile,
    input wire         leased,
    input wire [11:0]  lease_ticket,
    input wire [7:0]  lease_epoch,
    input wire [1:0]  phase,
    input wire [7:0]  lease_gap,
    input wire [39:0]  lease_contract,
    input wire         station_maint,
    input wire         station_trial,
    input wire [1:0]  zone_frozen,
    input wire         zone_drained,
    input wire [11:0]  plan_ticket,
    input wire [7:0]  plan_power,
    input wire [7:0]  plan_span,
    input wire [7:0]  trial_remaining,
    input wire [11:0] trunk_used,
    input wire [11:0] west_used,
    input wire [11:0] east_used,

    output wire        submitted,
    output wire        removed,
    output wire        granted,
    output wire        settled,
    output wire        released,
    output wire        tripped,
    output wire        rearmed,
    output wire        maintain_pulse,
    output wire        recover_pulse,
    output wire        trial_start_pulse,
    output wire        trial_end_pulse,
    output wire [126:0] body
);

    reg [3:0] result;
    reg [11:0] ticket;
    reg [7:0] event_epoch;
    reg [1:0] phase_after;
    reg [55:0] detail;
    reg route_submit;
    reg route_remove;
    reg route_grant;
    reg route_settle;
    reg route_release;
    reg route_trip;
    reg route_rearm;
    reg route_maintain;
    reg route_recover;
    reg route_trial_start;
    reg route_trial_end;

    assign submitted = fire && route_submit;
    assign removed = fire && route_remove;
    assign granted = fire && route_grant;
    assign settled = fire && route_settle;
    assign released = fire && route_release;
    assign tripped = fire && route_trip;
    assign rearmed = fire && route_rearm;
    assign maintain_pulse = fire && route_maintain;
    assign recover_pulse = fire && route_recover;
    assign trial_start_pulse = fire && route_trial_start;
    assign trial_end_pulse = fire && route_trial_end;
    assign body = {kind, result, station, ticket, event_epoch, phase, phase_after,
                   trunk_used, west_used, east_used, detail};

    always @* begin
        result = `RESULT_OK;
        ticket = 12'd0;
        event_epoch = epoch;
        phase_after = phase;
        detail = 56'd0;
        route_submit = 1'b0;
        route_remove = 1'b0;
        route_grant = 1'b0;
        route_settle = 1'b0;
        route_release = 1'b0;
        route_trip = 1'b0;
        route_rearm = 1'b0;
        route_maintain = 1'b0;
        route_recover = 1'b0;
        route_trial_start = 1'b0;
        route_trial_end = 1'b0;

        case (kind)
            `EV_SUBMIT: begin
                result = submission_result;
                ticket = command_ticket;
                detail = {7'b0, command_patience, request_profile};
                route_submit = result == `RESULT_OK;
            end
            `EV_CANCEL: begin
                result = cancellation_result;
                ticket = command_ticket;
                if (waiting) begin
                    event_epoch = waiting_epoch;
                    detail[7:0] = waiting_age;
                end
                route_remove = result == `RESULT_OK;
            end
            `EV_FINISH: begin
                result = station_isolated ? `RESULT_OFFLINE : completion_result;
                ticket = command_ticket;
                if (leased)
                    event_epoch = lease_epoch;
                if (result == `RESULT_OK) begin
                    phase_after = `RUN_IDLE;
                    detail[7:0] = lease_gap;
                    route_release = 1'b1;
                end
            end
            `EV_REARM: begin
                ticket = command_ticket;
                detail[1:0] = quiet;
                if (command_ticket != 0)
                    result = `RESULT_INVALID;
                else if (!station_isolated)
                    result = `RESULT_CLEAN;
                else if (!rearm_ready)
                    result = `RESULT_UNSAFE;
                else
                    route_rearm = 1'b1;
            end
            `EV_GRANT: begin
                ticket = waiting_ticket;
                event_epoch = waiting_epoch;
                phase_after = `RUN_STARTING;
                detail = {7'b0, waiting_age, waiting_profile};
                route_grant = 1'b1;
                route_remove = 1'b1;
            end
            `EV_STEADY: begin
                ticket = lease_ticket;
                event_epoch = lease_epoch;
                phase_after = `RUN_STEADY;
                detail[39:0] = lease_contract;
                route_settle = 1'b1;
            end
            `EV_WAIT_END: begin
                ticket = waiting_ticket;
                event_epoch = waiting_epoch;
                detail[7:0] = waiting_age;
                route_remove = 1'b1;
            end
            `EV_RUN_END: begin
                ticket = lease_ticket;
                event_epoch = lease_epoch;
                phase_after = `RUN_IDLE;
                detail[7:0] = lease_gap;
                detail[39:8] = lease_contract[31:0];
                route_release = 1'b1;
            end
            `EV_TRIP: begin
                // Flag bit 16 sits above the power/remaining bytes that the trial
                // branch writes into [15:0], so it cannot be overwritten by them.
                detail[9:8] = {leased, waiting};
                detail[16] = station_trial;
                route_trip = 1'b1;
                // A maintenance trial, an ordinary lease and a frozen wait can coexist.
                // Leases release first; otherwise the trial outranks a parked wait so
                // the trip receipt keeps the trial credential instead of the wait ticket.
                if (leased) begin
                    phase_after = `RUN_IDLE;
                    ticket = lease_ticket;
                    event_epoch = lease_epoch;
                    detail[7:0] = lease_gap;
                    route_release = 1'b1;
                end else if (station_trial) begin
                    ticket = plan_ticket;
                    detail[7:0] = trial_remaining;
                    detail[15:8] = plan_power;
                end else if (waiting) begin
                    ticket = waiting_ticket;
                    event_epoch = waiting_epoch;
                    detail[7:0] = waiting_age;
                    route_remove = 1'b1;
                end
            end
            `EV_CFG_LIMIT, `EV_CFG_LOAD, `EV_CFG_PUB, `EV_CFG_DROP: begin
                result = config_result;
                detail[47:0] = config_data;
                if (kind == `EV_CFG_PUB && result == `RESULT_OK)
                    event_epoch = epoch + 1'b1;
            end
            `EV_CFG_TRIAL: begin
                result = plan_result;
                detail[47:0] = config_data;
            end
            `EV_MAINTAIN: begin
                result = maintenance_result;
                ticket = command_ticket;
                detail[7:0] = {6'd0, zone_frozen};
                detail[8] = zone_drained;
                detail[9] = station_maint;
                route_maintain = result == `RESULT_OK;
            end
            `EV_RECOVER: begin
                result = maintenance_result;
                ticket = command_ticket;
                detail[7:0] = {6'd0, zone_frozen};
                detail[8] = zone_drained;
                route_recover = result == `RESULT_OK;
            end
            `EV_TRIAL: begin
                result = maintenance_result;
                ticket = command_ticket;
                detail[11:0] = plan_ticket;
                detail[19:12] = plan_power;
                detail[27:20] = plan_span;
                detail[28] = zone_drained;
                route_trial_start = result == `RESULT_OK;
            end
            `EV_TRIAL_END: begin
                ticket = plan_ticket;
                detail[11:0] = plan_ticket;
                detail[19:12] = plan_power;
                detail[27:20] = trial_remaining;
                route_trial_end = 1'b1;
            end
            default: result = `RESULT_INVALID;
        endcase
    end
endmodule
