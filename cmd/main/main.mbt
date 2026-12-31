///|
/// Demo: generate a synthetic hysteresis loop (known ground truth
/// Ms = 800 emu/cm3, Hc = 120 Oe), serialize it as VSM-style text,
/// parse it back with MagLoop and print the extracted metrics.
/// Run with `moon run cmd/main` from the project root.
fn main {
  let ms = 800.0
  let hc = 120.0
  let w = 60.0
  let h_max = 2000.0
  let step = 10.0
  let mut text = "VSM export (synthetic demo data)\nField (Oe), Moment (emu/cm3)\n"
  let mut h = h_max
  while h >= -h_max {
    text += "\{h}, \{ms * @math.tanh((h + hc) / w)}\n"
    h -= step
  }
  h = -h_max + step
  while h <= h_max {
    text += "\{h}, \{ms * @math.tanh((h - hc) / w)}\n"
    h += step
  }
  let points = @magloop.parse(text)
  let mt = @magloop.metrics(points)
  println(
    "MagLoop demo: synthetic loop, ground truth Ms=800 emu/cm3, Hc=120 Oe",
  )
  println("Mr (remanence)        = \{mt.mr} emu/cm3")
  println("Hc (coercivity)       = \{mt.hc} Oe")
  println("Ms (estimate)         = \{mt.ms} emu/cm3")
  println("Squareness Mr/Ms      = \{mt.squareness}")
  println("Loop area             = \{mt.area} Oe*emu/cm3")
  println("Hc in SI              = \{@magloop.oe_to_am(mt.hc)} A/m")
  println("")
  println(@magloop.report_json(mt, "Oe", "emu/cm3"))
}
