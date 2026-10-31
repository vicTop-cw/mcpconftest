---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 9f2a11add43fbf12a546606fb2b962ab_c38ec835cbde11f1b307525400393706
    ReservedCode1: QZdcZq9DCh+0ylg1vFRC96julOc7pjp69NcpEW9yCQA4Rhz0KS8dloucXGq2AMpkgMPpTl0HHsD0KlGWh1Cezz2l0BM2gQqBIgsHoqOx2cfL8l1kZpErINpvQPfC+Ri7ixrXq6uK0k32HVGeNN2jTFDp0Zf80rh2gr8mHuZ+VTytjc346hCobLNbK8g=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 9f2a11add43fbf12a546606fb2b962ab_c38ec835cbde11f1b307525400393706
    ReservedCode2: QZdcZq9DCh+0ylg1vFRC96julOc7pjp69NcpEW9yCQA4Rhz0KS8dloucXGq2AMpkgMPpTl0HHsD0KlGWh1Cezz2l0BM2gQqBIgsHoqOx2cfL8l1kZpErINpvQPfC+Ri7ixrXq6uK0k32HVGeNN2jTFDp0Zf80rh2gr8mHuZ+VTytjc346hCobLNbK8g=
---

# mcpconftest 变更日志

## 0.10.0 (2026-10-31)

> **破坏性变更（判据语义）** — 本版改变的是**判定本身**，不是新增功能：歧义横幅被拆成两条命名轴、
> 退出码契约新增 `3=INCONCLUSIVE`、"连不上即一堆违规"改判"不可判定"、规格的 `applies` 约束开始
> 真执行（不满足 ⇒ 带原因 skip 而非 pass/违规）、指纹从"哈希手抄常量"改为"对规则内容实算"、
> 语料门从"数目录 + 百分比阈值"改为"执行 56 条对照案例并判对"。
> 按 `docs/VERSIONING.md`（影响验证行为的变更必 bump MINOR）走 0.9.0 → **0.10.0**，并按 **L5**
> 在此显式示警。同一变更已提交进预期快照 `scripts/fixture-expected.json`（其 `note` 字段记录了三处
> 向规范对齐的判据修正与计数漂移原因：pass 38→37、fail 15→16、skip 成员变化但总数仍 5）；
> 复核判据的下游脚本与报告需重新对齐，旧报告的 "ALL GREEN / 退出码" 语义不可与新版本直接比较。

- **判定轴拆分（驳回点 1：横幅与结论互相打脸）**：`cmd/main.mbt` 不再打印合并式横幅，改为两条各有
  名字的轴——`AXIS1-SELFTEST`（探测器自检，只在 `--fixture` 有意义：`MATCHED` / `MISMATCHED` /
  `NOT-APPLICABLE`）与 `AXIS2-CONFORMANCE`（服务器合规：`COMPLIANT` / `NON-COMPLIANT (n 项 HARD)` /
  `INCONCLUSIVE (n 项未判定)`），外加唯一一行 `GATE: PASS|FAIL|INCONCLUSIVE`。字符串 `ALL GREEN`
  已从 CLI 输出删除，门禁步 **G6** 断言它不能复现。
- **退出码契约**：`0` GATE PASS · `1` GATE FAIL · `2` CLI ERROR · `3` INCONCLUSIVE（`cmd/main.mbt`
  实现，`docs/verdict-model.md` 成文，CLI 用法行同步打印）。不可判定独占 `3`，CI 无法把
  "判不出来"当成"通过"。
- **`--fixture` 退出码改为 0**：探测器按 `scripts/fixture-expected.json` 快照复现检出即自检通过
  （旧行为是边打印 `ALL GREEN` 边退出 1，自相矛盾）。fixture 的轴2 仍读 `NON-COMPLIANT`——
  它本来就是故意违规样本，这正是它的用途。
- **不可达目标不再编造违规**：`initialize` 一轮出现 timeout/parse 即中止后续检查，记
  `session.not_established` 并保留探测侧超时证据，整轮 `INCONCLUSIVE` + 退出码 3
  （旧行为：对不存在的二进制产出 40 条结论、其中 31 条 HARD"违规"，把修启动命令算成修服务器）。
- **规格从装饰变为可执行（驳回点 2：约束如何被表达与强制）**：`specs/**/spec.json` 新增
  `norm`（`operations` / `protocol_revisions` / `seps` / `rule`）、`applies`（`min_revision` /
  `capability` / `phase` / `transport` / `backends`）、`decision`（`hard` / `soft` / `skip_when`）；
  顶层 `operations` / `preconditions` / `laws` / `version` 四个**没有任何代码读取**的字段被删除。
  引擎消费新字段：`gate_applies()`（约束不满足 ⇒ 带原因 skip，见 `src/lib/constraints.mbt`）与
  `check_assertion()`（逐条求值 hard 子句），派发统一走 `gated_check("<check_id>", …)`
  （`src/lib/probe.mbt`）。约束模型见 `docs/constraint-model.md`。
- **三个新 CLI 子命令（驳回点 3：判定机制 + 合法/违规对照）**：`explain-check <check_id>`
  （从该项规格直出判定机制）、`verify-corpus`（回放全部 56 条对照案例，期望只取自
  `pass/`、`fail/` 目录名，用例无法自证合法）、`verify-specs`（按规则内容重算指纹，漂移即红）。
  `serve` 增加第 4 个原生 MCP 工具 `explain_check`（`run_probe` / `list_checks` / `version` /
  `explain_check`，另有 `mcpcf.*` 七件内部工具）。
- **指纹不再循环**：`specs_fingerprint()` 过去哈希的是手抄在 spec 里的 `fingerprint` 常量，
  现在从规范化规则内容实算（`spec_canonical_text` + `spec_fingerprint_compute`），
  改规则却不重新封签会被检出。封签命令：`python scripts/seal_spec_fingerprints.py`。
- **语料被真正执行**：`corpus/` 旧版只按目录计数（`scripts/verify-corpus.ps1` 默认阈值 60%，
  文档写 80%，申报书写 100%——三者互相矛盾且都不是"判对"）。现在语料门把 28 类 × 合法/违规
  共 56 例灌进规格判据，要求 pass 侧判合法 **且** fail 侧判违规并点名命中子句，
  且在 js 与 native 两个后端跑（门禁 **G4** / **G8**）。**百分比阈值口径全部作废。**
- **门禁接进 CI（不再只在本地打包里跑）**：`scripts/verify-iron-laws.ps1`（G1–G8）成为
  `.github/workflows/ci.yml` 与 `.gitcode/workflows/ci.yml` 的 `iron-laws` job 步骤，
  另有 `spec-gates` job 跑 `verify-specs` + `verify-corpus`；`scripts/ci.sh` 去掉
  `moon check | tail -1`（退出码属于 `tail`）与 `moon test … || true`（吞红灯）两处失效写法，
  改为 `set -euo pipefail` 且每步可失败。
- **报告的协议版本改为观测值**：`Report.protocol_version` 过去恒为字面量 `"2026-07-28"`
  （那是判定依据的规范版本，不是服务器协商出的版本）。现在新增
  `observed_protocol_version`（取自 initialize / server-discover 应答的
  `result.protocolVersion`，`src/lib/session.mbt`），CLI 打印
  `protocol: 2026-07-28 (observed: 2026-07-28)`、报告头打印
  `Protocol: 2026-07-28 (observed: …)`，观测不到时明确写 `not observed`。
- **文档校准**：`README.md` / `docs/USAGE.md` / `docs/INSTALL.md` / `laws/iron-laws.md` 消除
  `ALL GREEN`、旧退出码表、`38/58 pass, 15 fail`、"三个工具"、"CI 比对 list-checks 输出"式铁律、
  以及 v0.9.0/v0.8.0 命令示例；判定机制、约束模型、对照案例分别见 `docs/verdict-model.md`、
  `docs/constraint-model.md`、`docs/contrast-cases.md`；判据与目标规范冲突的登记见
  `docs/criterion-conflicts.md`（目标规范 2026-07-28 优先于自研铁律）。
- **收口复核（同日第二轮）修掉三处"主张比守卫宽"**：
  ① `cmd/e2e/main.mbt` 的 `E2E: ALL GREEN` 横幅改名 `E2E-SELFTEST: MATCHED|MISMATCHED`——
  此前"ALL GREEN 已从代码删除"只在主 CLI 成立，一次 `grep -rn "ALL GREEN" src cmd` 就能打回；
  ② 门禁 G6 加源码面扫描（`src/` + `cmd/` 的 `.mbt` 出现 `ALL GREEN` 即红），并配成对违例对照：
  往 `src/lib/version.mbt` 追加一行含该串的注释 ⇒ 回执
  回执 `ambiguous banner still in source: <注入文件:行号>`（逐字见 `docs/IRON-LAWS.md` R7）、`1 FAILED (9/10)`、退出码 1；撤销后回 `10/10`；
  ③ `docs/verdict-model.md` / `constraint-model.md` / `criterion-conflicts.md` 里
  `file:///absolute/path/E:/…` 形式的死链接全部改为 `路径:行号`，并逐个用"该行真实内容"复核行号
  （修掉五处错锚：`cmd/main.mbt` 的 78→84 与 100→108、`src/lib/probe.mbt` 的 67→68 与 226→230、
  `src/lib/types.mbt` 的 107→108；新锚点均用该行真实内容逐个复核）。
- **对照案例文档新鲜度门新增**：`scripts/ci.sh` 在 L3 之后重跑 `scripts/gen_contrast_doc.py`，`git diff --quiet -- docs/contrast-cases.md` 必须为真，找不到 python 则直接红（不静默跳过）。
  成对对照：手改一行 ⇒ diff 返回 1；重跑生成器 ⇒ 返回 0，且读数 `28 checks, 56 cases, 633 lines`。
- **`scripts/ci.sh` 编排与崩溃分类 + e2e 报告补观测值**：
  ① `moon check --target native` 紧接 `moon test --target native` 时，Windows 上测试进程以
  `0xc0000374`（进程内堆损坏）退出，钉在 `src/lib/constraints_test.mbt:359`——相邻编排 5/5 触发、
  隔开编排仍偶发（5 轮里 1 次，回执 `exit=-1 failed=0`）、单独跑 7/7 绿，所以**不宣称"改编排即修好"**；
  现为"先 check 两 target 再 test 两 target"降低触发率，并**只在崩溃签名且 `failed == 0` 时重跑一次**
  （`ci.sh` 与 `verify-iron-laws.ps1` G2 同一策略，回执留 `[retried after toolchain crash]` 标记）；
  真判红绝不重试——把 `scalar_text(boolean(true)) == "true"` 改成 `"True"` 后回执
  `[FAIL] G2 moon test (js) :: exit=2 failed=1`（双端同红，日志里重试标记出现 0 次），撤销后回 `10/10`。
  ② `cmd/e2e/main.mbt` 自带的 `ProbeRun` 从来没携带协商版本，它写的报告里
  `observed_protocol_version` 永远为空（实测 `mcpconftest-report/report.json` 即为空串、报告头打印
  `observed: not observed`）——现补 `observed` 字段并回填，`moon run cmd/e2e` 后
  `report.json` 的 `observed_protocol_version = "2026-07-28"`、`report.md` 打印
  `Protocol: 2026-07-28 (observed: 2026-07-28)`。现象/A/B/绕行记入 `docs/IRON-LAWS.md`。


复现命令（判据语义、门禁与退出码都由这些命令实跑复核；文档里给出的具体读数以上面几条的实际输出为准）：
`moon check --target js|native` · `moon test --target js|native` ·
`moon run cmd -- run --fixture` · `moon run cmd -- verify-corpus` · `moon run cmd -- verify-specs` ·
`moon run cmd -- list-checks` · `moon run cmd -- explain-check <check_id>` ·
`bash scripts/ci.sh` · `pwsh ./scripts/verify-iron-laws.ps1`。

本机 2026-10-31 实跑读数（双后端一致）：`moon check` js/native 均 `46 warnings, 0 errors`；
`moon test` js/native 均 `Total tests: 40, passed: 40, failed: 0`；
`run --fixture` → `protocol: 2026-07-28 (observed: 2026-07-28)` ·
`severity counts: pass=37 fail=16 skip=5 warn=0 total=58` ·
`verdict: fail` · `AXIS2-CONFORMANCE … NON-COMPLIANT (16 项 HARD 违规)` ·
`AXIS1-SELFTEST … MATCHED` · `GATE: PASS (self-test …)` · 退出码 0；
`verify-corpus` → `cases replayed : 56 / 56` · `mismatch=0 missing=0 rules=28` · `GATE: PASS` · 退出码 0；
`verify-specs` → `spec fingerprint recompute — 28 registered checks` · `GATE: PASS` · 退出码 0；
`list-checks` → `28 items, spec-driven`；
`run --server <不存在的二进制>` → `pass=1 fail=1 skip=1 total=3` · `GATE: INCONCLUSIVE` · 退出码 3。

## 0.9.0 (2026-10-19)

- 实施自研铁律阶段0：新增 `docs/IRON-LAWS.md`（R1-R6 规格化：定义/判定规则/自检命令/违反后果）与 `scripts/verify-iron-laws.ps1`（一键自检骨架）。
- R1：`CheckResult` 新增 `skip_reason` / `hard` 字段与 `hard_fail` / `soft_fail` / `skip_with_reason` 构造函数（旧 `fail` / `skip` 保留兼容）。
- R2：新增 `specs_fingerprint()`（specs 树指纹 SHA-256），`Report.spec_fingerprint` 字段在 `build_report` 填充，JSON/Markdown/HTML 报告输出指纹头。
- R6：`Report.verdict()`（hard Fail → fail；Skip 无原因 → inconclusive；否则 pass），JSON/MD/HTML 输出 verdict；CLI `run` 结束打印 `VERDICT` 且非 pass 退出码非 0。
- 报告 schema 变更（验证行为变更），按 VERSIONING.md MINOR +1。

## 0.9.0 补丁 (2026-10-23)

初审打磨：上次 MoonBit 赛事/项目申报初审被驳回，本轮全量修复四个驳回点。

- **R1 skip 标注修复**（P0）：`src/lib/checks.mbt` 中 20 处 `CheckResult::skip(name, msg)` 旧构造函数（强制 `skip_reason=""`，导致报告显示 "NO REASON"）全部改为 `skip_with_reason(name, msg, reason)`。fixture 实跑验证 5 个 skip 全部带 skip_reason，不再违反 SKIP_WITH_REASON 铁律。
- **门禁全量接通**：`scripts/verify-fixture.ps1` 增强 R1 skip_reason 非空检查（原仅检查计数，不验证 skip 原因）；`scripts/verify-iron-laws.ps1` 注释从"阶段0骨架"校准为"全量门禁已接通"。`verify-iron-laws.ps1` 实测 ALL PASS 7/7（L0-L6：文档完整性 + R2 指纹实算 + R3 双向闭合 170 mapped/7 internal + R5 fixture diff 含 skip_reason 校验）。
- **申报书/文档校准 v0.9.0**：`项目申报书.md` 全面更新——铁律 R1-R6 实施证据、`moon test` 15→20、FIST-Mbt 依赖过时修正（路线 A 已自实现 OpsEngine，移除 fist-mbt 依赖）、§11 结论补铁律门禁 ALL PASS 证据；`README.md` / `docs/INSTALL.md` / `docs/checklist.md` 版本号校准 v0.9.0，消除 v0.6/v0.7.0 过时引用。
- **moonfmt 格式化**：`src/lib/specs.mbt` 经 moon 0.1.20261016 工具链 moonfmt 重新格式化（文档注释换行 + 调用换行），无功能变更。
- 全量自检复跑全绿：`moon check` js/native 0 errors、`moon test` 20/20 双后端、`verify-iron-laws.ps1` ALL PASS 7/7、fixture 38/58 ALL GREEN、e2e ALL GREEN。
*（内容由AI生成，仅供参考）*
