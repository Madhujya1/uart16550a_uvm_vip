
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: Madhujya
// 
// Create Date: 16.12.2026 22:37:03
// Design Name: 
// Module Name: uart_16550a
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns / 1ps
// =============================================================================
// 1. 16-Byte Synchronous FIFO with Soft Reset
// =============================================================================
module fifo_16550 #(
  parameter int DATA_W = 8,
  parameter int DEPTH  = 16
)(
  input  logic              clk,
  input  logic              rst,
  input  logic              soft_rst,
  input  logic              push,
  input  logic              pop,
  input  logic [DATA_W-1:0] din,
  output logic [DATA_W-1:0] dout,
  output logic              empty,
  output logic              full
);
  localparam int PTR_W = $clog2(DEPTH);

  logic [DATA_W-1:0] mem [0:DEPTH-1];
  logic [PTR_W-1:0]  w_ptr, r_ptr;
  logic [PTR_W:0]    count;

  wire do_push = push && !full;
  wire do_pop  = pop  && !empty;

  assign empty = (count == 0);
  assign full  = (count == DEPTH);
  assign dout  = mem[r_ptr];

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      w_ptr <= '0;
      r_ptr <= '0;
      count <= '0;
    end else if (soft_rst) begin
      w_ptr <= '0;
      r_ptr <= '0;
      count <= '0;
    end else begin
      if (do_push) begin
        mem[w_ptr] <= din;
        w_ptr      <= w_ptr + 1'b1;
      end
      if (do_pop) begin
        r_ptr <= r_ptr + 1'b1;
      end
      case ({do_push, do_pop})
        2'b10:   count <= count + 1'b1;
        2'b01:   count <= count - 1'b1;
        default: count <= count;
      endcase
    end
  end
endmodule

// =============================================================================
// 2. Baud Rate Generator (16x Oversampling Tick)
// =============================================================================
module baud_gen_16550 (
  input  logic        clk,
  input  logic        rst,
  input  logic [15:0] divisor,
  output logic        baud_tick
);
  logic [15:0] cnt;
  wire  [15:0] eff_div = (divisor == 16'd0) ? 16'd1 : divisor;

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      cnt       <= 16'd0;
      baud_tick <= 1'b0;
    end else if (cnt >= eff_div - 16'd1) begin
      cnt       <= 16'd0;
      baud_tick <= 1'b1;
    end else begin
      cnt       <= cnt + 16'd1;
      baud_tick <= 1'b0;
    end
  end
endmodule

// =============================================================================
// 3. UART 16550A Transmitter
// =============================================================================
module uart_tx_16550 (
  input  logic       clk,
  input  logic       rst,
  input  logic       baud_tick,
  input  logic [1:0] wls,
  input  logic       stb,
  input  logic       pen,
  input  logic       eps,
  input  logic       stick_parity,
  input  logic       set_break,
  input  logic       tx_fifo_empty,
  input  logic [7:0] tx_fifo_dout,
  output logic       tx_fifo_pop,
  output logic       tx_idle,
  output logic       tx
);
  typedef enum logic [2:0] {
    ST_IDLE, ST_START, ST_DATA, ST_PARITY, ST_STOP
  } state_t;

  state_t     state;
  logic [4:0] tick_cnt;
  logic [2:0] bit_cnt;
  logic [7:0] shift_reg;
  logic       parity_bit;
  logic       tx_reg;

  logic [2:0] max_bits;
  logic [4:0] stop_ticks;

  always_comb begin
    case (wls)
      2'b00:   max_bits = 3'd4; // 5 bits
      2'b01:   max_bits = 3'd5; // 6 bits
      2'b10:   max_bits = 3'd6; // 7 bits
      default: max_bits = 3'd7; // 8 bits
    endcase

    if (!stb)
      stop_ticks = 5'd15;                     // 1 stop bit (16 ticks)
    else if (wls == 2'b00)
      stop_ticks = 5'd23;                     // 1.5 stop bits (24 ticks)
    else
      stop_ticks = 5'd31;                     // 2 stop bits (32 ticks)
  end

  function automatic logic calc_parity(
    input logic [7:0] data,
    input logic [1:0] w,
    input logic       e,
    input logic       sp
  );
    logic [7:0] masked;
    case (w)
      2'b00:   masked = data & 8'h1F;
      2'b01:   masked = data & 8'h3F;
      2'b10:   masked = data & 8'h7F;
      default: masked = data;
    endcase
    if (sp)
      return e ? 1'b0 : 1'b1; // Space (0) or Mark (1)
    else
      return e ? (^masked) : ~(^masked); // Even or Odd
  endfunction

  assign tx_idle = (state == ST_IDLE);
  assign tx      = set_break ? 1'b0 : tx_reg;

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      state       <= ST_IDLE;
      tick_cnt    <= '0;
      bit_cnt     <= '0;
      shift_reg   <= '0;
      parity_bit  <= 1'b0;
      tx_reg      <= 1'b1;
      tx_fifo_pop <= 1'b0;
    end else begin
      tx_fifo_pop <= 1'b0;

      case (state)
        ST_IDLE: begin
          tx_reg <= 1'b1;
          if (!tx_fifo_empty) begin
            shift_reg   <= tx_fifo_dout;
            parity_bit  <= calc_parity(tx_fifo_dout, wls, eps, stick_parity);
            tx_fifo_pop <= 1'b1;
            tick_cnt    <= '0;
            state       <= ST_START;
          end
        end

        ST_START: begin
          tx_reg <= 1'b0;
          if (baud_tick) begin
            if (tick_cnt == 5'd15) begin
              tick_cnt <= '0;
              bit_cnt  <= '0;
              state    <= ST_DATA;
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_DATA: begin
          tx_reg <= shift_reg[0];
          if (baud_tick) begin
            if (tick_cnt == 5'd15) begin
              tick_cnt  <= '0;
              shift_reg <= {1'b0, shift_reg[7:1]};
              if (bit_cnt == max_bits) begin
                state <= pen ? ST_PARITY : ST_STOP;
              end else begin
                bit_cnt <= bit_cnt + 1'b1;
              end
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_PARITY: begin
          tx_reg <= parity_bit;
          if (baud_tick) begin
            if (tick_cnt == 5'd15) begin
              tick_cnt <= '0;
              state    <= ST_STOP;
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_STOP: begin
          tx_reg <= 1'b1;
          if (baud_tick) begin
            if (tick_cnt == stop_ticks) begin
              tick_cnt <= '0;
              state    <= ST_IDLE;
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule

// =============================================================================
// 4. UART 16550A Receiver (with Glitch Rejection & PE/FE Detection)
// =============================================================================
module uart_rx_16550 (
  input  logic       clk,
  input  logic       rst,
  input  logic       baud_tick,
  input  logic [1:0] wls,
  input  logic       pen,
  input  logic       eps,
  input  logic       stick_parity,
  input  logic       rx,
  output logic       rx_done,
  output logic [7:0] rx_data,
  output logic       pe_err,
  output logic       fe_err
);
  typedef enum logic [2:0] {
    ST_IDLE, ST_START, ST_DATA, ST_PARITY, ST_STOP, ST_WAIT_HIGH
  } state_t;

  state_t     state;
  logic [3:0] tick_cnt;
  logic [2:0] bit_cnt;
  logic [7:0] shift_reg;
  logic [2:0] max_bits;
  logic       pe_latched;

  always_comb begin
    case (wls)
      2'b00:   max_bits = 3'd4;
      2'b01:   max_bits = 3'd5;
      2'b10:   max_bits = 3'd6;
      default: max_bits = 3'd7;
    endcase
  end

  function automatic logic expected_parity(
    input logic [7:0] data,
    input logic [1:0] w,
    input logic       e,
    input logic       sp
  );
    logic [7:0] masked;
    case (w)
      2'b00:   masked = data & 8'h1F;
      2'b01:   masked = data & 8'h3F;
      2'b10:   masked = data & 8'h7F;
      default: masked = data;
    endcase
    if (sp)
      return e ? 1'b0 : 1'b1;
    else
      return e ? (^masked) : ~(^masked);
  endfunction

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      state      <= ST_IDLE;
      tick_cnt   <= '0;
      bit_cnt    <= '0;
      shift_reg  <= '0;
      rx_done    <= 1'b0;
      rx_data    <= '0;
      pe_err     <= 1'b0;
      fe_err     <= 1'b0;
      pe_latched <= 1'b0;
    end else begin
      rx_done <= 1'b0;
      pe_err  <= 1'b0;
      fe_err  <= 1'b0;

      case (state)
        ST_IDLE: begin
          if (!rx) begin
            tick_cnt <= '0;
            state    <= ST_START;
          end
        end

        ST_START: begin
          if (baud_tick) begin
            if (tick_cnt == 4'd7) begin
              if (!rx) begin
                tick_cnt   <= '0;
                bit_cnt    <= '0;
                shift_reg  <= '0;
                pe_latched <= 1'b0;
                state      <= ST_DATA;
              end else begin
                // Reject false start glitch
                state <= ST_IDLE;
              end
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_DATA: begin
          if (baud_tick) begin
            if (tick_cnt == 4'd15) begin
              tick_cnt           <= '0;
              shift_reg[bit_cnt] <= rx;
              if (bit_cnt == max_bits) begin
                state <= pen ? ST_PARITY : ST_STOP;
              end else begin
                bit_cnt <= bit_cnt + 1'b1;
              end
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_PARITY: begin
          if (baud_tick) begin
            if (tick_cnt == 4'd15) begin
              tick_cnt   <= '0;
              pe_latched <= (rx !== expected_parity(shift_reg, wls, eps, stick_parity));
              state      <= ST_STOP;
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_STOP: begin
          if (baud_tick) begin
            if (tick_cnt == 4'd15) begin
              tick_cnt <= '0;
              rx_data  <= shift_reg;
              rx_done  <= 1'b1;
              pe_err   <= pe_latched;
              fe_err   <= ~rx;
              state    <= rx ? ST_IDLE : ST_WAIT_HIGH;
            end else begin
              tick_cnt <= tick_cnt + 1'b1;
            end
          end
        end

        ST_WAIT_HIGH: begin
          if (rx)
            state <= ST_IDLE;
        end

        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule

// =============================================================================
// 5. UART 16550A Top-Level Module (all_mod)
// =============================================================================
module all_mod (
  input  logic       clk,
  input  logic       rst,
  input  logic       wr,
  input  logic       rd,
  input  logic       rx,
  input  logic [2:0] addr,
  input  logic [7:0] din,
  output logic       tx,
  output logic [7:0] dout
);
  // Registers
  logic [7:0] lcr, ier, mcr, scr, dll, dlm;
  logic       fifo_en;
  logic       tx_soft_rst, rx_soft_rst;
  logic       lsr_oe, lsr_pe, lsr_fe, lsr_bi;

  wire        dlab         = lcr[7];
  wire        set_break    = lcr[6];
  wire        stick_parity = lcr[5];
  wire        eps          = lcr[4];
  wire        pen          = lcr[3];
  wire        stb          = lcr[2];
  wire [1:0]  wls          = lcr[1:0];

  // Internal interconnect
  logic       baud_tick;
  logic       tx_fifo_push, tx_fifo_pop, tx_fifo_empty, tx_fifo_full;
  logic [7:0] tx_fifo_dout;
  logic       tx_idle;

  logic       rx_done, rx_fifo_pop, rx_fifo_empty, rx_fifo_full;
  logic [7:0] rx_data, rx_fifo_dout;
  logic       rx_pe, rx_fe;

  wire [7:0] lsr = {
    (lsr_pe | lsr_fe | lsr_bi), // [7] RX FIFO Error
    (tx_fifo_empty && tx_idle), // [6] TEMT
    tx_fifo_empty,              // [5] THRE
    lsr_bi,                     // [4] BI
    lsr_fe,                     // [3] FE
    lsr_pe,                     // [2] PE
    lsr_oe,                     // [1] OE
    ~rx_fifo_empty              // [0] DR
  };

  assign tx_fifo_push = wr && (addr == 3'h0) && !dlab;
  assign rx_fifo_pop  = rd && (addr == 3'h0) && !dlab;

  // Register Write & Read Logic
  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      lcr         <= 8'h00;
      ier         <= 8'h00;
      mcr         <= 8'h00;
      scr         <= 8'h00;
      dll         <= 8'h01;
      dlm         <= 8'h00;
      fifo_en     <= 1'b1;
      tx_soft_rst <= 1'b0;
      rx_soft_rst <= 1'b0;
      lsr_oe      <= 1'b0;
      lsr_pe      <= 1'b0;
      lsr_fe      <= 1'b0;
      lsr_bi      <= 1'b0;
      dout        <= 8'h00;
    end else begin
      // Self-clearing FIFO reset strobes
      tx_soft_rst <= 1'b0;
      rx_soft_rst <= 1'b0;

      // Latch RX errors
      if (rx_done) begin
        if (rx_fifo_full) lsr_oe <= 1'b1;
        if (rx_pe)        lsr_pe <= 1'b1;
        if (rx_fe)        lsr_fe <= 1'b1;
      end

      // Host Writes
      if (wr) begin
        case (addr)
          3'h0: if (dlab) dll <= din;
          3'h1: if (dlab) dlm <= din; else ier <= din;
          3'h2: begin
            fifo_en     <= din[0];
            rx_soft_rst <= din[1];
            tx_soft_rst <= din[2];
          end
          3'h3: lcr <= din;
          3'h4: mcr <= din;
          3'h7: scr <= din;
          default: ; // LSR (3'h5) and MSR (3'h6) are read-only
        endcase
      end

      // Host Reads
      if (rd) begin
        case (addr)
          3'h0: dout <= dlab ? dll : rx_fifo_dout;
          3'h1: dout <= dlab ? dlm : ier;
          3'h2: dout <= fifo_en ? 8'hC1 : 8'h01;
          3'h3: dout <= lcr;
          3'h4: dout <= mcr;
          3'h5: begin
            dout   <= lsr;
            lsr_oe <= 1'b0;
            lsr_pe <= 1'b0;
            lsr_fe <= 1'b0;
            lsr_bi <= 1'b0;
          end
          3'h6: dout <= 8'h00;
          3'h7: dout <= scr;
          default: dout <= 8'h00;
        endcase
      end
    end
  end

  // Submodule Instantiations
  baud_gen_16550 u_baud (
    .clk       (clk),
    .rst       (rst),
    .divisor   ({dlm, dll}),
    .baud_tick (baud_tick)
  );

  fifo_16550 u_tx_fifo (
    .clk      (clk),
    .rst      (rst),
    .soft_rst (tx_soft_rst),
    .push     (tx_fifo_push),
    .pop      (tx_fifo_pop),
    .din      (din),
    .dout     (tx_fifo_dout),
    .empty    (tx_fifo_empty),
    .full     (tx_fifo_full)
  );

  fifo_16550 u_rx_fifo (
    .clk      (clk),
    .rst      (rst),
    .soft_rst (rx_soft_rst),
    .push     (rx_done),
    .pop      (rx_fifo_pop),
    .din      (rx_data),
    .dout     (rx_fifo_dout),
    .empty    (rx_fifo_empty),
    .full     (rx_fifo_full)
  );

  uart_tx_16550 u_tx (
    .clk           (clk),
    .rst           (rst),
    .baud_tick     (baud_tick),
    .wls           (wls),
    .stb           (stb),
    .pen           (pen),
    .eps           (eps),
    .stick_parity  (stick_parity),
    .set_break     (set_break),
    .tx_fifo_empty (tx_fifo_empty),
    .tx_fifo_dout  (tx_fifo_dout),
    .tx_fifo_pop   (tx_fifo_pop),
    .tx_idle       (tx_idle),
    .tx            (tx)
  );

  uart_rx_16550 u_rx (
    .clk          (clk),
    .rst          (rst),
    .baud_tick    (baud_tick),
    .wls          (wls),
    .pen          (pen),
    .eps          (eps),
    .stick_parity (stick_parity),
    .rx           (rx),
    .rx_done      (rx_done),
    .rx_data      (rx_data),
    .pe_err       (rx_pe),
    .fe_err       (rx_fe)
  );
endmodule

