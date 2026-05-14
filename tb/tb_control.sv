// Testbench for control — covers hit/miss/dirty-victim/MSHR-stall scenarios
import l2_cache_pkg::*;

module tb_control;

    logic        clk = 0;
    logic        rst_n = 0;

    logic        winner_req_valid;
    cache_req_t  winner_req;
    addr_split_t addr_split;

    logic        hit;
    logic [1:0]  hit_way;

    cache_meta_t meta_w0, meta_w1, meta_w2, meta_w3;

    logic        mshr_ready;
    logic        wb_ready;

    logic [1023:0] data_ram_rdata;

    data_rd_t    data_ram_rd;
    data_wr_t    data_ram_wr;
    tag_wr_t     tag_wr;
    mshr_alloc_t mshr_alloc;
    wb_req_t     wb_req;
    cpu_resp_t   cpu_resp;
    logic        stall;

    int errors = 0;

    always #5 clk = ~clk;

    control dut (.*);

    task automatic clear_inputs;
        winner_req_valid = 0;
        winner_req       = '0;
        addr_split       = '0;
        hit              = 0;
        hit_way          = '0;
        meta_w0          = '0;
        meta_w1          = '0;
        meta_w2          = '0;
        meta_w3          = '0;
        mshr_ready       = 1;
        wb_ready         = 1;
        data_ram_rdata   = '0;
    endtask

    task automatic expect_eq(string name, logic [63:0] got, logic [63:0] exp);
        if (got !== exp) begin
            $display("FAIL [%s] got=%h exp=%h", name, got, exp);
            errors++;
        end else $display("PASS [%s]", name);
    endtask

    initial begin
        clear_inputs();
        rst_n = 0; #20; rst_n = 1;
        @(negedge clk);

        // ========================================================
        // T1: Read hit on way 1
        // ========================================================
        $display("\n--- T1: Read hit ---");
        winner_req_valid = 1;
        winner_req.write = 0;
        winner_req.addr  = 32'h0000_2A80;
        addr_split.tag   = 18'h0;
        addr_split.index = 7'h05;
        addr_split.offset= 7'h0;
        hit              = 1;
        hit_way          = 2'd1;
        data_ram_rdata   = {32{32'hAABBCCDD}};
        #1;
        expect_eq("rd-hit: data_ram_rd.en",       data_ram_rd.en,       1);
        expect_eq("rd-hit: data_ram_rd.way",      data_ram_rd.way,      2'd1);
        expect_eq("rd-hit: data_ram_rd.index",    data_ram_rd.index,    7'h05);
        expect_eq("rd-hit: cpu_resp.valid",       cpu_resp.valid,       1);
        expect_eq("rd-hit: cpu_resp.data low",    cpu_resp.data[63:0],  64'hAABBCCDD_AABBCCDD);
        expect_eq("rd-hit: data_ram_wr.en (no)",  data_ram_wr.en,       0);
        expect_eq("rd-hit: tag_wr.en (no)",       tag_wr.en,            0);
        expect_eq("rd-hit: mshr_alloc.en (no)",   mshr_alloc.en,        0);
        expect_eq("rd-hit: wb_req.en (no)",       wb_req.en,            0);
        expect_eq("rd-hit: stall",                stall,                0);

        // ========================================================
        // T2: Write hit on way 2 — partial-byte merge
        // ========================================================
        $display("\n--- T2: Write hit ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid     = 1;
        winner_req.write     = 1;
        winner_req.addr      = 32'h0000_3F00;
        winner_req.data      = {32{32'h11223344}};
        winner_req.strobe    = 128'h1;          // overwrite byte 0 only
        addr_split.tag       = 18'h0;
        addr_split.index     = 7'h7E;
        hit                  = 1;
        hit_way              = 2'd2;
        data_ram_rdata       = {32{32'hFFFFFFFF}};
        #1;
        expect_eq("wr-hit: data_ram_rd.en",     data_ram_rd.en,    1);
        expect_eq("wr-hit: data_ram_wr.en",     data_ram_wr.en,    1);
        expect_eq("wr-hit: data_ram_wr.way",    data_ram_wr.way,   2'd2);
        // byte 0 should be 0x44 (from winner_req.data[7:0] = 0x44), rest unchanged
        expect_eq("wr-hit: merged byte0",       data_ram_wr.data[7:0],   8'h44);
        expect_eq("wr-hit: merged byte1",       data_ram_wr.data[15:8],  8'hFF);
        expect_eq("wr-hit: tag_wr.en",          tag_wr.en,         1);
        expect_eq("wr-hit: tag_wr.meta.dirty",  tag_wr.meta.dirty, 1);
        expect_eq("wr-hit: tag_wr.meta.valid",  tag_wr.meta.valid, 1);
        expect_eq("wr-hit: cpu_resp.valid",     cpu_resp.valid,    1);
        expect_eq("wr-hit: stall",              stall,             0);

        // ========================================================
        // T3: Read miss, victim is INVALID — straight MSHR alloc
        // ========================================================
        $display("\n--- T3: Read miss, victim invalid ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid = 1;
        winner_req.write = 0;
        winner_req.addr  = 32'h1234_5680;
        addr_split.tag   = 18'h048D1;
        addr_split.index = 7'h2D;
        hit              = 0;
        // All metas invalid -> victim_meta.valid=0
        mshr_ready       = 1;
        wb_ready         = 1;
        #1;
        expect_eq("rd-miss-clean: wb_req.en (no)",  wb_req.en,     0);
        expect_eq("rd-miss-clean: mshr_alloc.en",   mshr_alloc.en, 1);
        expect_eq("rd-miss-clean: mshr.req.write",  mshr_alloc.req.write, 0);
        expect_eq("rd-miss-clean: stall released",  stall,         0);

        // ========================================================
        // T4: Read miss, victim DIRTY, wb_ready=1 -> WB + MSHR
        // ========================================================
        $display("\n--- T4: Read miss, dirty victim, wb ready ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid = 1;
        winner_req.write = 0;
        addr_split.tag   = 18'h11111;
        addr_split.index = 7'h0A;
        hit              = 0;
        // Set up PLRU so victim_way=0 by default; mark way0 valid+dirty
        meta_w0.valid    = 1;
        meta_w0.dirty    = 1;
        meta_w0.tag      = 18'h22222;
        data_ram_rdata   = {32{32'hCAFEF00D}};
        mshr_ready       = 1;
        wb_ready         = 1;
        #1;
        expect_eq("dirty: wb_req.en",        wb_req.en, 1);
        expect_eq("dirty: wb addr uses victim tag",
                  wb_req.addr[31:14], 18'h22222);
        expect_eq("dirty: wb addr index",
                  {25'b0, wb_req.addr[13:7]}, {25'b0, 7'h0A});
        expect_eq("dirty: wb data forwarded",
                  wb_req.data[31:0], 32'hCAFEF00D);
        expect_eq("dirty: mshr_alloc.en (proceed)", mshr_alloc.en, 1);
        expect_eq("dirty: stall released",   stall, 0);

        // ========================================================
        // T5: Read miss, victim DIRTY, wb_ready=0 -> stall, no progress
        // ========================================================
        $display("\n--- T5: Read miss, dirty victim, wb NOT ready ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid = 1;
        winner_req.write = 0;
        hit              = 0;
        meta_w0.valid    = 1;
        meta_w0.dirty    = 1;
        mshr_ready       = 1;
        wb_ready         = 0;
        #1;
        expect_eq("wb-busy: wb_req.en (no)",        wb_req.en, 0);
        expect_eq("wb-busy: mshr_alloc.en (no)",    mshr_alloc.en, 0);
        expect_eq("wb-busy: stall held",            stall, 1);

        // ========================================================
        // T6: Write miss — MSHR carries write data + strobe
        // ========================================================
        $display("\n--- T6: Write miss ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid    = 1;
        winner_req.write    = 1;
        winner_req.data     = {32{32'hDEADBEEF}};
        winner_req.strobe   = 128'hFF;
        addr_split.tag      = 18'h33333;
        addr_split.index    = 7'h12;
        hit                 = 0;
        // victim invalid -> goes straight to MSHR
        mshr_ready          = 1;
        wb_ready            = 1;
        #1;
        expect_eq("wr-miss: mshr_alloc.en",          mshr_alloc.en, 1);
        expect_eq("wr-miss: mshr.req.write",         mshr_alloc.req.write, 1);
        expect_eq("wr-miss: mshr.req.data low",      mshr_alloc.req.data[31:0], 32'hDEADBEEF);
        expect_eq("wr-miss: mshr.req.strobe low",    mshr_alloc.req.strobe[7:0], 8'hFF);
        expect_eq("wr-miss: stall released",         stall, 0);

        // ========================================================
        // T7: Miss but MSHR not ready -> stall held
        // ========================================================
        $display("\n--- T7: MSHR busy ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid = 1;
        hit              = 0;
        mshr_ready       = 0;
        wb_ready         = 1;
        #1;
        expect_eq("mshr-busy: mshr_alloc.en (no)", mshr_alloc.en, 0);
        expect_eq("mshr-busy: stall held",         stall, 1);

        // ========================================================
        // T8: winner_req_valid=0 — outputs all idle
        // ========================================================
        $display("\n--- T8: Idle ---");
        @(negedge clk);
        clear_inputs();
        winner_req_valid = 0;
        #1;
        expect_eq("idle: data_ram_rd.en", data_ram_rd.en, 0);
        expect_eq("idle: data_ram_wr.en", data_ram_wr.en, 0);
        expect_eq("idle: tag_wr.en",      tag_wr.en,      0);
        expect_eq("idle: mshr_alloc.en",  mshr_alloc.en,  0);
        expect_eq("idle: wb_req.en",      wb_req.en,      0);
        expect_eq("idle: cpu_resp.valid", cpu_resp.valid, 0);
        expect_eq("idle: stall",          stall,          0);

        if (errors == 0) $display("\n*** tb_control: ALL PASS ***");
        else             $display("\n*** tb_control: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
