
`include "hub_codes.vh"

module site_policy (
    input wire         clk,
    input wire         rst_n,
    input wire         apply,
    input wire [1:0]   opcode,
    input wire [1:0]   target,
    input wire [47:0]  value,
    input wire [11:0]  trunk_used,
    input wire [11:0]  west_used,
    input wire [11:0]  east_used,

    input wire [1:0]   request_station,
    input wire [1:0]   inspect_station,
    output wire [40:0] request_profile,
    output wire [40:0] inspect_profile,
    output wire [40:0] inspect_draft_profile,
    output reg [3:0]   result,
    output reg [7:0]   epoch,

    output wire [11:0] trunk_limit,
    output wire [11:0] west_limit,
    output wire [11:0] east_limit,
    output wire [35:0] draft_limits,
    output wire [4:0]  dirty
);
    localparam [11:0] DEFAULT_TRUNK = 12'd90;
    localparam [11:0] DEFAULT_WEST = 12'd58;
    localparam [11:0] DEFAULT_EAST = 12'd62;
    localparam [40:0] WEST_PROFILE = {1'b0, 8'd2, 8'd46, 8'd3, 8'd18, 8'd32};
    localparam [40:0] EAST_PROFILE = {1'b1, 8'd3, 8'd46, 8'd4, 8'd20, 8'd36};

    reg [35:0] limits_live;
    reg [35:0] limits_staged;
    reg [40:0] profile_live [0:3];
    reg [40:0] profile_staged [0:3];
    reg limits_dirty;
    reg [3:0] profile_dirty;
    integer station;

    wire [7:0] surge = value[7:0];
    wire [7:0] steady = value[15:8];
    wire [7:0] surge_ticks = value[23:16];
    wire [7:0] steady_ticks = value[31:24];
    wire [11:0] proposed_trunk = limits_staged[11:0];
    wire [11:0] proposed_west = limits_staged[23:12];
    wire [11:0] proposed_east = limits_staged[35:24];
    wire covers_active = proposed_trunk >= trunk_used &&
                         proposed_west >= west_used &&
                         proposed_east >= east_used;
    wire branches_fit_contract = proposed_trunk >= proposed_west &&
                                 proposed_trunk >= proposed_east;
    wire valid_profile = value[47:41] == 0 &&
                         surge != 0 &&
                         steady != 0 &&
                         steady <= surge &&
                         surge_ticks != 0 &&
                         steady_ticks != 0;

    assign {east_limit, west_limit, trunk_limit} = limits_live;
    assign dirty = {limits_dirty, profile_dirty};
    assign request_profile = profile_live[request_station];
    assign inspect_profile = profile_live[inspect_station];
    assign inspect_draft_profile = profile_staged[inspect_station];
    assign draft_limits = limits_staged;

    always @* begin
        result = `RESULT_OK;
        case (opcode)
            `CFG_LIMITS: begin
                if (value[47:36] != 0 || target != 0)
                    result = `RESULT_INVALID;
            end
            `CFG_PROFILE: begin
                if (!valid_profile)
                    result = `RESULT_INVALID;
            end
            `CFG_COMMIT: begin
                if (value != 0 || target != 0)
                    result = `RESULT_INVALID;
                else if (dirty == 0)
                    result = `RESULT_CLEAN;
                else if (!branches_fit_contract)
                    result = `RESULT_INVALID;
                else if (!covers_active)
                    result = `RESULT_CAPACITY;
            end
            `CFG_ABORT: begin
                if (value != 0 || target != 0)
                    result = `RESULT_INVALID;
                else if (dirty == 0)
                    result = `RESULT_CLEAN;
            end
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            epoch <= 8'd0;
            limits_live <= {DEFAULT_EAST, DEFAULT_WEST, DEFAULT_TRUNK};
            limits_staged <= {DEFAULT_EAST, DEFAULT_WEST, DEFAULT_TRUNK};
            limits_dirty <= 1'b0;
            profile_dirty <= 4'b0000;
            for (station = 0; station < 4; station = station + 1) begin
                profile_live[station] <= station < 2 ? WEST_PROFILE : EAST_PROFILE;
                profile_staged[station] <= station < 2 ? WEST_PROFILE : EAST_PROFILE;
            end
        end else if (apply && result == `RESULT_OK) begin
            case (opcode)
                `CFG_LIMITS: begin
                    limits_staged <= value[35:0];
                    limits_dirty <= 1'b1;
                end
                `CFG_PROFILE: begin
                    profile_staged[target] <= value[40:0];
                    profile_dirty[target] <= 1'b1;
                end
                `CFG_COMMIT: begin
                    limits_live <= limits_staged;
                    for (station = 0; station < 4; station = station + 1)
                        profile_live[station] <= profile_staged[station];
                    epoch <= epoch + 1'b1;
                    limits_dirty <= 1'b0;
                    profile_dirty <= 4'b0000;
                end
                `CFG_ABORT: begin
                    limits_staged <= limits_live;
                    for (station = 0; station < 4; station = station + 1)
                        profile_staged[station] <= profile_live[station];
                    limits_dirty <= 1'b0;
                    profile_dirty <= 4'b0000;
                end
            endcase
        end
    end
endmodule

