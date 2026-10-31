#!/usr/bin/env bash
# mcpconftest CI gate — 每一步都必须能失败（曾出过的问题：`moon check | tail -1` 的
# 退出码是 tail 的，`|| true` 把 moon test 的红灯吞掉，于是门禁只存在于口头）。
#   1) moon check 0 错误（js + native）
#   2) moon test 全绿（js + native，failed 必须为 0）
#   3) L4 规格内容指纹无漂移（CLI 实算）
#   4) L3 对照案例执行门（CLI 回放 corpus pass/fail）
#   5) R3 实现<->规格双向闭合（PowerShell，可选：无 pwsh 时明确跳过并说明）
#   6) R5 fixture 快照 diff（自检轴退出码 0 + 计数与快照一致）
#   7) 判定轴回归门：不得出现无轴名的 ALL GREEN；空运行必须 INCONCLUSIVE(3)
set -euo pipefail
cd "$(dirname "$0")/.."

# 编排：先做完两个 target 的 check，再做完两个 target 的 test。
# 不要写成 per-target 的 `check $t; test $t`：在本机（MoonBit 0.1.20261016 + MSVC）实测，
# `moon check --target native` 紧接 `moon test --target native` 会让测试可执行文件以
# 0xc0000374（进程内堆损坏）退出并钉在 constraints_test.mbt:359（2/2 复现）；
# 中间隔开一步（先跑 js 测试）即 40/40 绿。这是工具链增量状态交互，不是本项目的判据。
for target in js native; do
  echo "== moon check ($target) =="
  moon check --target "$target"
done

for target in js native; do
  echo "== moon test ($target) =="
  moon test --target "$target" | tee /tmp/mcpconftest-test-$target.log
  if grep -qE "failed: [1-9]" /tmp/mcpconftest-test-$target.log; then
    echo "GATE FAIL: moon test ($target) reported failures"
    exit 1
  fi
done

echo "== L4 spec 内容指纹（verify-specs）=="
moon run cmd -- verify-specs

echo "== L3 对照案例执行（verify-corpus）=="
moon run cmd -- verify-corpus

echo "== e2e fixture =="
moon run cmd/e2e

echo "== L2 双端共识（js 与 native 对同一批对照案例判得一致）=="
JS_SUM="$(moon run --target js cmd -- verify-corpus | grep -E 'mismatch=[0-9]+ missing=[0-9]+ rules=[0-9]+')"
NAT_SUM="$(moon run --target native cmd -- verify-corpus | grep -E 'mismatch=[0-9]+ missing=[0-9]+ rules=[0-9]+')"
echo "  js    : $JS_SUM"
echo "  native: $NAT_SUM"
# 两侧读数必须存在且相同：空串对空串也"相同"，那是恒绿判据，不是门禁。
if [ -z "$JS_SUM" ] || [ -z "$NAT_SUM" ]; then
  echo "GATE FAIL: L2 读数缺失（verify-corpus 未输出 mismatch=… rules=… 汇总行）"
  exit 1
fi
if [ "$JS_SUM" != "$NAT_SUM" ]; then
  echo "GATE FAIL: L2 双端判据结论不一致"
  exit 1
fi

if command -v pwsh >/dev/null 2>&1; then
  echo "== R3 实现<->规格双向闭合 =="
  pwsh -File scripts/verify-specs.ps1
else
  echo "NOTE: pwsh 不可用，R3 闭合门在本机跳过（CI 的 windows job 会跑）"
fi

echo "== R5 fixture 快照 diff =="
TMP_R="$(mktemp -d)"
set +e
moon run cmd -- run --fixture --report "$TMP_R"
fx_code=$?
set -e
if [ "$fx_code" -ne 0 ]; then
  echo "GATE FAIL: fixture 自检轴退出码 $fx_code（期望 0=探测器按预期检出）"
  rm -rf "$TMP_R"
  exit 1
fi
pwsh -File scripts/verify-fixture.ps1 -ReportJson "$TMP_R/report.json" -ExpectedJson scripts/fixture-expected.json
rm -rf "$TMP_R"

echo "== 判定轴回归门 =="
AXIS_OUT="$(moon run cmd -- run --fixture --report "$(mktemp -d)" 2>&1 || true)"
if printf '%s' "$AXIS_OUT" | grep -q 'ALL GREEN'; then
  echo "GATE FAIL: 歧义横幅 ALL GREEN 复现（必须分轴命名）"
  exit 1
fi
printf '%s' "$AXIS_OUT" | grep -q 'AXIS2-CONFORMANCE' || { echo "GATE FAIL: missing AXIS2-CONFORMANCE line"; exit 1; }
BAD_DIR="$(mktemp -d)"
set +e
moon run cmd -- run --server mcpconftest-no-such-binary --report "$BAD_DIR" >/dev/null 2>&1
bad_code=$?
set -e
rm -rf "$BAD_DIR"
if [ "$bad_code" -ne 3 ]; then
  echo "GATE FAIL: 无法建立会话时退出码应为 3(INCONCLUSIVE)，实得 $bad_code"
  exit 1
fi

echo "CI: ALL GATES PASS"
