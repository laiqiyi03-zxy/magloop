///|
/// Synthetic loop with known ground truth:
/// descending m = ms*tanh((h+hc)/w), ascending m = ms*tanh((h-hc)/w).
/// True Mr = ms*tanh(hc/w), true Hc = hc, true Ms = ms.
fn synthetic_loop(
  ms : Double,
  hc : Double,
  w : Double,
  h_max : Double,
  step : Double,
) -> Array[@magloop.Point] {
  let points : Array[@magloop.Point] = []
  let mut h = h_max
  while h >= -h_max {
    points.push({ h, m: ms * @math.tanh((h + hc) / w), })
    h -= step
  }
  h = -h_max + step
  while h <= h_max {
    points.push({ h, m: ms * @math.tanh((h - hc) / w), })
    h += step
  }
  points
}

///|
fn close(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
test "parse tolerates headers and mixed separators" {
  let text = "VSM export\nField (Oe), Moment (emu/cm3)\n" +
    "1000, 7.9e2\n500\t650.5\n0; 771.0\n-500 -650.5\n" +
    "bad line here\n-1000,-7.9E2\n"
  let points = @magloop.parse(text)
  assert_true(points.length() == 5)
  assert_true(close(points[0].h, 1000.0, 1.0e-9))
  assert_true(close(points[0].m, 790.0, 1.0e-9))
  assert_true(close(points[2].m, 771.0, 1.0e-9))
  assert_true(close(points[4].m, -790.0, 1.0e-9))
}

///|
test "parse_number edge cases" {
  assert_true(@magloop.parse_number("abc") is None)
  assert_true(@magloop.parse_number("1e") is None)
  assert_true(@magloop.parse_number("") is None)
  match @magloop.parse_number("-.5e-2") {
    Some(v) => assert_true(close(v, -0.005, 1.0e-12))
    None => assert_true(false)
  }
}

///|
test "metrics recover synthetic ground truth" {
  let ms = 800.0
  let hc = 120.0
  let w = 60.0
  let points = synthetic_loop(ms, hc, w, 2000.0, 10.0)
  let mt = @magloop.metrics(points)
  let mr_true = ms * @math.tanh(hc / w)
  // Interpolation on a 10 Oe grid: Mr within 1, Hc within 2.
  assert_true(close(mt.mr, mr_true, 1.0))
  assert_true(close(mt.hc, hc, 2.0))
  // High-field extrapolation estimate within 2% of true Ms.
  assert_true(close(mt.ms, ms, 0.02 * ms))
  assert_true(close(mt.squareness, mr_true / ms, 0.02))
  assert_true(mt.area > 0.0)
  assert_true(close(mt.h_max, 2000.0, 1.0e-9))
  assert_true(mt.count == points.length())
}

///|
test "branches are sorted and separated" {
  let points = synthetic_loop(800.0, 120.0, 60.0, 1000.0, 50.0)
  let br = @magloop.branches(points)
  assert_true(br.ascending.length() > 10)
  assert_true(br.descending.length() > 10)
  for i in 1..<br.ascending.length() {
    assert_true(br.ascending[i].h >= br.ascending[i - 1].h)
  }
  for i in 1..<br.descending.length() {
    assert_true(br.descending[i].h >= br.descending[i - 1].h)
  }
}

///|
test "unit conversions round-trip" {
  assert_true(close(@magloop.am_to_oe(@magloop.oe_to_am(123.0)), 123.0, 1.0e-9))
  assert_true(close(@magloop.oe_to_am(1.0), 79.5775, 1.0e-3))
  assert_true(close(@magloop.emu_cm3_to_am(1.0), 1000.0, 1.0e-9))
  assert_true(
    close(@magloop.am_to_emu_cm3(@magloop.emu_cm3_to_am(3.5)), 3.5, 1.0e-12),
  )
  assert_true(close(@magloop.oe_to_tesla_vacuum(10000.0), 1.0, 1.0e-12))
}

///|
test "smooth reduces a spike" {
  let points : Array[@magloop.Point] = [
    { h: 0.0, m: 0.0, },
    { h: 1.0, m: 0.0, },
    { h: 2.0, m: 10.0, },
    { h: 3.0, m: 0.0, },
    { h: 4.0, m: 0.0, },
  ]
  let out = @magloop.smooth(points, 3)
  assert_true(out[2].m < 10.0)
  assert_true(close(out[2].m, 10.0 / 3.0, 1.0e-9))
}

///|
test "reports contain metrics" {
  let points = synthetic_loop(800.0, 120.0, 60.0, 2000.0, 20.0)
  let mt = @magloop.metrics(points)
  let json = @magloop.report_json(mt, "Oe", "emu/cm3")
  let csv = @magloop.report_csv(mt, "Oe", "emu/cm3")
  assert_true(json.contains("\"mr\""))
  assert_true(csv.contains("mr,hc,ms_estimate"))
}

///|
test "empty input metrics are zero" {
  let mt = @magloop.metrics([])
  assert_true(mt.count == 0)
  assert_true(mt.mr == 0.0 && mt.hc == 0.0 && mt.ms == 0.0)
}
