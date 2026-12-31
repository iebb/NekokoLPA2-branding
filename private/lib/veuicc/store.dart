import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' as zip;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'card.dart';

typedef OpenCard =
    Future<VirtualCard> Function(
      String directory,
      String eid,
      String address, {
      required bool create,
    });

class CardInfo {
  const CardInfo(this.id, this.label, this.eid, this.server);
  final String id;
  final String label;
  final String eid;
  final String server;
  String get readerId => 'veuicc:$id';

  static bool validServer(String value) {
    final match = RegExp(
      r'^([a-zA-Z0-9.-]+)(?::([0-9]{1,5}))?$',
    ).firstMatch(value);
    if (match == null || value.length > 259) return false;
    final port = int.parse(match[2] ?? '443');
    return port > 0 &&
        port <= 65535 &&
        match[1]!
            .split('.')
            .every(
              (s) =>
                  s.isNotEmpty &&
                  s.length <= 63 &&
                  !s.startsWith('-') &&
                  !s.endsWith('-'),
            );
  }

  bool get valid =>
      label.trim().isNotEmpty &&
      label.length <= 64 &&
      !RegExp(r'[\x00-\x1f]').hasMatch(label) &&
      RegExp(r'^[0-9]{32}$').hasMatch(eid) &&
      validServer(server);

  factory CardInfo.read(String id, List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final value = CardInfo(
      id,
      json['label'] as String,
      json['eid'] as String,
      json['server'] as String,
    );
    if (!value.valid) throw const FormatException();
    return value;
  }

  String encode() => jsonEncode({'label': label, 'eid': eid, 'server': server});
}

/// Only known, flat Vesta files can enter a card directory. No archive path
/// is ever used as a disk path. The optional database is a disconnected export.
class CardFiles {
  CardFiles._(this.files);
  final Map<String, Uint8List> files;
  static const key = 'euicc-key.pem';
  static const manifest = 'card.json';
  static const database = 'applets.json';
  static const requiredNames = {'ci.der', 'eum.der', 'euicc.der', key};
  static const allowed = {
    ...requiredNames,
    'dpauth.der',
    'dppb.der',
    'dp-oid.der',
    'server-ci.der',
    'ds-ci.der',
    'ds-address',
    'dsauth.der',
    'ds-oid.der',
    'dp-subca.der',
    'ds-subca.der',
    'dp-ci-subca.der',
    'ds-ci-subca.der',
    'ci-subca.der',
    'eum-subca.der',
    manifest,
    database,
  };
  static const maxBytes = 64 * 1024 * 1024;
  static int limit(String name) => name == database ? maxBytes : 128 * 1024;
  CardInfo? get defaults =>
      files.containsKey(manifest) ? CardInfo.read('', files[manifest]!) : null;

  static void _check(bool ok) {
    if (!ok) throw const FormatException('Invalid virtual card files');
  }

  static Future<CardFiles> parse(Map<String, Uint8List> selection) async {
    final files = <String, Uint8List>{};
    void add(String name, Uint8List data) {
      _check(
        allowed.contains(name) &&
            !files.containsKey(name) &&
            data.isNotEmpty &&
            data.length <= limit(name),
      );
      files[name] = data;
    }

    if (selection.length == 1 &&
        selection.keys.single.toLowerCase().endsWith('.zip')) {
      final input = selection.values.single;
      _check(input.length <= maxBytes + 1024 * 1024);
      final directory = zip.ZipDirectory()..read(zip.InputMemoryStream(input));
      _check(directory.fileHeaders.length <= 48);
      String? parent;
      for (final header in directory.fileHeaders) {
        final path = header.filename;
        if (path.endsWith('/') ||
            path.startsWith('__MACOSX/') ||
            path.endsWith('.DS_Store')) {
          continue;
        }
        final name = p.posix.basename(path);
        if (name == 'applets.redb') throw const LegacyCardFormat();
        parent ??= p.posix.dirname(path);
        _check(parent == p.posix.dirname(path));
        _check(
          !path.contains('\\') &&
              !p.posix.isAbsolute(path) &&
              !path.split('/').contains('..') &&
              allowed.contains(name) &&
              !files.containsKey(name) &&
              (header.generalPurposeBitFlag & 1) == 0 &&
              header.uncompressedSize <= limit(name) &&
              (header.compressionMethod == 0 || header.compressionMethod == 8),
        );
        final bytes = header.file!.getRawContent();
        final result = BytesBuilder(copy: false);
        if (header.compressionMethod == 0) {
          result.add(bytes);
        } else {
          final stream = Stream<List<int>>.value(bytes);
          await for (final chunk in ZLibDecoder(raw: true).bind(stream)) {
            _check(result.length + chunk.length <= header.uncompressedSize);
            result.add(chunk);
          }
        }
        final data = result.takeBytes();
        _check(
          data.length == header.uncompressedSize &&
              zip.getCrc32(data) == header.crc32,
        );
        add(name, data);
      }
    } else {
      selection.forEach(add);
    }
    final names = files.keys.toSet();
    _check(names.containsAll(requiredNames));
    final byOid = names.contains('dp-oid.der');
    _check(
      names.contains('dpauth.der') != byOid &&
          names.contains('dppb.der') != byOid,
    );
    final discovery = names.contains('ds-address');
    _check(
      discovery ==
          (names.contains('dsauth.der') || names.contains('ds-oid.der')),
    );
    _check(!names.contains('dsauth.der') || !names.contains('ds-oid.der'));
    return CardFiles._(Map.unmodifiable(files));
  }
}

class VirtualCardStore {
  VirtualCardStore({this.directory, this.openCard = DartCard.open});
  final Directory? directory;
  final OpenCard openCard;
  static final _id = RegExp(r'^[0-9a-f]{32}$');

  Future<Directory> get root async {
    if (directory != null) return directory!;
    final support = await getApplicationSupportDirectory();
    final base = Platform.isAndroid
        ? p.join(support.parent.path, 'no_backup')
        : support.path;
    return Directory(p.join(base, 'vEUICC'));
  }

  Future<Directory> folder(CardInfo card) async {
    if (!_id.hasMatch(card.id)) throw const FormatException();
    return Directory(p.join((await root).path, card.id));
  }

  Future<List<CardInfo>> cards() async {
    final base = await root;
    if (!await base.exists()) return [];
    final cards = <CardInfo>[];
    await for (final dir in base.list(followLinks: false)) {
      final id = p.basename(dir.path);
      if (dir is! Directory || !_id.hasMatch(id)) continue;
      try {
        final file = File(p.join(dir.path, CardFiles.manifest));
        if (await file.length() <= CardFiles.limit(CardFiles.manifest)) {
          cards.add(CardInfo.read(id, await file.readAsBytes()));
        }
      } catch (_) {
        // A damaged card must not hide other readers.
      }
    }
    return cards..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<VirtualCard> open(CardInfo card) async =>
      openCard((await folder(card)).path, card.eid, card.server, create: false);

  Future<CardInfo> add(
    String label,
    String eid,
    String server,
    CardFiles input,
  ) async {
    final rng = Random.secure();
    final id = List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final card = CardInfo(id, label.trim(), eid.trim(), server.trim());
    if (!card.valid) throw const FormatException();
    final base = await (await root).create(recursive: true);
    final staging = await base.createTemp('.import-');
    try {
      for (final entry in input.files.entries) {
        if (entry.key == CardFiles.manifest) continue;
        await File(
          p.join(staging.path, entry.key),
        ).writeAsBytes(entry.value, flush: true);
      }
      final socket = await openCard(
        staging.path,
        card.eid,
        card.server,
        create: !input.files.containsKey(CardFiles.database),
      );
      await socket.close();
      await File(
        p.join(staging.path, CardFiles.manifest),
      ).writeAsString(card.encode(), flush: true);
      await staging.rename((await folder(card)).path);
      return card;
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  Future<String> signingKey(CardInfo card) async {
    final file = File(p.join((await folder(card)).path, CardFiles.key));
    if (await file.length() > CardFiles.limit(CardFiles.key)) {
      throw const FormatException();
    }
    return file.readAsString();
  }

  Future<void> delete(CardInfo card) async =>
      (await folder(card)).delete(recursive: true);

  Future<Uint8List> export(CardInfo card) async {
    final path = (await folder(card)).path;
    return Isolate.run(() => _pack(path));
  }

  static Uint8List _pack(String path) {
    final archive = zip.Archive();
    for (final name in CardFiles.allowed) {
      final file = File(p.join(path, name));
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        if (CardFiles.requiredNames.contains(name) ||
            name == CardFiles.database ||
            name == CardFiles.manifest) {
          throw const FormatException();
        }
        continue;
      }
      if (file.lengthSync() > CardFiles.limit(name)) {
        throw const FormatException();
      }
      archive.addFile(zip.ArchiveFile.bytes(name, file.readAsBytesSync()));
    }
    return zip.ZipEncoder().encodeBytes(archive);
  }
}

class LegacyCardFormat extends FormatException {
  const LegacyCardFormat() : super("Incompatible redb archive");
}
