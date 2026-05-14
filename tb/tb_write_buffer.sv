// Testbench for write_buffer — verifies FIFO + AXI write transaction
import l2_cache_pkg::*;

module tb_write_buffer;

    logic           clk = 0;
    logic           rst_n = 0;

    logic           wb_en;
    wb_req_t        wb_req;
    logic           wb_ready;

    logic [31:0]    m_axi_awaddr;
    logic           m_axi_awvalid;
    logic           m_axi_awready;

    logic [1023:0]  m_axi_wdata;
    logic [127:0]   m_axi_wstrb;
    logic           m_axi_wlast;
    logic           m_axi_wvalid;
    logic           m_axi_wready;

    logic           m_axi_bvalid;
    logic           m_axi_bready;

    int errors = 0;

    always #5 clk = ~clk;

    write_buffer dut (.*);

    // Simple AXI slave model: accept everything, return B response
    initial begin
        m_axi_awready = 1;
        m_axi_wready  = 1;
        m_axi_bvalid  = 0;
    end

    // Auto-respond with B once W handshake completes
    always @(posedge clk) begin
        if (!rst_n) begin
            m_axi_bvalid <= 0;
        end else begin
            if (m_axi_wvalid && m_axi_wready)
                m_axi_bvalid <= 1;
            else if (m_axi_bvalid && m_axi_bready)
                m_axi_bvalid <= 0;
        end
    end

    task automatic push(input logic [31:0]   addr,
                        input logic [1023:0] data);
        @(negedge clk);
        wait (wb_ready);
        wb_en       = 1;
        wb_req.en   = 1;
        wb_req.addr = addr;
        wb_req.data = data;
        @(negedge clk);
        wb_en       = 0;
        wb_req      = '0;
    endtask

    task automatic check(string name, logic cond);
        if (!cond) begin
            $display("FAIL [%s]", name);
            errors++;
        end else $display("PASS [%s]", name);
    endtask

    logic [31:0]   captured_addr;
    logic [1023:0] captured_data;
    logic          captured_seen;

    // Capture AW + W on the wire to verify against pushed entry
    always @(posedge clk) begin
        if (m_axi_awvalid && m_axi_awready)
            captured_addr <= m_axi_awaddr;
        if (m_axi_wvalid && m_axi_wready) begin
            captured_data <= m_axi_wdata;
            captured_seen <= 1;
        end
    end

    initial begin
        wb_en        = 0;
        wb_req       = '0;
        captured_seen = 0;
        rst_n        = 0; #20; rst_n = 1;

        check("init wb_ready", wb_ready === 1'b1);

        // Push 1 entry — verify AXI transaction completes
        push(32'hAAAA_AA80, {32{32'h1234_5678}});
        // wait for the captured handshake
        wait (captured_seen);
        @(posedge clk);
        check("AW captured addr", captured_addr === 32'hAAAA_AA80);
        check("W captured low32",
              captured_data[31:0] === 32'h1234_5678);
        check("wstrb is all ones", m_axi_wstrb === '1);
        check("wlast is 1",        m_axi_wlast === 1'b1);

        // Wait for the B response to complete
        wait (!m_axi_bvalid);
        @(posedge clk);
        check("ready after drain", wb_ready === 1'b1);

        // Fill FIFO to capacity
        $display("\n--- Filling FIFO ---");
        captured_seen = 0;
        // Hold off the AXI slave so entries accumulate
        m_axi_awready = 0;
        m_axi_wready  = 0;
        push(32'h1000_0000, {32{32'h00000001}});
        push(32'h2000_0000, {32{32'h00000002}});
        push(32'h3000_0000, {32{32'h00000003}});
        push(32'h4000_0000, {32{32'h00000004}});
        @(negedge clk);
        check("FIFO full -> wb_ready=0", wb_ready === 1'b0);

        // Drain
        m_axi_awready = 1;
        m_axi_wready  = 1;
        // Each transaction: AW handshake + W handshake + B handshake
        // Watchdog will limit total time
        repeat (200) @(posedge clk);
        check("FIFO drained -> wb_ready=1", wb_ready === 1'b1);

        if (errors == 0) $display("\n*** tb_write_buffer: ALL PASS ***");
        else             $display("\n*** tb_write_buffer: %0d FAILURES ***", errors);
        $finish;
    end

    initial begin
        #50000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
