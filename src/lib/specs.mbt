///| Spec-driven check catalog (L1: spec is the single source of truth).

///| Reads specs/manifest.json from the current working directory and renders

///| the check category list. Falls back to a static catalog when the manifest

///|
/// is absent (e.g. running from a release bundle without the repo tree).
const SPEC_MANIFEST_PATH : String = "specs/manifest.json"

///|
priv struct SpecEntry {
  check_id : String
  category : String
  title : String
  fingerprint : String
}

///|
/// Load spec manifest entries; returns [] when unavailable.
fn load_specs() -> Array[SpecEntry] {
  let raw = spec_read_file(SPEC_MANIFEST_PATH)
  if raw.length() == 0 {
    return []
  }
  let j = @json.parse(raw) catch { _ => Json::null() }
  let entries : Array[SpecEntry] = []
  match j {
    Json::Array(arr) =>
      for item in arr {
        match item {
          Json::Object(o) => {
            let check_id = match o.get("check_id") {
              Some(Json::String(s)) => s
              _ => continue
            }
            let category = match o.get("category") {
              Some(Json::String(s)) => s
              _ => ""
            }
            let title = match o.get("title") {
              Some(Json::String(s)) => s
              _ => ""
            }
            let fingerprint = match o.get("fingerprint") {
              Some(Json::String(s)) => s
              _ => ""
            }
            entries.push({ check_id, category, title, fingerprint, })
          }
          _ => ()
        }
      }
    _ => ()
  }
  entries
}

///| Fallback title resolution: read the per-check spec.json for its title

///|
/// when the manifest entry omits it. Path = specs/<category>/<leaf>/spec.json.
fn resolve_title(e : SpecEntry) -> String {
  if e.title.length() > 0 {
    return e.title
  }
  if e.category.length() == 0 {
    return e.check_id
  }
  let leaf = match e.check_id.split(".").to_array().pop() {
    Some(v) => v.to_owned()
    None => e.check_id
  }
  let path = "specs/\{e.category}/\{leaf}/spec.json"
  let raw = spec_read_file(path)
  if raw.length() == 0 {
    return e.check_id
  }
  let j = @json.parse(raw) catch { _ => Json::null() }
  match j {
    Json::Object(o) =>
      match o.get("title") {
        Some(Json::String(s)) => s
        _ => e.check_id
      }
    _ => e.check_id
  }
}

///| IRON LAW R2/L4: deterministic joint fingerprint over the spec tree.
///| Recomputes each check's fingerprint from its rule content (norm + applies
///| + decision), sorts by check_id, joins `check_id=fingerprint` and hashes
///| with SHA-256. Because the input is the parsed rule text rather than the
///| stored constant, a rule edit that forgets to re-fingerprint changes this
///| value and is caught by spec_fingerprint_drift(). Returns "" when the spec
///| tree is unavailable (release bundle without the repo tree).
pub fn specs_fingerprint() -> String {
  let rules = all_spec_rules()
  if rules.length() == 0 {
    return ""
  }
  let ids : Array[String] = []
  for r in rules {
    ids.push(r.check_id)
  }
  sort_strings(ids)
  let buf = StringBuilder()
  for id in ids {
    match spec_rules_of(id) {
      Some(r) => {
        let fp = spec_fingerprint_compute(r)
        ignore(buf.write_string("\{id}=\{fp}\n"))
      }
      None => ()
    }
  }
  let hex = @crypto.bytes_to_hex_string(
    @crypto.sha256(@utf8.encode(buf.to_string())),
  )
  "sha256:\{hex}"
}

///|
/// In-place insertion sort of strings (deterministic ordering).
fn sort_strings(a : Array[String]) -> Unit {
  for i in 1..<a.length() {
    let mut j = i
    while j > 0 && a[j] < a[j - 1] {
      let tmp = a[j]
      a[j] = a[j - 1]
      a[j - 1] = tmp
      j -= 1
    }
  }
}

///| Render the check category list as JSON (name/description pairs),

///|
/// spec-driven when possible. Same single source as list_checks_spec().
pub fn list_checks_meta_json() -> Json {
  let entries = load_specs()
  let items : Array[Json] = []
  if entries.length() == 0 {
    // Fallback: parse the static catalog rendered by list_checks_spec().
    for line in list_checks_spec() {
      let parts = line.split(" — ").to_array()
      let name = parts[0].to_owned()
      let desc = if parts.length() > 1 { parts[1].to_owned() } else { "" }
      items.push(
        Json::object({
          "name": Json::string(name),
          "description": Json::string(desc),
        }),
      )
    }
    return Json::array(items)
  }
  for e in entries {
    let desc = resolve_title(e)
    let fp = if e.fingerprint.length() > 0 { " (\{e.fingerprint})" } else { "" }
    items.push(
      Json::object({
        "name": Json::string(e.check_id),
        "description": Json::string(desc + fp),
      }),
    )
  }
  Json::array(items)
}

///|
/// Path of the per-check spec, derived from the check_id:
/// mcp.<category>.<leaf...> -> specs/<category>/<leaf...>/spec.json
fn spec_path_of(check_id : String) -> String {
  let parts : Array[String] = []
  for p in check_id.split(".") {
    parts.push(p.to_owned())
  }
  if parts.length() < 3 {
    return ""
  }
  let category = parts[1]
  let leaf = parts[2]
  "specs/\{category}/\{leaf}/spec.json"
}

///|
/// True when the spec tree can be read from the working directory. Used by the
/// probe to tell "specs absent (release bundle)" apart from "this check_id was
/// never registered" — the first degrades to ungated probing, the second is a
/// hard finding.
pub fn spec_tree_present() -> Bool {
  spec_read_file(SPEC_MANIFEST_PATH).length() > 0
}

///|
/// Load the executable rules of one check item (L1: the spec file is the only
/// source of what a check asserts and when it may run).
pub fn spec_rules_of(check_id : String) -> SpecRules? {
  parse_spec_rules(spec_read_file(spec_path_of(check_id)))
}

///|
/// Load rules of every check registered in the manifest, in manifest order.
pub fn all_spec_rules() -> Array[SpecRules] {
  let out : Array[SpecRules] = []
  for e in load_specs() {
    match spec_rules_of(e.check_id) {
      Some(r) => out.push(r)
      None => ()
    }
  }
  out
}

///|
/// IRON LAW L4/R2, non-circular form: recompute each spec fingerprint from the
/// rule content that decides verdicts, and report every spec whose stored
/// fingerprint no longer matches. An edited rule with an untouched fingerprint
/// is detectable here, which the previous "hash of stored constants" could not
/// do.
pub fn spec_fingerprint_drift() -> Array[String] {
  let out : Array[String] = []
  for e in load_specs() {
    match spec_rules_of(e.check_id) {
      Some(rules) => {
        let computed = spec_fingerprint_compute(rules)
        let stored = rules.fingerprint
        if stored != computed {
          out.push(
            "\{e.check_id} : 存储 \{stored} != 内容实算 \{computed}",
          )
        }
      }
      None => out.push("\{e.check_id} : 无法从 \{spec_path_of(e.check_id)} 载入规则")
    }
  }
  out
}

///|
/// Replay every corpus case of one check through its spec rules. The expected
/// verdict comes from the directory name, never from the case file.
pub fn corpus_replay_of(rules : SpecRules) -> Array[ReplayOutcome] {
  let out : Array[ReplayOutcome] = []
  for kind in ["pass", "fail"] {
    let path = "corpus/\{rules.check_id}/\{kind}/01.json"
    match replay_case(rules, kind, spec_read_file(path)) {
      Some(o) => out.push(o)
      None =>
        out.push({
          check_id: rules.check_id,
          kind,
          file: path,
          computed: "missing",
          violations: ["语料文件缺失或不可解析：\{path}"],
          soft_violations: [],
        })
    }
  }
  out
}

///|
/// Replay the whole corpus against the spec tree.
pub fn corpus_replay_all() -> Array[ReplayOutcome] {
  let out : Array[ReplayOutcome] = []
  for rules in all_spec_rules() {
    for o in corpus_replay_of(rules) {
      out.push(o)
    }
  }
  out
}

///|
/// Render the decision procedure of one check as audit text: normative basis,
/// version/capability/state constraints, and the HARD/SOFT clauses in order.
pub fn explain_check(check_id : String) -> String {
  match spec_rules_of(check_id) {
    None => "no spec for \{check_id} (path: \{spec_path_of(check_id)})"
    Some(r) => {
      let buf = StringBuilder()
      let w = (s : String) => {
        ignore(buf.write_string(s))
        ignore(buf.write_string("\n"))
      }
      w("check_id : \{r.check_id}")
      w("title    : \{r.title}")
      w("spec file: \{spec_path_of(check_id)}")
      w("fingerprint (stored) : \{r.fingerprint}")
      let computed = spec_fingerprint_compute(r)
      w("fingerprint (content): \{computed}")
      let ops = r.norm.operations.join(", ")
      w("")
      w("[判定依据 norm]")
      w("  operations         : \{ops}")
      let revs = r.norm.revisions.join(", ")
      w("  protocol_revisions : \{revs}")
      let seps = r.norm.seps.join(", ")
      w("  seps               : \{seps}")
      w("  rule               : \{r.norm.rule}")
      w("")
      w("[约束 applies —— 决定本检查能否判定]")
      let cap =
        if r.applies.capability.length() == 0 {
          "(无能力前置)"
        } else {
          r.applies.capability
        }
      w("  capability   : \{cap}")
      let minrev =
        if r.applies.min_revision.length() == 0 {
          "(任意版本)"
        } else {
          r.applies.min_revision
        }
      w("  min_revision : \{minrev}")
      let ph =
        if r.applies.phase.length() == 0 {
          "(任意阶段)"
        } else {
          r.applies.phase
        }
      w("  phase        : \{ph}")
      let tr =
        if r.applies.transport.length() == 0 {
          "(任意传输)"
        } else {
          r.applies.transport
        }
      w("  transport    : \{tr}")
      let be = r.applies.backends.join(", ")
      w("  backends     : \{be}")
      w("  不满足时判定 : SKIP_WITH_REASON（不判 pass、不判违规）")
      w("")
      w("[判定步骤 decision.hard —— 任一不满足即 HARD 违规，阻断 pass 结论]")
      let hard = r.decision.hard
      render_clauses(hard, w)
      w("")
      w("[判定步骤 decision.soft —— 计入报告但不阻断 pass 结论]")
      let soft = r.decision.soft
      render_clauses(soft, w)
      w("")
      let sw =
        if r.decision.skip_when.length() == 0 {
          "(未声明)"
        } else {
          r.decision.skip_when
        }
      w("decision.skip_when : \{sw}")
      let outcomes =
        "三分出口：pass=约束满足且 hard 全通过；fail=约束满足且任一 hard 不通过；skip=约束不满足（带 reason）"
      w("")
      w(outcomes)
      buf.to_string()
    }
  }
}

fn render_clauses(list : Array[Assertion], w : (String) -> Unit) -> Unit {
  if list.length() == 0 {
    w("  (无)")
    return
  }
  for i in 0..<list.length() {
    let a = list[i]
    let idx = i + 1
    let n = a.args.length()
    w("  \{idx}. \{a.op}  (参数数=\{n})")
    for (k, v) in a.args.iter() {
      w("       \{k} = \{v}")
    }
  }
}

///|
/// Render the check category list, spec-driven when possible.
pub fn list_checks_spec() -> Array[String] {
  let entries = load_specs()
  if entries.length() == 0 {
    // Fallback: static catalog matching the v0.8.0 baseline.
    return [
      "initialize — jsonrpc, server_info, protocol_version", "capabilities — response structure",
      "tools/list — tool schema (name, description mandatory)", "tools/call — error path (-32601 for unknown tool)",
      "notifications — session liveness after unknown notifications", "idempotency — repeated identical requests",
      "resources/list, resources/read — resource schema + error path", "prompts/list — prompt schema (name mandatory)",
      "ping, keepalive — spec-mandated ping + session stability", "protocol negotiation — version matrix (4 protocols)",
      "logging/setLevel — logging capability", "completion/complete — prompt completion",
      "resources/subscribe — subscription capability", "sampling/createMessage — sampling capability",
      "batch — JSON-RPC batch request handling", "id_matching — JSON-RPC id matching between request and response",
      "error_schema — Error response schema conformance (code/message)", "resources_read_error — resources/read error path (-32602 / missing resource)",
      "notifications_initialized — initialized notification handling", "stateless/server_discover — server/discover implemented (SEP-2575)",
      "stateless/version_negotiation — inline -32022 negotiation (SEP-2575)", "stateless/self_describing — per-request _meta required (SEP-2575)",
      "stateless/missing_capability — -32021 required capability (SEP-2575)", "stateless/list_cache — ttlMs + cacheScope on list results (SEP-2549)",
      "stateless/schema_2020_12 — full JSON Schema 2020-12 (SEP-2106)", "stateless/resource_error_code — -32602 resource error (SEP-2164)",
      "stateless/mrtr — input_required round-trip (SEP-2322)", "stateless/deprecations — deprecated capability annotation (SEP-2577)",
    ]
  }
  let out : Array[String] = []
  for e in entries {
    let title = resolve_title(e)
    let fp = if e.fingerprint.length() > 0 { " (\{e.fingerprint})" } else { "" }
    out.push("\{e.check_id} — \{title}\{fp}")
  }
  out
}
