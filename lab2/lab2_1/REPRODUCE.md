# Lab 2-1 五级流水线 CPU 复现说明

默认配置为 `parallel`。在 XLab 解压[课程原包](https://aiarchpku.com/2026Fall/project/lab2.zip)和第 11 组提交包。下列 Bash 命令从**提交包的 lab2_1 目录**开始执行。将 COURSE 换成刚解压、尚无 build 的课程 lab2_1 目录绝对路径。为节约空间，各配置共用原包的只读测试输入。运行期间请保留原包。

## 六种配置

| 名称 | MUL_BITS | FORWARD | REFILL_BYPASS | PREDICT |
| --- | ---: | ---: | ---: | ---: |
| compact | 4 | 0 | 0 | 0 |
| bypass | 4 | 1 | 0 | 0 |
| refill | 4 | 1 | 1 | 0 |
| predict | 4 | 1 | 1 | 1 |
| wide | 16 | 1 | 1 | 1 |
| parallel | 64 | 1 | 1 | 1 |

四个常量位于 verilog/pipeline.v。MUL_BITS 为每拍处理的乘数位数，4 和 16 分别需要 16 拍和 4 拍，64 对应单拍并行乘法器。后三列依次启用 EX/MEM 向 ID 的前馈、取指回填同拍旁路、直接跳转和后向条件分支静态预测。FORWARD 为 0 时保留课程寄存器文件本身的 WB 同拍旁路。各配置均用同一份 dse/rtl.f 进行仿真和综合。

```bash
source /etc/profile.d/eda.sh
set -e
COURSE=/absolute/path/to/lab2/lab2_1
SUB=$PWD
WORK=$(mktemp -d)
echo "$WORK"
run_one() (
  name=$1
  mkdir "$WORK/$name"
  cd "$WORK/$name"
  ln -s "$COURSE"/{golden_result,test_progs,tools} .
  cp -r "$COURSE"/{testbench,verilog,run,dse,Makefile,sys_defs.vh} .
  cp "$SUB"/verilog/*.v verilog/
  cp "$SUB/dse/rtl.f" dse/rtl.f
  sed -i \
    -e "s/localparam MUL_BITS = 64;/localparam MUL_BITS = $2;/" \
    -e "s/localparam FORWARD = 1;/localparam FORWARD = $3;/" \
    -e "s/localparam REFILL_BYPASS = 1;/localparam REFILL_BYPASS = $4;/" \
    -e "s/localparam PREDICT = 1;/localparam PREDICT = $5;/" verilog/pipeline.v
  make test NAME="$name" >test.log 2>&1
  tail -3 test.log
  summary=$(find build/sim/vcs -name summary.json -print -quit)
  make dse SIM_SUMMARY="$summary" DSE_ARGS="--name $name" >synthesis.log 2>&1
  tail -4 synthesis.log
)
run_one parallel 64 1 1 1
run_one compact   4 0 0 0
run_one bypass    4 1 0 0
run_one refill    4 1 1 0
run_one predict   4 1 1 1
run_one wide     16 1 1 1
```

只验收最终设计时运行至 `run_one parallel 64 1 1 1` 即可。实验环境自带 sys_defs.vh、regfile.v、icache.v 和 cachemem.v，提交包保留清单中的引用。请按原始字节解压和复制，避免编辑器自动转换换行符影响 SHA-256。

## 结果核对

- results/overview.csv 按上表顺序汇总参数及指标。每项均须 56/56 且综合 summary.json 的 eligible 为 true。比较前核对所有配置的 comparison_fingerprint 和 validation_fingerprint 分别相同。
- results/配置名/sim/ 下含完整 summary.json、cases.csv、入口 test.log 及按程序名分段合并的 56 份 sim.log。等权 mean_cpi 为每例 cycles/instructions 的算术平均。badnewarr、badsub、bubble、char_at_test 按官方预期以状态 3 结束，其余为状态 2。
- results/配置名/dse/ 下含 summary.json、summary.csv、run_manifest.json、综合入口日志、面积与关键路径等原始报告。run_manifest.json 的 simulation_summary.sha256 绑定同一配置的 sim/summary.json。原日志的绝对路径、时间戳和随机后缀会随运行改变，无需复用原服务器路径。
- 默认实现另在全新解压的原包中直接覆盖六个 RTL 及文件清单，通过全量测试并比对 cases.csv。

## Verdi 波形

```bash
cd "$WORK/parallel"
make test NAME=waves WAVES=1 TEST_ARGS='--case 05-loop --case 12-copy'
for p in 05-loop 12-copy; do
  vcd2fsdb build/sim/vcs/waves_*/cases/"$p"/pipeline.vcd -o "$p.fsdb"
done
verdi -ssf 05-loop.fsdb
# 关闭上一窗口后
verdi -ssf 12-copy.fsdb
```

在 testbench.pipeline_0 中观察 clock、pc、redirect、d_valid、x_valid、committing（05-loop，2598–2655 ns）。访存图观察 data_cmd、mem2proc_response、memory_access.pending、mem2proc_tag、d_wait、w_value（12-copy，210–265 ns）。报告中 response 与 return_tag 分别是 mem2proc_response 与 mem2proc_tag 的显示别名，数值按无符号十进制显示。
