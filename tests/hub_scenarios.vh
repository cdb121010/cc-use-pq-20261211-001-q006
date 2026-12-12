
task linked_supply;
    integer first;
    integer second;
    begin
        reset_hub;
        set_limits(variant == 0 ? 52 : 70, 40, 42);
        command(`CMD_SUBMIT, 0, 101, 60, `RESULT_OK);
        command(`CMD_SUBMIT, 2, 102, 60, `RESULT_OK);
        await_event(0, `EV_GRANT, 101, first);
        await_event(0, `EV_GRANT, 102, second);
        check(log_station[first] == 0 && log_station[second] == 2, "paired intake must preserve station identities");
        check(first < second, "individual grants must follow intake order for this pair");
        if (variant == 0) begin
            check(find_event(first, `EV_STEADY, 101) >= 0, "narrow trunk requires first settle");
            check(log_reserved[second] == 0, "52 is still below the combined steady and inrush draw");
            check(find_event(first, `EV_RUN_END, 101) < second, "second zone waits for real release");
        end else begin
            check(log_reserved[second] == 32, "wide trunk admits the second inrush over the first peak");
        end
        $display("WITNESS linked first_tick=%0d second_tick=%0d second_reservation=%0d",
                 log_tick[first], log_tick[second], log_reserved[second]);
    end
endtask

task derating;
    integer grant_index;
    integer record_index;
    reg [11:0] requested;
    begin
        reset_hub;
        configure(`CFG_PROFILE, 0, profile_word(0, 2, 40, 16, 18, 32), `RESULT_OK);
        configure(`CFG_COMMIT, 0, 0, `RESULT_OK);
        command(`CMD_SUBMIT, 0, 210, 60, `RESULT_OK);
        await_event(0, `EV_GRANT, 210, grant_index);
        requested = variant == 0 ? 20 : 17;
        configure(`CFG_LIMITS, 0, limit_word(requested, requested, requested), `RESULT_OK);
        configure(`CFG_COMMIT, 0, 0, `RESULT_CAPACITY);
        check(policy_epoch == 1 && policy_dirty[4] && trunk_limit == 90, "capacity denial must preserve live and draft");
        await_event(0, `EV_STEADY, 210, record_index);
        configure(`CFG_COMMIT, 0, 0, variant == 0 ? `RESULT_OK : `RESULT_CAPACITY);
        if (variant == 0)
            check(trunk_limit == 20 && trunk_used == 18 && policy_epoch == 2, "safe steady-only derating");
        else
            check(trunk_limit == 90 && switch_enable[0], "below-steady policy remains uncommitted");
        $display("WITNESS derating requested=%0d live=%0d load=%0d epoch=%0d",
                 requested, trunk_limit, trunk_used, policy_epoch);
    end
endtask

task startup_feedback;
    integer transient;
    integer settled;
    integer granted_again;
    begin
        reset_hub;
        configure(`CFG_PROFILE, 0, profile_word(0, 5, 32, 13, 19, 41), `RESULT_OK);
        configure(`CFG_COMMIT, 0, 0, `RESULT_OK);
        command(`CMD_SUBMIT, 0, 300, 35, `RESULT_OK);
        await_event(0, `EV_GRANT, 300, transient);
        if (variant == 0) begin
            command(`CMD_FINISH, 0, 300, 0, `RESULT_EARLY);
            check(inspect_run_phase == `RUN_STARTING && trunk_used == 41, "early feedback returned reserved capacity");
        end
        await_event(0, `EV_STEADY, 300, settled);
        check(log_detail[settled][23:0] == {8'd32, 8'd19, 8'd41},
              "settle record exposes original peak, steady cost, and service budget");
        check(log_tick[settled] - log_tick[transient] == 14, "startup countdown measured at committed edges");
        command(`CMD_FINISH, 0, 300, 0, `RESULT_OK);
        check(inspect_gap != 0 && trunk_used == 0, "finish must release and install gap");
        command(`CMD_SUBMIT, 0, 301, 45, `RESULT_OK);
        await_event(0, `EV_GRANT, 301, granted_again);
        check(log_tick[granted_again] >= log_tick[find_event(0, `EV_FINISH, 300)] + 6,
              "new contract crossed cooldown boundary too soon");
        $display("WITNESS startup early_feedback=%0d startup_width=%0d second_ticket=301",
                 variant == 0, log_tick[settled] - log_tick[transient]);
    end
endtask

task trace_branches;
    integer first;
    integer other;
    reg [1:0] selected;
    reg [111:0] report;
    begin
        reset_hub;
        set_limits(80, 45, 52);
        command(`CMD_SUBMIT, 0, 401, 80, `RESULT_OK);
        await_event(0, `EV_STEADY, 401, first);
        selected = variant == 0 ? 1 : 2;
        command(`CMD_SUBMIT, selected, 402, 60, `RESULT_OK);
        inspect_station = selected;
        cycles(3);
        if (variant == 0) begin
            check(inspect_wait_reason == `WAIT_BRANCH && switch_enable == 4'b0001,
                  "trunk fits but west branch would breach");
            poll(1, selected, report);
            check(report[47:32] > 0 && report[31:16] == 0, "meter must attribute branch-only denial");
            command(`CMD_FINISH, 0, 401, 0, `RESULT_OK);
        end else begin
            check(inspect_run_ticket == 402 && switch_enable[2], "other branch can use free trunk headroom");
            poll(1, selected, report);
            check(report[47:32] == 0, "other branch reported a spurious cap denial");
        end
        await_event(first, `EV_GRANT, 402, other);
        check(log_station[other] == selected, "audit local branch target");
        $display("WITNESS branches station=%0d branch_wait=%0d prior_reserved=%0d",
                 selected, report[47:32], log_reserved[other]);
    end
endtask

task handover;
    integer old_grant;
    integer new_grant;
    reg [47:0] changed;
    reg [111:0] report;
    reg [31:0] report_tick;
    begin
        reset_hub;
        set_limits(55, 55, 55);
        command(`CMD_SUBMIT, 0, 501, 90, `RESULT_OK);
        command(`CMD_SUBMIT, 1, 502, 90, `RESULT_OK);
        inspect_station = 1;
        changed = profile_word(0, 2, 33, 3, 8, 10);
        configure(`CFG_PROFILE, 1, changed, `RESULT_OK);
        check(inspect_draft_profile[7:0] == 10 && inspect_live_profile[7:0] == 32,
              "draft must not mutate published profile");
        configure(variant == 0 ? `CFG_COMMIT : `CFG_ABORT, 0, 0, `RESULT_OK);
        await_event(0, `EV_GRANT, 502, old_grant);
        check(log_epoch[old_grant] == 1 && log_detail[old_grant][7:0] == 32,
              "held request must already own its earlier power contract");
        await_event(0, `EV_STEADY, 502, new_grant);
        command(`CMD_FINISH, 1, 502, 0, `RESULT_OK);
        command(`CMD_SUBMIT, 1, 503, 60, `RESULT_OK);
        await_event(0, `EV_GRANT, 503, new_grant);
        check(log_detail[new_grant][7:0] == (variant == 0 ? 10 : 32),
              "next work must reflect committed or aborted contract");
        check(log_epoch[new_grant] == (variant == 0 ? 2 : 1), "new grant carries its intake epoch");
        poll(2, 0, report);
        report_tick = meter_report_sample;
        check(report[11:0] >= 50 && report[95:84] == 55, "meter peak and limit");
        cycles(5);
        check(meter_report_valid && meter_report_sample == report_tick && meter_report_data === report,
              "meter response must hold while live contract advances");
        meter_report_ready = 1;
        cycles(1);
        check(!meter_report_valid, "meter response handshake retires the sample");
        $display("WITNESS handover old_epoch=%0d new_epoch=%0d old_surge=%0d new_surge=%0d peak=%0d",
                 log_epoch[old_grant], log_epoch[new_grant], log_detail[old_grant][7:0],
                 log_detail[new_grant][7:0], report[11:0]);
    end
endtask

task incident;
    integer at_steady;
    integer at_trip;
    integer i;
    reg [111:0] report;
    reg [111:0] timeline;
    begin
        reset_hub;
        command(`CMD_SUBMIT, 0, 601, 80, `RESULT_OK);
        await_event(0, `EV_STEADY, 601, at_steady);
        if (variant == 0) begin
            event_ready = 0;
            for (i = 0; i < 8; i = i + 1)
                drive_command(`CMD_CANCEL, 1, 620 + i, 0);
            check(journal_count == 8 && journal_peak == 8, "audit tail must fill");
        end
        #1 fault[0] = 1'b1;
        #1;
        check(!switch_enable[0] && trunk_used == 18, "physical fault must gate ahead of ledger release");
        cycles(6);
        check(inspect_locked, "synchronized fault must latch isolation");
        if (variant == 0) begin
            check(inspect_trip_due && trunk_used == 18, "durable terminal record must own the release");
            check(journal_wait_clocks != 0 && !cmd_ready && !cfg_ready, "full audit blocks all event writers");
            event_ready = 1;
        end else
            check(!inspect_trip_due && trunk_used == 0, "open journal releases the affected contract");
        await_event(at_steady + 1, `EV_TRIP, 601, at_trip);
        check(log_reserved[at_trip] == 18 && trunk_used == 0, "trip audit must capture pre-release load");
        configure(`CFG_LIMITS, 0, limit_word(50, 50, 50), `RESULT_OK);
        command(`CMD_SUBMIT, 0, 602, 80, `RESULT_OFFLINE);
        command(`CMD_REARM, 0, 0, 0, `RESULT_UNSAFE);
        fault = 0;
        cycles(7);
        command(`CMD_REARM, 0, 0, 0, `RESULT_OK);
        command(`CMD_SUBMIT, 0, 602, 80, `RESULT_OK);
        await_event(at_trip, `EV_GRANT, 602, at_steady);
        poll(0, 0, report);
        check(report[71:56] == 2 && report[87:72] == 1 && report[103:88] == 1,
              "meter must separate two starts, one release and one protective stop");
        if (variant == 0)
            check(report[31:16] >= 2, "meter missed dark reservation under audit pressure");
        else
            check(report[31:16] <= 2, "direct trip held reservation unexpectedly long");
        $display("WITNESS incident trip_tick=%0d audit_stall=%0d dark_ticks=%0d new_enable=%b",
                 log_tick[at_trip], journal_wait_clocks, report[31:16], switch_enable);
        meter_report_ready = 1;
        cycles(1);
        poll(4, 0, timeline);
        check(timeline[63:48] == report[31:16] && timeline[47:32] == 0,
              "longest dark interval survives a fresh request");
    end
endtask

task reserve_pressure;
    integer index;
    reg [7:0] selected_wait;
    begin
        reset_hub;
        set_limits(40, 40, 40);
        command(`CMD_SUBMIT, 2, 701, 80, `RESULT_OK);
        await_event(0, `EV_STEADY, 701, index);
        selected_wait = variant == 0 ? 7 : 70;
        command(`CMD_SUBMIT, 0, 702, selected_wait, `RESULT_OK);
        if (variant == 0) begin
            command(`CMD_SUBMIT, 3, 703, 80, `RESULT_OK);
            await_event(0, `EV_WAIT_END, 702, index);
            check(log_detail[index][7:0] == selected_wait && switch_enable == 4'b0100,
                  "capacity blockage consumes patience without power");
        end else begin
            cycles(9);
            check(find_event(0, `EV_GRANT, 702) < 0, "promoted wait is not a capacity bypass");
            command(`CMD_SUBMIT, 3, 703, 80, `RESULT_OK);
        end
        command(`CMD_FINISH, 2, 701, 0, `RESULT_OK);
        await_event(0, `EV_GRANT, variant == 0 ? 703 : 702, index);
        check(log_reserved[index] == 0, "new candidate starts after the first lease released");
        $display("WITNESS reserve patience=%0d next_ticket=%0d wait_age=%0d",
                 selected_wait, log_ticket[index], log_detail[index][48:41]);
    end
endtask

task ticket_replay;
    integer hit;
    integer mark;
    begin
        reset_hub;
        set_limits(0, 0, 0);
        command(`CMD_SUBMIT, 1, 801, 90, `RESULT_OK);
        command(`CMD_SUBMIT, 1, 801, 90, `RESULT_BUSY);
        command(`CMD_CANCEL, 1, variant == 0 ? 802 : 801, 0,
                variant == 0 ? `RESULT_TICKET : `RESULT_OK);
        inspect_station = 1;
        cycles(1);
        check(inspect_pending == (variant == 0), "cancel must correlate exactly");
        set_limits(90, 58, 62);
        if (variant == 0) begin
            await_event(0, `EV_STEADY, 801, hit);
            command(`CMD_FINISH, 1, 802, 0, `RESULT_TICKET);
            check(inspect_run_ticket == 801 && switch_enable[1], "wrong report released another lease");
            command(`CMD_FINISH, 1, 801, 0, `RESULT_OK);
        end else begin
            mark = log_size;
            cycles(5);
            check(find_event(0, `EV_GRANT, 801) < 0 && log_size == mark, "canceled order cannot start later");
            command(`CMD_FINISH, 1, 801, 0, `RESULT_MISSING);
        end
        $display("WITNESS tickets wrong_cancel=%0d old_has_grant=%0d", variant == 0,
                 find_event(0, `EV_GRANT, 801) >= 0);
    end
endtask

task maintenance_case;
    integer mark;
    integer start_ev;
    integer submit_ev;
    integer end_ev;
    integer trip_ev;
    integer grant_ev;
    integer i;
    reg [7:0] frozen_age;
    reg [47:0] trial_plan;
    reg [111:0] report;
    begin
        reset_hub;
        // Generous trunk and east branch so the four-beat bound measures arbitration,
        // not capacity; west stays tight enough to expose trial budget checks.
        set_limits(90, 40, 62);
        // Pre-loaded single-use credential for the west branch: reduced power 10, span 6.
        trial_plan = {20'd0, 8'd6, 8'd10, 12'd777};
        configure(`CFG_TRIAL, 0, trial_plan, `RESULT_OK);
        configure(`CFG_TRIAL, 0, {20'd0, 8'd6, 8'd10, 12'd0}, `RESULT_INVALID);
        configure(`CFG_TRIAL, 2, {20'd0, 8'd6, 8'd10, 12'd888}, `RESULT_OK);

        // Existing west lease must be allowed to finish its contract.
        command(`CMD_SUBMIT, 0, 1001, 90, `RESULT_OK);
        await_event(0, `EV_GRANT, 1001, mark);
        command(`CMD_MAINTAIN, 1, 0, 0, `RESULT_OK);
        check(inspect_maint && inspect_maint === 1'b1, "west branch enters maintenance");
        inspect_station = 0;
        check(inspect_maint, "maintenance view follows the whole branch");
        check(switch_enable[0], "already leased equipment keeps its contract");

        // New ordinary orders can still be received but cannot start; patience freezes.
        command(`CMD_SUBMIT, 1, 1002, 90, `RESULT_OK);
        inspect_station = 1;
        cycles(4);
        check(inspect_wait_reason == `WAIT_MAINT, "held order parked behind maintenance");
        frozen_age = inspect_wait_age;
        cycles(4);
        check(inspect_wait_age == frozen_age, "frozen order must not consume patience budget");

        // Trial before the branch drains is refused.
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_DRAIN);
        check(!inspect_spent, "refused trial does not spend the credential");

        // The other branch keeps operating while west is under maintenance.
        command(`CMD_SUBMIT, 2, 1003, 90, `RESULT_OK);
        await_event(0, `EV_GRANT, 1003, mark);
        check(switch_enable[2], "ordinary work continues on the unaffected branch");

        // Let the west lease finish, then the branch is drained and safe.
        await_event(0, `EV_RUN_END, 1001, mark);
        command(`CMD_TRIAL, 1, 776, 0, `RESULT_TICKET);
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_OK);
        check(inspect_trial && inspect_spent, "accepted trial spends the single-use credential");
        check(switch_enable[1], "trial permit energizes the designated station");
        check(west_used == 10 && trunk_used == 10 + east_used, "trial power enters the shared ledger");
        // While the trial is live it owns the station; the spent credential is checked after.
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_BUSY);

        // An ordinary order on the unaffected branch is admitted while the trial is still live.
        mark = log_size;
        command(`CMD_SUBMIT, 3, 1004, 90, `RESULT_OK);
        await_event(mark, `EV_SUBMIT, 1004, submit_ev);

        await_event(0, `EV_TRIAL_END, 777, end_ev);
        check(log_detail[end_ev][19:12] == 10 && log_detail[end_ev][27:20] == 0,
              "trial end record carries trial power and exhausted remaining span");
        check(inspect_maint && !inspect_trial, "branch stays in maintenance after the trial");
        check(west_used == 0, "ledger releases trial power at the audited end");

        // With east budget available, the held order grants within four beats of intake
        // and never later than four beats after the trial window closes.
        await_event(mark, `EV_GRANT, 1004, grant_ev);
        check(log_tick[grant_ev] - log_tick[submit_ev] <= 4,
              "other-branch ordinary order waits at most four beats with budget available");
        check(log_tick[grant_ev] <= log_tick[end_ev] + 4,
              "unaffected branch is not held back by the maintenance trial");

        // Once the trial ends, reusing the consumed credential without a new plan is refused.
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_SPENT);

        // A new plan re-arms the single-use credential.
        configure(`CFG_TRIAL, 0, trial_plan, `RESULT_OK);
        // Published limits still bind the trial: a legal but tight west branch cannot fit power 10.
        set_limits(90, 8, 62);
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_CAPACITY);
        set_limits(90, 40, 62);

        // Fault during a second trial: protection trips, rearm alone does not resume the queue.
        command(`CMD_TRIAL, 1, 777, 0, `RESULT_OK);
        check(switch_enable[1], "freshly armed credential allows another trial");
        #1 fault[1] = 1'b1;
        #1;
        check(!switch_enable[1], "protection cuts the trial immediately");
        await_event(0, `EV_TRIP, 777, trip_ev);
        // bit16 identifies the trial; a frozen ordinary order may still be waiting
        // at the same station, which bit[9:8] reports independently.
        check(log_detail[trip_ev][16] === 1'b1, "trip receipt flags the maintenance trial");
        check(log_detail[trip_ev][15:8] == 8'd10, "trip receipt carries the trial power");
        fault = 0;
        cycles(7);
        // The held order is still parked with the age captured before the trials.
        inspect_station = 1;
        check(inspect_pending && inspect_wait_age == frozen_age,
              "frozen order survives the trials without consuming patience");
        command(`CMD_REARM, 1, 0, 0, `RESULT_OK);
        // Even with the fault cleared, a spent credential keeps recovery unsafe:
        // only the maintainer ends maintenance after explicitly re-arming.
        command(`CMD_RECOVER, 1, 0, 0, `RESULT_UNSAFE);
        configure(`CFG_TRIAL, 0, trial_plan, `RESULT_OK);
        command(`CMD_RECOVER, 1, 0, 0, `RESULT_OK);
        check(!inspect_maint, "maintainer-only recovery clears the branch");

        // Frozen queue resumes under normal budget; the same ticket is granted.
        await_event(0, `EV_GRANT, 1002, mark);
        check(log_ticket[mark] == 1002 && switch_enable[1],
              "held order grants after recovery under normal budget");
        poll(0, 1, report);
        check(report[71:56] >= 1, "meter counts the trial energization as a start");
        $display("WITNESS maintenance frozen_age=%0d trial_end_tick=%0d trip_tick=%0d",
                 frozen_age, log_tick[end_ev], log_tick[trip_ev]);
    end
endtask

task restart_case;
    integer index;
    reg [111:0] report;
    reg [11:0] before_reset;
    begin
        reset_hub;
        if (variant != 0)
            set_limits(25, 25, 25);
        command(`CMD_SUBMIT, 0, 901, 80, `RESULT_OK);
        if (variant == 0)
            await_event(0, `EV_GRANT, 901, index);
        else begin
            cycles(1);
            check(inspect_pending, "test must start reset with queued work");
        end
        event_ready = 0;
        drive_command(`CMD_CANCEL, 3, 905, 0);
        poll(0, 0, report);
        check(journal_count != 0, "reset must start with unread audit");
        before_reset = trunk_used;
        if (variant == 0)
            check(before_reset != 0 && switch_enable[0], "reset must exercise live switch");
        reset_hub;
        check(policy_epoch == 0 && trunk_limit == 90 && !inspect_pending && !meter_report_valid,
              "cold reset restores policy and clears queue/report");
        command(`CMD_SUBMIT, 0, 902, 80, `RESULT_OK);
        await_event(0, `EV_GRANT, 902, index);
        check(find_event(0, `EV_GRANT, 901) < 0 && log_ticket[0] == 902,
              "audit epoch after reset must contain only new work");
        $display("WITNESS restart pre_reset_load=%0d pre_reset_had_queue=%0d first_new_ticket=%0d",
                 before_reset, variant != 0, log_ticket[0]);
    end
endtask






