// The low-pass behind the Ensoniq DOC (rtl/iigs/sound.v): three one-pole sections (10 kHz, 30 kHz, 30 kHz at the DOC's 894,886 Hz slot rate), two
// channels, on ONE multiplier, unity gain. Stands in for MiSTer's sys/iir_filter.v (three taps, 13 DSPs) with the same ports as sound.v uses: `ce` comes
// twice per slot there; the first of the pair starts the six steps y += k * (x - y).
`timescale 1ns / 1ps
module gs_lpf (
    input  wire               clk, reset, ce,
    input  wire signed [15:0] input_l, input_r,
    output reg  signed [15:0] output_l, output_r
);
    localparam signed [17:0] K0 = 18'sd8897;                // (1 - exp(-2 pi 10000 / 894886)) * 2^17
    localparam signed [17:0] K1 = 18'sd24898;               // (1 - exp(-2 pi 30000 / 894886)) * 2^17
    reg signed [24:0] y [0:5];                               // {left, right} x 3 sections, 16.8 + a guard bit
    reg       ce_d = 1'b0;
    reg [2:0] n = 3'd0;
    reg signed [25:0] d = 26'sd0;
    reg signed [17:0] k = 18'sd0;
    wire signed [43:0] prod = d * k;
    wire signed [43:0] step = prod >>> 17;
    wire signed [24:0] x = (n == 3'd0) ? {input_l[15], input_l, 8'd0} : (n == 3'd3) ? {input_r[15], input_r, 8'd0} : y[n - 3'd1];
    integer i;
    initial begin output_l = 16'sd0; output_r = 16'sd0; for (i = 0; i < 6; i = i + 1) y[i] = 25'sd0; end
    reg [1:0] ph = 2'd0; reg run = 1'b0;
    always @(posedge clk) begin
        ce_d <= ce;
        if (reset) begin
            run <= 1'b0; ph <= 2'd0; n <= 3'd0; output_l <= 16'sd0; output_r <= 16'sd0;
            for (i = 0; i < 6; i = i + 1) y[i] <= 25'sd0;
        end else if (!run) begin
            if (ce && !ce_d) begin run <= 1'b1; ph <= 2'd0; n <= 3'd0; end
        end else begin
            // pipeline: d = x - y (ph 0), p = d * k (ph 1): 12 clocks for six steps, the next pair of ce comes 16 clocks later
            ph <= {1'b0, ~ph[0]};
            if (!ph[0]) begin
                d <= {x[24], x} - {y[n][24], y[n]};
                k <= (n == 3'd0 || n == 3'd3) ? K0 : K1;
            end else begin
                y[n] <= y[n] + step[24:0];
                if (n == 3'd5) begin run <= 1'b0; end
                n <= n + 3'd1;
            end
            if (n == 3'd5 && ph[0]) begin output_l <= y[2][23:8]; output_r <= y[5][23:8]; end
        end
    end
endmodule
