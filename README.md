---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: 9f2a11add43fbf12a546606fb2b962ab_099086bdc6d811f197b3525400248c00
    ReservedCode1: yk7X3aN7JNUaJMtzlgn0iuUpQ9Z34d7yaNugqcUVrMSRoy6XH3RT6SFbUN8CDJDJ+JYXEOdLNm334LgwHUysKyQqmxlSw/zdQPPDnBvXbz3k0Yd5TpmLDgRNsCEbcFCwNhH5BTngZ5j8lKutuhwFWKvQ5fl7lXWQl6YsE3VAg6t88AHCHoI2OJr1rUg=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: 9f2a11add43fbf12a546606fb2b962ab_099086bdc6d811f197b3525400248c00
    ReservedCode2: yk7X3aN7JNUaJMtzlgn0iuUpQ9Z34d7yaNugqcUVrMSRoy6XH3RT6SFbUN8CDJDJ+JYXEOdLNm334LgwHUysKyQqmxlSw/zdQPPDnBvXbz3k0Yd5TpmLDgRNsCEbcFCwNhH5BTngZ5j8lKutuhwFWKvQ5fl7lXWQl6YsE3VAg6t88AHCHoI2OJr1rUg=
---

# mcpconftest

MCP protocol conformance probe — checks any MCP server (stdio or WebSocket) against the spec.

## Quick start

```bash
# 1. 一行命令安装并注册（Windows PowerShell）
iex ((irm https://raw.githubusercontent.com/vicTop-cw/mcpconftest/main/scripts/blackbox/install_onecmd.ps1).ToString().TrimStart([char]0xFEFF))
#    Linux / WSL
# curl -fsSL https://raw.githubusercontent.com/vicTop-cw/mcpconftest/main/scripts/blackbox/install.sh | bash

# 2. 探测内建 fixture（无需外部 server；37/58 pass、16 fail 是 fixture 的故意违规，
#    自检轴 GATE: PASS 只代表"探测器检出正确"，合规轴仍读 NON-COMPLIANT）
mcpconftest run --fixture

# 3. 查报告
cat mcpconftest-report/report.md

# 4. 以 MCP server 形态启动（stdio，暴露 run_probe / list_checks / version / explain_check）
mcpconftest serve
```

开发 / 源码直跑：

```bash
moon add vicTop-cw/mcpconftest   # 或直接克隆本仓库
moon run cmd -- run              # = mcpconftest run
moon run cmd -- serve            # = mcpconftest serve
```

详见 [docs/INSTALL.md](docs/INSTALL.md)（一行安装注册全指南）与 [docs/USAGE.md](docs/USAGE.md)。

## Demo output

Running against the built-in partially-compliant fixture:

```
$ moon run cmd -- run --fixture
[fixture] 37/58 pass, 16 fail
report written: ./mcpconftest-report/report.{json,md,html}

subject        : node tests/fixtures/mcp_fixture_server.js
backend        : js
spec fingerprint: sha256:f0dc74c08c65991e689715308e98cea435e4bc81655c555a8e93440c1f12e514
protocol: 2026-07-28 (observed: 2026-07-28)
severity counts: pass=37 fail=16 skip=5 warn=0 total=58
verdict        : fail
AXIS2-CONFORMANCE （轴2 服务器合规）: NON-COMPLIANT (16 项 HARD 违规)
AXIS1-SELFTEST （轴1 探测器自检）: MATCHED （fixture 为故意违规样本，检出的 16 项 HARD 违规是预期结果）
GATE: PASS (self-test — 探测器按预期检出违规；不表示被测样本合规)
$ echo $?
0
```

两条判定轴各自有名、各自有结论，永不合并成一个词。v0.9.0 及以前那句歧义横幅
`ALL GREEN` 已从 CLI 输出中删除，门禁步 G6 断言它不能再复现（同一条 G6 还断言
"连不上的服务器必须判 INCONCLUSIVE / 退出码 3"）。`protocol:` 行区分两个值：
`2026-07-28` 是判定所依据的目标规范版本，`(observed: …)` 是本次从 initialize /
server-discover 应答里**观测到**的协商版本，观测不到时明确写 `not observed`
——报告不再把假设的版本当成观测值。判定算法与优先级见
[docs/verdict-model.md](docs/verdict-model.md)。

Report summary (`report.md`):

```
# mcpconftest report
Server: `node tests/fixtures/mcp_fixture_server.js`
Protocol: 2026-07-28 (observed: 2026-07-28)
Spec fingerprint: `sha256:f0dc74c0…c1f12e514`
Verdict: **fail**

## Summary
| Metric | Count |
|---|---|
| Pass | 37 |
| Fail | 16 |
| Skip | 5 |
| Warn | 0 |
| Total timing | 0ms |
| Avg per check | 0ms |
```

Sample findings — fixture deliberately violates spec to prove detection works:

```
### ❌ tools_list.description (HARD)
tool missing description
{"name":"no_desc_tool"}

### ❌ tools_call.error_code (HARD)
expected -32601, got -32000 (wrong error code for unknown tool)

### ❌ ping.responds (HARD)
ping returned -32601 (spec: server MUST respond to ping)

### ❌ resources_read.error_code (HARD)
错误码 -32600 既非 -32602 也非旧码 -32002

### ⏭️ mcp.logging.setlevel (skip: 服务器未声明能力 logging（…）)
约束不满足，本项未判定
```

skip 不再等于"服务器不支持"，而是"规格 `applies` 的版本/能力/状态/传输/后端约束不满足"，
带引擎生成的原因；无理由 skip 会把整轮判为 `inconclusive`。

Exit code 契约（与 `docs/verdict-model.md` 同步，由门禁 G5/G6 实跑钉住）：

| 码 | 含义 | 何时出现 | 该修什么 |
|---|---|---|---|
| 0 | GATE PASS | `--fixture`：自检轴与快照一致；`--server`：verdict=pass 无 HARD 违规 | — |
| 1 | GATE FAIL | 合规轴有 HARD 违规；或检出与 `scripts/fixture-expected.json` 不符；或规格/语料门禁红 | 轴1 红 ⇒ 先修探测器；轴2 红 ⇒ 修服务器 |
| 2 | CLI ERROR | 参数错误、未知子命令 | 修调用 |
| 3 | INCONCLUSIVE | 会话未建立、结果集为空、存在无理由 skip | 修可达性与覆盖面，**不得当作通过** |

不可判定单独占一个码（`3`），CI 里 `0` 才是通过，`3` 不会被误吞成绿。
被测服务器连不上时不再伪造违规：v0.9.0 曾对不存在的二进制产出 40 条结论、其中 31 条
HARD"违规"（把探测侧超时写成对目标的规范违规，历史记录见
[docs/verdict-model.md](docs/verdict-model.md) §3.1）；现在 `initialize` 一轮出现 timeout/parse
即中止后续检查，记 `session.not_established` 并整轮 `INCONCLUSIVE`（本机实测
`severity counts: pass=1 fail=1 skip=1 warn=0 total=3` → `GATE: INCONCLUSIVE` → exit 3，
由门禁步 G6 固定复跑钉住）。

## Usage

```bash
# CLI 七个子命令（安装后直接 `mcpconftest`；开发态等价 `moon run cmd --`）
mcpconftest version        # mcpconftest v0.10.0 backend=js
mcpconftest list-checks    # 列出全部检查项（28 项，全部由 specs/ 装配）
mcpconftest run --server "node my-mcp-server.js"          # 探测指定 MCP server（stdio）
mcpconftest run --server "mcp-server-A" --server "mcp-server-B"   # 多 server 并行
mcpconftest run --server "ws://localhost:3000/mcp"        # WebSocket 传输
mcpconftest run --server "node server.js" --report ./my-report   # 自定义报告目录
mcpconftest run --server "node server.js" --junit         # 附 JUnit XML
mcpconftest run --fixture                                 # 内建 fixture 自检（轴1）
mcpconftest explain-check <check_id>                      # 打印该检查项的判定机制（规格直出）
mcpconftest verify-corpus                                 # 回放全部 56 条对照案例（期望取自目录名）
mcpconftest verify-specs                                  # 对规则内容实算规格指纹，漂移即红
mcpconftest serve                                         # MCP server 形态（stdio）
```

```bash
# 自证子命令的实测读数（本机 js 与 native 两后端一致）
$ mcpconftest verify-corpus
cases replayed : 56 / 56   rules without hard clauses counted as failures
mismatch=0 missing=0 rules=28
GATE: PASS (28 类规格的判据对合法/违规两侧均可判定且判对)      # exit 0

$ mcpconftest verify-specs
spec fingerprint recompute — 28 registered checks
GATE: PASS (每条规格的内容实算指纹 == 存储指纹)                # exit 0

$ mcpconftest explain-check mcp.stateless.missing_capability
# 输出该项的规范依据(norm.rule) / 版本·能力·状态约束(applies) / HARD·SOFT 子句求值次序 /
# skip_when 前提 / 三分出口，全部取自 specs/ 而非代码注释
```

## MCP 化（库即 MCP server）

`mcpconftest serve` 以无状态 MCP server（2026-07-28 协议）暴露四个原生工具：
`run_probe`（参数：servers、report_dir、junit）/ `list_checks` / `version` /
`explain_check`（参数：check_id，返回该项在规格里的判定机制，与 CLI `explain-check` 同源）；
并内嵌**自实现 OpsEngine**（src/lib/ops_*.mbt，语义对齐 FIST-Mbt 0.3.6 缓存，
不依赖外部 fist-mbt 包）作为内部工具库，额外注册 `mcpcf.*` 七工具
（`ops_init` / `run_batch` / `verify` / `watchdog` / `report` / `circuit` / `review`），
实现"规约驱动巡检 + 自驱运维"一体化。任何支持 stdio MCP 的客户端可直接拉起
`mcpconftest serve`。

### 自实现 OpsEngine（路线 A）

- 模块：`ops_task.mbt`（Task / TaskStatus 九态 + 状态机）、`ops_store.mbt`
  （OpsMemoryStore / OpsSqliteStore 双后端，SQLite 全部参数化绑定）、
  `ops_engine.mbt`（OpsEngine：publish / verify / circuit / review 等操作）、
  `fist_ops.mbt`（mcpcf.* 七工具接线与数据目录隔离）。
- 数据文件 `mcpconftest-ops.db`，默认 `%LOCALAPPDATA%\mcpconftest\data`，
  `MCPCONFTEST_DATA_DIR` 可覆盖，schema 与 fist-mbt 0.3.6 逐字一致
  （可读旧库；SQLite 打开失败回退内存后端，`backend` 报 `memory://`）。
- 七工具对外签名与数据语义与旧嵌入层完全一致；mcpcf.* 为内部工具，不是协议检查项，
  不入规格树，也不在 `gated_check` 派发点出现——L1 的绑定只扫 `probe.mbt` 派发点与
  `specs/manifest.json`（见 scripts/verify-specs.ps1 的 R3 段），所以 mcpcf.* 无需豁免名单。

## 可验证规约层（sigmaLang 风格）

检查项不再硬编码：以 `specs/`（Markdown + JSON）为单一真源，
引擎在运行时读取规格动态装配 `list-checks`，并且**规格是可执行的**——不是装饰性元数据。

- `specs/` — 28 项检查的机读规格（19 项有状态 + 9 项无状态核心），每份 `spec.json` 顶层为
  `check_id` / `category` / `title` / `norm` / `applies` / `decision` / `fingerprint`：
  - `norm` — `operations`（交互步骤）、`protocol_revisions`（规范条文版本）、`seps`、
    `rule`（这项判什么的规范依据文本）
  - `applies` — `min_revision` / `capability` / `phase` / `transport` / `backends`：
    由 `gate_applies()` 执行，任一不满足 ⇒ 记 **带原因的 skip**（不判 pass 也不判违规）
  - `decision` — `hard`（任一不过即 HARD 违规、阻断 pass）/ `soft`（计入报告不阻断）/
    `skip_when`（本项前提说明），由 `check_assertion()` 逐条求值
  - `fingerprint` — sha256，**对上面的规则内容实算**，不是手抄常量
  - 版本/能力/状态约束如何被执行见 [docs/constraint-model.md](docs/constraint-model.md)，
    合法/违规对照案例见 [docs/contrast-cases.md](docs/contrast-cases.md)
- `laws/iron-laws.md` — 五条铁律（每条点名真实门禁步骤）：
  - **L1 规格即真源**：每个派发点以 `gated_check("<check_id>", …)` 点名规格，
    门禁 = `scripts/verify-specs.ps1` 的 R3 双向闭合（FWD/REV/DUP）+ CLI `verify-specs`
    （铁律门禁步 G7 / G3）
  - **L2 双端共识**：同一批对照案例在 js 与 native 判据结论逐字相同，
    门禁 = `scripts/verify-iron-laws.ps1` **G8**（含"两侧读数非空"防恒绿）
  - **L3 有规必有语料**：每类 1 合法 + 1 违规对照且**被执行判对**（期望取自目录名），
    门禁 = CLI `verify-corpus` + **G4**
  - **L4 无指纹不发布**：指纹对规则内容实算，存储 ≠ 实算即红，
    门禁 = CLI `verify-specs` + **G3**（重新封签：`python scripts/seal_spec_fingerprints.py`）
  - **L5 破坏性变更必示警**：判据/约束变更 bump MINOR + CHANGELOG + 显式提交
    `scripts/fixture-expected.json` 快照变更，门禁 = **G5**（实跑 diff 快照）；
    流程见 `docs/rule-lifecycle.md`（该页尚未随本版更新，仍记录 v0.9.0 的字段形状与
    百分比阈值；以 `laws/iron-laws.md` 的执行门为准）
- `corpus/` — 每类检查项的 pass / fail 对照语料（`corpus/<check_id>/pass|fail/*.json`），
  **由 `verify-corpus` 执行**：合法侧必须判合法、违规侧必须判违规并点名命中子句；
  期望取自目录名，用例文件不携带期望判定。覆盖率不再是百分比统计量，旧阈值口径已作废。
- `scripts/new-check.ps1` — 新增检查项脚手架（v0.10.0 三段式）：生成带 `norm` / `applies` /
  `decision` 的 `specs/<category>/<id>/spec.json` + 人读 `README.md`，`fingerprint` 留空待封签
  （手写值与实算值不等即 G3 红），且已存在的规格拒绝覆写；生成的 `decision.hard` 是占位子句，
  补语料 + 派发点 + `python scripts/seal_spec_fingerprints.py` + 门禁全绿才算合入。

新检查项四件套 = 写 spec（norm/applies/decision 三段齐）+ 补 `corpus/<check_id>/pass|fail`
对照语料 + `src/lib/probe.mbt` 派发点 `gated_check("<check_id>", …)` 点名 + 封签并跑门禁
（G3 指纹 / G4 对照 / G7 双向闭合）。

## 双后端

| 后端 | 产物 | 来源 |
|---|---|---|
| JS | `mcpconftest.js`（Node ≥18） | 安装器分发的发行资产（`mcpconftest-js-v<版本>.zip`） |
| native | `cmd.exe` / `cmd` | `moon build --target native --release` |

`src/lib` 配置 `supported_targets = "js+native"`，两后端共享同一 CLI / MCP 逻辑；
native 后端 stdio 探测通过 spawn 子进程真实工作，WebSocket 探测通过
`moonbitlang/async/websocket` 真实连接（`ws://` / `wss://`）。

## Reports

Every probe run (`run`, fixture or server) writes to the report directory:
- `report.json` — machine-readable CI artifact (per-check results + summary + timing)
- `report.md` — human-readable summary + details + per-check timing
- `report.html` — standalone styled page (collapsible details)
- `report-junit.xml` — JUnit XML, only with `--junit` (CI-native)

## Check categories (v0.10.0, spec-driven)

28 项检查（19 项有状态 + 9 项无状态核心）由 `specs/` 单一真源驱动：运行时装配 `list-checks`，
每项的判据（`decision.hard`/`soft`）与约束（`applies`）都被引擎执行，指纹对内容实算。
检查项 id 形如 `mcp.<category>.<leaf>`，单项判定机制可用 `mcpconftest explain-check <id>` 自证。
下列清单按主题分组；权威 28 项 id 清单以 `mcpconftest list-checks` 实跑输出为准。

- **initialize** — jsonrpc, server_info, protocol_version
- **capabilities** — response structure
- **tools/list** — tool schema (name, description mandatory)
- **tools/call** — error path (-32601 for unknown tool)
- **notifications** — session liveness after unknown notifications
- **idempotency** — repeated identical requests
- **resources/list, resources/read** — resource schema + error path
- **prompts/list** — prompt schema (name mandatory)
- **ping, keepalive** — spec-mandated ping + session stability
- **protocol negotiation** — version matrix (4 protocols)
- **logging/setLevel** — logging capability
- **completion/complete** — prompt completion
- **resources/subscribe** — subscription capability
- **sampling/createMessage** — sampling capability
- **batch** — JSON-RPC batch request handling
- **id_matching** — JSON-RPC id matching between request and response
- **error_schema** — Error response schema conformance (code/message)

规格里 7 项受 `applies.capability` 门控（`tools.list` / `prompts.list` / `resources.list` /
`resources.subscribe` / `logging.setlevel` / `completion.complete` / `sampling.create_message`）：
服务器没声明对应能力 ⇒ 记带原因的 skip（不判违规，也不判合规）。
`protocol negotiation` 的实现矩阵是 4 个版本（含 1 个伪造版本作负例），
而规范登记版本清单写在规格的 `norm.protocol_revisions`（5 项）——两者各说各的用途，
不再是"字段说 5 版本 / 代码跑 4 版本"那种互相打脸。

### stateless (2026-07-28 无状态核心)

- **server/discover** — 无状态能力发现（supportedVersions / capabilities / serverInfo）
- **version_negotiation** — 版本协商内联化（-32022 + data.supported）
- **self_describing** — 每请求自描述 _meta（protocolVersion / clientInfo / clientCapabilities）
- **missing_capability** — 缺失客户端能力返回 -32021（MissingRequiredClientCapabilityError）
- **list_cache** — 列表结果缓存提示（ttlMs / cacheScope）
- **schema_2020_12** — Tools 完整 JSON Schema 2020-12 合规（oneOf / anyOf / allOf / $ref）
- **resource_error_code** — 资源未找到错误码 -32602（替代旧 -32002）
- **mrtr** — MRTR input_required 往返（resultType / requests / inputResponses）
- **deprecations** — Roots / Sampling / Logging 弃用能力标注

这 9 项在规格里写 `applies.min_revision = "2026-07-28"`：会话协商出的版本更旧时，
`gate_applies()` 直接判"本项不可判"并带原因跳过，而不是把新协议的要求套到老版本服务器上判违规。

## Transport support

- **stdio** (default) — spawn child process, JSON-RPC over stdin/stdout
- **WebSocket** — connect to `ws://` or `wss://`, JSON-RPC over messages

## Performance benchmark

Each check reports individual `timing_ms`. Summary includes `total_timing_ms` and `avg_per_check_ms` across all checks.

## Multi-server parallel probe

```bash
moon run cmd -- run --server "mcp-server-A" --server "mcp-server-B" --report ./report --junit
```

All servers probed in parallel via `@async.all`. Aggregated report written once.

Report writing is an observation surface — it never changes the exit verdict.

## CI gate

```bash
bash scripts/ci.sh
```

每一步都必须"能失败"：旧版把 `moon check | tail -1`（退出码是 `tail` 的）和
`moon test … || true` 写进门禁，红灯被吞掉，门只剩口头。现在 `scripts/ci.sh` 用
`set -euo pipefail`，并按序跑：

1. `moon check` js + native（0 错误）
2. `moon test` js + native（`failed:` 必须为 0）
3. CLI `verify-specs`（L4：指纹对规则内容实算）
4. CLI `verify-corpus`（L3：56 条对照案例执行判对）
5. e2e fixture 回归（`moon run cmd/e2e`）
6. L2 双端共识：js 与 native 各跑一次 `verify-corpus`，比对汇总行且要求两侧读数非空
7. `verify-specs.ps1`（R3 双向闭合；本机无 pwsh 时明确打印跳过原因，不静默）
8. R5 fixture 快照 diff（`run --fixture` 自检轴退出码必须 0 + `verify-fixture.ps1`）
9. 判定轴回归门：无轴名的 `ALL GREEN` 复现即红；连不上的服务器必须退出码 3

## CI integration

- `.github/workflows/ci.yml` — GitHub Actions
- `.gitcode/workflows/ci.yml` — GitCode Actions

两个工作流同形：`check` / `unit`（双 target）→ `spec-gates`（跑 `verify-specs` + `verify-corpus`）
→ `e2e`（`bash scripts/ci.sh`）+ `iron-laws`（`pwsh -File scripts/verify-iron-laws.ps1`，
即 G1–G8 全量铁律门——以前这条只在本地打包脚本 `release_zip.*` 里跑，现在是 CI 步骤）→ `build`。

## Project layout

```
specs/             — 28 项检查机读规格（单一真源；norm/applies/decision + 内容实算 sha256 指纹）
laws/iron-laws.md  — 五条铁律（L1-L5，每条点名真实门禁步骤）
corpus/            — 每类 pass/fail 对照语料（由 CLI verify-corpus 执行判对，非百分比统计）
src/lib/
  types.mbt       — CheckResult / Report types + constructors（hard_fail / soft_fail / skip_with_reason）
  types_test.mbt  — in-package unit tests
  session.mbt     — stdio + WebSocket JSON-RPC session driver（含会话阶段 phase）
  session_io_js.mbt   — JS 后端 stdio 抽象实现（inline extern）
  session_io_native.mbt — native 后端实现（spawn 子进程真实 stdio + async/websocket 真实 WS）
  constraints.mbt — 规格求值核：gate_applies（版本/能力/状态/传输/后端门）、
                    check_assertion / eval_assertions（HARD/SOFT 子句）、
                    spec_canonical_text / spec_fingerprint_compute（指纹实算）、
                    replay_case / replay_doc（语料回放，期望取自目录名）
  specs.mbt       — 规格装配与自证：list_checks_spec / all_spec_rules / specs_fingerprint /
                    spec_fingerprint_drift / corpus_replay_all / explain_check
  ops_task.mbt    — 自实现 OpsEngine：Task / TaskStatus 九态 + 状态机（对齐 fist-mbt 0.3.6）
  ops_store.mbt   — 自实现 OpsEngine：OpsMemoryStore / OpsSqliteStore 双后端（SQL 参数化）
  ops_engine.mbt  — 自实现 OpsEngine：OpsEngine（publish/verify/circuit/review/now 语义）
  fist_ops.mbt    — 自实现引擎接线：mcpcf.* 七工具 + 数据目录隔离（不依赖外部 fist-mbt 包）
  checks.mbt      — 28 conformance check categories
  report.mbt      — JSON / Markdown / HTML / JUnit rendering + Report::verdict()（三态优先级）
  probe.mbt       — probe orchestration（run_fixture / probe_server / run_probe，
                    每个检查走 gated_check("<check_id>", …) 点名规格；会话未建立 ⇒ INCONCLUSIVE）
  mcp_server.mbt  — MCP server 装配（run_probe / list_checks / version / explain_check，
                    含 with_mcpcf_tools 注册七件内部工具）
  version.mbt     — 版本单一真源（与 moon.mod 同步，当前 0.10.0）
cmd/main.mbt      — CLI entry: run / list-checks / version / serve /
                    explain-check / verify-corpus / verify-specs（退出码 0/1/2/3）
tests/fixtures/   — deliberately partially-compliant MCP server (node)
scripts/ci.sh     — CI gate（每步都能失败：不再 pipe tail / 不再 || true）
scripts/verify-iron-laws.ps1 — 一键铁律门 G1–G8（CI 的 iron-laws job 跑这条）
scripts/verify-fixture.ps1   — fixture 实跑结果 vs scripts/fixture-expected.json 快照 diff
scripts/fixture-expected.json — 预期快照（判据变更须显式改它，note 字段留原因）
scripts/seal_spec_fingerprints.py — 规格内容变更后重新封签指纹
scripts/gen_apply_pdf_mcpconftest.py — 生成一页《项目申报书》PDF（A4, fpdf2）；用法: `python scripts/gen_apply_pdf_mcpconftest.py [out.pdf]`（依赖: `pip install fpdf2`；自动查找 Windows 中文字体 simhei/msyh/simsun）
scripts/verify-specs.ps1   — R3 实现↔规格双向闭合（gated_check 派发点 vs manifest）+ [L4] 指纹
scripts/verify-corpus.ps1  — L3 门禁外壳：调 CLI verify-corpus 并打印判对条数（无百分比阈值）
scripts/new-check.ps1      — 新增检查项脚手架（产出 norm/applies/decision 三段式骨架，指纹留空待封签）
scripts/blackbox/
  install_onecmd.ps1  — Windows 一行命令安装注册（shim + PATH）
  install.sh          — Linux/WSL 一行命令安装注册
  release_zip.ps1     — Windows 打包 JS 发行资产（打包前跑 verify-iron-laws.ps1）
  release_zip.sh      — Linux 打包 JS 发行资产（同上）
docs/INSTALL.md     — 安装注册全指南
docs/USAGE.md       — 完整用法
docs/verdict-model.md   — 判定机制：两条轴、求值顺序、退出码契约
docs/constraint-model.md — 规格如何表达并执行版本/能力/状态约束
docs/contrast-cases.md   — 56 条合法/违规对照案例
docs/rule-lifecycle.md — L5 规则演进流程
docs/fist-data-isolation.md — FIST 数据目录隔离说明
```

## License

Apache-2.0

## 仓库同步

- **同步/发布只需推 GitCode 即可**：https://gitcode.com/VictorTop/mcpconftest —— GitHub 镜像（https://github.com/vicTop-cw/mcpconftest）由 CI 自动同步（GitCode 根目录 `.sync-to-github` 开关控制，只增不删，以 GitCode 为源覆盖同名分支），**无需手动推送 GitHub，也不要直接改动 GitHub 镜像**。
*（内容由AI生成，仅供参考）*
