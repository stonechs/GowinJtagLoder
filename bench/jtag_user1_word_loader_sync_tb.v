`timescale 1ns/1ps
`default_nettype none
module jtag_user1_word_loader_sync_tb #(parameter USER2_SCAN_WIDTH = 33,
                                       parameter MEM_BYTES = 16384,
                                       parameter WORD_ADDR_WIDTH = 16,
                                       parameter USER1_PROTOCOL = 1,
                                       parameter USER1_SCAN_WIDTH = 33);
   localparam RAM_WORDS = MEM_BYTES / 4;
   localparam LIMIT_WORDS = RAM_WORDS < (1 << WORD_ADDR_WIDTH) ?
                            RAM_WORDS : (1 << WORD_ADDR_WIDTH);
   localparam [31:0] END_ADDR = LIMIT_WORDS * 4;
   localparam [31:0] LAST_ADDR = END_ADDR - 4;
   reg sys_clk = 1'b0;
   reg tck = 1'b0;
   reg rst = 1'b1;
   reg tdi = 1'b0;
   reg tap_tdi = 1'b0;
   reg capture_shift = 1'b0;
   reg update = 1'b0;
   reg user1 = 1'b1;
   reg user2 = 1'b0;
   wire tdo;
   reg tdo_pad = 1'b0;
   wire hold;
   wire [7:0] status;
   wire [31:0] wb_adr, wb_dat, wb_rdt;
   wire [3:0] wb_sel;
   wire wb_we, wb_cyc, wb_ack, ram_ack;
   reg ack_stall = 1'b0;
   reg wb_error = 1'b0;
   reg release_in_capture = 1'b0;
   reg expect_drop = 1'b0;
   reg forbid_request = 1'b0;
   reg [USER1_SCAN_WIDTH-1:0] held_token;
   reg [6:0] addr_reserved = 0;
   wire [31:0] held_data = USER1_PROTOCOL == 2 ? held_token[32:1] : held_token[31:0];
   reg [32:0] sampled;
   integer bit_index;
   integer cycles;
   integer commits = 0;
   integer address_shifts = 0;
   integer capture_delay_ns = 1;
   integer capture_late = 1;
   integer capture_before = 0;
   integer deassert_mode = 0;
   always @(posedge sys_clk) begin
      if (!rst && dut.ram_controller.addr_shift) begin
         if (wb_cyc || expect_drop || !dut.tck_fall_sys || !dut.user1_shifting)
            $fatal(1, "serial address shift outside idle-bus USER1 data fall");
         address_shifts <= address_shifts + 1;
      end
      if (forbid_request && wb_cyc)
         $fatal(1, "out-of-range request reached RAM at %08x", wb_adr);
      if (expect_drop && wb_cyc &&
          (!wb_we || wb_adr !== 32'h40 || wb_sel !== 4'hf || wb_dat !== held_data))
         $fatal(1, "pending write changed before ACK: addr=%08x data=%08x", wb_adr, wb_dat);
      if (expect_drop && (dut.token_valid || dut.scan_shift_user1 !== held_token))
         $fatal(1, "dropped scan modified or submitted the pending token");
      if (!rst && dut.update_sync_sys && dut.user1_shifting)
         $fatal(1, "Update overlaps USER1 SCAN_SHIFT at t=%0t: tck_rise=%b tck_fall=%b capture_shift=%b",
                $time, dut.tck_rise_sys, dut.tck_fall_sys,
                dut.capture_shift_sync_sys);
      if (!rst && dut.token_valid) begin
         if (!dut.tck_fall_sys || !dut.update_sync_sys || !dut.user1_sync_sys ||
             dut.scan_phase != dut.SCAN_COMPLETE)
            $fatal(1, "token submitted outside completed USER1 Update");
         commits <= commits + 1;
         $display("UPDATE scan=%09x t=%0t", dut.scan_shift_user1, $time);
      end
      if (!rst && (dut.ram_controller.o_overflow_set ||
                   (dut.token_valid && dut.ram_controller.wb_cycle_pending)))
         $fatal(1, "busy frame bypassed SCAN_DROP and reached the RAM controller");
      if (!rst && !status[3] && (dut.address_error_set || dut.wb_error_set))
         $fatal(1, "BUSY cleared before error publication");
   end

   // Compare each increment with an independent full-width reference.
   // Observe after NBA so a one-cycle low increment cannot hide an extra clock.
   integer rotations = 0;
   integer step;
   reg [21:0] prior_word;
   reg expected_carry;
   reg [22:0] next_address;
   always @(posedge sys_clk) begin
      if (!rst && dut.ram_controller.increment_address) begin
         prior_word = wb_adr[23:2];
         next_address = {1'b0, prior_word} + 1'b1;
         @(negedge sys_clk);
         if (USER1_PROTOCOL == 2 && WORD_ADDR_WIDTH > 5 && next_address[4:0] == 0) begin
            rotations = rotations + 1;
            expected_carry = 1'b1;
            for (step = 0; step < WORD_ADDR_WIDTH-5; step = step + 1) begin
               if (!dut.ram_controller.serial_busy || !status[3] || wb_cyc ||
                   wb_adr[6:2] !== step[4:0])
                  $fatal(1, "bad carry cycle %0d at %h", step, wb_adr);
               if (wb_adr[7] !== prior_word[5+step] ||
                   dut.ram_controller.address_valid !== !expected_carry)
                  $fatal(1, "wrong serial carry or bit at step %0d for %h", step, prior_word);
               expected_carry = expected_carry && prior_word[5+step];
               @(negedge sys_clk);
            end
         end
         if (dut.ram_controller.serial_busy ||
             dut.ram_controller.word_address !== next_address[WORD_ADDR_WIDTH-1:0] ||
             dut.ram_controller.address_valid !== !next_address[WORD_ADDR_WIDTH])
            $fatal(1, "wrong increment result, expected %h got %h",
                   next_address, dut.ram_controller.word_address);
      end
   end

   always #18.5185 sys_clk = !sys_clk; // 27 MHz
   always @(posedge tck) tap_tdi <= tdi; // GW_JTAG TDI output register.
   always @(negedge tck) tdo_pad <= tdo; // Model GW_JTAG sampling user TDO.
   initial begin
      #3;
      forever #500 tck = !tck; // 1 MHz, asynchronous phase to sys_clk
   end

   jtag_user1_word_loader_sync_ip #(.MEM_BYTES(MEM_BYTES), .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH),
      .USER1_PROTOCOL(USER1_PROTOCOL), .USER1_SCAN_WIDTH(USER1_SCAN_WIDTH),
      .USER2_SCAN_WIDTH(USER2_SCAN_WIDTH), .DEBUG_TRACE(USER2_SCAN_WIDTH == 33)) dut (
      .i_sys_clk(sys_clk), .i_rst(rst), .i_jtag_tck(tck),
      .i_jtag_tdi(tap_tdi), .i_jtag_capture_shift(capture_shift),
      .i_jtag_update(update), .i_jtag_user1(user1), .i_jtag_user2(user2),
      .o_jtag_tdo(tdo), .o_wb_adr(wb_adr), .o_wb_dat(wb_dat),
      .o_wb_sel(wb_sel), .o_wb_we(wb_we), .o_wb_cyc(wb_cyc),
      // A slave need not echo the write payload on its read port.
      .i_wb_rdt(ack_stall ? 32'h13579BDF : wb_rdt), .i_wb_ack(wb_ack), .i_wb_error(wb_error),
      .o_serv_hold(hold), .o_status(status)
   );

   assign wb_ack = ram_ack && !ack_stall;
   servant_ram #(.depth(MEM_BYTES), .memfile(""), .RESET_STRATEGY("MINI")) ram (
      .i_wb_clk(sys_clk), .i_wb_rst(rst), .i_wb_adr(wb_adr[$clog2(MEM_BYTES)-1:2]),
      .i_wb_dat(wb_dat), .i_wb_sel(wb_sel), .i_wb_we(wb_we),
      .i_wb_cyc(wb_cyc), .o_wb_rdt(wb_rdt), .o_wb_ack(ram_ack)
   );

   task scan_user1;
      input [32:0] token;
      output [32:0] tdo_word;
      integer previous_commits;
      integer expected_shifts;
      reg serial_set;
      reg [21:0] expected_address;
      reg [USER1_SCAN_WIDTH-1:0] frame, received;
      begin
         // Test vectors use the original logical opcode/address/word notation.
         frame = 0;
         if (USER1_PROTOCOL == 1) frame[32:0] = token;
         else if (!token[32]) frame[32:0] = {token[31:0], 1'b0};
         else if (token[31:24] == 1) frame[32:0] = {token[23:0], addr_reserved, 2'b11};
         else frame[32:0] = {token[23:0], token[30:24], 2'b01};
         previous_commits = commits;
         expected_shifts = address_shifts;
         serial_set = USER1_PROTOCOL == 2 && WORD_ADDR_WIDTH > 5 && frame[1:0] == 2'b11 && !expect_drop;
         @(negedge tck);
         capture_shift = 1'b0;
         update = 1'b0;
         user1 = 1'b1;
         user2 = 1'b0;
         tdi = 1'b0;
         if (capture_before != 0) capture_shift = 1'b1;
         @(posedge tck); // TAP enters Capture-DR; GW_JTAG qualifier rises after this edge.
         if (capture_before == 0 && capture_late == 0)
            #(capture_delay_ns) capture_shift = 1'b1;
         @(negedge tck);
         @(posedge tck); // Capture-DR -> Shift-DR boundary; no data bit shifts here.
         // Measured CS rises on entry to Shift-DR, before the first data edge.
         if (capture_before == 0 && capture_late != 0)
            #(capture_delay_ns) capture_shift = 1'b1;
         if (release_in_capture) begin
            #200;
            if (!status[0] || !wb_cyc) $fatal(1, "busy Capture was not rejected before ACK");
            ack_stall = 1'b0;
         end
         for (bit_index = 0; bit_index < USER1_SCAN_WIDTH; bit_index = bit_index + 1) begin
            @(negedge tck);
            tdi = frame[bit_index];
            @(posedge tck); // 主机在上升沿采 TDO；用户下降事件随后接收 TDI。
            received[bit_index] = tdo_pad;
            // The preceding TDI bit has reached the DUT. Check the actual
            // counter at every position, before Update can mask any mistake.
            if (bit_index == 0)
               expected_address = dut.ram_controller.serial_busy ?
                  next_address[21:0] : wb_adr[23:2];
            if (address_shifts != expected_shifts ||
                (!expect_drop && !dut.ram_controller.serial_busy &&
                 dut.ram_controller.word_address !== expected_address[WORD_ADDR_WIDTH-1:0]))
               $fatal(1, "address mismatch before bit %0d: expected %h got %h",
                      bit_index, expected_address, dut.ram_controller.word_address);
            if (serial_set && bit_index >= 1 && bit_index <= 10 + WORD_ADDR_WIDTH)
               expected_address[4:0] = 5'(22 - WORD_ADDR_WIDTH + bit_index);
            if (serial_set && bit_index >= 16 && bit_index <= 10 + WORD_ADDR_WIDTH) begin
               expected_address[21:5] = expected_address[21:5] >> 1;
               expected_address[WORD_ADDR_WIDTH-1] = frame[bit_index];
               expected_shifts = expected_shifts + 1;
            end
            if (bit_index == USER1_SCAN_WIDTH-1 && deassert_mode == 1) begin
               #1 capture_shift = 1'b0;
            end
         end
         if (USER1_PROTOCOL == 2 && !expect_drop &&
             (received[0] !== 1'b0 || (received >> 33) !== 0))
            $fatal(1, "invalid ver2 TDO control or padding: %h", received);
         tdo_word = USER1_PROTOCOL == 2 ? {1'b0, received[32:1]} : received[32:0];
         @(negedge tck);
         if (deassert_mode == 0) capture_shift = 1'b0;
         update = 1'b0;
         @(posedge tck); // Exit1-DR -> Update-DR
         if (address_shifts != expected_shifts ||
             (serial_set && (dut.ram_controller.word_address !== expected_address[WORD_ADDR_WIDTH-1:0] ||
                             dut.ram_controller.address_valid || wb_cyc)))
            $fatal(1, "serial address not ready or already valid before Update");
         if (deassert_mode == 2) begin
            // Deliberately invalid stimulus: hold the Shift qualifier until
            // after the Exit1-DR -> Update-DR edge. This is a fault injection,
            // not a supported GW_JTAG timing target.
            #1 capture_shift = 1'b0;
         end
         #1 update = 1'b1;
         @(posedge tck); // Update-DR -> Run-Test/Idle
         #1 update = 1'b0;
         repeat (2) @(posedge tck); // Idle/CDC settling
         $display("SCAN sent=%09x shifted=%09x tdi=%b adr=%08x rdata=%08x tdo=%09x",
                  frame, dut.scan_shift_user1, tap_tdi, wb_adr, dut.read_data,
                  tdo_word);
         if (dut.scan_phase !== dut.SCAN_IDLE)
            $fatal(1, "USER1 frame did not return idle");
         if (serial_set && dut.ram_controller.word_address !== frame[11 +: WORD_ADDR_WIDTH])
            $fatal(1, "SET_ADDR failed to commit the low five bits at Update");
         if (commits != previous_commits + (expect_drop ? 0 : 1))
            $fatal(1, "unexpected USER1 commit count for %09x", token);
         if (expect_drop) begin
            if (dut.scan_shift_user1 !== held_token)
               $fatal(1, "busy scan changed held token: expected %09x got %09x", held_token, dut.scan_shift_user1);
         end else if (!((token[32] && token[31:24] == 8'h03) ||
                        (!token[32] && dut.read_mode)) &&
                      dut.scan_shift_user1 !== frame)
            $fatal(1, "Update scan buffer mismatch: sent %h got %h", frame, dut.scan_shift_user1);
      end
   endtask

   task wait_idle;
      begin
         cycles = 0;
         while (status[3] && cycles < 100) begin
            @(posedge sys_clk);
            cycles = cycles + 1;
         end
         if (status[3]) $fatal(1, "sync loader BUSY did not clear");
      end
   endtask

   task capture_user2;
      input release_ack;
      input early_cs;
      output [32:0] captured;
      integer sample_index;
      reg [32:0] expected;
      begin
         @(negedge tck);
         update = 1'b0;
         user1 = 1'b0;
         user2 = 1'b1;
         capture_shift = 1'b0;
         tdi = 1'b0;
         captured = 33'd0;
         @(posedge tck); // Capture-DR
         if (early_cs) begin
            // Force CS and the entry rise into different 27 MHz samples.
            @(negedge tck);
            #460 capture_shift = 1'b1;
            @(posedge tck); // Enter Shift-DR, still presenting bit zero.
         end else begin
            @(posedge tck); // Shift-DR
            #(capture_delay_ns) capture_shift = 1'b1;
         end
         expected = USER2_SCAN_WIDTH == 33 ?
                    {dut.scan_shift_user1[32:8], status} : {25'd0, status};
         if (early_cs) begin
            #150;
            if (tdo !== expected[0])
               $fatal(1, "USER2 shifted before first fall: expected bit0=%b got %b", expected[0], tdo);
            if (release_ack) begin
               ack_stall = 1'b0;
               #250;
               if (status[3]) $fatal(1, "ACK did not clear BUSY before first fall");
            end
         end
         for (sample_index = 0; sample_index < USER2_SCAN_WIDTH; sample_index = sample_index + 1) begin
            @(negedge tck);
            // Finish the pending write before BUSY shifts out. The current
            // scan must still return the status captured at frame start.
            if (release_ack && !early_cs && sample_index == 0) ack_stall = 1'b0;
            @(posedge tck);
            captured[sample_index] = tdo_pad;
         end
         #1 capture_shift = 1'b0;
         if (captured !== expected)
            $fatal(1, "USER2 serial mismatch: expected %09x got %09x", expected, captured);
         if (release_ack && (!captured[3] || status[3]))
            $fatal(1, "USER2 BUSY snapshot test did not cross RAM ACK");
         @(posedge tck); // Update-DR
         #1 update = 1'b1;
         @(posedge tck); // Idle
         #1 update = 1'b0;
         $display("USER2_SERIAL captured=%09x live=%02x", captured, status);
      end
   endtask

   initial begin
      if (!$value$plusargs("capture_delay_ns=%d", capture_delay_ns)) begin end
      if (!$value$plusargs("capture_late=%d", capture_late)) begin end
      if (!$value$plusargs("capture_before=%d", capture_before)) begin end
      if (!$value$plusargs("deassert_mode=%d", deassert_mode)) begin end
      repeat (8) @(posedge sys_clk);
      rst = 1'b0;
      repeat (8) @(posedge sys_clk);
      ram.mem[0] = 32'hA55AC33C;
      ram.mem[1] = 32'h12345678;

      scan_user1({1'b1, 8'h04, 24'd0}, sampled); // HOLD
      wait_idle();
      if (!hold) $fatal(1, "HOLD command not received");
      if (USER2_SCAN_WIDTH == 33 && !status[7]) $fatal(1, "first USER1 Update event was not traced");
      capture_user2(1'b0, 1'b0, sampled);
      if (USER2_SCAN_WIDTH == 8 && sampled[7:0] !== 8'h10)
         $fatal(1, "USER2 HOLD status or reserved bit mismatch");
      if (USER2_SCAN_WIDTH == 33 && sampled !== (USER1_PROTOCOL == 2 ? 33'h90 : 33'h104000090))
         $fatal(1, "USER2 diagnostic HOLD word mismatch");
      if (!sampled[4])
         $fatal(1, "USER2 did not report SERV HOLD: got %02x", sampled[7:0]);
      if (USER1_PROTOCOL == 2) begin
         forbid_request = 1'b1;
         scan_user1({1'b1, 8'h01, 24'hA5B6D4}, sampled);
         if (!status[1] || dut.ram_controller.address_valid)
            $fatal(1, "SET_ADDR lost out-of-range high bits");
         scan_user1({1'b1, 8'h04, 24'd0}, sampled);
         addr_reserved = 7'h03; // SET_ADDR must not also execute READ.
         scan_user1({1'b1, 8'h01, 24'h000014}, sampled);
         if (wb_adr !== 32'h14 || status[6:0] !== 7'h10)
            $fatal(1, "SET_ADDR with READ bits was not exclusive");
         addr_reserved = 7'h05; // Nor may SET_ADDR release SERV.
         scan_user1({1'b1, 8'h01, 24'h000018}, sampled);
         if (wb_adr !== 32'h18 || status[6:0] !== 7'h10)
            $fatal(1, "SET_ADDR with RESUME bits was not exclusive");
         addr_reserved = 0;
         forbid_request = 1'b0;
      end
      scan_user1({1'b1, 8'h02, 24'd0}, sampled); // WRITE mode
      if (!status[5]) $fatal(1, "WRITE mode command not received");
      if (USER2_SCAN_WIDTH == 33 && status[7]) $fatal(1, "second USER1 Update event was not traced");
      scan_user1({1'b1, 8'h04, 24'd0}, sampled); // Exit WRITE mode; remain held.
      if (status[5]) $fatal(1, "HOLD did not clear WRITE mode");
      if (USER2_SCAN_WIDTH == 33 && !status[7]) $fatal(1, "third USER1 Update event was not traced");
      scan_user1({1'b1, 8'h01, 24'd0}, sampled); // SET_ADDR 0
      scan_user1({1'b1, 8'h03, 24'd0}, sampled); // READ word 0
      if (wb_adr !== 32'h00000000 ||
          !dut.ram_controller.read_address_increment_pending)
         $fatal(1, "READ ACK advanced the address before a Capture consumed word 0");
      scan_user1({1'b0, 32'd0}, sampled); // continuation returns word 0
      if (sampled[31:0] !== 32'hA55AC33C)
         $fatal(1, "word 0 mismatch: got %08x", sampled[31:0]);
      if (wb_adr !== 32'h00000004 ||
          !dut.ram_controller.read_address_increment_pending)
         $fatal(1, "Capture did not consume word 0 and advance to word 1");
      scan_user1({1'b1, 8'h06, 24'd0}, sampled); // END returns word 1
      if (sampled[31:0] !== 32'h12345678)
         $fatal(1, "word 1 mismatch: got %08x", sampled[31:0]);
      if (wb_adr !== 32'h00000008 ||
          dut.ram_controller.read_address_increment_pending)
         $fatal(1, "READ_DATA_END Capture did not consume word 1 exactly once");
      wait_idle();
      if (status[6]) $fatal(1, "READ mode was not cleared by END");
      if (USER1_PROTOCOL == 2) begin
         scan_user1({1'b1, 8'h01, 24'd0}, sampled);
         scan_user1({1'b1, 8'h03, 24'd0}, sampled);
         scan_user1({1'b1, 8'h01, 24'h000014}, sampled);
         if (sampled[31:0] !== 32'hA55AC33C || wb_adr !== 32'h14 ||
             dut.ram_controller.read_address_increment_pending)
            $fatal(1, "SET_ADDR corrupted read Capture or deferred increment");
      end

      // Cross 31->32 and 63->64 on both write ACK and read Capture.
      if (USER1_PROTOCOL == 2 && LIMIT_WORDS > 64) begin
         for (cycles = 31; cycles <= 63; cycles = cycles + 32) begin
            scan_user1({1'b1, 8'h01, cycles[21:0], 2'b00}, sampled);
            scan_user1({1'b1, 8'h02, 24'd0}, sampled);
            scan_user1({1'b0, 32'h13579BDF}, sampled);
            scan_user1({1'b0, 32'hFEDCBA98}, sampled);
            if (ram.mem[cycles] !== 32'h13579BDF || ram.mem[cycles+1] !== 32'hFEDCBA98)
               $fatal(1, "write carry lost a word");
            scan_user1({1'b1, 8'h01, cycles[21:0], 2'b00}, sampled);
            scan_user1({1'b1, 8'h03, 24'd0}, sampled);
            scan_user1(33'd0, sampled);
            if (sampled[31:0] !== 32'h13579BDF || wb_adr !== (cycles+1)*4)
               $fatal(1, "read carry changed the captured word or next address");
            scan_user1({1'b1, 8'h06, 24'd0}, sampled);
            if (sampled[31:0] !== 32'hFEDCBA98 || status[3:0] != 0)
               $fatal(1, "read continuation failed after carry");
         end
         if (rotations != 4) $fatal(1, "missing serial carry coverage");
      end

      // Keep the write outstanding. A later RESUME frame must be dropped,
      // preserve the write payload, and leave SERV held until ACK is released.
      scan_user1({1'b1, 8'h01, 24'h000040}, sampled);
      scan_user1({1'b1, 8'h02, 24'd0}, sampled);
      ack_stall = 1'b1;
      scan_user1({1'b0, 32'hC001CAFE}, sampled);
      held_token = dut.scan_shift_user1;
      if (!wb_cyc || wb_dat !== 32'hC001CAFE || wb_adr !== 32'h00000040)
         $fatal(1, "delayed request was not active with expected data/address");
      expect_drop = 1'b1;
      scan_user1({1'b1, 8'h01, 24'h000014}, sampled);
      scan_user1({1'b1, 8'h05, 24'd0}, sampled);
      expect_drop = 1'b0;
      if (!wb_cyc || wb_dat !== 32'hC001CAFE || wb_adr !== 32'h00000040)
         $fatal(1, "busy scan changed the outstanding Wishbone request");
      if (!hold || !status[0])
         $fatal(1, "busy RESUME was not dropped with SERV held and OVERFLOW set");
      capture_user2(1'b0, 1'b1, sampled);
      if (!sampled[0] || !sampled[3]) $fatal(1, "early CS missed OVERFLOW or BUSY");
      capture_user2(1'b1, 1'b0, sampled);
      if (!sampled[0]) $fatal(1, "USER2 missed OVERFLOW at bit zero");
      wait_idle();
      capture_user2(1'b0, 1'b0, sampled);
      if (sampled[3] || !sampled[0]) $fatal(1, "USER2 did not refresh after ACK");
      if (ram.mem[16] !== 32'hC001CAFE)
         $fatal(1, "held token was not committed after ACK release");

      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      if (status[6:0] !== 7'h10) $fatal(1, "HOLD did not clear overflow");
      scan_user1({1'b1, 8'h01, 24'h40}, sampled);
      scan_user1({1'b1, 8'h02, 24'd0}, sampled);
      ack_stall = 1'b1;
      scan_user1({1'b0, 32'h87654321}, sampled);
      held_token = dut.scan_shift_user1;
      expect_drop = 1'b1;
      release_in_capture = 1'b1;
      scan_user1({1'b1, 8'h05, 24'd0}, sampled);
      release_in_capture = 1'b0;
      expect_drop = 1'b0;
      if (status[6:0] !== 7'h31 || wb_adr !== 32'h44 || ram.mem[16] !== 32'h87654321)
         $fatal(1, "ACK during Capture incorrectly admitted RESUME or lost the write");

      ack_stall = 1'b1;
      scan_user1({1'b0, 32'hDEADBEEF}, sampled);
      if (!wb_cyc || !status[3]) $fatal(1, "missing outstanding write before ERR");
      @(negedge sys_clk);
      wb_error = 1'b1;
      @(negedge sys_clk);
      wb_error = 1'b0;
      ack_stall = 1'b0;
      wait_idle();
      capture_user2(1'b0, 1'b0, sampled);
      if (sampled[6:0] !== 7'h35 || wb_adr !== 32'h44)
         $fatal(1, "ERR did not preserve address, release BUSY and set WB_ERROR");
      scan_user1({1'b1, 8'h01, 24'h000003}, sampled);
      capture_user2(1'b0, 1'b0, sampled);
      if (sampled[6:0] !== 7'h17 || wb_cyc)
         $fatal(1, "misaligned SET_ADDR did not report ADDRESS_ERROR");
      scan_user1({1'b1, 8'h01, 24'h000048}, sampled);
      scan_user1({1'b1, 8'h02, 24'd0}, sampled);
      ack_stall = 1'b1;
      scan_user1({1'b0, 32'h2468ACE0}, sampled);
      if (!wb_cyc || !status[3]) $fatal(1, "missing write for early CS snapshot");
      capture_user2(1'b1, 1'b1, sampled);
      capture_user2(1'b0, 1'b1, sampled);
      if (sampled[3] || ram.mem[18] !== 32'h2468ACE0)
         $fatal(1, "early CS failed to refresh snapshot after ACK");
      // Both a physical RAM limit and a narrower configured width must
      // reject the next request, even when the counter wraps back to zero.
      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      scan_user1({1'b1, 8'h01, LAST_ADDR[23:0]}, sampled);
      scan_user1({1'b1, 8'h02, 24'd0}, sampled);
      scan_user1({1'b0, 32'h55AA3CC3}, sampled);
      if (ram.mem[LIMIT_WORDS-1] !== 32'h55AA3CC3 || status[1])
         $fatal(1, "last legal write failed");
      if (LIMIT_WORDS < (1 << WORD_ADDR_WIDTH) && wb_adr !== END_ADDR)
         $fatal(1, "full-width counter truncated at RAM end: %08x", wb_adr);
      forbid_request = 1'b1;
      scan_user1({1'b0, 32'hBAD0BAD0}, sampled);
      if (!status[1]) $fatal(1, "write past end failed to report ADDRESS_ERROR");
      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      scan_user1({1'b1, 8'h01, END_ADDR[23:0]}, sampled);
      if (!status[1]) $fatal(1, "out-of-range SET_ADDR accepted");
      scan_user1({1'b1, 8'h02, 24'd0}, sampled);
      scan_user1({1'b0, 32'hBAD1BAD1}, sampled);
      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      scan_user1({1'b1, 8'h01, LAST_ADDR[23:0]}, sampled);
      forbid_request = 1'b0;
      scan_user1({1'b1, 8'h03, 24'd0}, sampled);
      if (wb_adr !== LAST_ADDR || status[1]) $fatal(1, "last read advanced before Capture");
      forbid_request = 1'b1;
      scan_user1({1'b0, 32'd0}, sampled);
      if (sampled[31:0] !== 32'h55AA3CC3 || !status[1])
         $fatal(1, "last read or out-of-range continuation failed");
      scan_user1({1'b1, 8'h06, 24'd0}, sampled);
      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      scan_user1({1'b1, 8'h01, 24'd0}, sampled);
      forbid_request = 1'b0;
      scan_user1({1'b1, 8'h03, 24'd0}, sampled);
      scan_user1({1'b1, 8'h06, 24'd0}, sampled);
      if (sampled[31:0] !== 32'hA55AC33C || status[1])
         $fatal(1, "word zero changed or valid re-address failed");
      $display("PASS RAM boundary: bytes=%0d width=%0d last=%08x", MEM_BYTES, WORD_ADDR_WIDTH, LAST_ADDR);
      scan_user1({1'b1, 8'h04, 24'd0}, sampled);
      if (status[6:0] !== 7'h10) $fatal(1, "HOLD did not clear sticky errors");
      scan_user1({1'b1, 8'h05, 24'd0}, sampled);
      if (hold || status[6:0] !== 0) $fatal(1, "RESUME retry failed");

      $display("PASS serial carries=%0d", rotations);
      $display("PASS address shifts=%0d width=%0d", address_shifts, WORD_ADDR_WIDTH);
      $display("PASS USER1 protocol=%0d bits=%0d", USER1_PROTOCOL, USER1_SCAN_WIDTH);
      $display("PASS jtag_user1_word_loader_sync_tb: TCK-edge scan sampling, HOLD, RAM continuation read");
      $finish;
   end
endmodule
`default_nettype wire
