`timescale 1ns/1ps

module tb_mini_dma_top;

  // ==============================================================
  // Parameters
  // ==============================================================
  localparam int C_S_AXI_ADDR_WIDTH = 6;
  localparam int C_S_AXI_DATA_WIDTH = 32;
  localparam int C_M_AXI_ADDR_WIDTH = 32;
  localparam int C_M_AXI_DATA_WIDTH = 32;

  localparam int MEM_WORDS = 2048;  // simple on-chip RAM model

  // ==============================================================
  // Clock & Reset
  // ==============================================================
  logic ACLK;
  logic ARESETN;

  // ==============================================================
  // AXI4-Lite Slave (CPU -> DMA)
  // ==============================================================
  logic [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR;
  logic                          S_AXI_AWVALID;
  logic                          S_AXI_AWREADY;

  logic [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA;
  logic [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB;
  logic                          S_AXI_WVALID;
  logic                          S_AXI_WREADY;

  logic [1:0]                    S_AXI_BRESP;
  logic                          S_AXI_BVALID;
  logic                          S_AXI_BREADY;

  logic [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR;
  logic                          S_AXI_ARVALID;
  logic                          S_AXI_ARREADY;

  logic [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA;
  logic [1:0]                    S_AXI_RRESP;
  logic                          S_AXI_RVALID;
  logic                          S_AXI_RREADY;

  // ==============================================================
  // AXI Master (DMA -> memory)
  // ==============================================================
  logic [C_M_AXI_ADDR_WIDTH-1:0] M_AXI_ARADDR;
  logic                          M_AXI_ARVALID;
  logic                          M_AXI_ARREADY;

  logic [C_M_AXI_DATA_WIDTH-1:0] M_AXI_RDATA;
  logic [1:0]                    M_AXI_RRESP;
  logic                          M_AXI_RVALID;
  logic                          M_AXI_RREADY;

  logic [C_M_AXI_ADDR_WIDTH-1:0] M_AXI_AWADDR;
  logic                          M_AXI_AWVALID;
  logic                          M_AXI_AWREADY;

  logic [C_M_AXI_DATA_WIDTH-1:0] M_AXI_WDATA;
  logic [3:0]                    M_AXI_WSTRB;
  logic                          M_AXI_WVALID;
  logic                          M_AXI_WREADY;

  logic [1:0]                    M_AXI_BRESP;
  logic                          M_AXI_BVALID;
  logic                          M_AXI_BREADY;

  // IRQ
  logic irq;

  // ==============================================================
  // Internal test variables
  // ==============================================================
  integer errors;
  logic [31:0] status;
  logic        done_seen;

  // Register address map
  localparam [C_S_AXI_ADDR_WIDTH-1:0] REG_CONTROL = 6'h00;  // 0x00
  localparam [C_S_AXI_ADDR_WIDTH-1:0] REG_SRC     = 6'h04;  // 0x04
  localparam [C_S_AXI_ADDR_WIDTH-1:0] REG_DST     = 6'h08;  // 0x08
  localparam [C_S_AXI_ADDR_WIDTH-1:0] REG_LEN     = 6'h0C;  // 0x0C
  localparam [C_S_AXI_ADDR_WIDTH-1:0] REG_STATUS  = 6'h10;  // 0x10

  // Testcases
  localparam int SRC1 = 32'h0000_0100;
  localparam int DST1 = 32'h0000_0200;
  localparam int LEN1 = 16;

  localparam int SRC2 = 32'h0000_1000;
  localparam int DST2 = 32'h0000_2000;
  localparam int LEN2 = 0;         // zero-length -> error

  localparam int SRC3 = 32'h0000_3000;
  localparam int DST3 = 32'h0000_5000;
  localparam int LEN3 = 64;        // multi-burst

  // ==============================================================
  // DUT instantiation
  // ==============================================================
  mini_dma_top #(
    .C_S_AXI_ADDR_WIDTH (C_S_AXI_ADDR_WIDTH),
    .C_S_AXI_DATA_WIDTH (C_S_AXI_DATA_WIDTH),
    .C_M_AXI_ADDR_WIDTH (C_M_AXI_ADDR_WIDTH),
    .C_M_AXI_DATA_WIDTH (C_M_AXI_DATA_WIDTH)
  ) dut (
    .ACLK         (ACLK),
    .ARESETN      (ARESETN),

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
    .M_AXI_BREADY (M_AXI_BREADY),

    .irq          (irq)
  );

  // ==============================================================
  // Clock generation: 100 MHz
  // ==============================================================
  initial begin
    ACLK = 1'b0;
    forever #5 ACLK = ~ACLK;
  end

  // ==============================================================
  // Reset
  // ==============================================================
  initial begin
    ARESETN = 1'b0;
    repeat (10) @(posedge ACLK);
    ARESETN = 1'b1;
  end

  // ==============================================================
  // Simple RAM model for AXI master
  // ==============================================================
  logic [31:0] mem [0:MEM_WORDS-1];

  initial begin
    for (int i=0; i<MEM_WORDS; i++) begin
      mem[i] = 32'hDEAD_F00D;
    end
  end

  // ---------------- M_AXI Read Channel ----------------
  typedef enum logic [1:0] {R_IDLE, R_DATA} rstate_t;
  rstate_t rstate;
  logic [31:0] rd_addr_reg;

  always_ff @(posedge ACLK or negedge ARESETN) begin
    if (!ARESETN) begin
      rstate       <= R_IDLE;
      M_AXI_ARREADY <= 1'b0;
      M_AXI_RVALID  <= 1'b0;
      M_AXI_RDATA   <= 32'd0;
      M_AXI_RRESP   <= 2'b00;
    end else begin
      case (rstate)
        R_IDLE: begin
          M_AXI_ARREADY <= 1'b0;
          M_AXI_RVALID  <= 1'b0;
          if (M_AXI_ARVALID) begin
            M_AXI_ARREADY <= 1'b1;
            rd_addr_reg   <= M_AXI_ARADDR;
            rstate        <= R_DATA;
          end
        end

        R_DATA: begin
          M_AXI_ARREADY <= 1'b0;
          M_AXI_RVALID  <= 1'b1;
          // word address (assume byte address, aligned)
          M_AXI_RDATA   <= mem[rd_addr_reg[31:2]];
          M_AXI_RRESP   <= 2'b00; // OKAY
          if (M_AXI_RVALID && M_AXI_RREADY) begin
            M_AXI_RVALID <= 1'b0;
            rstate       <= R_IDLE;
          end
        end

        default: rstate <= R_IDLE;
      endcase
    end
  end

  // ---------------- M_AXI Write Channel ----------------
  typedef enum logic [1:0] {W_IDLE, W_DATA, W_RESP} wstate_t;
  wstate_t wstate;
  logic [31:0] wr_addr_reg;
  logic [31:0] wr_data_reg;

  always_ff @(posedge ACLK or negedge ARESETN) begin
    if (!ARESETN) begin
      wstate        <= W_IDLE;
      M_AXI_AWREADY <= 1'b0;
      M_AXI_WREADY  <= 1'b0;
      M_AXI_BVALID  <= 1'b0;
      M_AXI_BRESP   <= 2'b00;
    end else begin
      case (wstate)
        W_IDLE: begin
          M_AXI_AWREADY <= 1'b0;
          M_AXI_WREADY  <= 1'b0;
          M_AXI_BVALID  <= 1'b0;
          M_AXI_BRESP   <= 2'b00;
          if (M_AXI_AWVALID) begin
            M_AXI_AWREADY <= 1'b1;
            wr_addr_reg   <= M_AXI_AWADDR;
          end
          if (M_AXI_WVALID) begin
            M_AXI_WREADY  <= 1'b1;
            wr_data_reg   <= M_AXI_WDATA;
          end
          if (M_AXI_AWVALID && M_AXI_WVALID &&
              M_AXI_AWREADY && M_AXI_WREADY) begin
            wstate <= W_DATA;
          end
        end

        W_DATA: begin
          M_AXI_AWREADY <= 1'b0;
          M_AXI_WREADY  <= 1'b0;
          mem[wr_addr_reg[31:2]] <= wr_data_reg;
          M_AXI_BVALID  <= 1'b1;
          M_AXI_BRESP   <= 2'b00; // OKAY
          wstate        <= W_RESP;
        end

        W_RESP: begin
          if (M_AXI_BVALID && M_AXI_BREADY) begin
            M_AXI_BVALID <= 1'b0;
            wstate       <= W_IDLE;
          end
        end

        default: wstate <= W_IDLE;
      endcase
    end
  end

  // ==============================================================
  // AXI-Lite CPU-like tasks
  // ==============================================================
  task automatic axi_write(
    input [C_S_AXI_ADDR_WIDTH-1:0] addr,
    input [31:0]                   data
  );
    begin
      @(posedge ACLK);
      S_AXI_AWADDR  <= addr;
      S_AXI_AWVALID <= 1'b1;
      S_AXI_WDATA   <= data;
      S_AXI_WSTRB   <= 4'hF;
      S_AXI_WVALID  <= 1'b1;
      S_AXI_BREADY  <= 1'b1;

      // Wait AW & W handshake
      wait (S_AXI_AWREADY && S_AXI_WREADY);
      @(posedge ACLK);
      S_AXI_AWVALID <= 1'b0;
      S_AXI_WVALID  <= 1'b0;

      // Wait B
      wait (S_AXI_BVALID);
      @(posedge ACLK);
      S_AXI_BREADY  <= 1'b0;
    end
  endtask

  task automatic axi_read(
    input  [C_S_AXI_ADDR_WIDTH-1:0] addr,
    output [31:0]                   data
  );
    begin
      @(posedge ACLK);
      S_AXI_ARADDR  <= addr;
      S_AXI_ARVALID <= 1'b1;
      S_AXI_RREADY  <= 1'b1;

      wait (S_AXI_ARREADY);
      @(posedge ACLK);
      S_AXI_ARVALID <= 1'b0;

      wait (S_AXI_RVALID);
      data = S_AXI_RDATA;
      @(posedge ACLK);
      S_AXI_RREADY  <= 1'b0;
    end
  endtask

  // ==============================================================
  // Main Test Sequence
  // ==============================================================
  initial begin
    // init CPU-side signals
    S_AXI_AWADDR  = '0;
    S_AXI_AWVALID = 1'b0;
    S_AXI_WDATA   = '0;
    S_AXI_WSTRB   = 4'hF;
    S_AXI_WVALID  = 1'b0;
    S_AXI_BREADY  = 1'b0;
    S_AXI_ARADDR  = '0;
    S_AXI_ARVALID = 1'b0;
    S_AXI_RREADY  = 1'b0;

    errors   = 0;
    done_seen = 0;

    // Wait reset deassert
    @(posedge ARESETN);
    repeat (10) @(posedge ACLK);

    $display("\n========================================");
    $display("[TB] Mini DMA Testbench - START");
    $display("========================================\n");

    // ----------------------------------------------------------
    // TEST 1: 16-word transfer
    // ----------------------------------------------------------
    $display("[TB] TEST 1: 16-word basic transfer");
    for (int i = 0; i < LEN1; i++) begin
      mem[(SRC1>>2) + i] = 32'h1111_0000 + i;
      mem[(DST1>>2) + i] = 32'hDEAD_BEEF;
    end

    axi_write(REG_SRC, SRC1);
    axi_write(REG_DST, DST1);
    axi_write(REG_LEN, LEN1);
    axi_write(REG_CONTROL, 32'h1);  // START

    done_seen = 0;
    repeat (2000) begin
      axi_read(REG_STATUS, status);
      if (status[0]) begin
        done_seen = 1;
        $display("[TB] TEST1 DONE, STATUS = 0x%08h", status);
        break;
      end
      @(posedge ACLK);
    end
    if (!done_seen) begin
      $display("[TB][ERROR] TEST1 timeout (no DONE)");
      errors++;
    end

    // verify
    for (int i = 0; i < LEN1; i++) begin
      if (mem[(DST1>>2)+i] !== mem[(SRC1>>2)+i]) begin
        $display("[TB][ERROR] TEST1 mismatch word %0d: src=0x%08h dst=0x%08h",
                 i, mem[(SRC1>>2)+i], mem[(DST1>>2)+i]);
        errors++;
      end
    end

    // ----------------------------------------------------------
    // TEST 2: zero-length -> expect error bit
    // ----------------------------------------------------------
    $display("\n[TB] TEST 2: zero-length transfer (expect error)");
    axi_write(REG_SRC, SRC2);
    axi_write(REG_DST, DST2);
    axi_write(REG_LEN, LEN2);
    axi_write(REG_CONTROL, 32'h1); // START

    repeat (50) @(posedge ACLK);
    axi_read(REG_STATUS, status);
    $display("[TB] TEST2 STATUS = 0x%08h", status);

    if (!status[2]) begin
      $display("[TB][ERROR] TEST2 expected ERR bit (bit2=1) but got 0");
      errors++;
    end else begin
      $display("[TB] TEST2 passed (ERR bit set)");
    end

    // ----------------------------------------------------------
    // TEST 3: 64-word multi-burst
    // ----------------------------------------------------------
    $display("\n[TB] TEST 3: 64-word transfer");
    for (int i = 0; i < LEN3; i++) begin
      mem[(SRC3>>2)+i] = 32'hAAAA_0000 + i;
      mem[(DST3>>2)+i] = 32'h1234_5678;
    end

    axi_write(REG_SRC, SRC3);
    axi_write(REG_DST, DST3);
    axi_write(REG_LEN, LEN3);
    axi_write(REG_CONTROL, 32'h1);  // START

    done_seen = 0;
    repeat (5000) begin
      axi_read(REG_STATUS, status);
      if (status[0]) begin
        done_seen = 1;
        $display("[TB] TEST3 DONE, STATUS = 0x%08h", status);
        break;
      end
      @(posedge ACLK);
    end
    if (!done_seen) begin
      $display("[TB][ERROR] TEST3 timeout (no DONE)");
      errors++;
    end

    for (int i = 0; i < LEN3; i++) begin
      if (mem[(DST3>>2)+i] !== mem[(SRC3>>2)+i]) begin
        $display("[TB][ERROR] TEST3 mismatch word %0d: src=0x%08h dst=0x%08h",
                 i, mem[(SRC3>>2)+i], mem[(DST3>>2)+i]);
        errors++;
      end
    end

    // ----------------------------------------------------------
    // SUMMARY
    // ----------------------------------------------------------
    $display("\n========================================");
    if (errors == 0)
      $display("[TB] ALL TESTS PASSED ?");
    else
      $display("[TB] TESTS FAILED, errors = %0d ?", errors);
    $display("========================================\n");

    #100;
    $finish;
  end

endmodule
