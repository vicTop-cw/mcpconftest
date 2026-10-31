# 判据与目标规范冲突台账

> 版本：v1.0（2026-10-31，对应 mcpconftest v0.10.0）
> 用途：赛事初审指出"申报中的合规判据与目标规范存在实质冲突，尚不能支持'修复直到全绿'的门禁用途"。
> 本台账把冲突逐条写明**规范怎么说 / 代码怎么做 / 裁决 / 落点**，并区分"已修"与"入账不修"。
> 优先级规则见第 4 节，也是 `docs/IRON-LAWS.md` 的 R8。

## 1. 已修（判据向规范对齐，属破坏性变更）

| # | 冲突 | 规范怎么说 | v0.9.0 怎么做 | 现在 | 落点 |
|---|---|---|---|---|---|
| C1 | 结论横幅无轴名 | 合规判定只关于被探测服务器 | 同一次运行打印 `ALL GREEN`（由探测器自检位决定）与 `VERDICT: fail`，退出码 1 | 两条轴各自命名（`AXIS1-SELFTEST` / `AXIS2-CONFORMANCE`）+ 唯一 `GATE:` 行；无轴名的 `ALL GREEN` 由门禁禁止复现 | [cmd/main.mbt:78](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/cmd/main.mbt#L78)、门禁 G6 |
| C2 | 探测侧失败写成服务器违规 | 无交互即无结论 | 启动不了的"服务器"产出 40 条结论、31 条 HARD 违规（全是 timeout） | `initialize` 一轮出现 timeout/parse ⇒ 整轮 `INCONCLUSIVE`，退出码 3 | [src/lib/probe.mbt:226](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/probe.mbt#L226)、单测 `unestablished_session_is_inconclusive` |
| C3 | 空工具列表被判违规 | 服务器可以声明零个工具 | `tools_list.empty` ⇒ Fail | ⇒ Pass | [src/lib/checks.mbt:268](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L268) |
| C4 | 能力被当成义务 | `capabilities` 是"宣告支持什么"，不要求必须含 tools | `caps.tools` 未声明 ⇒ Fail | 改判 `caps.declared`：`capabilities` 对象存在即 Pass；tools 有无写进消息 | [src/lib/checks.mbt:155](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L155) |
| C5 | 未实现某能力的服务器被判违规 | 不实现 `tools`/`prompts`/`resources` 是允许的 | 这些 list 检查对 `-32601` 直接判 FAIL | `applies.capability` 门控：未宣告 ⇒ `SKIP_WITH_REASON`，宣告了才检查其 schema | `specs/tools/list/spec.json` 等 3 份、[src/lib/constraints.mbt:489](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L489) |
| C6 | 缺失资源错误码口径三处打架 | 2026-07-28 用标准 `-32602`（取代旧自定义码） | 代码：任何 error 都算 Pass（漏检）；`docs/checklist.md` 写 `-32600`；README/USAGE 写 `-32602` | 分级：`-32602` Pass／`-32002` SOFT（待迁移）／其余（含 `-32600`）HARD；checklist 同步改写 | [src/lib/checks.mbt:684](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L684)、`docs/checklist.md` Cat.7 |
| C7 | 规格字段与实现互相打脸 | — | `laws: version_matrix_5_protocols` 之类的字段无人读取，而实现用 4 版本矩阵；`preconditions` 里的 `config_loaded` 根本没有对应代码 | 死字段（`operations`/`preconditions`/`laws`/`version`）删除；版本依据移入 `norm.protocol_revisions`，可判定性移入 `applies` 并真执行 | 28 份 `specs/**/spec.json`、`docs/constraint-model.md` 第 1 节 |
| C8 | 语料覆盖门槛三处不一致 | 有规必有对照例 | 脚本默认 60%、`laws` 写 80%、申报书写 100%；且**用例从未被执行**（只数目录） | 覆盖改成执行门：每类 pass 侧判成 pass、fail 侧判成 fail，缺一侧或判错即红；不存在百分比阈值 | `scripts/verify-corpus.ps1`、CLI `verify-corpus`、门禁 G4 |
| C9 | 声称的门禁并不存在 | — | `L2 双端共识`写"CI 对全部 corpus 用例跑双后端 diff，不一致即红"，实际无任何双端比较 | js 与 native 各跑一遍 `verify-corpus`，两侧汇总读数必须非空且逐字相同 | `scripts/verify-iron-laws.ps1` G8、`scripts/ci.sh` L2 段 |
| C10 | 指纹自证循环 | 判定依据必须可追溯 | `specs_fingerprint()` 哈希的是各 spec 里手抄的 `fingerprint` 常量；改规则不重算也不会变 | 指纹由**规则内容**规范化后实算；存储≠实算即红；fixture 快照钉住联合指纹 | [src/lib/constraints.mbt:659](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L659)、`scripts/seal_spec_fingerprints.py`、门禁 G3/G5 |
| C11 | 门禁只存在于本地 | — | `verify-iron-laws.ps1` 不在任何 CI 工作流里；`scripts/ci.sh` 用 `moon check \| tail -1` 与 `\|\| true` 吞掉退出码，红灯无法让 CI 失败 | 铁律门禁进 CI（windows job）+ `spec-gates` job；`ci.sh` 改 `set -euo pipefail` 并逐步取退出码 | `.github/workflows/ci.yml`、`.gitcode/workflows/ci.yml`、`scripts/ci.sh` |
| C12 | 报告声称的版本不是观测值 | 协商结果来自服务器 | `Report.protocol_version` 恒为字面量 `"2026-07-28"` | 新增 `observed_protocol_version`（来自 initialize/server/discover 应答），未观测到时明确写 `not observed` | [src/lib/session.mbt:58](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/session.mbt#L58)、CLI 输出 `protocol: … (observed: …)` |
| C13 | 自喂型判据 | — | 旧 `verify-iron-laws.ps1` 的 L0–L2 只是 grep 自家 `docs/IRON-LAWS.md` 的小标题与"自检命令"字样——改 markdown 就能变绿 | 删除该类步骤；每一步改为跑真实产物（`moon check/test` + CLI 门禁）并取退出码 | `scripts/verify-iron-laws.ps1` 头部 G1–G8 说明 |
| C14 | 文档写了不存在的开关 | — | `docs/IRON-LAWS.md` 让人跑 `verify-iron-laws.ps1 --fixture`（无此参数）；又称 `R4 三重门禁由 ci.sh 承担`，而 ci.sh 既不跑 `verify-specs` 也不跑 `verify-corpus` | 命令、参数与承担关系全部按现状重写；`ci.sh` 现在真跑这些门 | `docs/IRON-LAWS.md`、`scripts/ci.sh` |
| C15 | 空运行被判合规 | 没判定任何东西 ⇒ 无结论 | 结果集为空时 `verdict()` 返回 `pass` | ⇒ `inconclusive`（退出码 3） | [src/lib/report.mbt:9](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/report.mbt#L9)、单测 `empty_run_is_inconclusive` |

## 2. 入账不修（写明理由，不静默改弱）

| # | 现状 | 为什么不当场改 | 现在的表现是否诚实 |
|---|---|---|---|
| K1 | `initialize` 已被 2026-07-28 移除；服务器以 `-32601` 拒绝时，代码要看 `error.message` 是否含 `supportedVersions`/`speaks MCP`/`2026-07-28` 才判 Pass（[src/lib/checks.mbt:82](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L82)） | 依据响应**文案**判合规本身就弱；但改判 `error.data.supportedVersions` 需要规范原文确认字段名与必现性，无依据收紧会把合规服务器判成违规（重犯 C3/C4 那类错） | 弱但不假绿：文案不匹配 ⇒ Fail 并带 `resp_str` 证据，人工可复核 |
| K2 | `mcp.stateless.missing_capability` 调一个不存在的 dummy 工具（[src/lib/checks.mbt:2188](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L2188)），多数服务器回 `-32601` ⇒ 该项记 `SKIP_WITH_REASON`（[:2240](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L2240)） | 要真正判定需要一个"确实要求未宣告客户端能力"的工具，属夹具设计工作而非判据修正 | 诚实：记 skip 并在报告里计入 `undecided`，不会被读成通过 |
| K3 | 批处理：2026-07-28 已移除 batch，服务器以 `-32600/-32601` 拒绝被记作 compliant **skip**（[src/lib/checks.mbt:1722](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L1722)）；而 `corpus/mcp.protocol.batch/fail` 记录的是"批量请求整体失败"这一**旧修订版**下的违规 | 同一条响应在不同协议修订版下结论相反，属版本语义问题；当前用 `applies` 不设版本上限、由 `decision.skip_when` 表述，语料侧仍按子句判 | 部分诚实：skip 不假绿；但"合规跳过"仍压缩了覆盖面，需在 K3 关闭后改为 Pass |
| K4 | `check_ping` 对 stateless 服务器的 `-32601` 记 skip（[:767](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/checks.mbt#L767)），非 stateless 则 Fail"必须响应 ping" | 这是 era-aware 设计而非冲突（子代理曾报为冲突，核对代码后撤回）；`skip_with_reason` 的原因字段与消息文本重复，属可读性缺陷 | 诚实（skip 带原因）；重复文本待清理 |

> K1–K4 的关闭条件是"拿到规范原文相应条款"，不是"让门禁变绿"。任何一条若被改弱以凑绿，按 L5/R5 视为发布阻断缺陷。

## 3. 净效应（可复核）

- 撤销误判（合规被判违规）：C3、C4、C5，共影响 5 个检查项的判定入口。
- 补上漏判（违规被判合规/无罪）：C2（探测侧噪声不再冒充违规）、C6（任意 error 不再一律算 Pass）、C15（空运行不再算 Pass）。
- 覆盖面缺口显式化：能力未宣告 ⇒ `SKIP_WITH_REASON`（fixture 实测 `skip=5`，`AXIS2` 文本带出未判定项数）。
- fixture 计数变化：`38/15` → `37/16`（`pass/fail`），原因与逐项说明写在 `scripts/fixture-expected.json` 的 `note` 字段；快照同时钉住规格联合指纹，判据再变必须先改快照。

## 4. 优先级与流程规则

1. **目标规范（MCP 2026-07-28）优先于自研铁律**；铁律管流程，不管协议内容。
2. 新冲突必须先入本台账，再改判据；改动属破坏性 ⇒ bump MINOR + `CHANGELOG.md` 示警 + 显式提交 fixture 快照变更（L5/R5）。
3. 判据变更必须同时带动 `verify-corpus`（对照两侧仍判对）与 `verify-specs`（指纹重封）绿；二者任一红 ⇒ 不许发布。
4. 禁止为了变绿而：删对照案例、把 HARD 子句改成 SOFT、增加无原因的 skip、或在用例里写期望。

## 5. 复核命令

```bash
moon run cmd -- explain-check mcp.protocol.batch    # 看 K3 的判据与跳过条件
moon run cmd -- verify-corpus                       # 56 条对照案例
moon run cmd -- run --server mcpconftest-no-such-binary; echo $?   # 应为 3（C2/C15）
pwsh ./scripts/verify-iron-laws.ps1                 # G1-G8
```

*（内容由 AI 生成，仅供参考）*
