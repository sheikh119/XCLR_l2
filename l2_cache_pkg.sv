package l2_cache_pkg;

    // Request packet from Arbiter/CPU/MSHR
    typedef struct packed {
        logic [31:0]    addr;
        logic [1023:0]  data;
        logic [127:0]   strobe;
        logic           write;
        logic           refill;   // 1 = MSHR replay (install line, no further miss handling)
    } cache_req_t;

    // Metadata packet for Tag RAM storage
    typedef struct packed {
        logic [17:0] tag;
        logic        valid;
        logic        dirty;
    } cache_meta_t;

    // Split address fields
    // tag    : addr[31:14] (18 bits)
    // index  : addr[13:7]  (7 bits  -> 128 sets)
    // offset : addr[6:0]   (7 bits  -> 128B line)
    typedef struct packed {
        logic [17:0] tag;
        logic [6:0]  index;
        logic [6:0]  offset;
    } addr_split_t;

    // Tag RAM write port command
    typedef struct packed {
        logic        en;
        logic [6:0]  index;
        logic [1:0]  way;
        cache_meta_t meta;
    } tag_wr_t;

    // Data RAM read port command
    typedef struct packed {
        logic       en;
        logic [6:0] index;
        logic [1:0] way;
    } data_rd_t;

    // Data RAM write port command
    typedef struct packed {
        logic          en;
        logic [6:0]    index;
        logic [1:0]    way;
        logic [1023:0] data;
    } data_wr_t;

    // MSHR allocation command
    typedef struct packed {
        logic       en;
        cache_req_t req;
    } mshr_alloc_t;

    // Write buffer eviction command
    typedef struct packed {
        logic          en;
        logic [31:0]   addr;
        logic [1023:0] data;
    } wb_req_t;

    // CPU response
    typedef struct packed {
        logic          valid;
        logic [1023:0] data;
    } cpu_resp_t;

endpackage
