LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

LIBRARY work;
USE work.base_pack.ALL;
USE work.uv202_pack.ALL;

ENTITY tb_patent_demo IS
  GENERIC (cart_file : string);
END ENTITY;

ARCHITECTURE test OF tb_patent_demo IS
  SIGNAL clk : std_logic := '0';
  SIGNAL reset_na, dl_wr : std_logic := '0';
  SIGNAL dl_addr : uv16 := x"0000";
  SIGNAL dl_data, dl_index : uv8 := x"00";
  SIGNAL ce_pix, vid_de, field, video_en : std_logic;
  SIGNAL vid_idx : std_logic_vector(4 DOWNTO 0);
  SIGNAL hpos, vid_r, vid_g, vid_b : uv8;
  SIGNAL vpos : unsigned(8 DOWNTO 0);

  TYPE glyph_t IS ARRAY (0 TO 7) OF std_logic_vector(7 DOWNTO 0);
  CONSTANT p : glyph_t := (x"78", x"44", x"44", x"78", x"40", x"40", x"40", x"00");
  CONSTANT a : glyph_t := (x"38", x"44", x"44", x"7C", x"44", x"44", x"44", x"00");
  CONSTANT t : glyph_t := (x"7C", x"10", x"10", x"10", x"10", x"10", x"10", x"00");
  CONSTANT e : glyph_t := (x"7C", x"40", x"40", x"78", x"40", x"40", x"7C", x"00");
  CONSTANT n : glyph_t := (x"44", x"64", x"64", x"54", x"4C", x"4C", x"44", x"00");
  CONSTANT d : glyph_t := (x"78", x"44", x"44", x"44", x"44", x"44", x"78", x"00");
  CONSTANT m : glyph_t := (x"44", x"6C", x"54", x"54", x"44", x"44", x"44", x"00");
  CONSTANT o : glyph_t := (x"38", x"44", x"44", x"44", x"44", x"44", x"38", x"00");
  TYPE word_t IS ARRAY (natural RANGE <>) OF glyph_t;
  CONSTANT title  : word_t := (p, a, t, e, n, t);
  CONSTANT levels : word_t := (d, e, m, o);

  TYPE position_t IS RECORD
    dx, dy, sx, sy : natural;
  END RECORD;
  TYPE script_t IS ARRAY (natural RANGE <>) OF position_t;
  -- Fast ROM: two steps each way, one field per position.
  CONSTANT frames : script_t := (
    (0, 0, 1, 1),
    (0, 0, 1, 1), (1, 0, 1, 1), (2, 0, 1, 1), (1, 0, 1, 1),
    (0, 0, 1, 1), (0, 1, 1, 1), (0, 2, 1, 1), (0, 1, 1, 1),
    (0, 0, 4, 1), (0, 0, 1, 4),
    (0, 0, 2, 2), (1, 1, 2, 2), (2, 2, 2, 2), (1, 1, 2, 2),
    (0, 0, 1, 1)
  );

  TYPE level_t IS ARRAY (0 TO 3) OF uv8;
  CONSTANT brightness : level_t := (x"A0", x"C0", x"E0", x"FF");
BEGIN
  clk <= NOT clk AFTER 5 ns;

  dut : ENTITY work.videobrain_core
    PORT MAP (
      clk => clk, reset_na => reset_na, progressive => '1',
      patent_scroll => '1', patent_zoom => '1', four_level_intensity => '1',
      kbd_matrix => (OTHERS => '0'), joy_fire => (OTHERS => '0'),
      joy_pots => (OTHERS => '0'), joy_timer_base => to_unsigned(2580, 14),
      joy_timer_step => to_unsigned(7, 7), joy_timer_curve => '0',
      audio_code => OPEN, audio_stb => OPEN, joy_enable => OPEN,
      expander_record_data => OPEN, expander_record_enable => OPEN,
      expander_playback_enable => OPEN, expander_modem_txd => OPEN,
      expander_printer_txd => OPEN,
      f8_po_a_n => OPEN, f8_po_b_n => OPEN, brclk_ena => OPEN,
      ce_pix => ce_pix, vid_idx => vid_idx, vid_r => vid_r, vid_g => vid_g,
      vid_b => vid_b, vid_de => vid_de, vid_hs => OPEN, vid_vs => OPEN,
      vid_hb => OPEN, vid_vb => OPEN, fifo_valid => OPEN, fifo_level => OPEN,
      hblank => OPEN, vblank => OPEN, burst => OPEN, csync => OPEN,
      scanline => OPEN, field => field, hpos => hpos, vpos => vpos,
      final_mod => OPEN, background => OPEN, x_zoom => OPEN,
      y_zoom => OPEN, video_en => video_en,
      dl_addr => dl_addr, dl_data => dl_data, dl_wr => dl_wr,
      dl_index => dl_index, unknown_cart_profile => x"00",
      apl_available => OPEN, apl_load_error => OPEN,
      pc0 => OPEN, pc1 => OPEN, dc0 => OPEN
    );

  PROCESS
    TYPE binary_file IS FILE OF character;
    FILE cart : binary_file OPEN read_mode IS cart_file;
    VARIABLE data : character;
    TYPE rom_t IS ARRAY (natural RANGE <>) OF uv8;
    CONSTANT boot : rom_t := (x"29", x"10", x"12"); -- JMP $1012
  BEGIN
    dl_wr <= '1';
    FOR i IN boot'RANGE LOOP
      dl_addr <= to_unsigned(i, 16);
      dl_data <= boot(i);
      WAIT UNTIL falling_edge(clk);
    END LOOP;
    dl_wr <= '0';
    WAIT UNTIL falling_edge(clk);
    dl_index <= x"02";
    dl_wr <= '1';
    FOR i IN 0 TO 2047 LOOP
      ASSERT NOT endfile(cart) REPORT "Short patent demo cartridge" SEVERITY failure;
      READ(cart, data);
      dl_addr <= to_unsigned(i, 16);
      dl_data <= to_unsigned(character'pos(data), 8);
      WAIT UNTIL falling_edge(clk);
    END LOOP;
    ASSERT endfile(cart) REPORT "Expected a 2 KB patent demo cartridge" SEVERITY failure;
    dl_wr <= '0';
    dl_index <= x"00";
    WAIT UNTIL falling_edge(clk);
    reset_na <= '1';
    WAIT;
  END PROCESS;

  PROCESS
    VARIABLE frame : natural := 0;
    VARIABLE started : boolean := false;
    VARIABLE previous_field : std_logic;
    VARIABLE x, y, column, row, letter, bit_number : integer;
    VARIABLE expected_idx : natural;
    VARIABLE expected_rgb : uv8;
  BEGIN
    WAIT UNTIL rising_edge(clk);
    ASSERT now < 45 ms
      REPORT "Patent demo timed out in field" & natural'IMAGE(frame) SEVERITY failure;
    IF video_en = '1' AND NOT started THEN
      started := true;
      previous_field := field;
    END IF;
    IF started AND previous_field /= field THEN
      IF frame = frames'HIGH THEN
        REPORT "Patent demo letters, one-dot/line scroll, zoom and four RGB levels passed";
        std.env.stop;
      END IF;
      frame := frame + 1;
      previous_field := field;
    END IF;

    IF started AND ce_pix = '1' AND vid_de = '1' THEN
      x := to_integer(hpos) - HBLANK_END - 1 - frames(frame).dx;
      y := to_integer(vpos) - frames(frame).dy;
      expected_idx := 0;
      expected_rgb := x"00";

      IF x >= 0 THEN
        column := x / frames(frame).sx;
        letter := column / 8;
        bit_number := 7 - (column MOD 8);
        IF y >= 54 AND y < 54 + 8 * frames(frame).sy AND letter < title'LENGTH THEN
          row := (y - 54) / frames(frame).sy;
          IF title(letter)(row)(bit_number) = '1' THEN
            expected_idx := 31;
            expected_rgb := brightness(3);
          END IF;
        ELSIF y >= 114 AND y < 114 + 8 * frames(frame).sy AND letter < levels'LENGTH THEN
          row := (y - 114) / frames(frame).sy;
          IF levels(letter)(row)(bit_number) = '1' THEN
            expected_idx := 7 + 8 * letter;
            expected_rgb := brightness(letter);
          END IF;
        END IF;
      END IF;

      ASSERT unsigned(vid_idx) = expected_idx AND
             vid_r = expected_rgb AND vid_g = expected_rgb AND vid_b = expected_rgb
        REPORT "Wrong demo pixel in field" & natural'IMAGE(frame) &
               " at H" & natural'IMAGE(to_integer(hpos)) & " V" & natural'IMAGE(to_integer(vpos))
        SEVERITY failure;
    END IF;
  END PROCESS;
END ARCHITECTURE;
