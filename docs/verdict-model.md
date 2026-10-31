# 判定机制（verdict model）

> 版本：v1.0（2026-10-31，对应 mcpconftest v0.10.0）
> 本页回答一个问题：**一次探测的结论是怎么算出来的，以及结论能拿来干什么。**
> 所有锚点行号取自本次实测的仓库快照，改代码后须按 `scripts/verify-iron-laws.ps1` 重新校核。

## 0. 为什么要有这一页

v0.9.0 之前，本工具在同一次运行里打印两个互相打脸的结论：

```
[fixture] 38/58 pass, 15 fail
mcpconftest: ALL GREEN (...)      ← 由「探测器自检」位决定
VERDICT: fail                     ← 由「服务器合规」判据决定
exit=1
```

横幅说"全绿"，退出码说"失败"。这就是赛事初审指出的实质冲突：**"全绿"没有指明是哪一条轴绿**，
因此不能拿去当"修复直到全绿"的门禁用。v0.10.0 起两条轴各自有名有结论，且由门禁钉住
（`verify-iron-laws.ps1` G6：无轴名的 `ALL GREEN` 一旦复现即红；见 [cmd/main.mbt:78](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/cmd/main.mbt#L78)）。

## 1. 两条轴，各自独立

| 轴 | 判定对象 | 结论取值 | 由谁算 |
|---|---|---|---|
| 轴1 `AXIS1-SELFTEST` | **探测器自己**（只在 `--fixture` 模式有意义）：实跑检出是否与 `scripts/fixture-expected.json` 快照一致 | `MATCHED` / `MISMATCHED` / `NOT-APPLICABLE` | `ProbeRun.ok`（各组阈值）+ `scripts/verify-fixture.ps1` |
| 轴2 `AXIS2-CONFORMANCE` | **被探测的服务器**是否符合规格 | `COMPLIANT` / `NON-COMPLIANT (n 项 HARD)` / `INCONCLUSIVE (n 项未判定)` | `Report::verdict()`（[src/lib/report.mbt:9](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/report.mbt#L9)） |

轴1 绿 **不等于** 服务器合规；轴2 绿 **不等于** 探测器没坏。任何一处把两轴合并成一个词，都算判据缺陷。

## 2. 单条检查项的求值顺序

```
spec.json ──解析──> SpecRules { norm, applies, decision }
                        │
   [1] 可判定性门 gate_applies(applies, session 现场)
        backend / transport / min_revision / phase / capability 任一不满足
        ⇒ Skip(skip_reason = 引擎生成的原因文本)         ← 不判 pass，也不判违规
                        │ 满足
   [2] 执行交互检查，得到若干 CheckResult
                        │
   [3] 判据子句（同一套算子也用于离线语料回放）
        decision.hard 逐条求值：任一不过 ⇒ Fail(hard=true)   ← 阻断 pass 结论
        decision.soft 逐条求值：不过 ⇒ Fail(hard=false)      ← 计入报告，不阻断
```

- 可判定性门：[src/lib/constraints.mbt:489](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L489) `gate_applies`
- 子句求值：[src/lib/constraints.mbt:206](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L206) `check_assertion` / [:456](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L456) `eval_assertions`
- 派发点（每个检查点名它的规格）：[src/lib/probe.mbt:67](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/probe.mbt#L67) `gated_check`
- 三态构造：[src/lib/types.mbt:107](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/types.mbt#L107) `hard_fail`、[:127](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/types.mbt#L127) `soft_fail`、[:147](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/types.mbt#L147) `skip_with_reason`

**未知算子按违规处理，不按通过处理**（[src/lib/constraints.mbt:206](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L206) 兜底分支），
否则规格里打错一个算子名就变成"恒绿判据"。单测 `unknown_op_is_a_violation` 钉住这条。

## 3. 整轮结论（`Report::verdict()`）

求值次序即优先级，自上而下短路：

| 序 | 条件 | verdict | 含义 |
|---|---|---|---|
| 1 | 结果集为空 | `inconclusive` | 什么都没判出来，不能算合规 |
| 2 | 存在 `session.not_established` | `inconclusive` | 会话未建立（见下节） |
| 3 | 存在 `Fail && hard` | `fail` | 有硬违，非合规 |
| 4 | 存在 `Skip && skip_reason` 为空 | `inconclusive` | 无理由跳过 ⇒ 覆盖面不明 |
| 5 | 其余 | `pass` | 无硬违且覆盖面自证 |

代码：[src/lib/report.mbt:9](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/report.mbt#L9)。

### 3.1 会话未建立 ⇒ 不可判定（本轮修的判据缺陷）

v0.9.0 对启动不了的"服务器"产出 40 条结论、其中 31 条 HARD 违规——把探测侧超时写成对目标的规范违规。
后果是"修复直到全绿"会把**修启动命令**算成**修服务器**，且全绿与否不再反映协议行为。

现在 `initialize` 一轮出现 timeout/parse 即中止后续检查，改记
`session.not_established` + 保留超时证据，整轮 `INCONCLUSIVE`（[src/lib/probe.mbt:226](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/probe.mbt#L226)）。
实测对照（门禁 G6 固定复用）：

```
$ moon run cmd -- run --server mcpconftest-no-such-binary
severity counts: pass=1 fail=1 skip=1 warn=0 total=3
verdict        : inconclusive
AXIS2-CONFORMANCE （轴2 服务器合规）: INCONCLUSIVE (1 项未判定)
GATE: INCONCLUSIVE ...        exit=3
```

同一轮改造中撤销的另两处误判（合规侧被判违规，导致"全绿"不可达）：

| 撤销项 | 原判 | 现判 | 规范依据 |
|---|---|---|---|
| `tools_list.empty` | Fail | Pass | 服务器可以声明零个工具 |
| `caps.tools` 缺声明 | Fail | 改判 `caps.declared`：capabilities 对象存在即 Pass | 能力声明是可选集合，不是必须含 tools |
| `resources/read` 缺失资源 | 任意 error 都算 Pass（漏检） | `-32602` Pass；`-32002` SOFT（待迁移）；其余（含 `-32600`）HARD | 2026-07-28 迁移到标准 `-32602` |

## 4. 退出码契约

| 码 | 含义 | 何时出现 | 该修什么 |
|---|---|---|---|
| 0 | GATE PASS | 轴1：自检快照一致；轴2：verdict=pass | — |
| 1 | GATE FAIL | 轴2 有 HARD 违规；轴1 检出与快照不符；规格/语料门禁红 | 轴1 红 ⇒ 先修探测器；轴2 红 ⇒ 修服务器 |
| 2 | CLI ERROR | 参数错误、子命令未知 | 修调用 |
| 3 | INCONCLUSIVE | 会话未建立 / 结果集为空 / 存在无理由 skip | 修可达性与覆盖面，**不得当通过** |

代码：[cmd/main.mbt:100](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/cmd/main.mbt#L100)（`cli_exit(3)`）。
关键设计：**不可判定单独占一个码**，CI 里 `0` 才是通过、`3` 不会被 `|| true` 之类误吞成绿。

## 5. 判据与目标规范冲突时的优先级

自研铁律是流程纪律，不是协议的一部分。两者冲突时：

1. **目标规范优先**，自研铁律让路；
2. 冲突必须登记到 [docs/criterion-conflicts.md](./criterion-conflicts.md)，写明"规范怎么说 / 代码现在怎么做 / 裁决 / 落点"；
3. 判据被改弱或改强都属破坏性变更：bump MINOR + CHANGELOG 示警 + 显式提交 `scripts/fixture-expected.json` 快照变更（L5/R5）。

本轮实例：`version_matrix_5_protocols` 这类**没有任何代码读取**的 `laws` 字段与实现（4 版本矩阵）互相打脸，
处理方式是删字段、把版本依据写进 `norm.protocol_revisions` 并由 `gate_applies` 真执行（见
[docs/constraint-model.md](./constraint-model.md)）。

## 6. 这套判据刻意不做什么

- 不因为"没连上"就判服务器违规；
- 不把 skip 计进覆盖率达标（skip 数单列 `undecided`，报告与 `AXIS2` 文本都带出）；
- 不接受用例自己声明自己合法：语料的期望只取自目录名 `pass/`、`fail/`（[src/lib/constraints.mbt:713](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L713)）；
- 不接受"哈希自己抄的常量"当指纹：规格指纹对**规则内容**实算（[src/lib/constraints.mbt:659](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L659)、[:704](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L704)）；
- 不输出没有轴名的绿。

## 7. 复核命令

```bash
moon run cmd -- run --fixture          # 两轴各自结论，退出码 0=自检通过
moon run cmd -- run --server "<cmd>"   # 轴2 合规判定，0/1/3 三态
moon run cmd -- verify-corpus          # 56 条对照案例逐条判对（含命中子句）
moon run cmd -- verify-specs           # 规格内容指纹实算无漂移
moon run cmd -- explain-check mcp.stateless.missing_capability   # 单项判定机制自证
pwsh ./scripts/verify-iron-laws.ps1    # G1-G9 全量门禁（CI 同一条）
bash scripts/ci.sh                     # 双后端 + 规格/语料/快照/判定轴回归门
```

*（内容由 AI 生成，仅供参考）*
