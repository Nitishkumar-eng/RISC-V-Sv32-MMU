`timescale 1ns/1ps
module test #(parameter N=8);
    reg clk=0,reset=1,flush=0,req_valid=0,sum,mxr,pte_ready=0,pte_error=0,resp_ready=0;
    reg [31:0] va,satp,pte_data;
    reg [1:0] access_type, privilege;
    wire req_ready, resp_valid,pte_valid,tlb_hit;
    wire [33:0] pte_addr,pa;
    wire [3:0] cause;
    sv32_mmu #(.ENTRIES(N)) dut(.*);
    always #5 clk=~clk;
    integer reuse_hits=0, reuse_reads=0;
    integer fd,rc,count=0,hits=0,reads=0,pages=0,errors=0,j,k,delay,trace;
    reg clear, expected_hit;
    reg [1:0] nread,err;
    reg [33:0] a0,a1,expected_pa;
    reg [31:0] w0,w1;
    reg [3:0] expected_cause;
    initial begin
        fd=$fopen("build/vectors.txt","r");
        if (!fd) $fatal(1,"vectors missing");
        trace=$fopen("build/sample.csv","w");
        $fdisplay(trace,"cycle,req_valid,flush,pte_valid,pte_ready,resp_valid,resp_ready,hit,cause");
        if ($test$plusargs("trace")) begin
            $dumpfile("build/mmu.vcd");
            $dumpvars(0,test);
        end
        repeat(2) @(negedge clk);
        reset=0;
        while (!$feof(fd)) begin
            rc=$fscanf(fd,"%h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h\n",
                clear,va,satp,access_type,privilege,sum,mxr,nread,err,a0,w0,a1,w1,
                expected_hit,expected_pa,expected_cause);
            if (rc!=16) $fatal(1,"malformed vector %0d",count);
            flush=clear;
            req_valid=1;
            if (clear) begin
                #1;
                if (req_ready!==0) $fatal(1,"flush priority");
                @(negedge clk);
                flush=0;
            end
            #1;
            if (req_ready!==1 || resp_valid!==0 || pte_valid!==0) $fatal(1,"not idle");
            @(negedge clk);
            req_valid=0;
            va='x; satp='x; access_type='x; privilege='x; sum='x; mxr='x;
            for (j=0;j<nread;j=j+1) begin
                delay=(count+j)%4;
                for (k=0;k<=delay;k=k+1) begin
                    if (pte_valid!==1 || pte_addr!==(j==0?a0:a1) || resp_valid!==0 || req_ready!==0)
                        $fatal(1,"walk mismatch vector %0d level %0d addr %h",count,j,pte_addr);
                    pte_ready=k==delay;
                    pte_data=pte_ready ? (j==0?w0:w1) : 'x;
                    pte_error=pte_ready && err==j+1;
                    @(negedge clk);
                end
                reads=reads+1;
                pte_ready=0; pte_error=0;
            end
            for (k=0;k<=count%3;k=k+1) begin
                if (resp_valid!==1 || req_ready!==0 || pte_valid!==0 || tlb_hit!==expected_hit ||
                    cause!==expected_cause || pa!==expected_pa)
                    $fatal(1,"vector %0d got %b %h %h expected %b %h %h",count,tlb_hit,pa,cause,expected_hit,expected_pa,expected_cause);
                resp_ready=k==count%3;
                @(negedge clk);
            end
            resp_ready=0;
            hits=hits+expected_hit;
            if (expected_cause>=12) pages=pages+1;
            else if (expected_cause!=0) errors=errors+1;
            if (count >= 5692+N) begin
                reuse_hits=reuse_hits+tlb_hit;
                reuse_reads=reuse_reads+nread;
            end
            count=count+1;
        end
        if (count!=5948+N || hits==0 || errors!=6) $fatal(1,"incomplete workload");
        $display("PASS entries=%0d requests=%0d hits=%0d PTE_reads=%0d page_faults=%0d access_faults=%0d",
                 N,count,hits,reads,pages,errors);
        $display("reuse_requests=256 reuse_hits=%0d reuse_reads=%0d",reuse_hits,reuse_reads);
        $finish;
    end
    always @(posedge clk) if (!reset && $time<245)
        $fdisplay(trace,"%0d,%b,%b,%b,%b,%b,%b,%b,%h",$time/10,req_valid,flush,pte_valid,pte_ready,
                  resp_valid,resp_ready,tlb_hit,cause);
endmodule
