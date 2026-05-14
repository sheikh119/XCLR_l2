// Testbench for data_ram — combinational read, sync write
import l2_cache_pkg::*;

module tb_data_ram;

    logic          clk = 0;

    logic          rd_en;
    logic [6:0]    rd_index;
    logic [1:0]    rd_way;
    logic [1023:0] rd_data;

    logic          wr_en;
    logic [6:0]    wr_index;
    logic [1:0]    wr_way;
    logic [1023:0] wr_data;

    int errors = 0;

    always #5 clk = ~clk;

    data_ram dut (.*);

    task automatic do_write(input logic [6:0]    idx,
                            input logic [1:0]    way,
                            input logic [1023:0] d);
        @(negedge clk);
        wr_en = 1; wr_index = idx; wr_way = way; wr_data = d;
        @(negedge clk);
        wr_en = 0;
    endtask

    task check_read(string name,
                    input logic [6:0]    idx,
                    input logic [1:0]    way,
                    input logic [1023:0] exp);
        rd_en    = 1;
        rd_index = idx;
        rd_way   = way;
        #1;
        if (rd_data !== exp) begin
            $display("FAIL [%s] idx=%0d way=%0d", name, idx, way);
            $display("       got = %h", rd_data[63:0]);
            $display("       exp = %h", exp[63:0]);
            errors++;
        end else begin
            $display("PASS [%s] idx=%0d way=%0d (low64=%h)", name, idx, way, rd_data[63:0]);
        end
        rd_en = 0;
    endtask

    initial begin
        rd_en = 0; wr_en = 0;
        #20;

        // Pattern A → set 10, way 1
        begin
            logic [1023:0] pat;
            pat = '0;
            pat[63:0]     = 64'hDEAD_BEEF_1234_5678;
            pat[1023:960] = 64'hAAAA_BBBB_CCCC_DDDD;
            do_write(7'd10, 2'd1, pat);
            check_read("write/read patA", 7'd10, 2'd1, pat);
        end

        // Pattern B → same set, different way
        begin
            logic [1023:0] pat;
            pat = {32{32'hCAFEF00D}};
            do_write(7'd10, 2'd2, pat);
            check_read("patB w2", 7'd10, 2'd2, pat);
        end

        // rd_en=0 should produce zero (no latch)
        rd_en = 0; rd_index = 7'd10; rd_way = 2'd1;
        #1;
        if (rd_data !== '0) begin
            $display("FAIL [rd_en=0 zero-out] rd_data low64=%h", rd_data[63:0]);
            errors++;
        end else $display("PASS [rd_en=0 zero-out]");

        if (errors == 0) $display("\n*** tb_data_ram: ALL PASS ***");
        else             $display("\n*** tb_data_ram: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
