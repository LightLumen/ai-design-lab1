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

运行以下命令可单独查看 C03 的背压和末次握手波形。全量日志使用独立文件保存，避免单例覆盖。

```bash
cd "$WORK/lanes18"
cp build/vcs/sim.log full_sim.log
make vcs CASE=C03 WAVES=1
vcd2fsdb build/vcs/conv_accel.vcd -o c03.fsdb
verdi -ssf c03.fsdb
```

观察 conv_accel_tb.c03 的 clk、busy、out_valid、out_ready、out_data 和 done。将 out_data 设为有符号十进制。第 1 帧在 2410–2440 ns 期间 out_ready 为低，待接收值 846 保持至 2445 ns。2455 ns 接收末值 940，done 拉高一周期。
