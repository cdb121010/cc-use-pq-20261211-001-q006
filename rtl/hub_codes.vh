
`ifndef HUB_CODES_VH
`define HUB_CODES_VH

// Commands from the operator panel.
`define CMD_SUBMIT    3'd0
`define CMD_CANCEL    3'd1
`define CMD_FINISH    3'd2
`define CMD_REARM     3'd3
`define CMD_MAINTAIN  3'd4
`define CMD_RECOVER   3'd5
`define CMD_TRIAL     3'd6

// Changes to the site operating contract.
`define CFG_LIMITS  3'd0
`define CFG_PROFILE 3'd1
`define CFG_COMMIT  3'd2
`define CFG_ABORT   3'd3
`define CFG_TRIAL   3'd4

// Ordered activity records.
`define EV_SUBMIT     5'd0
`define EV_CANCEL     5'd1
`define EV_FINISH     5'd2
`define EV_REARM      5'd3
`define EV_GRANT      5'd4
`define EV_STEADY     5'd5
`define EV_WAIT_END   5'd6
`define EV_RUN_END    5'd7
`define EV_TRIP       5'd8
`define EV_CFG_LIMIT  5'd9
`define EV_CFG_LOAD   5'd10
`define EV_CFG_PUB    5'd11
`define EV_CFG_DROP   5'd12
`define EV_MAINTAIN   5'd13
`define EV_RECOVER    5'd14
`define EV_TRIAL      5'd15
`define EV_TRIAL_END  5'd16
`define EV_CFG_TRIAL  5'd17

`define RESULT_OK          4'd0
`define RESULT_BUSY        4'd1
`define RESULT_OFFLINE     4'd2
`define RESULT_INVALID     4'd3
`define RESULT_MISSING     4'd4
`define RESULT_TICKET      4'd5
`define RESULT_EARLY       4'd6
`define RESULT_CAPACITY    4'd7
`define RESULT_CLEAN       4'd8
`define RESULT_UNSAFE      4'd9
`define RESULT_DRAIN       4'd10
`define RESULT_SPENT       4'd11

`define WAIT_EMPTY     3'd0
`define WAIT_HOLD      3'd1
`define WAIT_TRUNK     3'd2
`define WAIT_BRANCH    3'd3
`define WAIT_EXPIRED   3'd4
`define WAIT_READY     3'd5
`define WAIT_MAINT     3'd6

`define RUN_IDLE     2'd0
`define RUN_STARTING 2'd1
`define RUN_STEADY   2'd2

`endif
