// Cache Core — wires arbiter, tag/data RAMs, pipeline register,
// comparator, and control into the inner box of L2_design.png
import l2_cache_pkg::*;

module cache_core (
    input  logic         clk,
    input  logic         rst_n,

    // CPU side
    input  cache_req_t   cpu_req,
    input  logic         cpu_req_valid,
    output logic         cpu_req_ready,
    output cpu_resp_t    cpu_resp,

    // MSHR replay (MSHR -> Arbiter, accepted unconditionally at highest priority)
    input  cache_req_t   mshr_replay_req,
    input  logic         mshr_replay_valid,

    // Cache -> MSHR (allocate on miss)
    output mshr_alloc_t  mshr_alloc,
    input  logic         mshr_ready,

    // Cache -> Write Buffer (dirty eviction)
    output wb_req_t      wb_req,
    input  logic         wb_ready,

    output logic         stall
);

    // S1 wires (post-arbiter, post add_split, tag-read)
    cache_req_t   win_req_s1;
    logic         win_valid_s1;
    logic         win_ready;
    addr_split_t  addr_s1;
    cache_meta_t  rd_tag_meta_w0, rd_tag_meta_w1, rd_tag_meta_w2, rd_tag_meta_w3;

    // S2 wires (registered through PR1)
    cache_req_t   win_req_s2;
    logic         win_valid_s2;
    addr_split_t  addr_s2;
    cache_meta_t  meta_s2_w0, meta_s2_w1, meta_s2_w2, meta_s2_w3;

    // S3 wires (registered through PR2)
    cache_req_t   win_req_s3;
    logic         win_valid_s3;
    addr_split_t  addr_s3;
    cache_meta_t  meta_s3_w0, meta_s3_w1, meta_s3_w2, meta_s3_w3;

    // S3 combinational (comparator output)
    logic         hit;
    logic [1:0]   hit_way;

    data_rd_t     data_ram_rd;
    data_wr_t     data_ram_wr;     // S3 — control's combinational write command
    data_wr_t     data_ram_wr_s4;  // S4 — registered through PR3 to Data_ram inst2
    cache_req_t   win_req_s4;
    logic         win_valid_s4;
    tag_wr_t      tag_wr;

    logic [1023:0] data_ram_rdata;

    logic          stall_int;
    assign stall      = stall_int;
    assign win_ready  = ~stall_int;

    // ----- S1: arbiter -----
    input_arbiter u_arbiter (
        .cpu_req        (cpu_req),
        .cpu_req_valid  (cpu_req_valid),
        .cpu_req_ready  (cpu_req_ready),
        .mshr_req       (mshr_replay_req),
        .mshr_req_valid (mshr_replay_valid),
        .mshr_req_ready (),              // always 1; MSHR no longer polls it
        .win_req        (win_req_s1),
        .win_valid      (win_valid_s1),
        .win_ready      (win_ready)
    );

    // ----- S1: address split -----
    add_split u_add_split (
        .req_in    (win_req_s1),
        .split_out (addr_s1)
    );

    // ----- S1: Tag RAM (combinational read; sync write driven by control in S3) -----
    tag_ram u_tag_ram (
        .clk        (clk),
        .rst_n      (rst_n),
        .rd_index   (addr_s1.index),
        .rd_meta_w0 (rd_tag_meta_w0),
        .rd_meta_w1 (rd_tag_meta_w1),
        .rd_meta_w2 (rd_tag_meta_w2),
        .rd_meta_w3 (rd_tag_meta_w3),
        .wr_en      (tag_wr.en),
        .wr_index   (tag_wr.index),
        .wr_way     (tag_wr.way),
        .wr_meta    (tag_wr.meta)
    );

    // ----- S1 -> S2 pipeline register -----
    pipeline_register1 u_pr1 (
        .clk               (clk),
        .rst_n             (rst_n),
        .win_req_s1        (win_req_s1),
        .win_valid_s1      (win_valid_s1),
        .addr_s1           (addr_s1),
        .rd_tag_meta_w0    (rd_tag_meta_w0),
        .rd_tag_meta_w1    (rd_tag_meta_w1),
        .rd_tag_meta_w2    (rd_tag_meta_w2),
        .rd_tag_meta_w3    (rd_tag_meta_w3),
        .win_req_s2        (win_req_s2),
        .win_valid_s2      (win_valid_s2),
        .addr_s2           (addr_s2),
        .rd_tag_meta_s2_w0 (meta_s2_w0),
        .rd_tag_meta_s2_w1 (meta_s2_w1),
        .rd_tag_meta_s2_w2 (meta_s2_w2),
        .rd_tag_meta_s2_w3 (meta_s2_w3)
    );

    // ----- S2 -> S3 pipeline register -----
    pipeline_register2 u_pr2 (
        .clk         (clk),
        .rst_n       (rst_n),
        .win_req_s2  (win_req_s2),
        .win_valid_s2(win_valid_s2),
        .addr_s2     (addr_s2),
        .meta_s2_w0  (meta_s2_w0),
        .meta_s2_w1  (meta_s2_w1),
        .meta_s2_w2  (meta_s2_w2),
        .meta_s2_w3  (meta_s2_w3),
        .win_req_s3  (win_req_s3),
        .win_valid_s3(win_valid_s3),
        .addr_s3     (addr_s3),
        .meta_s3_w0  (meta_s3_w0),
        .meta_s3_w1  (meta_s3_w1),
        .meta_s3_w2  (meta_s3_w2),
        .meta_s3_w3  (meta_s3_w3)
    );

    // ----- S3: comparator -----
    comparator u_comp (
        .req_tag (addr_s3),
        .meta_w0 (meta_s3_w0),
        .meta_w1 (meta_s3_w1),
        .meta_w2 (meta_s3_w2),
        .meta_w3 (meta_s3_w3),
        .hit     (hit),
        .hit_way (hit_way)
    );

    // ----- S3: control -----
    control u_ctrl (
        .clk              (clk),
        .rst_n            (rst_n),
        .winner_req_valid (win_valid_s3),
        .winner_req       (win_req_s3),
        .addr_split       (addr_s3),
        .hit              (hit),
        .hit_way          (hit_way),
        .meta_w0          (meta_s3_w0),
        .meta_w1          (meta_s3_w1),
        .meta_w2          (meta_s3_w2),
        .meta_w3          (meta_s3_w3),
        .mshr_ready       (mshr_ready),
        .wb_ready         (wb_ready),
        .data_ram_rdata   (data_ram_rdata),
        .data_ram_rd      (data_ram_rd),
        .data_ram_wr      (data_ram_wr),
        .tag_wr           (tag_wr),
        .mshr_alloc       (mshr_alloc),
        .wb_req           (wb_req),
        .cpu_resp         (cpu_resp),
        .stall            (stall_int)
    );

    // ----- S3 -> S4 pipeline register (PR3): data-write path -----
    pipeline_register3 u_pr3 (
        .clk          (clk),
        .rst_n        (rst_n),
        .data_wr_s3   (data_ram_wr),
        .win_req_s3   (win_req_s3),
        .win_valid_s3 (win_valid_s3),
        .data_wr_s4   (data_ram_wr_s4),
        .win_req_s4   (win_req_s4),
        .win_valid_s4 (win_valid_s4)
    );

    // ----- Data RAM (read in S3, write in S4 via PR3) -----
    data_ram u_data_ram (
        .clk      (clk),
        .rd_en    (data_ram_rd.en),
        .rd_index (data_ram_rd.index),
        .rd_way   (data_ram_rd.way),
        .rd_data  (data_ram_rdata),
        .wr_en    (data_ram_wr_s4.en),
        .wr_index (data_ram_wr_s4.index),
        .wr_way   (data_ram_wr_s4.way),
        .wr_data  (data_ram_wr_s4.data)
    );

endmodule
