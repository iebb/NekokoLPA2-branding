import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nlpa2/config.dart';
import 'package:nlpa2/l10n/app_localizations.dart';
import 'package:nlpa2/plugins/plugin_manager.dart';
import 'package:nlpa2/plugins/veuicc_plugin.dart';
import 'package:nlpa2/veuicc/adapter.dart';
import 'package:nlpa2/veuicc/card.dart';
import 'package:nlpa2/veuicc/settings.dart';
import 'package:nlpa2/veuicc/store.dart';
import 'package:path/path.dart' as p;

const _eid = '89049032123451234512345678901235';
const _server = 'localhost:18443';
Uint8List _bytes(String text) => Uint8List.fromList(text.codeUnits);
Map<String, Uint8List> _input() => {
  for (final name in [...CardFiles.requiredNames, 'dpauth.der', 'dppb.der'])
    name: _bytes('fixture-$name'),
};

class _MockCard implements VirtualCard {
  bool closed = false;
  @override
  Future<Uint8List> transmit(Uint8List command) async {
    if (closed) throw StateError('closed');
    return Uint8List.fromList([...command, 0x90, 0]);
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

Future<VirtualCard> _open(
  String path,
  String eid,
  String server, {
  required bool create,
}) async {
  final db = File(p.join(path, CardFiles.database));
  if (create) await db.writeAsString('applet data');
  if (!await db.exists()) throw const FormatException();
  return _MockCard();
}

class _WidgetStore extends VirtualCardStore {
  static const card = CardInfo(
    '00000000000000000000000000000001',
    'Test card',
    _eid,
    _server,
  );
  int reads = 0;
  @override
  Future<List<CardInfo>> cards() async => [card];
  @override
  Future<Directory> folder(CardInfo card) async => Directory('test-card');
  @override
  Future<String> signingKey(CardInfo card) async {
    reads++;
    return 'fixture-euicc-key.pem';
  }
}

void main() {
  late Directory dir;
  late VirtualCardStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ve-test-');
    store = VirtualCardStore(directory: dir, openCard: _open);
  });
  tearDown(() async => dir.delete(recursive: true));

  test('only Pro variants can offer the settings page or adapter', () {
    for (final variant in [
      '',
      'lite',
      'esim9',
      'open',
      'community',
      'community-rooted',
      'multi',
      'sekiu',
      'qitta',
    ]) {
      expect(
        VEuiccPlugin.available(variant, lite: false),
        isFalse,
        reason: variant,
      );
    }
    for (final variant in ['std', 'privileged', 'store']) {
      expect(VEuiccPlugin.available(variant, lite: false), isTrue);
      expect(VEuiccPlugin.available(variant, lite: true), isFalse);
    }
    final plugin = VEuiccPlugin();
    expect(plugin.appTab, isNull);
    expect(plugin.routes, isEmpty);
    expect(plugin.bleReaderKinds, isEmpty);
  });

  testWidgets(
    'assembled registry exposes a single settings link and reader only for Pro',
    (tester) async {
      const variant = String.fromEnvironment('APP_VARIANT');
      const pro =
          !kIsLite &&
          (variant == 'std' || variant == 'store' || variant == 'privileged');
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SizedBox.shrink(key: ValueKey('hook')),
        ),
      );
      final context = tester.element(find.byKey(const ValueKey('hook')));
      final manager = PluginManager();
      final links = manager
          .settingsLinks(context)
          .where((link) => link.title == 'vEUICC');
      expect(links, hasLength(pro ? 1 : 0));
      final adapters = manager.readerAdapters.whereType<VEuiccAdapter>();
      expect(adapters, hasLength(pro ? 1 : 0));
      if (pro) {
        final page = links.single.builder(context) as VirtualCardsPage;
        expect(page.adapter, same(adapters.single));
      }
    },
  );

  test(
    'picker reads files by path or bytes and checks missing size metadata',
    () async {
      final path = File(p.join(dir.path, 'ci.der'));
      final input = _input();
      await path.writeAsBytes(input.remove('ci.der')!);
      final selection = FilePickerResult([
        PlatformFile(name: 'ci.der', size: 0, path: path.path),
        for (final entry in input.entries)
          PlatformFile(
            name: entry.key,
            size: entry.value.length,
            bytes: entry.value,
          ),
      ]);
      final files = await readCardSelection(selection);
      expect(files.files, _input());
      await path.writeAsBytes(Uint8List(CardFiles.limit('ci.der') + 1));
      await expectLater(readCardSelection(selection), throwsFormatException);
    },
  );

  test(
    'reject bad EIDs, addresses, path traversal, partial and ambiguous bundles',
    () async {
      for (final value in [
        'https://example.com',
        'example.com/a',
        '--trusted-ci',
        ':1',
        'a:0',
        'a:65536',
        'a\u0000b',
        'a..b',
      ]) {
        expect(CardInfo.validServer(value), isFalse, reason: value);
      }
      await expectLater(
        store.add('Lab', '123', _server, await CardFiles.parse(_input())),
        throwsFormatException,
      );
      await expectLater(
        CardFiles.parse(_input()..remove('ci.der')),
        throwsFormatException,
      );
      await expectLater(
        CardFiles.parse(_input()..remove('dppb.der')),
        throwsFormatException,
      );
      await expectLater(
        CardFiles.parse(_input()..['../extra'] = _bytes('x')),
        throwsFormatException,
      );
      await expectLater(
        CardFiles.parse(_input()..['dp-oid.der'] = _bytes('oid')),
        throwsFormatException,
      );
      await expectLater(
        CardFiles.parse(_input()..['ds-address'] = _bytes('ds.example')),
        throwsFormatException,
      );
      final legacy = Archive()
        ..addFile(ArchiveFile.bytes('applets.redb', _bytes('old format')));
      await expectLater(
        CardFiles.parse({'old.zip': ZipEncoder().encodeBytes(legacy)}),
        throwsA(isA<LegacyCardFormat>()),
      );
      for (final name in [
        '../ci.der',
        '/ci.der',
        'nested/ci.der',
        'nested\\ci.der',
      ]) {
        final zip = Archive();
        for (final entry in _input().entries) {
          zip.addFile(ArchiveFile.bytes(entry.key, entry.value));
        }
        zip.addFile(ArchiveFile.bytes(name, _bytes('duplicate')));
        await expectLater(
          CardFiles.parse({'card.zip': ZipEncoder().encodeBytes(zip)}),
          throwsFormatException,
        );
      }
      expect(dir.listSync(), isEmpty);
    },
  );

  test(
    'failed initialization does not publish a card or leave credentials behind',
    () async {
      final broken = VirtualCardStore(
        directory: dir,
        openCard: (_, _, _, {required bool create}) async =>
            throw StateError('mismatch'),
      );
      await expectLater(
        broken.add('Lab', _eid, _server, await CardFiles.parse(_input())),
        throwsStateError,
      );
      expect(dir.listSync(), isEmpty);
    },
  );

  test(
    'separate cards with the same test EID, portable state, explicit removal',
    () async {
      final files = await CardFiles.parse(_input());
      final first = await store.add('A', _eid, _server, files);
      final other = await store.add('B', _eid, _server, files);
      expect(first.id, isNot(other.id));
      final adapter = VEuiccAdapter(store);
      final readers = await adapter.listReaders();
      expect(readers.map((r) => r.id), [first.readerId, other.readerId]);
      expect(readers.first.toString(), isNot(contains('fixture-')));
      await adapter.connect(readers.first);
      expect(adapter.connectedReader, readers.first);
      final command = Uint8List.fromList([0, 0x70, 0, 0, 1]);
      expect(await adapter.sendRawApdu(command), [...command, 0x90, 0]);
      await adapter.disconnect();
      await expectLater(adapter.sendRawApdu(command), throwsStateError);
      final exported = await store.export(first);
      final restored = await CardFiles.parse({'backup.zip': exported});
      expect(restored.defaults!.server, _server);
      expect(restored.files[CardFiles.database], _bytes('applet data'));
      expect(restored.files[CardFiles.key], _input()[CardFiles.key]);
      await store.delete(first);
      expect((await store.cards()).single.id, other.id);
      await expectLater(adapter.connect(readers.first), throwsStateError);
      expect(await store.signingKey(other), 'fixture-euicc-key.pem');
    },
  );

  testWidgets(
    'settings show plaintext warning and reveal key only after a deliberate tap',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final uiStore = _WidgetStore();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: VirtualCardsPage(adapter: VEuiccAdapter(uiStore)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('unencrypted'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.byType(Card), findsNothing);
      expect(find.byType(ListTile), findsNothing);
      expect(find.text('fixture-euicc-key.pem'), findsNothing);
      await tester.tap(find.text('Test card'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View signing key'));
      await tester.pumpAndSettle();
      expect(uiStore.reads, 0);
      await tester.tap(find.text('View signing key'));
      await tester.pumpAndSettle();
      expect(find.text('fixture-euicc-key.pem'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(uiStore.reads, 1);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('fixture-euicc-key.pem'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 1000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a test eUICC'));
      await tester.pumpAndSettle();
      expect(find.text('Choose identity files'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    },
  );
}
