// ============================================================================
// mini_dma_top.v (IMPROVED)
// Top-level: AXI4-Lite Slave (control) + DMA core + AXI4-Lite Master (data)
// ============================================================================

module mini_dma_top #
(
    parameter integer C_S_AXI_ADDR_WIDTH = 6,
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_M_AXI_ADDR_WIDTH = 32,
    parameter integer C_M_AXI_DATA_WIDTH = 32
)
(
    input  wire                          ACLK,
    input  wire                          ARESETN,

    // AXI4-Lite Slave from CPU (control)
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input  wire                          S_AXI_AWVALID,
    output wire                          S_AXI_AWREADY,

    input  wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input  wire                          S_AXI_WVALID,
    output wire                          S_AXI_WREADY,

    output wire [1:0]                    S_AXI_BRESP,
    output wire                          S_AXI_BVALID,
    input  wire                          S_AXI_BREADY,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input  wire                          S_AXI_ARVALID,
    output wire                          S_AXI_ARREADY,

    output wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
    output wire [1:0]                    S_AXI_RRESP,
    output wire                          S_AXI_RVALID,
    input  wire                          S_AXI_RREADY,

    // AXI4-Lite Master to memory
    output wire [C_M_AXI_ADDR_WIDTH-1:0] M_AXI_ARADDR,
    output wire                          M_AXI_ARVALID,
    input  wire                          M_AXI_ARREADY,

    input  wire [C_M_AXI_DATA_WIDTH-1:0] M_AXI_RDATA,
    input  wire [1:0]                    M_AXI_RRESP,
    input  wire                          M_AXI_RVALID,
    output wire                          M_AXI_RREADY,

    output wire [C_M_AXI_ADDR_WIDTH-1:0] M_AXI_AWADDR,
    output wire                          M_AXI_AWVALID,
    input  wire                          M_AXI_AWREADY,

    output wire [C_M_AXI_DATA_WIDTH-1:0] M_AXI_WDATA,
    output wire [3:0]                    M_AXI_WSTRB,
    output wire                          M_AXI_WVALID,
    input  wire                          M_AXI_WREADY,

    input  wire [1:0]                    M_AXI_BRESP,
    input  wire                          M_AXI_BVALID,
    output wire                          M_AXI_BREADY,

    // Interrupt output
    output wire                          irq
);

    // ---- Wires between slave & core ----
    wire [31:0] reg_control;
    wire [31:0] reg_src_addr;
    wire [31:0] reg_dst_addr;
    wire [31:0] reg_len;
    wire        start_pulse;
    wire        soft_reset;
    wire        irq_en;

    wire        status_done;
    wire        status_busy;
    wire        status_err;
    wire        status_rd_err;
    wire        status_wr_err;

    // ---- Wires between core & master ----
    wire [31:0] rd_addr;
    wire        rd_req;
    wire [31:0] rd_data;
    wire        rd_valid;

    wire [31:0] wr_addr;
    wire [31:0] wr_data;
    wire        wr_req;
    wire        wr_done;

    // ================================================================
    // AXI4-Lite Slave for registers
    // ================================================================
    dma_axi_lite_slave #(
        .C_S_AXI_ADDR_WIDTH (C_S_AXI_ADDR_WIDTH),
        .C_S_AXI_DATA_WIDTH (C_S_AXI_DATA_WIDTH)
    ) u_slave (
        .S_AXI_ACLK   (ACLK),
        .S_AXI_ARESETN(ARESETN),

        .S_AXI_AWADDR (S_AXI_AWADDR),
        .S_AXI_AWVALID(S_AXI_AWVALID),
        .S_AXI_AWREADY(S_AXI_AWREADY),

        .S_AXI_WDATA  (S_AXI_WDATA),
        .S_AXI_WSTRB  (S_AXI_WSTRB),
        .S_AXI_WVALID (S_AXI_WVALID),
        .S_AXI_WREADY (S_AXI_WREADY),

        .S_AXI_BRESP  (S_AXI_BRESP),
        .S_AXI_BVALID (S_AXI_BVALID),
        .S_AXI_BREADY (S_AXI_BREADY),

        .S_AXI_ARADDR (S_AXI_ARADDR),
        .S_AXI_ARVALID(S_AXI_ARVALID),
        .S_AXI_ARREADY(S_AXI_ARREADY),

        .S_AXI_RDATA  (S_AXI_RDATA),
        .S_AXI_RRESP  (S_AXI_RRESP),
        .S_AXI_RVALID (S_AXI_RVALID),
        .S_AXI_RREADY (S_AXI_RREADY),

        .reg_control  (reg_control),
        .reg_src_addr (reg_src_addr),
        .reg_dst_addr (reg_dst_addr),
        .reg_len      (reg_len),
        .start_pulse  (start_pulse),
        .soft_reset   (soft_reset),
        .irq_en       (irq_en),

        .status_done  (status_done),
        .status_busy  (status_busy),
        .status_err   (status_err),
        .status_rd_err(status_rd_err),
        .status_wr_err(status_wr_err),

        .irq          (irq)
    );

    // ================================================================
    // DMA Core
    // ================================================================
    dma_core u_core (
        .clk         (ACLK),
        .rstn        (ARESETN),

        .start_pulse (start_pulse),
        .soft_reset  (soft_reset),
        .src_addr    (reg_src_addr),
        .dst_addr    (reg_dst_addr),
        .len         (reg_len),

        .status_done (status_done),
        .status_busy (status_busy),
        .status_err  (status_err),
        .status_rd_err(status_rd_err),
        .status_wr_err(status_wr_err),

        .rd_addr     (rd_addr),
        .rd_req      (rd_req),
        .rd_data     (rd_data),
        .rd_valid    (rd_valid),

        .wr_addr     (wr_addr),
        .wr_data     (wr_data),
        .wr_req      (wr_req),
        .wr_done     (wr_done)
    );

    // ================================================================
    // AXI4-Lite Master wrapper
    // ================================================================
    dma_axi_lite_master #(
        .C_M_AXI_ADDR_WIDTH (C_M_AXI_ADDR_WIDTH),
        .C_M_AXI_DATA_WIDTH (C_M_AXI_DATA_WIDTH)
    ) u_master (
        .M_AXI_ACLK   (ACLK),
        .M_AXI_ARESETN(ARESETN),

        .rd_addr      (rd_addr),
        .rd_req       (rd_req),
        .rd_data      (rd_data),
        .rd_valid     (rd_valid),

        .wr_addr      (wr_addr),
        .wr_data      (wr_data),
        .wr_req       (wr_req),
        .wr_done      (wr_done),

        .M_AXI_ARADDR (M_AXI_ARADDR),
        .M_AXI_ARVALID(M_AXI_ARVALID),
        .M_AXI_ARREADY(M_AXI_ARREADY),

        .M_AXI_RDATA  (M_AXI_RDATA),
        .M_AXI_RRESP  (M_AXI_RRESP),
        .M_AXI_RVALID (M_AXI_RVALID),
        .M_AXI_RREADY (M_AXI_RREADY),

        .M_AXI_AWADDR (M_AXI_AWADDR),
        .M_AXI_AWVALID(M_AXI_AWVALID),
        .M_AXI_AWREADY(M_AXI_AWREADY),

        .M_AXI_WDATA  (M_AXI_WDATA),
        .M_AXI_WSTRB  (M_AXI_WSTRB),
        .M_AXI_WVALID (M_AXI_WVALID),
        .M_AXI_WREADY (M_AXI_WREADY),

        .M_AXI_BRESP  (M_AXI_BRESP),
        .M_AXI_BVALID (M_AXI_BVALID),
        .M_AXI_BREADY (M_AXI_BREADY)
    );

endmodule