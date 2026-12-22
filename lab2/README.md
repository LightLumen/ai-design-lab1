# Lab 2 · 第 11 组

[教学网提交包](Lab2_Report_team11.zip) · [实验报告](Lab2_Report_team11.pdf) · [课程要求](https://aiarchpku.com/2026Fall/project/la2.html) · [课程原包](https://aiarchpku.com/2026Fall/project/lab2.zip)

| 任务与默认配置 | 全量测试 | 平均性能 | 面积（µm²） | 最差余量 | 复现与原始记录 |
| --- | --- | ---: | ---: | ---: | --- |
| 五级 CPU · parallel | VCS 56/56 | 2.859462 CPI | 148,769.461 | +19.121 ns | [操作步骤](lab2_1/REPRODUCE.md) · [6 个配置](lab2_1/results/overview.csv) |
| 卷积核 · LANES=18 | VCS 和 Xcelium 各 10/10 | 90 周期/帧 | 22,114.019 | +3.887 ns | [操作步骤](lab2_2/REPRODUCE.md) · [6 个配置](lab2_2/results/overview.csv) |

两项均在课程 XLab 运行。CPU 全量验证与综合在 17 号服务器，卷积核全量验证与综合在 18 号服务器。另在 17 号服务器以全新课程包复测两项默认配置。提交包只包含报告、待覆盖的源码与清单、复现说明和实测证据。请先解压课程原包，按相对路径覆盖学生文件，保留原有的支持模块、测试平台、程序、工艺库及约束。报告第 9 页给出默认配置的完整命令。

### 附加核查

以下文件仅供复核，不在教学网提交包内。从本目录运行以下命令，使用 Python 3.8 或更新版本逐组核对源码和测试输入摘要、原始日志、汇总、面积和时序报告，并重新计算 Pareto 前沿。传入官网下载的原始 ZIP，无需先解压。此检查不运行 EDA 工具。

```bash
python3 verification/audit.py /absolute/path/to/lab2.zip
```

[额外的 CPU 定向测试](verification/check.py)在 18 号服务器上核对 4,816 条提交记录，并在 17 号服务器上复测，覆盖运算、分支、链接寄存器与异常停止。[日志](verification/checks.log)中五项均通过。要复现，在已按上面步骤覆盖默认 RTL 的 XLab 原包中，使用单独的临时工作目录，避免影响课内结果。

```bash
source /etc/profile.d/eda.sh
set -e
CHECK="$PWD/verification/check.py"
CPU=/absolute/path/to/lab2/lab2_1
WORK=$(mktemp -d)
cd "$WORK"
cp -r "$CPU"/{sys_defs.vh,verilog,dse,testbench} .
vcs -full64 -sverilog -top testbench +incdir+. sys_defs.vh -f dse/rtl.f testbench/mem.v testbench/testbench.sv -o simv
python3 "$CHECK"
```

[Verdi 截图脚本](verification/capture.tcl)使用两份复现说明中的波形。将 05-loop.fsdb、12-copy.fsdb 和由 C03 得到的 conv.fsdb 放进同一目录，在有图形显示的 XLab 中从该目录运行 `verdi -play /absolute/path/to/capture.tcl`。脚本按报告设置时间窗口与信号名称，生成四张 PNG 后退出。
