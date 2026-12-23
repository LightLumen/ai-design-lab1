# Lab 2-2 卷积加速核复现说明

在 XLab 上解压官网原始 lab2.zip 和第 11 组提交包。以下命令从提交包内 lab2_2 目录执行。将 COURSE 改成官网原包中 lab2_2 目录的绝对路径。每个配置复制一份干净的课程工程，使用课程自带的测试平台、脚本、工艺库及约束。原版工程目录下应尚未生成 build 目录。

```bash
source /etc/profile.d/eda.sh
set -e
COURSE=/absolute/path/to/lab2/lab2_2
SUB=$PWD
WORK=$(mktemp -d)
for n in 1 2 6 8 9 18; do
  (
    cp -r "$COURSE" "$WORK/lanes$n"
    cd "$WORK/lanes$n"
    cp "$SUB/run/conv.f" run/conv.f
    cp "$SUB/dse/rtl.f" dse/rtl.f
    sed "s/integer LANES  = 18/integer LANES  = $n/" "$SUB/src/conv_accel.v" > src/conv_accel.v
    make vcs
    grep -E '^\[FRAME\] C(09|10)' build/vcs/sim.log
    python3 dse/dse.py run --name "lanes$n" --param "LANES=$n"
  )
done
echo "$WORK"
```

提交源码的默认并行度为 18。只复验最终设计时可把循环列表改成 18。每次仅改 LANES 的默认值，确保公开 TB 实例和综合入口选中同一架构；八个功能参数均由原始课程环境指定。每个配置完成全部十例仿真后才执行综合。原始综合汇总中的 functional_test 字段描述综合入口本身的行为，全量实测结果见对应的 sim.log。

results/lanesN 下的 sim.log 由 VCS 生成，summary.json、summary.csv、run_manifest.json、area.rpt、timing.rpt 和 gates.rpt 由课程 DSE 入口与 Genus 生成。results/lanes18/xrun.log 是附加的 Xcelium 全量交叉验证。results/overview.csv 汇总三个 benchmark 帧及其算术平均值。run_manifest.json 中记录的 src/conv_accel_tb.sv 来自官方原包；随包的综合清单仅列出实现文件。核对 SHA-256 时保留 Linux LF 换行。

## 波形复现与读图

在上面生成的 lanes18 目录运行。一次全量仿真可以同时生成所有实例的 VCD，并保留 10 例的日志。用例名前缀均为 `conv_accel_tb`。全量波形较大时，可另开一个干净目录用 `make vcs CASE=C03 WAVES=1` 查看单例，避免覆盖全量 sim.log。

```bash
cd "$WORK/lanes18"
cp build/vcs/sim.log full_sim.log
make vcs WAVES=1
vcd2fsdb build/vcs/conv_accel.vcd -o conv.fsdb
verdi -ssf conv.fsdb
```

报告第 5、6 页为本地 Icarus VCD 的实际时间戳，第 10 页为原 VCS 单例仿真的 Verdi 截图。按 ns 显示时间，仿真精度 1 ps，时钟 10 ns。输出数据和部分和按有符号十进制读数。用上升沿前的 `rst_n out_valid out_ready out_data` 判断传输，用沿后的 `busy out_valid done` 判断状态变化。公开测试平台在沿前、沿后各 1 ns 进行相应检查。

| 图号 | 实例与窗口（ns） | 信号和核对点 |
| --- | --- | --- |
| 3 | c02，1007–1073 | clk、start、dut.tap_group、dut.partial_sum、out_valid、out_ready、out_data、done。1035、1055 ns 接收 524288、−520192。 |
| 4 | c03，1178–1263 | clk、start、busy、out_valid、out_ready、out_data。1195 ns 接受 start，1235 ns 首次接收 16833。附录窗口为 1175–1268。 |
| 5 | c03，2396–2474 | clk、busy、out_valid、out_ready、out_data、done。2410–2440 ns 下游未就绪，2445 ns 接收 846，2455 ns 接收 940，done 仅在 2455–2465 ns 为高。附录窗口为 2376–2476。 |
| 6 | c05，452–538 | clk、rst_n、busy、out_valid、out_ready、out_data、done。510 ns 拉低 rst_n，515 ns 上升沿取消旧帧，done 保持为低。重载后可在 955–1075 ns 观察第二帧。 |

对照 c09 的 1195–2095 ns。90 次传输连续发生，故用时 90 拍。c03 第 1 帧也交付 90 项，但额外停顿 36 拍，不能把它计入三帧基准。
