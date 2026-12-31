import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:nlpa2/adapter/composite_adapter.dart';
import 'package:nlpa2/adapter/euicc_adapter.dart';
import 'package:nlpa2/utils/foreground_card_session.dart';

import 'card.dart';
import 'store.dart';

class VEuiccAdapter extends BaseAdapter {
  VEuiccAdapter(this.store) : super(Logger('VEuiccAdapter'));

  final VirtualCardStore store;
  final _state = StreamController<EuiccPortState>.broadcast();
  VirtualCard? _card;
  final _sessions = <_Session>{};

  @override
  Stream<EuiccPortState> get stateStream => _state.stream;

  @override
  bool get requiresRefresh => false;

  @override
  String? get lastAtr => null;

  @override
  Future<List<Reader>> listReaders({bool force = false}) async => [
    for (final card in await store.cards())
      Reader(
        id: card.readerId,
        name: 'vEUICC · ${card.label}',
        eid: card.eid,
        source: this,
      ),
  ];

  @override
  Future<void> connect(Reader reader) => runExclusive(() async {
    if (!identical(reader.source, this)) throw ArgumentError('Invalid reader');
    await disconnect();
    final info = (await store.cards()).singleWhere(
      (c) => c.readerId == reader.id,
    );
    _card = await store.open(info);
    currentEid = info.eid;
    updateConnectedReader(reader);
    _state.add(EuiccPortState.open);
  });

  @override
  Future<void> disconnect() => runExclusive(() async {
    final card = _card;
    _card = null;
    _sessions.clear();
    currentEid = null;
    updateConnectedReader(null);
    if (card != null) {
      try {
        await card.close();
      } finally {
        _state.add(EuiccPortState.closed);
      }
    }
  });

  @override
  Future<Channel> openChannel({List<String>? aids}) => runExclusive(() async {
    if (_card == null) throw StateError('vEUICC is disconnected');
    final channel = await openLogicalChannel(aids: aids, skipCleanup: true);
    final session = _Session(this, channel);
    _sessions.add(session);
    return session;
  });

  Future<Uint8List> exportCard(CardInfo card) =>
      _offline(card, () => store.export(card), restore: true);

  Future<void> removeCard(CardInfo card) =>
      _offline(card, () => store.delete(card), restore: false);

  // A download retains its channel while waiting for SM-DP+ or user consent,
  // even when neither adapter currently has an APDU in flight.
  Future<T> _offline<T>(
    CardInfo card,
    Future<T> Function() operation, {
    required bool restore,
  }) {
    final composite = CompositeAdapter();
    return composite.runExclusiveNow(
      () => runExclusiveNow(() async {
        final owner = composite.connectedReader?.id == card.readerId
            ? composite
            : this;
        final reader = owner.connectedReader;
        if (reader == null || reader.id != card.readerId) return operation();
        if (_sessions.isNotEmpty || ForegroundCardSession.isOpen) {
          throw const ReaderBusyException();
        }
        await owner.disconnect();
        try {
          return await operation();
        } finally {
          if (restore) await owner.connect(reader);
        }
      }),
    );
  }

  @override
  Future<Uint8List> sendRawApdu(Uint8List apdu) => runExclusive(() async {
    final card = _card;
    if (card == null) throw StateError('vEUICC is disconnected');
    try {
      return await card.transmit(apdu);
    } catch (_) {
      await disconnect();
      rethrow;
    }
  });

  @override
  Future<void> resetAfterProfileSwitch() => runExclusive(reconnect);
}

/// Keep the session bound to this connection. In particular, closing a stale
/// channel must never close a channel with the same number on a different card.
class _Session implements Channel {
  _Session(this.adapter, this._delegate);

  @override
  final VEuiccAdapter adapter;
  final Channel _delegate;
  @override
  String? get aid => _delegate.aid;
  @override
  int get channelNumber => _delegate.channelNumber;

  @override
  Future<Uint8List> transmit(
    int cla,
    int ins,
    int p1,
    int p2, [
    Uint8List? data,
    int? le,
  ]) => adapter.runExclusive(() async {
    if (!adapter._sessions.contains(this)) {
      throw StateError('Closed vEUICC channel');
    }
    return _delegate.transmit(cla, ins, p1, p2, data, le);
  });

  @override
  Future<void> close() => adapter.runExclusive(() async {
    if (adapter._sessions.remove(this)) await _delegate.close();
  });
}
