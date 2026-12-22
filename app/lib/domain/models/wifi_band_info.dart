/// Wi-Fi / LAN link band and throughput information for desktop diagnostics.
class WifiBandInfo {
  final int frequencyMhz;
  final String band;
  final bool is5Ghz;
  final bool supports5Ghz;
  final int linkSpeedMbps;

  const WifiBandInfo({
    required this.frequencyMhz,
    required this.band,
    required this.is5Ghz,
    this.supports5Ghz = false,
    this.linkSpeedMbps = -1,
  });
}
