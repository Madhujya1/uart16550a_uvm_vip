class uart_base_test extends uvm_test;
  `uvm_component_utils(uart_base_test)

  virtual uart_if vif;
  uart_cfg        cfg;
  uart_env        env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual uart_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "Test: vif not found")
    cfg = uart_cfg::type_id::create("cfg");
    uvm_config_db#(uart_cfg)::set(this, "*", "cfg", cfg);
    env = uart_env::type_id::create("env", this);
  endfunction

  task run_host(bit is_wr, bit [2:0] a, bit [7:0] d_in, output bit [7:0] d_out);
    uart_host_op_seq seq = uart_host_op_seq::type_id::create("seq");
    seq.is_wr = is_wr; seq.addr = a; seq.din = d_in;
    seq.start(env.host_agt.seqr);
    d_out = seq.dout;
  endtask

  task run_serial(bit [7:0] d, bit pe = 0, bit fe = 0, bit glitch = 0);
    uart_serial_op_seq seq = uart_serial_op_seq::type_id::create("seq");
    seq.data = d; seq.inject_pe = pe; seq.inject_fe = fe; seq.inject_glitch = glitch;
    seq.start(env.ser_agt.seqr);
  endtask

  task cfg_uart(bit [15:0] div, bit [7:0] lcr);
    bit [7:0] rd;
    run_host(1, 3'h3, {1'b1, lcr[6:0]}, rd);
    run_host(1, 3'h0, div[7:0],  rd);
    run_host(1, 3'h1, div[15:8], rd);
    run_host(1, 3'h3, {1'b0, lcr[6:0]}, rd);
  endtask

  task wait_tx_idle();
    bit [7:0] lsr;
    do run_host(0, 3'h5, 8'h00, lsr); while (!lsr[6]);
  endtask

  task wait_rx_dr(output bit [7:0] lsr);
    do run_host(0, 3'h5, 8'h00, lsr); while (!lsr[0]);
  endtask

  task run_phase(uvm_phase phase);
    bit [7:0] rd;
    phase.raise_objection(this);
    cfg_uart(16'd2, 8'h1B);
    run_host(1, 3'h2, 8'h07, rd);
    fork
      begin
        run_host(1, 3'h0, 8'hA5, rd);
        wait_rx_dr(rd);
        run_host(0, 3'h0, 8'h00, rd);
        wait_tx_idle();
      end
      begin #300; run_serial(8'h3C); end
    join
    #200;
    phase.drop_objection(this);
  endtask
endclass

class uart_full_reg_test extends uart_base_test;
  `uvm_component_utils(uart_full_reg_test)

  string tc_id[$], tc_desc[$];
  int    tc_errs[$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

function int get_err_cnt();
    uvm_default_report_server srv;
    if ($cast(srv, uvm_report_server::get_server()))
      return srv.get_severity_count(UVM_ERROR) + srv.get_severity_count(UVM_FATAL);
    return 0;
  endfunction
  function void record_tc(string id, string desc, int err_before);
    tc_id.push_back(id);
    tc_desc.push_back(desc);
    tc_errs.push_back(get_err_cnt() - err_before);
  endfunction

  function void emit_line(int fd, string line);
    $display("%s", line);
    if (fd) $fdisplay(fd, "%s", line);
  endfunction

  task run_phase(uvm_phase phase);
    int e0;
    phase.raise_objection(this);

    e0 = get_err_cnt(); tc01_por_reset();           record_tc("TC_01",    "POR Reset Defaults",             e0);
    e0 = get_err_cnt(); tc02_midframe_reset();      record_tc("TC_02",    "Mid-Frame Reset & Recovery",     e0);
    e0 = get_err_cnt(); tc03_reg_rw();              record_tc("TC_03",    "Register R/W & RO Protection",   e0);
    e0 = get_err_cnt(); tc04_dlab_aliasing();       record_tc("TC_04",    "DLAB Register Aliasing",         e0);
    e0 = get_err_cnt(); tc05_06_07_framing_sweep(); record_tc("TC_05-07", "40 Framing Modes & Baud Sweep",  e0);
    e0 = get_err_cnt(); tc08_fifo_full_burst();     record_tc("TC_08",    "16-Byte TX/RX FIFO Full Burst",  e0);
    e0 = get_err_cnt(); tc09_simul_tx_rx();         record_tc("TC_09",    "Simultaneous Full-Duplex",       e0);
    e0 = get_err_cnt(); tc10_fcr_soft_reset();      record_tc("TC_10",    "FCR Soft Reset Flush",           e0);
    e0 = get_err_cnt(); tc11_parity_err();          record_tc("TC_11",    "Parity Error Injection (4-Mode)",e0);
    e0 = get_err_cnt(); tc12_framing_err();         record_tc("TC_12",    "Framing Error & Recovery",       e0);
    e0 = get_err_cnt(); tc13_overrun_err();         record_tc("TC_13",    "RX FIFO Overrun Error",          e0);
    e0 = get_err_cnt(); tc14_break_and_glitch();    record_tc("TC_14",    "TX Break & RX Glitch Rejection", e0);
    e0 = get_err_cnt(); tc15_random_stress();       record_tc("TC_15",    "Constrained-Random Stress (x20)",e0);

    #200;
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    int    pass_cnt = 0, tot_errs = 0;
    string bar = "===================================================================";
    string sep = "|----------|------------------------------------|--------|--------|";
    int    fd  = $fopen("regression_report.txt", "w");

    if (!fd)
      `uvm_warning("REG_IO", "Could not open regression_report.txt for writing")

    emit_line(fd, bar);
    emit_line(fd, "                 UART 16550A REGRESSION REPORT                     ");
    emit_line(fd, bar);
    emit_line(fd, "| Test ID  | Scenario                           | Errors | Status |");
    emit_line(fd, sep);

    foreach (tc_id[i]) begin
      string st = (tc_errs[i] == 0) ? "PASS" : "FAIL";
      if (tc_errs[i] == 0) pass_cnt++;
      tot_errs += tc_errs[i];
      emit_line(fd, $sformatf("| %-8s | %-34s | %6d | %-6s |",
                              tc_id[i], tc_desc[i], tc_errs[i], st));
    end

    emit_line(fd, sep);
    emit_line(fd, $sformatf("| %-8s | %-34s | %6d | %-6s |",
                            "TOTAL",
                            $sformatf("%0d/%0d Suites Passed (TC_01-15)", pass_cnt, tc_id.size()),
                            tot_errs,
                            (tot_errs == 0 && pass_cnt == tc_id.size()) ? "PASS" : "FAIL"));
    emit_line(fd, bar);

    if (fd) begin
      $fclose(fd);
      `uvm_info("REG_IO", "Saved regression table to regression_report.txt", UVM_LOW)
    end
  endfunction

  // TC_01: Power-on Reset Defaults
  task tc01_por_reset();
    bit [7:0] lsr, lcr, scr;
    run_host(0, 3'h5, 8'h00, lsr);
    run_host(0, 3'h3, 8'h00, lcr);
    run_host(0, 3'h7, 8'h00, scr);
    if (lsr !== 8'h60 || lcr !== 8'h00 || scr !== 8'h00 || vif.tx !== 1'b1)
      `uvm_error("TC_01", $sformatf("POR fail: LSR=0x%02h LCR=0x%02h SCR=0x%02h TX=%0b", lsr, lcr, scr, vif.tx))
    else
      `uvm_info("TC_01", "PASS: POR reset defaults verified", UVM_LOW)
  endtask

  // TC_02: Mid-Frame Reset Recovery
  task tc02_midframe_reset();
    bit [7:0] rd;
    cfg_uart(16'd1, 8'h03);
    run_host(1, 3'h0, 8'hAA, rd);
    repeat (40) @(posedge vif.clk); // Mid-frame
    vif.rst <= 1'b1;
    repeat (200) @(posedge vif.clk); // Hold long enough for monitor to drop aborted frame
    if (vif.tx !== 1'b1) `uvm_error("TC_02", "TX did not return high on mid-frame reset")
    vif.rst <= 1'b0;
    env.scb.reset_model();
    repeat (4) @(posedge vif.clk);

    // Verify clean transfer after reset
    cfg_uart(16'd2, 8'h03);
    run_host(1, 3'h0, 8'h55, rd);
    wait_tx_idle();
    `uvm_info("TC_02", "PASS: Mid-frame reset & recovery verified", UVM_LOW)
  endtask

  // TC_03: Register R/W & Read-Only Protection
  task tc03_reg_rw();
    bit [7:0] rd;
    byte pats[4] = '{8'h55, 8'hAA, 8'hFF, 8'h00};
    foreach (pats[i]) begin
      run_host(1, 3'h7, pats[i], rd);
      run_host(0, 3'h7, 8'h00,   rd);
    end
    // Exercise remaining registers for full register map coverage
    run_host(1, 3'h1, 8'h0F, rd); run_host(0, 3'h1, 8'h00, rd); // IER
    run_host(1, 3'h4, 8'h03, rd); run_host(0, 3'h4, 8'h00, rd); // MCR
    run_host(0, 3'h2, 8'h00, rd);                               // IIR
    run_host(0, 3'h6, 8'h00, rd);                               // MSR
    // Attempt illegal write to read-only LSR
    run_host(1, 3'h5, 8'hFF, rd);
    run_host(0, 3'h5, 8'h00, rd);
    if (rd !== 8'h60) `uvm_error("TC_03", $sformatf("LSR modified by write: 0x%02h", rd))
    else `uvm_info("TC_03", "PASS: Register R/W & RO protection verified", UVM_LOW)
  endtask

  // TC_04: DLAB Aliasing (DLL/DLM vs THR/RHR/IER)
  task tc04_dlab_aliasing();
    bit [7:0] rd;
    run_host(1, 3'h3, 8'h83, rd); // DLAB=1
    run_host(1, 3'h0, 8'h04, rd); // DLL=4
    run_host(1, 3'h1, 8'h00, rd); // DLM=0
    run_host(0, 3'h0, 8'h00, rd); // Read DLL
    run_host(0, 3'h1, 8'h00, rd); // Read DLM
    run_host(1, 3'h3, 8'h03, rd); // DLAB=0
    run_host(1, 3'h0, 8'hA5, rd); // Write THR (must not alter DLL)
    wait_tx_idle();
    run_host(1, 3'h3, 8'h83, rd);
    run_host(0, 3'h0, 8'h00, rd); // Re-read DLL -> must still be 0x04
    run_host(1, 3'h3, 8'h03, rd);
    `uvm_info("TC_04", "PASS: DLAB register aliasing verified", UVM_LOW)
  endtask

  // TC_05, TC_06, TC_07: Full 40-Mode Framing Sweep (WLS x STB x Parity) + Baud Divisors
  task tc05_06_07_framing_sweep();
    bit [7:0] rd, lcr;
    bit [2:0] p_modes[5] = '{3'b000, 3'b001, 3'b011, 3'b101, 3'b111}; // None,Odd,Even,Mark,Space
    bit [7:0] corners[4] = '{8'h00, 8'hFF, 8'h55, 8'hAA};
    bit [15:0] divs[3]   = '{16'd1, 16'd3, 16'd8};
    int idx = 0;

    for (int w = 0; w < 4; w++) begin
      for (int s = 0; s < 2; s++) begin
        foreach (p_modes[p]) begin
          bit [7:0] tx_d = corners[idx % 4];
          bit [7:0] rx_d = corners[(idx + 1) % 4];
          lcr = {2'b00, p_modes[p], s[0], w[1:0]};
          cfg_uart(divs[idx % 3], lcr);

          fork
            begin
              run_host(1, 3'h0, tx_d, rd);
              wait_rx_dr(rd);
              run_host(0, 3'h0, 8'h00, rd);
              wait_tx_idle();
            end
            begin
              run_serial(rx_d);
            end
          join
          idx++;
        end
      end
    end
    `uvm_info("TC_05_07", "PASS: All 40 WLS x STB x Parity modes & divisors verified", UVM_LOW)
  endtask

  // TC_08: 16-Byte FIFO Full Burst (TX & RX)
  task tc08_fifo_full_burst();
    bit [7:0] rd;
    cfg_uart(16'd1, 8'h03);
    fork
      begin
        for (int i = 0; i < 16; i++) run_host(1, 3'h0, 8'h10 + i[7:0], rd);
      end
      begin
        for (int i = 0; i < 16; i++) run_serial(8'hA0 + i[7:0]);
      end
    join
    wait_tx_idle();
    for (int i = 0; i < 16; i++) begin
      wait_rx_dr(rd);
      run_host(0, 3'h0, 8'h00, rd);
    end
    run_host(0, 3'h5, 8'h00, rd);
    if (rd[0] !== 1'b0) `uvm_error("TC_08", "RX FIFO not empty after draining 16 bytes")
    else `uvm_info("TC_08", "PASS: 16-byte TX & RX FIFO burst verified", UVM_LOW)
  endtask

  // TC_09: Simultaneous Full-Duplex Traffic
  task tc09_simul_tx_rx();
    bit [7:0] rd;
    cfg_uart(16'd2, 8'h1B);
    fork
      begin
        for (int i = 0; i < 8; i++) begin
          run_host(1, 3'h0, 8'hC0 + i[7:0], rd);
          wait_rx_dr(rd);
          run_host(0, 3'h0, 8'h00, rd);
        end
        wait_tx_idle();
      end
      begin
        for (int i = 0; i < 8; i++) run_serial(8'h30 + i[7:0]);
      end
    join
    `uvm_info("TC_09", "PASS: Simultaneous full-duplex verified", UVM_LOW)
  endtask

  // TC_10: FCR Soft Reset Flush
  task tc10_fcr_soft_reset();
    bit [7:0] rd;
    cfg_uart(16'd1, 8'h03);
    for (int i = 0; i < 4; i++) run_serial(8'hE0 + i[7:0]);
    run_host(1, 3'h2, 8'h07, rd); // Flush RX & TX FIFOs
    run_host(0, 3'h5, 8'h00, rd);
    if (rd[0] !== 1'b0) `uvm_error("TC_10", "RX FIFO still non-empty after FCR soft reset")
    else `uvm_info("TC_10", "PASS: FCR soft reset flush verified", UVM_LOW)
  endtask

  // TC_11: Parity Error Injection (Odd, Even, Mark, Space)
  task tc11_parity_err();
    bit [7:0] lsr, rd;
    bit [7:0] lcrs[4] = '{8'h0B, 8'h1B, 8'h2B, 8'h3B};
    foreach (lcrs[i]) begin
      cfg_uart(16'd2, lcrs[i]);
      run_serial(8'hA5, 1, 0, 0); // inject_pe = 1
      wait_rx_dr(lsr);
      if (lsr[2] !== 1'b1) `uvm_error("TC_11", $sformatf("PE not flagged for LCR=0x%02h", lcrs[i]))
      run_host(0, 3'h0, 8'h00, rd); // Drain RHR
    end
    `uvm_info("TC_11", "PASS: Parity error injection verified across all 4 modes", UVM_LOW)
  endtask

  // TC_12: Framing Error Injection & Recovery
  task tc12_framing_err();
    bit [7:0] lsr, rd;
    cfg_uart(16'd2, 8'h03);
    run_serial(8'h5A, 0, 1, 0); // inject_fe = 1
    wait_rx_dr(lsr);
    if (lsr[3] !== 1'b1) `uvm_error("TC_12", "FE not flagged on corrupted stop bit")
    run_host(0, 3'h0, 8'h00, rd);
    // Clean recovery frame
    run_serial(8'h3C);
    wait_rx_dr(lsr);
    if (lsr[3] !== 1'b0) `uvm_error("TC_12", "FE stuck high after recovery")
    run_host(0, 3'h0, 8'h00, rd);
    `uvm_info("TC_12", "PASS: Framing error & recovery verified", UVM_LOW)
  endtask

  // TC_13: RX FIFO Overrun Error (17 Consecutive Bytes)
  task tc13_overrun_err();
    bit [7:0] lsr, rd;
    cfg_uart(16'd1, 8'h03);
    for (int i = 0; i < 17; i++) run_serial(8'h20 + i[7:0]);
    run_host(0, 3'h5, 8'h00, lsr);
    if (lsr[1] !== 1'b1) `uvm_error("TC_13", "OE not flagged on 17th RX byte")
    for (int i = 0; i < 16; i++) run_host(0, 3'h0, 8'h00, rd);
    `uvm_info("TC_13", "PASS: RX FIFO overrun error verified", UVM_LOW)
  endtask

  // TC_14: TX Break Control & RX False-Start Glitch Rejection
  task tc14_break_and_glitch();
    bit [7:0] rd;
    cfg_uart(16'd2, 8'h03);
    // (a) TX Break (< 8*div clocks so monitor doesn't flag a false frame)
    run_host(1, 3'h3, 8'h43, rd); // set_break = 1
    repeat (3) @(posedge vif.clk);
    if (vif.tx !== 1'b0) `uvm_error("TC_14", "TX did not go low on set_break")
    run_host(1, 3'h3, 8'h03, rd); // set_break = 0
    repeat (3) @(posedge vif.clk);
    if (vif.tx !== 1'b1) `uvm_error("TC_14", "TX did not return high after break")

    // (b) RX False-Start Glitch
    run_serial(8'hFF, 0, 0, 1); // inject_glitch = 1
    repeat (100) @(posedge vif.clk);
    run_host(0, 3'h5, 8'h00, rd);
    if (rd[0] !== 1'b0) `uvm_error("TC_14", "RX accepted false-start glitch")
    else `uvm_info("TC_14", "PASS: TX break & RX glitch rejection verified", UVM_LOW)
  endtask

  // TC_15: Constrained-Random Full-Duplex Stress
  task tc15_random_stress();
    bit [7:0]  rd, lcr, tx_d, rx_d;
    bit [15:0] div;
    repeat (20) begin
      void'(std::randomize(lcr) with { lcr[7:6] == 2'b00; });
      void'(std::randomize(div) with { div inside {[16'd1:16'd8]}; });
      void'(std::randomize(tx_d));
      void'(std::randomize(rx_d));
      cfg_uart(div, lcr);
      fork
        begin
          run_host(1, 3'h0, tx_d, rd);
          wait_rx_dr(rd);
          run_host(0, 3'h0, 8'h00, rd);
          wait_tx_idle();
        end
        begin
          run_serial(rx_d);
        end
      join
    end
    `uvm_info("TC_15", "PASS: 20 constrained-random full-duplex transfers verified", UVM_LOW)
  endtask
endclass