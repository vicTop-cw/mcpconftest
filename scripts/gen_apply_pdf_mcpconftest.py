#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""gen_apply_pdf_mcpconftest.py —— 生成 mcpconftest 一页《项目申报书》PDF（A4，fpdf2）。
参照 FIST-Mbt/scripts/gen_apply_pdf.py 的流程与排版风格。
用法: python gen_apply_pdf_mcpconftest.py [out.pdf]
"""
import sys as _sys
if hasattr(_sys.stdout, "reconfigure"):
    _sys.stdout.reconfigure(encoding="utf-8", errors="replace")
if hasattr(_sys.stderr, "reconfigure"):
    _sys.stderr.reconfigure(encoding="utf-8", errors="replace")
import os, sys
from fpdf import FPDF

OUT = sys.argv[1] if len(sys.argv) > 1 else "项目申报书.pdf"

def find_font():
    for p in (r"C:\Windows\Fonts\simhei.ttf", r"C:\Windows\Fonts\msyh.ttc", r"C:\Windows\Fonts\simsun.ttc"):
        if os.path.exists(p):
            return p
    return None

class Pdf(FPDF):
    def __init__(self):
        super().__init__(format="A4")
        font = find_font()
        self.add_font("cjk", "", font)
        if font:
            self.add_font("cjk", "B", font)
            self.add_font("cjk", "I", font)
        self._has_font = font is not None
        # 整改版正文长于一页：必须开自动分页，否则超出页底的内容被静默裁掉
        self.set_auto_page_break(auto=True, margin=8)
        self.set_margins(10, 8, 10)
        self.set_y(8)
    def hd(self, txt, size=11, bold=False):
        if not txt:
            self.ln(1.2)
            return
        self.set_font("cjk", "B" if bold else "", size)
        self.set_text_color(20, 20, 20)
        self.set_x(self.l_margin)
        self.multi_cell(0, size * 0.42, txt, new_x="LMARGIN", new_y="NEXT")
    def sec(self, txt):
        self.set_font("cjk", "B", 10)
        self.set_text_color(0, 60, 140)
        self.set_x(self.l_margin)
        self.multi_cell(0, 4.2, txt, new_x="LMARGIN", new_y="NEXT")
    def para(self, txt, size=9):
        self.set_font("cjk", "", size)
        self.set_text_color(30, 30, 30)
        self.set_x(self.l_margin)
        self.multi_cell(0, size * 0.40, txt, new_x="LMARGIN", new_y="NEXT")

pdf = Pdf()
pdf.set_title("mcpconftest 项目申报书（v0.10.0 整改版）")
pdf.add_page()
pdf.hd("mcpconftest 项目申报书（v0.10.0 · 初审驳回整改版）", 14, True)
pdf.ln(1)
pdf.sec("1. 项目名称")
pdf.para("纯 MoonBit 编写的 MCP 协议一致性探测工具（28 类**可执行规格**驱动检查，js/native 双后端，CLI + MCP Server 双形态）")

pdf.sec("2. 项目简介与状态")
pdf.para("mcpconftest 对任意 MCP Server（stdio 或 WebSocket）发起真实 JSON-RPC 会话，按 2026-07-28 规范逐项检查握手、能力宣告、工具/资源/提示词 schema、错误路径、会话活性、幂等、id 匹配与无状态核心（server/discover、版本协商 -32022、逐请求自描述、缺失能力 -32021、list_cache、JSON Schema 2020-12、资源错误码 -32602、MRTR、弃用标注）共 28 类检查项，输出 JSON/Markdown/HTML/JUnit 四格式报告（含逐项耗时）。")
pdf.para("当前状态 v0.10.0（2026-10-31）：规格三段 norm（规范出处）/ applies（版本·能力·会话阶段·传输·后端约束）/ decision（HARD·SOFT 判据子句）由判定核 gate_applies() 与 check_assertion() 真正执行；v0.9.0 中 operations/preconditions/laws/version 等无人读取的死字段已删除。实测：moon check js/native 各 0 错误；moon test js/native 各 40/40；list-checks 28 项带内容实算指纹；verify-corpus 56/56 判对（js 与 native 读数逐字相同）；--fixture 自检 37 pass / 16 fail / 5 skip（total 58，故意违规被正确检出），轴1 MATCHED、GATE: PASS、退出码 0。")

pdf.sec("3. 针对初审驳回意见的整改（逐条落点）")
pdf.para("① “合规判据与目标规范存在实质冲突，不能支持‘修复直到全绿’” → 已建立判据冲突台账 docs/criterion-conflicts.md：已修 15 条（C1-C15）、入账不修 4 条（K1-K4，弱判据只造成 Fail+证据或带原因 Skip，绝不静默 Pass）。其中直接导致“全绿不可达”的 4 处误判已撤销：空 tools 列表被判违规、capabilities 必须含 tools、未宣告 tools/prompts/resources 能力即判 FAIL、resources/read 任意 error 均算通过（该条同时是漏判）。")
pdf.para("② “版本、能力及状态约束如何表达并执行未说明” → docs/constraint-model.md：约束写在 applies，由派发前门控执行；版本取**观测值**（Session.observe_announcement 从 initialize/server/discover 应答取协商版本，报告新增 observed_protocol_version，未观测到时写 not observed），能力按宣告门控（未宣告即 SKIP_WITH_REASON，取代事后拿 -32601 倒推），状态新增会话阶段状态机 pre_initialize→post_initialize→post_initialized，phase 取“至少到达”语义。当场统计：能力前置 7 项、版本下限 9 项（全部 stateless）、阶段 pre_initialize 2 项 / post_initialize 26 项、HARD 子句 113 条 / SOFT 20 条、SEP-2575×4 等 9 处规范出处。")
pdf.para("③ “补充判定机制及合法行为与违规行为的对照案例” → docs/verdict-model.md + docs/contrast-cases.md（28 类逐条）。")

pdf.sec("4. 判定机制（摘要）")
pdf.para("两条结论轴各自命名，不再合并成一个词：AXIS1-SELFTEST（探测器自检：MATCHED/MISMATCHED/NOT-APPLICABLE）与 AXIS2-CONFORMANCE（服务器合规：COMPLIANT/NON-COMPLIANT n 项 HARD/INCONCLUSIVE n 项未判定）。v0.9.0 曾同一次运行打印 ALL GREEN（由自检位决定）与 VERDICT: fail（退出码 1）——该歧义横幅已从代码删除并由门禁 G6 禁止复现。")
pdf.para("单项求值三步：applies 可判定性门（不满足则带原因 Skip，既不判 pass 也不判违规）则 交互检查 则 decision.hard 逐条（不过则HARD 违规，阻断 pass）/ decision.soft（不过则仅记录）。未知算子按违规处理，杜绝打错算子名造出恒绿判据。整轮 verdict 五条短路次序：空结果集则inconclusive；存在 session.not_established则inconclusive；有 HARD Fail则fail；有空原因 Skip则inconclusive；其余则pass。")
pdf.para("退出码契约：0=GATE PASS，1=GATE FAIL，2=CLI ERROR，3=INCONCLUSIVE。**不可判定单独占码**，CI 里 0 才是通过。实测对照：探测一个启动不了的进程，v0.9.0 伪造出 31 条服务器违规，v0.10.0 只给 3 条结论并判 INCONCLUSIVE（退出码 3）。")

pdf.sec("5. 合法/违规对照案例（摘要）")
pdf.para("corpus/ 56 条（28 类 × pass/fail 各 1）以 {request,response} 录制会话形式存在；**期望只取自目录名**，判定核从不读用例内的 kind 字段，案例无法自行宣称自己合法。三向门缺一即红：合法侧必须判成 pass、违规侧必须判成 fail、违规侧必须点名命中哪条判据（防止“两边都不判”变绿）；某类 decision.hard 为空直接判红。实测 56/56 判对，js 与 native 汇总读数逐字相同。另有 20 项判定核配对单测（每个算子一正一反，含“空判据不能拒绝任何东西”元性质），moon test 合计 40/40 双后端。")

pdf.sec("6. 核心亮点")
pdf.para("(1) 规格即判据：规格、语料、判定核、门禁互相锁定——改一条判据同时触发指纹漂移、对照案例判错与 fixture 快照不符三重红；(2) 指纹非循环：对规则内容实算 SHA-256，存储≠实算即红，报告携带该指纹以追溯“依据哪版判据”；(3) 反自喂纪律：期望不在用例里、门禁不 grep 自家文档、只跑真实产物并取退出码；(4) 双后端 js/native + 双传输 stdio/WebSocket + 多 Server 并行；(5) MCP 化：serve 暴露 run_probe / list_checks / version / explain_check 四工具（explain_check 让 AI 客户端直接取回判据与可判定前提），并内嵌自实现 OpsEngine 的 mcpcf.* 七工具，数据目录物理隔离，不依赖外部 fist-mbt 包。")

pdf.sec("7. 门禁与复现证据（2026-10-31 当场复跑）")
pdf.para("moon check js/native：0 错误 ｜ moon test js/native：40/40 ｜ verify-specs：28 项无漂移 GATE: PASS ｜ verify-corpus：56/56、mismatch=0 missing=0 rules=28 ｜ run --fixture：37/16/5（total 58）GATE: PASS 退出码 0 ｜ run --server <不存在>：INCONCLUSIVE 退出码 3 ｜ pwsh scripts/verify-iron-laws.ps1：IRON LAWS ALL PASS (10/10 gates, G1-G8) ｜ bash scripts/ci.sh：CI ALL GATES PASS。门禁已真正挂在 GitHub Actions 与 GitCode Actions（v0.9.0 时只在本地发行打包脚本里跑，申报书却称“全量门禁”，本轮已修）。命令见 项目申报书.md §5。")

pdf.sec("8. 仓库与声明")
pdf.para("仓库 https://gitcode.com/VictorTop/mcpconftest（GitHub 镜像 https://github.com/vicTop-cw/mcpconftest）；许可证 Apache-2.0（moon.mod 与 README 一致）；直接依赖 moonbitlang/async@0.22.3、colmugx/mcp@0.18.1、moonbitlang/x@0.5.5、daqing/sqlite@0.4.0。版本 0.9.0→0.10.0 属判据语义破坏性变更，已按 VERSIONING 要求 bump 并在 CHANGELOG 示警、显式提交 fixture 快照变更。本项目广泛使用 AI 辅助生成；本轮整改的正是 AI 产出判据与目标规范背离且门禁自证循环的问题，靠“人裁决 + 可失败的机器门禁”双重把关纠正。")
pdf.ln(2)
pdf.para("（完整版见 项目申报书.md —— 含 28 类功能表、判定机制全文、约束模型、56 条对照案例、判据冲突台账、自驱轮次表与复现命令；细节文档：docs/verdict-model.md、docs/constraint-model.md、docs/contrast-cases.md、docs/criterion-conflicts.md、docs/IRON-LAWS.md）", 8)

if not pdf._has_font:
    print("WARN: no CJK font found, output may be placeholder")
pdf.output(OUT)
print("PDF written:", OUT, "| pages:", pdf.page, "| y at end:", round(pdf.get_y(), 1))
