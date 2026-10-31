# mcpconftest Usage Guide

Complete usage documentation. Except for blocks explicitly labelled 示意, every console
excerpt below is a real reading from v0.10.0 on this working tree.

## Installation

```bash
# 一行命令安装并注册（Windows PowerShell）
iex ((irm https://raw.githubusercontent.com/vicTop-cw/mcpconftest/main/scripts/blackbox/install_onecmd.ps1).ToString().TrimStart([char]0xFEFF))
#    Linux / WSL
# curl -fsSL https://raw.githubusercontent.com/vicTop-cw/mcpconftest/main/scripts/blackbox/install.sh | bash

# 本地 / 离线（发布前自证推荐）：见 docs/INSTALL.md（release_zip.ps1 + -LocalZip）
```

开发 / 源码直跑：

```bash
moon add vicTop-cw/mcpconftest   # mooncakes.io 注册表
moon run cmd -- run              # = mcpconftest run
```

## Quick start

```bash
# 安装后直接可用；内建 fixture（无需外部 server）
mcpconftest run --fixture
# 开发态等价
moon run cmd -- run --fixture
```

Output（两条判定轴各自有名，不存在合并成一个词的"全绿"）:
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

`--fixture` 的退出码 0 说的是**轴1 探测器自检**与 `scripts/fixture-expected.json` 快照一致；
fixture 的**轴2 合规结论永远是 `NON-COMPLIANT`**（它就是故意的违规样本）。v0.9.0 及以前
打印的 `ALL GREEN` 横幅（同轮又读 `verdict: fail`、退出码 1）已删除，门禁步 G6 断言它不能复现。

## CLI reference

### `run` — Probe an MCP server

```bash
moon run cmd -- run [options]
```

Options:
- `--server <cmd>` — MCP server command (repeatable, probed in parallel)
- `--report <dir>` — Report output directory (default `./mcpconftest-report`, `""` disables)
- `--junit` — Also write JUnit XML report
- `--fixture` — Probe the built-in partially-compliant fixture and self-test the probe
  against `scripts/fixture-expected.json`（判定对象是探测器，不是任何真实服务器）

轴2（服务器合规）的整轮结论由 `Report::verdict()` 决定，求值次序即优先级，自上而下短路
（`src/lib/report.mbt`）。下列退出码适用于 `--server` 模式；`--fixture` 模式的退出码改由
轴1（探测器自检）决定，因此"verdict: fail + 退出码 0"是自检通过的正常组合：

1. 结果集为空 ⇒ `inconclusive`（退出码 3）
2. 存在 `session.not_established` ⇒ `inconclusive`（退出码 3）
3. 存在 `Fail && hard` ⇒ `fail`（退出码 1）
4. 存在 `skip_reason` 为空的 Skip ⇒ `inconclusive`（退出码 3）
5. 其余 ⇒ `pass`（退出码 0）

连不上的服务器不会被写成"规范违规"：`initialize` 出现 timeout/parse 即中止后续检查、
记 `session.not_established` 并整轮不可判定。

CLI 与报告的 `protocol:` / `Protocol:` 行区分两件事：前半是判定所依据的目标规范版本
（`2026-07-28`），括号里的 `observed:` 是从 initialize / server-discover 应答的
`result.protocolVersion` 实际观测到的协商版本，取不到时明确写 `not observed`；
`report.json` 里对应 `protocol_version` 与 `observed_protocol_version` 两个字段。

### `list-checks` — List available check categories

```bash
moon run cmd -- list-checks
```

实跑输出 28 项，id 形如 `mcp.<category>.<leaf>`，全部由 `specs/` 装配（L1），
每行携带该项规格的内容实算指纹。

### `explain-check` — Print one check's decision procedure

```bash
mcpconftest explain-check mcp.stateless.missing_capability
# 开发态：moon run cmd -- explain-check <check_id>
```

从规格直出该项的判定机制：规范依据（`norm.rule` / `norm.protocol_revisions`）、
可判定性约束（`applies` 的 min_revision / capability / phase / transport / backends）、
HARD 与 SOFT 子句的求值次序、`skip_when` 前提，以及"pass / fail / skip 三分出口"，
并同时打印存储指纹与内容实算指纹。缺参数 ⇒ 退出码 2（CLI ERROR）；
id 未登记 ⇒ 输出 `no spec for <id> (path: specs/…)`。

### `verify-corpus` — Replay the legal/violating contrast cases

```bash
mcpconftest verify-corpus
```

把 `corpus/<check_id>/pass|fail/*.json` 全部 56 条（28 项 × 合法+违规）灌进该项规格的
判据子句重放。**期望判定只取自目录名**，用例文件自身不携带期望，因此用例无法自证合法。
实测读数（js 与 native 一致）：

```
cases replayed : 56 / 56   rules without hard clauses counted as failures
mismatch=0 missing=0 rules=28
GATE: PASS (28 类规格的判据对合法/违规两侧均可判定且判对)      # exit 0
```

违规侧还会打印命中的判据子句（`└ 命中判据: …`）；`decision.hard` 为空的规格按 `NO-RULES`
计入失败——恒绿判据过不了这道门。

### `verify-specs` — Recompute spec fingerprints from rule content

```bash
mcpconftest verify-specs
```

对每份规格的 `norm` + `applies` + `decision` 规范化文本实算 sha256，与 `spec.json` 存储值比对；
漂移 ⇒ 打印 `DRIFT <check_id>` 并退出码 1（L4）。重新封签：
`python scripts/seal_spec_fingerprints.py`。

### `version` — Print version

```bash
mcpconftest version
# 开发态：moon run cmd -- version
```

### `serve` — Run as an MCP server

```bash
mcpconftest serve
```

按 2026-07-28 无状态 MCP 协议以 stdio 传输启动，暴露四个原生工具：
`run_probe`（对指定 MCP server 做合规探测，参数 `servers` / `report_dir` / `junit`）、
`list_checks`（检查项清单，与 CLI `list-checks` 同源）、`version`（版本）、
`explain_check`（参数 `check_id`，返回该项在规格里的判定机制，与 CLI `explain-check` 同源）。
另内嵌自实现 OpsEngine 的 `mcpcf.*` 七件内部工具（`ops_init` / `run_batch` / `verify` /
`watchdog` / `report` / `circuit` / `review`），它们不是协议检查项、不入规格树。
任何 stdio MCP 客户端可直接拉起。实测（`2026-07-28`，本工具自身的 `serve`）：
`initialize` 返回 `-32601`（该修订版已移除握手，版本与能力改由 `_meta` 与 `server/discover` 承载，
所以第 1 次和第 2 次调用得到同一条拒绝，"重复 initialize" 不是拒绝的理由）；
带齐 `_meta.io.modelcontextprotocol/{protocolVersion,clientInfo,clientCapabilities}` 的
`tools/list` 返回 11 个工具（上列 4 件原生 + 7 件 `mcpcf.*`）。

## Probe your own server

### stdio transport (default)

```bash
# Single server
moon run cmd -- run --server "node my-mcp-server.js"

# Multiple servers in parallel
moon run cmd -- run --server "node server-A.js" --server "python server-B.py"
```

### WebSocket transport

```bash
moon run cmd -- run --server "ws://localhost:3000/mcp"
```

## Report output

Every `run` (fixture or server probe) writes to the report directory
(default `./mcpconftest-report/`; `--report ""` disables writing;
`verify-specs` / `verify-corpus` / `explain-check` are self-check commands and write nothing):

| File | Format | Purpose |
|---|---|---|
| `report.json` | JSON | Machine-readable CI artifact |
| `report.md` | Markdown | Human-readable summary |
| `report.html` | HTML | Standalone styled page |
| `report-junit.xml` | JUnit XML | CI-native test results (only with `--junit`) |

### Exit codes

| Code | Meaning | 何时出现 |
|---|---|---|
| 0 | GATE PASS | `--fixture`：轴1 自检与快照一致；`--server`：轴2 verdict=pass（无 HARD 违规且无无理由 skip） |
| 1 | GATE FAIL | 轴2 存在 HARD 违规；或轴1 检出与快照不符；或 `verify-specs` / `verify-corpus` 规格语料门红 |
| 2 | CLI ERROR | 未知子命令、缺参数 |
| 3 | INCONCLUSIVE | 会话未建立 / 结果集为空 / 存在无理由 skip ⇒ 覆盖面未达 100%，**不得当作通过** |

不可判定单独占一个码（`3`），所以 CI 里 `0` 才是通过，"判不出来"不会被误读成绿。
契约同时写在 CLI `--help` 行（`Exit codes: 0=GATE PASS 1=GATE FAIL 2=CLI ERROR 3=INCONCLUSIVE`）
与 `docs/verdict-model.md`。

## Understanding results

### Severity levels

- ✅ **Pass** — Check passed
- ❌ **Fail (HARD)** — 规格 `decision.hard` 子句不满足，阻断 pass 结论（`verdict: fail`，退出码 1）
- ❌ **Fail (SOFT)** — `decision.soft` 子句不满足：计入报告与统计，但不阻断 pass 结论
- ⏭️ **Skip（带原因）** — 规格 `applies` 的版本 / 能力 / 状态 / 传输 / 后端约束不满足，
  本项**不可判**（不是"服务器不支持"的偷懒结论，也不是违规）；原因由引擎生成并写进报告
- ⚠️ **Warn** — Potential issue (non-critical)

skip 若缺原因 ⇒ 整轮 `inconclusive`（覆盖面自证失败）。三类出口的求值次序见
`docs/verdict-model.md` §2、§3。

### Sample report output（示意：第三方 server 的报告节选格式，非本机实测读数）

```markdown
# mcpconftest report
Server: `node my-mcp-server.js`
Protocol: 2026-07-28
Spec fingerprint: `sha256:f0dc74c0…c1f12e514`
Verdict: **fail**

## Summary
| Metric | Count |
|---|---|
| Pass | 28 |
| Fail | 2 |
| Skip | 2 |
| Warn | 0 |
| Total timing | 234ms |
| Avg per check | 7ms |

## Details
### ✅ init.jsonrpc (45ms)
jsonrpc=2.0

### ✅ init.server_info (45ms)
serverInfo present

### ❌ tools_list.description (HARD) (12ms)
tool missing description
{"name":"legacy_tool"}

### ⏭️ mcp.logging.setlevel (skip: 服务器未声明能力 logging（…）) (0ms)
约束不满足，本项未判定
```

## CI integration

### GitHub Actions / GitCode Actions

See `.github/workflows/ci.yml` and `.gitcode/workflows/ci.yml` for ready-to-use CI templates.

### CI gate script

```bash
bash scripts/ci.sh
```

Runs these gates, each one fail-capable (`set -euo pipefail`; the old version piped
`moon check | tail -1` and used `moon test … || true`, so red tests could not fail the build):

1. `moon check` — Static analysis, js + native，0 错误
2. `moon test` — Unit tests, js + native，`failed:` 必须为 0
3. CLI `verify-specs` — L4：规格指纹对规则内容实算，漂移即红
4. CLI `verify-corpus` — L3：56 条对照案例执行判对
5. e2e fixture regression — `moon run cmd/e2e`
6. L2 双端共识 — js 与 native 各跑一次 `verify-corpus`，比对汇总行且要求两侧读数非空
7. `verify-specs.ps1` — R3 实现↔规格双向闭合（本机无 pwsh 时打印跳过原因，不静默）
8. `run --fixture` + `verify-fixture.ps1` — R5 快照 diff（自检轴退出码必须为 0）
9. 判定轴回归门 — 无轴名的 `ALL GREEN` 复现即红；连不上的服务器必须退出码 3

铁律全量门（G1–G8）另有 `pwsh ./scripts/verify-iron-laws.ps1`，已在
`.github/workflows/ci.yml` 与 `.gitcode/workflows/ci.yml` 的 `iron-laws` job 中执行
（此前只在本地打包脚本 `release_zip.*` 里跑）；CI 还有 `spec-gates` job 跑 `verify-specs` + `verify-corpus`。

## Check categories

28 项检查（19 项有状态 + 9 项无状态核心），全部由 `specs/` 装配，id 形如 `mcp.<category>.<leaf>`。
权威清单以 `mcpconftest list-checks` 实跑输出为准；单项判定机制用 `mcpconftest explain-check <id>` 查看。

| # | Category | Checks |
|---|---|---|
| 1 | core (2) | `mcp.core.initialize`（jsonrpc / serverInfo / protocolVersion）、`mcp.core.capabilities`（响应结构） |
| 2 | tools (2) | `mcp.tools.list`（name + description 必填，受 `tools` 能力门控）、`mcp.tools.call`（未知工具须 -32601） |
| 3 | session (2) | `mcp.session.notifications`（未知通知后会话仍活）、`mcp.session.idempotency`（重复同请求） |
| 4 | resources (3) | `mcp.resources.list`（受 `resources` 能力门控）、`mcp.resources.read_error`（须 -32602；旧码 -32002 记 SOFT 待迁移；其余含 -32600 记 HARD）、`mcp.resources.subscribe`（受 `resources` 能力门控） |
| 5 | prompts (1) | `mcp.prompts.list`（name 必填，受 `prompts` 能力门控） |
| 6 | transport (2) | `mcp.transport.ping`（老式服务器须应答 ping；实现 `server/discover` 的无状态服务器以 -32601 拒绝属合规 ⇒ 带原因 skip，活体性由 keepalive 覆盖）、`mcp.transport.keepalive`（会话稳定性） |
| 7 | protocol (4) | `mcp.protocol.negotiation`（4 版本矩阵，含 1 个伪造版本作负例；规范登记版本清单见 `norm.protocol_revisions`）、`mcp.protocol.batch`、`mcp.protocol.id_matching`、`mcp.protocol.error_schema` |
| 8 | logging (1) | `mcp.logging.setlevel`（受 `logging` 能力门控） |
| 9 | completion (1) | `mcp.completion.complete`（受 `completion` 能力门控） |
| 10 | sampling (1) | `mcp.sampling.create_message`（受 `sampling` 能力门控） |
| 11 | stateless (9) | `mcp.stateless.discover` / `version_negotiation`（-32022 + data.supported）/ `self_describing`（每请求自描述 _meta）/ `missing_capability`（-32021）/ `list_cache`（ttlMs / cacheScope）/ `schema_2020_12` / `resource_error_code`（-32602）/ `mrtr` / `deprecations`；9 项均带 `applies.min_revision = "2026-07-28"`，版本更旧时跳过而非判违规 |

## Performance benchmark

Each check reports individual `timing_ms`. Summary includes `total_timing_ms` and `avg_per_check_ms`.

Example（示意）:
```
| Total timing | 234ms |
| Avg per check | 7ms |
```

## Multi-server parallel probe

```bash
moon run cmd -- run --server "mcp-server-A" --server "mcp-server-B" --report ./report --junit
```

All servers probed in parallel via `@async.all`. Aggregated report written once.

## Transport support

| Transport | Syntax | Use case |
|---|---|---|
| stdio | `--server "node server.js"` | Local MCP servers |
| WebSocket | `--server "ws://host:port/path"` | Remote MCP servers |

## Backends

安装器分发 JS 后端（Node ≥18，推荐 22+）；native 后端源码构建：

```bash
moon build --target native --release
# Windows: _build/native/release/build/cmd/cmd.exe
# Linux:   _build/native/release/build/cmd/cmd
```

`src/lib` 为 `js+native` 双 target；native 下 stdio 探测经 spawn 子进程真实工作，
WebSocket 探测经 `moonbitlang/async/websocket` 真实连接（`ws://` / `wss://`，文本帧
JSON-RPC，超时与关闭语义与 js 后端一致）。

## Troubleshooting

### "read failed" or "timeout"
- Server may not be responding within the default timeout (5000ms)
- Check that the server command is correct and executable
- 这类超时是**探测侧证据**，不会被写成服务器的规范违规：`initialize` 拿不到合法响应时
  整轮中止、记 `session.not_established`、输出 `GATE: INCONCLUSIVE` 并退出码 3（修启动命令，别改服务器）

### "spawn failed"
- Command not found in PATH
- Use absolute path: `--server "/usr/local/bin/node server.js"`
- 后果同上：会话起不来 ⇒ INCONCLUSIVE（退出码 3），不是 fail、更不是 pass

### Many checks skip
- skip 不再是"服务器不支持"的模糊结论，而是规格 `applies` 约束不满足（未声明该能力 /
  协商版本低于 `min_revision` / 会话阶段未到 / 传输或后端不匹配），报告里带引擎生成的原因
- 全部跳过或存在**无理由** skip ⇒ `verdict: inconclusive`、退出码 3：覆盖面未自证，禁止当通过
- Verify server speaks JSON-RPC 2.0 over stdio
