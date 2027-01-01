import TrackerCore

func handText(rate: String, capture: CaptureSettings, note: String = "by hand") -> String {
  let lists = [("excludedApps", capture.excludedApps), ("excludedSites", capture.excludedSites)]
    .filter { !$0.1.isEmpty }
    .map { key, items in "  \(key):\n" + items.map { "    - \($0)\n" }.joined() }
  return handText(rate: rate, note: note) + "capture:\n  windows: \(capture.windows)\n"
    + "  chromeTabs: \(capture.chromeTabs)\n" + lists.joined()
}

func windowsGoOn(version: Int, acceptedAt: Int64) -> CaptureWidening? {
  CaptureWidening(
    version: version, acceptedAt: acceptedAt,
    change: ConfigChange(path: "/capture/windows", before: "false", after: "true"))
}

func siteIsNoLongerExcluded(_ host: String, version: Int, acceptedAt: Int64) -> CaptureWidening? {
  CaptureWidening(
    version: version, acceptedAt: acceptedAt,
    change: ConfigChange(path: "/capture/excludedSites/\(host)", before: host, after: nil))
}
