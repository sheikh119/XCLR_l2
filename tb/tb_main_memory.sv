// Testbench for main_memory — verifies AXI write & read channels
import l2_cache_pkg::*;

module tb_main_memory;

    logic           clk = 0;
    logic           rst_n = 0;

    // Write channel
    logic [31:0]    w_axi_awaddr;
    logic           w_axi_awvalid;
    logic           w_axi_awready;

    logic [1023:0]  w_axi_wdata;
    logic [127:0]   w_axi_wstrb = '1;
    logic           w_axi_wlast = 1'b1;
    logic           w_axi_wvalid;
    logic           w_axi_wready;

    logic           w_axi_bvalid;
    logic           w_axi_bready;

    // Read channel
    logic [31:0]    r_axi_araddr;
    logic           r_axi_arvalid;
    logic           r_axi_arready;

    logic [1023:0]  r_axi_rdata;
    logic           r_axi_rvalid;
    logic           r_axi_rready;

    int errors = 0;

    always #5 clk = ~clk;

    main_memory dut (.*);

    task automatic axi_write(input logic [31:0]    addr,
                             input logic [1023:0]  data);
        @(negedge clk);
        w_axi_awaddr  = addr;
        w_axi_awvalid = 1;
        w_axi_wdata   = data;
        w_axi_wvalid  = 1;
        w_axi_bready  = 1;

        // Wait for AW handshake
        do @(posedge clk); while (!(w_axi_awvalid && w_axi_awready));
        @(negedge clk); w_axi_awvalid = 0;

        // Wait for W handshake
        do @(posedge clk); while (!(w_axi_wvalid && w_axi_wready));
        @(negedge clk); w_axi_wvalid = 0;

        // Wait for B response
        do @(posedge clk); while (!(w_axi_bvalid && w_axi_bready));
        @(negedge clk); w_axi_bready = 0;
    endtask

    task automatic axi_read(input  logic [31:0]    addr,
                            output logic [1023:0]  data);
        @(negedge clk);
        r_axi_araddr  = addr;
        r_axi_arvalid = 1;
        r_axi_rready  = 1;

        do @(posedge clk); while (!(r_axi_arvalid && r_axi_arready));
        @(negedge clk); r_axi_arvalid = 0;

        do @(posedge clk); while (!(r_axi_rvalid && r_axi_rready));
        data = r_axi_rdata;
        @(negedge clk); r_axi_rready = 0;
    endtask

    task automatic check_eq(string name, logic [1023:0] got, logic [1023:0] exp);
        if (got !== exp) begin
            $display("FAIL [%s] got_low64=%h exp_low64=%h", name, got[63:0], exp[63:0]);
            errors++;
        end else $display("PASS [%s] (low64=%h)", name, got[63:0]);
    endtask

    initial begin
        w_axi_awvalid = 0; w_axi_wvalid = 0; w_axi_bready = 0;
        r_axi_arvalid = 0; r_axi_rready = 0;
        rst_n = 0; #20; rst_n = 1;

        // Pattern A
        begin
            logic [1023:0] pat;
            logic [1023:0] got;
            pat = '0;
            pat[63:0]     = 64'h1122_3344_5566_7788;
            pat[1023:960] = 64'hDEAD_BEEF_CAFE_F00D;
            axi_write(32'h0000_0080, pat);   // line 1
            axi_read (32'h0000_0080, got);
            check_eq("write/read line1", got, pat);
        end

        // Pattern B at a different line
        begin
            logic [1023:0] pat;
            logic [1023:0] got;
            pat = {32{32'hABCD_1234}};
            axi_write(32'h0000_0780, pat);   // line 15
            axi_read (32'h0000_0780, got);
            check_eq("write/read line15", got, pat);
        end

        // Verify line1 still intact
        begin
            logic [1023:0] pat;
            logic [1023:0] got;
            pat = '0;
            pat[63:0]     = 64'h1122_3344_5566_7788;
            pat[1023:960] = 64'hDEAD_BEEF_CAFE_F00D;
            axi_read (32'h0000_0080, got);
            check_eq("line1 still intact", got, pat);
        end

        if (errors == 0) $display("\n*** tb_main_memory: ALL PASS ***");
        else             $display("\n*** tb_main_memory: %0d FAILURES ***", errors);
        $finish;
    end

    // Watchdog
    initial begin
        #50000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
