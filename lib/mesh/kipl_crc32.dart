// kipl_crc32.dart - Lumflux Swift 1.1.0 (V0.6.0): table CRC-32, the zlib / esp_rom_crc32_le one.
//
// Reflected polynomial 0xEDB88320, initial value 0xFFFFFFFF, final XOR 0xFFFFFFFF.
// Check value: kiplCrc32('123456789'.codeUnits) == 0xCBF43926.
// The firmware uses it for the layout hash (C-9.2), the MAP CRC (C-8.2) and the program CRC (C-5.4).

/// The 256-entry lookup table, built once on first use.
final List<int> _crcTable = _buildTable();

List<int> _buildTable() {
  final table = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
    }
    table[n] = c;
  }
  return table;
}

/// CRC-32 (zlib) of [bytes]. Each element is used as one byte (only its low 8 bits count).
///
/// [previous] continues an earlier result, exactly as zlib's `crc32(previous, buf, len)`:
/// `kiplCrc32(b, kiplCrc32(a)) == kiplCrc32(a + b)`.
int kiplCrc32(Iterable<int> bytes, [int previous = 0]) {
  var crc = (previous ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// A CRC-32 as the firmware prints it: 8 upper-case hex digits, e.g. "AA64A237".
String kiplCrcHex(int crc) => (crc & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0');
