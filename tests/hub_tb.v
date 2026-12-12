
`timescale 1ns/1ps
`include "hub_codes.vh"

module hub_tb;
    reg clk;
    reg rst_n;
    reg [3:0] fault;
    wire [3:0] switch_enable;
    reg cmd_valid;
    wire cmd_ready;
    reg [2:0] cmd_kind;
    reg [1:0] cmd_station;
    reg [11:0] cmd_ticket;
    reg [7:0] cmd_patience;
    reg cfg_valid;
    wire cfg_ready;
    reg [2:0] cfg_kind;
    reg [1:0] cfg_station;
    reg [47:0] cfg_data;
    wire event_valid;
    reg event_ready;
    wire [15:0] event_sequence;
    wire [31:0] event_tick;
    wire [4:0] event_kind;
    wire [3:0] event_result;
    wire [1:0] event_station;
    wire [11:0] event_ticket;
    wire [7:0] event_epoch;
    wire [1:0] event_before_phase;
    wire [1:0] event_after_phase;
    wire [11:0] event_trunk_before;
    wire [11:0] event_west_before;
    wire [11:0] event_east_before;
    wire [55:0] event_detail;
    reg [1:0] inspect_station;
    wire inspect_pending;
    wire [2:0] inspect_wait_reason;
    wire [11:0] inspect_wait_ticket;
    wire [7:0] inspect_wait_age;
    wire [7:0] inspect_wait_patience;
    wire [7:0] inspect_wait_epoch;
    wire [40:0] inspect_wait_profile;
    wire [1:0] inspect_run_phase;
    wire [11:0] inspect_run_ticket;
    wire [7:0] inspect_run_epoch;
    wire [7:0] inspect_run_remaining;
    wire [7:0] inspect_run_reserved;
    wire inspect_locked;
    wire inspect_fault_sync;
    wire inspect_trip_due;
    wire [1:0] inspect_quiet;
    wire [7:0] inspect_gap;
    wire inspect_maint;
    wire inspect_trial;
    wire inspect_spent;
    wire [11:0] inspect_trial_ticket;
    wire [7:0] inspect_trial_remaining;
    wire [7:0] inspect_trial_power;
    wire [40:0] inspect_live_profile;
    wire [40:0] inspect_draft_profile;
    wire [7:0] policy_epoch;
    wire [4:0] policy_dirty;
    wire [35:0] policy_draft_limits;
    wire [11:0] trunk_limit;
    wire [11:0] west_limit;
    wire [11:0] east_limit;
    wire [11:0] trunk_used;
    wire [11:0] west_used;
    wire [11:0] east_used;
    wire [3:0] journal_count;
    wire [3:0] journal_peak;
    wire [15:0] journal_wait_clocks;
    wire [15:0] journal_next_sequence;
    reg meter_poll_valid;
    wire meter_poll_ready;
    reg [2:0] meter_poll_page;
    reg [1:0] meter_poll_station;
    wire meter_report_valid;
    reg meter_report_ready;
    wire [2:0] meter_report_page;
    wire [1:0] meter_report_station;
    wire [31:0] meter_report_sample;
    wire [111:0] meter_report_data;
    reg [4:0] log_kind [0:255];
    reg [3:0] log_result [0:255];
    reg [1:0] log_station [0:255];
    reg [11:0] log_ticket [0:255];
    reg [7:0] log_epoch [0:255];
    reg [31:0] log_tick [0:255];
    reg [55:0] log_detail [0:255];
    reg [11:0] log_reserved [0:255];
    integer log_size = 0;
    integer cycle_count = 0;
    integer variant = 0;
    reg [174:0] stall_record;
    reg stalled;
    reg [127:0] test_case;
    reg [8191:0] dump_path;
    wire [174:0] frame = {
        event_sequence, event_tick, event_kind, event_result, event_station,
        event_ticket, event_epoch, event_before_phase, event_after_phase,
        event_trunk_before, event_west_before, event_east_before, event_detail
    };

    care_power_hub dut (.*);
    always #5 clk = ~clk;

    always @(posedge clk) begin
        cycle_count = cycle_count + 1;
        if (cycle_count > 5000)
            $fatal(1, "testbench watchdog");
        if (!rst_n) begin
            log_size = 0;
            stalled = 0;
        end else begin
            if (stalled && (!event_valid || stall_record !== frame))
                $fatal(1, "audit response changed under backpressure");
            stalled = event_valid && !event_ready;
            stall_record = frame;
            if (event_valid && event_ready) begin
                if (event_sequence !== log_size[15:0])
                    $fatal(1, "audit sequence mismatch got=%0d expected=%0d",
                           event_sequence, log_size);
                if (log_size > 0 && event_tick <= log_tick[log_size-1])
                    $fatal(1, "records out of event time order");
                if (event_trunk_before !== event_west_before + event_east_before)
                    $fatal(1, "audit trunk and branch totals differ");
                log_kind[log_size] = event_kind;
                log_result[log_size] = event_result;
                log_station[log_size] = event_station;
                log_ticket[log_size] = event_ticket;
                log_epoch[log_size] = event_epoch;
                log_detail[log_size] = event_detail;
                log_tick[log_size] = event_tick;
                log_reserved[log_size] = event_trunk_before;
                $display("event seq=%0d tick=%0d kind=%0d result=%0d station=%0d ticket=%0d epoch=%0d phase=%0d>%0d reserved=%0d",
                         event_sequence, event_tick, event_kind, event_result,
                         event_station, event_ticket, event_epoch, event_before_phase,
                         event_after_phase, event_trunk_before);
                log_size = log_size + 1;
            end
        end
    end

    always @(negedge clk) begin
        if (rst_n) begin
            if (trunk_used > trunk_limit || west_used > west_limit || east_used > east_limit)
                $fatal(1, "configured budget oversubscribed");
            if (trunk_used !== west_used + east_used)
                $fatal(1, "live ledger mismatch");
            if ((switch_enable & fault) != 0)
                $fatal(1, "faulty station still permitted");
            if (journal_count > 8 || journal_peak > 8)
                $fatal(1, "audit headroom overflow");
        end
    end

    task check;
        input integer condition;
        input [767:0] explanation;
        begin
            if (condition !== 1)
                $fatal(1, "%0s", explanation);
        end
    endtask

    task cycles;
        input integer count;
        integer i;
        begin
            for (i = 0; i < count; i = i + 1)
                @(negedge clk);
        end
    endtask

    task reset_hub;
        begin
            @(negedge clk);
            rst_n = 0;
            fault = 0;
            event_ready = 1;
            cmd_valid = 0;
            cfg_valid = 0;
            meter_poll_valid = 0;
            meter_report_ready = 1;
            inspect_station = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
            cycles(1);
            check(switch_enable == 0 && trunk_used == 0 && journal_count == 0,
                  "cold reset must clear switches, ledger and audit");
        end
    endtask

    function integer find_event;
        input integer start_index;
        input [4:0] kind;
        input [11:0] ticket;
        integer i;
        begin
            find_event = -1;
            for (i = start_index; i < log_size; i = i + 1)
                if (find_event < 0 && log_kind[i] == kind && log_ticket[i] == ticket)
                    find_event = i;
        end
    endfunction

    task await_event;
        input integer start_index;
        input [4:0] kind;
        input [11:0] ticket;
        output integer index;
        integer spins;
        begin
            index = find_event(start_index, kind, ticket);
            for (spins = 0; spins < 100 && index < 0; spins = spins + 1) begin
                cycles(1);
                index = find_event(start_index, kind, ticket);
            end
            if (index < 0)
                $fatal(1, "missing event kind=%0d ticket=%0d", kind, ticket);
        end
    endtask

    task drive_command;
        input [2:0] kind;
        input [1:0] station;
        input [11:0] ticket;
        input [7:0] patience;
        begin
            cmd_kind = kind;
            cmd_station = station;
            cmd_ticket = ticket;
            cmd_patience = patience;
            cmd_valid = 1;
            @(posedge clk);
            while (!cmd_ready)
                @(posedge clk);
            @(negedge clk);
            cmd_valid = 0;
        end
    endtask

    task command;
        input [2:0] kind;
        input [1:0] station;
        input [11:0] ticket;
        input [7:0] patience;
        input [3:0] result;
        integer before_log;
        integer hit;
        reg [4:0] expected_event;
        begin
            case (kind)
                `CMD_SUBMIT: expected_event = `EV_SUBMIT;
                `CMD_CANCEL: expected_event = `EV_CANCEL;
                `CMD_FINISH: expected_event = `EV_FINISH;
                `CMD_REARM: expected_event = `EV_REARM;
                `CMD_MAINTAIN: expected_event = `EV_MAINTAIN;
                `CMD_RECOVER: expected_event = `EV_RECOVER;
                `CMD_TRIAL: expected_event = `EV_TRIAL;
                default: expected_event = `EV_SUBMIT;
            endcase
            before_log = log_size;
            drive_command(kind, station, ticket, patience);
            await_event(before_log, expected_event, ticket, hit);
            if (log_result[hit] !== result || log_station[hit] !== station)
                $fatal(1, "cmd kind=%0d station=%0d ticket=%0d expected=%0d got=%0d",
                       kind, station, ticket, result, log_result[hit]);
        end
    endtask

    function [47:0] limit_word;
        input [11:0] trunk;
        input [11:0] west;
        input [11:0] east;
        begin
            limit_word = {12'd0, east, west, trunk};
        end
    endfunction

    function [47:0] profile_word;
        input priority_bit;
        input [7:0] gap;
        input [7:0] service;
        input [7:0] inrush;
        input [7:0] steady;
        input [7:0] surge;
        begin
            profile_word = {7'd0, priority_bit, gap, service, inrush, steady, surge};
        end
    endfunction

    task configure;
        input [2:0] kind;
        input [1:0] station;
        input [47:0] data;
        input [3:0] result;
        integer before_log;
        integer hit;
        begin
            before_log = log_size;
            cfg_kind = kind;
            cfg_station = station;
            cfg_data = data;
            cfg_valid = 1;
            @(posedge clk);
            while (!cfg_ready)
                @(posedge clk);
            @(negedge clk);
            cfg_valid = 0;
            await_event(before_log, kind == `CFG_TRIAL ? `EV_CFG_TRIAL :
                                                  5'd9 + {2'd0, kind}, 0, hit);
            if (log_result[hit] !== result || log_station[hit] !== station)
                $fatal(1, "cfg kind=%0d station=%0d expected=%0d got=%0d",
                      kind, station, result, log_result[hit]);
            check(log_detail[hit][47:0] == data, "configuration audit lost caller input");
        end
    endtask

    task set_limits;
        input [11:0] trunk;
        input [11:0] west;
        input [11:0] east;
        begin
            configure(`CFG_LIMITS, 0, limit_word(trunk, west, east), `RESULT_OK);
            configure(`CFG_COMMIT, 0, 0, `RESULT_OK);
        end
    endtask

    task poll;
        input [2:0] page;
        input [1:0] station;
        output [111:0] data;
        begin
            meter_report_ready = 0;
            meter_poll_valid = 1;
            meter_poll_page = page;
            meter_poll_station = station;
            @(posedge clk);
            while (!meter_poll_ready)
                @(posedge clk);
            @(negedge clk);
            meter_poll_valid = 0;
            check(meter_report_valid, "poll must pin a report until accepted");
            check(meter_report_page == page && meter_report_station == station,
                  "meter returned a different requested scope");
            data = meter_report_data;
        end
    endtask

    `include "tests/hub_scenarios.vh"

    initial begin
        clk = 0;
        rst_n = 0;
        fault = 0;
        cmd_valid = 0;
        cmd_kind = 0;
        cmd_station = 0;
        cmd_ticket = 0;
        cmd_patience = 0;
        cfg_valid = 0;
        cfg_kind = 0;
        cfg_station = 0;
        cfg_data = 0;
        event_ready = 1;
        inspect_station = 0;
        meter_poll_valid = 0;
        meter_poll_page = 0;
        meter_poll_station = 0;
        meter_report_ready = 1;
        if (!$value$plusargs("case=%s", test_case))
            test_case = "all";
        if (!$value$plusargs("variant=%d", variant))
            variant = 0;
        if ($value$plusargs("vcd=%s", dump_path)) begin
            $dumpfile(dump_path);
            $dumpvars(0, hub_tb);
        end
        if (test_case == "all") begin
            for (variant = 0; variant <= 1; variant = variant + 1) begin
                linked_supply;
                derating;
                startup_feedback;
                trace_branches;
                handover;
                incident;
                reserve_pressure;
                ticket_replay;
                restart_case;
                maintenance_case;
            end
        end else if (test_case == "linked") linked_supply;
        else if (test_case == "derating") derating;
        else if (test_case == "startup") startup_feedback;
        else if (test_case == "branches") trace_branches;
        else if (test_case == "handover") handover;
        else if (test_case == "incident") incident;
        else if (test_case == "reserve") reserve_pressure;
        else if (test_case == "tickets") ticket_replay;
        else if (test_case == "restart") restart_case;
        else if (test_case == "maintenance") maintenance_case;
        else $fatal(1, "unknown integration case %0s", test_case);
        $display("PASS hub case=%0s variant=%0d", test_case, variant);
        $finish;
    end
endmodule




