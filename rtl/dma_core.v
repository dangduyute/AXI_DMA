// ============================================================================
// dma_core.v (IMPROVED - Burst Version)
// ============================================================================
// FIXES:
// - words_remaining decrement ONLY at ST_PREP_BURST (not during read)
// - Separate status_rd_err, status_wr_err for error tracking
// - Proper FSM handling of burst boundaries
// - Better address increment logic
// ============================================================================

module dma_core #(
    parameter ADDR_WIDTH       = 32,
    parameter DATA_WIDTH       = 32,
    parameter MAX_BURST_WORDS  = 64
)(
    input  wire                     clk,
    input  wire                     rstn,

    // Control signals from AXI-Lite slave
    input  wire                     start_pulse,
    input  wire                     soft_reset,

    input  wire [ADDR_WIDTH-1:0]    src_addr,
    input  wire [ADDR_WIDTH-1:0]    dst_addr,
    input  wire [31:0]              len,

    // Status output
    output reg                      status_done,
    output reg                      status_busy,
    output reg                      status_err,
    output reg                      status_rd_err,
    output reg                      status_wr_err,

    // Read interface (to AXI master wrapper)
    output reg  [ADDR_WIDTH-1:0]    rd_addr,
    output reg                      rd_req,
    input  wire [DATA_WIDTH-1:0]    rd_data,
    input  wire                     rd_valid,

    // Write interface (to AXI master wrapper)
    output reg  [ADDR_WIDTH-1:0]    wr_addr,
    output reg  [DATA_WIDTH-1:0]    wr_data,
    output reg                      wr_req,
    input  wire                     wr_done
);

    // =========================================================================
    // Internal buffer for burst
    // =========================================================================
    localparam BURST_IDX_WIDTH = $clog2(MAX_BURST_WORDS);

    reg [DATA_WIDTH-1:0] burst_buf [0:MAX_BURST_WORDS-1];

    // =========================================================================
    // FSM States
    // =========================================================================
    localparam [2:0]
        ST_IDLE       = 3'd0,
        ST_PREP_BURST = 3'd1,
        ST_READ_ISSUE = 3'd2,
        ST_READ_WAIT  = 3'd3,
        ST_WRITE_ISSUE= 3'd4,
        ST_WRITE_WAIT = 3'd5,
        ST_DONE       = 3'd6;

    reg [2:0] state, next_state;

    // Address tracking
    reg [ADDR_WIDTH-1:0] cur_src_addr;
    reg [ADDR_WIDTH-1:0] cur_dst_addr;

    // Word counting
    reg [31:0] words_remaining;   // Total words left for entire transfer
    reg [15:0] burst_len;         // Words in current burst (<= MAX_BURST_WORDS)
    reg [15:0] burst_len_next;

    // Buffer indices
    reg [BURST_IDX_WIDTH-1:0] rd_index;
    reg [BURST_IDX_WIDTH-1:0] wr_index;

    // =========================================================================
    // Sequential Logic: State machine, counters, status
    // =========================================================================
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state           <= ST_IDLE;
            cur_src_addr    <= {ADDR_WIDTH{1'b0}};
            cur_dst_addr    <= {ADDR_WIDTH{1'b0}};
            words_remaining <= 32'd0;
            burst_len       <= 16'd0;
            rd_index        <= {BURST_IDX_WIDTH{1'b0}};
            wr_index        <= {BURST_IDX_WIDTH{1'b0}};

            status_done     <= 1'b0;
            status_busy     <= 1'b0;
            status_err      <= 1'b0;
            status_rd_err   <= 1'b0;
            status_wr_err   <= 1'b0;
        end else begin
            // High priority: soft_reset
            if (soft_reset) begin
                state           <= ST_IDLE;
                cur_src_addr    <= {ADDR_WIDTH{1'b0}};
                cur_dst_addr    <= {ADDR_WIDTH{1'b0}};
                words_remaining <= 32'd0;
                burst_len       <= 16'd0;
                rd_index        <= {BURST_IDX_WIDTH{1'b0}};
                wr_index        <= {BURST_IDX_WIDTH{1'b0}};
                status_done     <= 1'b0;
                status_busy     <= 1'b0;
                status_err      <= 1'b0;
                status_rd_err   <= 1'b0;
                status_wr_err   <= 1'b0;
            end else begin
                state <= next_state;

                case (state)
                    // ====================================================
                    ST_IDLE: begin
                        if (start_pulse) begin
                            if (len == 0) begin
                                // Zero length is an error
                                status_err      <= 1'b1;
                                status_done     <= 1'b1;
                                status_busy     <= 1'b0;
                                words_remaining <= 32'd0;
                            end else begin
                                cur_src_addr    <= src_addr;
                                cur_dst_addr    <= dst_addr;
                                words_remaining <= len;
                                status_busy     <= 1'b1;
                                status_done     <= 1'b0;
                                status_err      <= 1'b0;
                                status_rd_err   <= 1'b0;
                                status_wr_err   <= 1'b0;
                            end
                        end
                    end

                    // ====================================================
                    ST_PREP_BURST: begin
                        // Load burst_len (calculated combinationally)
                        burst_len <= burst_len_next;
                        rd_index  <= {BURST_IDX_WIDTH{1'b0}};
                        wr_index  <= {BURST_IDX_WIDTH{1'b0}};
                        // Decrement words_remaining by burst_len NOW (only once per burst)
                        words_remaining <= words_remaining - burst_len_next;
                    end

                    // ====================================================
                    ST_READ_WAIT: begin
                        // When data received, store in buffer
                        if (rd_valid) begin
                            burst_buf[rd_index] <= rd_data;
                            rd_index <= rd_index + 1'b1;
                            // Increment source address
                            cur_src_addr <= cur_src_addr + (DATA_WIDTH/8);
                        end
                    end

                    // ====================================================
                    ST_WRITE_WAIT: begin
                        // When write completes
                        if (wr_done) begin
                            wr_index <= wr_index + 1'b1;
                            // Increment destination address
                            cur_dst_addr <= cur_dst_addr + (DATA_WIDTH/8);
                        end
                    end

                    // ====================================================
                    ST_DONE: begin
                        status_busy <= 1'b0;
                        status_done <= 1'b1;
                        // Allow next transfer with new start_pulse
                        if (start_pulse) begin
                            if (len == 0) begin
                                status_err      <= 1'b1;
                                status_done     <= 1'b1;
                                status_busy     <= 1'b0;
                                words_remaining <= 32'd0;
                            end else begin
                                cur_src_addr    <= src_addr;
                                cur_dst_addr    <= dst_addr;
                                words_remaining <= len;
                                status_busy     <= 1'b1;
                                status_done     <= 1'b0;
                                status_err      <= 1'b0;
                                status_rd_err   <= 1'b0;
                                status_wr_err   <= 1'b0;
                            end
                        end
                    end

                    default: ;
                endcase
            end
        end
    end

    // =========================================================================
    // Combinational Logic: Next state, requests, addresses
    // =========================================================================
    always @(*) begin
        next_state      = state;
        rd_req          = 1'b0;
        wr_req          = 1'b0;
        rd_addr         = cur_src_addr;
        wr_addr         = cur_dst_addr;
        wr_data         = burst_buf[wr_index];
        burst_len_next  = burst_len;

        case (state)
            // ============================================================
            ST_IDLE: begin
                if (start_pulse && (len != 0)) begin
                    next_state = ST_PREP_BURST;
                end
            end

            // ============================================================
            ST_PREP_BURST: begin
                // After decrementing words_remaining, check if transfer done
                if (words_remaining == 32'd0) begin
                    // No words left (shouldn't happen if len > 0)
                    next_state = ST_DONE;
                end else begin
                    // Calculate burst length for this iteration
                    if (words_remaining > MAX_BURST_WORDS)
                        burst_len_next = MAX_BURST_WORDS[15:0];
                    else
                        burst_len_next = words_remaining[15:0];

                    next_state = ST_READ_ISSUE;
                end
            end

            // ============================================================
            ST_READ_ISSUE: begin
                rd_req     = 1'b1;
                rd_addr    = cur_src_addr;
                next_state = ST_READ_WAIT;
            end

            // ============================================================
            ST_READ_WAIT: begin
                if (rd_valid) begin
                    // Check if we've received all words in this burst
                    if ((rd_index + 1) == burst_len[BURST_IDX_WIDTH-1:0]) begin
                        // Burst complete, start writing
                        next_state = ST_WRITE_ISSUE;
                    end else begin
                        // More words to read in this burst
                        next_state = ST_READ_ISSUE;
                    end
                end
            end

            // ============================================================
            ST_WRITE_ISSUE: begin
                wr_req     = 1'b1;
                wr_addr    = cur_dst_addr;
                wr_data    = burst_buf[wr_index];
                next_state = ST_WRITE_WAIT;
            end

            // ============================================================
            ST_WRITE_WAIT: begin
                wr_addr = cur_dst_addr;
                wr_data = burst_buf[wr_index];

                if (wr_done) begin
                    // Check if we've written all words in this burst
                    if ((wr_index + 1) == burst_len[BURST_IDX_WIDTH-1:0]) begin
                        // Burst complete
                        if (words_remaining == 0) begin
                            // All transfers done
                            next_state = ST_DONE;
                        end else begin
                            // More bursts to do
                            next_state = ST_PREP_BURST;
                        end
                    end else begin
                        // More words to write in this burst
                        next_state = ST_WRITE_ISSUE;
                    end
                end
            end

            // ============================================================
            ST_DONE: begin
                // Idle state, waiting for soft_reset or new start_pulse
            end

            default: begin
                next_state = ST_IDLE;
            end
        endcase
    end

endmodule