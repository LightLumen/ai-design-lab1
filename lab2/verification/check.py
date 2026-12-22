"""Extra CPU checks using the unmodified lab testbench, memory and submitted default pipeline."""
from pathlib import Path
import json
import random
import subprocess
import re
import platform

print("XLab", platform.node(), "Python", platform.python_version(), flush=True)
print("Default config", re.findall(r"localparam (\w+) = (\d+)", Path("verilog/pipeline.v").read_text()))
MASK = 2**64 - 1
def signed(v):
    return v if v < 2**63 else v - 2**64

ops = [
    (0x10,0x20,lambda a,b:a+b), (0x10,0x29,lambda a,b:a-b),
    (0x11,0x00,lambda a,b:a&b), (0x11,0x08,lambda a,b:a&~b),
    (0x11,0x20,lambda a,b:a|b), (0x11,0x28,lambda a,b:a|~b),
    (0x11,0x40,lambda a,b:a^b), (0x11,0x48,lambda a,b:~(a^b)),
    (0x12,0x34,lambda a,b:a>>(b%64)), (0x12,0x39,lambda a,b:a<<(b%64)),
    (0x12,0x3c,lambda a,b:signed(a)>>(b%64)), (0x13,0x20,lambda a,b:a*b),
    (0x10,0x2d,lambda a,b:a==b), (0x10,0x4d,lambda a,b:signed(a)<signed(b)),
    (0x10,0x6d,lambda a,b:signed(a)<=signed(b)), (0x10,0x1d,lambda a,b:a<b),
    (0x10,0x3d,lambda a,b:a<=b)]
code, expected, data = [], [], {}
def emit(inst, dest=None, value=0, commit=True):
    if commit:
        expected.append((4*len(code), dest, value&MASK))
    code.append(inst)

def run(name, status):
    if len(code)%2: code.append(0)
    mem = {4*i:code[i]+(code[i+1]<<32) for i in range(0,len(code),2)}
    assert not mem.keys() & data.keys()
    mem.update(data)
    Path("program.mem").write_text("".join("{:016x}\n".format(mem.get(i,0)) for i in range(0,65536,8)))
    with open(name+".sim.log","w") as out:
        subprocess.run(["./simv","+max_cycles=200000"], check=True, stdout=out, stderr=subprocess.STDOUT)
    trace=[]
    for line in Path("writeback.out").read_text().splitlines():
        k,v=line.split(", ")
        pc=int(k[3:],16)
        if v=="---":
            trace.append((pc,None,0))
        else:
            reg,value=v.split("=")
            trace.append((pc,int(reg[4:-1]),int(value,16)))
    for i,(obs,req) in enumerate(zip(trace,expected)):
        assert obs==req, (name,i,obs,req)
    metrics=json.loads(Path("metrics.json").read_text())
    assert metrics["terminal_status"]==status, (name, metrics)
    assert len(trace)==len(expected)==metrics["instructions"], (name,len(trace),len(expected))
    print("PASS",name,metrics,flush=True)
    code.clear(); expected.clear(); data.clear()

def memop(op,ra,rb,disp):
    return op<<26 | ra<<21 | rb<<16 | (disp&65535)

rng=random.Random(20261222)
for i in range(128):
    a,b=rng.getrandbits(64),rng.getrandbits(64)
    if i<8: a=0x8000000000000000
    if i%8==0:b=a
    for r,val in ((1,a),(2,b)):
        addr=0x6000+i*16+8*(r-1)
        data[addr]=val
        emit(memop(0x29,r,31,addr),r,val)
    for opcode,func,ref in ops:
        emit(opcode<<26 | 1<<21 | 2<<16 | func<<5 | 3,3,ref(a,b))
        literal=rng.getrandbits(8)
        emit(opcode<<26 | 1<<21 | literal<<13 | 1<<12 | func<<5 | 4,4,ref(a,literal))
emit(0x555)
run("4352_CALCULATIONS_17_ALU_ops_register_and_immediate",2)
for a in [-32768,-3,-2,-1,0,1,2,3,32767]:
    emit(memop(8,1,31,a),1,a)
    for cond,decision in enumerate([not a&1,a==0,a<0,a<=0,a&1,a!=0,a>=0,a>0]):
        emit((56+cond)<<26 | 1<<21 | 1)
        emit(memop(8,3,31,0x1234),3,0x1234,not decision)
        emit(memop(8,4,31,0x55),4,0x55)
emit(0x555)
run("72_conditional_branches_8_types_9_operands_each",2)
emit(memop(8,1,31,5),1,5)
loop=len(code)
for n in range(4,-1,-1):
    if n==4:
        emit(memop(8,1,1,-1),1,n)
        emit(61<<26 | 1<<21 | 0x1ffffe)
    else:
        expected.extend([(4*loop,1,n),(4*(loop+1),None,0)])
emit(memop(8,5,31,27),5,27)
emit((0x1a<<26)|(26<<21)|(5<<16)|(1<<14),26,20)
emit(0,commit=False)
emit(memop(8,6,26,-1),6,19)
emit(0x555)
run("backward_prediction_recovery_and_JSR_low_bits_mask_link",2)
emit(memop(8,1,31,2),1,2)
emit(0xdecaf,commit=False)
emit(memop(8,2,31,77),commit=False)
run("illegal_PAL_precise_termination",3)
emit(memop(8,1,31,-8),1,-8)
emit(memop(0x29,2,1,0),commit=False)
emit(memop(8,3,31,77),commit=False)
run("out_of_bounds_load_precise_termination",1)
print("ALL DIRECTED CPU CHECKS PASSED")
