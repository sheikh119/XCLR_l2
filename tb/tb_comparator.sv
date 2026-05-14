// Testbench for comparator — verifies hit detection and way encoding
import l2_cache_pkg::*;

module tb_comparator;

    logic [17:0] req_tag;
    cache_meta_t meta_w0, meta_w1, meta_w2, meta_w3;
    logic        hit;
    logic [1:0]  hit_way;

    int errors = 0;

    comparator dut (.*);

    function automatic cache_meta_t mk(logic [17:0] tag, logic v);
        cache_meta_t m;
        m.tag = tag; m.valid = v; m.dirty = 0;
        return m;
    endfunction

    task check(string name,
               logic exp_hit, logic [1:0] exp_way);
        #1;
        if (hit !== exp_hit || (exp_hit && hit_way !== exp_way)) begin
            $display("FAIL [%s] hit=%0b way=%0d  exp hit=%0b way=%0d",
                     name, hit, hit_way, exp_hit, exp_way);
            errors++;
        end else begin
            $display("PASS [%s] hit=%0b way=%0d", name, hit, hit_way);
        end
    endtask

    initial begin
        // 1. All invalid → miss
        req_tag = 18'h12345;
        meta_w0 = mk(18'h12345, 0);
        meta_w1 = mk(18'h12345, 0);
        meta_w2 = mk(18'h12345, 0);
        meta_w3 = mk(18'h12345, 0);
        check("all invalid", 0, 2'd0);

        // 2. Hit on way 0
        meta_w0 = mk(18'h12345, 1);
        check("hit w0", 1, 2'd0);

        // 3. Hit on way 2 only
        meta_w0 = mk(18'h0, 1);
        meta_w2 = mk(18'h12345, 1);
        check("hit w2", 1, 2'd2);

        // 4. Hit on way 3 only
        meta_w2 = mk(18'h0, 1);
        meta_w3 = mk(18'h12345, 1);
        check("hit w3", 1, 2'd3);

        // 5. Tag match but invalid → miss
        meta_w3 = mk(18'h12345, 0);
        check("match-but-invalid", 0, 2'd0);

        // 6. Different request tag → miss
        meta_w0 = mk(18'h12345, 1);
        req_tag = 18'h0AAAA;
        check("wrong tag", 0, 2'd0);

        if (errors == 0) $display("\n*** tb_comparator: ALL PASS ***");
        else             $display("\n*** tb_comparator: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
