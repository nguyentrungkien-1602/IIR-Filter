-- =============================================================
-- tb_iir_axi : testbench cho ca IP IIR_v1_0 qua AXI4-Lite
--   Lam dung nhu code C: ghi 0x04 -> doi bit 0 cua 0x0C -> doc 0x08.
--   So sanh voi y_mong_doi trong vectors.txt.
-- =============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_iir_axi is
  generic (VEC_FILE : string := "vectors.txt"; N_MAX : integer := 400);
end tb_iir_axi;

architecture sim of tb_iir_axi is
  constant REG_CONTROL  : natural := 16#00#;
  constant REG_DATA_IN  : natural := 16#04#;
  constant REG_DATA_OUT : natural := 16#08#;
  constant REG_STATUS   : natural := 16#0C#;

  signal clk     : std_logic := '0';
  signal aresetn : std_logic := '0';
  signal done    : boolean := false;
  signal awaddr, araddr  : std_logic_vector(6 downto 0) := (others => '0');
  signal awvalid, awready, wvalid, wready, bvalid, bready : std_logic := '0';
  signal arvalid, arready, rvalid, rready : std_logic := '0';
  signal wdata, rdata : std_logic_vector(31 downto 0) := (others => '0');
  signal bresp, rresp : std_logic_vector(1 downto 0);
begin
  clk <= not clk after 5 ns when not done;

  dut : entity work.IIR_v1_0
    port map (
      s_axi_aclk => clk, s_axi_aresetn => aresetn,
      s_axi_awaddr => awaddr, s_axi_awprot => "000", s_axi_awvalid => awvalid, s_axi_awready => awready,
      s_axi_wdata => wdata, s_axi_wstrb => "1111", s_axi_wvalid => wvalid, s_axi_wready => wready,
      s_axi_bresp => bresp, s_axi_bvalid => bvalid, s_axi_bready => bready,
      s_axi_araddr => araddr, s_axi_arprot => "000", s_axi_arvalid => arvalid, s_axi_arready => arready,
      s_axi_rdata => rdata, s_axi_rresp => rresp, s_axi_rvalid => rvalid, s_axi_rready => rready);

  process
    file fin : text open read_mode is VEC_FILE;
    variable li : line;
    variable x, y_exp, y, polls, n, n_err : integer := 0;
    variable d : std_logic_vector(31 downto 0);

    procedure axi_write(addr : natural; data : integer) is
    begin
      awaddr <= std_logic_vector(to_unsigned(addr, 7));
      wdata  <= std_logic_vector(to_signed(data, 32));
      awvalid <= '1'; wvalid <= '1'; bready <= '1';
      wait until rising_edge(clk) and awready = '1' and wready = '1';
      awvalid <= '0'; wvalid <= '0';
      wait until rising_edge(clk) and bvalid = '1';
      bready <= '0';
    end procedure;

    procedure axi_read(addr : natural; data : out std_logic_vector(31 downto 0)) is
    begin
      araddr <= std_logic_vector(to_unsigned(addr, 7));
      arvalid <= '1'; rready <= '1';
      wait until rising_edge(clk) and arready = '1';
      arvalid <= '0';
      wait until rising_edge(clk) and rvalid = '1';
      data := rdata;
      rready <= '0';
    end procedure;
  begin
    wait for 100 ns;
    wait until rising_edge(clk);
    aresetn <= '1';

    -- reset mem bo loc: ghi 2 roi ghi 0 vao CONTROL
    axi_write(REG_CONTROL, 2);
    axi_write(REG_CONTROL, 0);
    axi_read(REG_STATUS, d);
    assert d(0) = '0' report "STATUS phai = 0 sau reset" severity error;

    while not endfile(fin) and n < N_MAX loop
      readline(fin, li); read(li, x); read(li, y_exp);

      axi_write(REG_DATA_IN, x);                    -- moi lan ghi = 1 mau
      polls := 0;
      loop                                          -- doi done
        axi_read(REG_STATUS, d);
        polls := polls + 1;
        exit when d(0) = '1';
        assert polls < 20 report "Khong thay done" severity failure;
      end loop;
      axi_read(REG_DATA_OUT, d);
      y := to_integer(signed(d));                   -- 0x08 da mo rong dau 32 bit

      if y /= y_exp then
        n_err := n_err + 1;
        if n_err <= 10 then
          report "Sai o mau " & integer'image(n) & ": ra " & integer'image(y) &
                 ", mong doi " & integer'image(y_exp) severity error;
        end if;
      end if;
      n := n + 1;
    end loop;

    -- ket qua phai giu nguyen khi doc lai, done van = 1
    axi_read(REG_DATA_OUT, d);
    assert to_integer(signed(d)) = y report "0x08 khong giu ket qua" severity error;
    axi_read(REG_STATUS, d);
    assert d(0) = '1' report "done bi xoa khi chua ghi mau moi" severity error;

    if n_err = 0 then
      report "PASS (AXI): " & integer'image(n) & "/" & integer'image(n) & " mau khop tung bit";
    else
      report "FAIL (AXI): " & integer'image(n_err) & " mau sai / " & integer'image(n) severity error;
    end if;
    done <= true;
    wait;
  end process;
end sim;
