// ============================================================================
// dma_axi_lite_slave.v (IMPROVED)
// AXI4-Lite Slave for Mini DMA (CONTROL/SRC/DST/LEN/STATUS + IRQ)
// - Improved: Independent AWADDR/WDATA channel handling
// - Improved: Error status flags (status_rd_err, status_wr_err)
// ============================================================================

module dma_axi_lite_slave #
(
    parameter integer C_S_AXI_ADDR_WIDTH = 6,   // enough for 0x00..0x3F
    parameter integer C_S_AXI_DATA_WIDTH = 32
)
(
    input  wire                          S_AXI_ACLK,
    input  wire                          S_AXI_ARESETN,

    // AXI4-Lite Slave Interface
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input  wire                          S_AXI_AWVALID,
    output reg                           S_AXI_AWREADY,

    input  wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input  wire                          S_AXI_WVALID,
    output reg                           S_AXI_WREADY,

    output reg  [1:0]                    S_AXI_BRESP,
    output reg                           S_AXI_BVALID,
    input  wire                          S_AXI_BREADY,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input  wire                          S_AXI_ARVALID,
    output reg                           S_AXI_ARREADY,

    output reg  [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
    output reg  [1:0]                    S_AXI_RRESP,
    output reg                           S_AXI_RVALID,
    input  wire                          S_AXI_RREADY,

    // Interface to DMA core
    output reg  [31:0]                   reg_control,
    output reg  [31:0]                   reg_src_addr,
    output reg  [31:0]                   reg_dst_addr,
    output reg  [31:0]                   reg_len,
    output reg                           start_pulse,
    output wire                          soft_reset,
    output wire                          irq_en,

    // Status from DMA core
    input  wire                          status_done,
    input  wire                          status_busy,
    input  wire                          status_err,
    input  wire                          status_rd_err,
    input  wire                          status_wr_err,

    // IRQ output
    output reg                           irq
);

    // Register map (word aligned, using ADDR[5:2])
    localparam [3:0]
        REG_CONTROL = 4'h0,  // 0x00
        REG_SRC     = 4'h1,  // 0x04
        REG_DST     = 4'h2,  // 0x08
        REG_LEN     = 4'h3,  // 0x0C
        REG_STATUS  = 4'h4;  // 0x10

    reg [31:0] reg_status;

    assign soft_reset = reg_control[1];
    assign irq_en     = reg_control[8];

    // ---- Internal signals for write path ----
    reg [C_S_AXI_ADDR_WIDTH-1:0] aw_addr;
    reg                          aw_valid;
    reg                          w_valid;

    // ---- Internal signals for read path ----
    reg [C_S_AXI_ADDR_WIDTH-1:0] ar_addr;

    // Condition for write transaction complete
    wire write_xact = aw_valid && w_valid;

    // ========================================================================
    // Write Address Channel
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            aw_addr   <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            aw_valid  <= 1'b0;
            S_AXI_AWREADY <= 1'b0;
        end else begin
            // If write transaction just completed, clear aw_valid
            if (write_xact && S_AXI_BVALID && S_AXI_BREADY) begin
                aw_valid <= 1'b0;
            end

            // If not holding address and incoming valid
            if (!aw_valid && S_AXI_AWVALID) begin
                aw_addr   <= S_AXI_AWADDR;
                aw_valid  <= 1'b1;
                S_AXI_AWREADY <= 1'b1;
            end else begin
                S_AXI_AWREADY <= 1'b0;
            end
        end
    end

    // ========================================================================
    // Write Data Channel
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            w_valid <= 1'b0;
            S_AXI_WREADY <= 1'b0;
        end else begin
            // If write transaction just completed, clear w_valid
            if (write_xact && S_AXI_BVALID && S_AXI_BREADY) begin
                w_valid <= 1'b0;
            end

            // If not holding data and incoming valid
            if (!w_valid && S_AXI_WVALID) begin
                w_valid   <= 1'b1;
                S_AXI_WREADY <= 1'b1;
            end else begin
                S_AXI_WREADY <= 1'b0;
            end
        end
    end

    // ========================================================================
    // Register Write Logic
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            reg_control    <= 32'd0;
            reg_src_addr   <= 32'd0;
            reg_dst_addr   <= 32'd0;
            reg_len        <= 32'd0;
            start_pulse    <= 1'b0;
        end else begin
            start_pulse <= 1'b0;  // default

            if (write_xact) begin
                case (aw_addr[5:2])
                    REG_CONTROL: begin
                        reg_control <= S_AXI_WDATA;
                        // Generate 1-cycle pulse when START=1
                        if (S_AXI_WDATA[0])
                            start_pulse <= 1'b1;
                    end
                    REG_SRC: begin
                        reg_src_addr <= S_AXI_WDATA;
                    end
                    REG_DST: begin
                        reg_dst_addr <= S_AXI_WDATA;
                    end
                    REG_LEN: begin
                        reg_len <= S_AXI_WDATA;
                    end
                    default: ;  // STATUS is read-only
                endcase
            end
        end
    end

    // ========================================================================
    // Status Register Update
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            reg_status <= 32'd0;
        end else begin
            // Update status bits from DMA core (combinational feedback)
            reg_status[0]  <= status_done;
            reg_status[1]  <= status_busy;
            reg_status[2]  <= status_err;
            reg_status[3]  <= status_rd_err;  // Read error
            reg_status[4]  <= status_wr_err;  // Write error
            reg_status[31:5] <= 27'd0;
        end
    end

    // ========================================================================
    // Write Response Channel
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_BVALID <= 1'b0;
            S_AXI_BRESP  <= 2'b00;
        end else begin
            if (write_xact && !S_AXI_BVALID) begin
                S_AXI_BVALID <= 1'b1;
                S_AXI_BRESP  <= 2'b00;  // OKAY
            end else if (S_AXI_BVALID && S_AXI_BREADY) begin
                S_AXI_BVALID <= 1'b0;
            end
        end
    end

    // ========================================================================
    // Read Address Channel
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            ar_addr   <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            S_AXI_ARREADY <= 1'b0;
        end else begin
            if (!S_AXI_ARREADY && S_AXI_ARVALID) begin
                ar_addr   <= S_AXI_ARADDR;
                S_AXI_ARREADY <= 1'b1;
            end else begin
                S_AXI_ARREADY <= 1'b0;
            end
        end
    end

    // ========================================================================
    // Read Data Channel
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_RVALID <= 1'b0;
            S_AXI_RRESP  <= 2'b00;
            S_AXI_RDATA  <= {C_S_AXI_DATA_WIDTH{1'b0}};
        end else begin
            if (S_AXI_ARREADY && S_AXI_ARVALID && !S_AXI_RVALID) begin
                S_AXI_RVALID <= 1'b1;
                S_AXI_RRESP  <= 2'b00;
                case (ar_addr[5:2])
                    REG_CONTROL: S_AXI_RDATA <= reg_control;
                    REG_SRC:     S_AXI_RDATA <= reg_src_addr;
                    REG_DST:     S_AXI_RDATA <= reg_dst_addr;
                    REG_LEN:     S_AXI_RDATA <= reg_len;
                    REG_STATUS:  S_AXI_RDATA <= reg_status;
                    default:     S_AXI_RDATA <= 32'hDEAD_BEEF;
                endcase
            end else if (S_AXI_RVALID && S_AXI_RREADY) begin
                S_AXI_RVALID <= 1'b0;
            end
        end
    end

    // ========================================================================
    // IRQ (level-triggered)
    // ========================================================================
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            irq <= 1'b0;
        end else begin
            irq <= status_done & irq_en;
        end
    end

endmodule