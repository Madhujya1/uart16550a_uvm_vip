typedef enum bit [2:0] { P_ZERO, P_ONES, P_ALT55, P_ALTAA, P_OTHER } uart_pat_e;

class uart_cov extends uvm_component;
  `uvm_component_utils(uart_cov)

  uvm_analysis_imp_host #(uart_seq_item,    uart_cov) host_imp;
  uvm_analysis_imp_tx   #(uart_serial_item, uart_cov) tx_imp;
  uvm_analysis_imp_rx   #(uart_serial_item, uart_cov) rx_imp;

  uart_cfg cfg;

  // Sampled fields
  bit [1:0]  s_wls;
  bit        s_stb, s_pen, s_eps, s_sp;
  bit [15:0] s_div;
  uart_pat_e s_tx_pat, s_rx_pat;
  bit [2:0]  s_addr;
  bit        s_wr, s_dlab;
  bit        s_pe, s_fe, s_oe, s_brk, s_tx_rst, s_rx_rst;
  bit [7:0]  sh_lcr;
  int        tx_burst_cnt;

  // Hit / sample counters for reporting
  int n_cfg, n_tx, n_rx, n_reg, n_err;
  int n_pe, n_fe, n_oe, n_brk, n_tx_rst, n_rx_rst, n_burst;

  covergroup cg_cfg;
    cp_wls: coverpoint s_wls {
      bins b5 = {2'b00}; bins b6 = {2'b01}; bins b7 = {2'b10}; bins b8 = {2'b11};
    }
    cp_stb: coverpoint s_stb {
      bins s1 = {1'b0}; bins s2 = {1'b1};
    }
    cp_parity: coverpoint {s_sp, s_eps, s_pen} {
      bins none  = {3'b000, 3'b010, 3'b100, 3'b110};
      bins odd   = {3'b001};
      bins even  = {3'b011};
      bins mark  = {3'b101};
      bins space = {3'b111};
    }
    cp_div: coverpoint s_div {
      bins min_d  = {16'd1};
      bins fast_d = {[16'd2:16'd4]};
      bins med_d  = {[16'd5:16'd16]};
    }
    cx_frame: cross cp_wls, cp_stb, cp_parity;
  endgroup

  covergroup cg_data;
    cp_tx: coverpoint s_tx_pat {
      bins zero   = {P_ZERO};
      bins ones   = {P_ONES};
      bins alt_55 = {P_ALT55};
      bins alt_aa = {P_ALTAA};
      bins others = default;
    }
    cp_rx: coverpoint s_rx_pat {
      bins zero   = {P_ZERO};
      bins ones   = {P_ONES};
      bins alt_55 = {P_ALT55};
      bins alt_aa = {P_ALTAA};
      bins others = default;
    }
    cp_wls_d:  coverpoint s_wls;
    cx_wls_tx: cross cp_wls_d, cp_tx;
  endgroup

  covergroup cg_reg;
    cp_addr: coverpoint s_addr { bins regs[] = {[3'h0:3'h7]}; }
    cp_wr:   coverpoint s_wr   { bins rd = {1'b0}; bins wr = {1'b1}; }
    cp_dlab: coverpoint s_dlab { bins d0 = {1'b0}; bins d1 = {1'b1}; }
    cx_reg:  cross cp_addr, cp_wr, cp_dlab {
      ignore_bins ro_wr = binsof(cp_addr) intersect {3'h5, 3'h6} && binsof(cp_wr.wr);
      ignore_bins d1_hi = binsof(cp_addr) intersect {[3'h2:3'h7]} && binsof(cp_dlab.d1);
    }
  endgroup

  covergroup cg_err_fifo;
    cp_pe:     coverpoint s_pe     { bins hit = {1'b1}; }
    cp_fe:     coverpoint s_fe     { bins hit = {1'b1}; }
    cp_oe:     coverpoint s_oe     { bins hit = {1'b1}; }
    cp_brk:    coverpoint s_brk    { bins hit = {1'b1}; }
    cp_tx_rst: coverpoint s_tx_rst { bins hit = {1'b1}; }
    cp_rx_rst: coverpoint s_rx_rst { bins hit = {1'b1}; }
    cp_burst:  coverpoint tx_burst_cnt {
      bins single  = {1};
      bins partial = {[2:15]};
      bins full    = {16};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    host_imp    = new("host_imp", this);
    tx_imp      = new("tx_imp",   this);
    rx_imp      = new("rx_imp",   this);
    cg_cfg      = new();
    cg_data     = new();
    cg_reg      = new();
    cg_err_fifo = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "Coverage: cfg not found")
  endfunction

  function uart_pat_e classify_data(bit [7:0] d);
    bit [7:0] m = cfg.data_mask();
    bit [7:0] v = d & m;
    if (v == 8'h00)       return P_ZERO;
    if (v == m)           return P_ONES;
    if (v == (8'h55 & m)) return P_ALT55;
    if (v == (8'hAA & m)) return P_ALTAA;
    return P_OTHER;
  endfunction

  function void sample_cfg();
    s_wls = cfg.wls; s_stb = cfg.stb; s_pen = cfg.pen;
    s_eps = cfg.eps; s_sp  = cfg.stick_parity; s_div = cfg.divisor;
    cg_cfg.sample();
    n_cfg++;
  endfunction

  function void write_host(uart_seq_item tr);
    s_addr = tr.addr;
    s_wr   = tr.wr;
    s_dlab = sh_lcr[7];
    cg_reg.sample();
    n_reg++;

    if (tr.wr) begin
      if (tr.addr == 3'h3) begin
        sh_lcr = tr.din;
        if (tr.din[6]) begin s_brk = 1'b1; n_brk++; cg_err_fifo.sample(); n_err++; end
      end else if (tr.addr == 3'h2) begin
        if (tr.din[1]) begin s_rx_rst = 1'b1; n_rx_rst++; end
        if (tr.din[2]) begin s_tx_rst = 1'b1; n_tx_rst++; end
        if (tr.din[1] || tr.din[2]) begin cg_err_fifo.sample(); n_err++; end
      end else if (tr.addr == 3'h0 && !sh_lcr[7]) begin
        tx_burst_cnt++;
        if (tx_burst_cnt > 16) tx_burst_cnt = 16;
        n_burst++;
        cg_err_fifo.sample();
        n_err++;
      end
    end else if (tr.rd && tr.addr == 3'h5) begin
      if (tr.dout[1]) begin s_oe = 1'b1; n_oe++; end
      if (tr.dout[2]) begin s_pe = 1'b1; n_pe++; end
      if (tr.dout[3]) begin s_fe = 1'b1; n_fe++; end
      if (tr.dout[1] || tr.dout[2] || tr.dout[3]) begin cg_err_fifo.sample(); n_err++; end
      if (tr.dout[6]) tx_burst_cnt = 0;
    end
  endfunction

  function void write_tx(uart_serial_item tr);
    sample_cfg();
    s_wls    = cfg.wls;
    s_tx_pat = classify_data(tr.data);
    cg_data.sample();
    n_tx++;
  endfunction

  function void write_rx(uart_serial_item tr);
    s_rx_pat = classify_data(tr.data);
    cg_data.sample();
    n_rx++;
  endfunction

  function void emit_line(int fd, string line);
    $display("%s", line);
    if (fd) $fdisplay(fd, "%s", line);
  endfunction

  function void emit_row(int fd, string name, int hits, real cov, real goal = 100.0);
    string st = (cov >= goal) ? "Cov" : "MISS";
    emit_line(fd, $sformatf("| %-32s | %6d | %6.2f%% | %6.2f%% | %-6s |", name, hits, cov, goal, st));
  endfunction

  function void report_phase(uvm_phase phase);
    real   c_cfg  = cg_cfg.get_inst_coverage();
    real   c_data = cg_data.get_inst_coverage();
    real   c_reg  = cg_reg.get_inst_coverage();
    real   c_err  = cg_err_fifo.get_inst_coverage();
    real   total  = (c_cfg + c_data + c_reg + c_err) / 4.0;
    int    tot_h  = n_cfg + n_tx + n_rx + n_reg + n_err;
    string sep    = "|----------------------------------|--------|---------|---------|--------|";
    string bar    = "==========================================================================";
    int    fd     = $fopen("coverage_report.txt", "w");

    if (!fd)
      `uvm_warning("COV_IO", "Could not open coverage_report.txt for writing")

    emit_line(fd, bar);
    emit_line(fd, "                 UART 16550A FUNCTIONAL COVERAGE REPORT                   ");
    emit_line(fd, bar);
    emit_line(fd, "| Covergroup / Coverpoint / Cross  |  Hits  |   Cov   |  Goal   | Status |");
    emit_line(fd, sep);
    emit_row (fd, "OVERALL VIP COVERAGE",             tot_h,    total);
    emit_line(fd, sep);
    emit_row (fd, "COVERGROUP cg_cfg",                n_cfg,    c_cfg);
    emit_row (fd, "  cp_wls (5/6/7/8-bit)",           n_cfg,    cg_cfg.cp_wls.get_inst_coverage());
    emit_row (fd, "  cp_stb (1 / 1.5-2 stop)",        n_cfg,    cg_cfg.cp_stb.get_inst_coverage());
    emit_row (fd, "  cp_parity (N/O/E/M/S)",          n_cfg,    cg_cfg.cp_parity.get_inst_coverage());
    emit_row (fd, "  cp_div (baud divisors)",         n_cfg,    cg_cfg.cp_div.get_inst_coverage());
    emit_row (fd, "  CROSS cx_frame (40 modes)",      n_cfg,    cg_cfg.cx_frame.get_inst_coverage());
    emit_line(fd, sep);
    emit_row (fd, "COVERGROUP cg_data",               n_tx+n_rx, c_data);
    emit_row (fd, "  cp_tx (TX corner patterns)",     n_tx,     cg_data.cp_tx.get_inst_coverage());
    emit_row (fd, "  cp_rx (RX corner patterns)",     n_rx,     cg_data.cp_rx.get_inst_coverage());
    emit_row (fd, "  cp_wls_d (word lengths)",        n_tx,     cg_data.cp_wls_d.get_inst_coverage());
    emit_row (fd, "  CROSS cx_wls_tx (16 bins)",      n_tx,     cg_data.cx_wls_tx.get_inst_coverage());
    emit_line(fd, sep);
    emit_row (fd, "COVERGROUP cg_reg",                n_reg,    c_reg);
    emit_row (fd, "  cp_addr (0x0..0x7)",             n_reg,    cg_reg.cp_addr.get_inst_coverage());
    emit_row (fd, "  cp_wr (RD / WR)",                n_reg,    cg_reg.cp_wr.get_inst_coverage());
    emit_row (fd, "  cp_dlab (DLAB 0 / 1)",           n_reg,    cg_reg.cp_dlab.get_inst_coverage());
    emit_row (fd, "  CROSS cx_reg",                   n_reg,    cg_reg.cx_reg.get_inst_coverage());
    emit_line(fd, sep);
    emit_row (fd, "COVERGROUP cg_err_fifo",           n_err,    c_err);
    emit_row (fd, "  cp_pe (Parity Error)",           n_pe,     cg_err_fifo.cp_pe.get_inst_coverage());
    emit_row (fd, "  cp_fe (Framing Error)",          n_fe,     cg_err_fifo.cp_fe.get_inst_coverage());
    emit_row (fd, "  cp_oe (Overrun Error)",          n_oe,     cg_err_fifo.cp_oe.get_inst_coverage());
    emit_row (fd, "  cp_brk (TX Break)",              n_brk,    cg_err_fifo.cp_brk.get_inst_coverage());
    emit_row (fd, "  cp_tx_rst (TX FIFO Flush)",      n_tx_rst, cg_err_fifo.cp_tx_rst.get_inst_coverage());
    emit_row (fd, "  cp_rx_rst (RX FIFO Flush)",      n_rx_rst, cg_err_fifo.cp_rx_rst.get_inst_coverage());
    emit_row (fd, "  cp_burst (1 / 2-15 / 16)",       n_burst,  cg_err_fifo.cp_burst.get_inst_coverage());
    emit_line(fd, bar);

    if (fd) begin
      $fclose(fd);
      `uvm_info("COV_IO", "Saved functional coverage table to coverage_report.txt", UVM_LOW)
    end
  endfunction
endclass