`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 17.12.2026 01:22:12
// Design Name: 
// Module Name: uart_sva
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

module uart_sva (
  input logic       clk,
  input logic       rst,
  input logic       wr,
  input logic       rd,
  input logic       rx,
  input logic [2:0] addr,
  input logic [7:0] din,
  input logic       tx,
  input logic [7:0] dout
);
  // 1. TX must idle high during reset
  a_rst_tx_high: assert property (@(posedge clk) rst |-> (tx === 1'b1))
    else $error("[SVA] TX not high during reset");

  // 2. No X/Z on outputs after reset
  a_no_x_tx: assert property (@(posedge clk) disable iff (rst) !$isunknown(tx))
    else $error("[SVA] X/Z detected on TX");

  a_no_x_dout: assert property (@(posedge clk) disable iff (rst) !$isunknown(dout))
    else $error("[SVA] X/Z detected on DOUT");

  // 3. Host write and read must be mutually exclusive
  a_wr_rd_mutex: assert property (@(posedge clk) disable iff (rst) !(wr && rd))
    else $error("[SVA] Simultaneous wr and rd asserted");

  // 4. TX start/break falling edge must hold low for at least 2 clocks (no 1-cycle glitch)
  a_tx_no_glitch: assert property (@(posedge clk) disable iff (rst) $fell(tx) |=> (tx === 1'b0))
    else $error("[SVA] 1-cycle low glitch detected on TX");
endmodule

