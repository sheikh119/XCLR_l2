// Testbench for tag_ram — combinational read, sync write
import l2_cache_pkg::*;

module tb_tag_ram;

    logic        clk = 0;
    logic        rst_n = 0;

    logic [6:0]  rd_index;
    cache_meta_t rd_meta_w0, rd_meta_w1, rd_meta_w2, rd_meta_w3;

    logic        wr_en;
    logic [6:0]  wr_index;
    logic [1:0]  wr_way;
    cache_meta_t wr_meta;

    int errors = 0;

    always #5 clk = ~clk;

    tag_ram dut (.*);

    task automatic write_meta(input logic [6:0]  idx,
                              input logic [1:0]  way,
                              input cache_meta_t m);
        @(negedge clk);
        wr_en    = 1;
        wr_index = idx;
        wr_way   = way;
        wr_meta  = m;
        @(negedge clk);
        wr_en    = 0;
    endtask

    task check_read(string name,
                    input logic [6:0]    idx,
                    input logic [1:0]    way,
                    input cache_meta_t   exp);
        cache_meta_t got;
        rd_index = idx;
        #1;
        case (way)
            2'd0: got = rd_meta_w0;
            2'd1: got = rd_meta_w1;
            2'd2: got = rd_meta_w2;
            2'd3: got = rd_meta_w3;
        endcase
        if (got !== exp) begin
            $display("FAIL [%s] idx=%0d way=%0d got=%h exp=%h", name, idx, way, got, exp);
            errors++;
        end else begin
            $display("PASS [%s] idx=%0d way=%0d -> %h", name, idx, way, got);
        end
    endtask

    initial begin
        wr_en = 0; rd_index = 0;
        rst_n = 0; #20; rst_n = 1;

        // After reset, all entries should be zero
        check_read("post-reset w0", 7'd5, 2'd0, '0);
        check_read("post-reset w3", 7'd5, 2'd3, '0);

        // Write to set 5 way 2
        begin
            cache_meta_t m;
            m.tag   = 18'h2A;
            m.valid = 1;
            m.dirty = 1;
            write_meta(7'd5, 2'd2, m);
            check_read("write back w2", 7'd5, 2'd2, m);
            check_read("untouched w0", 7'd5, 2'd0, '0);
            check_read("untouched w1", 7'd5, 2'd1, '0);
            check_read("untouched w3", 7'd5, 2'd3, '0);
        end

        // Different set, different way
        begin
            cache_meta_t m;
            m.tag   = 18'h1FFFF;
            m.valid = 1;
            m.dirty = 0;
            write_meta(7'd127, 2'd1, m);
            check_read("set127 w1", 7'd127, 2'd1, m);
        end

        if (errors == 0) $display("\n*** tb_tag_ram: ALL PASS ***");
        else             $display("\n*** tb_tag_ram: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
