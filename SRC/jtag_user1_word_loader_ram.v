`default_nettype none

// Stage-2 data path for the minimal 33-bit USER1 word loader. Control tokens
// update the byte address or select write mode; data tokens issue one
// full-word Wishbone read/write. Reads use a bundled-data toggle to transfer
// completed RAM words to the TCK-domain scan shifter.
module jtag_user1_word_loader_ram
  #(parameter MEM_BYTES = 16384,
    parameter WORD_ADDR_WIDTH = 16,
    parameter BUFFER_READ_DATA = 1,
    parameter DEFER_READ_ADDRESS_INCREMENT = 0,
    parameter USER1_PROTOCOL = 1)
  (input wire i_clk,
   input wire i_rst,
   input wire i_read_capture,
   input wire [32:0] i_token,
   input wire i_token_valid,
   input wire i_write_mode,
   input wire i_read_mode,
   output wire [31:0] o_wb_adr,
   output wire [31:0] o_wb_dat,
   output wire [3:0] o_wb_sel,
   output wire o_wb_we,
   output wire o_wb_cyc,
   input wire [31:0] i_wb_rdt,
   input wire i_wb_ack,
   input wire i_wb_error,
   output wire [31:0] o_read_data,
   output reg o_read_data_toggle,
   output wire o_read_complete,
   output wire o_data_busy,
   output reg o_address_error_set,
   output reg o_wb_error_set,
   output reg o_overflow_set,
   output reg o_write_done,
   input wire i_addr_start,
   input wire i_addr_step,
   input wire i_addr_bit);

   localparam [7:0] OP_SET_ADDR = 8'h01;

   reg [WORD_ADDR_WIDTH-1:0] word_address = {WORD_ADDR_WIDTH{1'b0}};
   wire serial_busy;
   wire addr_shift;
   reg address_valid = 1'b1;
   reg wb_cycle_pending = 1'b0;
   reg read_address_increment_pending = 1'b0;
   reg [31:0] read_data_buffer = 32'd0;

   wire token_is_control = USER1_PROTOCOL == 2 ? i_token[0] : i_token[32];
   wire [23:0] token_address = USER1_PROTOCOL == 2 ? i_token[32:9] : i_token[23:0];
   wire address_command = USER1_PROTOCOL == 2 ? i_token[1] : i_token[31:24] == OP_SET_ADDR;
   wire read_command = USER1_PROTOCOL == 2 ? i_token[8:1] == {7'h03, 1'b0}
                                          : i_token[31:24] == 8'h03;
   wire set_address = i_token_valid && token_is_control && address_command;
   wire token_requests_ram = i_token_valid &&
      (token_is_control ? read_command : (i_write_mode || i_read_mode));
   wire request_is_write = !token_is_control && i_write_mode;
   wire [21:0] token_word_address = token_address[23:2];
   wire token_word_address_fits = (WORD_ADDR_WIDTH >= 22) ? 1'b1 :
                                  ((token_word_address >> WORD_ADDR_WIDTH) == 0);
   wire [31:0] current_byte_address = {{(30-WORD_ADDR_WIDTH){1'b0}}, word_address, 2'b00};
   wire request_address_valid = address_valid && !serial_busy && (current_byte_address < MEM_BYTES);
   wire new_address_valid = token_word_address_fits && (token_address < MEM_BYTES) &&
                            (token_address[1:0] == 2'b00);
   wire load_address = set_address && !wb_cycle_pending;
   wire request = token_requests_ram && request_address_valid;
   wire acknowledged = wb_cycle_pending && i_wb_ack && !i_wb_error;
   wire read_acknowledged = acknowledged && !request_is_write;
   wire consume_read = DEFER_READ_ADDRESS_INCREMENT && i_read_capture &&
                       read_address_increment_pending;
   wire increment_address = consume_read ||
      (acknowledged && (request_is_write || !DEFER_READ_ADDRESS_INCREMENT));

   assign o_wb_sel = 4'b1111;
   assign o_wb_cyc = wb_cycle_pending || request;
   assign o_wb_we = request_is_write;
   assign o_read_data = BUFFER_READ_DATA ? read_data_buffer : i_wb_rdt;
   assign o_read_complete = read_acknowledged;
   // Keep the word address through ACK in deferred mode; the accepted read
   // Capture samples the current RAM output before consuming the increment.
   assign o_wb_adr = current_byte_address;
   // The USER1 mailbox remains unchanged until this transaction completes.
   assign o_wb_dat = USER1_PROTOCOL == 2 ? i_token[32:1] : i_token[31:0];
   assign o_data_busy = o_wb_cyc || serial_busy;

   generate
      if (USER1_PROTOCOL == 2 && WORD_ADDR_WIDTH > 5) begin: split_address
         // The same five FFs and incrementer hold the word offset, count
         // accepted SET_ADDR bits, and count rotations after offset overflow.
         localparam [4:0] START = 23 - WORD_ADDR_WIDTH;
         // Bits 2..15 consume 14 counts before the first high address bit.
         localparam [4:0] SHIFT_FROM = START + 5'd14;
         localparam [4:0] LAST_ROTATION = WORD_ADDR_WIDTH - 6;
         wire [4:0] low = word_address[4:0];
         wire [4:0] next_low = low + 1'b1;
         reg rotating = 1'b0;
         // serial_busy blocks requests during rotation. The inverted carry
         // becomes the new address validity when the last bit rotates out.
         wire carry = !address_valid;
         wire last = low == LAST_ROTATION;
         wire begin_addr = i_addr_start && !wb_cycle_pending;
         wire count_bit = i_addr_step && low != 0 && !wb_cycle_pending;
         wire serial_in = rotating ? (word_address[5] ^ carry) : i_addr_bit;
         wire [WORD_ADDR_WIDTH:5] shifted = {serial_in, word_address[WORD_ADDR_WIDTH-1:5]};
         assign serial_busy = rotating;
         assign addr_shift = count_bit && low >= SHIFT_FROM;

         always @(posedge i_clk) begin
            if (i_rst) begin
               word_address <= 0;
               address_valid <= 1'b1;
               rotating <= 1'b0;
            end else if (begin_addr) begin
               // An explicit SET_ADDR supersedes the consumed read address.
               word_address[4:0] <= START;
               address_valid <= 1'b0;
               rotating <= 1'b0;
            end else if (load_address) begin
               word_address[4:0] <= token_word_address[4:0];
               address_valid <= new_address_valid;
            end else begin
               if (rotating || addr_shift)
                  word_address[WORD_ADDR_WIDTH-1:5] <= shifted[WORD_ADDR_WIDTH:6];
               if (rotating || increment_address || count_bit)
                  word_address[4:0] <= rotating && last ? 5'd0 : next_low;
               if (rotating) begin
                  // Finish a full rotation even if carry clears on the first bit.
                  address_valid <= address_valid || !word_address[5];
                  if (last) rotating <= 1'b0;
               end else if (increment_address && &low) begin
                  rotating <= 1'b1;
                  address_valid <= 1'b0;
               end
            end
         end
      end else begin: parallel_address
         assign serial_busy = 1'b0;
         assign addr_shift = 1'b0;
         always @(posedge i_clk) begin
            if (i_rst) begin
               word_address <= 0;
               address_valid <= 1'b1;
            end else if (load_address) begin
               word_address <= token_word_address[WORD_ADDR_WIDTH-1:0];
               address_valid <= new_address_valid;
            end else if (increment_address) begin
               word_address <= word_address + 1'b1;
               address_valid <= !(&word_address);
            end
         end
      end
   endgenerate

   always @(posedge i_clk) begin
      if (i_rst) begin
         o_address_error_set <= 1'b0;
         o_wb_error_set <= 1'b0;
         o_overflow_set <= 1'b0;
         o_write_done <= 1'b0;
         wb_cycle_pending <= 1'b0;
         read_address_increment_pending <= 1'b0;
         read_data_buffer <= 32'd0;
         o_read_data_toggle <= 1'b0;
      end else begin
         if (DEFER_READ_ADDRESS_INCREMENT && read_acknowledged)
            read_address_increment_pending <= 1'b1;
         else if (load_address || increment_address)
            read_address_increment_pending <= 1'b0;

         o_address_error_set <= (load_address && !new_address_valid) ||
                                (token_requests_ram && !request_address_valid);
         o_overflow_set <= wb_cycle_pending && (set_address || request);
         o_wb_error_set <= wb_cycle_pending && i_wb_error;
         o_write_done <= acknowledged && request_is_write;
         wb_cycle_pending <= wb_cycle_pending ? !(i_wb_error || i_wb_ack) : request;

         if (read_acknowledged) begin
            if (BUFFER_READ_DATA) read_data_buffer <= i_wb_rdt;
            o_read_data_toggle <= !o_read_data_toggle;
         end
      end
   end
endmodule

`default_nettype wire
