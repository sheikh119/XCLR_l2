// Pipeline Register 3 (S3 -> S4)
// Sits between CONTRL and Data_ram inst2 — registers the data-write
// command path ("sequential eviction" stage in the design diagram).
// Also carries the request packet so downstream observers can see win_req_s4.
import l2_cache_pkg::*;

module pipeline_register3 (
    input  logic       clk,
    input  logic       rst_n,

    // From CONTRL (S3)
    input  data_wr_t   data_wr_s3,
    input  cache_req_t win_req_s3,
    input  logic       win_valid_s3,

    // To Data_ram inst2 (S4)
    output data_wr_t   data_wr_s4,
    output cache_req_t win_req_s4,
    output logic       win_valid_s4
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_wr_s4   <= '0;
            win_req_s4   <= '0;
            win_valid_s4 <= 1'b0;
        end else begin
            data_wr_s4   <= data_wr_s3;
            win_req_s4   <= win_req_s3;
            win_valid_s4 <= win_valid_s3;
        end
    end

endmodule
