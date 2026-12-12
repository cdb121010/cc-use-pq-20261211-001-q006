
`include "hub_codes.vh"

module dispatch_order (
    input wire       clk,
    input wire       rst_n,
    input wire       audit_slot,
    input wire [3:0] trips,
    input wire [3:0] run_deadlines,
    input wire [3:0] wait_deadlines,
    input wire [3:0] startup_done,
    input wire [3:0] trial_due,
    input wire [3:0] isolated,

    input wire       command_valid,
    output wire      command_ready,
    input wire [2:0] command_kind,
    input wire [1:0] command_station,
    input wire       config_valid,
    output wire      config_ready,
    input wire [2:0] config_kind,
    input wire [1:0] config_station,

    input wire       grant_valid,
    input wire [1:0] grant_station,

    output reg       event_valid,
    output wire      fire,
    output reg [4:0] event_kind,
    output reg [1:0] event_station
);
    reg prefer_config;
    reg prefer_grant;
    reg host_selected;
    reg grant_selected;
    reg config_selected;

    wire host_valid = command_valid || config_valid;
    wire use_config = config_valid && (!command_valid || prefer_config);
    wire [3:0] expiring = run_deadlines & ~isolated;
    wire [3:0] abandoning = wait_deadlines & ~isolated;
    wire [3:0] settling = startup_done & ~isolated;
    wire [3:0] trials_ending = trial_due & ~isolated;

    function [1:0] first_station;
        input [3:0] mask;
        begin
            if (mask[0])
                first_station = 2'd0;
            else if (mask[1])
                first_station = 2'd1;
            else if (mask[2])
                first_station = 2'd2;
            else
                first_station = 2'd3;
        end
    endfunction

    assign fire = rst_n && audit_slot && event_valid;
    assign command_ready = fire && host_selected && !config_selected;
    assign config_ready = fire && host_selected && config_selected;

    always @* begin
        host_selected = 1'b0;
        config_selected = 1'b0;
        grant_selected = 1'b0;
        event_valid = 1'b1;
        event_kind = `EV_SUBMIT;
        event_station = 2'd0;

        if (|trips) begin
            event_kind = `EV_TRIP;
            event_station = first_station(trips);
        end else if (|expiring) begin
            event_kind = `EV_RUN_END;
            event_station = first_station(expiring);
        end else if (|abandoning) begin
            event_kind = `EV_WAIT_END;
            event_station = first_station(abandoning);
        end else if (|settling) begin
            event_kind = `EV_STEADY;
            event_station = first_station(settling);
        end else if (|trials_ending) begin
            event_kind = `EV_TRIAL_END;
            event_station = first_station(trials_ending);
        end else if (grant_valid && (!host_valid || prefer_grant)) begin
            grant_selected = 1'b1;
            event_kind = `EV_GRANT;
            event_station = grant_station;
        end else if (host_valid) begin
            host_selected = 1'b1;
            config_selected = use_config;
            if (use_config) begin
                event_station = config_station;
                case (config_kind)
                    `CFG_LIMITS: event_kind = `EV_CFG_LIMIT;
                    `CFG_PROFILE: event_kind = `EV_CFG_LOAD;
                    `CFG_COMMIT: event_kind = `EV_CFG_PUB;
                    `CFG_ABORT: event_kind = `EV_CFG_DROP;
                    `CFG_TRIAL: event_kind = `EV_CFG_TRIAL;
                    default: event_kind = `EV_CFG_TRIAL;
                endcase
            end else begin
                event_station = command_station;
                case (command_kind)
                    `CMD_SUBMIT: event_kind = `EV_SUBMIT;
                    `CMD_CANCEL: event_kind = `EV_CANCEL;
                    `CMD_FINISH: event_kind = `EV_FINISH;
                    `CMD_REARM: event_kind = `EV_REARM;
                    `CMD_MAINTAIN: event_kind = `EV_MAINTAIN;
                    `CMD_RECOVER: event_kind = `EV_RECOVER;
                    `CMD_TRIAL: event_kind = `EV_TRIAL;
                    default: event_kind = `EV_SUBMIT;
                endcase
            end
        end else begin
            event_valid = 1'b0;
        end
    end

    // Only a recorded choice advances arbitration. Held attempts carry no effect.
    always @(posedge clk) begin
        if (!rst_n) begin
            prefer_config <= 1'b0;
            prefer_grant <= 1'b0;
        end else if (fire) begin
            if (host_selected) begin
                prefer_config <= !config_selected;
                prefer_grant <= 1'b1;
            end else if (grant_selected) begin
                prefer_grant <= 1'b0;
            end
        end
    end
endmodule
