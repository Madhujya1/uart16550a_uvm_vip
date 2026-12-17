`uvm_analysis_imp_decl(_host)
`uvm_analysis_imp_decl(_tx)
`uvm_analysis_imp_decl(_rx)

class uart_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(uart_scoreboard)

  uvm_analysis_imp_host #(uart_seq_item,    uart_scoreboard) host_imp;
  uvm_analysis_imp_tx   #(uart_serial_item, uart_scoreboard) tx_imp;
  uvm_analysis_imp_rx   #(uart_serial_item, uart_scoreboard) rx_imp;

  uart_cfg  cfg;
  bit [7:0] exp_tx_q[$];
  bit [7:0] exp_rx_q[$];

  // Register shadow model
  bit [7:0] sh_lcr, sh_scr, sh_dll = 8'h01, sh_dlm;
  bit       exp_pe, exp_fe, exp_oe;
  int       tx_pass, rx_pass, reg_pass, err_cnt;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    host_imp = new("host_imp", this);
    tx_imp   = new("tx_imp",   this);
    rx_imp   = new("rx_imp",   this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(uart_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "Scoreboard: cfg not found")
  endfunction

  function void reset_model();
    exp_tx_q.delete();
    exp_rx_q.delete();
    sh_lcr = 8'h00; sh_scr = 8'h00; sh_dll = 8'h01; sh_dlm = 8'h00;
    {exp_pe, exp_fe, exp_oe} = 3'b000;
  endfunction

  function void write_host(uart_seq_item tr);
    bit dlab = sh_lcr[7];

    if (tr.wr) begin
      case (tr.addr)
        3'h0: if (dlab) begin sh_dll = tr.din; cfg.divisor[7:0]  = tr.din; end
              else if (exp_tx_q.size() < 16) exp_tx_q.push_back(tr.din & cfg.data_mask());
        3'h1: if (dlab) begin sh_dlm = tr.din; cfg.divisor[15:8] = tr.din; end
        3'h2: begin
          if (tr.din[1]) exp_rx_q.delete();
          if (tr.din[2]) exp_tx_q.delete();
        end
        3'h3: begin sh_lcr = tr.din; cfg.set_from_lcr(tr.din); end
        3'h7: sh_scr = tr.din;
        default: ;
      endcase
    end else if (tr.rd) begin
      case (tr.addr)
        3'h0: if (dlab) check_reg("DLL", tr.dout, sh_dll);
              else begin
                if (exp_rx_q.size() == 0) begin
                  `uvm_error("SCB_RX", $sformatf("Unexpected RHR read: 0x%02h", tr.dout))
                  err_cnt++;
                end else begin
                  bit [7:0] exp = exp_rx_q.pop_front();
                  if (tr.dout === exp) rx_pass++;
                  else begin
                    `uvm_error("SCB_RX", $sformatf("RX mismatch: got=0x%02h exp=0x%02h", tr.dout, exp))
                    err_cnt++;
                  end
                end
              end
        3'h1: if (dlab) check_reg("DLM", tr.dout, sh_dlm);
        3'h3: check_reg("LCR", tr.dout, sh_lcr);
        3'h5: {exp_oe, exp_pe, exp_fe} = 3'b000; // Reading LSR clears latched errors
        3'h7: check_reg("SCR", tr.dout, sh_scr);
        default: ;
      endcase
    end
  endfunction

  function void write_tx(uart_serial_item tr);
    if (exp_tx_q.size() == 0) begin
      `uvm_error("SCB_TX", $sformatf("Unexpected TX frame: %s", tr.convert2string()))
      err_cnt++;
    end else begin
      bit [7:0] exp = exp_tx_q.pop_front();
      if (tr.data === exp && !tr.pe_err && !tr.fe_err) tx_pass++;
      else begin
        `uvm_error("SCB_TX", $sformatf("TX mismatch: got=%s exp=0x%02h", tr.convert2string(), exp))
        err_cnt++;
      end
    end
  endfunction

  function void write_rx(uart_serial_item tr);
    if (exp_rx_q.size() < 16)
      exp_rx_q.push_back(tr.data & cfg.data_mask());
    else
      exp_oe = 1'b1;

    if (tr.pe_err) exp_pe = 1'b1;
    if (tr.fe_err) exp_fe = 1'b1;
  endfunction

  function void check_reg(string rname, bit [7:0] got, bit [7:0] exp);
    if (got === exp) reg_pass++;
    else begin
      `uvm_error("SCB_REG", $sformatf("%s mismatch: got=0x%02h exp=0x%02h", rname, got, exp))
      err_cnt++;
    end
  endfunction

  function void report_phase(uvm_phase phase);
    if (exp_tx_q.size() > 0 || exp_rx_q.size() > 0) begin
      `uvm_error("SCB_LEFT", $sformatf("Unmatched items: TX=%0d RX=%0d", exp_tx_q.size(), exp_rx_q.size()))
      err_cnt++;
    end
    `uvm_info("SCB_SUM", $sformatf("TX_PASS=%0d RX_PASS=%0d REG_PASS=%0d ERRORS=%0d",
              tx_pass, rx_pass, reg_pass, err_cnt), UVM_LOW)
  endfunction
endclass