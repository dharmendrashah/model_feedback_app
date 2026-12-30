import 'dart:typed_data';

final _table = () {
  final t = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (c >> 1) ^ 0x82F63B78 : c >> 1;
    }
    t[i] = c;
  }
  return t;
}();

/// CRC32C (Castagnoli) of [data], as 8 lower-case hex digits.
String crc32cHex(Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _table[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return ((c ^ 0xFFFFFFFF) & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}
