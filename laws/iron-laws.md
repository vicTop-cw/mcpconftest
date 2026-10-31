# mcpconftest Iron Laws

> 本库自身的元规范（对齐 sigmaLang 铁律精神，面向 MCP 协议合规域）。
> 每条铁律都挂在一个**能失败**的门禁步骤上。步骤名一律取自真实产物——
> `scripts/verify-iron-laws.ps1`（G1–G8）、`scripts/verify-specs.ps1`（R3 / L4 两段）、
> `scripts/verify-corpus.ps1`（[L3]）、`scripts/verify-fixture.ps1` 与 CLI 子命令
> `verify-specs` / `verify-corpus` / `explain-check`——不写"人工复核即可"这类不失败的门。
> 细则见 [docs/IRON-LAWS.md](../docs/IRON-LAWS.md)，判定算法见
> [docs/verdict-model.md](../docs/verdict-model.md)，约束执行见
> [docs/constraint-model.md](../docs/constraint-model.md)。

## 优先级（先读这一条）

**目标规范（MCP 2026-07-28）优先于自研铁律。** 铁律是流程纪律，不是协议的一部分；两者冲突时
铁律让路，并把冲突逐条登记到 [docs/criterion-conflicts.md](../docs/criterion-conflicts.md)
（写明"规范怎么说 / 代码现在怎么做 / 裁决 / 落点"）。**禁止静默改弱判据**：任何把 HARD 降为
SOFT、把原判违规改判合法、放宽门控条件的动作，都必须在 CHANGELOG 示警，并在
`scripts/fixture-expected.json` 的 `note` 字段留下原因（见 L5）。

## 五条铁律

| 铁律 | 含义 | 强制手段（真实门禁步骤） | 违反后果 |
|---|---|---|---|
| **L1 规格即真源** | 检查项只能由 `specs/**/spec.json` 装配；每个派发点以 `gated_check("<check_id>", …)` 点名它的规格 | `verify-specs.ps1` **R3 双向闭合**（FWD/REV/DUP）+ CLI `verify-specs`；门禁步 **G7**（闭合）、**G3**（内容指纹） | 实现与规格脱节 ⇒ G7 红，发布阻断 |
| **L2 双端共识** | 同一批对照案例在 js 与 native 上**判据结论逐字相同**（不是清单相同，是判定相同） | `verify-iron-laws.ps1` **G8**：双 target 各跑 `verify-corpus`，比对 `mismatch=… missing=… rules=…` 汇总行，且**两侧读数非空**；`scripts/ci.sh` 有同一道门 | 任一侧红或读数为空（恒绿判据）⇒ G8 红 |
| **L3 有规必有语料** | 每类 1 合法 + 1 违规对照案例，且**被执行判对**；期望取自目录名 `pass/`、`fail/` | CLI `verify-corpus`（56 例全跑）+ 门禁步 **G4**；`verify-corpus.ps1` 打印 `[L3] 对照案例执行: n/56 判对` | MISMATCH / MISS / NO-RULES ⇒ G4 红 |
| **L4 无指纹不发布** | 指纹对**规则内容**实算，存储值 ≠ 实算值即漂移 | CLI `verify-specs` + 门禁步 **G3**（`verify-specs.ps1` 末尾 `[L4]` 段调用同一 CLI） | 打印 `DRIFT <check_id>` ⇒ G3 红，不得发布 |
| **L5 破坏性变更必示警** | 判据/约束变更 = 破坏性变更：bump MINOR + CHANGELOG 示警 + 显式提交 `scripts/fixture-expected.json` 快照变更 | 门禁步 **G5**：`run --fixture` 自检轴退出码必须为 0，再由 `verify-fixture.ps1` 与快照 diff；CI `iron-laws` job 跑整条 G1–G8 | 判据变了而快照未声明 ⇒ G5 红；未 bump MINOR 属发布缺陷 |

### L1 规格即真源

- 含义：`specs/<category>/<leaf>/spec.json` 是"这项检查判什么、什么时候可以判"的唯一事实来源；
  代码里不得出现规格之外的判定，也不得出现有规格却没实现的检查。
- 强制手段：绑定不再靠"目录 vs `list-checks` 文本"这种数数式比对，而是运行期那一句
  `gated_check("mcp.core.initialize", session, async fn() { check_initialize(session) })`
  （定义见 [src/lib/probe.mbt](../src/lib/probe.mbt) 的 `gated_check`，`run_fixture` 与
  `probe_server` 两条流水线各 28 处、共 56 处派发点）。
  `scripts/verify-specs.ps1` 的 **R3** 双向闭合据此校验：
  **FWD** 每个被点名的 check_id 必须有 spec.json，且带着 `norm.rule`（规范依据）、
  `applies`（版本/能力/状态/传输/后端约束）、非空 `decision.hard`（可执行判据）；
  **REV** `specs/manifest.json` 登记的每个 check_id 必须在派发点出现；**DUP** 重复派发计数打印。
  随后 CLI `verify-specs` 确认规格内容未漂移（门禁 **G7** + **G3**）。
- 违反后果：出现"规格里没有的判定"或"规格要求却没实现"，合规结论不再可追溯到规范条文 ⇒ 门禁红。

### L2 双端共识

- 含义：同一份规格、同一批语料，js 后端与 native 后端必须得出**逐字相同**的判定结论；
  否则"双端一致"只是文档口头承诺。
- 强制手段：`verify-iron-laws.ps1` **G8** 分别在两个 target 上跑
  `moon run --target js|native cmd -- verify-corpus`，抽取 `mismatch=<n> missing=<n> rules=<n>`
  汇总行做逐字比对；两侧退出码都必须为 0。**防恒绿**：汇总行缺失（空串对空串也算"相同"）
  直接判红——空读数不是共识，是没跑起来。`scripts/ci.sh` 的 L2 段是同一道门。
- 违反后果：双端判定分叉 ⇒ G8 红。实测两侧均为 `mismatch=0 missing=0 rules=28`。

### L3 有规必有语料

- 含义：每类检查项必须有一对**能被执行的**对照案例——合法行为（`corpus/<check_id>/pass/*.json`）
  判为合法，违规行为（`corpus/<check_id>/fail/*.json`）判为违规，并点名"是哪一条判据子句命中的"
  （CLI 输出里的 `└ 命中判据: …`）。期望判定**只取自目录名**，用例文件自身不携带期望，
  因此用例无法"自己宣布自己合法"。
- 强制手段：CLI `verify-corpus`（28 类 × 2 侧 = 56 例，逐条回放规格 `decision.hard`）
  + 门禁步 **G4**。`scripts/verify-corpus.ps1` 只是它的 PowerShell 外壳，打印
  `[L3] 对照案例执行: <n>/56 判对`。
- 违反后果：`MISMATCH`（判据与对照案例不一致）/ `MISS`（缺一侧用例）/ `NO-RULES`
  （规格 `decision.hard` 为空、等于没表达判据）任一出现即 G4 红。
  **判据若被改成恒通过，fail 侧立刻变红**——这正是旧的"数目录 + 百分比覆盖率阈值"做不到的事。
  覆盖面是执行结果，不是统计量：本文件不设任何百分比门槛，旧版那套阈值（连同脚本里的默认值）
  已随本版作废。

### L4 无指纹不发布

- 含义：每份规格携带确定性 sha256 指纹，且指纹必须是**规则内容**的函数——哈希手抄在
  `spec.json` 里的常量是自证，不是门禁。
- 强制手段：`specs_fingerprint()` / `spec_fingerprint_compute()` 从 `spec_canonical_text()`
  的规范化文本实算（固定次序：`check_id` → `norm.rule` → `norm.revisions` → `norm.seps` →
  `norm.operations` → `applies=min_revision|capability|phase|transport|backends` → `skip_when` →
  `hard[]` → `soft[]`，子句参数按键名排序）。
  （[src/lib/constraints.mbt:659](../src/lib/constraints.mbt)、
  [:704](../src/lib/constraints.mbt)、[src/lib/specs.mbt:97](../src/lib/specs.mbt)）
  CLI `verify-specs` 逐条比对存储指纹与实算指纹，漂移即打印 `DRIFT <check_id>`；
  门禁步 **G3** 与 `verify-specs.ps1` 末尾 `[L4]` 段执行同一次判定。
- 违反后果：改了规则内容却没重新封签 ⇒ G3 红。重新封签是显式动作：
  `python scripts/seal_spec_fingerprints.py`。

### L5 破坏性变更必示警

- 含义：改变既有检查项的判定语义（HARD↔SOFT、原判违规改为合法、版本/能力/状态门控变化、
  skip 出口变化）属破坏性变更。按 [docs/VERSIONING.md](../docs/VERSIONING.md)，
  任何影响"验证行为/验证结果"的变更必须 bump MINOR 并发改版（`x.y.0` 递增：0.9.0 → 0.10.0）。
- 强制手段：三件齐活——① bump `moon.mod` 与 `src/lib/version.mbt`；② CHANGELOG 顶部加
  **破坏性变更（判据语义）** 示警条目；③ **显式提交** `scripts/fixture-expected.json` 的快照
  变更，其 `note` 字段写明改了哪几处判据、为什么、计数怎么动。门禁步 **G5** 跑
  `run --fixture` 要求自检轴退出码为 0，再用 `scripts/verify-fixture.ps1` 把实跑报告与快照对齐
  （pass/fail/skip/warn 计数 + `verdict`），并顺带核 R1：任何 skip 项 `skip_reason` 为空即判红；
  CI 的 `iron-laws` job 执行整条 G1–G8。
- 违反后果：判据漂移而快照未声明 ⇒ G5 红（"验证器自己退化却无人察觉"）。

## 已删除的历史字段

v0.9.0 及以前的 `spec.json` 顶层带着 `operations` / `preconditions` / `laws` / `version` 四个字段，
**没有任何代码读取过它们**：`laws` 写着 `version_matrix_5_protocols`，实现却是 4 版本矩阵，
字段与实现互相打脸却永远不会红。v0.10.0 起这四个顶层字段被删除，判据与约束改由
`norm`（`operations` / `protocol_revisions` / `seps` / `rule`）、`applies`（`min_revision` /
`capability` / `phase` / `transport` / `backends`）、`decision`（`hard` / `soft` / `skip_when`）承载，
并被 `gate_applies()`（不满足约束 ⇒ 带原因 skip，不判 pass 也不判违规）与
`check_assertion()`（逐条求值 hard 子句）真正执行。

这也是 **L1 的强制手段从"比对 `list-checks` 输出与 specs 目录"改为"派发点 `gated_check` 点名规格"**
的原因：前者只是数目录，规格与实现各说各话时它照样绿；后者绑定的是运行期真实派发那一句。

## 复核命令

```bash
moon run cmd -- list-checks       # L1：28 项，全部由 specs/ 装配
moon run cmd -- verify-specs      # L4：内容实算指纹无漂移（退出码 0）
moon run cmd -- verify-corpus     # L3：56 条对照案例逐条判对（退出码 0）
moon run cmd -- explain-check mcp.stateless.missing_capability   # L1：单项判定机制自证
moon run --target native cmd -- verify-corpus                   # L2：native 侧同一读数
pwsh ./scripts/verify-iron-laws.ps1    # G1–G8 一键全量门禁（CI 跑的就是这条）
bash scripts/ci.sh                     # 双后端 + 规格/语料/快照/判定轴门（不吞退出码）
```

> 新增/修改检查项的流程文档在 [docs/rule-lifecycle.md](../docs/rule-lifecycle.md)；该页目前仍写着
> v0.9.0 的字段形状与百分比阈值，尚未随本版更新——**以本文件的 L1/L3/L4 执行门为准**，
> 按其旧步骤做出的规格会被 R3 FWD 与 G3/G4 直接判红。

*（内容由AI生成，仅供参考）*
