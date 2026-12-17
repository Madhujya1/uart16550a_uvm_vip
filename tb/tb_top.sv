`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 16.12.2026 22:39:47
// Design Name: 
// Module Name: tb_top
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

import uvm_pkg::*;
import uart_uvm_pkg::*;

module tb_top;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  uart_if vif (clk);

  all_mod dut (
    .clk  (clk),      .rst  (vif.rst),
    .wr   (vif.wr),   .rd   (vif.rd),
    .rx   (vif.rx),   .tx   (vif.tx),
    .addr (vif.addr), .din  (vif.din),
    .dout (vif.dout)
  );

  bind all_mod uart_sva u_sva (.*);

  initial begin
    vif.rst = 1'b1;
    repeat (5) @(posedge clk);
    vif.rst = 1'b0;
  end

  initial begin
    uvm_config_db#(virtual uart_if)::set(null, "*", "vif", vif);
    run_test("uart_full_reg_test");
  end
endmodule