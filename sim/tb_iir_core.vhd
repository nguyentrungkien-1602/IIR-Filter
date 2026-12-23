-- =============================================================
-- tb_iir_core : testbench cho loi iir_core (khong qua AXI)
--   Doc VEC_FILE, moi dong "x y_mong_doi" (tu tools/iir_model.py).
--   Moi mau: 1 xung validIn -> cho validOut -> so sanh dataOut.
--   Ghi "x y" ra OUT_FILE. CHECK = false: chi ghi, khong so sanh.
-- =============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_iir_core is
  generic (
    VEC_FILE : string  := "vectors.txt";
    OUT_FILE : string  := "build/out_core.txt";
    CHECK    : boolean := true
  );
end tb_iir_core;

architecture sim of tb_iir_core is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal dataIn   : std_logic_vector(15 downto 0) := (others => '0');
  signal validIn  : std_logic := '0';
  signal dataOut  : std_logic_vector(15 downto 0);
  signal validOut : std_logic;
  signal done     : boolean := false;
begin
  clk <= not clk after 5 ns when not done;      -- 100 MHz

  dut : entity work.iir_core
    port map (clk => clk, reset => reset, clk_enable => '1',
              dataIn => dataIn, validIn => validIn, ce_out => open,
              dataOut => dataOut, validOut => validOut);

  process
    file fin   : text open read_mode  is VEC_FILE;
    file fout  : text open write_mode is OUT_FILE;
    variable li, lo     : line;
    variable x, y_exp   : integer;
    variable y, lat     : integer;
    variable n, n_err   : integer := 0;
  begin
    wait for 52 ns;
    wait until rising_edge(clk);
    reset <= '0';

    while not endfile(fin) loop
      readline(fin, li);
      read(li, x);
      read(li, y_exp);

      -- 1 xung validIn dung 1 chu ky
      dataIn  <= std_logic_vector(to_signed(x, 16));
      validIn <= '1';
      wait until rising_edge(clk);
      validIn <= '0';

      -- cho validOut, dem do tre (so chu ky tu validIn den validOut)
      lat := 0;
      while validOut /= '1' loop
        wait until rising_edge(clk);
        lat := lat + 1;
        assert lat < 50 report "Khong thay validOut" severity failure;
      end loop;
      y := to_integer(signed(dataOut));

      if CHECK and y /= y_exp then
        n_err := n_err + 1;
        if n_err <= 10 then
          report "Sai o mau " & integer'image(n) & ": ra " & integer'image(y) &
                 ", mong doi " & integer'image(y_exp) severity error;
        end if;
      end if;
      write(lo, x); write(lo, string'(" ")); write(lo, y); writeline(fout, lo);
      n := n + 1;

      for i in 1 to 3 loop                       -- nghi 3 chu ky giua 2 mau
        wait until rising_edge(clk);
      end loop;
    end loop;

    report "Do tre validIn -> validOut: " & integer'image(lat) & " chu ky";
    if not CHECK then
      report "Da chay " & integer'image(n) & " mau (khong so sanh)";
    elsif n_err = 0 then
      report "PASS: " & integer'image(n) & "/" & integer'image(n) & " mau khop tung bit";
    else
      report "FAIL: " & integer'image(n_err) & " mau sai / " & integer'image(n) severity error;
    end if;
    done <= true;
    wait;
  end process;
end sim;
