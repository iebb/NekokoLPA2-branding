import 'package:flutter/material.dart';
import 'package:nlpa2/adapter/euicc_adapter.dart';
import 'package:nlpa2/config.dart';
import 'package:nlpa2/l10n/app_localizations.dart';
import 'package:nlpa2/models/euicc_profile.dart';
import 'package:nlpa2/plugins/plugin_base.dart';
import 'package:nlpa2/settings/app_settings.dart';
import 'package:nlpa2/utils/platform_adapter.dart';
import 'package:nlpa2/veuicc/host_stub.dart'
    if (dart.library.io) 'package:nlpa2/veuicc/host.dart'
    as host;

// registry: not in lite
class VEuiccPlugin extends ProfilePlugin {
  @override
  String get id => 'veuicc';
  @override
  String get name => 'vEUICC';
  @override
  bool isMatch(EuiccProfile profile) => false;

  late final _adapter = host.createAdapter();

  static bool available(String variant, {required bool lite}) =>
      !lite && const {'std', 'store', 'privileged'}.contains(variant);

  bool get _enabled =>
      !PlatformX.isWeb &&
      !PlatformX.isOhos &&
      available(
        AppSettings().variant,
        lite: kIsLite || AppSettings().isEsim9Build,
      );

  @override
  List<BaseAdapter> get readerAdapters => _enabled ? [_adapter] : const [];

  @override
  List<PluginSettingsLink> settingsLinks(BuildContext context) {
    if (!_enabled) return const [];
    final l10n = AppLocalizations.of(context)!;
    return [
      PluginSettingsLink(
        icon: Icons.sim_card_outlined,
        title: l10n.virtualEuiccTitle,
        subtitle: l10n.virtualEuiccSubtitle,
        builder: (_) => host.settings(_adapter),
      ),
    ];
  }
}
