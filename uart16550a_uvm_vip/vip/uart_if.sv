`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 16.12.2026 22:38:35
// Design Name: 
// Module Name: uart_if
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

interface uart_if (input logic clk);
  logic       rst;
  logic       wr;
  logic       rd;
  logic [2:0] addr;
  logic [7:0] din;
  logic [7:0] dout;
  logic       tx;
  logic       rx;
endinterface

