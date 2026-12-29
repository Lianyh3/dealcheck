///|
test "duplicate within 7 days is rejected" {
  let candidate = @dealcheck.Candidate::{
    name: "显示器",
    spec: "27英寸4K",
    price_cents: 469900,
    list_price_cents: 599900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{
      spec: "27英寸4K",
      price_cents: 459900,
      days_ago: 3,
    },
  ]
  let report = @dealcheck.check(candidate, history)
  assert_eq(report.verdict, @dealcheck.Reject)
  assert_eq(report.is_history_low, false)
}

///|
test "stacked condition price is rejected" {
  let candidate = @dealcheck.Candidate::{
    name: "手机",
    spec: "256GB",
    price_cents: 526901,
    list_price_cents: 599900,
    conditions: ["PLUS", "地区补贴"],
  }
  let report = @dealcheck.check(candidate, [])
  assert_eq(report.verdict, @dealcheck.Reject)
}

///|
test "genuine history low publishes" {
  let candidate = @dealcheck.Candidate::{
    name: "电视",
    spec: "85英寸至尊版",
    price_cents: 939900,
    list_price_cents: 1349900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{
      spec: "85英寸至尊版",
      price_cents: 999900,
      days_ago: 20,
    },
  ]
  let report = @dealcheck.check(candidate, history)
  assert_eq(report.verdict, @dealcheck.Publish)
  assert_eq(report.discount_cents, 410000)
  assert_eq(report.is_history_low, true)
}

///|
test "discount but not history low needs review" {
  let candidate = @dealcheck.Candidate::{
    name: "空调",
    spec: "超1.5匹",
    price_cents: 399900,
    list_price_cents: 509900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{
      spec: "超1.5匹",
      price_cents: 389900,
      days_ago: 30,
    },
  ]
  let report = @dealcheck.check(candidate, history)
  assert_eq(report.verdict, @dealcheck.Review)
}

///|
test "no discount is rejected" {
  let candidate = @dealcheck.Candidate::{
    name: "音箱",
    spec: "标准版",
    price_cents: 59900,
    list_price_cents: 59900,
    conditions: [],
  }
  let report = @dealcheck.check(candidate, [])
  assert_eq(report.verdict, @dealcheck.Reject)
  assert_eq(report.discount_cents, 0)
}

///|
test "different spec history does not block" {
  let candidate = @dealcheck.Candidate::{
    name: "耳机",
    spec: "降噪版",
    price_cents: 84049,
    list_price_cents: 129900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{ spec: "普通版", price_cents: 50000, days_ago: 1, },
  ]
  let report = @dealcheck.check(candidate, history)
  assert_eq(report.verdict, @dealcheck.Publish)
}

///|
test "normalize spec folds space case and fullwidth" {
  assert_eq(@dealcheck.normalize_spec("256 GB"), "256gb")
  assert_eq(@dealcheck.normalize_spec("２５６ＧＢ"), "256gb")
  assert_eq(@dealcheck.normalize_spec(" 27英寸 4K "), "27英寸4k")
}

///|
test "normalized spec history still blocks duplicate" {
  let candidate = @dealcheck.Candidate::{
    name: "手机",
    spec: "256GB",
    price_cents: 379900,
    list_price_cents: 489900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{ spec: "256 gb", price_cents: 379900, days_ago: 0, },
  ]
  assert_eq(@dealcheck.check(candidate, history).verdict, @dealcheck.Reject)
}

///|
test "parse yuan amounts" {
  assert_eq(@dealcheck.parse_yuan("¥4,699.00"), Some(469900))
  assert_eq(@dealcheck.parse_yuan("68.4元"), Some(6840))
  assert_eq(@dealcheck.parse_yuan("9399"), Some(939900))
  assert_eq(@dealcheck.parse_yuan("２４.５"), Some(2450))
  assert_eq(@dealcheck.parse_yuan(""), None)
  assert_eq(@dealcheck.parse_yuan("-5"), None)
  assert_eq(@dealcheck.parse_yuan("12.345"), None)
  assert_eq(@dealcheck.parse_yuan("abc"), None)
  assert_eq(@dealcheck.parse_yuan("1.2.3"), None)
}

///|
test "format yuan amounts" {
  assert_eq(@dealcheck.format_yuan(469900), "4699.00")
  assert_eq(@dealcheck.format_yuan(6840), "68.40")
  assert_eq(@dealcheck.format_yuan(5), "0.05")
  assert_eq(@dealcheck.format_yuan(-105), "-1.05")
  assert_eq(@dealcheck.format_yuan(0), "0.00")
}

///|
test "discount bp and score" {
  // 228 -> 68.40 is exactly 70% off.
  assert_eq(@dealcheck.discount_bp(6840, 22800), 7000)
  assert_eq(@dealcheck.discount_bp(100, 0), 0)
  let candidate = @dealcheck.Candidate::{
    name: "游戏",
    spec: "标准版",
    price_cents: 6840,
    list_price_cents: 22800,
    conditions: [],
  }
  let report = @dealcheck.check(candidate, [])
  assert_eq(report.verdict, @dealcheck.Publish)
  assert_eq(report.discount_bp, 7000)
  assert_eq(report.score, 100)
  assert_eq(report.history_low_cents, 0)
  assert_eq(report.same_spec_count, 0)
}

///|
test "invalid price is rejected" {
  let candidate = @dealcheck.Candidate::{
    name: "x",
    spec: "y",
    price_cents: 0,
    list_price_cents: 10000,
    conditions: [],
  }
  let report = @dealcheck.check(candidate, [])
  assert_eq(report.verdict, @dealcheck.Reject)
  assert_eq(report.score, 0)
}

///|
test "unknown condition needs review, plain condition publishes" {
  let base = @dealcheck.Candidate::{
    name: "电视",
    spec: "85英寸",
    price_cents: 939900,
    list_price_cents: 1349900,
    conditions: ["以旧换新补贴金"],
  }
  assert_eq(@dealcheck.check(base, []).verdict, @dealcheck.Review)
  let plain = { ..base, conditions: ["国补", "包邮", "直降"], }
  assert_eq(@dealcheck.check(plain, []).verdict, @dealcheck.Publish)
  let stacked = { ..base, conditions: ["plus"], }
  assert_eq(@dealcheck.check(stacked, []).verdict, @dealcheck.Reject)
}

///|
test "tiny discount needs review" {
  let candidate = @dealcheck.Candidate::{
    name: "纸巾",
    spec: "24包",
    price_cents: 9900,
    list_price_cents: 10000,
    conditions: [],
  }
  assert_eq(@dealcheck.check(candidate, []).verdict, @dealcheck.Review)
}

///|
test "near history low is review with stats" {
  let candidate = @dealcheck.Candidate::{
    name: "耳机",
    spec: "降噪版",
    price_cents: 84500,
    list_price_cents: 129900,
    conditions: [],
  }
  let history = [
    @dealcheck.History::{ spec: "降噪版", price_cents: 84049, days_ago: 20, },
    @dealcheck.History::{ spec: "降噪版", price_cents: 89900, days_ago: 2, },
    @dealcheck.History::{ spec: "普通版", price_cents: 100, days_ago: 1, },
  ]
  let report = @dealcheck.check(candidate, history)
  assert_eq(report.verdict, @dealcheck.Review)
  assert_eq(report.history_low_cents, 84049)
  assert_eq(report.same_spec_count, 2)
  let stats = @dealcheck.history_stats("降噪版", history)
  assert_eq(stats.count, 2)
  assert_eq(stats.recent_low_cents, 89900)
  assert_eq(stats.latest_days_ago, 2)
}

///|
test "batch and rank order" {
  let good = @dealcheck.Candidate::{
    name: "电视",
    spec: "85英寸",
    price_cents: 939900,
    list_price_cents: 1349900,
    conditions: [],
  }
  let bad = @dealcheck.Candidate::{
    name: "手机",
    spec: "256GB",
    price_cents: 526901,
    list_price_cents: 599900,
    conditions: ["PLUS"],
  }
  let mid = @dealcheck.Candidate::{
    name: "空调",
    spec: "1.5匹",
    price_cents: 399900,
    list_price_cents: 509900,
    conditions: ["神秘补贴"],
  }
  let candidates = [bad, mid, good]
  let reports = @dealcheck.check_batch(candidates, [])
  assert_eq(reports.length(), 3)
  assert_eq(reports[2].verdict, @dealcheck.Publish)
  assert_eq(@dealcheck.rank(candidates, []), [2, 1, 0])
  assert_eq(@dealcheck.rank([], []), [])
}

///|
test "cross platform best price and spread" {
  assert_eq(@dealcheck.best_price([14900, 8400, 9900]), Some(8400))
  assert_eq(@dealcheck.best_price([0, -1]), None)
  assert_eq(@dealcheck.best_price([]), None)
  // 84 vs 149: spread 6500/8400 = 7738bp.
  assert_eq(@dealcheck.spread_bp([14900, 8400]), 7738)
  assert_eq(@dealcheck.spread_bp([8400]), 0)
}

///|
test "explain and title" {
  let candidate = @dealcheck.Candidate::{
    name: "小米电视S Pro",
    spec: "85英寸至尊版",
    price_cents: 939900,
    list_price_cents: 1349900,
    conditions: [],
  }
  assert_eq(
    @dealcheck.make_title(candidate),
    "小米电视S Pro 85英寸至尊版 9399.00元（划线13499.00元）",
  )
  let text = @dealcheck.explain(@dealcheck.check(candidate, []))
  assert_true(text.has_prefix("可发"))
}
