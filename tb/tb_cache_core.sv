// Testbench for cache_core — drives CPU side, stubs MSHR/WB,
// manually injects MSHR replay (refill) to install a line, then re-reads.
import l2_cache_pkg::*;

module tb_cache_core;

    logic         clk = 0;
    logic         rst_n = 0;

    cache_req_t   cpu_req;
    logic         cpu_req_valid;
    logic         cpu_req_ready;
    cpu_resp_t    cpu_resp;

    cache_req_t   mshr_replay_req;
    logic         mshr_replay_valid;

    mshr_alloc_t  mshr_alloc;
    logic         mshr_ready = 1;

    wb_req_t      wb_req;
    logic         wb_ready = 1;

    logic         stall;

    int errors = 0;

    always #5 clk = ~clk;

    cache_core dut (.*);

    task automatic check(string name, logic cond);
        if (!cond) begin
            $display("FAIL [%s]", name);
            errors++;
        end else $display("PASS [%s]", name);
    endtask

    // Drive cpu_req. Caller is responsible for deasserting via stop_cpu().
    task automatic start_cpu(input logic [31:0]   addr,
                             input logic          is_write,
                             input logic [1023:0] wdata,
                             input logic [127:0]  ws);
        @(negedge clk);
        cpu_req         = '0;
        cpu_req.addr    = addr;
        cpu_req.write   = is_write;
        cpu_req.data    = wdata;
        cpu_req.strobe  = ws;
        cpu_req.refill  = 0;
        cpu_req_valid   = 1;
    endtask

    task automatic stop_cpu();
        @(negedge clk);
        cpu_req_valid   = 0;
        cpu_req         = '0;
    endtask

    // Inject a single-cycle refill pulse via the MSHR-replay port,
    // then wait for it to commit through the pipeline.
    task automatic do_refill(input logic [31:0]   addr,
                             input logic [1023:0] line_data,
                             input logic          orig_was_write);
        @(negedge clk);
        mshr_replay_req         = '0;
        mshr_replay_req.addr    = addr;
        mshr_replay_req.data    = line_data;
        mshr_replay_req.strobe  = '1;
        mshr_replay_req.write   = orig_was_write;
        mshr_replay_req.refill  = 1;
        mshr_replay_valid       = 1;
        @(negedge clk);
        mshr_replay_valid       = 0;
        mshr_replay_req         = '0;
        // Allow refill to propagate (S1 -> S2) and commit tag/data writes
        repeat (3) @(posedge clk);
    endtask

    // Wait up to N cycles for `cond` to become true, polling each cycle.
    task automatic wait_for_alloc(input int max_cycles);
        int c;
        c = 0;
        while (!mshr_alloc.en && c < max_cycles) begin
            @(posedge clk);
            #1;
            c++;
        end
    endtask

    task automatic wait_for_resp(input int max_cycles);
        int c;
        c = 0;
        while (!cpu_resp.valid && c < max_cycles) begin
            @(posedge clk);
            #1;
            c++;
        end
    endtask

    initial begin
        cpu_req_valid     = 0;
        cpu_req           = '0;
        mshr_replay_valid = 0;
        mshr_replay_req   = '0;

        rst_n = 0; #20; rst_n = 1;
        @(negedge clk);

        // ============================================================
        // T1: Read miss -> mshr_alloc fires while request is in S2
        // ============================================================
        $display("\n--- T1: Read miss generates mshr_alloc ---");
        start_cpu(32'h0000_2A80, 1'b0, '0, '0);
        wait_for_alloc(10);
        check("mshr_alloc.en on miss",   mshr_alloc.en === 1'b1);
        check("mshr_alloc addr matches", mshr_alloc.req.addr === 32'h0000_2A80);
        check("mshr_alloc not write",    mshr_alloc.req.write === 1'b0);
        stop_cpu();

        // Drain pipeline
        repeat (3) @(posedge clk);

        // ============================================================
        // T2: Refill the line, then re-read -> hit
        // ============================================================
        $display("\n--- T2: Refill, then re-read = hit ---");
        do_refill(32'h0000_2A80, {32{32'hAABBCCDD}}, 1'b0);

        start_cpu(32'h0000_2A80, 1'b0, '0, '0);
        wait_for_resp(10);
        check("re-read: cpu_resp.valid",      cpu_resp.valid === 1'b1);
        check("re-read: cpu_resp.data low32", cpu_resp.data[31:0] === 32'hAABBCCDD);
        check("re-read: no mshr_alloc",       mshr_alloc.en === 1'b0);
        stop_cpu();
        repeat (3) @(posedge clk);

        // ============================================================
        // T3: Write hit -> tag dirty + cpu_resp valid
        // ============================================================
        $display("\n--- T3: Write hit ---");
        begin
            automatic logic [1023:0] wd = '0;
            automatic logic [127:0]  ws = 128'h1;
            wd[7:0] = 8'h99;
            start_cpu(32'h0000_2A80, 1'b1, wd, ws);
            wait_for_resp(10);
            check("write-hit: cpu_resp.valid", cpu_resp.valid === 1'b1);
            check("write-hit: no mshr_alloc",  mshr_alloc.en  === 1'b0);
            stop_cpu();
        end
        repeat (3) @(posedge clk);

        // ============================================================
        // T4: Read different line -> miss -> alloc
        // ============================================================
        $display("\n--- T4: Different addr -> miss ---");
        start_cpu(32'h0010_3F80, 1'b0, '0, '0);
        wait_for_alloc(10);
        check("new-miss: mshr_alloc.en",     mshr_alloc.en === 1'b1);
        check("new-miss: addr correct",      mshr_alloc.req.addr === 32'h0010_3F80);
        stop_cpu();

        if (errors == 0) $display("\n*** tb_cache_core: ALL PASS ***");
        else             $display("\n*** tb_cache_core: %0d FAILURES ***", errors);
        $finish;
    end

    initial begin
        #50000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
