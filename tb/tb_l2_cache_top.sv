// Integration testbench for l2_cache_top
// Covers: read miss, read hit, full write hit, partial write hit (byte
//         granularity), write miss, and non-blocking dual-miss via two
//         concurrent MSHR slots.
//
// Strategy
// --------
//  • start_cpu() asserts cpu_req_valid and holds it until stop_cpu().
//  • After a miss, stop_cpu() is called as soon as wait_for_alloc() returns
//    to prevent the same address being re-presented before the refill lands
//    (re-presentation hazard).
//  • cpu_resp is a 1-cycle combinational pulse; wait_for_resp() polls at
//    posedge+1 every cycle and will always catch it.
//  • Data-RAM writes commit through PR3→S4 (2 cycles after S3).  A 4-cycle
//    drain is used after write-hit tests before the verifying read.
import l2_cache_pkg::*;

module tb_l2_cache_top;

    logic        clk     = 0;
    logic        rst_n   = 0;

    cache_req_t  cpu_req;
    logic        cpu_req_valid;
    logic        cpu_req_ready;
    cpu_resp_t   cpu_resp;
    logic        stall;

    int errors = 0;

    always #5 clk = ~clk;

    l2_cache_top dut (.*);

    // ── helpers ─────────────────────────────────────────────────────────

    task automatic check(string name, logic cond);
        if (!cond) begin $display("FAIL [%s]", name); errors++; end
        else             $display("PASS [%s]", name);
    endtask

    // Issue a single-cycle cpu_req pulse.  Deasserts automatically after
    // one cycle so the same request is never re-presented (re-presentation
    // hazard: multi-cycle hold causes duplicate MSHR allocations).
    task automatic start_cpu(input logic [31:0]   addr,
                              input logic          is_write,
                              input logic [1023:0] wdata,
                              input logic [127:0]  ws);
        @(negedge clk);
        cpu_req        = '0;
        cpu_req.addr   = addr;
        cpu_req.write  = is_write;
        cpu_req.data   = wdata;
        cpu_req.strobe = ws;
        cpu_req.refill = 0;
        cpu_req_valid  = 1;
        @(negedge clk);   // hold for exactly one clock cycle
        cpu_req_valid  = 0;
        cpu_req        = '0;
    endtask

    // cpu_req_valid is already deasserted by start_cpu.
    // Kept for structural clarity; advances time by one negedge.
    task automatic stop_cpu();
        @(negedge clk);
    endtask

    // Poll dut.mshr_alloc.en (internal net accessed hierarchically).
    task automatic wait_for_alloc(input int max_cycles);
        int c = 0;
        while (!dut.mshr_alloc.en && c < max_cycles) begin
            @(posedge clk); #1; c++;
        end
    endtask

    // Poll cpu_resp.valid (combinational 1-cycle pulse from control S3).
    task automatic wait_for_resp(input int max_cycles);
        int c = 0;
        while (!cpu_resp.valid && c < max_cycles) begin
            @(posedge clk); #1; c++;
        end
    endtask

    // ── test body ────────────────────────────────────────────────────────

    initial begin
        // Shared temporaries — declared here to avoid Icarus "automatic
        // variable lifetime" limitation (no automatic locals in begin blocks).
        logic [1023:0] wd;
        logic [127:0]  ws;

        cpu_req_valid = 0;
        cpu_req       = '0;
        rst_n = 0; #20; rst_n = 1;
        @(negedge clk);

        // Pre-load two main-memory lines with known patterns so data
        // correctness can be verified on read-miss tests.
        // main_memory indexes by addr[19:7]:
        //   addr 0x0000_0080 → mem[1]  (tag=0, index=1)
        //   addr 0x0000_0100 → mem[2]  (tag=0, index=2)
        dut.u_mem.mem[1] = {32{32'hCAFE_BABE}};
        dut.u_mem.mem[2] = {32{32'h1234_5678}};

        // ================================================================
        // T1: Read miss — addr 0x0000_0080 (index 1, cold line)
        //     MSHR must allocate, fetch from memory (0xCAFEBABE), and
        //     deliver cpu_resp via refill replay.
        // ================================================================
        $display("\n--- T1: Read miss -> MSHR -> refill -> cpu_resp ---");
        start_cpu(32'h0000_0080, 1'b0, '0, '0);
        wait_for_alloc(10);
        check("T1: mshr_alloc.en",          dut.mshr_alloc.en        === 1'b1);
        check("T1: mshr_alloc not write",   dut.mshr_alloc.req.write === 1'b0);
        check("T1: mshr_alloc addr",        dut.mshr_alloc.req.addr  === 32'h0000_0080);
        stop_cpu();
        // cpu_resp fires when the refill replay reaches S3 (~10 cyc).
        wait_for_resp(30);
        check("T1: cpu_resp.valid",         cpu_resp.valid           === 1'b1);
        check("T1: data[31:0] = CAFEBABE",  cpu_resp.data[31:0]      === 32'hCAFE_BABE);
        repeat(3) @(posedge clk);

        // ================================================================
        // T2: Read hit — same address; line installed by T1's refill.
        //     Response must arrive in pipeline-depth cycles (≤5) and
        //     must NOT allocate MSHR.
        // ================================================================
        $display("\n--- T2: Read hit (line installed by T1) ---");
        start_cpu(32'h0000_0080, 1'b0, '0, '0);
        wait_for_resp(10);
        check("T2: cpu_resp.valid",         cpu_resp.valid       === 1'b1);
        check("T2: data[31:0] = CAFEBABE",  cpu_resp.data[31:0]  === 32'hCAFE_BABE);
        check("T2: no mshr_alloc",          dut.mshr_alloc.en    === 1'b0);
        stop_cpu();
        repeat(3) @(posedge clk);

        // ================================================================
        // T3: Full write hit — overwrite the installed line.
        //     All bytes replaced with 0xDEADBEEF pattern.
        //     A write hit must assert cpu_resp.valid immediately in S3
        //     and must NOT trigger MSHR.
        // ================================================================
        $display("\n--- T3: Full write hit ---");
        wd = {32{32'hDEAD_BEEF}};
        ws = '1;
        start_cpu(32'h0000_0080, 1'b1, wd, ws);
        wait_for_resp(10);
        check("T3: cpu_resp.valid",    cpu_resp.valid    === 1'b1);
        check("T3: no mshr_alloc",     dut.mshr_alloc.en === 1'b0);
        stop_cpu();
        // Merged line commits through PR3→S4 (2 cyc); 4 cycles of drain.
        repeat(4) @(posedge clk);

        // ================================================================
        // T4: Read hit verifying full write — data must be 0xDEADBEEF.
        // ================================================================
        $display("\n--- T4: Read hit verifying full write ---");
        start_cpu(32'h0000_0080, 1'b0, '0, '0);
        wait_for_resp(10);
        check("T4: cpu_resp.valid",        cpu_resp.valid        === 1'b1);
        check("T4: data[31:0] = DEADBEEF", cpu_resp.data[31:0]   === 32'hDEAD_BEEF);
        check("T4: data[63:32] = DEADBEEF",cpu_resp.data[63:32]  === 32'hDEAD_BEEF);
        check("T4: no mshr_alloc",         dut.mshr_alloc.en     === 1'b0);
        stop_cpu();
        repeat(3) @(posedge clk);

        // ================================================================
        // T5: Partial write hit — byte 0 only (strobe[0]=1), value 0x42.
        //     Bytes 1–127 must be preserved from T3's full write.
        //     0xDEADBEEF byte layout (little-endian within each 32-bit word):
        //       byte0 = 0xEF, byte1 = 0xBE, byte2 = 0xAD, byte3 = 0xDE
        // ================================================================
        $display("\n--- T5: Partial write hit (byte 0 <- 0x42) ---");
        wd    = '0;
        ws    = 128'h1;   // strobe[0] only
        wd[7:0] = 8'h42;
        start_cpu(32'h0000_0080, 1'b1, wd, ws);
        wait_for_resp(10);
        check("T5: cpu_resp.valid",    cpu_resp.valid    === 1'b1);
        check("T5: no mshr_alloc",     dut.mshr_alloc.en === 1'b0);
        stop_cpu();
        repeat(4) @(posedge clk);

        // ================================================================
        // T6: Read hit verifying partial write
        //     byte0 must be 0x42 (written in T5)
        //     byte1 must be 0xBE (preserved from 0xDEADBEEF in T3)
        // ================================================================
        $display("\n--- T6: Read hit verifying partial write ---");
        start_cpu(32'h0000_0080, 1'b0, '0, '0);
        wait_for_resp(10);
        check("T6: cpu_resp.valid",       cpu_resp.valid      === 1'b1);
        check("T6: data[7:0]  = 0x42",   cpu_resp.data[7:0]  === 8'h42);
        check("T6: data[15:8] = 0xBE",   cpu_resp.data[15:8] === 8'hBE);
        check("T6: no mshr_alloc",        dut.mshr_alloc.en   === 1'b0);
        stop_cpu();
        repeat(3) @(posedge clk);

        // ================================================================
        // T7: Write miss — addr 0x0000_0100 (index 2, cold line).
        //     Full-strobe write with 0xAAAAAAAA.  MSHR allocates, fetches
        //     the line, merges (full strobe → all bytes = 0xAA regardless
        //     of memory content), and installs it dirty.
        //     Control emits cpu_resp.valid=0 for write-miss refills, so
        //     no response is expected — just confirm the allocation.
        // ================================================================
        $display("\n--- T7: Write miss -> mshr_alloc ---");
        wd = {128{8'hAA}};
        ws = '1;
        start_cpu(32'h0000_0100, 1'b1, wd, ws);
        wait_for_alloc(10);
        check("T7: mshr_alloc.en",         dut.mshr_alloc.en        === 1'b1);
        check("T7: mshr_alloc.req.write",  dut.mshr_alloc.req.write === 1'b1);
        check("T7: mshr_alloc.req.addr",   dut.mshr_alloc.req.addr  === 32'h0000_0100);
        stop_cpu();
        // Wait for MSHR to complete: memory fetch + replay + PR3 commit.
        repeat(25) @(posedge clk);

        // ================================================================
        // T8: Read hit after write miss — line must contain 0xAA data.
        // ================================================================
        $display("\n--- T8: Read hit after write miss ---");
        start_cpu(32'h0000_0100, 1'b0, '0, '0);
        wait_for_resp(10);
        check("T8: cpu_resp.valid",        cpu_resp.valid       === 1'b1);
        check("T8: data[7:0]  = 0xAA",    cpu_resp.data[7:0]   === 8'hAA);
        check("T8: data[31:0] = 0xAAAA",  cpu_resp.data[31:0]  === 32'hAAAA_AAAA);
        check("T8: no mshr_alloc",         dut.mshr_alloc.en    === 1'b0);
        stop_cpu();
        repeat(3) @(posedge clk);

        // ================================================================
        // T9: Non-blocking dual miss
        //     addr C = 0x0000_0200 (index 4, cold)
        //     addr D = 0x0000_0280 (index 5, cold)
        //
        //     Issue miss C → observe mshr_alloc → stop CPU.
        //     Issue miss D BEFORE C's memory fetch completes → observe a
        //     second mshr_alloc (proves the pipeline accepted D into an
        //     independent MSHR slot without stalling on C).
        //     Both refills must eventually deliver cpu_resp.
        //     MSHR slot 0 gets C (lower priority number → fires first).
        // ================================================================
        $display("\n--- T9: Non-blocking dual miss ---");

        // Miss C
        start_cpu(32'h0000_0200, 1'b0, '0, '0);
        wait_for_alloc(10);
        check("T9: C alloc.en",   dut.mshr_alloc.en       === 1'b1);
        check("T9: C alloc.addr", dut.mshr_alloc.req.addr === 32'h0000_0200);
        stop_cpu();

        // Miss D — issued while C's memory fetch is still in flight.
        // C's allocation fires at ~3 pipeline cycles; memory round-trip
        // is ~5 more cycles, giving D a comfortable window to be accepted.
        start_cpu(32'h0000_0280, 1'b0, '0, '0);
        wait_for_alloc(10);
        check("T9: D alloc.en",   dut.mshr_alloc.en       === 1'b1);
        check("T9: D alloc.addr", dut.mshr_alloc.req.addr === 32'h0000_0280);
        stop_cpu();

        // C completes first (slot 0 priority in MSHR).
        wait_for_resp(30);
        check("T9: first  cpu_resp.valid (C)", cpu_resp.valid === 1'b1);
        // Advance 2 cycles so the next poll does not re-sample the same pulse.
        repeat(2) @(posedge clk);

        // D completes second.
        wait_for_resp(30);
        check("T9: second cpu_resp.valid (D)", cpu_resp.valid === 1'b1);

        // ── summary ───────────────────────────────────────────────────────
        if (errors == 0) $display("\n*** tb_l2_cache_top: ALL PASS ***");
        else             $display("\n*** tb_l2_cache_top: %0d FAILURES ***", errors);
        $finish;
    end

    // Safety timeout
    initial begin
        #500000;
        $display("FAIL: global timeout");
        $finish;
    end

endmodule
