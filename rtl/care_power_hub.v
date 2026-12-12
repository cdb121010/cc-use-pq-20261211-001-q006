
`include "hub_codes.vh"

module care_power_hub (
    input wire         clk,
    input wire         rst_n,
    input wire [3:0]   fault,
    output wire [3:0]  switch_enable,

    input wire         cmd_valid,
    output wire        cmd_ready,
    input wire [2:0]   cmd_kind,
    input wire [1:0]   cmd_station,
    input wire [11:0]  cmd_ticket,
    input wire [7:0]   cmd_patience,

    input wire         cfg_valid,
    output wire        cfg_ready,
    input wire [2:0]   cfg_kind,
    input wire [1:0]   cfg_station,
    input wire [47:0]  cfg_data,

    output wire        event_valid,
    input wire         event_ready,
    output wire [15:0] event_sequence,
    output wire [31:0] event_tick,
    output wire [4:0]  event_kind,
    output wire [3:0]  event_result,
    output wire [1:0]  event_station,
    output wire [11:0] event_ticket,
    output wire [7:0]  event_epoch,
    output wire [1:0]  event_before_phase,
    output wire [1:0]  event_after_phase,
    output wire [11:0] event_trunk_before,
    output wire [11:0] event_west_before,
    output wire [11:0] event_east_before,
    output wire [55:0] event_detail,

    input wire [1:0]   inspect_station,
    output wire        inspect_pending,
    output wire [2:0]  inspect_wait_reason,
    output wire [11:0] inspect_wait_ticket,
    output wire [7:0]  inspect_wait_age,
    output wire [7:0]  inspect_wait_patience,
    output wire [7:0]  inspect_wait_epoch,
    output wire [40:0] inspect_wait_profile,
    output wire [1:0]  inspect_run_phase,
    output wire [11:0] inspect_run_ticket,
    output wire [7:0]  inspect_run_epoch,
    output wire [7:0]  inspect_run_remaining,
    output wire [7:0]  inspect_run_reserved,
    output wire        inspect_locked,
    output wire        inspect_fault_sync,
    output wire        inspect_trip_due,
    output wire [1:0]  inspect_quiet,
    output wire [7:0]  inspect_gap,
    output wire        inspect_maint,
    output wire        inspect_trial,
    output wire        inspect_spent,
    output wire [11:0] inspect_trial_ticket,
    output wire [7:0]  inspect_trial_remaining,
    output wire [7:0]  inspect_trial_power,
    output wire [40:0] inspect_live_profile,
    output wire [40:0] inspect_draft_profile,

    output wire [7:0]  policy_epoch,
    output wire [4:0]  policy_dirty,
    output wire [35:0] policy_draft_limits,
    output wire [11:0] trunk_limit,
    output wire [11:0] west_limit,
    output wire [11:0] east_limit,
    output wire [11:0] trunk_used,
    output wire [11:0] west_used,
    output wire [11:0] east_used,
    output wire [3:0]  journal_count,
    output wire [3:0]  journal_peak,
    output wire [15:0] journal_wait_clocks,
    output wire [15:0] journal_next_sequence,

    input wire         meter_poll_valid,
    output wire        meter_poll_ready,
    input wire [2:0]   meter_poll_page,
    input wire [1:0]   meter_poll_station,
    output wire        meter_report_valid,
    input wire         meter_report_ready,
    output wire [2:0]  meter_report_page,
    output wire [1:0]  meter_report_station,
    output wire [31:0] meter_report_sample,
    output wire [111:0] meter_report_data
);
    wire [3:0] pending;
    wire [3:0] expired;
    wire [3:0] priority_job;
    wire [31:0] ages;
    wire [31:0] surge_costs;
    wire [3:0] leased;
    wire [3:0] settle_due;
    wire [3:0] run_deadline;
    wire [3:0] isolated;
    wire [3:0] cooling;
    wire [3:0] trips;
    wire [3:0] rearm_ready;
    wire [3:0] locked;
    wire [3:0] synchronized_fault;
    wire [7:0] quiet_cycles;
    wire [31:0] gap_remaining;
    wire [11:0] waiting_reasons;
    wire [31:0] station_cost;
    wire [3:0] metered_energized = (leased | trial_energized) & ~isolated & ~run_deadline;

    wire [3:0] maintenance_mask;
    wire [3:0] trial_active;
    wire [31:0] trial_load;
    wire [3:0] trial_due;
    wire [3:0] trial_was_on;
    wire [3:0] trial_energized;
    wire [31:0] trial_remaining_bus;
    wire [11:0] bay_ticket;
    wire [7:0] bay_remaining;
    wire [7:0] bay_power;
    wire [7:0] bay_span;
    wire [1:0] frozen_orders;
    wire [1:0] zone_drained;
    wire [3:0] plan_result;
    wire [3:0] maintenance_result;
    wire maintain_pulse;
    wire recover_pulse;
    wire trial_start_pulse;
    wire trial_end_pulse;
    wire policy_apply;

    wire [40:0] request_profile;
    wire [3:0] config_result;
    wire [3:0] submission_result;
    wire [3:0] cancellation_result;
    wire [3:0] completion_result;

    wire grant_candidate;
    wire [1:0] grant_station;
    wire [1:0] change_station;
    wire [4:0] change_kind;
    wire proposed_record;
    wire record_ready;
    wire fire;
    wire [126:0] record_body;
    wire [126:0] published_body;

    wire [11:0] waiting_ticket;
    wire [7:0] waiting_epoch;
    wire [7:0] waiting_age;
    wire [40:0] waiting_profile;
    wire [11:0] active_ticket;
    wire [7:0] active_epoch;
    wire [1:0] active_phase;
    wire [7:0] required_gap;
    wire [39:0] active_contract;

    wire submit;
    wire remove;
    wire grant;
    wire settle;
    wire release_lease;
    wire trip;
    wire rearm;

    assign inspect_wait_reason = waiting_reasons[inspect_station*3 +: 3];
    assign inspect_locked = locked[inspect_station];
    assign inspect_fault_sync = synchronized_fault[inspect_station];
    assign inspect_trip_due = trips[inspect_station];
    assign inspect_quiet = quiet_cycles[inspect_station*2 +: 2];
    assign inspect_gap = gap_remaining[inspect_station*8 +: 8];

    assign {event_kind, event_result, event_station, event_ticket, event_epoch,
            event_before_phase, event_after_phase, event_trunk_before,
            event_west_before, event_east_before, event_detail} = published_body;

    assign policy_apply = cfg_ready && cfg_kind != `CFG_TRIAL;

    site_policy contractbook (
        .clk(clk),
        .rst_n(rst_n),
        .apply(policy_apply),
        .opcode(cfg_kind),
        .target(cfg_station),
        .value(cfg_data),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used),
        .request_station(cmd_station),
        .inspect_station(inspect_station),
        .request_profile(request_profile),
        .inspect_profile(inspect_live_profile),
        .inspect_draft_profile(inspect_draft_profile),
        .result(config_result),
        .epoch(policy_epoch),
        .trunk_limit(trunk_limit),
        .west_limit(west_limit),
        .east_limit(east_limit),
        .draft_limits(policy_draft_limits),
        .dirty(policy_dirty)
    );

    waiting_room intake (
        .clk(clk),
        .rst_n(rst_n),
        .submit(submit),
        .remove(remove),
        .change_station(change_station),
        .new_ticket(cmd_ticket),
        .new_patience(cmd_patience),
        .new_epoch(policy_epoch),
        .new_profile(request_profile),
        .command_station(cmd_station),
        .command_ticket(cmd_ticket),
        .command_patience(cmd_patience),
        .leased(leased),
        .isolated(isolated),
        .frozen_mask(maintenance_mask),
        .submission_result(submission_result),
        .cancellation_result(cancellation_result),
        .inspect_station(inspect_station),
        .inspect_pending(inspect_pending),
        .inspect_ticket(inspect_wait_ticket),
        .inspect_age(inspect_wait_age),
        .inspect_patience(inspect_wait_patience),
        .inspect_epoch(inspect_wait_epoch),
        .inspect_profile(inspect_wait_profile),
        .event_ticket(waiting_ticket),
        .event_epoch(waiting_epoch),
        .event_age(waiting_age),
        .event_profile(waiting_profile),
        .pending(pending),
        .expired(expired),
        .priority_job(priority_job),
        .ages(ages),
        .surge_costs(surge_costs)
    );

    power_selector admissions (
        .clk(clk),
        .rst_n(rst_n),
        .pending(pending),
        .expired(expired),
        .isolated(isolated),
        .cooling(cooling),
        .maintenance(maintenance_mask),
        .priority_job(priority_job),
        .ages(ages),
        .surge_costs(surge_costs),
        .trunk_limit(trunk_limit),
        .west_limit(west_limit),
        .east_limit(east_limit),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used),
        .grant(grant),
        .granted_station(change_station),
        .candidate_valid(grant_candidate),
        .candidate_station(grant_station),
        .waiting_reasons(waiting_reasons),
        .eligible()
    );

    lease_bank supply (
        .clk(clk),
        .rst_n(rst_n),
        .grant(grant),
        .settle(settle),
        .release_lease(release_lease),
        .change_station(change_station),
        .grant_ticket(waiting_ticket),
        .grant_epoch(waiting_epoch),
        .grant_profile(waiting_profile),
        .command_station(cmd_station),
        .command_ticket(cmd_ticket),
        .completion_result(completion_result),
        .inspect_station(inspect_station),
        .inspect_phase(inspect_run_phase),
        .inspect_ticket(inspect_run_ticket),
        .inspect_epoch(inspect_run_epoch),
        .inspect_remaining(inspect_run_remaining),
        .inspect_reserved(inspect_run_reserved),
        .event_phase(active_phase),
        .event_ticket(active_ticket),
        .event_epoch(active_epoch),
        .event_gap(required_gap),
        .event_contract(active_contract),
        .trial_load(trial_load),
        .leased(leased),
        .settle_due(settle_due),
        .deadline(run_deadline),
        .station_cost(station_cost),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used)
    );

    safety_interlock protection (
        .clk(clk),
        .rst_n(rst_n),
        .fault(fault),
        .leased(leased),
        .deadline(run_deadline),
        .trip_recorded(trip),
        .rearm(rearm),
        .release_lease(release_lease),
        .change_station(change_station),
        .required_gap(required_gap),
        .trial_permit(trial_energized),
        .isolated(isolated),
        .cooling(cooling),
        .switch_enable(switch_enable),
        .trip_due(trips),
        .rearm_ready(rearm_ready),
        .synchronized_fault(synchronized_fault),
        .locked(locked),
        .quiet_cycles(quiet_cycles),
        .gap_remaining(gap_remaining)
    );

    dispatch_order ordering (
        .clk(clk),
        .rst_n(rst_n),
        .audit_slot(record_ready),
        .trips(trips),
        .run_deadlines(run_deadline),
        .wait_deadlines(expired),
        .startup_done(settle_due),
        .trial_due(trial_due),
        .isolated(isolated),
        .command_valid(cmd_valid),
        .command_ready(cmd_ready),
        .command_kind(cmd_kind),
        .command_station(cmd_station),
        .config_valid(cfg_valid),
        .config_ready(cfg_ready),
        .config_kind(cfg_kind),
        .config_station(cfg_station),
        .grant_valid(grant_candidate),
        .grant_station(grant_station),
        .event_valid(proposed_record),
        .fire(fire),
        .event_kind(change_kind),
        .event_station(change_station)
    );

    genvar bay_index;
    generate
        for (bay_index = 0; bay_index < 4; bay_index = bay_index + 1) begin : trial_gating
            assign trial_energized[bay_index] =
                trial_active[bay_index] &&
                trial_remaining_bus[bay_index*8 +: 8] != 8'd0;
        end
    endgenerate

    maintenance_bay bay (
        .clk(clk),
        .rst_n(rst_n),
        .apply_config(cfg_ready),
        .config_opcode(cfg_kind),
        .config_target(cfg_station),
        .config_value(cfg_data),
        .plan_result(plan_result),
        .command_kind(cmd_kind),
        .command_station(cmd_station),
        .command_ticket(cmd_ticket),
        .command_result(maintenance_result),
        .maintain_fire(maintain_pulse),
        .recover_fire(recover_pulse),
        .trial_start_fire(trial_start_pulse),
        .trial_end_fire(trial_end_pulse),
        .record_kind(change_kind),
        .record_fire(fire),
        .trip_fire(trip),
        .event_station(change_station),
        .leased(leased),
        .isolated(isolated),
        .trip_due(trips),
        .pending(pending),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used),
        .trunk_limit(trunk_limit),
        .west_limit(west_limit),
        .east_limit(east_limit),
        .inspect_station(inspect_station),
        .maintenance_mask(maintenance_mask),
        .trial_active(trial_active),
        .trial_load(trial_load),
        .trial_due(trial_due),
        .trial_was_on(trial_was_on),
        .trial_remaining_bus(trial_remaining_bus),
        .event_plan_ticket(bay_ticket),
        .event_plan_power(bay_power),
        .event_plan_span(bay_span),
        .event_remaining(bay_remaining),
        .frozen_orders(frozen_orders),
        .zone_drained(zone_drained),
        .inspect_maint(inspect_maint),
        .inspect_trial(inspect_trial),
        .inspect_spent(inspect_spent),
        .inspect_ticket(inspect_trial_ticket),
        .inspect_remaining(inspect_trial_remaining),
        .inspect_power(inspect_trial_power)
    );

    operation_record transaction (
        .fire(fire),
        .kind(change_kind),
        .station(change_station),
        .command_ticket(cmd_ticket),
        .command_patience(cmd_patience),
        .config_data(cfg_data),
        .config_result(config_result),
        .submission_result(submission_result),
        .cancellation_result(cancellation_result),
        .completion_result(completion_result),
        .maintenance_result(maintenance_result),
        .plan_result(plan_result),
        .epoch(policy_epoch),
        .request_profile(request_profile),
        .station_isolated(isolated[change_station]),
        .rearm_ready(rearm_ready[change_station]),
        .quiet(quiet_cycles[change_station*2 +: 2]),
        .waiting(pending[change_station]),
        .waiting_ticket(waiting_ticket),
        .waiting_epoch(waiting_epoch),
        .waiting_age(waiting_age),
        .waiting_profile(waiting_profile),
        .leased(leased[change_station]),
        .lease_ticket(active_ticket),
        .lease_epoch(active_epoch),
        .phase(active_phase),
        .lease_gap(required_gap),
        .lease_contract(active_contract),
        .station_maint(maintenance_mask[change_station]),
        .station_trial(trial_was_on[change_station]),
        .zone_frozen(frozen_orders),
        .zone_drained(zone_drained[change_station[1]]),
        .plan_ticket(bay_ticket),
        .plan_power(bay_power),
        .plan_span(bay_span),
        .trial_remaining(bay_remaining),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used),
        .submitted(submit),
        .removed(remove),
        .granted(grant),
        .settled(settle),
        .released(release_lease),
        .tripped(trip),
        .rearmed(rearm),
        .maintain_pulse(maintain_pulse),
        .recover_pulse(recover_pulse),
        .trial_start_pulse(trial_start_pulse),
        .trial_end_pulse(trial_end_pulse),
        .body(record_body)
    );

    event_fifo #(
        .ADDRESS_BITS(3),
        .BODY_WIDTH(127)
    ) journal (
        .clk(clk),
        .rst_n(rst_n),
        .record_valid(proposed_record),
        .record_ready(record_ready),
        .record_body(record_body),
        .event_valid(event_valid),
        .event_ready(event_ready),
        .event_body(published_body),
        .event_sequence(event_sequence),
        .event_tick(event_tick),
        .count(journal_count),
        .high_water(journal_peak),
        .full_cycles(journal_wait_clocks),
        .next_sequence(journal_next_sequence)
    );

    use_meter operations_meter (
        .clk(clk),
        .rst_n(rst_n),
        .energized(metered_energized),
        .leased(leased),
        .pending(pending),
        .waiting_reasons(waiting_reasons),
        .station_cost(station_cost),
        .trunk_used(trunk_used),
        .west_used(west_used),
        .east_used(east_used),
        .trunk_limit(trunk_limit),
        .west_limit(west_limit),
        .east_limit(east_limit),
        .granted(grant),
        .released(release_lease),
        .tripped(trip),
        .event_station(change_station),
        .poll_valid(meter_poll_valid),
        .poll_ready(meter_poll_ready),
        .poll_page(meter_poll_page),
        .poll_station(meter_poll_station),
        .report_valid(meter_report_valid),
        .report_ready(meter_report_ready),
        .report_page(meter_report_page),
        .report_station(meter_report_station),
        .report_sample(meter_report_sample),
        .report_data(meter_report_data)
    );
endmodule






