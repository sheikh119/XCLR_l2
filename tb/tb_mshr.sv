// Testbench for mshr — alloc -> AXI read -> replay
import l2_cache_pkg::*;

module tb_mshr;

    logic           clk = 0;
    logic           rst_n = 0;

    // From control
    logic           mshr_alloc_en;
    mshr_alloc_t    mshr_alloc_req;
    logic           mshr_ready;

    // To main memory (AR/R)
    logic [31:0]    m_axi_araddr;
    logic           m_axi_arvalid;
    logic           m_axi_arready;
    logic [1023:0]  m_axi_rdata;
    logic           m_axi_rvalid;
    logic           m_axi_rready;

    // To arbiter (replay)
    cache_req_t     mshr_replay_req;
    logic           mshr_replay_valid;
    logic           mshr_replay_ready;

    int errors = 0;

    always #5 clk = ~clk;

    mshr dut (.*);

    task automatic check(string name, logic cond);
        if (!cond) begin
            $display("FAIL [%s]", name);
            errors++;
        end else $display("PASS [%s]", name);
    endtask

    task automatic alloc(input logic [31:0]    addr,
                         input logic           is_write,
                         input logic [1023:0]  data,
                         input logic [127:0]   strb);
        @(negedge clk);
        wait (mshr_ready);
        mshr_alloc_en          = 1;
        mshr_alloc_req.en      = 1;
        mshr_alloc_req.req.addr   = addr;
        mshr_alloc_req.req.write  = is_write;
        mshr_alloc_req.req.data   = data;
        mshr_alloc_req.req.strobe = strb;
        @(negedge clk);
        mshr_alloc_en  = 0;
        mshr_alloc_req = '0;
    endtask

    // Tiny memory model: respond to AR with rdata after a short delay
    logic [1023:0] mem_response = {32{32'hCAFEBABE}};

    initial begin
        m_axi_arready = 1;
        m_axi_rvalid  = 0;
        m_axi_rdata   = '0;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            m_axi_rvalid <= 0;
        end else begin
            if (m_axi_arvalid && m_axi_arready) begin
                // Latch the address; respond next cycle
                m_axi_rdata  <= mem_response;
                m_axi_rvalid <= 1;
            end else if (m_axi_rvalid && m_axi_rready) begin
                m_axi_rvalid <= 0;
            end
        end
    end

    initial begin
        mshr_alloc_en     = 0;
        mshr_alloc_req    = '0;
        mshr_replay_ready = 0;

        rst_n = 0; #20; rst_n = 1;

        check("init mshr_ready", mshr_ready === 1'b1);

        // ============================================================
        // T1: Read miss — allocate, expect AR + R + replay
        // ============================================================
        $display("\n--- T1: read miss ---");
        mem_response = {32{32'hAABBCCDD}};
        alloc(32'h0000_3F80, 1'b0, '0, '0);

        // Wait for AR
        wait (m_axi_arvalid);
        check("AR raddr aligned", m_axi_araddr === 32'h0000_3F80);

        // Wait for replay valid
        wait (mshr_replay_valid);
        check("replay write flag", mshr_replay_req.write === 1'b1);
        check("replay strobe all-1", mshr_replay_req.strobe === '1);
        check("replay addr matches", mshr_replay_req.addr === 32'h0000_3F80);
        check("replay data low32",
              mshr_replay_req.data[31:0] === 32'hAABBCCDD);

        // Accept replay
        @(negedge clk); mshr_replay_ready = 1;
        @(posedge clk); @(negedge clk); mshr_replay_ready = 0;

        // Slot should be free
        @(posedge clk);
        check("ready after replay", mshr_ready === 1'b1);

        // ============================================================
        // T2: Write miss — verify byte-merge of CPU data into mem line
        // ============================================================
        $display("\n--- T2: write miss with merge ---");
        mem_response = '0;  // memory returns all zeros
        // CPU writes 0xFF into byte 0 only
        begin
            logic [1023:0] wd = '0;
            logic [127:0]  ws = 128'h1;
            wd[7:0] = 8'hFF;
            alloc(32'h0000_4000, 1'b1, wd, ws);
        end

        wait (mshr_replay_valid);
        check("merged byte0 = FF",
              mshr_replay_req.data[7:0]  === 8'hFF);
        check("merged byte1 = 00",
              mshr_replay_req.data[15:8] === 8'h00);

        @(negedge clk); mshr_replay_ready = 1;
        @(posedge clk); @(negedge clk); mshr_replay_ready = 0;

        // ============================================================
        // T3: Allocate 4 misses, verify mshr_ready falls then recovers
        // ============================================================
        $display("\n--- T3: fill all 4 slots ---");
        // Block replay so slots fill up
        mshr_replay_ready = 0;
        // Block AR so AXI doesn't drain slots
        m_axi_arready = 0;

        alloc(32'h1000_0000, 0, '0, '0);
        alloc(32'h2000_0000, 0, '0, '0);
        alloc(32'h3000_0000, 0, '0, '0);
        alloc(32'h4000_0000, 0, '0, '0);
        @(negedge clk);
        check("all slots full -> mshr_ready=0", mshr_ready === 1'b0);

        // Open up AXI; let things drain
        m_axi_arready     = 1;
        mshr_replay_ready = 1;
        repeat (100) @(posedge clk);
        check("drained -> mshr_ready=1", mshr_ready === 1'b1);

        if (errors == 0) $display("\n*** tb_mshr: ALL PASS ***");
        else             $display("\n*** tb_mshr: %0d FAILURES ***", errors);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
