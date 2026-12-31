import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nlpa2/adapter/euicc_adapter.dart';
import 'package:nlpa2/logic/profile_manager.dart';
import 'package:nlpa2/settings/app_settings.dart';
import 'package:nlpa2/services/transfer_downloader.dart';
import 'package:nlpa2/services/smdp_client.dart';
import 'package:nlpa2/veuicc/adapter.dart';
import 'package:nlpa2/veuicc/store.dart';
import 'package:path/path.dart' as p;

void main() {
  final identity = Platform.environment['VEUICC_TEST_IDENTITY'];
  const eid = '89049032123451234512345678901235';
  const address = '127.0.0.1:18443';

  Future<CardFiles> credentials() async {
    final files = <String, Uint8List>{};
    for (final name in CardFiles.allowed) {
      if (name == CardFiles.manifest || name == CardFiles.database) continue;
      final file = File(p.join(identity!, name));
      if (await file.exists()) files[name] = await file.readAsBytes();
    }
    return CardFiles.parse(files);
  }

  Future<VEuiccAdapter> setup() async {
    final folder = await Directory.systemTemp.createTemp('nlpa-ve-');
    final store = VirtualCardStore(directory: folder);
    final adapter = VEuiccAdapter(store);
    addTearDown(() async {
      await adapter.disconnect();
      await folder.delete(recursive: true);
    });
    await store.add('SGP.26', eid, address, await credentials());
    await adapter.connect((await adapter.listReaders()).single);
    return adapter;
  }

  test(
    'SGP.26 identity opens a real ES10 session and survives a cold restart',
    () async {
      final adapter = await setup();
      final manager = ProfileManager(adapter);
      expect(await manager.getEid(), eid);
      expect(await manager.listProfiles(), isEmpty);
      await manager.getEuiccInfo2();
      final store = adapter.store;
      final card = (await store.cards()).single;
      final channel = await manager.openSession();
      try {
        await expectLater(
          adapter.exportCard(card),
          throwsA(isA<ReaderBusyException>()),
        );
        await expectLater(
          adapter.removeCard(card),
          throwsA(isA<ReaderBusyException>()),
        );
        expect(
          await manager.getEuiccChallenge(useChannel: channel),
          isNotEmpty,
        );
        expect(await manager.getEuiccInfo1(useChannel: channel), isNotEmpty);
      } finally {
        await channel.close();
      }
      await manager.setDefaultSmdpAddress('lab.example');
      await adapter.reconnect();
      expect(
        (await manager.getEuiccConfiguredData()).defaultDpAddress,
        'lab.example',
      );
      final saved = await adapter.exportCard(card);
      expect(await manager.getEid(), eid);
      final restored = await CardFiles.parse({'test.zip': saved});
      await adapter.removeCard(card);
      expect(adapter.connectedReader, isNull);
      final info = restored.defaults!;
      await store.add(info.label, info.eid, info.server, restored);
      await adapter.connect((await adapter.listReaders()).single);
      expect(
        (await manager.getEuiccConfiguredData()).defaultDpAddress,
        'lab.example',
      );
    },
    skip: identity == null,
  );

  test(
    'invalid signing key is rejected before the reader becomes visible',
    () async {
      final adapter = await setup();
      final data = await CardFiles.parse({
        ...(await credentials()).files,
        CardFiles.key: Uint8List.fromList([1, 2, 3]),
      });
      for (var i = 0; i < 8; i++) {
        await expectLater(
          adapter.store
              .add('invalid', eid, address, data)
              .timeout(const Duration(seconds: 4)),
          throwsStateError,
        );
      }
      final original = await credentials();
      await expectLater(
        adapter.store.add(
          'Incorrect EID',
          '89049032123451234512345678901236',
          address,
          original,
        ),
        throwsStateError,
      );
      final wrongRole = await CardFiles.parse({
        ...original.files,
        'dpauth.der': original.files['dppb.der']!,
      });
      await expectLater(
        adapter.store.add('Wrong certificate', eid, address, wrongRole),
        throwsStateError,
      );
      expect(await adapter.listReaders(), hasLength(1));
    },
    skip: identity == null,
  );

  test(
    'local SGP.26 download, profile management and durable applets',
    () async {
      final adapter = await setup();
      final manager = ProfileManager(adapter);
      final settings = AppSettings();
      await settings.setNotifAutoSendInstall(false);
      await settings.setNotifAutoSendEnable(false);
      await settings.setNotifAutoSendDisable(false);
      await settings.setNotifAutoSendDelete(false);
      final result =
          await TransferDownloader(
            manager: manager,
            adapter: adapter,
            reader: adapter.connectedReader!,
          ).downloadInstallEnable(
            activationCode: r'LPA:1$127.0.0.1:18443$VESTA',
            acceptRestrictions: (_, _) async => false,
          );
      expect(result.iccid, isNotNull);
      await adapter.reconnect();
      final profile = (await manager.listProfiles()).single;
      expect(profile.iccid, result.iccid);
      expect(profile.enabled, isTrue);
      expect(await manager.listNotifications(), isNotEmpty);
      final store = adapter.store;
      final card = (await store.cards()).single;
      await manager.renameProfile(profile.iccid, 'Test 旅行');
      final backup = await adapter.exportCard(card);
      final files = await CardFiles.parse({'lab.zip': backup});
      final applets = jsonDecode(utf8.decode(files.files[CardFiles.database]!));
      expect(applets['profiles'].single['elements'], isNotEmpty);
      expect(applets['profiles'].single['nickname'], 'Test 旅行');
      expect(applets['notifications'], hasLength(2));
      // A snapshot with valid signatures still needs an unambiguous queue.
      for (final invalid in [
        {...applets, 'nextSequence': 2},
        {
          ...applets,
          'notifications': List.filled(2, applets['notifications'].first),
        },
      ]) {
        final malformed = await CardFiles.parse({
          ...files.files,
          CardFiles.database: utf8.encode(jsonEncode(invalid)),
        });
        await expectLater(
          store.add('Invalid queue', eid, address, malformed),
          throwsStateError,
        );
      }
      final first = applets['notifications'].first;
      final signed = first['signed'] as String;
      first['signed'] =
          signed.substring(0, signed.length - 1) +
          (signed.endsWith('0') ? '1' : '0');
      final damaged = await CardFiles.parse({
        ...files.files,
        CardFiles.database: utf8.encode(jsonEncode(applets)),
      });
      await expectLater(
        store.add('Damaged', eid, address, damaged),
        throwsStateError,
      );
      expect((await store.cards()).single.id, card.id);
      await adapter.removeCard(card);
      await store.add('Restored', eid, address, files);
      await adapter.connect((await adapter.listReaders()).single);
      final restored = (await manager.listProfiles()).single;
      expect(restored.iccid, profile.iccid);
      expect(restored.nickname, 'Test 旅行');
      expect(await manager.listNotifications(), isNotEmpty);
      await manager.disableProfile(profile.iccid);
      await manager.deleteProfile(profile.iccid);
      await adapter.reconnect();
      expect(await manager.listProfiles(), isEmpty);
      final pending = await manager.listNotifications();
      expect(pending, hasLength(4));
      // The lab listens on a non-standard port. Route only to this loopback
      // endpoint and leave normal notification address validation unchanged.
      for (final item in pending) {
        final sequence = item.seqNumber!;
        final signed = await manager.retrieveNotification(sequence);
        expect(ProfileManager.extractMetadata(signed)?.seqNumber, sequence);
        var status = 0;
        await SmdpClient.post(
          smdpAddress: address,
          endpoint: 'handleNotification',
          bodyData: {
            'pendingNotification': base64Encode(signed.asn1!.encodedBytes),
          },
          onResponse: (code, _) => status = code,
        );
        expect(status, 204);
        await manager.removeNotification(sequence);
      }
      await adapter.reconnect();
      expect(await manager.listNotifications(), isEmpty);
    },
    skip:
        identity == null ||
        Platform.environment['VEUICC_TEST_LOCAL_SMDP'] != '1',
  );
}
