class uart_serial_item extends uvm_sequence_item;
  `uvm_object_utils(uart_serial_item)

  rand bit [7:0] data;
  rand bit       inject_pe;
  rand bit       inject_fe;
  rand bit       inject_glitch;

  // Observed status (filled by monitor)
  bit pe_err;
  bit fe_err;

  constraint c_clean_default {
    soft inject_pe     == 1'b0;
    soft inject_fe     == 1'b0;
    soft inject_glitch == 1'b0;
  }

  function new(string name = "uart_serial_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("data=0x%02h pe_err=%0b fe_err=%0b", data, pe_err, fe_err);
  endfunction
endclass

class uart_serial_driver extends uvm_driver #(uart_serial_item);
  `uvm_component_utils(uart_serial_driver)

  virtual uart_if vif;
  uart_cfg        cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "Serial driver: vif not found")
    if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "Serial driver: cfg not found")
  endfunction

  task run_phase(uvm_phase phase);
    uart_serial_item req;
    vif.rx <= 1'b1; // Idle high
    @(negedge vif.rst);

    forever begin
      seq_item_port.get_next_item(req);
      drive_frame(req);
      seq_item_port.item_done();
    end
  endtask

  task drive_frame(uart_serial_item tr);
    int bit_clks  = 16 * cfg.eff_div();
    int stop_clks = !cfg.stb ? bit_clks : ((cfg.wls == 2'b00) ? 24 * cfg.eff_div() : 32 * cfg.eff_div());
    bit pbit      = cfg.calc_parity(tr.data) ^ tr.inject_pe;

    if (tr.inject_glitch) begin
      vif.rx <= 1'b0;
      repeat (4 * cfg.eff_div()) @(posedge vif.clk);
      vif.rx <= 1'b1;
      repeat (bit_clks) @(posedge vif.clk);
      return;
    end

    // Start bit
    vif.rx <= 1'b0;
    repeat (bit_clks) @(posedge vif.clk);

    // Data bits (LSB first)
    for (int i = 0; i < cfg.num_data_bits(); i++) begin
      vif.rx <= tr.data[i];
      repeat (bit_clks) @(posedge vif.clk);
    end

    // Optional Parity bit
    if (cfg.pen) begin
      vif.rx <= pbit;
      repeat (bit_clks) @(posedge vif.clk);
    end

    // Stop bit (corrupted to 0 if inject_fe is set)
    vif.rx <= tr.inject_fe ? 1'b0 : 1'b1;
    repeat (stop_clks) @(posedge vif.clk);

    // Return line to idle high so DUT exits ST_WAIT_HIGH after framing error
    vif.rx <= 1'b1;
    if (tr.inject_fe) repeat (bit_clks) @(posedge vif.clk);
  endtask
endclass

class uart_serial_monitor extends uvm_monitor;
  `uvm_component_utils(uart_serial_monitor)

  virtual uart_if vif;
  uart_cfg        cfg;
  uvm_analysis_port #(uart_serial_item) ap_tx; // DUT TX pin
  uvm_analysis_port #(uart_serial_item) ap_rx; // DUT RX pin

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap_tx = new("ap_tx", this);
    ap_rx = new("ap_rx", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "Serial monitor: vif not found")
    if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "Serial monitor: cfg not found")
  endfunction

  task run_phase(uvm_phase phase);
    @(negedge vif.rst);
    fork
      sample_tx();
      sample_rx();
    join
  endtask

  task sample_tx();
    uart_serial_item tr;
    int d, nbits;
    bit pbit;
    forever begin
      @(negedge vif.tx);
      if (vif.rst) continue;
      d = cfg.eff_div();
      repeat (8 * d) @(posedge vif.clk);
      if (vif.rst || vif.tx !== 1'b0) continue; // Ignore reset/glitch

      tr       = uart_serial_item::type_id::create("tx_tr");
      tr.data  = 8'h00;
      nbits    = cfg.num_data_bits();

      for (int i = 0; i < nbits; i++) begin
        repeat (16 * d) @(posedge vif.clk);
        tr.data[i] = vif.tx;
      end
      if (cfg.pen) begin
        repeat (16 * d) @(posedge vif.clk);
        pbit      = vif.tx;
        tr.pe_err = (pbit !== cfg.calc_parity(tr.data));
      end
      repeat (16 * d) @(posedge vif.clk);
      tr.fe_err = (vif.tx !== 1'b1);

      if (!vif.rst) ap_tx.write(tr);
    end
  endtask

  task sample_rx();
    uart_serial_item tr;
    int d, nbits;
    bit pbit;
    forever begin
      @(negedge vif.rx);
      if (vif.rst) continue;
      d = cfg.eff_div();
      repeat (8 * d) @(posedge vif.clk);
      if (vif.rst || vif.rx !== 1'b0) continue; // Ignore false-start glitch

      tr       = uart_serial_item::type_id::create("rx_tr");
      tr.data  = 8'h00;
      nbits    = cfg.num_data_bits();

      for (int i = 0; i < nbits; i++) begin
        repeat (16 * d) @(posedge vif.clk);
        tr.data[i] = vif.rx;
      end
      if (cfg.pen) begin
        repeat (16 * d) @(posedge vif.clk);
        pbit      = vif.rx;
        tr.pe_err = (pbit !== cfg.calc_parity(tr.data));
      end
      repeat (16 * d) @(posedge vif.clk);
      tr.fe_err = (vif.rx !== 1'b1);

      if (!vif.rst) ap_rx.write(tr);
    end
  endtask
endclass

class uart_serial_agent extends uvm_agent;
  `uvm_component_utils(uart_serial_agent)

  uart_cfg                          cfg;
  uvm_sequencer #(uart_serial_item) seqr;
  uart_serial_driver                drv;
  uart_serial_monitor               mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "Serial agent: cfg not found")
    mon = uart_serial_monitor::type_id::create("mon", this);
    if (cfg.serial_is_active == UVM_ACTIVE) begin
      seqr = uvm_sequencer#(uart_serial_item)::type_id::create("seqr", this);
      drv  = uart_serial_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (cfg.serial_is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(seqr.seq_item_export);
  endfunction
endclass