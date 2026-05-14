import l2_cache_pkg::*;

module mshr (
    input  logic           clk,
    input  logic           rst_n,

    input  logic           mshr_alloc_en,
    input  mshr_alloc_t    mshr_alloc_req,   
    output logic           mshr_ready,

    output logic [31:0]    m_axi_araddr,
    output logic           m_axi_arvalid,
    input  logic           m_axi_arready,

    input  logic [1023:0]  m_axi_rdata,
    input  logic           m_axi_rvalid,
    output logic           m_axi_rready,

    output cache_req_t     mshr_replay_req,
    output logic           mshr_replay_valid
    // No mshr_replay_ready: arbiter always accepts at highest priority
);

    typedef enum logic [1:0] {
        IDLE,          
        WAIT_MEM_BUS,  
        WAIT_MEM_DATA,  
        WAIT_REPLAY     
    } mshr_state_t;

    mshr_state_t   state [4];
    cache_req_t    entry_req [4];
    logic [1023:0] fetched_data [4];


    logic [1:0] alloc_idx;
    logic       alloc_rdy;
    always_comb begin
        alloc_idx = 2'b00;
        alloc_rdy = 1'b0;
        if      (state[0] == IDLE) begin alloc_idx = 2'd0; alloc_rdy = 1'b1; end
        else if (state[1] == IDLE) begin alloc_idx = 2'd1; alloc_rdy = 1'b1; end
        else if (state[2] == IDLE) begin alloc_idx = 2'd2; alloc_rdy = 1'b1; end
        else if (state[3] == IDLE) begin alloc_idx = 2'd3; alloc_rdy = 1'b1; end
    end
    assign mshr_ready = alloc_rdy;

    logic [1:0] ar_idx;
    logic       ar_req;
    always_comb begin
        ar_idx = 2'b00;
        ar_req = 1'b0;
        if      (state[0] == WAIT_MEM_BUS) begin ar_idx = 2'd0; ar_req = 1'b1; end
        else if (state[1] == WAIT_MEM_BUS) begin ar_idx = 2'd1; ar_req = 1'b1; end
        else if (state[2] == WAIT_MEM_BUS) begin ar_idx = 2'd2; ar_req = 1'b1; end
        else if (state[3] == WAIT_MEM_BUS) begin ar_idx = 2'd3; ar_req = 1'b1; end
    end

    logic [1:0] rep_idx;
    logic       rep_req;
    always_comb begin
        rep_idx = 2'b00;
        rep_req = 1'b0;
        if      (state[0] == WAIT_REPLAY) begin rep_idx = 2'd0; rep_req = 1'b1; end
        else if (state[1] == WAIT_REPLAY) begin rep_idx = 2'd1; rep_req = 1'b1; end
        else if (state[2] == WAIT_REPLAY) begin rep_idx = 2'd2; rep_req = 1'b1; end
        else if (state[3] == WAIT_REPLAY) begin rep_idx = 2'd3; rep_req = 1'b1; end
    end

    function logic [1023:0] merge_data(input cache_req_t req, input logic [1023:0] mem_data);
        logic [1023:0] result;
        logic [127:0]  s;
        logic [1023:0] d;
        s = req.strobe;
        d = req.data;
        result = mem_data;
        for (int i = 0; i < 128; i++) begin
            if (s[i]) result[i*8 +: 8] = d[i*8 +: 8];
        end
        return result;
    endfunction


    logic       outstanding_read;
    logic [1:0] read_idx;

    cache_req_t c_ar_entry;    // entry_req[ar_idx]
    cache_req_t c_read_entry;  // entry_req[read_idx]
    cache_req_t c_rep_entry;   // entry_req[rep_idx]
    always_comb begin
        c_ar_entry   = entry_req[ar_idx];
        c_read_entry = entry_req[read_idx];
        c_rep_entry  = entry_req[rep_idx];
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 4; i++) begin
                state[i]        <= IDLE;
                entry_req[i]    <= '0;
                fetched_data[i] <= '0;
            end
            m_axi_arvalid     <= 1'b0;
            m_axi_rready      <= 1'b0;
            m_axi_araddr      <= '0;
            mshr_replay_valid <= 1'b0;
            mshr_replay_req   <= '0;
            outstanding_read  <= 1'b0;
            read_idx          <= '0;
        end else begin

            if (mshr_alloc_en && alloc_rdy) begin
                state[alloc_idx]     <= WAIT_MEM_BUS;
                entry_req[alloc_idx] <= mshr_alloc_req.req;
            end

            if (!outstanding_read) begin
                if (ar_req) begin
                    outstanding_read <= 1'b1;
                    read_idx         <= ar_idx;
                    m_axi_arvalid    <= 1'b1;
                    m_axi_araddr     <= {c_ar_entry.addr[31:7], 7'b0};
                end
            end else begin
                if (m_axi_arvalid && m_axi_arready) begin
                    m_axi_arvalid   <= 1'b0;
                    m_axi_rready    <= 1'b1;
                    state[read_idx] <= WAIT_MEM_DATA;
                end
                
                if (m_axi_rready && m_axi_rvalid) begin
                    m_axi_rready     <= 1'b0;
                    outstanding_read <= 1'b0; // Free the bus for the next request
                    
                    // Merge incoming memory data with CPU data if this was a write miss
                    fetched_data[read_idx] <= (c_read_entry.write) ?
                                              merge_data(c_read_entry, m_axi_rdata) :
                                              m_axi_rdata;
                                              
                    state[read_idx]  <= WAIT_REPLAY;
                end
            end

            if (mshr_replay_valid) begin
                mshr_replay_valid <= 1'b0;
                mshr_replay_req   <= '0;
            end else if (rep_req) begin
                mshr_replay_valid      <= 1'b1;
                state[rep_idx]         <= IDLE;

                mshr_replay_req.addr   <= c_rep_entry.addr;
                mshr_replay_req.data   <= fetched_data[rep_idx];
                mshr_replay_req.write  <= c_rep_entry.write;
                mshr_replay_req.strobe <= '1;
                mshr_replay_req.refill <= 1'b1;
            end

        end
    end

endmodule