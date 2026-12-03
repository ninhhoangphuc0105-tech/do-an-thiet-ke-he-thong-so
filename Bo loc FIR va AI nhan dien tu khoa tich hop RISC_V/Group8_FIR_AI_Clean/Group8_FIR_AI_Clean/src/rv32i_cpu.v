// CPU RV32I: synchronous instruction ROM + valid/ready data bus.
module rv32i_cpu (
    input clk, input reset,
    output [31:0] imem_addr,
    input [31:0] instruction,
    output d_valid, output d_write,
    output [31:0] d_addr, output [31:0] d_wdata,
    output [3:0] d_byte_en,
    input d_ready, input d_error, input [31:0] d_rdata
);
    wire [31:0] pc_out, pc_next;
    wire bus_stall;
    reg bus_fault;
    wire [6:0] opcode, funct7;
    wire [2:0] funct3;
    wire is_rtype, is_itype, is_load, is_store;
    wire is_branch, is_jal, is_jalr, is_lui, is_auipc;
    wire BrEq, BrLt, Asel, Bsel, RegWEn, MemRead, MemWrite;
    wire PCSel, BrUn;
    wire [1:0] WBsel;
    wire [2:0] ImmSel;
    wire [31:0] rs1_data, rs2_data, imm;
    wire [31:0] alu_in1, alu_in2, alu_result;
    wire [3:0] alu_op;
    wire zero;
    wire [31:0] store_data, load_data;
    wire [3:0] byte_en;
    reg [31:0] wr_data;

    // A bus fault stops the CPU until reset; no architectural trap yet.
    always @(posedge clk) begin
        if (reset) bus_fault <= 1'b0;
        else if (d_valid && d_ready && d_error) bus_fault <= 1'b1;
    end
    assign bus_stall = bus_fault ||
                       (d_valid && !d_ready) ||
                       (d_valid && d_ready && d_error);
    assign imem_addr = reset ? 32'b0 : bus_stall ? pc_out : pc_next;
    assign d_valid = !reset && !bus_fault && (MemRead || MemWrite);
    assign d_write = MemWrite;
    assign d_addr = alu_result;
    assign d_wdata = store_data;
    assign d_byte_en = byte_en;
    assign alu_in1 = Asel ? pc_out : rs1_data;
    assign alu_in2 = Bsel ? imm : rs2_data;

Program_Counter PC_uut (
		.clk		(clk),
		.pc_reset	(reset),
		.stall		(bus_stall),
		.pc_in		(pc_next),
		.pc_out		(pc_out)
	);

Decode DC_uut (
		.instruction	(instruction),
		.opcode			(opcode),
		.funct3			(funct3),
		.funct7			(funct7),
		.is_rtype		(is_rtype),
		.is_itype		(is_itype),
		.is_load			(is_load),
		.is_store		(is_store),
		.is_branch		(is_branch),
		.is_jal			(is_jal),
		.is_jalr			(is_jalr),
		.is_lui			(is_lui),
		.is_auipc		(is_auipc)
	);

Control CT_uut (
		.instruction	(instruction),
		.BrEq			(BrEq),
		.BrLt			(BrLt),
		.is_rtype		(is_rtype),
		.is_itype		(is_itype),
		.is_load		(is_load),
		.is_store		(is_store),
		.is_branch		(is_branch),
		.is_jal			(is_jal),
		.is_jalr		(is_jalr),
		.is_lui			(is_lui),
		.is_auipc		(is_auipc),
		.Asel			(Asel),
		.Bsel			(Bsel),
		.RegWEn			(RegWEn),
		.MemRead		(MemRead),
		.MemWrite		(MemWrite),
		.WBsel			(WBsel),
		.PCSel			(PCSel),
		.BrUn			(BrUn),
		.ImmSel			(ImmSel)
	);

Regfile RF_uut (
		.clk		(clk),
		.reset_n	(~reset),
		.write_en	(RegWEn && !bus_stall && !reset),
		.rs1_Add	(instruction[19:15]),
		.rs2_Add	(instruction[24:20]),
		.rd_Add		(instruction[11:7]),
		.wr_data	(wr_data),
		.rs_data1	(rs1_data),
		.rs_data2	(rs2_data)
	);

ImmGen IG_uut (
		.instruction	(instruction),
		.ImmSel			(ImmSel),
		.imm			(imm)
	);

ALU_Control AC_uut (
		.opcode	(opcode),
		.funct3	(funct3),
		.funct7	(funct7),
		.alu_op	(alu_op)
	);

ALU ALU_uut (
		.aluIn1	(alu_in1),
		.aluIn2	(alu_in2),
		.alu_op	(alu_op),
		.result	(alu_result),
		.zero	(zero)
	);

Branch BR_uut (
		.A		(rs1_data),
		.B		(rs2_data),
		.BrUn	(BrUn),
		.BrEq	(BrEq),
		.BrLt	(BrLt)
	);

Load_Store_Unit LSU_uut (
		.funct3		(funct3),
		.addr_low	(alu_result[1:0]),
		.store_in	(rs2_data),
		.store_data	(store_data),
		.byte_en	(byte_en),
		.load_word	(d_rdata),
		.load_data	(load_data)
	);

PC_Logic PCL_uut (
		.pc_current		(pc_out),
		.imm				(imm),
		.rs1_data		(rs1_data),
		.PCSel			(PCSel),
		.is_jalr			(is_jalr),
		.pc_next			(pc_next)
	);
    always @(*) begin
        case (WBsel)
            2'b00: wr_data = alu_result;
            2'b01: wr_data = load_data;
            2'b10: wr_data = pc_out + 32'd4;
            default: wr_data = 32'b0;
        endcase
    end
endmodule
