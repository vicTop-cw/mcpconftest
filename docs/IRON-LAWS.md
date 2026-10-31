---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 9f2a11add43fbf12a546606fb2b962ab_c2408e5dcbde11f1898e525400248c00
    ReservedCode1: fuZ6XvPtmKng3w8GULuvQc55CJ2d2P5g/NsuY1060ijyEjoBj9rPpksO32reqcbT/xE0h8RMbQydhIKRmw8GFOT494Gst2lYDX820dGTdOwnwuUYl8R97yH2KaK7iq1WnmKIV1tw5gnRKY5H7ZPmPR872eBBK5yYCY4jr4dnYRHMp7hqPw4sMYgeXfI=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 9f2a11add43fbf12a546606fb2b962ab_c2408e5dcbde11f1898e525400248c00
    ReservedCode2: fuZ6XvPtmKng3w8GULuvQc55CJ2d2P5g/NsuY1060ijyEjoBj9rPpksO32reqcbT/xE0h8RMbQydhIKRmw8GFOT494Gst2lYDX820dGTdOwnwuUYl8R97yH2KaK7iq1WnmKIV1tw5gnRKY5H7ZPmPR872eBBK5yYCY4jr4dnYRHMp7hqPw4sMYgeXfI=
---

# mcpconftest 自研铁律（IRON LAWS）

> 版本：v2.0（2026-10-31，对应 mcpconftest v0.10.0；v1.0 于 2026-10-19 定稿）
> 定位：mcpconftest 是给 AI 用的协议合规验证工具，人类一般不直接看产物。因此"明面铁律"必须机器可执行、可自证；人类信任靠机器自证而非文档。
> **本文件只写"当场真在跑的规则"。** v1.0 里有三条声称的门禁其实不存在（L2 双端 diff、语料覆盖率阈值、`--fixture` 开关），v2.0 逐条改为可跑命令，并把不修的冲突另立台账。
> 配套：[docs/verdict-model.md](verdict-model.md)（判定机制）、[docs/constraint-model.md](constraint-model.md)（版本/能力/状态约束）、[docs/criterion-conflicts.md](criterion-conflicts.md)（冲突台账）、[docs/contrast-cases.md](contrast-cases.md)（逐类对照案例）。

本文件是 mcpconftest 的**流程纪律依据**；**协议判据本身在 `specs/**/spec.json`**。
两者冲突时规范优先（R8）。每条铁律包含：**定义 / 判定规则 / 自检命令 / 违反后果**。

---

## R1 — 失败三分（HARD / SOFT / SKIP_WITH_REASON）

**定义**：检查结果不允许模糊的 fail / skip。失败分硬违（HARD，阻断 pass 结论）与软违（SOFT，计入报告不阻断）；跳过必须带原因，无原因跳过是无效结果。

**判定规则**：
- `CheckResult.hard = true` 的 Fail = HARD；`hard = false` 的 Fail = SOFT。
- Skip 只有 `skip_reason` 非空才有效；空原因 Skip ⇒ 整轮 `inconclusive`。
- 约束不满足（版本 / 能力 / 会话阶段 / 传输 / 后端）由 `gate_applies()` 产出带原因 Skip，**既不判 pass 也不判违规**。
- 旧构造 `CheckResult::fail` / `::skip`（空原因）仍兼容但不得新增使用。

**自检命令**：
```bash
moon test --target js && moon test --target native    # 40 项目测，含 hard/soft/skip 三态与判定核配对用例
moon run cmd -- run --fixture --report temp/fx && python - <<'EOF'
import json,sys
r=json.load(open("temp/fx/report.json",encoding="utf-8"))
bad=[x["name"] for x in r["results"] if x["severity"]=="skip" and not x.get("skip_reason")]
print("unreasoned skips:", bad); sys.exit(1 if bad else 0)
EOF
```

**违反后果**：存在 HARD 或无效 SKIP 仍输出 pass ⇒ 把不合格协议判成合规，发布阻断（P0）。

---

## R2 — 规格即判据（报告携带**内容实算**的规格指纹）

**定义**：任何报告必须声明"本次判定依据哪一版规格"。依据 = 规格树联合指纹 + 观测到的协议版本。指纹缺失或与实际规则不符的报告无效。

**判定规则**：
- 每条 spec.json 的 `fingerprint` 必须等于对其 `norm + applies + decision` 规范化文本的 SHA-256（`spec_canonical_text` → `spec_fingerprint_compute`）。**不再**是"把手抄常量再哈希一次"（那是自证循环）。
- `Report.spec_fingerprint` 由 `build_report()` 自动填充；JSON/MD/HTML 三端输出，JUnit 头注释携带。
- `Report.protocol_version` 是判定依据版本；`Report.observed_protocol_version` 是服务器实际协商值，未观测到时显式写 `not observed`，禁止把假设当实测。

**自检命令**：
```bash
moon run cmd -- verify-specs                     # 逐条重算并比对，漂移即红（门禁 G3）
python scripts/seal_spec_fingerprints.py          # 规则确有变更时重封指纹（取引擎输出，脚本不自算）
```

**违反后果**：报告无法回答"是哪版判据判的" ⇒ 判据被改后旧报告不可追溯，发布阻断（P0）。

---

## R3 — 实现 ↔ 规格双向闭合（以派发点点名，不做子串匹配）

**定义**：每个检查在派发执行前必须点名它的 `check_id`；规格里没有的判定 = 违规实现；规格里有而从未派发的 = 未实现。

**判定规则**：
- 绑定关系是运行期那一句：`gated_check("<check_id>", session, async fn() { check_x(session) })`（`src/lib/probe.mbt`）。
- 正向：每个 `gated_check` 点名的 check_id 必须有 spec.json，且 `decision.hard` 非空、`applies` 存在、`norm.rule` 非空。
- 反向：`specs/manifest.json` 登记的每个 check_id 都必须被某处 `gated_check` 派发。
- 规格树存在但本 check_id 无 spec ⇒ 运行期判 HARD（"规格缺失，判定不可执行"）；整个规格树不可读（发行包）⇒ 不门控，不因此判违规。
- 旧的 `mcpcf.*` 内部工具 id 不入规格树（自实现 OpsEngine 工具面，非协议检查项）。

**自检命令**：
```bash
pwsh -File scripts/verify-specs.ps1     # 双向闭合 + 判据/约束字段齐备（门禁 G7）
moon run cmd -- list-checks | head -3   # 28 项，逐项带指纹
```

**违反后果**：出现"规格没有的判定"或"规格要求的检查没实现"，合规结论不可信（P0）。

---

## R4 — 改一验三（判据变更的三重前置门）

**定义**：改动 `specs/`、`corpus/` 或判定逻辑，必须同时过三扇门，缺一即发布红：
1. 双端静态检查与单测全绿（js + native）；
2. 规格指纹重封且无漂移；
3. 对照案例执行门全对（每类合法侧判合法、违规侧判违规）。

**判定规则**：由 `scripts/ci.sh` 与 `scripts/verify-iron-laws.ps1` 承担，且**这两者都在 CI 里跑**（v1.0 曾声称由 `ci.sh` 承担而实际未跑相应脚本）。`ci.sh` 使用 `set -euo pipefail`，不再用管道或 `|| true` 吞退出码。

**自检命令**：
```bash
bash scripts/ci.sh
pwsh ./scripts/verify-iron-laws.ps1
```

**违反后果**：未经三验的判据变更直接发布，规格漂移与回归失控（P0）。

---

## R5 — 验证器被验证（fixture 预期快照 + 指纹锁定）

**定义**：mcpconftest 自身的检出能力必须与已声明的预期一致；预期变化只能显式提交，禁止静默漂移。

**判定规则**：
- 实跑 `--fixture` 的 `verdict` 与 pass/fail/skip/warn 计数与 `scripts/fixture-expected.json` 逐项 diff；
- 快照同时钉住**规格联合指纹**：判据一变而快照未更新 ⇒ 红（把"结果符合预期"与"哪版判据得出的"绑定）；
- `note` 字段必须写明本轮为什么变了（破坏性判据修正的逐项理由）；
- fixture 模式 `--fixture` 的 `GATE:` 判的是**探测器自检轴**（轴1），其 `AXIS2-CONFORMANCE` 读到 NON-COMPLIANT 是预期，不是失败。

**自检命令**：
```bash
moon run cmd -- run --fixture --report temp/fx   # 轴1 MATCHED ⇒ 退出码 0
pwsh -File scripts/verify-fixture.ps1 -ReportJson temp/fx/report.json -ExpectedJson scripts/fixture-expected.json
```
当前基线：`37 pass / 16 fail / 5 skip / 0 warn，total 58，verdict=fail`（v0.9.0 的 38/15 因 C3/C4/C6 三处判据向规范对齐而变，见台账第 3 节）。

**违反后果**：验证器自己退化成"输出生成器"而无人察觉（P0）。

---

## R6 — 结论三态 + 退出码契约（<100% 不标记完成）

**定义**：整轮结论只能取 `pass` / `fail` / `inconclusive`，并且各自对应固定退出码。**没判定出东西永远不算通过。**

**判定规则**（`Report::verdict()` 的求值次序）：
1. 结果集为空 ⇒ `inconclusive`；
2. 存在 `session.not_established`（会话未建立）⇒ `inconclusive`；
3. 存在 HARD Fail ⇒ `fail`；
4. 存在空原因 Skip ⇒ `inconclusive`；
5. 其余 ⇒ `pass`。

退出码：`0` GATE PASS｜`1` GATE FAIL｜`2` CLI ERROR｜`3` INCONCLUSIVE。

**自检命令**：
```bash
moon run cmd -- run --server mcpconftest-no-such-binary; echo "expect 3, got $?"   # 不可判定不得当通过
moon run cmd -- run --fixture; echo "expect 0, got $?"                              # 自检轴
```

**违反后果**：探测侧失败被写成服务器违规（v0.9.0 实测一次产出 31 条假违规），或空运行被读成合规 ⇒ 信任崩塌（P0）。

---

## R7 — 结论必须带轴名（禁止无轴的"全绿"）

**定义**：任何一次运行只允许两条各自命名的结论轴；任何"绿/通过"字样必须指明是哪一条轴绿。

**判定规则**：
- 轴1 `AXIS1-SELFTEST`：探测器自检（`MATCHED` / `MISMATCHED` / `NOT-APPLICABLE`）；
- 轴2 `AXIS2-CONFORMANCE`：服务器合规（`COMPLIANT` / `NON-COMPLIANT (n HARD)` / `INCONCLUSIVE (n 未判定)`）；
- 汇总只有一行 `GATE: PASS|FAIL|INCONCLUSIVE`，其含义由当轮模式唯一决定；
- 字符串 `ALL GREEN` 既不得出现在 CLI 输出中，也不得留在源码里（v0.9.0 用它同时表示两轴，
  导致"横幅说绿、退出码说失败"）；端到端活体夹具的横幅同批改名为 `E2E-SELFTEST: MATCHED|MISMATCHED`。

**自检命令**：门禁 G6 直接断言以上各点（`scripts/verify-iron-laws.ps1`：一次运行的输出必须含
`AXIS1-SELFTEST`/`AXIS2-CONFORMANCE`/`GATE:` 且不含 `ALL GREEN`；`src/` 与 `cmd/` 下的 `.mbt`
出现 `ALL GREEN` 即红，门禁脚本自身写着该字符串做断言、不在扫描面内；不可达服务器必须退出码 3），
`scripts/ci.sh` 的"判定轴回归门"在 Linux job 上复跑一遍。

**违例对照**：往任意 `src/lib/*.mbt` 追加一行含 `ALL GREEN` 的注释 ⇒ G6 回执
`ambiguous banner still in source: src\lib\version.mbt:13`（命令回执原样，PowerShell 给出的是 Windows 反斜杠路径；当时该文件 11 行，控制注释追加后落在第 13 行，故此数字不是可解析的代码引用）、整串 `1 FAILED (9/10)`、退出码 1；
撤销注释后复跑回到 `10/10`。注释不影响编译，故这一红只能由本条判据造成。

**违反后果**：门禁使用者把"探测能力自检通过"读成"被测服务器合规"，即本次赛事初审指出的实质冲突（P0）。

---

## R8 — 目标规范优先，冲突入账不静默

**定义**：自研铁律管流程，不管协议内容。协议内容以 MCP 规范（当前判定依据：2026-07-28）为准。两者冲突时**规范优先**，且冲突必须登记。

**判定规则**：
- 每条冲突在 [docs/criterion-conflicts.md](criterion-conflicts.md) 有一行：规范怎么说 / 代码怎么做 / 裁决 / 落点；
- 已修条目（C1–C15）按 R5 显式改快照 + L5 示警；
- 入账不修条目（K1–K4）必须说明"为什么不当场改"，并保证现状不假绿（弱判据只能导致 Fail + 证据，或带原因 Skip，绝不静默 Pass）；
- **禁止为了变绿而**：删对照案例、把 HARD 子句降为 SOFT、新增无原因 skip、在用例文件里写期望、或放宽 `verify-*` 门禁本身。

**自检命令**：
```bash
moon run cmd -- verify-corpus   # 判据若被改弱，违规侧立刻判不成 fail（门禁 G4）
```

**违反后果**：判据与规范长期背离且无人知情，工具从"合规验证器"退化为"给自己盖章"（P0）。

---

## 门禁步骤总览（一键自检）

```powershell
pwsh ./scripts/verify-iron-laws.ps1
```

| 步骤 | 对应铁律 | 实际做的事（都能失败） |
|---|---|---|
| G1 ×2 | R4 | `moon check --target js` / `--target native`，取退出码且输出不得含 `Error:` |
| G2 ×2 | R4 | `moon test --target js` / `--target native`，退出码 0 且 `failed: 0` |
| G3 | R2 | `moon run cmd -- verify-specs`：指纹对规则内容实算，漂移即红 |
| G4 | R8/R1 | `moon run cmd -- verify-corpus`：56 条对照案例逐条判对并点名命中子句 |
| G5 | R5 | `moon run cmd -- run --fixture` 退出码 0（轴1）+ `verify-fixture.ps1` 快照与指纹 diff |
| G6 | R7/R6 | 断言分轴结论行存在、`ALL GREEN` 在输出与 `src/`+`cmd/` 源码面都不复现、不可达服务器 ⇒ `GATE: INCONCLUSIVE` 且退出码 3 |
| G7 | R3 | `verify-specs.ps1`：派发点 ↔ 规格双向闭合 |
| G8 | R4 | 同一批对照案例在 js 与 native 汇总读数非空且逐字相同（双端共识） |

CI 落点：`.github/workflows/ci.yml` 与 `.gitcode/workflows/ci.yml` 的 `iron-laws` job 跑 `verify-iron-laws.ps1`，
`spec-gates` job 跑 `verify-specs` + `verify-corpus`，`e2e` job 跑 `bash scripts/ci.sh`。

`scripts/ci.sh` 里还多一步 **对照案例文档新鲜度门**：重跑 `scripts/gen_contrast_doc.py` 后
`git diff --quiet -- docs/contrast-cases.md` 必须为真（生成物与落盘内容逐字相同），找不到 python 时**直接红而不静默跳过**。
成对对照实测：往 `docs/contrast-cases.md` 追加一行手工内容 ⇒ `git diff --quiet` 返回 1（门红）；
重跑生成器 ⇒ 返回 0（门绿，且 `wrote docs/contrast-cases.md: 28 checks, 56 cases, 633 lines`）。

## 已知工具链交互缺陷与绕行（本机实测，非本项目判据）

**现象**：`moon test --target native` 的测试可执行文件以 `0xc0000374`（进程内堆损坏）退出，
moon 把它报成 `Failed to run the test: …\lib.blackbox_test.exe`，并钉在
`src/lib/constraints_test.mbt:359 "session_observes_announcement"`。

**A/B 对照（每条各实测多次）**：
| 编排 | 结果 |
|---|---|
| `moon check --target native` 紧接 `moon test --target native` | 崩 2/2（`ci.sh` 旧编排下 3/3） |
| `moon check --target native` → `moon test --target js` → `moon test --target native` | 绿（`Total tests: 40, passed: 40`） |
| 删掉 `_build/native/debug/test` 后单独 `moon test --target native`（含重新链接） | 绿 40/40 |
| 单独 `moon test --target native -f session_observes_announcement` | 绿 3/3 |

**结论（措辞按计数收窄）**：这是 MoonBit 0.1.20261016 + MSVC 在 Windows 上的**偶发**测试进程崩溃，
"同一 target 的 check 紧接 test"会把触发率抬高（定向 2/2、旧 `ci.sh` 编排链内 3/3，合计 5/5），
但**不是充分条件**——隔开编排后仍出现 1 次（`verify-iron-laws.ps1` 的 G1×2→G2×2 顺序下 5 轮里 1 红，
回执 `exit=-1 failed=0`）；单独跑 `moon test --target native` 7 次全绿。故不能宣称"改编排即修好"。

**两层绕行（都已落地）**：
1. `scripts/ci.sh` 改为"先 check 两个 target，再 test 两个 target"（降低触发率，脚本内写明原因）；
2. 门禁 G2 只在**崩溃签名**（`Failed to run the test` / `0xc0000374` / `exited with exit code`）
   且 `failed == 0` 时重跑一次取证，回执留下 `[retried after toolchain crash]` 标记；失败原因行会被打印出来。

**这个重试不会掩盖真判红（成对对照实测）**：把 `src/lib/constraints_test.mbt` 里
`scalar_text(boolean(true)) == "true"` 改成 `"True"` ⇒ 回执
`[FAIL] G2 moon test (js) :: exit=2 failed=1`、`[FAIL] G2 moon test (native) :: exit=2 failed=1`、
`IRON LAWS: 2 FAILED (8/10)`，且整份日志里 `[retried after toolchain crash]` 出现 0 次
（分类谓词另用真实崩溃日志与纯 `failed: 1` 文本各验一次：True / False）。撤销该行后复跑回 `10/10`。

**不掩盖**：崩溃不产生 `failed: N`，`set -e` 直接把链断掉（旧编排下 `CI_EXIT=127`）；
本条的 `windows-latest` job 在 GitHub 与 GitCode 两边都会遇到，所以绕行进了门禁而不是只写在文档里。

## 版本与维护

- 修改本文件必须同步 `scripts/verify-iron-laws.ps1` 的步骤说明；任何一条铁律不可在没有可跑自检命令的情况下存在。
- v2.0（2026-10-31）：新增 R7（轴名）与 R8（规范优先）；R2 指纹改为内容实算；R3 绑定改为派发点点名；R4/R5 门禁真正进 CI；删除 v1.0 中三条并无实现对应的声称（L2 双端 diff、语料 80% 阈值、`--fixture` 开关）。
- 本文 v2.0 对应 mcpconftest v0.10.0。
*（内容由AI生成，仅供参考）*
