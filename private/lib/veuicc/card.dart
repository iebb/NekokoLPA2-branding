import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'applets.dart';
import 'identity.dart';
import 'provisioning.dart';
import 'wire.dart';

abstract interface class VirtualCard {
  Future<Uint8List> transmit(Uint8List command);
  Future<void> close();
}

/// One serial, long-lived Dart isolate per connected card. Only APDUs cross
/// the boundary. Never send exceptions containing input bytes to the app log.
class DartCard implements VirtualCard {
  DartCard._();
  final _ready = Completer<SendPort>();
  final _closed = Completer<void>();
  Completer<Uint8List>? _inFlight;
  bool _closing = false;

  static Future<VirtualCard> open(
    String directory,
    String eid,
    String server, {
    required bool create,
  }) async {
    final card = DartCard._();
    final events = ReceivePort();
    events.listen((event) {
      if (event is SendPort) {
        card._ready.complete(event);
      } else if (event is Uint8List) {
        card._inFlight?.complete(event);
        card._inFlight = null;
      } else if (event == null) {
        events.close();
        final error = StateError('vEUICC session unavailable');
        card._closing = true;
        if (!card._ready.isCompleted) card._ready.completeError(error);
        card._inFlight?.completeError(error);
        card._closed.complete();
      }
    });
    try {
      await Isolate.spawn(
        _serve,
        (events.sendPort, directory, eid, server, create),
        onExit: events.sendPort,
        onError: events.sendPort,
        debugName: 'vEUICC',
      );
      await card._ready.future;
      return card;
    } catch (_) {
      events.close();
      throw StateError('Cannot open vEUICC');
    }
  }

  static Future<void> _serve(
    (SendPort, String, String, String, bool) args,
  ) async {
    final (reply, path, eid, server, create) = args;
    final port = ReceivePort();
    RandomAccessFile? lock;
    try {
      lock = File(p.join(path, '.lock')).openSync(mode: FileMode.append);
      lock.lockSync(FileLock.exclusive);
      final id = LabIdentity(path, eid, server);
      final engine = _Engine(Applets(path, id, create: create));
      reply.send(port.sendPort);
      await for (final message in port) {
        if (message == null) break;
        reply.send(engine.exchange(message as Uint8List));
      }
    } catch (_) {
      // The caller receives a generic failure when the isolate exits.
    } finally {
      lock?.closeSync();
      port.close();
    }
  }

  @override
  Future<Uint8List> transmit(Uint8List command) async {
    if (_closing || _inFlight != null) throw StateError('Card not available');
    final response = _inFlight = Completer<Uint8List>();
    (await _ready.future).send(command);
    return response.future;
  }

  @override
  Future<void> close() async {
    if (!_closing) {
      _closing = true;
      (await _ready.future).send(null);
    }
    await _closed.future;
  }
}

class _Engine {
  _Engine(this.memory);
  final Applets memory;
  final _channels = <int, _Channel?>{0: null};
  static final aid = unhex('a0000005591010ffffffff8900000100');

  Uint8List exchange(Uint8List raw) {
    if (raw.length < 4) return bytes([0x67, 0]);
    final channel = raw[0] & 3;
    final ins = raw[1], p1 = raw[2], p2 = raw[3];
    if (ins == 0x70) {
      if (p1 == 0) {
        for (var i = 1; i < 4; i++) {
          if (!_channels.containsKey(i)) {
            _channels[i] = null;
            return bytes([i, 0x90, 0]);
          }
        }
      } else if (p1 == 0x80 && p2 != 0 && _channels.containsKey(p2)) {
        _channels.remove(p2);
        return bytes([0x90, 0]);
      }
      return bytes([0x68, 0x81]);
    }
    if (!_channels.containsKey(channel)) return bytes([0x68, 0x81]);
    if (ins != 0xa4 && ins != 0xe2) return bytes([0x6d, 0]);
    if (raw.length < 6) return bytes([0x67, 0]);
    final start = raw[4] == 0 ? 7 : 5;
    if (raw.length < start) return bytes([0x67, 0]);
    final length = start == 7 ? (raw[5] << 8) | raw[6] : raw[4];
    if (length == 0 ||
        start + length > raw.length ||
        raw.length > start + length + 2) {
      return bytes([0x67, 0]);
    }
    final data = Uint8List.sublistView(raw, start, start + length);
    if (ins == 0xa4) {
      if (p1 != 4 || !equal(data, aid)) return bytes([0x6a, 0x82]);
      _channels[channel] = _Channel(memory);
      return bytes([0x90, 0]);
    }
    final current = _channels[channel];
    if (current == null) return bytes([0x69, 0x99]);
    try {
      final output = current.store(p1, p2, data);
      return bytes([...output, 0x90, 0]);
    } catch (_) {
      _channels[channel] = _Channel(memory);
      return bytes([0x6a, 0x80]);
    }
  }
}

class _Channel {
  _Channel(this.memory);
  final Applets memory;
  LabIdentity get id => memory.id;
  Provisioning? _session;
  final _segment = BytesBuilder(copy: false);
  final _bpp = BytesBuilder(copy: false);
  int _expected = 0, _block = 0;

  Uint8List store(int p1, int p2, Uint8List data) {
    require((p1 == 0x11 || p1 == 0x91) && p2 == _block);
    require(_segment.length + data.length <= 16 * 1024 * 1024);
    _segment.add(data);
    _block = (_block + 1) & 255;
    if (p1 == 0x11) return Uint8List(0);
    _block = 0;
    final packet = _segment.takeBytes();
    if (_expected == 0 &&
        packet.length >= 3 &&
        packet[0] == 0xbf &&
        packet[1] == 0x36) {
      require(_session != null);
      final n = packet[2] < 128 ? 0 : packet[2] & 127;
      require(n <= 4 && packet.length >= 3 + n && packet[2] != 128);
      var size = n == 0 ? packet[2] : 0;
      for (var i = 0; i < n; i++) {
        size = (size << 8) | packet[3 + i];
      }
      _expected = size + 3 + n;
      require(_expected <= 16 * 1024 * 1024);
    }
    if (_expected > 0) {
      _bpp.add(packet);
      require(_bpp.length <= _expected);
      if (_bpp.length < _expected) return Uint8List(0);
      _expected = 0;
      final session = _session!;
      _session = null;
      return memory.install(session, _bpp.takeBytes());
    }
    final request = single(packet);
    switch (request.tag) {
      case 0xbf3e:
        return tlv(0xbf3e, tlv(0x5a, unhex(id.eid)));
      case 0xbf20:
        return _info(false);
      case 0xbf22:
        return _info(true);
      case 0xbf3c:
        return tlv(0xbf3c, [
          if (memory.defaultDp.isNotEmpty)
            ...tlv(0x80, utf8.encode(memory.defaultDp)),
          ...tlv(0x81, utf8.encode(id.ds?.address ?? '')),
        ]);
      case 0xbf2e:
        final session = _session = Provisioning(id);
        return tlv(0xbf2e, tlv(0x80, session.challenge));
      case 0xbf38:
        return _session!.authenticate(request, _info(true));
      case 0xbf21:
        return _session!.prepare(request);
      case 0xbf41:
        final session = _session;
        _session = null;
        return session?.cancel(request) ?? tlv(0xbf41, tlv(0x81, [5]));
      case 0xbf2d:
        return memory.profiles(request);
      case 0xbf28:
      case 0xbf2b:
        return memory.notifications(request);
      case 0xbf29:
      case 0xbf30:
      case 0xbf31:
      case 0xbf32:
      case 0xbf33:
      case 0xbf34:
      case 0xbf3f:
        return tlv(request.tag, tlv(0x80, [memory.manage(request)]));
      default:
        throw const FormatException('Unsupported ES10 command');
    }
  }

  Uint8List _info(bool extended) {
    final roots = {
      hex(id.dp.root.ski),
      if (id.ds != null) hex(id.ds!.root.ski),
    };
    return tlv(extended ? 0xbf22 : 0xbf20, [
      if (extended) ...tlv(0x81, [2, 1, 0]),
      ...tlv(0x82, [2, 5, 0]),
      if (extended) ...[
        ...tlv(0x83, [3, 0, 3]),
        // SGP.22 v2 carries the resource TLVs inside an OCTET STRING.
        ...tlv(0x84, tlv(0x81, integer(memory.count))),
        ...tlv(0x85, [0, 0]), ...tlv(0x88, [0, 0]),
      ],
      ...tlv(0xa9, join(roots.map((v) => tlv(4, unhex(v))))),
      ...tlv(0xaa, tlv(4, id.root.ski)),
      if (extended) ...[
        ...tlv(4, [1, 0, 0]),
        ...tlv(0x0c, []),
      ],
    ]);
  }
}
