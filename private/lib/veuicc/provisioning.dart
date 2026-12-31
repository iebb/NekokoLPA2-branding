import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'identity.dart';
import 'wire.dart';

Uint8List randomBytes(int count) {
  final random = Random.secure();
  return bytes(List.generate(count, (_) => random.nextInt(256)));
}

/// One authenticated transaction on one logical channel. No ephemeral key or
/// intermediate protocol state is included in exports.
class Provisioning {
  Provisioning(this.identity);
  final LabIdentity identity;
  final challenge = randomBytes(16);
  late final Uint8List transaction;
  late final LabServer peer;
  late final Uint8List _signature1;
  late final LabCertificate _binding;
  late final ECPrivateKey _oneTime;
  late final Uint8List _otpk;
  bool _authenticated = false, _prepared = false;

  Uint8List authenticate(Asn1Node request, Uint8List info) {
    require(!_authenticated);
    final first = request.children.first;
    final host = utf8.decode(first.field(0x83)).toLowerCase();
    peer = host == identity.dp.address ? identity.dp : identity.ds!;
    require(host == peer.address && equal(first.field(0x81), challenge));
    transaction = first.field(0x80);
    require(
      transaction.isNotEmpty &&
          transaction.length <= 16 &&
          first.field(0x84).length == 16,
    );
    require(equal(request.field(4), identity.root.ski));
    final cert = peer.check(
      request.children.lastWhere((n) => n.tag == 0x30).encodedBytes,
      false,
    );
    cert.verify(first.encodedBytes, request.field(0x5f37));
    final signed = tlv(0x30, [
      ...tlv(0x80, transaction),
      ...tlv(0x83, first.field(0x83)),
      ...tlv(0x84, first.field(0x84)),
      ...info,
      ...request.getTag(0xa0).encodedBytes,
    ]);
    _signature1 = identity.sign(signed);
    _authenticated = true;
    return tlv(
      0xbf38,
      tlv(0xa0, [
        ...signed,
        ..._signature1,
        ...identity.card.der,
        ...identity.manufacturer.der,
      ]),
    );
  }

  Uint8List prepare(Asn1Node request) {
    require(_authenticated && !_prepared && !peer.discovery);
    final first = request.children.first;
    require(equal(first.field(0x80), transaction));
    final hash = request.optional(4);
    require(
      (first.field(1).single != 0) == (hash != null) &&
          (hash == null || hash.length == 32),
    );
    _binding = peer.check(request.children.last.encodedBytes, true);
    final signature = request.getTag(0x5f37);
    _binding.verify(
      bytes([...first.encodedBytes, ..._signature1]),
      signature.value,
    );
    final gen = ECKeyGenerator()
      ..init(
        ParametersWithRandom(
          ECKeyGeneratorParameters(_binding.key.parameters!),
          FortunaRandom()..seed(KeyParameter(randomBytes(32))),
        ),
      );
    final pair = gen.generateKeyPair();
    _oneTime = pair.privateKey;
    _otpk = tlv(0x5f49, pair.publicKey.Q!.getEncoded(false));
    final signed = tlv(0x30, [
      ...tlv(0x80, transaction),
      ..._otpk,
      if (hash != null) ...tlv(4, hash),
    ]);
    final sign = identity.sign(bytes([...signed, ...signature.encodedBytes]));
    _prepared = true;
    return tlv(0xbf21, tlv(0xa0, [...signed, ...sign]));
  }

  Uint8List cancel(Asn1Node request) {
    require(_authenticated && equal(request.field(0x80), transaction));
    final signed = tlv(0x30, [
      ...tlv(0x80, transaction),
      ...tlv(0x81, peer.oid),
      ...tlv(0x82, request.field(0x81)),
    ]);
    return tlv(0xbf41, tlv(0xa0, [...signed, ...identity.sign(signed)]));
  }

  /// Verify the entire bound package before publishing a new applet.
  ({Asn1Node metadata, Uint8List profile}) receive(Uint8List data) {
    require(_prepared);
    _prepared = false;
    final package = single(data, 0xbf36).children;
    require(package.length == 4 || package.length == 5);
    final init = package.first;
    require(
      init.tag == 0xbf23 &&
          init.children.length == 5 &&
          init.field(0x82).single == 1 &&
          equal(init.field(0x80), transaction),
    );
    final crt = init.getTag(0xa6);
    final host = crt.field(0x84);
    require(
      crt.field(0x80).single == 0x88 &&
          crt.field(0x81).single == 16 &&
          host.length <= 16,
    );
    final signed = join([
      ...init.children.take(4).map((n) => n.encodedBytes),
      _otpk,
    ]);
    _binding.verify(signed, init.field(0x5f37));
    final public = publicKey(_oneTime.parameters!, init.field(0x5f49));
    final secret = (ECDHBasicAgreement()..init(_oneTime)).calculateAgreement(
      public,
    );
    var bsp = _Bsp.derive(fixed32(secret), host, unhex(identity.eid));
    final config = single(bsp.read(package[1], 0xa0, 0x87), 0xbf24);
    if (config.optional(0xb8) != null) {
      require(equal(config.getTag(0xb8).field(6), peer.oid));
    }
    final metadata = single(bsp.read(package[2], 0xa1, 0x88), 0xbf25);
    if (package.length == 5) {
      final keys = single(bsp.read(package[3], 0xa2, 0x87), 0xbf26).children;
      require(keys.length == 3 && keys.every((k) => k.value.length == 16));
      bsp = _Bsp(keys[0].value, keys[1].value, keys[2].value);
    }
    return (metadata: metadata, profile: bsp.read(package.last, 0xa3, 0x86));
  }
}

/// SGP.22 BSP. Authenticate each encoded segment before decoding its content.
/// The MAC chain and counter advance for metadata-only records too.
class _Bsp {
  _Bsp(this._chain, this._encryption, this._mac);
  Uint8List _chain;
  final Uint8List _encryption, _mac;
  int _counter = 1;

  factory _Bsp.derive(Uint8List secret, Uint8List host, Uint8List eid) {
    final info = [0x88, 16, host.length, ...host, eid.length, ...eid];
    Uint8List block(int counter) =>
        SHA256Digest().process(bytes([...secret, 0, 0, 0, counter, ...info]));
    final first = block(1);
    return _Bsp(
      first.sublist(0, 16),
      first.sublist(16),
      block(2).sublist(0, 16),
    );
  }

  Uint8List read(Asn1Node group, int groupTag, int tag) {
    require(group.tag == groupTag && group.value.isNotEmpty);
    final result = BytesBuilder(copy: false);
    for (final segment in group.children) {
      final raw = segment.encodedBytes;
      require(segment.tag == tag && segment.value.length > 8);
      final cmac = CMac(AESEngine(), 128)..init(KeyParameter(_mac));
      _chain = cmac.process(
        bytes([..._chain, ...raw.sublist(0, raw.length - 8)]),
      );
      require(
        equal(raw.sublist(raw.length - 8), _chain.sublist(0, 8)),
        'BSP authentication failed',
      );
      final body = segment.value.sublist(0, segment.value.length - 8);
      final index = Uint8List(16);
      ByteData.sublistView(index).setUint32(12, _counter++);
      if (tag == 0x88) {
        result.add(body);
        continue;
      }
      require(body.length % 16 == 0);
      final key = KeyParameter(_encryption);
      final iv = (AESEngine()..init(true, key)).process(index);
      final cipher = CBCBlockCipher(AESEngine())
        ..init(false, ParametersWithIV(key, iv));
      final clear = Uint8List(body.length);
      for (var offset = 0; offset < body.length; offset += 16) {
        cipher.processBlock(body, offset, clear, offset);
      }
      var end = clear.length - 1;
      while (end > 0 && clear[end] == 0) {
        end--;
      }
      require(clear[end] == 0x80 && clear.length - end <= 16);
      result.add(Uint8List.sublistView(clear, 0, end));
    }
    return result.takeBytes();
  }
}
