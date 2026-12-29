///|
/// A candidate price-drop post. Prices are integer cents to avoid
/// floating point errors. `conditions` lists extra requirements needed
/// to reach `price_cents`, e.g. "PLUS", "88VIP", "凑单", "以旧换新".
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
/// Check result: verdict plus human-readable reasons.
#derive(Eq, Debug)
pub(all) struct Report {
  verdict : Verdict
  reasons : Array[String]
  discount_cents : Int32
  is_history_low : Bool
}

///|
/// Conditions that mean the price is not a one-step price for everyone.
fn is_stacked_condition(condition : String) -> Bool {
  condition == "PLUS" ||
  condition == "88VIP" ||
  condition == "凑单" ||
  condition == "以旧换新" ||
  condition == "返现" ||
  condition == "地区补贴" ||
  condition == "学生价" ||
  condition == "首购礼"
}

///|
/// Check a candidate against history records.
///
/// Rules, in order:
/// 1. Same spec seen within 7 days at the same or a lower price
///    means duplicate: Reject.
/// 2. A price that needs stacked conditions (membership, bundle
///    thresholds, trade-in, cashback, regional subsidy) is not a
///    one-step price: Reject.
/// 3. No real discount against the list price: Reject.
/// 4. A genuine new history low with a clear discount: Publish.
/// 5. Anything else needs a human look: Review.
pub fn check(candidate : Candidate, history : Array[History]) -> Report {
  let reasons : Array[String] = []
  let discount = candidate.list_price_cents - candidate.price_cents
  let mut duplicate = false
  let mut history_low : Int32? = None
  for record in history {
    if record.spec == candidate.spec {
      match history_low {
        None => history_low = Some(record.price_cents)
        Some(low) =>
          if record.price_cents < low {
            history_low = Some(record.price_cents)
          }
      }
      if record.days_ago <= 7 && record.price_cents <= candidate.price_cents {
        duplicate = true
      }
    }
  }
  let is_low = match history_low {
    None => true
    Some(low) => candidate.price_cents < low
  }
  if duplicate {
    reasons.push("近7天同规格已有同价或更低记录，判重复")
    return {
      verdict: Reject,
      reasons,
      discount_cents: discount,
      is_history_low: is_low,
    }
  }
  let mut stacked = false
  for condition in candidate.conditions {
    if is_stacked_condition(condition) {
      stacked = true
      reasons.push("价格依赖叠加条件：" + condition)
    }
  }
  if stacked {
    reasons.push("不是一步到手价")
    return {
      verdict: Reject,
      reasons,
      discount_cents: discount,
      is_history_low: is_low,
    }
  }
  if discount <= 0 {
    reasons.push("相对划线价没有直降")
    return {
      verdict: Reject,
      reasons,
      discount_cents: discount,
      is_history_low: is_low,
    }
  }
  if is_low {
    reasons.push("同规格历史新低且一步到手价")
    return {
      verdict: Publish,
      reasons,
      discount_cents: discount,
      is_history_low: is_low,
    }
  }
  reasons.push("有直降但不是历史新低，需人工复核")
  {
    verdict: Review,
    reasons,
    discount_cents: discount,
    is_history_low: is_low,
  }
}
