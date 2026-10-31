# 合法行为 / 违规行为对照案例（逐类）

> 本页由 `python scripts/gen_contrast_doc.py` 生成，数据源三处：`specs/**/spec.json`（判据与约束）、`corpus/**`（对照案例）、`moon run cmd -- verify-corpus`（判据执行结果）。任何规格或语料改动后必须重跑本脚本，并重跑 `pwsh ./scripts/verify-iron-laws.ps1`。

- 对照案例回放条数：**56 / 56**（每类 pass 侧 + fail 侧各一条）
- 引擎结论：`GATE: PASS (28 类规格的判据对合法/违规两侧均可判定且判对)`
- 期望值来源：**目录名**（`corpus/<check_id>/pass|fail/`）。用例文件里的 `kind` 字段判定核从不读取，因此案例无法自行宣称自己合法。
- 三向门：合法侧必须判成 pass（否则把合规服务器误判成违规，「修复到全绿」不可达）；违规侧必须判成 fail（否则漏检）；判据命中项必须点名到子句（否则「两边都不判」也能绿）。

## 判据算子（decision.hard / decision.soft 可用词汇）

路径以 `request.` / `response.` 开头，指向录制会话里的请求与响应；JSON 键本身含点（如 `io.modelcontextprotocol/protocolVersion`）时可正常寻址。

- `present` / `absent` — 该路径存在 / 不存在（null 视为不存在）
- `eq` — 标量相等；数字归一化，`42` 与 `42.0` 同值（跨后端 JSON 往返不产生假违规）
- `in` — 取值必须落在逗号分隔的允许集内
- `nonempty` — 字符串/数组/对象非空
- `min_len` — 数组长度下限
- `no_error` / `has_error` — 响应不是 / 是 JSON-RPC error
- `error_code` — `response.error.code` 等于给定码
- `ref_eq` — 两条路径取值相等（用于 id 匹配）
- `all_items_have` / `all_items_op` — 数组每个元素都含该字段 / 都满足子算子
- `implies` — 条件子句：`if` 成立时 `then` 必须成立
- `deprecated_annotated` — SEP-2577：列出的弃用能力若被声明，必须带 `deprecated: true`

## 逐类对照

### 1. `mcp.core.initialize` — initialize 握手检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`initialize, notifications/initialized`
- 判据（规格原文）：握手响应必须是 JSON-RPC 2.0 的 success 响应：MUST 给出 result.serverInfo（含非空 name 与 version），并 MUST 给出 result.protocolVersion，其值必须是已登记的协议版本之一且等于客户端请求的版本。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`pre_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（6 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` path=``
  - `nonempty` path=`response.result.serverInfo.name`
  - `nonempty` path=`response.result.serverInfo.version`
  - `in` path=`response.result.protocolVersion`　value=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`
  - `ref_eq` path=`response.result.protocolVersion`　ref=`request.protocolVersion`
- 跳过条件（规格声明）：响应为 -32601 且 error.message 声明服务端只讲 2026-07-28（握手已被该版本移除）时，本项不可判定，改由 mcp.stateless.discover 判定；notifications/initialized 能否被接受不体现在单条响应记录里，由实探另行记录。

  - 合法行为 `corpus/mcp.core.initialize/pass/01.json`：请求 `initialize` → result keys: protocolVersion, serverInfo ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：jsonrpc=2.0 + serverInfo + protocolVersion 匹配
  - 违规行为 `corpus/mcp.core.initialize/fail/01.json`：请求 `initialize` → result keys: protocolVersion, serverInfo ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：protocolVersion 不匹配期望
    - 命中判据：`in response.result.protocolVersion : 2025-01-01 不在允许集 [2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28]`

### 2. `mcp.core.capabilities` — capabilities 响应结构检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`initialize, server/discover`
- 判据（规格原文）：服务端 MUST 在 initialize（2026-07-28 起为 server/discover）的成功结果里给出 result.capabilities 对象，作为能力声明的唯一依据；未声明的能力客户端不得假定可用。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`pre_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.capabilities`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `present` path=`response.result.capabilities.tools`
- 跳过条件（规格声明）：响应为 error（握手或发现不可用）时没有 capabilities 可判定；SOFT 项只反映实探固定关心的 tools 能力，不构成违规。

  - 合法行为 `corpus/mcp.core.capabilities/pass/01.json`：请求 `initialize` → result keys: capabilities ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：声明 tools 能力
  - 违规行为 `corpus/mcp.core.capabilities/fail/01.json`：请求 `initialize` → result keys: serverInfo ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：未声明 capabilities
    - 命中判据：`present response.result.capabilities : 缺失`
    - SOFT 观察：soft: present response.result.capabilities.tools : 缺失

### 3. `mcp.tools.list` — tools/list 工具 schema 检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`tools/list`
- 判据（规格原文）：tools/list 的成功结果 MUST 含 result.tools 数组，其中每个 Tool 对象 MUST 含非空字符串 name，并 MUST 含 description（本项目按规范推荐把 description 当作必填字段判定）。
- 可判定前提（applies）：capability=`tools`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（6 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.tools`
  - `all_items_have` path=`response.result.tools`　field=`name`
  - `all_items_op` path=`response.result.tools`　field=`name`　sub_op=`nonempty`
  - `all_items_have` path=`response.result.tools`　field=`description`
- 跳过条件（规格声明）：响应为 error（服务端未实现 tools/list 或未声明 tools 能力）时本项无 schema 可判定；空 tools 数组是合法结果，所有逐条算子按空真成立。inputSchema 在本版本仍是推荐而非必填，其必填化由 2026-07-28 的 mcp.stateless.schema_2020_12 判定。 服务器未在 initialize/server/discover 的 result.capabilities 中声明 tools 能力时，本项不可判定（规范允许不实现），记 SKIP_WITH_REASON。

  - 合法行为 `corpus/mcp.tools.list/pass/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：tools 数组含 name/description
  - 违规行为 `corpus/mcp.tools.list/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：工具缺 description
    - 命中判据：`all_items_have response.result.tools : 元素缺字段：[0].description`

### 4. `mcp.tools.call` — tools/call 错误路径检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`tools/call`
- 判据（规格原文）：调用不存在的工具 MUST 返回 JSON-RPC error 对象且 error.code 为 -32601（Method Not Found），MUST NOT 返回 success result，也 MUST NOT 用其它自定义码替代。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `has_error` 
  - `eq` path=`response.error.code`　value=`-32601`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `nonempty` path=`response.error.message`
- 跳过条件（规格声明）：探测的工具名由本工具固定生成为不存在的 __mcpconftest_nonexistent__；若服务端把该名字实现为真实工具，则本项观察不到未知工具路径，不可判定。

  - 合法行为 `corpus/mcp.tools.call/pass/01.json`：请求 `tools/call` → error -32601 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：未知工具返回 -32601
  - 违规行为 `corpus/mcp.tools.call/fail/01.json`：请求 `tools/call` → error -32000 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：未知工具返回非 -32601
    - 命中判据：`eq response.error.code : 期望 -32601，实得 -32000`

### 5. `mcp.session.notifications` — 未知通知后会话活性检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`notifications/initialized, notifications/unknown, tools/list`
- 判据（规格原文）：服务端 MUST 静默忽略无法识别的通知而不断开会话：收到未知通知后的第一个请求 MUST 得到 JSON-RPC 2.0 的 success result，而不是 error。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result`
- 跳过条件（规格声明）：记录里没有未知通知之后的请求响应（会话在传输层已断开，响应为空）时无法判定，实探按 timeout 记为传输错误而不是协议违规。

  - 合法行为 `corpus/mcp.session.notifications/pass/01.json`：请求 `notifications/unknown` → result keys:  ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：未知通知后会话存活
  - 违规行为 `corpus/mcp.session.notifications/fail/01.json`：请求 `notifications/unknown` → error -32600 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：未知通知导致会话中断
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result : 缺失`

### 6. `mcp.session.idempotency` — 重复请求幂等性检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`tools/list, resources/list, prompts/list`
- 判据（规格原文）：列举类只读请求 MUST 不改变服务端状态：其结果里的每个条目都必须是可重复得到的完整条目（Tool 条目 MUST 声明 inputSchema），否则重复列举必然返回不同结果。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.tools`
  - `all_items_have` path=`response.result.tools`　field=`inputSchema`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `all_items_have` path=`response.result.tools`　field=`name`
- 跳过条件（规格声明）：判定核一次只回放一条 request/response 记录，无法表达两次调用 result 的逐字相等；跨调用比较只存在于实探（同一 tools/list 连发两次后比对），单条记录只能判定其自洽性。

  - 合法行为 `corpus/mcp.session.idempotency/pass/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：重复 tools/list 结果一致
  - 违规行为 `corpus/mcp.session.idempotency/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：重复调用结果不同
    - 命中判据：`all_items_have response.result.tools : 元素缺字段：[0].inputSchema`

### 7. `mcp.resources.list` — resources/list schema 检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`resources/list`
- 判据（规格原文）：声明 resources 能力后，resources/list 的成功结果 MUST 含 result.resources 数组，其中每个 Resource MUST 同时含 uri 与 name。
- 可判定前提（applies）：capability=`resources`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.resources`
  - `all_items_have` path=`response.result.resources`　field=`uri`
  - `all_items_have` path=`response.result.resources`　field=`name`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `all_items_op` path=`response.result.resources`　field=`uri`　sub_op=`nonempty`
- 跳过条件（规格声明）：响应为 error（服务端未声明 resources 能力）时本项无 schema 可判定，属能力缺失而非违规；空 resources 数组合法，逐条算子按空真成立。 服务器未在 initialize/server/discover 的 result.capabilities 中声明 resources 能力时，本项不可判定（规范允许不实现），记 SKIP_WITH_REASON。

  - 合法行为 `corpus/mcp.resources.list/pass/01.json`：请求 `resources/list` → result keys: resources ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：resources 数组含 name/uri
  - 违规行为 `corpus/mcp.resources.list/fail/01.json`：请求 `resources/list` → result keys: resources ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：资源缺 name
    - 命中判据：`all_items_have response.result.resources : 元素缺字段：[0].name`

### 8. `mcp.resources.read_error` — resources/read 错误路径检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`resources/read`
- 判据（规格原文）：读取不存在的资源 MUST 返回 JSON-RPC error 而不是 success result，且 MUST 使用 -32602（Invalid Params）表示该资源参数无效。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `has_error` 
  - `eq` path=`response.error.code`　value=`-32602`
- SOFT 子句（2 条，计入报告不阻断结论）：
  - `absent` path=`response.result`
  - `nonempty` path=`response.error.message`
- 跳过条件（规格声明）：探测使用的 uri 由本工具固定生成为不存在的资源；若服务端确实存在该 uri，则观察不到错误路径，本项不可判定。

  - 合法行为 `corpus/mcp.resources.read_error/pass/01.json`：请求 `resources/read` → error -32602 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：缺失资源返回 -32602
  - 违规行为 `corpus/mcp.resources.read_error/fail/01.json`：请求 `resources/read` → result keys: content ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：缺失资源返回成功
    - 命中判据：`has_error  : 期望 JSON-RPC error，实得 result`
    - 命中判据：`eq response.error.code : 缺失，期望 -32602`
    - SOFT 观察：soft: absent response.result : 不应存在却存在; nonempty response.error.message : 缺失

### 9. `mcp.prompts.list` — prompts/list schema 检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`prompts/list`
- 判据（规格原文）：声明 prompts 能力后，prompts/list 的成功结果 MUST 含 result.prompts 数组，其中每个 Prompt MUST 含非空字符串 name。
- 可判定前提（applies）：capability=`prompts`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.prompts`
  - `all_items_have` path=`response.result.prompts`　field=`name`
  - `all_items_op` path=`response.result.prompts`　field=`name`　sub_op=`nonempty`
- 跳过条件（规格声明）：响应为 error（服务端未声明 prompts 能力）时无 schema 可判定；空 prompts 数组合法，逐条算子按空真成立。 服务器未在 initialize/server/discover 的 result.capabilities 中声明 prompts 能力时，本项不可判定（规范允许不实现），记 SKIP_WITH_REASON。

  - 合法行为 `corpus/mcp.prompts.list/pass/01.json`：请求 `prompts/list` → result keys: prompts ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：prompts 数组含 name
  - 违规行为 `corpus/mcp.prompts.list/fail/01.json`：请求 `prompts/list` → result keys: prompts ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：prompt 缺 name
    - 命中判据：`all_items_have response.result.prompts : 元素缺字段：[0].name`
    - 命中判据：`all_items_op response.result.prompts : nonempty 不满足：[0].name`

### 10. `mcp.transport.ping` — ping 保活检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25`　seps=`-`　operations=`ping`
- 判据（规格原文）：在仍保留 ping 方法的协议版本里，服务端 MUST 对 ping 请求返回 JSON-RPC 2.0 的 success result（可为空对象），MUST NOT 返回 error 或让请求超时。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result`
- 跳过条件（规格声明）：会话协商到 2026-07-28（该版本移除 ping，服务端以 -32601 拒绝是合法行为）时本项不可判定，活性改由 mcp.transport.keepalive 判定；判定核没有「版本上限」表达，只能由 skip 说明。

  - 合法行为 `corpus/mcp.transport.ping/pass/01.json`：请求 `ping` → result keys:  ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：ping 返回成功
  - 违规行为 `corpus/mcp.transport.ping/fail/01.json`：请求 `ping` → error -32000 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：ping 超时无响应
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result : 缺失`

### 11. `mcp.transport.keepalive` — 长会话稳定性检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`ping, tools/list`
- 判据（规格原文）：同一会话内连续发起的保活调用 MUST 每一次都得到 JSON-RPC 2.0 的 success result：任何后续调用返回 error 或超时都说明会话不稳定，属违规。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result`
- 跳过条件（规格声明）：传输层没有任何响应（进程退出/管道断裂）时记录里没有 response 对象，本项按传输错误处理而不是协议违规；单条记录也无法表达「连续三次」的次数，次数由实探保证。

  - 合法行为 `corpus/mcp.transport.keepalive/pass/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：连续多次调用会话稳定
  - 违规行为 `corpus/mcp.transport.keepalive/fail/01.json`：请求 `tools/list` → error -32000 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：后续调用会话中断
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result : 缺失`

### 12. `mcp.protocol.negotiation` — 协议版本协商矩阵检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`initialize, tools/list`
- 判据（规格原文）：客户端请求的协议版本落在已登记版本集合内时，服务端 MUST 返回 success result，并把 result.protocolVersion 回显为该请求版本；回显值本身 MUST 也属于该版本集合。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `in` path=`response.result.protocolVersion`　value=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`
  - `ref_eq` path=`response.result.protocolVersion`　ref=`request.protocolVersion`
- 跳过条件（规格声明）：请求的版本不在登记集合内（如 1999-01-01/2099-01-01）时，正确行为是返回 error，本项的 ref_eq/in 只用于版本被支持的那一侧；2026-07-28 的内联协商由 mcp.stateless.version_negotiation 判定。

  - 合法行为 `corpus/mcp.protocol.negotiation/pass/01.json`：请求 `initialize` → result keys: protocolVersion ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：协议版本矩阵全部兼容
  - 违规行为 `corpus/mcp.protocol.negotiation/fail/01.json`：请求 `initialize` → error -32602 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：拒绝协商版本
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`in response.result.protocolVersion : 缺失，允许集 [2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28]`
    - 命中判据：`ref_eq response.result.protocolVersion : response.result.protocolVersion=<缺失> 与 request.protocolVersion=2026-07-28 不一致`

### 13. `mcp.logging.setlevel` — logging/setLevel 能力检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`logging/setLevel`
- 判据（规格原文）：声明 logging 能力的服务端 MUST 接受带合法 level 的 logging/setLevel 并返回 JSON-RPC 2.0 的 success result，MUST NOT 以 error 拒绝。
- 可判定前提（applies）：capability=`logging`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `in` path=`request.level`　value=`debug,info,notice,warning,error,critical,alert,emergency`
- 跳过条件（规格声明）：服务端未声明 logging 能力时本项不该运行（applies.capability 门控为 SKIP_WITH_REASON），返回 -32601 属合法缺席而不是违规；日志级别实际生效需要 notifications/message 事件流，单条响应无法判定。

  - 合法行为 `corpus/mcp.logging.setlevel/pass/01.json`：请求 `logging/setLevel` → result keys:  ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：setLevel 正常响应
  - 违规行为 `corpus/mcp.logging.setlevel/fail/01.json`：请求 `logging/setLevel` → error -32602 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：setLevel 报错
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result : 缺失`

### 14. `mcp.completion.complete` — prompt 补全检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`completion/complete`
- 判据（规格原文）：声明 completion 能力后，completion/complete MUST 返回 success result，且 result MUST 含 completion 对象、completion MUST 含 values 数组。
- 可判定前提（applies）：capability=`completion`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.completion`
  - `present` path=`response.result.completion.values`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `all_items_op` path=`response.result.completion.values`　field=``　sub_op=`nonempty`
- 跳过条件（规格声明）：服务端未声明 completion 能力时由 applies.capability 门控为 SKIP_WITH_REASON；探测引用的 prompt/ref 可能不存在，此时 -32601/-32602 表示能力缺席而不是结果 schema 违规。

  - 合法行为 `corpus/mcp.completion.complete/pass/01.json`：请求 `completion/complete` → result keys: completion ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：completion 返回建议
  - 违规行为 `corpus/mcp.completion.complete/fail/01.json`：请求 `completion/complete` → error -32601 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：completion 缺 result
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result.completion : 缺失`
    - 命中判据：`present response.result.completion.values : 缺失`
    - SOFT 观察：soft: all_items_op response.result.completion.values : 非数组或缺失

### 15. `mcp.resources.subscribe` — resources/subscribe 订阅能力检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`resources/subscribe, notifications/resources/updated`
- 判据（规格原文）：服务端在能力声明里给出 resources 能力后，对请求的 resources/subscribe MUST 被接受并返回 JSON-RPC 2.0 的 success result，MUST NOT 以 -32602 之类的参数错误拒绝。
- 可判定前提（applies）：capability=`resources`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result`
- 跳过条件（规格声明）：服务端未声明 resources 订阅能力时本项不该运行（由 applies.capability 门控为 SKIP_WITH_REASON）；订阅之后是否收到 notifications/resources/updated 需要事件流记录，单条请求响应无法判定。

  - 合法行为 `corpus/mcp.resources.subscribe/pass/01.json`：请求 `resources/subscribe` → result keys:  ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：订阅成功
  - 违规行为 `corpus/mcp.resources.subscribe/fail/01.json`：请求 `resources/subscribe` → error -32602 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：订阅被拒
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result : 缺失`

### 16. `mcp.sampling.create_message` — sampling/createMessage 能力检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`sampling/createMessage`
- 判据（规格原文）：声明 sampling 能力后，sampling/createMessage MUST 返回 success result，且该结果 MUST 是一条消息：含 role 与 content 对象；content.type 为 text 时 MUST 携带 text 字段。
- 可判定前提（applies）：capability=`sampling`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.role`
  - `present` path=`response.result.content`
  - `implies` if=`eq|response.result.content.type|text`　then=`present|response.result.content.text|`
- 跳过条件（规格声明）：服务端未声明 sampling 能力时由 applies.capability 门控为 SKIP_WITH_REASON；采样需要用户/模型在环，超时或没有响应时属传输层不可判定而不是消息结构违规。

  - 合法行为 `corpus/mcp.sampling.create_message/pass/01.json`：请求 `sampling/createMessage` → result keys: content, role ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：采样返回消息
  - 违规行为 `corpus/mcp.sampling.create_message/fail/01.json`：请求 `sampling/createMessage` → error -32602 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：采样报错
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`present response.result.role : 缺失`
    - 命中判据：`present response.result.content : 缺失`

### 17. `mcp.protocol.batch` — JSON-RPC 批量请求处理检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25`　seps=`-`　operations=`ping, tools/list, tools/call`
- 判据（规格原文）：支持批量的协议版本 MUST 逐个应答批量请求数组：响应本身 MUST 是数组，元素个数不得少于请求条数，每个元素 MUST 是 jsonrpc=2.0 的完整响应，且 MUST NOT 用单个 error 整体拒绝批量。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `nonempty` path=`response`
  - `min_len` path=`response`　value=`1`
  - `all_items_have` path=`response`　field=`jsonrpc`
  - `all_items_op` path=`response`　field=`jsonrpc`　sub_op=`eq`　value=`2.0`
  - `no_error` 
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `all_items_have` path=`response`　field=`id`
- 跳过条件（规格声明）：会话协商到 2026-07-28（该版本移除批量，服务端以 -32600/-32601 整体拒绝批量数组是合法行为）时本项不可判定；判定核没有「版本上限」表达，响应条目数与请求条目数的相等关系也无法比较，只能约束不少于 1 条。

  - 合法行为 `corpus/mcp.protocol.batch/pass/01.json`：请求 `（批量请求数组，2 条）` → 响应为数组（2 条） ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：批量请求逐条响应
  - 违规行为 `corpus/mcp.protocol.batch/fail/01.json`：请求 `（批量请求数组，2 条）` → error -32600 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：批量请求整体失败
    - 命中判据：`min_len response : 非数组或缺失`
    - 命中判据：`all_items_have response : 非数组或缺失`
    - 命中判据：`all_items_op response : 非数组或缺失`
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - SOFT 观察：soft: all_items_have response : 非数组或缺失

### 18. `mcp.protocol.id_matching` — JSON-RPC id 匹配检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`tools/list, ping`
- 判据（规格原文）：服务端对带 id 的请求 MUST 返回带 id 的响应，且响应 id 的值 MUST 与请求 id 的值一致（数字与字符串按文本比较，不得错配、不得丢失）。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `present` path=`response.id`
  - `ref_eq` path=`response.id`　ref=`request.id`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `present` path=`request.id`
- 跳过条件（规格声明）：请求是通知（无 id）时本项不适用；ref_eq 只比较规范化后的文本，数字 42 与字符串 "42" 会被判为相等，类型严格相等只能由实探的 Json 比较保证。

  - 合法行为 `corpus/mcp.protocol.id_matching/pass/01.json`：请求 `ping` → result keys:  ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：响应 id 与请求一致
  - 违规行为 `corpus/mcp.protocol.id_matching/fail/01.json`：请求 `ping` → result keys:  ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：响应 id 不匹配
    - 命中判据：`ref_eq response.id : response.id=43 与 request.id=42 不一致`

### 19. `mcp.protocol.error_schema` — Error 响应 schema 符合性检查

- 规范依据：revisions=`2024-11-05,2025-03-26,2025-06-18,2025-11-25,2026-07-28`　seps=`-`　operations=`unknown/method, tools/call, resources/read`
- 判据（规格原文）：JSON-RPC error 响应 MUST 含 jsonrpc=2.0、整数 error.code（取值为 JSON-RPC 保留码或约定业务码，落在 -32768..-32000 区间内）与非空字符串 error.message，且 MUST NOT 同时携带 result。
- 可判定前提（applies）：capability=`-`　min_revision=`-`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `has_error` 
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `present` path=`response.error.code`
  - `nonempty` path=`response.error.message`
  - `absent` path=`response.result`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `eq` path=`response.error.code`　value=`-32601`
- 跳过条件（规格声明）：判定核没有数值区间算子，code 是否落在 -32768..-32000 只能由 norm.rule 供人工复核；探测固定发送未实现的方法名以必然取得 error 响应，若服务端返回 result 则本项按违规判定。

  - 合法行为 `corpus/mcp.protocol.error_schema/pass/01.json`：请求 `tools/call` → error -32601 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：error 含 code/message
  - 违规行为 `corpus/mcp.protocol.error_schema/fail/01.json`：请求 `tools/call` → error -32601 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：error 缺 message
    - 命中判据：`nonempty response.error.message : 缺失`

### 20. `mcp.stateless.discover` — server/discover 无状态能力发现检查

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2575`　operations=`server/discover`
- 判据（规格原文）：2026-07-28 服务端 MUST 实现 server/discover：响应 MUST 是 success result，其中 MUST 含非空 supportedVersions 数组与 capabilities 对象，MUST NOT 以 -32601 拒绝该方法。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `nonempty` path=`response.result.supportedVersions`
  - `present` path=`response.result.capabilities`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `present` path=`response.result.serverInfo`
- 跳过条件（规格声明）：会话协商结果早于 2026-07-28 时由 applies.min_revision 门控为 SKIP_WITH_REASON；2026-07-28 允许 serverInfo 位于 result._meta["io.modelcontextprotocol/serverInfo"]，判定核不能表达「两处之一」的选言，故 serverInfo 只作 SOFT 提示。

  - 合法行为 `corpus/mcp.stateless.discover/pass/01.json`：请求 `server/discover` → result keys: capabilities, instructions, serverInfo, supportedVersions ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：server/discover 返回 supportedVersions/capabilities/serverInfo
  - 违规行为 `corpus/mcp.stateless.discover/fail/01.json`：请求 `server/discover` → error -32601 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：server/discover 未实现（-32601），违反 2026-07-28 规范 MUST 要求
    - 命中判据：`no_error  : 响应为 JSON-RPC error`
    - 命中判据：`nonempty response.result.supportedVersions : 缺失`
    - 命中判据：`present response.result.capabilities : 缺失`
    - SOFT 观察：soft: present response.result.serverInfo : 缺失

### 21. `mcp.stateless.version_negotiation` — 无状态内联版本协商检查（-32022）

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2575`　operations=`tools/list`
- 判据（规格原文）：2026-07-28 的版本协商是内联的：请求携带不受支持的 protocolVersion 时，服务端 MUST 返回 error 且 error.code 为 -32022，并 MUST 在 error.data.supported 里列出支持的版本，MUST NOT 照常处理该请求。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `has_error` 
  - `eq` path=`response.error.code`　value=`-32022`
  - `nonempty` path=`response.error.data.supported`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `nonempty` path=`response.error.message`
- 跳过条件（规格声明）：本项只在「所请求版本确不在服务端支持集合内」的前提下成立；判定核无法从单条记录自行判断版本是否受支持（没有集合成员的反向算子），该前提由探测固定发送 2099-01-01 保证，若服务端支持所请求版本则应记 SKIP 而不是违规。

  - 合法行为 `corpus/mcp.stateless.version_negotiation/pass/01.json`：请求 `tools/list` → error -32022 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：不支持版本请求返回 -32022 且 data.supported 列出支持版本
  - 违规行为 `corpus/mcp.stateless.version_negotiation/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：server 接受不支持协议版本并正常处理（未内联协商）
    - 命中判据：`has_error  : 期望 JSON-RPC error，实得 result`
    - 命中判据：`eq response.error.code : 缺失，期望 -32022`
    - 命中判据：`nonempty response.error.data.supported : 缺失`
    - SOFT 观察：soft: nonempty response.error.message : 缺失

### 22. `mcp.stateless.self_describing` — 每请求自描述 _meta 检查

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2575`　operations=`tools/list`
- 判据（规格原文）：2026-07-28 无状态模式下每个请求 MUST 自带 _meta 里的 io.modelcontextprotocol/protocolVersion、clientInfo 与 clientCapabilities；缺少自描述信息的请求 MUST 以 -32602（Invalid Params）拒绝，服务端 MUST NOT 依据历史会话推断客户端版本与能力。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `implies` if=`absent|request._meta.io.modelcontextprotocol/protocolVersion`　then=`eq|response.error.code|-32602`
  - `implies` if=`absent|request._meta.io.modelcontextprotocol/clientInfo`　then=`eq|response.error.code|-32602`
  - `implies` if=`absent|request._meta.io.modelcontextprotocol/clientCapabilities`　then=`eq|response.error.code|-32602`
  - `implies` if=`present|request._meta.io.modelcontextprotocol/protocolVersion`　then=`no_error|response|`
- 跳过条件（规格声明）：响应完全没有 error 也没有 result（传输中断）时不可判定；带完整 _meta 的请求仍可能因其它合法原因报错，此时由对应方法自身的检查判定，本项的 no_error 蕴含式会记为违规并需人工复核。

  - 合法行为 `corpus/mcp.stateless.self_describing/pass/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：请求携带完整 _meta（protocolVersion/clientInfo/clientCapabilities）被正常处理
  - 违规行为 `corpus/mcp.stateless.self_describing/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：缺 _meta.protocolVersion 的请求被正常处理（未按 INVALID_PARAMS 拒绝）
    - 命中判据：`implies response.error.code : 缺失，期望 -32602`
    - 命中判据：`implies response.error.code : 缺失，期望 -32602`
    - 命中判据：`implies response.error.code : 缺失，期望 -32602`

### 23. `mcp.stateless.missing_capability` — 缺失客户端能力检查（-32021）

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2575`　operations=`tools/call`
- 判据（规格原文）：处理请求所需的客户端能力未在该请求的 clientCapabilities 中声明时，服务端 MUST 返回 error 且 error.code 为 -32021，并 MUST 在 error.data.requiredCapabilities 里列出缺失的能力，MUST NOT 静默执行。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `has_error` 
  - `eq` path=`response.error.code`　value=`-32021`
  - `nonempty` path=`response.error.data.requiredCapabilities`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `nonempty` path=`response.error.message`
- 跳过条件（规格声明）：本项的前提是「该调用确实需要未声明的客户端能力」；判定核无法从记录推断能力依赖，故由探测声明空 clientCapabilities 并调用需要 sampling 的工具来构造，若工具本身不存在（-32601）则记 SKIP_WITH_REASON。

  - 合法行为 `corpus/mcp.stateless.missing_capability/pass/01.json`：请求 `tools/call` → error -32021 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：需要客户端能力的调用返回 -32021 且 data.requiredCapabilities 列出能力清单
  - 违规行为 `corpus/mcp.stateless.missing_capability/fail/01.json`：请求 `tools/call` → result keys: content ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：客户端未声明所需能力时 server 仍直接执行成功
    - 命中判据：`has_error  : 期望 JSON-RPC error，实得 result`
    - 命中判据：`eq response.error.code : 缺失，期望 -32021`
    - 命中判据：`nonempty response.error.data.requiredCapabilities : 缺失`
    - SOFT 观察：soft: nonempty response.error.message : 缺失

### 24. `mcp.stateless.list_cache` — 列表缓存提示检查（ttlMs/cacheScope）

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2549`　operations=`tools/list, prompts/list, resources/list`
- 判据（规格原文）：2026-07-28 起可缓存的列表结果 MUST 携带缓存提示：result MUST 含 ttlMs 与 cacheScope，客户端才能在不猜测的前提下安全缓存。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.ttlMs`
  - `present` path=`response.result.cacheScope`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `in` path=`response.result.cacheScope`　value=`public,private,connection,global`
- 跳过条件（规格声明）：响应为 error 或没有 result 时不可判定；判定核没有数值算子，ttlMs 必须是非负整数这一约束只能由 norm.rule 供人工复核，cacheScope 的合法取值集合写在 SOFT 里、不阻断结论。

  - 合法行为 `corpus/mcp.stateless.list_cache/pass/01.json`：请求 `tools/list` → result keys: cacheScope, tools, ttlMs ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：tools/list 响应携带 ttlMs 与 cacheScope 缓存提示
  - 违规行为 `corpus/mcp.stateless.list_cache/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：tools/list 响应缺少 ttlMs/cacheScope 缓存提示
    - 命中判据：`present response.result.ttlMs : 缺失`
    - 命中判据：`present response.result.cacheScope : 缺失`
    - SOFT 观察：soft: in response.result.cacheScope : 缺失，允许集 [public,private,connection,global]

### 25. `mcp.stateless.schema_2020_12` — 工具 JSON Schema 2020-12 合规检查

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2106`　operations=`tools/list`
- 判据（规格原文）：2026-07-28 起工具 inputSchema MUST 是完整的 JSON Schema 2020-12 文档：每个工具的 inputSchema 根类型 MUST 为 object，允许 $defs 与 oneOf/anyOf/allOf 组合，但 MUST NOT 出现需要远端解引用的外部 $ref URI（http/https 开头）。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（5 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `present` path=`response.result.tools`
  - `all_items_have` path=`response.result.tools`　field=`inputSchema`
  - `all_items_op` path=`response.result.tools`　field=`inputSchema.type`　sub_op=`eq`　value=`object`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `all_items_have` path=`response.result.tools`　field=`name`
- 跳过条件（规格声明）：tools 为空数组时所有逐条算子按空真成立，本项不判定任何内容；判定核没有数组下标与字符串前缀算子，「禁止外部 $ref URI」只能由实探在 inputSchema 根节点上检查前缀，语料回放无法单独判定该条。

  - 合法行为 `corpus/mcp.stateless.schema_2020_12/pass/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：工具 inputSchema 根为 object 且支持 oneOf 组合与内部 $defs/$ref
  - 违规行为 `corpus/mcp.stateless.schema_2020_12/fail/01.json`：请求 `tools/list` → result keys: tools ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：工具 inputSchema 根类型非 object，或含外部 $ref URI 自动解引用
    - 命中判据：`all_items_op response.result.tools : eq 不满足：[0].inputSchema.type`

### 26. `mcp.stateless.resource_error_code` — 资源未找到错误码检查（-32602）

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2164`　operations=`resources/read`
- 判据（规格原文）：2026-07-28 起资源不存在 MUST 使用 JSON-RPC 标准码 -32602（Invalid Params）返回 error，旧的 MCP 自定义码 -32002 视为未迁移，仍返回 success result 更是违规。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `has_error` 
  - `eq` path=`response.error.code`　value=`-32602`
  - `absent` path=`response.result`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `nonempty` path=`response.error.message`
- 跳过条件（规格声明）：探测使用的 uri 由本工具固定生成为不存在的资源；若服务端确实能读到该 uri，则观察不到错误码，本项不可判定。

  - 合法行为 `corpus/mcp.stateless.resource_error_code/pass/01.json`：请求 `resources/read` → error -32602 ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：资源未找到返回 JSON-RPC 标准 -32602 Invalid Params
  - 违规行为 `corpus/mcp.stateless.resource_error_code/fail/01.json`：请求 `resources/read` → error -32002 ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：资源未找到仍返回旧自定义码 -32002（需迁移 -32602）
    - 命中判据：`eq response.error.code : 期望 -32602，实得 -32002`

### 27. `mcp.stateless.mrtr` — MRTR input_required 往返检查

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2322`　operations=`tools/call`
- 判据（规格原文）：工具在执行中需要客户端补充输入时 MUST 返回 resultType 为 input_required 的 success result，并 MUST 给出非空 requests 清单说明要问什么；除 input_required 外不得出现其它 resultType 值。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（4 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `implies` if=`eq|response.result.resultType|input_required`　then=`nonempty|response.result.requests|`
  - `implies` if=`present|response.result.resultType|`　then=`in|response.result.resultType|input_required`
- SOFT 子句（2 条，计入报告不阻断结论）：
  - `all_items_have` path=`response.result.requests`　field=`requestId`
  - `all_items_have` path=`response.result.requests`　field=`type`
- 跳过条件（规格声明）：工具一次性完成（没有 resultType）是合法行为，蕴含式此时按空真成立，本项观察不到 MRTR 往返；dummy 工具不存在（-32601）时记 SKIP_WITH_REASON。

  - 合法行为 `corpus/mcp.stateless.mrtr/pass/01.json`：请求 `tools/call` → result keys: content, requests, resultType ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：tools/call 返回 resultType=input_required 且 requests 列出问题；重试带 inputResponses 完成
  - 违规行为 `corpus/mcp.stateless.mrtr/fail/01.json`：请求 `tools/call` → result keys: resultType ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：tools/call 返回 input_required 但缺少 requests 问题清单
    - 命中判据：`implies response.result.requests : 缺失`
    - SOFT 观察：soft: all_items_have response.result.requests : 非数组或缺失; all_items_have response.result.requests : 非数组或缺失

### 28. `mcp.stateless.deprecations` — 弃用能力标注检查（Roots/Sampling/Logging）

- 规范依据：revisions=`2026-07-28`　seps=`SEP-2577`　operations=`server/discover`
- 判据（规格原文）：Roots、Sampling、Logging 在 2026-07-28 已弃用：服务端若在 server/discover 的 capabilities 里继续声明这些能力，每一项 MUST 带 deprecated: true 标注，未声明的能力不需要标注。
- 可判定前提（applies）：capability=`-`　min_revision=`2026-07-28`　phase=`post_initialize`　transport=`-`　backends=`js,native`
  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成
- HARD 子句（3 条，按序求值，任一不过即违规）：
  - `eq` path=`response.jsonrpc`　value=`2.0`
  - `no_error` 
  - `deprecated_annotated` path=`response.result.capabilities`　value=`roots,sampling,logging`
- SOFT 子句（1 条，计入报告不阻断结论）：
  - `nonempty` path=`response.result.supportedVersions`
- 跳过条件（规格声明）：server/discover 不可用（响应为 -32601）时没有任何 capabilities 声明可核对，本项记 SKIP_WITH_REASON；判定核只能检查「已声明的弃用能力必须带 deprecated:true」，无法判定某个能力本身是否应当被移除。

  - 合法行为 `corpus/mcp.stateless.deprecations/pass/01.json`：请求 `server/discover` → result keys: capabilities, serverInfo, supportedVersions ⇒ 判成 **pass**（符合目录期望）
    - 案例说明：合规：声明 sampling 能力时带 deprecated 标注；logging/setLevel 在新协议路径被拒
  - 违规行为 `corpus/mcp.stateless.deprecations/fail/01.json`：请求 `server/discover` → result keys: capabilities, serverInfo, supportedVersions ⇒ 判成 **fail**（符合目录期望）
    - 案例说明：违规：声明 Roots/Sampling/Logging 弃用能力但未带 deprecated 标注
    - 命中判据：`deprecated_annotated response.result.capabilities : 声明弃用能力未带 deprecated:true：roots,sampling`

*（内容由 AI 生成，仅供参考；本页所有数字均由 `scripts/gen_contrast_doc.py` 从当场实测输出解析，非手写）*
