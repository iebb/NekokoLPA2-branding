import 'dart:typed_data';

import 'package:asn1_codegen/runtime.dart';
import 'package:nlpa2/utils/hex_utils.dart';

export 'package:asn1_codegen/runtime.dart' show Asn1Node, Asn1Reader;

Uint8List bytes(List<int> input) => Uint8List.fromList(input);
String hex(Uint8List input) => HexUtils.bytesToHex(input);
Uint8List unhex(String input) => HexUtils.hexToBytes(input);
Uint8List tlv(int tag, List<int> value) => asn1EncodeRaw(tag, bytes(value));
Uint8List join(Iterable<List<int>> items) {
  final b = BytesBuilder(copy: false);
  items.forEach(b.add);
  return b.takeBytes();
}

void require(bool valid, [String problem = 'Invalid card data']) {
  if (!valid) throw FormatException(problem);
}

bool equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

Asn1Node single(Uint8List data, [int? expected]) {
  final r = Asn1Reader(data);
  final node = r.readNext();
  if (node == null || r.hasMore || (expected != null && node.tag != expected)) {
    throw const FormatException('Unexpected data object');
  }
  return node;
}

extension Fields on Asn1Node {
  Asn1Node getTag(int tag) => children.singleWhere((n) => n.tag == tag);
  Uint8List field(int tag) => getTag(tag).value;
  Uint8List? optional(int tag) =>
      children.where((n) => n.tag == tag).singleOrNull?.value;
  int get number {
    require(value.isNotEmpty && value.length <= 4);
    return value.fold(0, (v, x) => (v << 8) | x);
  }
}

Uint8List integer(int n) {
  require(n >= 0 && n <= 0x7fffffff);
  final raw = <int>[n & 255];
  while (n >= 128) {
    n >>= 8;
    raw.insert(0, n & 255);
  }
  return bytes(raw);
}
