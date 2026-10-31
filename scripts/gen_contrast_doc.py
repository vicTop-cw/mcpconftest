"""Generate docs/contrast-cases.md from the spec tree + corpus + live replay.

Nothing in the output is hand-counted: the clause text comes from
`specs/**/spec.json`, the per-case verdict and the violated clause list come
from `moon run cmd -- verify-corpus` (the same evaluator the CI gate uses), and
the coverage numbers are parsed from that run. Re-running this script after any
spec or corpus edit is what keeps the document from drifting.
"""
import glob
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "contrast-cases.md")

OK_RE = re.compile(r"^\s+OK\s+(\S+)\s+(pass|fail)(.*)$")
HIT_RE = re.compile(r"^\s+└ 命中判据:\s*(.*)$")
SUMMARY_RE = re.compile(r"^cases replayed\s*:\s*(\d+)\s*/\s*(\d+)")


def spec_path(check_id):
    parts = check_id.split(".")
    return os.path.join(ROOT, "specs", parts[1], "_".join(parts[2:]), "spec.json")


def replay():
    p = subprocess.run(
        ["moon", "run", "cmd", "--", "verify-corpus"],
        cwd=ROOT, capture_output=True, text=True,
        encoding="utf-8", errors="replace",
    )
    if p.returncode != 0:
        sys.exit("ABORT: verify-corpus 不绿，先修判据或语料再出文档\n" + p.stdout[-2000:])
    lines = (p.stdout or "").splitlines()
    hits = {}
    total = ok_count = 0
    summary = ""
    cur = None
    for line in lines:
        m = OK_RE.match(line)
        if m:
            cid, kind, rest = m.group(1), m.group(2), m.group(3).strip()
            cur = (cid, kind)
            hits[cur] = {"soft": rest, "hits": []}
            ok_count += 1
            continue
        m = HIT_RE.match(line)
        if m and cur:
            hits[cur]["hits"].append(m.group(1).strip())
            continue
        m = SUMMARY_RE.match(line)
        if m:
            total = int(m.group(1))
        if "GATE:" in line:
            summary = line.strip()
    if total != ok_count:
        sys.exit("ABORT: 解析到的 OK 行数 %d != 引擎报告的 %d" % (ok_count, total))
    return hits, total, summary


def case_brief(check_id, kind):
    path = os.path.join(ROOT, "corpus", check_id, kind, "01.json")
    with open(path, encoding="utf-8") as f:
        case = json.load(f)
    req = case.get("request")
    if isinstance(req, list):
        method = "（批量请求数组，%d 条）" % len(req)
    else:
        method = (req or {}).get("method", "?")
    resp = case.get("response")
    if isinstance(resp, list):
        shape = "响应为数组（%d 条）" % len(resp)
    elif isinstance(resp, dict) and "error" in resp:
        e = resp["error"]
        shape = "error %s" % e.get("code") if isinstance(e, dict) else "error"
    elif isinstance(resp, dict):
        shape = "result keys: " + ", ".join(sorted(resp.get("result", {}).keys()))
    else:
        shape = "?"
    return case.get("desc", ""), method, shape


def main():
    hits, total, summary = replay()
    manifest = json.load(open(os.path.join(ROOT, "specs", "manifest.json"), encoding="utf-8"))
    out = []
    out.append("# 合法行为 / 违规行为对照案例（逐类）")
    out.append("")
    out.append(
        "> 本页由 `python scripts/gen_contrast_doc.py` 生成，数据源三处："
        "`specs/**/spec.json`（判据与约束）、`corpus/**`（对照案例）、"
        "`moon run cmd -- verify-corpus`（判据执行结果）。任何规格或语料改动后必须重跑本脚本，"
        "并重跑 `pwsh ./scripts/verify-iron-laws.ps1`。"
    )
    out.append("")
    out.append("- 对照案例回放条数：**%d / %d**（每类 pass 侧 + fail 侧各一条）" % (total, total))
    out.append("- 引擎结论：`%s`" % summary)
    out.append(
        "- 期望值来源：**目录名**（`corpus/<check_id>/pass|fail/`）。用例文件里的 `kind` 字段"
        "判定核从不读取，因此案例无法自行宣称自己合法。"
    )
    out.append(
        "- 三向门：合法侧必须判成 pass（否则把合规服务器误判成违规，「修复到全绿」不可达）；"
        "违规侧必须判成 fail（否则漏检）；判据命中项必须点名到子句（否则「两边都不判」也能绿）。"
    )
    out.append("")
    out.append("## 判据算子（decision.hard / decision.soft 可用词汇）")
    out.append("")
    out.append(
        "路径以 `request.` / `response.` 开头，指向录制会话里的请求与响应；"
        "JSON 键本身含点（如 `io.modelcontextprotocol/protocolVersion`）时可正常寻址。\n"
    )
    for op, meaning in [
        ("`present` / `absent`", "该路径存在 / 不存在（null 视为不存在）"),
        ("`eq`", "标量相等；数字归一化，`42` 与 `42.0` 同值（跨后端 JSON 往返不产生假违规）"),
        ("`in`", "取值必须落在逗号分隔的允许集内"),
        ("`nonempty`", "字符串/数组/对象非空"),
        ("`min_len`", "数组长度下限"),
        ("`no_error` / `has_error`", "响应不是 / 是 JSON-RPC error"),
        ("`error_code`", "`response.error.code` 等于给定码"),
        ("`ref_eq`", "两条路径取值相等（用于 id 匹配）"),
        ("`all_items_have` / `all_items_op`", "数组每个元素都含该字段 / 都满足子算子"),
        ("`implies`", "条件子句：`if` 成立时 `then` 必须成立"),
        ("`deprecated_annotated`", "SEP-2577：列出的弃用能力若被声明，必须带 `deprecated: true`"),
    ]:
        out.append("- %s — %s" % (op, meaning))
    out.append("")
    out.append("## 逐类对照")
    out.append("")
    for i, entry in enumerate(manifest, 1):
        cid = entry["check_id"]
        spec = json.load(open(spec_path(cid), encoding="utf-8"))
        norm = spec.get("norm", {})
        applies = spec.get("applies", {})
        decision = spec.get("decision", {})
        hard = decision.get("hard", [])
        soft = decision.get("soft", [])
        out.append("### %d. `%s` — %s" % (i, cid, spec.get("title", "")))
        out.append("")
        out.append(
            "- 规范依据：revisions=`%s`　seps=`%s`　operations=`%s`"
            % (
                ",".join(norm.get("protocol_revisions", [])) or "-",
                ",".join(norm.get("seps", [])) or "-",
                ", ".join(norm.get("operations", [])) or "-",
            )
        )
        out.append("- 判据（规格原文）：%s" % (norm.get("rule", "") or "（未写）"))
        out.append(
            "- 可判定前提（applies）：capability=`%s`　min_revision=`%s`　phase=`%s`　transport=`%s`　backends=`%s`"
            % (
                applies.get("capability") or "-",
                applies.get("min_revision") or "-",
                applies.get("phase") or "-",
                applies.get("transport") or "-",
                ",".join(applies.get("backends", [])) or "-",
            )
        )
        out.append(
            "  - 不满足 ⇒ `SKIP_WITH_REASON`（不判合规，也不判违规），原因文本由引擎生成"
        )
        out.append("- HARD 子句（%d 条，按序求值，任一不过即违规）：" % len(hard))
        for c in hard:
            args = {k: v for k, v in c.items() if k != "op"}
            arg_text = "　".join("%s=`%s`" % (k, v) for k, v in args.items())
            out.append("  - `%s` %s" % (c.get("op"), arg_text))
        if soft:
            out.append("- SOFT 子句（%d 条，计入报告不阻断结论）：" % len(soft))
            for c in soft:
                args = {k: v for k, v in c.items() if k != "op"}
                arg_text = "　".join("%s=`%s`" % (k, v) for k, v in args.items())
                out.append("  - `%s` %s" % (c.get("op"), arg_text))
        out.append("- 跳过条件（规格声明）：%s" % (decision.get("skip_when") or "（未声明）"))
        out.append("")
        for kind, label in [("pass", "合法行为"), ("fail", "违规行为")]:
            desc, method, shape = case_brief(cid, kind)
            info = hits.get((cid, kind), {"soft": "", "hits": []})
            verdict = "判成 **pass**（符合目录期望）" if kind == "pass" else "判成 **fail**（符合目录期望）"
            out.append(
                "  - %s `corpus/%s/%s/01.json`：请求 `%s` → %s ⇒ %s"
                % (label, cid, kind, method, shape, verdict)
            )
            out.append("    - 案例说明：%s" % desc)
            if info["hits"]:
                for h in info["hits"]:
                    out.append("    - 命中判据：`%s`" % h)
            if info["soft"]:
                out.append("    - SOFT 观察：%s" % info["soft"].strip("()"))
        out.append("")
    body = "\n".join(out) + "\n"
    body += "*（内容由 AI 生成，仅供参考；本页所有数字均由 `scripts/gen_contrast_doc.py` 从当场实测输出解析，非手写）*\n"
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(body)
    print("wrote docs/contrast-cases.md: %d checks, %d cases, %d lines" % (len(manifest), total, body.count("\n")))


if __name__ == "__main__":
    main()
