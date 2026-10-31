# 约束模型：规格如何**表达**并**执行**版本、能力与状态约束

> 版本：v1.0（2026-10-31，对应 mcpconftest v0.10.0）
> 本页回答赛事初审的第二条驳回意见："规格如何表达并执行版本、能力及状态相关约束也未说明清楚。"
> 结论：约束写在 `specs/**/spec.json` 的 `applies` 块里，由 `gate_applies()` 在派发前执行；
> 不满足时产出 `SKIP_WITH_REASON`（既不判合规也不判违规），并在报告与 `explain-check` 里给出原因文本。

## 1. 先承认 v0.9.0 的事实

v0.9.0 的 `spec.json` 有 9 个键，其中 5 个**没有任何代码读取**：

| 旧键 | 谁读它 | 后果 |
|---|---|---|
| `operations` | 无人 | 装饰 |
| `preconditions` | 无人 | `server_is_stdio`/`config_loaded`/`protocol_2026_07_28` 三个"前置条件"从未生效，`config_loaded` 干脆是虚构的（没有配置加载器） |
| `laws` | 无人 | 其中 `version_matrix_5_protocols` 与实现里的 4 版本矩阵互相打脸 |
| `backends` | 无人 | "双端共识"只存在于文字 |
| `version` | 无人 | 与 `moon.mod` 重复且会漂移 |

`specs.mbt` 只取 `check_id / category / title / fingerprint` 四个键——所以"规格即真源"当时只真到
*清单*层面，判据与约束仍然硬编码在 `checks.mbt` 里。**这五个死键已删除**，约束改由下面的结构承载并执行。

## 2. 新的规格结构（28 份全部到位）

```json
{
  "check_id": "mcp.stateless.missing_capability",
  "category": "stateless",
  "title": "缺失客户端能力（-32021）",
  "norm": {
    "operations": ["tools/call"],
    "protocol_revisions": ["2026-07-28"],
    "seps": ["SEP-2575"],
    "rule": "处理请求所需的客户端能力未在该请求的 clientCapabilities 中声明时，服务端 MUST 返回 error 且 code 为 -32021，并 MUST 在 error.data.requiredCapabilities 列出缺失能力，MUST NOT 静默执行。"
  },
  "applies": {
    "min_revision": "2026-07-28",
    "capability": "",
    "phase": "post_initialize",
    "transport": "",
    "backends": ["js", "native"]
  },
  "decision": {
    "hard": [ { "op": "eq", "path": "response.jsonrpc", "value": "2.0" }, … ],
    "soft": [ … ],
    "skip_when": "…本项前提是「该调用确实需要未声明的客户端能力」…工具本身不存在（-32601）则记 SKIP_WITH_REASON。"
  },
  "fingerprint": "sha256:…"
}
```

三块各有唯一职责：

| 块 | 回答 | 被执行的地方 |
|---|---|---|
| `norm` | 凭什么说这是规则（协议修订版 / SEP 编号 / 规则原文） | `explain-check` 展示；进入指纹 |
| `applies` | **能不能判**（版本、能力、会话阶段、传输、后端） | `gate_applies()` [src/lib/constraints.mbt:489](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L489) |
| `decision` | **怎么判**（HARD 子句按序求值，SOFT 子句只记录） | `check_assertion()` [src/lib/constraints.mbt:206](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L206) |

当场统计（`python` 读 28 份 spec.json 得到，非手写）：

- `applies.capability`：`tools` 1、`prompts` 1、`resources` 2、`logging` 1、`completion` 1、`sampling` 1，其余 21 项无能力前置
- `applies.min_revision`：`2026-07-28` 9 项（全部 `stateless/*`），其余 19 项任意版本
- `applies.phase`：`pre_initialize` 2 项（`core/initialize`、`core/capabilities`，即执行握手的那两项），`post_initialize` 26 项
- `norm.protocol_revisions` 与 `norm.seps`：SEP-2575×4、SEP-2549×1、SEP-2106×1、SEP-2164×1、SEP-2322×1、SEP-2577×1
- 子句规模：HARD 113 条、SOFT 20 条

## 3. 三类约束各自怎么被执行

### 3.1 版本约束

规格说：`applies.min_revision = "2026-07-28"`。
执行：会话在 `initialize` / `server/discover` 应答中被记录实际协商版本
（`Session.negotiated_revision`，[src/lib/session.mbt:58](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/session.mbt#L58) `observe_announcement`），
`gate_applies` 比较 `ctx.revision < applies.min_revision`（ISO 日期串可按字典序比较），
版本过旧 ⇒ 跳过并给出

```
规格要求协议版本 >= 2026-07-28，本次协商结果 2025-06-18
```

三点设计选择：

- **协商结果是观测值，不是断言值。** v0.9.0 的报告把 `protocol_version` 写死成字符串 `"2026-07-28"`
  （即"我声称的版本"而不是"服务器答的版本"）；现在它来自应答。
- **协商版本未知时不设门槛**（`ctx.revision == ""` ⇒ 不跳过），把"能不能判"留给具体检查项自己依据响应判定，
  避免用一个空的观测值把所有检查全跳过、然后把"零覆盖"读成"没违规"。
- 版本矩阵来自规格：`norm.protocol_revisions` 是可审计来源标注；旧的 `laws: version_matrix_5_protocols`
  这类无人读取又与实现矛盾的声明随死键一并删除。

单测配对（一正一反，防恒绿）：`gate_version_constraint`，
`moon test src/lib --target js|native` → `Total tests: 40, passed: 40`。

### 3.2 能力约束

规格说：`applies.capability = "logging"`。
执行：`gate_applies` 检查 `Session.declared_capabilities`（initialize/server/discover 的 `result.capabilities` 对象）
里是否存在该键；不存在 ⇒ 跳过并给出

```
服务器未声明能力 logging（initialize/server/discover 的 result.capabilities 中不存在）
```

这一条把 v0.9.0 的"事后猜"改成"事前判"：以前是发出请求、拿到 `-32601` 再倒推"大概是不支持"，
现在先看宣告再决定要不要发。实测差异（fixture 上跑，非示例）：

```
SKIP  mcp.logging.setlevel       | 服务器未声明能力 logging（…）
SKIP  mcp.completion.complete    | 服务器未声明能力 completion（…）
SKIP  mcp.sampling.create_message| 服务器未声明能力 sampling（…）
```

同时撤销两处**把合规服务器判成违规**的硬编码（这正是"修复到全绿"不可达的成因）：

| 检查 | v0.9.0 | v0.10.0 |
|---|---|---|
| `mcp.tools.list` | 未声明 `tools` 能力 ⇒ 判服务器违规 | `applies.capability="tools"`：不实现工具的服务器 ⇒ 跳过并说明；实现了才检查其 schema |
| `mcp.prompts.list` / `mcp.resources.list` | 同上（`-32601` 直接判 FAIL） | 同 `tools`，按能力门控 |
| `mcp.core.capabilities` | 必须声明 `tools` 才 PASS | `capabilities` 对象存在即 PASS，`tools` 有无写进消息文本 |

能力声明本身仍然是可选集合——规范要求"宣告你支持的"，不要求"必须支持某些"，判据按此对齐。

### 3.3 状态（会话阶段）约束

会话状态机是新增的（v0.9.0 的 `Session` 只有 `next_id / alive / handle_id / transport`，没有任何阶段位）：

```
pre_initialize ──initialize 应答──> post_initialize ──notifications/initialized──> post_initialized
```

- 字段：`Session.phase`（[src/lib/session.mbt:31](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/session.mbt#L31)）
- 推进：`observe_announcement()`（[:58](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/session.mbt#L58)）、`mark_initialized()`（[:81](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/session.mbt#L81)）
- 判定：`phase` 取**"至少到达"**语义（`phase_rank` 比较），因此握手后的检查在
  `post_initialized` 阶段照样可判；阶段不够 ⇒ 跳过并给出
  `规格要求会话阶段至少 post_initialize，当前阶段 pre_initialize`

为什么"会话未建立"没有做成 `phase` 约束：它的后果是**整轮不可判**，不是"这一项跳过"。
因此由 `probe_server` 直接短路并记 `session.not_established`（[src/lib/probe.mbt:226](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/probe.mbt#L226)），
`Report::verdict()` 把它归入 `inconclusive`（退出码 3）。详见 [docs/verdict-model.md](./verdict-model.md)。

单测配对：`gate_phase_constraint`、`session_observes_announcement`、`unestablished_session_is_inconclusive`。

### 3.4 传输与后端约束（顺带把 L2 变成真门）

`applies.transport`（`stdio`/`websocket`）与 `applies.backends`（`["js","native"]`）也被执行；
后端名由 target 侧的 `backend_name()` 提供。"双端共识"从文字变成门禁：
同一批 56 条对照案例分别在 js 与 native 上回放，两侧汇总读数必须**非空且逐字相同**
（`verify-iron-laws.ps1` G8；`scripts/ci.sh` L2 段）。

## 4. 规格改动会被立刻发现（指纹不再循环）

`fingerprint` 以前是把各 spec 里手抄的 `sha256:…` 常量再哈希一次——自证循环，改了规则也不会变。
现在：

```
canonical_text = check_id, rule, protocol_revisions, seps, operations,
                 applies(5 字段), skip_when, hard[], soft[]（子句参数按键名排序）
fingerprint    = sha256(canonical_text)
```

（[src/lib/constraints.mbt:659](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L659) `spec_canonical_text`、[:704](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/constraints.mbt#L704) `spec_fingerprint_compute`）

- 改一条 HARD 子句、改一个能力/版本/阶段约束 ⇒ 指纹变 ⇒ `moon run cmd -- verify-specs` 红
- 只改标题（展示字段，不参与判定）⇒ 指纹不变（单测 `fingerprint_tracks_deciding_content` 双向钉住）
- 重新封指纹：`python scripts/seal_spec_fingerprints.py`（新值只取引擎输出，脚本自己不重算）
- `scripts/fixture-expected.json` 里钉了联合指纹，判据一变、快照不更新就红 ⇒ 报告可追溯到"哪版判据判的"

## 5. 规格缺失时的态度

`gated_check`（[src/lib/probe.mbt:67](file:///absolute/path/E:/IDEProjects/AI/mcpconftest/src/lib/probe.mbt#L67)）区分两种情况：

| 情况 | 行为 | 理由 |
|---|---|---|
| 整个 `specs/` 树不可读（发行包） | 不门控，照常探测 | 无规格 ≠ 有违规 |
| 规格树存在但**这个** `check_id` 没有 spec.json | `HARD` 结论："规格缺失，判定不可执行" | 未被规格登记的判定本身就是违规实现（R3） |

## 6. 复核命令

```bash
moon run cmd -- explain-check mcp.stateless.missing_capability  # 单项：依据/约束/判据/出口
moon run cmd -- verify-specs      # 内容实算指纹，无漂移
moon run cmd -- verify-corpus     # 56 条对照案例判对
moon test --target native         # 约束求值的成对单测
pwsh ./scripts/verify-iron-laws.ps1   # G1-G8（含 G8 双端共识）
```

*（内容由 AI 生成，仅供参考）*
