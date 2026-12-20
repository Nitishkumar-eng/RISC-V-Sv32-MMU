// Sv32, one in-flight request, read-only PTE port, software-managed A/D.
module sv32_mmu #(parameter integer ENTRIES=8) (
    input wire clk, reset, flush,
    input wire req_valid, output wire req_ready,
    input wire [31:0] va, satp,
    input wire [1:0] access_type, privilege, // fetch/load/store, effective U/S/M
    input wire sum, mxr,
    output wire pte_valid, output wire [33:0] pte_addr,
    input wire pte_ready, pte_error, input wire [31:0] pte_data,
    output wire resp_valid, input wire resp_ready,
    output reg [33:0] pa, output reg [3:0] cause,
    output reg tlb_hit
);
    localparam IDLE=0, ROOT=1, CHILD=2, RESP=3;
    localparam W=ENTRIES>1 ? $clog2(ENTRIES) : 1;
    reg [1:0] state;
    reg [31:0] addr;
    reg [21:0] base;
    reg [8:0] context_id;
    reg [1:0] op, priv;
    reg allow_sum, allow_mxr, parent_global;

    reg [ENTRIES-1:0] valid;
    reg [19:0] vpn [0:ENTRIES-1];
    reg [8:0] asid [0:ENTRIES-1];
    reg [31:0] leaf [0:ENTRIES-1];
    reg large_page [0:ENTRIES-1];
    reg [W-1:0] victim;
    if (ENTRIES<1) begin : invalid_entries
        initial $fatal(1,"ENTRIES must be positive");
    end

    assign req_ready = !reset && !flush && state==IDLE;
    assign resp_valid = !reset && state==RESP;
    assign pte_valid = !reset && (state==ROOT || state==CHILD);
    assign pte_addr = {base, state==ROOT ? addr[31:22] : addr[21:12], 2'b00};

    reg hit, big_hit;
    reg [31:0] cached;
    integer i;
    always @* begin
        hit=0;
        cached=0;
        big_hit=0;
        for (i=0;i<ENTRIES;i=i+1)
            if (valid[i] && (leaf[i][5] || asid[i]==satp[30:22]) &&
                vpn[i][19:10]==va[31:22] && (large_page[i] || vpn[i][9:0]==va[21:12])) begin
                hit=1;
                cached=leaf[i];
                big_hit=large_page[i];
            end
    end

    function automatic allowed(input [31:0] p, input [1:0] kind, mode,
                               input s, x);
        reg domain_ok, access_ok;
        begin
            domain_ok = mode==0 ? p[4] : (!p[4] || (s && kind!=0));
            case (kind)
                0: access_ok=p[3];
                1: access_ok=p[1] || (x && p[3]);
                2: access_ok=p[2] && p[7];
                default: access_ok=0;
            endcase
            allowed=domain_ok && access_ok && p[6];
        end
    endfunction

    function automatic [33:0] physical(input [31:0] p, v, input big);
        physical = big ? {p[31:20],v[21:0]} : {p[31:10],v[11:0]};
    endfunction
    function automatic [3:0] page_fault(input [1:0] kind);
        page_fault = kind==0 ? 12 : kind==1 ? 13 : 15;
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            state<=IDLE;
            valid<='0;
            victim<=0;
            cause<=0;
            pa<=0;
            tlb_hit<=0;
        end else case (state)
            IDLE: if (flush) begin
                valid<='0;
                victim<=0;
            end else if (req_valid) begin
                cause<=0;
                pa<=0;
                tlb_hit<=0;
                state<=RESP;
                if (!satp[31] || privilege==3)
                    pa<={2'b00,va};
                else if (hit) begin
                    tlb_hit<=1;
                    if (allowed(cached,access_type,privilege,sum,mxr))
                        pa<=physical(cached,va,big_hit);
                    else cause<=page_fault(access_type);
                end else begin
                    addr<=va;
                    op<=access_type;
                    priv<=privilege;
                    allow_sum<=sum;
                    allow_mxr<=mxr;
                    base<=satp[21:0];
                    context_id<=satp[30:22];
                    parent_global<=0;
                    state<=ROOT;
                end
            end
            ROOT, CHILD: if (pte_ready) begin
                state<=RESP;
                if (pte_error)
                    cause<=op==0 ? 1 : op==1 ? 5 : 7;
                else if (!pte_data[0] || (pte_data[2] && !pte_data[1]))
                    cause<=page_fault(op);
                else if (!(pte_data[1] || pte_data[3])) begin
                    // Non-leaf U, A and D must be clear.
                    if (state==CHILD || |(pte_data & 32'hd0))
                        cause<=page_fault(op);
                    else begin
                        state<=CHILD;
                        base<=pte_data[31:10];
                        parent_global<=pte_data[5];
                    end
                end else if ((state==ROOT && |pte_data[19:10]) ||
                             !allowed(pte_data,op,priv,allow_sum,allow_mxr))
                    cause<=page_fault(op);
                else begin
                    pa<=physical(pte_data,addr,state==ROOT);
                    valid[victim]<=1;
                    vpn[victim]<=addr[31:12];
                    asid[victim]<=context_id;
                    leaf[victim]<=pte_data | (parent_global ? 32'h20 : 0);
                    large_page[victim]<=state==ROOT;
                    victim<=victim==ENTRIES-1 ? 0 : victim+1'b1;
                end
            end
            RESP: if (resp_ready) state<=IDLE;
        endcase
    end
endmodule
