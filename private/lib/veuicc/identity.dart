import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';

import 'wire.dart';

BigInt _big(Uint8List value) => BigInt.parse(hex(value), radix: 16);
Uint8List fixed32(BigInt n) => unhex(n.toRadixString(16).padLeft(64, '0'));

ECPublicKey publicKey(ECDomainParameters domain, Uint8List encoded) {
  require(encoded.length == 65 && encoded.first == 4);
  final curve = domain.curve;
  final point = curve.decodePoint(encoded)!;
  final x = point.x!, y = point.y!;
  require(
    !point.isInfinity &&
        equal(point.getEncoded(false), encoded) &&
        y.square() == x.square() * x + curve.a! * x + curve.b!,
  );
  return ECPublicKey(point, domain);
}

DateTime _time(Asn1Node n) {
  var stamp = ascii.decode(n.value);
  if (n.tag == 0x17 && stamp.length == 13) {
    stamp = (int.parse(stamp.substring(0, 2)) >= 50 ? '19' : '20') + stamp;
  } else {
    require(n.tag == 0x18);
  }
  require(stamp.length == 15 && stamp.endsWith('Z'));
  return DateTime.parse('${stamp.substring(0, 8)}T${stamp.substring(8)}');
}

/// SGP.26 lab chains use named 256-bit curves and ECDSA/SHA-256 signatures.
/// Trust is local to the imported card, never shared with HTTP or the OS.
class LabCertificate {
  LabCertificate(this.der) {
    final cert = single(der, 0x30).children;
    require(cert.length == 3);
    final tbs = cert[0].children;
    _signed = cert.first.encodedBytes;
    require(
      tbs.first.tag == 0xa0 &&
          hex(cert[1].field(6)) == '2a8648ce3d040302' &&
          equal(tbs[2].encodedBytes, cert[1].encodedBytes),
    );
    final validity = tbs[4].children;
    final now = DateTime.now().toUtc();
    require(
      !now.isBefore(_time(validity.first)) &&
          !now.isAfter(_time(validity.last)),
      'Certificate outside validity',
    );
    _subject = tbs[5];
    _issuer = tbs[3];
    final spki = tbs[6].children;
    final alg = spki.first.children;
    require(
      hex(alg.first.value) == '2a8648ce3d0201' && spki.last.value.first == 0,
    );
    final curve = switch (hex(alg.last.value)) {
      '2a8648ce3d030107' => 'prime256v1',
      '2b2403030208010107' => 'brainpoolp256r1',
      _ => throw const FormatException('Unsupported certificate curve'),
    };
    key = publicKey(ECDomainParameters(curve), spki.last.value.sublist(1));
    final signature = cert[2].value;
    require(signature.first == 0);
    final pair = single(signature.sublist(1), 0x30).children;
    _signature = ECSignature(_big(pair.first.value), _big(pair.last.value));
    for (final ext
        in tbs.singleWhere((n) => n.tag == 0xa3).children.single.children) {
      final name = hex(ext.field(6));
      require(!_extensions.containsKey(name));
      if (ext.optional(1) != null) {
        require(
          const {
            '551d0f',
            '551d13',
            '551d20',
            '551d11',
            '551d1e',
            '551d0e',
            '551d23',
          }.contains(name),
        );
      }
      _extensions[name] = single(ext.field(4));
    }
  }

  final Uint8List der;
  late final Asn1Node _subject, _issuer;
  late final Uint8List _signed;
  late final ECSignature _signature;
  late final ECPublicKey key;
  final _extensions = <String, Asn1Node>{};
  Uint8List get ski => _extensions['551d0e']!.value;
  Uint8List get serviceOid => _extensions['551d11']!.field(0x88);
  String get eid {
    final serial = _subject.children
        .expand((r) => r.children)
        .singleWhere((attr) => hex(attr.field(6)) == '550405');
    return ascii.decode(serial.children.last.value);
  }

  bool _verify(Uint8List message, ECSignature sig) {
    final verifier = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter<ECPublicKey>(key));
    return verifier.verifySignature(message, sig);
  }

  void verify(Uint8List message, Uint8List signature) {
    require(
      signature.length == 64 &&
          _verify(
            message,
            ECSignature(
              _big(signature.sublist(0, 32)),
              _big(signature.sublist(32)),
            ),
          ),
      'Server signature invalid',
    );
  }

  void check(
    LabCertificate issuer, {
    int? role,
    bool ca = false,
    int depth = 0,
  }) {
    final limits = issuer._extensions['551d1e'];
    if (limits != null) {
      // SGP.26 EUM certificates constrain the organisation and EID prefix.
      require(role == 1 && limits.children.single.tag == 0xa0);
      final permitted = limits.children.single.children;
      require(
        permitted.any((subtree) {
          final name = subtree.children.single;
          require(name.tag == 0xa4);
          final terms = name.children.single.children;
          return terms.isNotEmpty &&
              terms.every((rdn) {
                final attr = rdn.children.single;
                final oid = hex(attr.field(6));
                final text = attr.children.last.value;
                if (oid == '550405') {
                  return text.isNotEmpty && eid.startsWith(ascii.decode(text));
                }
                return _subject.children.any(
                  (entry) => equal(entry.encodedBytes, rdn.encodedBytes),
                );
              });
        }),
      );
    }
    final aki = _extensions['551d23']?.optional(0x80);
    require(
      equal(_issuer.encodedBytes, issuer._subject.encodedBytes) &&
          (aki == null || equal(aki, issuer.ski)) &&
          issuer._verify(_signed, _signature),
      'Certificate issuer mismatch',
    );
    final constraints = _extensions['551d13'];
    final isCa = constraints?.optional(1)?.single == 255;
    final usage = _extensions['551d0f']!.value;
    require(isCa == ca && usage.length >= 2 && usage[1] & (ca ? 4 : 128) != 0);
    if (ca && constraints!.optional(2) != null) {
      require(constraints.getTag(2).number >= depth);
    }
    if (role != null) {
      final policy = unhex('678112010201');
      require(
        _extensions['551d20']!.children.any(
          (n) => equal(n.field(6), [...policy, role]),
        ),
        'Certificate role mismatch',
      );
    }
  }
}

class LabServer {
  LabServer(
    this.address,
    this.root,
    this.issuer,
    this.auth,
    this.binding,
    this.oid,
    this.discovery,
  ) {
    if (auth != null) check(auth!.der, false);
    if (binding != null) check(binding!.der, true);
  }
  final String address;
  final LabCertificate root, issuer;
  final LabCertificate? auth, binding;
  final Uint8List oid;
  final bool discovery;

  LabCertificate check(Uint8List der, bool forBinding) {
    require(!forBinding || !discovery);
    final pin = forBinding ? binding : auth;
    if (pin != null) {
      require(equal(der, pin.der), 'Unexpected server certificate');
    }
    final cert = pin ?? LabCertificate(der);
    cert.check(
      issuer,
      role: discovery
          ? 7
          : forBinding
          ? 5
          : 4,
    );
    require(equal(cert.serviceOid, oid), 'Server OID mismatch');
    return cert;
  }
}

class LabIdentity {
  LabIdentity(String directory, this.eid, String address) {
    File file(String name) => File(p.join(directory, name));
    LabCertificate cert(String name) =>
        LabCertificate(file(name).readAsBytesSync());
    LabCertificate chain(LabCertificate root, List<String> issuers) {
      final names = issuers.where((name) => file(name).existsSync()).toList();
      root.check(root, role: 0, ca: true, depth: names.length);
      var issuer = root;
      for (var i = 0; i < names.length; i++) {
        final next = cert(names[i]);
        next.check(
          issuer,
          role: names[i] == 'eum.der' ? 2 : null,
          ca: true,
          depth: names.length - i - 1,
        );
        issuer = next;
      }
      return issuer;
    }

    root = cert('ci.der');
    manufacturer = chain(root, ['ci-subca.der', 'eum.der', 'eum-subca.der']);
    card = cert('euicc.der');
    card.check(manufacturer, role: 1);
    require(card.eid == eid, 'EID mismatch');
    final pem = file('euicc-key.pem').readAsStringSync();
    final m = RegExp(
      r'-----BEGIN (EC PRIVATE KEY|PRIVATE KEY)-----\s*([A-Za-z0-9+/=\s]+)-----END \1-----',
    ).allMatches(pem).single;
    var key = single(base64Decode(m[2]!.replaceAll(RegExp(r'\s'), '')), 0x30);
    if (m[1] == 'PRIVATE KEY') key = single(key.field(4), 0x30);
    final d = _big(key.field(4));
    final domain = card.key.parameters!;
    require(
      d > BigInt.zero && d < domain.n && (domain.G * d) == card.key.Q,
      'Signing key mismatch',
    );
    _private = ECPrivateKey(d, domain);
    LabServer peer(String prefix, String host, bool ds) {
      final ca = ds ? 'ds-ci.der' : 'server-ci.der';
      final anchor = file(ca).existsSync() ? cert(ca) : root;
      final issuer = chain(anchor, [
        '$prefix-ci-subca.der',
        '$prefix-subca.der',
      ]);
      final byOid = file('$prefix-oid.der');
      final auth = byOid.existsSync() ? null : cert('${prefix}auth.der');
      final binding = ds || auth == null ? null : cert('dppb.der');
      final oid = auth?.serviceOid ?? single(byOid.readAsBytesSync(), 6).value;
      require(oid.isNotEmpty);
      return LabServer(
        host.toLowerCase(),
        anchor,
        issuer,
        auth,
        binding,
        oid,
        ds,
      );
    }

    dp = peer('dp', address, false);
    if (file('ds-address').existsSync()) {
      ds = peer('ds', file('ds-address').readAsStringSync().trim(), true);
    }
  }

  final String eid;
  late final LabCertificate root, manufacturer, card;
  late final ECPrivateKey _private;
  late final LabServer dp;
  LabServer? ds;

  Uint8List sign(Uint8List message) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_private));
    final sig = signer.generateSignature(message) as ECSignature;
    return tlv(0x5f37, [...fixed32(sig.r), ...fixed32(sig.s)]);
  }
}
