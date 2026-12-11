
`include "hub_codes.vh"

module use_meter (
    input wire          clk,
    input wire          rst_n,
    input wire [3:0]    energized,
    input wire [3:0]    leased,
    input wire [3:0]    pending,
    input wire [11:0]   waiting_reasons,
    input wire [31:0]   station_cost,
    input wire [11:0]   trunk_used,
    input wire [11:0]   west_used,
    input wire [11:0]   east_used,
    input wire [11:0]   trunk_limit,
    input wire [11:0]   west_limit,
    input wire [11:0]   east_limit,
    input wire          granted,
    input wire          released,
    input wire          tripped,
    input wire [1:0]    event_station,

    input wire          poll_valid,
    output wire         poll_ready,
    input wire [2:0]    poll_page,
    input wire [1:0]    poll_station,
    output reg          report_valid,
    input wire          report_ready,
    output reg [2:0]    report_page,
    output reg [1:0]    report_station,
    output reg [31:0]   report_sample,
    output reg [111:0]  report_data
);
    reg [15:0] powered_ticks [0:3];
    reg [15:0] dark_reservation_ticks [0:3];
    reg [15:0] queue_ticks [0:3];
    reg [15:0] trunk_blocked_ticks [0:3];
    reg [15:0] branch_blocked_ticks [0:3];
    reg [15:0] interlock_ticks [0:3];
    reg [15:0] expired_wait_ticks [0:3];
    reg [15:0] eligible_wait_ticks [0:3];
    reg [15:0] starts [0:3];
    reg [15:0] releases [0:3];
    reg [15:0] shutdowns [0:3];
    reg [23:0] supplied_units [0:3];

    reg [15:0] current_wait_span [0:3];
    reg [15:0] longest_wait_span [0:3];
    reg [15:0] current_dark_span [0:3];
    reg [15:0] longest_dark_span [0:3];
    wire [15:0] next_wait_span [0:3];
    wire [15:0] next_dark_span [0:3];

    reg [11:0] peak_reserved [0:2];
    reg [23:0] reservation_units [0:2];
    reg [23:0] powered_units [0:2];
    reg [31:0] sample_count;
    reg [111:0] requested_data;

    wire [11:0] used [0:2];
    wire [11:0] supplied [0:2];
    wire [11:0] limit_for_region [0:2];
    wire [7:0] supplied_cost [0:3];
    integer station;
    integer region;
    genvar index;

    assign poll_ready = rst_n && (!report_valid || report_ready);
    assign used[0] = trunk_used;
    assign used[1] = west_used;
    assign used[2] = east_used;
    assign limit_for_region[0] = trunk_limit;
    assign limit_for_region[1] = west_limit;
    assign limit_for_region[2] = east_limit;
    assign supplied[0] = supplied[1] + supplied[2];
    assign supplied[1] = {4'd0, supplied_cost[0]} + {4'd0, supplied_cost[1]};
    assign supplied[2] = {4'd0, supplied_cost[2]} + {4'd0, supplied_cost[3]};

    generate
        for (index = 0; index < 4; index = index + 1) begin : power_samples
            assign next_wait_span[index] = pending[index] ?
                                           bump(current_wait_span[index]) : 16'd0;
            assign next_dark_span[index] = leased[index] && !energized[index] ?
                                           bump(current_dark_span[index]) : 16'd0;
            assign supplied_cost[index] = energized[index] ? station_cost[index*8 +: 8] : 8'd0;
        end
    endgenerate

    function [15:0] bump;
        input [15:0] previous;
        begin
            bump = previous == 16'hffff ? previous : previous + 1'b1;
        end
    endfunction

    function [23:0] add_units;
        input [23:0] previous;
        input [11:0] delta;
        reg [24:0] total;
        begin
            total = {1'b0, previous} + {13'd0, delta};
            add_units = total[24] ? 24'hffffff : total[23:0];
        end
    endfunction

    function [111:0] region_report;
        input [11:0] limit;
        input [11:0] peak;
        input [11:0] current;
        input [11:0] feed;
        input [23:0] reserved_accumulator;
        input [23:0] supplied_accumulator;
        reg [11:0] margin;
        begin
            margin = current < limit ? limit - current : 12'd0;
            region_report = 112'd0;
            region_report[11:0] = peak;
            region_report[23:12] = current;
            region_report[35:24] = feed;
            region_report[59:36] = reserved_accumulator;
            region_report[83:60] = supplied_accumulator;
            region_report[95:84] = limit;
            region_report[107:96] = margin;
            region_report[108] = &reserved_accumulator;
            region_report[109] = &supplied_accumulator;
        end
    endfunction

    always @* begin
        requested_data = 112'd0;
        case (poll_page)
            3'd0: begin
                requested_data[15:0] = powered_ticks[poll_station];
                requested_data[31:16] = dark_reservation_ticks[poll_station];
                requested_data[55:32] = supplied_units[poll_station];
                requested_data[71:56] = starts[poll_station];
                requested_data[87:72] = releases[poll_station];
                requested_data[103:88] = shutdowns[poll_station];
            end
            3'd1: begin
                requested_data[15:0] = queue_ticks[poll_station];
                requested_data[31:16] = trunk_blocked_ticks[poll_station];
                requested_data[47:32] = branch_blocked_ticks[poll_station];
                requested_data[63:48] = interlock_ticks[poll_station];
                requested_data[79:64] = expired_wait_ticks[poll_station];
                requested_data[95:80] = eligible_wait_ticks[poll_station];
            end
            3'd2: begin
                requested_data = region_report(limit_for_region[0], peak_reserved[0], used[0], supplied[0],
                                               reservation_units[0], powered_units[0]);
            end
            3'd3: begin
                if (poll_station[1])
                    requested_data = region_report(limit_for_region[2], peak_reserved[2], used[2], supplied[2],
                                                   reservation_units[2], powered_units[2]);
                else
                    requested_data = region_report(limit_for_region[1], peak_reserved[1], used[1], supplied[1],
                                                   reservation_units[1], powered_units[1]);
            end
            3'd4: begin
                requested_data[15:0] = current_wait_span[poll_station];
                requested_data[31:16] = longest_wait_span[poll_station];
                requested_data[47:32] = current_dark_span[poll_station];
                requested_data[63:48] = longest_dark_span[poll_station];
                requested_data[71:64] = supplied_cost[poll_station];
                requested_data[79:72] = station_cost[poll_station*8 +: 8];
                requested_data[82:80] = waiting_reasons[poll_station*3 +: 3];
                requested_data[83] = energized[poll_station];
                requested_data[84] = leased[poll_station];
                requested_data[85] = pending[poll_station];
            end
            default: requested_data = 112'd0;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            sample_count <= 32'd0;
            for (station = 0; station < 4; station = station + 1) begin
                powered_ticks[station] <= 16'd0;
                dark_reservation_ticks[station] <= 16'd0;
                queue_ticks[station] <= 16'd0;
                trunk_blocked_ticks[station] <= 16'd0;
                branch_blocked_ticks[station] <= 16'd0;
                interlock_ticks[station] <= 16'd0;
                expired_wait_ticks[station] <= 16'd0;
                eligible_wait_ticks[station] <= 16'd0;
                starts[station] <= 16'd0;
                releases[station] <= 16'd0;
                shutdowns[station] <= 16'd0;
                supplied_units[station] <= 24'd0;
                current_wait_span[station] <= 16'd0;
                longest_wait_span[station] <= 16'd0;
                current_dark_span[station] <= 16'd0;
                longest_dark_span[station] <= 16'd0;
            end
            for (region = 0; region < 3; region = region + 1) begin
                peak_reserved[region] <= 12'd0;
                reservation_units[region] <= 24'd0;
                powered_units[region] <= 24'd0;
            end
        end else begin
            sample_count <= sample_count + 1'b1;
            for (station = 0; station < 4; station = station + 1) begin
                // Span maxima distinguish a single prolonged hold from scattered blocked clocks.
                current_wait_span[station] <= next_wait_span[station];
                current_dark_span[station] <= next_dark_span[station];

                if (next_wait_span[station] > longest_wait_span[station])
                    longest_wait_span[station] <= next_wait_span[station];

                if (next_dark_span[station] > longest_dark_span[station])
                    longest_dark_span[station] <= next_dark_span[station];

                if (energized[station]) begin
                    powered_ticks[station] <= bump(powered_ticks[station]);
                    supplied_units[station] <= add_units(supplied_units[station],
                                                         {4'd0, supplied_cost[station]});
                end
                if (leased[station] && !energized[station])
                    dark_reservation_ticks[station] <= bump(dark_reservation_ticks[station]);
                if (pending[station]) begin
                    queue_ticks[station] <= bump(queue_ticks[station]);
                    case (waiting_reasons[station*3 +: 3])
                        `WAIT_TRUNK:
                            trunk_blocked_ticks[station] <= bump(trunk_blocked_ticks[station]);
                        `WAIT_BRANCH:
                            branch_blocked_ticks[station] <= bump(branch_blocked_ticks[station]);
                        `WAIT_HOLD:
                            interlock_ticks[station] <= bump(interlock_ticks[station]);
                        `WAIT_EXPIRED:
                            expired_wait_ticks[station] <= bump(expired_wait_ticks[station]);
                        `WAIT_READY:
                            eligible_wait_ticks[station] <= bump(eligible_wait_ticks[station]);
                        default: begin end
                    endcase
                end
            end
            if (granted)
                starts[event_station] <= bump(starts[event_station]);
            if (released)
                releases[event_station] <= bump(releases[event_station]);
            if (released && tripped)
                shutdowns[event_station] <= bump(shutdowns[event_station]);

            for (region = 0; region < 3; region = region + 1) begin
                if (used[region] > peak_reserved[region])
                    peak_reserved[region] <= used[region];
                reservation_units[region] <= add_units(reservation_units[region], used[region]);
                powered_units[region] <= add_units(powered_units[region], supplied[region]);
            end
        end
    end

    // A response captures the pre-edge counters and instantaneous load together.
    always @(posedge clk) begin
        if (!rst_n) begin
            report_valid <= 1'b0;
            report_page <= 3'd0;
            report_station <= 2'd0;
            report_sample <= 32'd0;
            report_data <= 112'd0;
        end else if (poll_valid && poll_ready) begin
            report_valid <= 1'b1;
            report_page <= poll_page;
            report_station <= poll_station;
            report_sample <= sample_count;
            report_data <= requested_data;
        end else if (report_ready) begin
            report_valid <= 1'b0;
        end
    end
endmodule




