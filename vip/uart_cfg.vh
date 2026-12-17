class uart_cfg extends uvm_object;
  `uvm_object_utils(uart_cfg)

  bit [1:0]  wls          = 2'b11;  // 00:5b, 01:6b, 10:7b, 11:8b
  bit        stb          = 1'b0;   // 0:1 stop, 1:1.5/2 stop
  bit        pen          = 1'b1;   // Parity enable
  bit        eps          = 1'b1;   // 1:Even/Space, 0:Odd/Mark
  bit        stick_parity = 1'b0;
  bit [15:0] divisor      = 16'd2;

  uvm_active_passive_enum host_is_active   = UVM_ACTIVE;
  uvm_active_passive_enum serial_is_active = UVM_ACTIVE;
  bit                     has_scoreboard   = 1'b1;

  function new(string name = "uart_cfg");
    super.new(name);
  endfunction

  function int num_data_bits();
    return 5 + wls;
  endfunction

  function bit [7:0] data_mask();
    return 8'hFF >> (3 - wls);
  endfunction

  function int eff_div();
    return (divisor == 16'd0) ? 1 : int'(divisor);
  endfunction

  function bit calc_parity(bit [7:0] data);
    bit [7:0] m = data & data_mask();
    if (stick_parity)
      return eps ? 1'b0 : 1'b1;
    else
      return eps ? (^m) : ~(^m);
  endfunction

  function void set_from_lcr(bit [7:0] lcr);
    wls          = lcr[1:0];
    stb          = lcr[2];
    pen          = lcr[3];
    eps          = lcr[4];
    stick_parity = lcr[5];
  endfunction
endclass