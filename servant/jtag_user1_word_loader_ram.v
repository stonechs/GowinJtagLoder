`default_nettype none

// Stage-2 data path for the minimal 33-bit USER1 word loader. Control tokens
// update the byte address or select write mode; data tokens issue one
// full-word Wishbone read/write. Reads use a bundled-data toggle to transfer
// completed RAM words to the TCK-domain scan shifter.
module jtag_user1_word_loader_ram
  #(parameter MEM_BYTES = 16384)
  (input wire i_clk,
   input wire i_rst,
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
   output reg [31:0] o_read_data,
   output reg o_read_data_toggle,
   output wire o_data_busy,
   output reg o_address_error_set,
   output reg o_wb_error_set,
   output reg o_overflow_set,
   output reg o_write_done);

   localparam [7:0] OP_SET_ADDR = 8'h01;

   reg [23:0] byte_address = 24'd0;
   reg address_valid = 1'b1;
   reg increment_active = 1'b0;
   reg [4:0] increment_bit = 5'd2;
   reg increment_carry = 1'b1;
   reg wb_cycle_pending = 1'b0;

   wire token_is_control = i_token[32];
   wire [7:0] token_opcode = i_token[31:24];
   wire [23:0] token_address = i_token[23:0];
   wire token_is_write_data = i_token_valid && !token_is_control && i_write_mode;
   wire token_is_read_command = i_token_valid && token_is_control &&
                                (token_opcode == 8'h03);
   wire token_is_read_continuation = i_token_valid && !token_is_control && i_read_mode;
   wire token_requests_ram = token_is_write_data || token_is_read_command ||
                             token_is_read_continuation;
   wire request_is_write = !token_is_control && i_write_mode;
   wire request_address_valid = address_valid && (byte_address < MEM_BYTES) &&
                                (byte_address[1:0] == 2'b00);
   wire immediate_wb_request = token_requests_ram && request_address_valid &&
                               !wb_cycle_pending && !increment_active;

   assign o_wb_sel = 4'b1111;
   assign o_wb_cyc = wb_cycle_pending || immediate_wb_request;
   assign o_wb_we = request_is_write;
   // byte_address is frozen from request acceptance until the Wishbone ACK;
   // serial +4 starts only after ACK, so a duplicate pending-address register
   // is unnecessary.
   assign o_wb_adr = {8'd0, byte_address};
   // The USER1 mailbox remains unchanged until this transaction completes.
   assign o_wb_dat = i_token[31:0];
   assign o_data_busy = o_wb_cyc || increment_active;

   always @(posedge i_clk) begin
      o_address_error_set <= 1'b0;
      o_wb_error_set <= 1'b0;
      o_overflow_set <= 1'b0;
      o_write_done <= 1'b0;

      if (i_rst) begin
         byte_address <= 24'd0;
         address_valid <= 1'b1;
         increment_active <= 1'b0;
         increment_bit <= 5'd2;
         increment_carry <= 1'b1;
         wb_cycle_pending <= 1'b0;
         o_read_data <= 32'd0;
         o_read_data_toggle <= 1'b0;
      end else begin
         if (increment_active) begin
            byte_address[increment_bit] <= byte_address[increment_bit] ^ increment_carry;
            increment_carry <= byte_address[increment_bit] & increment_carry;
            if (increment_bit == 5'd23) begin
               increment_active <= 1'b0;
            end else begin
               increment_bit <= increment_bit + 5'd1;
            end
         end

         if (i_token_valid && token_is_control && token_opcode == OP_SET_ADDR) begin
            if (wb_cycle_pending || increment_active) begin
               o_overflow_set <= 1'b1;
            end else begin
               byte_address <= token_address;
               address_valid <= (token_address < MEM_BYTES) && (token_address[1:0] == 2'b00);
               if ((token_address >= MEM_BYTES) || (token_address[1:0] != 2'b00))
                  o_address_error_set <= 1'b1;
            end
         end

         if (token_requests_ram) begin
            if (!address_valid || (byte_address >= MEM_BYTES) || (byte_address[1:0] != 2'b00)) begin
               o_address_error_set <= 1'b1;
            end else if (wb_cycle_pending || increment_active) begin
               // The token could not be consumed by the Wishbone/address
               // path. Report the drop through the sticky USER2 OVERFLOW bit.
               o_overflow_set <= 1'b1;
            end else begin
               wb_cycle_pending <= 1'b1;
            end
         end

         if (wb_cycle_pending && i_wb_error) begin
            wb_cycle_pending <= 1'b0;
            o_wb_error_set <= 1'b1;
         end else if (wb_cycle_pending && i_wb_ack) begin
            wb_cycle_pending <= 1'b0;
            if (request_is_write) begin
               o_write_done <= 1'b1;
            end else begin
               o_read_data <= i_wb_rdt;
               o_read_data_toggle <= !o_read_data_toggle;
            end
            increment_active <= 1'b1;
            increment_bit <= 5'd2;
            increment_carry <= 1'b1;
            address_valid <= 1'b1;
            // Next word may be exactly at the RAM limit; the following
            // token is rejected by the normal range check.
         end
      end
   end
endmodule

`default_nettype wire
