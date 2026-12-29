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
