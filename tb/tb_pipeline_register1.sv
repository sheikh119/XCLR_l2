// Testbench for pipeline_register1 — sample-and-hold across clk edge
import l2_cache_pkg::*;

module tb_pipeline_register1;

    logic        clk = 0;
    logic        rst_n = 0;

    cache_req_t  win_req_s1;
    logic        win_valid_s1;
    addr_split_t addr_s1;
    cache_meta_t rd_tag_meta_w0, rd_tag_meta_w1, rd_tag_meta_w2, rd_tag_meta_w3;

    cache_req_t  win_req_s2;
    logic        win_valid_s2;
    addr_split_t addr_s2;
    cache_meta_t rd_tag_meta_s2_w0, rd_tag_meta_s2_w1, rd_tag_meta_s2_w2, rd_tag_meta_s2_w3;

    int errors = 0;

    always #5 clk = ~clk;

    pipeline_register1 dut (.*);

    initial begin
        win_req_s1     = '0;
        win_valid_s1   = 0;
        addr_s1        = '0;
        rd_tag_meta_w0 = '0;
        rd_tag_meta_w1 = '0;
        rd_tag_meta_w2 = '0;
        rd_tag_meta_w3 = '0;

        rst_n = 0; #20; rst_n = 1;

        // Reset state
        if (win_valid_s2 !== 0 || win_req_s2 !== '0) begin
            $display("FAIL [reset] outputs not zero");
            errors++;
        end else $display("PASS [reset]");

        // Drive S1 inputs
        @(negedge clk);
        win_req_s1.addr     = 32'hCAFEBABE;
        win_req_s1.write    = 1;
        win_valid_s1        = 1;
        addr_s1.tag         = 18'h2A;
        addr_s1.index       = 7'h55;
        addr_s1.offset      = 7'h11;
        rd_tag_meta_w1.tag  = 18'h1234;
        rd_tag_meta_w1.valid= 1;

        @(posedge clk);
        #1;
        if (win_req_s2.addr   !== 32'hCAFEBABE ||
            win_valid_s2      !== 1            ||
            addr_s2.index     !== 7'h55        ||
            rd_tag_meta_s2_w1.tag !== 18'h1234) begin
            $display("FAIL [pipeline propagate]");
            errors++;
        end else $display("PASS [pipeline propagate]");

        // Async reset clears outputs
        rst_n = 0; #1;
        if (win_valid_s2 !== 0) begin
            $display("FAIL [async reset] win_valid_s2=%0b", win_valid_s2);
            errors++;
        end else $display("PASS [async reset]");

        if (errors == 0) $display("\n*** tb_pipeline_register1: ALL PASS ***");
        else             $display("\n*** tb_pipeline_register1: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
