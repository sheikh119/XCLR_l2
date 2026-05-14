// Testbench for add_split — verifies 32-bit address slicing
import l2_cache_pkg::*;

module tb_add_split;

    cache_req_t   req_in;
    addr_split_t  split_out;

    int errors = 0;

    add_split dut (
        .req_in    (req_in),
        .split_out (split_out)
    );

    task check(string name,
               logic [31:0] addr,
               logic [17:0] exp_tag,
               logic [6:0]  exp_index,
               logic [6:0]  exp_offset);
        req_in       = '0;
        req_in.addr  = addr;
        #1;
        if (split_out.tag    !== exp_tag    ||
            split_out.index  !== exp_index  ||
            split_out.offset !== exp_offset) begin
            $display("FAIL [%s] addr=%h  got tag=%h idx=%h off=%h  exp tag=%h idx=%h off=%h",
                     name, addr,
                     split_out.tag, split_out.index, split_out.offset,
                     exp_tag, exp_index, exp_offset);
            errors++;
        end else begin
            $display("PASS [%s] addr=%h -> tag=%h idx=%h off=%h",
                     name, addr, split_out.tag, split_out.index, split_out.offset);
        end
    endtask

    initial begin
        check("zero",   32'h0000_0000, 18'h00000, 7'h00, 7'h00);
        check("max",    32'hFFFF_FFFF, 18'h3FFFF, 7'h7F, 7'h7F);
        check("offset", 32'h0000_007F, 18'h00000, 7'h00, 7'h7F);
        check("index",  32'h0000_3F80, 18'h00000, 7'h7F, 7'h00);
        check("tag",    32'hFFFC_0000, 18'h3FFFF, 7'h00, 7'h00);
        check("mixed",  32'hABCD_1234, 18'h2AF34, 7'h24, 7'h34);

        if (errors == 0) $display("\n*** tb_add_split: ALL PASS ***");
        else             $display("\n*** tb_add_split: %0d FAILURES ***", errors);
        $finish;
    end

endmodule
