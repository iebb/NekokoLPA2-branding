import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'identity.dart';
import 'provisioning.dart';
import 'wire.dart';

typedef Json = Map<String, dynamic>;

/// The file is deliberately readable. Store each SAIP element losslessly,
/// including applets unknown to this LPA. Never execute profile code.
class Applets {
  Applets(String directory, this.id, {required bool create})
    : file = File(p.join(directory, 'applets.json')) {
    if (create) {
      require(!file.existsSync());
      _data = {
        'version': 1,
        'eid': id.eid,
        'nextSequence': 1,
        'defaultDp': '',
        'profiles': <Json>[],
        'notifications': <Json>[],
      };
      _save();
    } else {
      _read();
    }
  }
  final LabIdentity id;
  final File file;
  late Json _data;
  List<Json> get _profiles => (_data['profiles'] as List).cast<Json>();
  List<Json> get _pending => (_data['notifications'] as List).cast<Json>();
  int get count => _profiles.length;
  String get defaultDp => _data['defaultDp'];
  static const maxSize = 64 * 1024 * 1024;
  static const _allowed = {0x91, 0x92, 0x93, 0x94, 0x95, 0xb6, 0xb7, 0x99};

  void _read() {
    require(file.lengthSync() <= maxSize);
    _data = jsonDecode(file.readAsStringSync()) as Json;
    require(
      _data['version'] == 1 &&
          _data['eid'] == id.eid &&
          _data['nextSequence'] is int &&
          _data['defaultDp'] is String,
    );
    final next = _data['nextSequence'] as int;
    // One past the last encodable sequence is a readable, exhausted card.
    require(next > 0 && next <= 0x80000000);
    final seen = <String>{};
    for (final profile in _profiles) {
      final meta = _meta(profile);
      require(
        seen.add(profile['iccid']) &&
            profile['iccid'] == hex(meta.field(0x5a)) &&
            profile['enabled'] is bool &&
            profile['nickname'] is String &&
            unhex(profile['aid']).length == 16,
      );
      _checkElements((profile['elements'] as List).cast<String>(), meta);
    }
    require(_profiles.where((row) => row['enabled']).length <= 1);
    final sequences = <int>{};
    for (final item in _pending) {
      final meta = single(unhex(item['metadata']), 0xbf2f);
      final sequence = meta.getTag(0x80).number;
      require(sequence > 0 && sequence < next && sequences.add(sequence));
      final signed = single(unhex(item['signed']));
      require(signed.tag == 0xbf37 || signed.tag == 0x30);
      final actual = signed.tag == 0xbf37
          ? signed.getTag(0xbf27)
          : signed.getTag(0xbf2f);
      require(
        equal(
          meta.encodedBytes,
          signed.tag == 0xbf37
              ? actual.getTag(0xbf2f).encodedBytes
              : actual.encodedBytes,
        ),
      );
      id.card.verify(actual.encodedBytes, signed.field(0x5f37));
    }
  }

  void _save() {
    final encoded = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(_data),
    );
    require(encoded.length <= maxSize);
    final temp = File('${file.path}.tmp');
    try {
      temp.writeAsBytesSync(encoded, flush: true);
      temp.renameSync(file.path);
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
  }

  void _update(void Function() mutate) {
    try {
      mutate();
      _save();
    } catch (_) {
      _read();
      rethrow;
    }
  }

  Asn1Node _meta(Json row) => single(unhex(row['metadata']), 0xbf25);
  bool _matches(Json row, Asn1Node filter) => switch (filter.tag) {
    0x5a => hex(filter.value) == row['iccid'],
    0x4f => hex(filter.value) == row['aid'],
    0x95 => filter.number == (_meta(row).optional(0x95)?.single ?? 2),
    _ => false,
  };

  Uint8List profiles(Asn1Node request) {
    final search = request.optional(0xa0);
    final tags = request.optional(0x5c);
    final entries = <Uint8List>[];
    for (final row in _profiles) {
      if (search != null && !_matches(row, single(search))) continue;
      final meta = _meta(row);
      final fields = <int, List<int>>{
        0x5a: meta.field(0x5a),
        0x4f: unhex(row['aid']),
        0x9f70: [row['enabled'] ? 1 : 0],
        if (row['nickname'] != '') 0x90: utf8.encode(row['nickname']),
        for (final n in meta.children)
          if (_allowed.contains(n.tag)) n.tag: n.value,
      };
      fields[0x95] ??= [2];
      entries.add(
        tlv(
          0xe3,
          join([
            for (final e in fields.entries)
              if (tags == null ||
                  tags.contains(e.key > 255 ? e.key >> 8 : e.key))
                tlv(e.key, e.value),
          ]),
        ),
      );
    }
    return tlv(0xbf2d, tlv(0xa0, join(entries)));
  }

  // First and last profile elements delimit a complete TCA profile package.
  // The header has decimal BCD, while ES10 uses EF-ICCID nibble order.
  void _checkElements(List<String> elements, Asn1Node meta) {
    require(elements.length >= 2 && elements.length < 65536);
    final header = single(unhex(elements.first), 0xa0);
    require(header.field(0x80).single == 2 || header.field(0x80).single == 3);
    final iccid = meta.field(0x5a);
    require(
      iccid.length == 10 &&
          equal(header.field(0x83), [
            for (final b in iccid) (b >> 4) | ((b & 15) << 4),
          ]),
    );
    for (var i = 1; i < elements.length - 1; i++) {
      final tag = single(unhex(elements[i])).tag;
      require(tag != 0xa0 && tag != 0xaa);
    }
    single(unhex(elements.last), 0xaa);
    utf8.decode(meta.field(0x91));
    utf8.decode(meta.field(0x92));
    for (final pair in _events(meta)) {
      require(
        RegExp(r'^[a-zA-Z0-9.-]{1,253}$').hasMatch(pair.address) &&
            pair.mask != 0,
      );
    }
  }

  Iterable<({int mask, String address})> _events(Asn1Node meta) sync* {
    if (meta.optional(0xb6) == null) return;
    for (final event in meta.getTag(0xb6).children) {
      yield (
        mask: event.field(0x80)[1],
        address: utf8.decode(event.field(0x81)),
      );
    }
  }

  Uint8List _notification(int event, String address, Uint8List iccid) {
    final number = _data['nextSequence'] as int;
    _data['nextSequence'] = number + 1;
    return tlv(0xbf2f, [
      ...tlv(0x80, integer(number)),
      ...tlv(0x81, [7 - event, 0x80 >> event]),
      ...tlv(0x0c, utf8.encode(address)),
      ...tlv(0x5a, iccid),
    ]);
  }

  void _queue(Uint8List metadata, Uint8List signed) {
    _pending.add({'metadata': hex(metadata), 'signed': hex(signed)});
  }

  void _notify(Json row, int operation) {
    final meta = _meta(row);
    for (final event in _events(meta)) {
      if (event.mask & (0x80 >> operation) == 0) continue;
      final data = _notification(operation, event.address, meta.field(0x5a));
      _queue(
        data,
        tlv(0x30, [
          ...data,
          ...id.sign(data),
          ...id.card.der,
          ...id.manufacturer.der,
        ]),
      );
    }
  }

  Uint8List install(Provisioning session, Uint8List bpp) {
    final (:metadata, :profile) = session.receive(bpp);
    final reader = Asn1Reader(profile);
    final elements = <String>[];
    while (reader.hasMore) {
      require(elements.length < 65536);
      elements.add(hex(reader.readNext()!.encodedBytes));
    }
    _checkElements(elements, metadata);
    final iccid = metadata.field(0x5a);
    require(
      !_profiles.any((p) => p['iccid'] == hex(iccid)),
      'Duplicate profile',
    );
    final aid = bytes([...unhex('a0000005591010'), ...randomBytes(9)]);
    late Uint8List result;
    _update(() {
      final notify = _notification(
        0,
        session.peer.address.split(':').first,
        iccid,
      );
      final body = tlv(0xbf27, [
        ...tlv(0x80, session.transaction),
        ...notify,
        ...tlv(6, session.peer.oid),
        ...tlv(0xa2, tlv(0xa0, [...tlv(0x4f, aid), ...tlv(4, [])])),
      ]);
      result = tlv(0xbf37, [...body, ...id.sign(body)]);
      _profiles.add({
        'iccid': hex(iccid),
        'aid': hex(aid),
        'enabled': false,
        'nickname': '',
        'metadata': hex(metadata.encodedBytes),
        'elements': elements,
      });
      _queue(notify, result);
    });
    return result;
  }

  bool _restricted(Json row, int bit) {
    final rules = _meta(row).optional(0x99);
    return rules != null && rules.length > 1 && rules[1] & bit != 0;
  }

  int manage(Asn1Node request) {
    final tag = request.tag;
    if (tag == 0xbf3f) {
      final address = utf8.decode(request.field(0x80));
      require(
        address.isEmpty || RegExp(r'^[a-zA-Z0-9.-]{1,253}$').hasMatch(address),
      );
      _update(() => _data['defaultDp'] = address);
      return 0;
    }
    if (tag == 0xbf30) {
      final seq = request.getTag(0x80).number;
      final entry = _pending
          .where((n) => single(unhex(n['metadata'])).getTag(0x80).number == seq)
          .singleOrNull;
      if (entry == null) return 1;
      _update(() => _pending.remove(entry));
      return 0;
    }
    if (tag == 0xbf34) {
      final flags = request.field(0x82)[1];
      _update(() {
        for (final row in _profiles.toList()) {
          final bit = switch (_meta(row).optional(0x95)?.single ?? 2) {
            0 => 64,
            1 => 8,
            _ => 128,
          };
          if (flags & bit != 0) {
            _notify(row, 3);
            _profiles.remove(row);
          }
        }
        if (flags & 32 != 0) _data['defaultDp'] = '';
      });
      return 0;
    }
    final identifier = request.children.first;
    final row = _profiles
        .where(
          (p) => _matches(
            p,
            identifier.tag == 0xa0 ? identifier.children.single : identifier,
          ),
        )
        .singleOrNull;
    if (row == null) return 1;
    if (tag == 0xbf29) {
      final name = utf8.decode(request.field(0x90));
      if (name.runes.length > 64) return 127;
      _update(() => row['nickname'] = name);
    } else if (tag == 0xbf33) {
      if (row['enabled']) return 2;
      if (_restricted(row, 0x20)) return 3;
      _update(() {
        _notify(row, 3);
        _profiles.remove(row);
      });
    } else {
      final enable = tag == 0xbf31;
      if (row['enabled'] == enable) return 2;
      final active = _profiles.where((p) => p['enabled']).singleOrNull;
      if (active != null && _restricted(active, 0x40)) return 3;
      _update(() {
        if (active != null) {
          active['enabled'] = false;
          _notify(active, 2);
        }
        if (enable) {
          row['enabled'] = true;
          _notify(row, 1);
        }
      });
    }
    return 0;
  }

  Uint8List notifications(Asn1Node request) {
    final list = request.tag == 0xbf28;
    final filter = request.children.firstOrNull;
    final search = filter?.tag == 0xa0 ? filter!.children.single : filter;
    final entries = <Uint8List>[];
    for (final item in _pending) {
      final raw = unhex(item['metadata']);
      final meta = single(raw);
      if (search?.tag == 0x80 && meta.getTag(0x80).number != search!.number) {
        continue;
      }
      if (search?.tag == 0x81 && meta.field(0x81)[1] & search!.value[1] == 0) {
        continue;
      }
      entries.add(list ? raw : unhex(item['signed']));
    }
    return tlv(request.tag, tlv(0xa0, join(entries)));
  }
}
