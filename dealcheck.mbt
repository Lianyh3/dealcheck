///|
/// dealcheck: explainable duplicate / history-low checker for
/// price-drop posts. Prices are integer cents everywhere, so no
/// floating point error can flip a verdict.

///|
/// A candidate price-drop post. `conditions` lists extra
/// requirements needed to reach `price_cents`,
/// e.g. "PLUS", "88VIP", "凑单", "以旧换新".
#derive(Eq, Debug)
pub(all) struct Candidate {
  name : String
  spec : String
  price_cents : Int32
  list_price_cents : Int32
  conditions : Array[String]
}

///|
/// One historical price record for the same product line.
#derive(Eq, Debug)
pub(all) struct History {
  spec : String
  price_cents : Int32
  days_ago : Int32
}

///|
/// The explainable verdict for a candidate post.
#derive(Eq, Debug)
pub(all) enum Verdict {
  Publish
  Reject
  Review
}

///|
/// Check result: verdict, human-readable reasons, and the numbers
/// behind the verdict so callers can rank or display them.
/// `discount_bp` is the discount in basis points (10000 = 100%).
/// `score` is a deterministic 0..100 ranking score.
/// `history_low_cents` is 0 when there is no same-spec history.
#derive(Eq, Debug)
pub(all) struct Report {
  verdict : Verdict
  reasons : Array[String]
  discount_cents : Int32
  discount_bp : Int32
  score : Int32
  is_history_low : Bool
  history_low_cents : Int32
  same_spec_count : Int32
}

///|
/// Aggregate statistics over same-spec history records.
/// Zero fields mean "no record in that window".
#derive(Eq, Debug)
pub(all) struct Stats {
  count : Int32
  low_cents : Int32
  recent_low_cents : Int32
  latest_days_ago : Int32
}

///|
/// Normalize a spec (or condition) string for comparison:
/// drop all whitespace (including the full-width space),
/// fold ASCII letters to lower case, and fold full-width
/// digits / letters to half-width. "256 GB", "256gb" and
/// "２５６ＧＢ" therefore compare equal.
pub fn normalize_spec(spec : String) -> String {
  let mut out = ""
  for c in spec.iter() {
    let code = c.to_int()
    if c.is_whitespace() || code == 0x3000 {
      continue
    }
    if code >= 0xFF10 && code <= 0xFF19 {
      // full-width digit
      out = out + (code - 0xFF10).to_string()
    } else if code >= 0xFF21 && code <= 0xFF3A {
      // full-width uppercase letter
      out = out + (code - 0xFF21 + 0x61).unsafe_to_char().to_string()
    } else if code >= 0xFF41 && code <= 0xFF5A {
      // full-width lowercase letter
      out = out + (code - 0xFF41 + 0x61).unsafe_to_char().to_string()
    } else {
      out = out + c.to_ascii_lowercase().to_string()
    }
  }
  out
}

///|
/// Parse a yuan amount such as "¥4,699.00", "4699", "68.4元"
/// into integer cents. Returns None for empty, negative,
/// non-numeric, or more-than-2-decimal-place input instead of
/// guessing. Full-width digits are accepted.
pub fn parse_yuan(text : String) -> Int32? {
  let mut yuan : Int64 = 0
  let mut frac : Int64 = 0
  let mut frac_digits = 0
  let mut seen_digit = false
  let mut seen_dot = false
  for c in text.iter() {
    let code = c.to_int()
    if c.is_whitespace() ||
      code == 0x3000 ||
      c == ',' ||
      c == '，' ||
      c == '¥' ||
      c == '￥' ||
      c == '元' {
      continue
    }
    if c == '.' || c == '。' {
      if seen_dot {
        return None
      }
      seen_dot = true
      continue
    }
    let digit : Int32? = if c.is_ascii_digit() {
      Some(code - 0x30)
    } else if code >= 0xFF10 && code <= 0xFF19 {
      Some(code - 0xFF10)
    } else {
      None
    }
    match digit {
      None => return None
      Some(d) => {
        seen_digit = true
        if seen_dot {
          frac_digits += 1
          if frac_digits > 2 {
            return None
          }
          frac = frac * 10 + d.to_int64()
        } else {
          yuan = yuan * 10 + d.to_int64()
          if yuan > 100000000L {
            return None
          }
        }
      }
    }
  }
  if !seen_digit {
    return None
  }
  if frac_digits == 1 {
    frac = frac * 10
  }
  Some((yuan * 100 + frac).to_int())
}

///|
/// Format integer cents as a yuan string: 469900 -> "4699.00",
/// 6840 -> "68.40", -105 -> "-1.05".
pub fn format_yuan(cents : Int32) -> String {
  let sign = if cents < 0 { "-" } else { "" }
  let abs = if cents < 0 { -cents } else { cents }
  let yuan = abs / 100
  let rem = abs % 100
  let rem_text = if rem < 10 { "0" + rem.to_string() } else { rem.to_string() }
  sign + yuan.to_string() + "." + rem_text
}

///|
/// Discount in basis points: (list - price) * 10000 / list.
/// 0 when the list price is not positive. Uses Int64 internally
/// so large prices cannot overflow.
pub fn discount_bp(price_cents : Int32, list_price_cents : Int32) -> Int32 {
  if list_price_cents <= 0 {
    return 0
  }
  let diff = (list_price_cents - price_cents).to_int64()
  (diff * 10000L / list_price_cents.to_int64()).to_int()
}

///|
/// Conditions that mean the price is not a one-step price that
/// everyone can reproduce.
fn is_stacked_condition(condition : String) -> Bool {
  let c = normalize_spec(condition)
  c == "plus" ||
  c == "88vip" ||
  c == "凑单" ||
  c == "以旧换新" ||
  c == "返现" ||
  c == "地区补贴" ||
  c == "学生价" ||
  c == "首购礼" ||
  c == "会员价" ||
  c == "领券" ||
  c == "满减" ||
  c == "淘金币" ||
  c == "积分" ||
  c == "预售" ||
  c == "定金" ||
  c == "拼购" ||
  c == "新人价" ||
  c == "晒单返现" ||
  c == "客服改价"
}

///|
/// Conditions that still leave a reproducible one-step price.
fn is_plain_condition(condition : String) -> Bool {
  let c = normalize_spec(condition)
  c == "" ||
  c == "直降" ||
  c == "国补" ||
  c == "包邮" ||
  c == "限时" ||
  c == "官方直降" ||
  c == "清仓"
}

///|
/// Same-spec history statistics. Specs are compared after
/// normalization, and non-positive history prices are ignored
/// as data errors.
pub fn history_stats(spec : String, history : Array[History]) -> Stats {
  let target = normalize_spec(spec)
  let mut count = 0
  let mut low = 0
  let mut recent_low = 0
  let mut latest = -1
  for record in history {
    if normalize_spec(record.spec) == target && record.price_cents > 0 {
      count += 1
      if low == 0 || record.price_cents < low {
        low = record.price_cents
      }
      if record.days_ago <= 7 &&
        (recent_low == 0 || record.price_cents < recent_low) {
        recent_low = record.price_cents
      }
      if latest < 0 || record.days_ago < latest {
        latest = record.days_ago
      }
    }
  }
  {
    count,
    low_cents: low,
    recent_low_cents: recent_low,
    latest_days_ago: if latest < 0 {
      0
    } else {
      latest
    },
  }
}

///|
/// Deterministic 0..100 ranking score. Publish outranks Review
/// outranks Reject; within a verdict, a deeper discount and a
/// genuine history low score higher.
fn score_of(verdict : Verdict, bp : Int32, is_low : Bool) -> Int32 {
  let depth = if bp <= 0 { 0 } else if bp / 100 > 30 { 30 } else { bp / 100 }
  let base = match verdict {
    Publish => 60
    Review => 35
    Reject => 0
  }
  let bonus = if is_low { 10 } else { 0 }
  let total = base + depth + bonus
  if total > 100 {
    100
  } else {
    total
  }
}

///|
/// Check a candidate against history records.
///
/// Rules, in order:
/// 1. Non-positive price or list price is a data error: Reject.
/// 2. Same spec (after normalization) seen within 7 days at the
///    same or a lower price means duplicate: Reject.
/// 3. A price that needs stacked conditions (membership, bundle
///    thresholds, trade-in, cashback, regional subsidy, ...) is
///    not a one-step price: Reject.
/// 4. No real discount against the list price: Reject.
/// 5. An unrecognized condition, or a discount under 2%, needs
///    a human look: Review.
/// 6. A genuine new history low with a clear discount: Publish.
/// 7. Anything else (including within 1% of the history low)
///    needs a human look: Review.
pub fn check(candidate : Candidate, history : Array[History]) -> Report {
  let reasons : Array[String] = []
  let discount = candidate.list_price_cents - candidate.price_cents
  let bp = discount_bp(candidate.price_cents, candidate.list_price_cents)
  let stats = history_stats(candidate.spec, history)
  let is_low = stats.low_cents == 0 || candidate.price_cents < stats.low_cents
  let make = fn(verdict : Verdict) -> Report {
    {
      verdict,
      reasons,
      discount_cents: discount,
      discount_bp: bp,
      score: if candidate.price_cents <= 0 || candidate.list_price_cents <= 0 {
        0
      } else {
        score_of(verdict, bp, is_low)
      },
      is_history_low: is_low,
      history_low_cents: stats.low_cents,
      same_spec_count: stats.count,
    }
  }
  if candidate.price_cents <= 0 || candidate.list_price_cents <= 0 {
    reasons.push("价格或划线价不合法")
    return make(Reject)
  }
  if stats.recent_low_cents > 0 &&
    stats.recent_low_cents <= candidate.price_cents {
    reasons.push(
      "近7天同规格已有同价或更低记录（" +
      format_yuan(stats.recent_low_cents) +
      "元），判重复",
    )
    return make(Reject)
  }
  let mut stacked = false
  let unknown : Array[String] = []
  for condition in candidate.conditions {
    if is_stacked_condition(condition) {
      stacked = true
      reasons.push("价格依赖叠加条件：" + condition)
    } else if !is_plain_condition(condition) {
      unknown.push(condition)
    }
  }
  if stacked {
    reasons.push("不是一步到手价")
    return make(Reject)
  }
  if discount <= 0 {
    reasons.push("相对划线价没有直降")
    return make(Reject)
  }
  if unknown.length() > 0 {
    for condition in unknown {
      reasons.push("未知优惠条件，需人工确认：" + condition)
    }
    return make(Review)
  }
  if bp < 200 {
    reasons.push("直降幅度不足2%，力度太小")
    return make(Review)
  }
  if is_low {
    if stats.count == 0 {
      reasons.push("无同规格历史记录，一步到手价且直降明确")
    } else {
      reasons.push(
        "同规格历史新低（此前最低" +
        format_yuan(stats.low_cents) +
        "元）",
      )
    }
    return make(Publish)
  }
  // Within 1% above the history low is close, but not a new low.
  if candidate.price_cents.to_int64() * 100L <=
    stats.low_cents.to_int64() * 101L {
    reasons.push(
      "接近历史最低" +
      format_yuan(stats.low_cents) +
      "元，但不是新低",
    )
  } else {
    reasons.push(
      "有直降但高于历史最低" + format_yuan(stats.low_cents) + "元",
    )
  }
  make(Review)
}

///|
/// Check many candidates against the same history, preserving
/// input order.
pub fn check_batch(
  candidates : Array[Candidate],
  history : Array[History],
) -> Array[Report] {
  let reports : Array[Report] = []
  for candidate in candidates {
    reports.push(check(candidate, history))
  }
  reports
}

///|
/// Rank candidates best-first. Returns indices into `candidates`,
/// ordered by score descending, then discount descending, then
/// input order (stable for equal candidates).
pub fn rank(
  candidates : Array[Candidate],
  history : Array[History],
) -> Array[Int32] {
  let reports = check_batch(candidates, history)
  let order : Array[Int32] = []
  for i = 0; i < candidates.length(); i = i + 1 {
    order.push(i)
  }
  // Insertion sort: candidate lists are small, and stability is
  // trivial to keep.
  for i = 1; i < order.length(); i = i + 1 {
    let mut j = i
    while j > 0 {
      let a = reports[order[j - 1]]
      let b = reports[order[j]]
      let swap = b.score > a.score ||
        (b.score == a.score && b.discount_cents > a.discount_cents)
      if !swap {
        break
      }
      let tmp = order[j - 1]
      order[j - 1] = order[j]
      order[j] = tmp
      j = j - 1
    }
  }
  order
}

///|
/// Lowest positive offer across platforms, or None when there is
/// no usable offer. Non-positive entries are data errors.
pub fn best_price(offers_cents : Array[Int32]) -> Int32? {
  let mut best : Int32? = None
  for offer in offers_cents {
    if offer > 0 {
      match best {
        None => best = Some(offer)
        Some(current) => if offer < current { best = Some(offer) }
      }
    }
  }
  best
}

///|
/// Cross-platform price spread in basis points relative to the
/// cheapest offer: (max - min) * 10000 / min. 0 when fewer than
/// two usable offers. A large spread means the cheapest platform
/// is genuinely cheaper, not just noise.
pub fn spread_bp(offers_cents : Array[Int32]) -> Int32 {
  let mut low = 0
  let mut high = 0
  let mut usable = 0
  for offer in offers_cents {
    if offer > 0 {
      usable += 1
      if low == 0 || offer < low {
        low = offer
      }
      if offer > high {
        high = offer
      }
    }
  }
  if usable < 2 || low <= 0 {
    return 0
  }
  ((high - low).to_int64() * 10000L / low.to_int64()).to_int()
}

///|
/// One-line human-readable explanation of a report.
pub fn explain(report : Report) -> String {
  let verdict = match report.verdict {
    Publish => "可发"
    Reject => "不发"
    Review => "待核"
  }
  let mut out = verdict + "（评分" + report.score.to_string() + "）"
  for reason in report.reasons {
    out = out + "；" + reason
  }
  out
}

///|
/// Suggested post title from a candidate, e.g.
/// "小米电视S Pro 85英寸至尊版 9399.00元（划线13499.00元）".
pub fn make_title(candidate : Candidate) -> String {
  candidate.name +
  " " +
  candidate.spec +
  " " +
  format_yuan(candidate.price_cents) +
  "元（划线" +
  format_yuan(candidate.list_price_cents) +
  "元）"
}
