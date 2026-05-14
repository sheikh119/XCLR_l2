// Pipeline Register 2 (S2 -> S3)
// Registers PR1 outputs (win_req, addr, tag metadata) to feed
// Comparator and Control one cycle later.
import l2_cache_pkg::*;

module pipeline_register2 (
    input  logic        clk,
    input  logic        rst_n,

    // S2 inputs (from PR1)
    input  cache_req_t  win_req_s2,
    input  logic        win_valid_s2,
    input  addr_split_t addr_s2,
    input  cache_meta_t meta_s2_w0,
    input  cache_meta_t meta_s2_w1,
    input  cache_meta_t meta_s2_w2,
    input  cache_meta_t meta_s2_w3,

    // S3 outputs (to Comparator and Control)
    output cache_req_t  win_req_s3,
    output logic        win_valid_s3,
    output addr_split_t addr_s3,
    output cache_meta_t meta_s3_w0,
    output cache_meta_t meta_s3_w1,
    output cache_meta_t meta_s3_w2,
    output cache_meta_t meta_s3_w3
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            win_req_s3   <= '0;
            win_valid_s3 <= 1'b0;
            addr_s3      <= '0;
            meta_s3_w0   <= '0;
            meta_s3_w1   <= '0;
            meta_s3_w2   <= '0;
            meta_s3_w3   <= '0;
        end else begin
            win_req_s3   <= win_req_s2;
            win_valid_s3 <= win_valid_s2;
            addr_s3      <= addr_s2;
            meta_s3_w0   <= meta_s2_w0;
            meta_s3_w1   <= meta_s2_w1;
            meta_s3_w2   <= meta_s2_w2;
            meta_s3_w3   <= meta_s2_w3;
        end
    end

endmodule
