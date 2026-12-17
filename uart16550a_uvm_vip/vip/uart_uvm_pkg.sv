`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 16.12.2026 22:39:18
// Design Name: 
// Module Name: uart_uvm_pkg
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

package uart_uvm_pkg;
  `include "uvm_macros.svh"
  import uvm_pkg::*;

  // Host Bus Transaction
  class uart_seq_item extends uvm_sequence_item;
    `uvm_object_utils(uart_seq_item)
    rand bit       wr, rd;
    rand bit [2:0] addr;
    rand bit [7:0] din;
         bit [7:0] dout;

    constraint c_wr_rd_mutex { !(wr && rd); }

    function new(string name = "uart_seq_item");
      super.new(name);
    endfunction

    function string convert2string();
      return $sformatf("wr=%0b rd=%0b addr=0x%0h din=0x%02h dout=0x%02h",
                       wr, rd, addr, din, dout);
    endfunction
  endclass

  `include "uart_cfg.vh"
  `include "uart_serial_agent.vh"
  `include "uart_scoreboard.vh"
  `include "uart_cov.vh"
  

  // Host Bus Driver, Monitor, Agent
  class uart_host_driver extends uvm_driver #(uart_seq_item);
    `uvm_component_utils(uart_host_driver)
    virtual uart_if vif;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual uart_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "Host driver: vif not found")
    endfunction

    task run_phase(uvm_phase phase);
      uart_seq_item req;
      vif.wr   <= 1'b0;
      vif.rd   <= 1'b0;
      vif.addr <= 3'h0;
      vif.din  <= 8'h00;
      @(negedge vif.rst);

      forever begin
        seq_item_port.get_next_item(req);
        @(negedge vif.clk);
        vif.addr <= req.addr;
        vif.din  <= req.din;
        vif.wr   <= req.wr;
        vif.rd   <= req.rd;
        @(posedge vif.clk);
        @(negedge vif.clk);
        vif.wr   <= 1'b0;
        vif.rd   <= 1'b0;
        if (req.rd) begin
          @(posedge vif.clk);
          #1;
          req.dout = vif.dout;
        end
        seq_item_port.item_done();
      end
    endtask
  endclass

  class uart_host_monitor extends uvm_monitor;
    `uvm_component_utils(uart_host_monitor)
    virtual uart_if vif;
    uvm_analysis_port #(uart_seq_item) ap;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual uart_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "Host monitor: vif not found")
    endfunction

    task run_phase(uvm_phase phase);
      uart_seq_item tr;
      forever begin
        @(posedge vif.clk);
        if (!vif.rst && (vif.wr || vif.rd)) begin
          tr      = uart_seq_item::type_id::create("tr");
          tr.wr   = vif.wr;
          tr.rd   = vif.rd;
          tr.addr = vif.addr;
          tr.din  = vif.din;
          if (tr.rd) begin
            @(posedge vif.clk);
            #1;
            tr.dout = vif.dout;
          end
          ap.write(tr);
        end
      end
    endtask
  endclass

  class uart_host_agent extends uvm_agent;
    `uvm_component_utils(uart_host_agent)
    uart_cfg                       cfg;
    uvm_sequencer #(uart_seq_item) seqr;
    uart_host_driver               drv;
    uart_host_monitor              mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "Host agent: cfg not found")
      mon = uart_host_monitor::type_id::create("mon", this);
      if (cfg.host_is_active == UVM_ACTIVE) begin
        seqr = uvm_sequencer#(uart_seq_item)::type_id::create("seqr", this);
        drv  = uart_host_driver::type_id::create("drv", this);
      end
    endfunction

    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if (cfg.host_is_active == UVM_ACTIVE)
        drv.seq_item_port.connect(seqr.seq_item_export);
    endfunction
  endclass

  // Environment
  class uart_env extends uvm_env;
    `uvm_component_utils(uart_env)
    uart_cfg          cfg;
    uart_host_agent   host_agt;
    uart_serial_agent ser_agt;
    uart_scoreboard   scb;
    uart_cov          cov;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "Env: cfg not found")
      host_agt = uart_host_agent::type_id::create("host_agt", this);
      ser_agt  = uart_serial_agent::type_id::create("ser_agt", this);
      cov      = uart_cov::type_id::create("cov", this);
      if (cfg.has_scoreboard)
        scb = uart_scoreboard::type_id::create("scb", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      host_agt.mon.ap.connect(cov.host_imp);
      ser_agt.mon.ap_tx.connect(cov.tx_imp);
      ser_agt.mon.ap_rx.connect(cov.rx_imp);
      if (cfg.has_scoreboard) begin
        host_agt.mon.ap.connect(scb.host_imp);
        ser_agt.mon.ap_tx.connect(scb.tx_imp);
        ser_agt.mon.ap_rx.connect(scb.rx_imp);
      end
    endfunction
  endclass

  // Concrete Reusable Single-Item Sequences
  class uart_host_op_seq extends uvm_sequence #(uart_seq_item);
    `uvm_object_utils(uart_host_op_seq)
    bit       is_wr;
    bit [2:0] addr;
    bit [7:0] din;
    bit [7:0] dout;

    function new(string name = "uart_host_op_seq");
      super.new(name);
    endfunction

    task body();
      uart_seq_item tr = uart_seq_item::type_id::create("tr");
      start_item(tr);
      tr.wr   = is_wr;
      tr.rd   = !is_wr;
      tr.addr = addr;
      tr.din  = din;
      finish_item(tr);
      dout = tr.dout;
    endtask
  endclass

  class uart_serial_op_seq extends uvm_sequence #(uart_serial_item);
    `uvm_object_utils(uart_serial_op_seq)
    bit [7:0] data;
    bit       inject_pe;
    bit       inject_fe;
    bit       inject_glitch;

    function new(string name = "uart_serial_op_seq");
      super.new(name);
    endfunction

    task body();
      uart_serial_item tr = uart_serial_item::type_id::create("tr");
      start_item(tr);
      tr.data          = data;
      tr.inject_pe     = inject_pe;
      tr.inject_fe     = inject_fe;
      tr.inject_glitch = inject_glitch;
      finish_item(tr);
    endtask
  endclass

  `include "uart_tests.vh"

endpackage