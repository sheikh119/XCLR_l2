// L2 Cache Top — full system: cache_core + MSHR + write_buffer + main_memory
import l2_cache_pkg::*;

module l2_cache_top (
    input  logic        clk,
    input  logic        rst_n,

    // CPU interface
    input  cache_req_t  cpu_req,
    input  logic        cpu_req_valid,
    output logic        cpu_req_ready,
    output cpu_resp_t   cpu_resp,

    output logic        stall
);

    // -------- cache_core <-> MSHR --------
    mshr_alloc_t  mshr_alloc;
    logic         mshr_ready;
    cache_req_t   mshr_replay_req;
    logic         mshr_replay_valid;

    // -------- cache_core <-> Write Buffer --------
    wb_req_t      wb_req;
    logic         wb_ready;

    // -------- MSHR <-> Main Memory (AXI Read) --------
    logic [31:0]    r_axi_araddr;
    logic           r_axi_arvalid;
    logic           r_axi_arready;
    logic [1023:0]  r_axi_rdata;
    logic           r_axi_rvalid;
    logic           r_axi_rready;

    // -------- Write Buffer <-> Main Memory (AXI Write) --------
    logic [31:0]    w_axi_awaddr;
    logic           w_axi_awvalid;
    logic           w_axi_awready;
    logic [1023:0]  w_axi_wdata;
    logic [127:0]   w_axi_wstrb;
    logic           w_axi_wlast;
    logic           w_axi_wvalid;
    logic           w_axi_wready;
    logic           w_axi_bvalid;
    logic           w_axi_bready;

    cache_core u_core (
        .clk               (clk),
        .rst_n             (rst_n),
        .cpu_req           (cpu_req),
        .cpu_req_valid     (cpu_req_valid),
        .cpu_req_ready     (cpu_req_ready),
        .cpu_resp          (cpu_resp),
        .mshr_replay_req   (mshr_replay_req),
        .mshr_replay_valid (mshr_replay_valid),
        .mshr_alloc        (mshr_alloc),
        .mshr_ready        (mshr_ready),
        .wb_req            (wb_req),
        .wb_ready          (wb_ready),
        .stall             (stall)
    );

    mshr u_mshr (
        .clk               (clk),
        .rst_n             (rst_n),
        .mshr_alloc_en     (mshr_alloc.en),
        .mshr_alloc_req    (mshr_alloc),
        .mshr_ready        (mshr_ready),
        .m_axi_araddr      (r_axi_araddr),
        .m_axi_arvalid     (r_axi_arvalid),
        .m_axi_arready     (r_axi_arready),
        .m_axi_rdata       (r_axi_rdata),
        .m_axi_rvalid      (r_axi_rvalid),
        .m_axi_rready      (r_axi_rready),
        .mshr_replay_req   (mshr_replay_req),
        .mshr_replay_valid (mshr_replay_valid)
    );

    write_buffer u_wb (
        .clk            (clk),
        .rst_n          (rst_n),
        .wb_en          (wb_req.en),
        .wb_req         (wb_req),
        .wb_ready       (wb_ready),
        .m_axi_awaddr   (w_axi_awaddr),
        .m_axi_awvalid  (w_axi_awvalid),
        .m_axi_awready  (w_axi_awready),
        .m_axi_wdata    (w_axi_wdata),
        .m_axi_wstrb    (w_axi_wstrb),
        .m_axi_wlast    (w_axi_wlast),
        .m_axi_wvalid   (w_axi_wvalid),
        .m_axi_wready   (w_axi_wready),
        .m_axi_bvalid   (w_axi_bvalid),
        .m_axi_bready   (w_axi_bready)
    );

    main_memory u_mem (
        .clk            (clk),
        .rst_n          (rst_n),
        // Write side
        .w_axi_awaddr   (w_axi_awaddr),
        .w_axi_awvalid  (w_axi_awvalid),
        .w_axi_awready  (w_axi_awready),
        .w_axi_wdata    (w_axi_wdata),
        .w_axi_wstrb    (w_axi_wstrb),
        .w_axi_wlast    (w_axi_wlast),
        .w_axi_wvalid   (w_axi_wvalid),
        .w_axi_wready   (w_axi_wready),
        .w_axi_bvalid   (w_axi_bvalid),
        .w_axi_bready   (w_axi_bready),
        // Read side
        .r_axi_araddr   (r_axi_araddr),
        .r_axi_arvalid  (r_axi_arvalid),
        .r_axi_arready  (r_axi_arready),
        .r_axi_rdata    (r_axi_rdata),
        .r_axi_rvalid   (r_axi_rvalid),
        .r_axi_rready   (r_axi_rready)
    );

endmodule
