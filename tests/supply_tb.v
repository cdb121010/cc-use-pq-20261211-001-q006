
`timescale 1ns/1ps
`include "hub_codes.vh"

module supply_tb;
    reg clk = 0;
    reg rst_n = 0;
    reg [3:0] pending = 0;
    reg [3:0] expired = 0;
    reg [3:0] isolated = 0;
    reg [3:0] cooling = 0;
    reg [3:0] maintenance = 0;
    reg [3:0] priority_job = 0;
    reg [31:0] ages = 0;
    reg [31:0] surge_costs = {8'd20, 8'd20, 8'd20, 8'd20};
    reg [11:0] trunk_limit = 90;
    reg [11:0] west_limit = 50;
    reg [11:0] east_limit = 50;
    reg [11:0] trunk_used = 0;
    reg [11:0] west_used = 0;
    reg [11:0] east_used = 0;
    reg grant = 0;
    reg [1:0] granted_station = 0;
    wire candidate_valid;
    wire [1:0] candidate_station;
    wire [11:0] waiting_reasons;
    wire [3:0] eligible;

    reg record_valid = 0;
    wire record_ready;
    reg [7:0] record_body = 0;
    wire event_valid;
    reg event_ready = 0;
    wire [7:0] event_body;
    wire [15:0] event_sequence;
    wire [31:0] event_tick;
    wire [1:0] count;
    wire [1:0] high_water;
    wire [15:0] full_cycles;
    wire [15:0] next_sequence;

    integer mask;
    integer station;
    integer choice;
    integer mode;
    integer target;
    integer popped;
    integer pushed;
    reg [2:0] expected_reason;
    reg [15:0] previous_wait;
    reg [31:0] previous_tick;

    power_selector selector (
        .*,
        .maintenance(maintenance)
    );
    event_fifo #(.ADDRESS_BITS(1), .BODY_WIDTH(8)) journal (.*);

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (rst_n && event_valid && event_ready) begin
            if (event_body !== (popped * 19) % 256)
                $fatal(1, "FIFO order failed at %0d got %0d", popped, event_body);
            if (event_sequence !== popped[15:0])
                $fatal(1, "FIFO sequence failed at %0d", popped);
            if (popped != 0 && event_tick <= previous_tick)
                $fatal(1, "FIFO timestamp must precede subsequent events");
            previous_tick = event_tick;
            popped = popped + 1;
        end
        if (rst_n && record_valid && record_ready)
            pushed = pushed + 1;
    end

    task check;
        input integer condition;
        input [767:0] message;
        begin
            if (condition !== 1)
                $fatal(1, "%0s", message);
        end
    endtask

    task mark_grant;
        input [1:0] target_station;
        begin
            @(negedge clk);
            grant = 1;
            granted_station = target_station;
            @(negedge clk);
            grant = 0;
        end
    endtask

    task make_record;
        begin
            record_valid = 1;
            record_body = (pushed * 19) % 256;
            @(negedge clk);
        end
    endtask

    initial begin
        popped = 0;
        pushed = 0;
        previous_tick = 0;
        repeat (2) @(negedge clk);
        rst_n = 1;

        for (target = 0; target < 4; target = target + 1) begin
            mark_grant((target + 3) % 4);
            for (mask = 0; mask < 16; mask = mask + 1) begin
                pending = mask[3:0];
                #1;
                choice = -1;
                for (station = 0; station < 4; station = station + 1) begin
                    if (choice < 0 && pending[(target + station) % 4])
                        choice = (target + station) % 4;
                end
                check(eligible == pending, "normal load must pass fitting requests");
                check(candidate_valid == (choice >= 0), "candidate valid must match populated slots");
                if (choice >= 0)
                    check(candidate_station == choice, "relative round-robin order");
            end
        end

        pending = 4'b1111;
        priority_job = 4'b0100;
        ages = {8'd0, 8'd7, 8'd8, 8'd0};
        #1;
        check(candidate_station == 1, "age promotion wins over younger priority");
        expired = 4'b0010;
        #1;
        check(candidate_station == 2, "expired promoted job cannot pass");
        expired = 0;
        isolated = 4'b0010;
        cooling = 4'b0100;
        #1;
        check(candidate_station != 1 && candidate_station != 2, "no grant to isolated or cooling stations");
        isolated = 0;
        cooling = 0;

        for (mode = 0; mode < 4; mode = mode + 1) begin
            trunk_used = mode == 0 ? 70 : mode == 1 ? 71 : 65;
            west_used = mode == 2 ? 31 : 30;
            east_used = mode == 3 ? 31 : 20;
            #1;
            for (station = 0; station < 4; station = station + 1) begin
                if (mode == 1)
                    expected_reason = `WAIT_TRUNK;
                else if ((mode == 2 && station < 2) || (mode == 3 && station >= 2))
                    expected_reason = `WAIT_BRANCH;
                else
                    expected_reason = `WAIT_READY;
                check(waiting_reasons[station*3 +: 3] == expected_reason,
                      "reason must follow the correct branch and include equality");
            end
        end
        trunk_limit = 4095;
        trunk_used = 4091;
        #1;
        check(!candidate_valid, "guard-bit overflow must never create free capacity");
        $display("PASS selector 64 head/mask cases, promotion, branch equality and wide add");

        @(negedge clk);
        make_record;
        make_record;
        check(count == 2 && high_water == 2 && !record_ready, "closed receiver must fill ring");
        previous_wait = full_cycles;
        make_record;
        make_record;
        check(pushed == 2 && full_cycles == previous_wait + 2,
              "full cycles count stall and never accept phantom records");
        event_ready = 1;
        make_record;
        check(count == 2 && popped == 1 && pushed == 3, "full push/pop must reuse ring slot");
        for (target = 0; target < 24; target = target + 1) begin
            event_ready = target % 3 != 1;
            make_record;
            check(count <= 2 && next_sequence == pushed, "ring accounting under irregular pressure");
        end
        event_ready = 1;
        record_valid = 0;
        repeat (4) @(negedge clk);
        check(popped == pushed && !event_valid && count == 0, "ring must drain in order");
        check(event_body == 0 && event_sequence == 0, "invalid read must mask empty ring storage");
        rst_n = 0;
        repeat (2) @(negedge clk);
        check(next_sequence == 0 && full_cycles == 0 && high_water == 0, "reset ring metrics");
        $display("PASS audit ring pushed=%0d popped=%0d, full replacement and pointer wrap", pushed, popped);
        $finish;
    end
endmodule

