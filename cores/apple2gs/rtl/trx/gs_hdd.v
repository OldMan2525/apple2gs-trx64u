// The slot 7 hard disk's sectors (clk = 14.318 MHz): between upstream's hdd.v (sd_rd / sd_wr / sd_ack and its 512 byte buffer, MiSTer's block interface) and the
// application's sector engine: a mailbox (gs_regs.v 1A0-1A8) and a staging sector in the DDR2 (STAGE_LINE), moved in 32 lines through gs_aux.v.
//   read:   request in the mailbox -> the application fills the staging sector and answers -> ack up, 512 bytes into hdd.v's buffer, ack down
//   write:  ack up, hdd.v's buffer into the staging sector -> request in the mailbox -> the application answers -> ack down
// The answer carries the request's tag; one that belongs to an earlier request (the machine was reset meanwhile) is dropped.
// Mounting: the application announces a unit (gs_regs.v): one clock of img_mounted[u] with the size (0 = gone), one unit at a time.
`timescale 1ns / 1ps
module gs_hdd #(
    parameter [21:0] STAGE_LINE = 22'h088000
) (
    input  wire         clk, rst,
    input  wire [2:0]   present, ro, ev,                    // ev: one clock, the unit was announced; the others stand still then
    input  wire [71:0]  sectors,
    // hdd.v
    output reg  [3:0]   img_mounted = 4'd0,
    output reg          img_readonly = 1'b0,
    output reg  [63:0]  img_size = 64'd0,
    input  wire [31:0]  sector,
    input  wire [3:0]   sd_rd, sd_wr,
    output reg  [3:0]   sd_ack = 4'd0,
    output wire [8:0]   ram_addr,
    output wire [7:0]   ram_di,
    output wire         ram_we,
    input  wire [7:0]   ram_do,
    // mailbox
    output reg          mb_pend = 1'b0, mb_wr = 1'b0,
    output reg  [1:0]   mb_unit = 2'd0,
    output reg  [3:0]   mb_tag = 4'd0,
    output reg  [31:0]  mb_lba = 32'd0,
    input  wire         mb_ack,                             // one clock; the tag was compared
    output wire         active,
    // auxiliary DDR2 port
    output reg          x_req = 1'b0, x_we = 1'b0,
    output wire [21:0]  x_line,
    input  wire         x_done,
    input  wire         b_v,                                // the line's bytes (gs_aux.v)
    input  wire [3:0]   b_ix,
    input  wire [7:0]   b
);
    // ------------------------------------------------------------------ mount changes
    reg [2:0]  pend = 3'd0;
    reg [1:0]  mu = 2'd0;
    reg [2:0]  mw = 3'd0;
    always @(posedge clk) begin
        img_mounted <= 4'd0;
        mw <= mw + 3'd1;
        pend <= pend | ev;
        if (mw == 3'd7) begin
            if (pend[mu]) begin
                pend[mu] <= ev[mu];
                img_readonly <= ro[mu]; img_size <= present[mu] ? {31'd0, sectors[24 * mu +: 24], 9'd0} : 64'd0;
                img_mounted[mu] <= 1'b1;
            end
            mu <= (mu == 2'd2) ? 2'd0 : mu + 2'd1;
        end
    end
    // ------------------------------------------------------------------ the transfer
    localparam IDLE = 2'd0, MBOX = 2'd1, LINES = 2'd2, FIN = 2'd3;
    reg [1:0]   st = IDLE;
    reg         wr = 1'b0;
    reg [1:0]   u = 2'd0;
    reg [4:0]   ln = 5'd0;
    wire [1:0]  ur = (sd_rd[0] | sd_wr[0]) ? 2'd0 : (sd_rd[1] | sd_wr[1]) ? 2'd1 : (sd_rd[2] | sd_wr[2]) ? 2'd2 : 2'd3;
    assign x_line = STAGE_LINE | {17'd0, ln};               // the staging sector lies on a 512 byte boundary
    assign ram_addr = {ln, b_ix};
    assign ram_we = b_v;
    assign ram_di = b;
    assign active = st != IDLE;
    always @(posedge clk) begin
        if (rst) begin st <= IDLE; sd_ack <= 4'd0; x_req <= 1'b0; mb_pend <= 1'b0; end
        else case (st)
        IDLE: begin
            sd_ack <= 4'd0; ln <= 5'd0;
            if (sd_ack == 4'd0 && (|sd_rd || |sd_wr)) begin
                u <= ur; wr <= |sd_wr; mb_unit <= ur; mb_wr <= |sd_wr; mb_lba <= sector;
                if (|sd_wr) begin sd_ack <= 4'd1 << ur; x_req <= 1'b1; x_we <= 1'b1; st <= LINES; end
                else begin mb_tag <= mb_tag + 4'd1; mb_pend <= 1'b1; st <= MBOX; end
            end
        end
        MBOX: if (mb_ack) begin
            mb_pend <= 1'b0;
            if (wr) st <= FIN;
            else begin sd_ack <= 4'd1 << u; x_req <= 1'b1; x_we <= 1'b0; st <= LINES; end
        end
        LINES: if (x_done) begin
            ln <= ln + 5'd1;
            if (ln == 5'd31) begin
                x_req <= 1'b0;
                if (wr) begin mb_tag <= mb_tag + 4'd1; mb_pend <= 1'b1; st <= MBOX; end else st <= FIN;
            end
        end
        default: begin sd_ack <= 4'd0; st <= IDLE; end      // FIN
        endcase
    end
endmodule
