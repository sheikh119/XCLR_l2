import l2_cache_pkg::*;

module control (
    input  logic          clk,
    input  logic          rst_n,

    // Pipelined request from Stage 2
    input  logic          winner_req_valid,
    input  cache_req_t    winner_req,
    input  addr_split_t   addr_split,

    // From comparator
    input  logic          hit,
    input  logic [1:0]    hit_way,

    // Tag metadata for all 4 ways (from PR1)
    input  cache_meta_t   meta_w0,
    input  cache_meta_t   meta_w1,
    input  cache_meta_t   meta_w2,
    input  cache_meta_t   meta_w3,

    // Backpressure from miss-side modules
    input  logic          mshr_ready,
    input  logic          wb_ready,

    // Data RAM read result
    input  logic [1023:0] data_ram_rdata,

    // Outputs grouped as packed structs
    output data_rd_t      data_ram_rd,
    output data_wr_t      data_ram_wr,
    output tag_wr_t       tag_wr,
    output mshr_alloc_t   mshr_alloc,
    output wb_req_t       wb_req,
    output cpu_resp_t     cpu_resp,
    output logic          stall
);

    logic [2:0]    plru_mem [128];

    cache_meta_t   victim_meta;
    logic [1:0]    victim_way;
    logic [1023:0] merged_line;
    logic [2:0]    current_plru;
    logic [2:0]    updated_plru;

    logic [1:0]    plru_way_accessed;
    logic          plru_update_en;

    // Icarus workaround: extract packed-struct fields to plain logic before
    // using a variable index inside a for-loop in always_comb.
    logic [127:0]  req_strobe;
    logic [1023:0] req_data;
    assign req_strobe = winner_req.strobe;
    assign req_data   = winner_req.data;

    assign current_plru = plru_mem[addr_split.index];

    // Victim selection from PLRU tree
    always_comb begin
        if (!current_plru[2]) begin
            if (!current_plru[1])
                victim_way = 2'd0;
            else
                victim_way = 2'd1;
        end else begin
            if (!current_plru[0])
                victim_way = 2'd2;
            else
                victim_way = 2'd3;
        end
    end

    always_comb begin
        case (victim_way)
            2'd0:    victim_meta = meta_w0;
            2'd1:    victim_meta = meta_w1;
            2'd2:    victim_meta = meta_w2;
            2'd3:    victim_meta = meta_w3;
            default: victim_meta = meta_w0;
        endcase
    end

    // PLRU next-state
    always_comb begin
        updated_plru = current_plru;
        if (plru_update_en) begin
            case (plru_way_accessed)
                2'd0: begin updated_plru[2] = 1'b1; updated_plru[1] = 1'b1; end
                2'd1: begin updated_plru[2] = 1'b1; updated_plru[1] = 1'b0; end
                2'd2: begin updated_plru[2] = 1'b0; updated_plru[0] = 1'b1; end
                2'd3: begin updated_plru[2] = 1'b0; updated_plru[0] = 1'b0; end
                default: updated_plru = current_plru;
            endcase
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 128; i++)
                plru_mem[i] <= 3'b000;
        end else if (plru_update_en) begin
            plru_mem[addr_split.index] <= updated_plru;
        end
    end

    always_comb begin
        merged_line = data_ram_rdata;
        for (int i = 0; i < 128; i++) begin
            if (req_strobe[i])
                merged_line[i*8 +: 8] = req_data[i*8 +: 8];
        end
    end

    always_comb begin

        data_ram_rd       = '0;
        data_ram_wr       = '0;
        tag_wr            = '0;
        mshr_alloc        = '0;
        wb_req            = '0;
        cpu_resp          = '0;

        plru_update_en    = 1'b0;
        plru_way_accessed = 2'd0;

        stall             = 1'b0;

        if (winner_req_valid) begin

            if (winner_req.refill) begin
                data_ram_wr.en    = 1'b1;
                data_ram_wr.way   = victim_way;
                data_ram_wr.index = addr_split.index;
                data_ram_wr.data  = winner_req.data;

                tag_wr.en         = 1'b1;
                tag_wr.index      = addr_split.index;
                tag_wr.way        = victim_way;
                tag_wr.meta.tag   = addr_split.tag;
                tag_wr.meta.valid = 1'b1;
                tag_wr.meta.dirty = winner_req.write;  // dirty if the original miss was a write

                plru_update_en    = 1'b1;
                plru_way_accessed = victim_way;

                cpu_resp.valid    = ~winner_req.write; // respond to original CPU read
                cpu_resp.data     = winner_req.data;

            end else if (hit) begin

                if (!winner_req.write) begin

                    // Read line from Data RAM (combinational)
                    data_ram_rd.en    = 1'b1;
                    data_ram_rd.way   = hit_way;
                    data_ram_rd.index = addr_split.index;

                    // Forward directly to CPU
                    cpu_resp.valid = 1'b1;
                    cpu_resp.data  = data_ram_rdata;

                    plru_update_en    = 1'b1;
                    plru_way_accessed = hit_way;

                end else begin

                    // Read existing line for byte merge
                    data_ram_rd.en    = 1'b1;
                    data_ram_rd.way   = hit_way;
                    data_ram_rd.index = addr_split.index;

                    // Write merged line back
                    data_ram_wr.en    = 1'b1;
                    data_ram_wr.way   = hit_way;
                    data_ram_wr.index = addr_split.index;
                    data_ram_wr.data  = merged_line;

                    // Mark dirty in Tag RAM
                    tag_wr.en         = 1'b1;
                    tag_wr.index      = addr_split.index;
                    tag_wr.way        = hit_way;
                    tag_wr.meta.tag   = addr_split.tag;
                    tag_wr.meta.valid = 1'b1;
                    tag_wr.meta.dirty = 1'b1;

                    plru_update_en    = 1'b1;
                    plru_way_accessed = hit_way;

                    cpu_resp.valid = 1'b1;
                end

            end else begin

                // Miss — pipeline stalls until MSHR (and WB if dirty) accept
                stall = 1'b1;

                if (victim_meta.valid && victim_meta.dirty) begin
                    if (wb_ready) begin
                        // Read dirty victim line
                        data_ram_rd.en    = 1'b1;
                        data_ram_rd.way   = victim_way;
                        data_ram_rd.index = addr_split.index;

                        // Send to write buffer using VICTIM's tag
                        wb_req.en   = 1'b1;
                        wb_req.addr = {victim_meta.tag,
                                       addr_split.index,
                                       7'b0};
                        wb_req.data = data_ram_rdata;
                    end
                end

                if (mshr_ready &&
                    (!victim_meta.dirty || !victim_meta.valid || wb_ready)) begin

                    mshr_alloc.en          = 1'b1;
                    mshr_alloc.req.addr    = {addr_split.tag,
                                              addr_split.index,
                                              7'b0};
                    mshr_alloc.req.write   = winner_req.write;
                    mshr_alloc.req.data    = winner_req.write ? winner_req.data   : '0;
                    mshr_alloc.req.strobe  = winner_req.write ? winner_req.strobe : '0;

                    stall = 1'b0;
                end

            end
        end
    end

endmodule
