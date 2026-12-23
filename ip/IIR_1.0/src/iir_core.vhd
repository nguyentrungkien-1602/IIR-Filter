-- =============================================================
-- iir_core : bo loc IIR thong thap Butterworth bac 2 (1 khau biquad)
--          Fs = 10 kHz, Fc = 1 kHz, cau truc Direct Form II
--
--   w[n] = g*x[n] - a1*w[n-1] - a2*w[n-2]
--   y[n] = b0*w[n] + b1*w[n-1] + b2*w[n-2]
--
-- Kieu so (sfixW_EnF = W bit co dau, F bit le):
--   dataIn, dataOut : sfix16_En15  (gia tri = so nguyen / 32768, tu -1 den 1)
--   he so           : sfix18_En15  (so nguyen = round(he so * 32768))
--   trang thai w    : sfix24_En23
--
-- Giao tiep:
--   validIn = 1 trong 1 chu ky  -> nhan 1 mau dataIn
--   5 chu ky sau validOut = 1 trong 1 chu ky; dataOut giu gia tri
--   den ket qua tiep theo. Hai mau cach nhau toi thieu 4 chu ky.
--
-- He so lay tu matlab/iir_design.m (hoac tools/iir_model.py).
-- Thay ban cu do MATLAB sinh (xem legacy/matlab_hdl_v1).
-- =============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity iir_core is
  port (
    clk        : in  std_logic;
    reset      : in  std_logic;                        -- dong bo, muc 1
    clk_enable : in  std_logic;
    dataIn     : in  std_logic_vector(15 downto 0);    -- sfix16_En15
    validIn    : in  std_logic;
    ce_out     : out std_logic;
    dataOut    : out std_logic_vector(15 downto 0);    -- sfix16_En15
    validOut   : out std_logic
  );
end iir_core;

architecture rtl of iir_core is

  -- ---- He so (x 2^15) -----------------------------------------
  constant G  : signed(17 downto 0) := to_signed(  2210, 18);  -- g  =  0.067455
  constant B0 : signed(17 downto 0) := to_signed( 32768, 18);  -- b0 =  1
  constant B1 : signed(17 downto 0) := to_signed( 65536, 18);  -- b1 =  2
  constant B2 : signed(17 downto 0) := to_signed( 32768, 18);  -- b2 =  1
  constant A1 : signed(17 downto 0) := to_signed(-37453, 18);  -- a1 = -1.142980
  constant A2 : signed(17 downto 0) := to_signed( 13527, 18);  -- a2 =  0.412802

  -- Lam tron (cong 0.5 LSB roi dich phai) va bao hoa ve 'width' bit
  function round_sat(v : signed; shift : natural; width : natural) return signed is
    constant MINV : signed(width-1 downto 0) := shift_left(to_signed(1, width), width-1); -- 100..0
    constant MAXV : signed(width-1 downto 0) := not MINV;                                -- 011..1
    variable r    : signed(v'length downto 0);
  begin
    r := resize(v, v'length+1) + shift_left(to_signed(1, v'length+1), shift-1);
    r := shift_right(r, shift);
    if r > resize(MAXV, r'length) then
      return MAXV;
    elsif r < resize(MINV, r'length) then
      return MINV;
    else
      return resize(r, width);
    end if;
  end function;

  -- ---- Thanh ghi ----------------------------------------------
  signal x_r             : signed(15 downto 0) := (others => '0');  -- En15
  signal pG              : signed(33 downto 0) := (others => '0');  -- En30
  signal pA1, pA2        : signed(41 downto 0) := (others => '0');  -- En38
  signal pB0, pB1, pB2   : signed(41 downto 0) := (others => '0');  -- En38
  signal w0, w1, w2      : signed(23 downto 0) := (others => '0');  -- En23
  signal y_r             : signed(15 downto 0) := (others => '0');  -- En15
  signal v               : std_logic_vector(4 downto 0) := (others => '0');

  signal accW, accY      : signed(43 downto 0);                     -- En38

begin

  -- Tong nhanh hoi tiep: g*x (can ve En38) - a1*w1 - a2*w2
  accW <= shift_left(resize(pG, 44), 8) - resize(pA1, 44) - resize(pA2, 44);
  -- Tong nhanh tien: b0*w + b1*w1 + b2*w2
  accY <= resize(pB0, 44) + resize(pB1, 44) + resize(pB2, 44);

  process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        x_r <= (others => '0');
        pG  <= (others => '0'); pA1 <= (others => '0'); pA2 <= (others => '0');
        pB0 <= (others => '0'); pB1 <= (others => '0'); pB2 <= (others => '0');
        w0  <= (others => '0'); w1  <= (others => '0'); w2  <= (others => '0');
        y_r <= (others => '0');
        v   <= (others => '0');
      elsif clk_enable = '1' then
        v <= v(3 downto 0) & validIn;

        -- B0: chot mau vao
        if validIn = '1' then
          x_r <= signed(dataIn);
        end if;

        -- B1: nhan cho nhanh hoi tiep
        if v(0) = '1' then
          pG  <= G  * x_r;
          pA1 <= A1 * w1;
          pA2 <= A2 * w2;
        end if;

        -- B2: w[n] = g*x - a1*w1 - a2*w2  (En38 -> En23)
        if v(1) = '1' then
          w0 <= round_sat(accW, 15, 24);
        end if;

        -- B3: nhan cho nhanh tien, roi dich tre w0 -> w1 -> w2
        if v(2) = '1' then
          pB0 <= B0 * w0;
          pB1 <= B1 * w1;
          pB2 <= B2 * w2;
          w1  <= w0;
          w2  <= w1;
        end if;

        -- B4: y[n] (En38 -> En15), giu den mau sau
        if v(3) = '1' then
          y_r <= round_sat(accY, 23, 16);
        end if;
      end if;
    end if;
  end process;

  dataOut  <= std_logic_vector(y_r);
  validOut <= v(4);
  ce_out   <= clk_enable;

end rtl;
