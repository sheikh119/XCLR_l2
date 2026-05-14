// Testbench for input_arbiter — verifies MSHR-priority scheme
import l2_cache_pkg::*;

module tb_input_arbiter;

    logic        clk = 0;
    logic        rst_n = 0;

    cache_req_t  cpu_req;
    logic        cpu_req_valid;
    logic        cpu_req_ready;

    cache_req_t  mshr_req;
    logic        mshr_req_valid;
    logic        mshr_req_ready;

    cache_req_t  win_req;
    logic        win_valid;
    logic        win_ready = 1;

    int errors = 0;

    always #5 clk = ~clk;

    input_arbiter dut (.*);

    task check(string name,
               logic exp_win_valid,
               logic [31:0] exp_addr);
        #1;
        if (win_valid !== exp_win_valid ||
            (exp_win_valid && win_req.addr !== exp_addr)) begin
            $display("FAIL [%s] win_valid=%0b addr=%h  exp_valid=%0b exp_addr=%h",
                     name, win_valid, win_req.addr, exp_win_valid, exp_addr);
            errors++;
        end else begin
            $display("PASS [%s] win_valid=%0b addr=%h",
                     name, win_valid, win_req.addr);
        end
    endtask

    initial begin
        cpu_req        = '0;
        mshr_req       = '0;
        cpu_req_valid  = 0;
        mshr_req_valid = 0;

        rst_n = 0; #20; rst_n = 1;

        // 1. Idle — no winner
        check("idle", 0, 32'h0);

        // 2. Only CPU
        cpu_req.addr  = 32'hAAAA_AAAA;
        cpu_req_valid = 1;
        check("cpu-only", 1, 32'hAAAA_AAAA);

        // 3. Only MSHR
        cpu_req_valid  = 0;
        mshr_req.addr  = 32'h5555_5555;
        mshr_req_valid = 1;
        check("mshr-only", 1, 32'h5555_5555);

        // 4. Both — MSHR wins
        cpu_req_valid  = 1;
        mshr_req_valid = 1;
        check("both -> mshr wins", 1, 32'h5555_5555);

        // 5. CPU back-pressure — when cpu wins but win_ready=0
        mshr_req_valid = 0;
        win_ready      = 0;
        #1;
        if (cpu_req_ready !== 0) begin
            $display("FAIL [backpressure] cpu_req_ready=%0b expected 0", cpu_req_ready);
            errors++;
        end else $display("PASS [backpressure] cpu_req_ready held low when win_ready=0");

        if (errors == 0) $display("\n*** tb_input_arbiter: ALL PASS ***");
        else             $display("\n*** tb_input_arbiter: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
