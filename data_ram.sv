import l2_cache_pkg::*;

module data_ram (
    input  logic clk,

    // Read port (combinational, mirrors Tag RAM read style)
    input  logic          rd_en,
    input  logic [6:0]    rd_index,
    input  logic [1:0]    rd_way,
    output logic [1023:0] rd_data,

    // Write port (synchronous)
    input  logic          wr_en,
    input  logic [6:0]    wr_index,
    input  logic [1:0]    wr_way,
    input  logic [1023:0] wr_data
);

    localparam SETS = 128;
    localparam WAYS = 4;

    logic [1023:0] mem [SETS][WAYS];

    // Combinational read — output zero when not enabled to avoid latch inference
    always_comb begin
        if (rd_en)
            rd_data = mem[rd_index][rd_way];
        else
            rd_data = '0;
    end

    // Synchronous write
    always_ff @(posedge clk) begin
        if (wr_en)
            mem[wr_index][wr_way] <= wr_data;
    end

endmodule
