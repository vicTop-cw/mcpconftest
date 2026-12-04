///| Decision kernel — the single place where a spec statement becomes a
///| verdict. Live probing and corpus replay both go through these functions,
///| so a report cannot print a conclusion the spec does not state.

///|
/// Spec-declared constraints: which protocol revision, server capability,
/// session phase, transport and backend a check may run under.
#derive(Debug)
pub(all) struct Applies {
  min_revision : String
  capability : String
  phase : String
  transport : String
  backends : Array[String]
}

///|
/// Normative basis of a check: revisions it is derived from, SEPs it cites and
/// the rule as one auditable sentence.
#derive(Debug)
pub(all) struct Norm {
  operations : Array[String]
  revisions : Array[String]
  seps : Array[String]
  rule : String
}

///|
/// One executable clause of a check's decision procedure.
#derive(Debug)
pub(all) struct Assertion {
  op : String
  args : Map[String, String]
}

///|
/// Decision procedure of one check: HARD clauses block a pass verdict, SOFT
/// clauses are reported without blocking, `skip_when` states in prose when the
/// check is not decidable.
#derive(Debug)
pub(all) struct Decision {
  hard : Array[Assertion]
  soft : Array[Assertion]
  skip_when : String
}

///|
/// Machine-readable rules of one check item, loaded from its spec.json.
#derive(Debug)
pub(all) struct SpecRules {
  check_id : String
  category : String
  title : String
  norm : Norm
  applies : Applies
  decision : Decision
  fingerprint : String
}

///|
/// What a gated check needs to know about the live session.
#derive(Debug)
pub(all) struct ProbeContext {
  revision : String
  declared_capabilities : Json
  phase : String
  transport : String
  backend : String
}

///|
/// Outcome of replaying one recorded case through the spec rules.
#derive(Debug)
pub(all) struct ReplayOutcome {
  check_id : String
  kind : String
  file : String
  computed : String
  violations : Array[String]
  soft_violations : Array[String]
}

///|
/// Read one assertion argument ("" when absent).
fn assertion_arg(a : Assertion, key : String) -> String {
  match a.args.get(key) {
    Some(v) => v
    None => ""
  }
}

///|
/// Parse a decimal integer from text; returns None on any non-digit. MoonBit
/// core has no String::to_int in this toolchain.
fn parse_int_text(text : String) -> Int32? {
  let t = text.trim().to_owned()
  if t.length() == 0 {
    return None
  }
  let mut acc : Int32 = 0
  let mut negative = false
  let mut started = 1
  if t.has_prefix("-") {
    negative = true
    started = 2
  }
  for c in t.iter().drop(started) {
    let d = c.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      return None
    }
    acc = acc * 10 + d
  }
  if negative {
    Some(0 - acc)
  } else {
    Some(acc)
  }
}

///|
/// Normalize a JSON scalar to comparable text. Numbers normalize so `42` and
/// `42.0` compare equal across backend JSON round-trips.
pub fn scalar_text(j : Json) -> String {
  match j {
    Json::String(s) => s
    Json::Number(n, ..) => {
      let i = n.to_int()
      if n == i.to_double() {
        i.to_string()
      } else {
        n.to_string()
      }
    }
    Json::True => "true"
    Json::False => "false"
    Json::Null => "null"
    _ => j.stringify()
  }
}

///|
/// Walk a dotted object path into a document. JSON keys may themselves contain
/// dots (MCP meta keys such as `io.modelcontextprotocol/protocolVersion`), so a
/// segment that is not found is retried with the following segments appended
/// until a key matches — longest key wins.
pub fn json_at(doc : Json, path : String) -> Json? {
  if path.length() == 0 {
    return None
  }
  let segs : Array[String] = []
  for s in path.split(".") {
    segs.push(s.to_owned())
  }
  let mut current = doc
  let mut i = 0
  while i < segs.length() {
    match current {
      Json::Object(m) => {
        let mut key = segs[i]
        let mut found : Json? = m.get(key)
        let mut j = i + 1
        while found is None && j < segs.length() {
          key = key + "." + segs[j]
          found = m.get(key)
          j += 1
        }
        current =
          match found {
            Some(v) => v
            None => return None
          }
        i = j
      }
      _ => return None
    }
  }
  Some(current)
}

///|
/// True when the document's response carries a JSON-RPC error object.
fn has_error_object(doc : Json) -> Bool {
  match json_at(doc, "response.error") {
    Some(Json::Null) => false
    Some(Json::Object(_)) => true
    _ => false
  }
}

fn violation(a : Assertion, text : String) -> String {
  let p = assertion_arg(a, "path")
  "\{p} : \{text}"
}

///|
/// Join spec argument lists for evidence text (kept out of interpolations so
/// the quoting stays readable).
fn join_comma(arr : Array[String]) -> String {
  arr.join(",")
}

fn is_absent(j : Json?) -> Bool {
  match j {
    None | Some(Json::Null) => true
    _ => false
  }
}

///|
/// Evaluate one assertion: None when satisfied, Some(violation) when the spec
/// clause is broken.
pub fn check_assertion(a : Assertion, doc : Json) -> String? {
  let path = assertion_arg(a, "path")
  let value = assertion_arg(a, "value")
  match a.op {
    "present" =>
      if is_absent(json_at(doc, path)) {
        Some(violation(a, "缺失"))
      } else {
        None
      }
    "absent" =>
      if is_absent(json_at(doc, path)) {
        None
      } else {
        Some(violation(a, "不应存在却存在"))
      }
    "eq" =>
      if is_absent(json_at(doc, path)) {
        Some(violation(a, "缺失，期望 \{value}"))
      } else {
        let got = scalar_text(json_at(doc, path).unwrap())
        if got == value {
          None
        } else {
          Some(violation(a, "期望 \{value}，实得 \{got}"))
        }
      }
    "in" =>
      if is_absent(json_at(doc, path)) {
        Some(violation(a, "缺失，允许集 [\{value}]"))
      } else {
        let got = scalar_text(json_at(doc, path).unwrap())
        let mut hit = false
        for cand in split_csv(value) {
          if cand == got {
            hit = true
          }
        }
        if hit {
          None
        } else {
          Some(violation(a, "\{got} 不在允许集 [\{value}]"))
        }
      }
    "nonempty" =>
      match json_at(doc, path) {
        Some(Json::String(s)) =>
          if s.length() == 0 {
            Some(violation(a, "空字符串"))
          } else {
            None
          }
        Some(Json::Array(arr)) =>
          if arr.length() == 0 {
            Some(violation(a, "空数组"))
          } else {
            None
          }
        Some(Json::Object(m)) =>
          if m.length() == 0 {
            Some(violation(a, "空对象"))
          } else {
            None
          }
        None | Some(Json::Null) => Some(violation(a, "缺失"))
        Some(_) => None
      }
    "min_len" =>
      match json_at(doc, path) {
        Some(Json::Array(arr)) =>
          match parse_int_text(value) {
            Some(want) =>
              if arr.length() >= want {
                None
              } else {
                Some(violation(a, "长度 \{arr.length()} < \{want}"))
              }
            None => Some(violation(a, "value 不是整数"))
          }
        _ => Some(violation(a, "非数组或缺失"))
      }
    "no_error" =>
      if has_error_object(doc) {
        Some(violation(a, "响应为 JSON-RPC error"))
      } else {
        None
      }
    "has_error" =>
      if has_error_object(doc) {
        None
      } else {
        Some(violation(a, "期望 JSON-RPC error，实得 result"))
      }
    "error_code" =>
      if !has_error_object(doc) {
        Some(violation(a, "期望 error.code=\{value}，响应无 error 对象"))
      } else {
        let code_args : Map[String, String] = Map([])
        ignore(code_args.set("path", "response.error.code"))
        ignore(code_args.set("value", value))
        check_assertion({ op: "eq", args: code_args, }, doc)
      }
    "ref_eq" => {
      let ref_path = assertion_arg(a, "ref")
      let lhs = match json_at(doc, path) {
        Some(j) => scalar_text(j)
        None => "<缺失>"
      }
      let rhs = match json_at(doc, ref_path) {
        Some(j) => scalar_text(j)
        None => "<缺失>"
      }
      if lhs == rhs {
        None
      } else {
        Some(violation(a, "\{path}=\{lhs} 与 \{ref_path}=\{rhs} 不一致"))
      }
    }
    "all_items_have" => {
      let field = assertion_arg(a, "field")
      match json_at(doc, path) {
        Some(Json::Array(arr)) => {
          let bad : Array[String] = []
          for i in 0..<arr.length() {
            if is_absent(json_at(arr[i], field)) {
              bad.push("[\{i}].\{field}")
            }
          }
          if bad.length() == 0 {
            None
          } else {
            Some(violation(a, "元素缺字段：\{join_comma(bad)}"))
          }
        }
        _ => Some(violation(a, "非数组或缺失"))
      }
    }
    "all_items_op" => {
      let field = assertion_arg(a, "field")
      let sub_op = assertion_arg(a, "sub_op")
      match json_at(doc, path) {
        Some(Json::Array(arr)) => {
          let bad : Array[String] = []
          for i in 0..<arr.length() {
            let target =
              if field.length() == 0 {
                arr[i]
              } else {
                match json_at(arr[i], field) {
                  Some(j) => j
                  None => Json::null()
                }
              }
            let sub_doc = Json::object(Map([("item", target)]))
            let sub = {
              op: sub_op,
              args: Map([("path", "item"), ("value", value)]),
            }
            if check_assertion(sub, sub_doc) is Some(_) {
              bad.push("[\{i}].\{field}")
            }
          }
          if bad.length() == 0 {
            None
          } else {
            Some(violation(a, "\{sub_op} 不满足：\{join_comma(bad)}"))
          }
        }
        _ => Some(violation(a, "非数组或缺失"))
      }
    }
    "implies" => {
      let cond = parse_cond(assertion_arg(a, "if"))
      let then_ = parse_cond(assertion_arg(a, "then"))
      match (cond, then_) {
        (Some(c), Some(t)) =>
          if check_assertion(c, doc) is None {
            check_assertion(t, doc)
          } else {
            None
          }
        _ => Some(violation(a, "if/then 子句无法解析"))
      }
    }
    "deprecated_annotated" =>
      match json_at(doc, path) {
        Some(Json::Object(caps)) => {
          let bad : Array[String] = []
          for key in split_csv(value) {
            if key.length() == 0 {
              ()
            } else {
              match caps.get(key) {
                Some(v) => {
                  let sub_doc = Json::object(Map([("cap", v)]))
                  let sub = {
                    op: "eq",
                    args: Map([
                      ("path", "cap.deprecated"), ("value", "true"),
                    ]),
                  }
                  match check_assertion(sub, sub_doc) {
                    Some(_) => bad.push(key)
                    None => ()
                  }
                }
                None => ()
              }
            }
          }
          if bad.length() == 0 {
            None
          } else {
            Some(violation(a, "声明弃用能力未带 deprecated:true：\{join_comma(bad)}"))
          }
        }
        _ => Some(violation(a, "capabilities 缺失或非对象"))
      }
    _ => Some(violation(a, "未知算子 \{a.op}"))
  }
}

///|
/// Split a comma-separated spec argument into trimmed strings.
fn split_csv(text : String) -> Array[String] {
  let out : Array[String] = []
  for p in text.split(",") {
    out.push(p.trim().to_owned())
  }
  out
}

///|
/// Parse a compact sub-clause used by `implies`: "op|path|value".
fn parse_cond(text : String) -> Assertion? {
  let parts = text.split("|").to_array()
  if parts.length() < 2 {
    return None
  }
  let args : Map[String, String] = Map([])
  args.set("path", parts[1].to_owned())
  if parts.length() > 2 {
    args.set("value", parts[2].to_owned())
  }
  Some({ op: parts[0].to_owned(), args, })
}

///|
/// Evaluate a clause list; the result is the list of violations (empty = all
/// clauses satisfied).
pub fn eval_assertions(
  list : Array[Assertion],
  doc : Json,
) -> Array[String] {
  let out : Array[String] = []
  for a in list {
    match check_assertion(a, doc) {
      Some(v) => out.push("\{a.op} \{v}")
      None => ()
    }
  }
  out
}

///|
/// Session phase order. `applies.phase` states the minimum phase a check needs;
/// the live session may already be further along.
fn phase_rank(phase : String) -> Int32 {
  if phase == "pre_initialize" {
    0
  } else if phase == "post_initialize" {
    1
  } else if phase == "post_initialized" {
    2
  } else {
    -1
  }
}

///|
/// Version / capability / state / transport / backend gate. Some(reason) means
/// the check is not decidable for this session: the caller must record
/// SKIP_WITH_REASON — never a pass, never a violation.
pub fn gate_applies(applies : Applies, ctx : ProbeContext) -> String? {
  let backs = applies.backends
  if backs.length() > 0 && !backs.contains(ctx.backend) {
    let list = join_comma(backs)
    return Some(
      "规格 applies.backends=[\{list}] 不含当前后端 \{ctx.backend}",
    )
  }
  if applies.transport.length() > 0 && applies.transport != ctx.transport {
    return Some(
      "规格 applies.transport=\{applies.transport}，本次会话传输为 \{ctx.transport}",
    )
  }
  let has_min = applies.min_revision.length() > 0
  let has_got = ctx.revision.length() > 0
  let too_old = has_min && has_got && ctx.revision < applies.min_revision
  if too_old {
    return Some(
      "规格要求协议版本 >= \{applies.min_revision}，本次协商结果 \{ctx.revision}",
    )
  }
  let want = phase_rank(applies.phase)
  let got = phase_rank(ctx.phase)
  if want >= 0 && got >= 0 && got < want {
    return Some(
      "规格要求会话阶段至少 \{applies.phase}，当前阶段 \{ctx.phase}",
    )
  }
  if applies.capability.length() > 0 {
    let declared =
      match ctx.declared_capabilities {
        Json::Object(m) => m.contains(applies.capability)
        _ => false
      }
    if !declared {
      let cap = applies.capability
      return Some(
        "服务器未声明能力 \{cap}（initialize/server/discover 的 result.capabilities 中不存在）",
      )
    }
  }
  None
}

fn parse_string_array(j : Json?) -> Array[String] {
  match j {
    Some(Json::Array(arr)) =>
      arr.map(fn(x) {
        match x {
          Json::String(s) => s
          _ => scalar_text(x)
        }
      })
    _ => []
  }
}

fn parse_assertions(j : Json?) -> Array[Assertion] {
  let out : Array[Assertion] = []
  match j {
    Some(Json::Array(arr)) =>
      for item in arr {
        match item {
          Json::Object(o) =>
            match o.get("op") {
              Some(Json::String(op)) => {
                let args : Map[String, String] = Map([])
                for (k, v) in o.iter() {
                  if k != "op" {
                    args.set(k, scalar_text(v))
                  }
                }
                out.push({ op, args, })
              }
              _ => ()
            }
          _ => ()
        }
      }
    _ => ()
  }
  out
}

fn empty_norm() -> Norm {
  { operations: [], revisions: [], seps: [], rule: "" }
}

fn empty_applies() -> Applies {
  {
    min_revision: "",
    capability: "",
    phase: "",
    transport: "",
    backends: [],
  }
}

fn spec_text(o : Map[String, Json], key : String) -> String {
  match o.get(key) {
    Some(Json::String(s)) => s
    _ => ""
  }
}

///|
/// Load the executable rules of one check from its spec.json text. None when
/// the file is missing or is not a spec object.
pub fn parse_spec_rules(raw : String) -> SpecRules? {
  if raw.length() == 0 {
    return None
  }
  let j = @json.parse(raw) catch { _ => Json::null() }
  match j {
    Json::Object(o) => {
      let check_id = spec_text(o, "check_id")
      if check_id.length() == 0 {
        return None
      }
      let norm =
        match o.get("norm") {
          Some(Json::Object(n)) =>
            {
              operations: parse_string_array(n.get("operations")),
              revisions: parse_string_array(n.get("protocol_revisions")),
              seps: parse_string_array(n.get("seps")),
              rule: spec_text(n, "rule"),
            }
          _ => empty_norm()
        }
      let applies =
        match o.get("applies") {
          Some(Json::Object(a)) =>
            {
              min_revision: spec_text(a, "min_revision"),
              capability: spec_text(a, "capability"),
              phase: spec_text(a, "phase"),
              transport: spec_text(a, "transport"),
              backends: parse_string_array(a.get("backends")),
            }
          _ => empty_applies()
        }
      let decision =
        match o.get("decision") {
          Some(Json::Object(d)) =>
            {
              hard: parse_assertions(d.get("hard")),
              soft: parse_assertions(d.get("soft")),
              skip_when: spec_text(d, "skip_when"),
            }
          _ => { hard: [], soft: [], skip_when: "" }
        }
      Some({
        check_id,
        category: spec_text(o, "category"),
        title: spec_text(o, "title"),
        norm,
        applies,
        decision,
        fingerprint: spec_text(o, "fingerprint"),
      })
    }
    _ => None
  }
}

///|
/// Canonical content used for the spec fingerprint: the fields that decide a
/// verdict, serialized in a fixed order. The fingerprint is recomputed from
/// this text, so editing a rule without re-fingerprinting is detectable.
pub fn spec_canonical_text(rules : SpecRules) -> String {
  let buf = StringBuilder()
  ignore(buf.write_string("check_id=\{rules.check_id}\n"))
  ignore(buf.write_string("rule=\{rules.norm.rule}\n"))
  ignore(buf.write_string("revisions=" + join_comma(rules.norm.revisions) + "\n"))
  ignore(buf.write_string("seps=" + join_comma(rules.norm.seps) + "\n"))
  ignore(
    buf.write_string(
      "operations=" + join_comma(rules.norm.operations) + "\n",
    ),
  )
  let backs = join_comma(rules.applies.backends)
  let rev = rules.applies.min_revision
  let cap = rules.applies.capability
  let phase = rules.applies.phase
  let trans = rules.applies.transport
  ignore(
    buf.write_string(
      "applies=\{rev}|\{cap}|\{phase}|\{trans}|\{backs}\n",
    ),
  )
  ignore(buf.write_string("skip_when=\{rules.decision.skip_when}\n"))
  let dump = (label : String, list : Array[Assertion]) => {
    ignore(buf.write_string("\{label}\n"))
    for a in list {
      ignore(buf.write_string("\{a.op}"))
      let keys : Array[String] = []
      for (k, _) in a.args.iter() {
        keys.push(k)
      }
      sort_strings(keys)
      for k in keys {
        let v = assertion_arg(a, k)
        ignore(buf.write_string(" \{k}=\{v}"))
      }
      ignore(buf.write_string("\n"))
    }
  }
  dump("hard:", rules.decision.hard)
  dump("soft:", rules.decision.soft)
  buf.to_string()
}

///|
/// SHA-256 over the canonical spec text, in the same form as spec.json stores.
pub fn spec_fingerprint_compute(rules : SpecRules) -> String {
  let text = spec_canonical_text(rules)
  let hex = @crypto.bytes_to_hex_string(@crypto.sha256(@utf8.encode(text)))
  "sha256:\{hex}"
}

///|
/// Replay an already-parsed transcript document (used by the kernel unit tests
/// so they need no file or JSON-text parsing).
pub fn replay_doc(
  rules : SpecRules,
  kind : String,
  doc : Json,
) -> ReplayOutcome {
  let violations = eval_assertions(rules.decision.hard, doc)
  let computed = if violations.length() == 0 { "pass" } else { "fail" }
  {
    check_id: rules.check_id,
    kind,
    file: "corpus/\{rules.check_id}/\{kind}/01.json",
    computed,
    violations,
    soft_violations: eval_assertions(rules.decision.soft, doc),
  }
}

///|
/// Replay one recorded case (a `{request, response}` transcript) through the
/// spec HARD clauses. The expectation is not read from the case file — the
/// caller passes the directory name, so a case cannot assert its own verdict.
pub fn replay_case(
  rules : SpecRules,
  kind : String,
  case_raw : String,
) -> ReplayOutcome? {
  if case_raw.length() == 0 {
    return None
  }
  let doc =
    @json.parse(case_raw) catch {
      _ => return None
    }
  Some(replay_doc(rules, kind, doc))
}
