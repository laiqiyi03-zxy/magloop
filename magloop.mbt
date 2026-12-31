///|
/// MagLoop: hysteresis-loop (M-H) data processing.
///
/// Pure functions, zero third-party dependencies. Input is plain text
/// (VSM / magnetometer two-column export); output is plain structs and
/// JSON/CSV strings, so the library works on every MoonBit backend.

///|
/// One measured point: applied field `h` and magnetization `m`.
/// Units are whatever the caller uses consistently (e.g. Oe and emu/cm^3,
/// or A/m and A/m). See the unit-conversion helpers below.
#derive(Debug, Eq)
pub(all) struct Point {
  h : Double
  m : Double
}

///|
/// Ascending (h increasing) and descending (h decreasing) branches,
/// each sorted by ascending `h`.
#derive(Debug)
pub(all) struct Branches {
  ascending : Array[Point]
  descending : Array[Point]
}

///|
/// Extracted hysteresis metrics. All values are non-negative magnitudes
/// in the caller's units, except `area`, whose unit is [h] * [m]
/// (e.g. Oe * emu/cm^3). `ms` is a high-field linear-extrapolation
/// estimate, not a direct measurement; see `metrics`.
#derive(Debug)
pub(all) struct Metrics {
  /// Remanence (average of both branches at h = 0).
  mr : Double
  /// Coercivity (average of both branches at m = 0).
  hc : Double
  /// Saturation magnetization estimate from high-field extrapolation.
  ms : Double
  /// Squareness ratio mr / ms (0 when ms is 0).
  squareness : Double
  /// Loop area |∮ m dh| by trapezoidal integration over the raw sequence.
  area : Double
  /// Largest |h| in the data.
  h_max : Double
  /// Largest |m| in the data.
  m_max : Double
  /// Number of points used.
  count : Int32
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// Parse a decimal number token, accepting scientific notation
/// (e.g. "-1.25e3", "+4E-2", ".5"). Returns None for non-numbers.
pub fn parse_number(token : String) -> Double? {
  let chars : Array[Char] = []
  for c in token.iter() {
    chars.push(c)
  }
  let n = chars.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1.0
  if chars[0] == '-' {
    sign = -1.0
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  let mut value = 0.0
  let mut digits = 0
  while i < n && is_digit(chars[i]) {
    value = value * 10.0 + (chars[i].to_int() - '0'.to_int()).to_double()
    digits += 1
    i += 1
  }
  if i < n && chars[i] == '.' {
    i += 1
    let mut scale = 0.1
    while i < n && is_digit(chars[i]) {
      value += (chars[i].to_int() - '0'.to_int()).to_double() * scale
      scale *= 0.1
      digits += 1
      i += 1
    }
  }
  if digits == 0 {
    return None
  }
  if i < n && (chars[i] == 'e' || chars[i] == 'E') {
    i += 1
    let mut exp_sign = 1
    if i < n && chars[i] == '-' {
      exp_sign = -1
      i += 1
    } else if i < n && chars[i] == '+' {
      i += 1
    }
    let mut exp = 0
    let mut exp_digits = 0
    while i < n && is_digit(chars[i]) {
      exp = exp * 10 + (chars[i].to_int() - '0'.to_int())
      exp_digits += 1
      i += 1
    }
    if exp_digits == 0 {
      return None
    }
    let mut factor = 1.0
    for _ in 0..<exp {
      factor *= 10.0
    }
    if exp_sign > 0 {
      value *= factor
    } else {
      value /= factor
    }
  }
  if i != n {
    return None
  }
  Some(sign * value)
}

///|
fn is_separator(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == ',' || c == ';' || c == '\r'
}

///|
/// Parse two-column (H, M) text as exported by VSM / magnetometer
/// software. Tolerates header lines, comma / space / tab / semicolon
/// separators and scientific notation. Lines without at least two
/// numeric tokens are skipped; extra numeric columns are ignored.
pub fn parse(text : String) -> Array[Point] {
  let points : Array[Point] = []
  let mut tokens : Array[String] = []
  let mut current = ""
  for c in text.iter() {
    if c == '\n' {
      if current != "" {
        tokens.push(current)
        current = ""
      }
      let nums : Array[Double] = []
      for t in tokens {
        match parse_number(t) {
          Some(v) => nums.push(v)
          None => ()
        }
      }
      if nums.length() >= 2 {
        points.push({ h: nums[0], m: nums[1], })
      }
      tokens = []
    } else if is_separator(c) {
      if current != "" {
        tokens.push(current)
        current = ""
      }
    } else {
      current += "\{c}"
    }
  }
  if current != "" {
    tokens.push(current)
  }
  let nums : Array[Double] = []
  for t in tokens {
    match parse_number(t) {
      Some(v) => nums.push(v)
      None => ()
    }
  }
  if nums.length() >= 2 {
    points.push({ h: nums[0], m: nums[1], })
  }
  points
}

///|
fn sort_by_h(points : Array[Point]) -> Array[Point] {
  let arr = points.copy()
  for i in 1..<arr.length() {
    let key = arr[i]
    let mut j = i - 1
    while j >= 0 && arr[j].h > key.h {
      arr[j + 1] = arr[j]
      j -= 1
    }
    arr[j + 1] = key
  }
  arr
}

///|
/// Split a measurement sequence into ascending and descending branches.
/// Both branches are returned sorted by ascending `h`.
pub fn branches(points : Array[Point]) -> Branches {
  let ascending : Array[Point] = []
  let descending : Array[Point] = []
  if points.length() == 0 {
    return { ascending, descending, }
  }
  ascending.push(points[0])
  descending.push(points[0])
  for i in 1..<points.length() {
    if points[i].h > points[i - 1].h {
      ascending.push(points[i])
    } else if points[i].h < points[i - 1].h {
      descending.push(points[i])
    }
  }
  { ascending: sort_by_h(ascending), descending: sort_by_h(descending), }
}

///|
/// Moving-average smoothing of `m` over a centered window.
/// `window` is clamped to an odd number >= 1; window 1 returns a copy.
pub fn smooth(points : Array[Point], window : Int32) -> Array[Point] {
  let n = points.length()
  let mut w = window
  if w < 1 {
    w = 1
  }
  if w % 2 == 0 {
    w += 1
  }
  let half = w / 2
  let out : Array[Point] = []
  for i in 0..<n {
    let mut sum = 0.0
    let mut cnt = 0
    for j in (i - half)..<=(i + half) {
      if j >= 0 && j < n {
        sum += points[j].m
        cnt += 1
      }
    }
    out.push({ h: points[i].h, m: sum / cnt.to_double(), })
  }
  out
}

///|
fn interp_m_at_h(branch : Array[Point], h0 : Double) -> Double? {
  for i in 1..<branch.length() {
    let a = branch[i - 1]
    let b = branch[i]
    if (a.h - h0) * (b.h - h0) <= 0.0 && b.h != a.h {
      let t = (h0 - a.h) / (b.h - a.h)
      return Some(a.m + t * (b.m - a.m))
    }
  }
  None
}

///|
fn interp_h_at_m(branch : Array[Point], m0 : Double) -> Double? {
  for i in 1..<branch.length() {
    let a = branch[i - 1]
    let b = branch[i]
    if (a.m - m0) * (b.m - m0) <= 0.0 && b.m != a.m {
      let t = (m0 - a.m) / (b.m - a.m)
      return Some(a.h + t * (b.h - a.h))
    }
  }
  None
}

///|
fn average_abs(a : Double?, b : Double?) -> Double {
  match (a, b) {
    (Some(x), Some(y)) => (x.abs() + y.abs()) / 2.0
    (Some(x), None) => x.abs()
    (None, Some(y)) => y.abs()
    (None, None) => 0.0
  }
}

///|
/// High-field saturation estimate: least-squares fit of
/// m = sign(h) * ms + chi * h over points with |h| >= 0.8 * h_max.
/// Approximation: assumes approach to saturation in that range is
/// dominated by a linear high-field susceptibility.
fn estimate_ms(points : Array[Point], h_max : Double) -> Double {
  let threshold = 0.8 * h_max
  let mut s_ss = 0.0
  let mut s_sh = 0.0
  let mut s_hh = 0.0
  let mut s_sm = 0.0
  let mut s_hm = 0.0
  let mut cnt = 0
  for p in points {
    if p.h.abs() >= threshold && p.h != 0.0 {
      let s = if p.h > 0.0 { 1.0 } else { -1.0 }
      s_ss += s * s
      s_sh += s * p.h
      s_hh += p.h * p.h
      s_sm += s * p.m
      s_hm += p.h * p.m
      cnt += 1
    }
  }
  if cnt < 2 {
    return 0.0
  }
  let det = s_ss * s_hh - s_sh * s_sh
  if det == 0.0 {
    return (s_sm / s_ss).abs()
  }
  let ms = (s_sm * s_hh - s_hm * s_sh) / det
  ms.abs()
}

///|
/// Extract hysteresis metrics from a measurement sequence.
/// Mr/Hc: linear interpolation per branch, averaged over both branches.
/// Ms: high-field extrapolation estimate. Area: |∮ m dh| over the raw
/// sequence in [h]*[m] units; with SI units multiply by mu0 for
/// hysteresis energy loss density per cycle.
pub fn metrics(points : Array[Point]) -> Metrics {
  let n = points.length()
  if n == 0 {
    return {
      mr: 0.0,
      hc: 0.0,
      ms: 0.0,
      squareness: 0.0,
      area: 0.0,
      h_max: 0.0,
      m_max: 0.0,
      count: 0,
    }
  }
  let br = branches(points)
  let mr = average_abs(
    interp_m_at_h(br.descending, 0.0),
    interp_m_at_h(br.ascending, 0.0),
  )
  let hc = average_abs(
    interp_h_at_m(br.descending, 0.0),
    interp_h_at_m(br.ascending, 0.0),
  )
  let mut h_max = 0.0
  let mut m_max = 0.0
  for p in points {
    if p.h.abs() > h_max {
      h_max = p.h.abs()
    }
    if p.m.abs() > m_max {
      m_max = p.m.abs()
    }
  }
  let ms = estimate_ms(points, h_max)
  let mut area = 0.0
  for i in 1..<n {
    area += (points[i - 1].m + points[i].m) /
      2.0 *
      (points[i].h - points[i - 1].h)
  }
  area += (points[n - 1].m + points[0].m) /
    2.0 *
    (points[0].h - points[n - 1].h)
  {
    mr,
    hc,
    ms,
    squareness: if ms > 0.0 {
      mr / ms
    } else {
      0.0
    },
    area: area.abs(),
    h_max,
    m_max,
    count: n,
  }
}

///|
/// 1 Oe = 1000/(4*pi) A/m.
pub fn oe_to_am(oe : Double) -> Double {
  oe * 79.57747154594767
}

///|
pub fn am_to_oe(am : Double) -> Double {
  am / 79.57747154594767
}

///|
/// 1 emu/cm^3 = 1000 A/m.
pub fn emu_cm3_to_am(v : Double) -> Double {
  v * 1000.0
}

///|
pub fn am_to_emu_cm3(v : Double) -> Double {
  v / 1000.0
}

///|
/// Vacuum flux density for a field in Oe: 1 Oe <-> 1e-4 T (B = mu0*H).
/// Inside a material, B additionally includes mu0*M.
pub fn oe_to_tesla_vacuum(oe : Double) -> Double {
  oe * 0.0001
}

///|
pub fn gauss_to_tesla(g : Double) -> Double {
  g * 0.0001
}

///|
/// JSON report string. `h_unit` / `m_unit` are labels only.
pub fn report_json(mt : Metrics, h_unit : String, m_unit : String) -> String {
  "{\n" +
  "  \"mr\": \{mt.mr},\n" +
  "  \"hc\": \{mt.hc},\n" +
  "  \"ms_estimate\": \{mt.ms},\n" +
  "  \"squareness_mr_over_ms\": \{mt.squareness},\n" +
  "  \"loop_area\": \{mt.area},\n" +
  "  \"h_max\": \{mt.h_max},\n" +
  "  \"m_max\": \{mt.m_max},\n" +
  "  \"points\": \{mt.count},\n" +
  "  \"h_unit\": \"\{h_unit}\",\n" +
  "  \"m_unit\": \"\{m_unit}\",\n" +
  "  \"area_unit\": \"\{h_unit}*\{m_unit}\"\n" +
  "}"
}

///|
/// CSV report string (header + one data row).
pub fn report_csv(mt : Metrics, h_unit : String, m_unit : String) -> String {
  "mr,hc,ms_estimate,squareness,loop_area,h_max,m_max,points,h_unit,m_unit\n" +
  "\{mt.mr},\{mt.hc},\{mt.ms},\{mt.squareness},\{mt.area}," +
  "\{mt.h_max},\{mt.m_max},\{mt.count},\{h_unit},\{m_unit}\n"
}
