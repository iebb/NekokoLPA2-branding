import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:nlpa2/adapter/euicc_adapter.dart';
import 'package:nlpa2/l10n/app_localizations.dart';
import 'package:nlpa2/plugins/plugin_manager.dart';
import 'package:nlpa2/utils/platform_adapter.dart';
import 'package:nlpa2/widgets/styled_header_scaffold.dart';

import 'package:nlpa2/theme/app_theme.dart';
import 'package:nlpa2/widgets/common/loading_spinner.dart';
import 'package:nlpa2/widgets/common/premium_dialogs.dart';
import 'package:nlpa2/widgets/common/simple_dialog_container.dart';

import 'adapter.dart';
import 'identity.dart';
import 'store.dart';

class VirtualCardsPage extends StatefulWidget {
  const VirtualCardsPage({super.key, required this.adapter});
  final VEuiccAdapter adapter;
  @override
  State<VirtualCardsPage> createState() => _VirtualCardsPageState();
}

class _VirtualCardsPageState extends State<VirtualCardsPage> {
  VirtualCardStore get store => widget.adapter.store;
  late Future<List<CardInfo>> _cards = store.cards();
  bool _busy = false;
  String? _expanded;
  String? _feedback;
  bool _failed = false;

  void _refresh() {
    PluginManager().readerRevision.value++;
    if (mounted) setState(() => _cards = store.cards());
  }

  Future<void> _add() async {
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _ImportCardPage(store: store)),
    );
    if (added == true) _refresh();
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final l = AppLocalizations.of(context)!;
    return await PremiumDialogs.showConfirmDialog(
          context: context,
          title: title,
          message: message,
          confirmLabel: action,
          cancelLabel: l.cancel,
          isDestructive: action == l.delete,
        ) ??
        false;
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedback = null;
      _failed = false;
    });
    try {
      await operation();
    } catch (error) {
      if (!mounted) return;
      final l = AppLocalizations.of(context)!;
      _failed = true;
      _feedback = error is ReaderBusyException
          ? l.virtualEuiccBusy
          : l.virtualEuiccError;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(CardInfo card) async {
    final l10n = AppLocalizations.of(context)!;
    if (!await _confirm(card.label, l10n.virtualEuiccDelete, l10n.delete)) {
      return;
    }
    await widget.adapter.removeCard(card);
    _refresh();
  }

  Future<void> _export(CardInfo card) async {
    final l10n = AppLocalizations.of(context)!;
    if (!await _confirm(
      card.label,
      l10n.virtualEuiccPlaintext,
      l10n.virtualEuiccExport,
    )) {
      return;
    }
    final bytes = await widget.adapter.exportCard(card);
    final path = await FilePicker.platform.saveFile(
      dialogTitle: l10n.virtualEuiccExport,
      fileName: 'vEUICC-${card.id.substring(0, 8)}.zip',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      bytes: PlatformX.isMobile ? bytes : null,
    );
    if (path == null) return;
    if (!PlatformX.isMobile) await File(path).writeAsBytes(bytes, flush: true);
    _feedback = l10n.exportedSuccessfully;
  }

  Future<void> _view(CardInfo card) async {
    final l = AppLocalizations.of(context)!;
    final key = await store.signingKey(card);
    if (!mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: l.close,
      pageBuilder: (ctx, _, _) => SimpleDialogContainer(
        title: l.virtualEuiccViewKey,
        secondaryActionLabel: l.close,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SelectableText(
            key,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              height: 1.55,
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(CardInfo card, AppLocalizations l) {
    final open = card.id == _expanded;
    return _Group(
      key: ValueKey(card.id),
      children: [
        _RowAction(
          icon: Icons.sim_card_outlined,
          label: card.label,
          subtitle: card.server,
          end: open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          onTap: _busy
              ? null
              : () => setState(() => _expanded = open ? null : card.id),
        ),
        if (open) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Detail(l.eid, card.eid),
                const SizedBox(height: 12),
                FutureBuilder<Directory>(
                  future: store.folder(card),
                  builder: (_, value) =>
                      _Detail(l.storage, value.data?.path ?? '…'),
                ),
              ],
            ),
          ),
          _RowAction(
            icon: Icons.key_rounded,
            label: l.virtualEuiccViewKey,
            onTap: _busy ? null : () => _run(() => _view(card)),
          ),
          _RowAction(
            icon: Icons.ios_share_rounded,
            label: l.virtualEuiccExport,
            onTap: _busy ? null : () => _run(() => _export(card)),
          ),
          _RowAction(
            icon: Icons.delete_outline_rounded,
            label: l.delete,
            danger: true,
            onTap: _busy ? null : () => _run(() => _remove(card)),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return StyledHeaderScaffold(
      title: l.virtualEuiccTitle,
      subtitle: l.virtualEuiccSubtitle,
      body: _Body(
        children: [
          _Group(
            children: [
              _RowAction(
                icon: Icons.add_rounded,
                label: l.virtualEuiccAdd,
                subtitle: l.virtualEuiccHelp,
                accent: true,
                onTap: _busy ? null : _add,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _Warning(),
          if (_feedback != null) _Message(_feedback!, error: _failed),
          _Heading(l.virtualEuiccCards),
          FutureBuilder<List<CardInfo>>(
            future: _cards,
            builder: (_, result) {
              if (result.hasError) {
                return _Message(l.virtualEuiccError, error: true);
              }
              if (!result.hasData) {
                return const Center(
                  child: LoadingSpinner(size: 22, strokeWidth: 2),
                );
              }
              final cards = result.requireData;
              if (cards.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      Icon(
                        Icons.sim_card_outlined,
                        size: 38,
                        color: AppTheme.onSurfaceVerySubtle(context),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l.virtualEuiccEmpty,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.onSurfaceSubtle(context),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  for (final card in cards)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _card(card, l),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: children,
        ),
      ),
    ),
  );
}

// Match the typography, spacing and grouped rows in ReaderTypesSettingsPage.
class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(8, 28, 8, 12),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: AppTheme.primary(context),
        fontWeight: FontWeight.w900,
        fontSize: 12,
        letterSpacing: 2,
      ),
    ),
  );
}

class _Group extends StatelessWidget {
  const _Group({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.surface(context),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark
                ? 0.30
                : 0.04,
          ),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i != 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ColoredBox(
                  color: AppTheme.divider(context),
                  child: const SizedBox(height: 1),
                ),
              ),
            children[i],
          ],
        ],
      ),
    ),
  );
}

class _RowAction extends StatelessWidget {
  const _RowAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.end = Icons.chevron_right_rounded,
    this.accent = false,
    this.danger = false,
  });
  final String label;
  final String? subtitle;
  final IconData icon, end;
  final bool accent, danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppTheme.error(context) : AppTheme.primary(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: accent || danger
                              ? color
                              : AppTheme.onSurface(context),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: AppTheme.onSurfaceSubtle(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (!danger)
                  Icon(
                    end,
                    color: AppTheme.onSurfaceVerySubtle(context),
                    size: 21,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.name, this.value);
  final String name, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name,
        style: TextStyle(
          fontSize: 12,
          color: AppTheme.onSurfaceSubtle(context),
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 5),
      SelectableText(
        value,
        style: const TextStyle(
          fontSize: 13,
          fontFamily: 'monospace',
          height: 1.45,
        ),
      ),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
    child: Text(
      text,
      style: TextStyle(
        height: 1.5,
        fontSize: 13,
        color: error
            ? AppTheme.error(context)
            : AppTheme.onSurfaceSubtle(context),
      ),
    ),
  );
}

class _Warning extends StatelessWidget {
  const _Warning();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: AppTheme.bannerDecoration(context),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.lock_open_rounded,
          color: AppTheme.primary(context),
          size: 20,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            AppLocalizations.of(context)!.virtualEuiccPlaintext,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppTheme.onSurface(context),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Some pickers supply bytes, others supply a path with a missing size.
/// Send only the selected contents to the worker, never widget state.
Future<CardFiles> readCardSelection(FilePickerResult selection) async {
  if (selection.files.length > CardFiles.allowed.length) {
    throw const FormatException();
  }
  final selected = <String, Uint8List>{};
  for (final file in selection.files) {
    final isZip =
        selection.files.length == 1 && file.name.toLowerCase().endsWith('.zip');
    final max = isZip
        ? CardFiles.maxBytes + 1024 * 1024
        : CardFiles.limit(file.name);
    if ((!isZip && !CardFiles.allowed.contains(file.name)) ||
        selected.containsKey(file.name) ||
        file.size > max) {
      throw const FormatException();
    }
    final bytes = file.bytes;
    if (bytes != null) {
      if (bytes.length > max) throw const FormatException();
      selected[file.name] = bytes;
    } else {
      final path = file.path;
      if (path == null) throw const FormatException();
      final input = File(path);
      if (await input.length() > max) throw const FormatException();
      selected[file.name] = await input.readAsBytes();
    }
  }
  return compute(CardFiles.parse, selected);
}

class _ImportCardPage extends StatefulWidget {
  const _ImportCardPage({required this.store});
  final VirtualCardStore store;
  @override
  State<_ImportCardPage> createState() => _ImportCardPageState();
}

class _ImportCardPageState extends State<_ImportCardPage> {
  final _label = TextEditingController();
  String _eid = '';
  final _peer = TextEditingController();
  bool _busy = false;
  String? _error;
  CardFiles? _files;

  @override
  void dispose() {
    _label.dispose();
    _peer.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _error = null;
      _files = null;
    });
    final l = AppLocalizations.of(context)!;
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result == null) return;
      final files = await readCardSelection(result);
      final defaults = files.defaults;
      final eid = await compute(_certEid, files.files['euicc.der']!);
      if (defaults != null && eid != defaults.eid) {
        throw const FormatException();
      }
      if (!mounted) return;
      _files = files;
      _eid = eid;
      if (defaults != null) {
        _label.text = defaults.label;
        _peer.text = defaults.server;
      }
    } on LegacyCardFormat {
      _error = l.virtualEuiccRedb;
    } catch (_) {
      _error = l.virtualEuiccInvalid;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_files == null || _busy) return;
    final l = AppLocalizations.of(context)!;
    if (_label.text.trim().isEmpty) {
      setState(() => _error = l.virtualEuiccNameRequired);
      return;
    }
    if (!CardInfo.validServer(_peer.text.trim())) {
      setState(() => _error = l.virtualEuiccServer);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.add(_label.text, _eid, _peer.text, _files!);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = l.virtualEuiccInvalid;
          _busy = false;
        });
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool address = false,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.onSurfaceSubtle(context),
            ),
          ),
          Semantics(
            label: label,
            child: TextField(
              controller: controller,
              decoration: null,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: address ? TextInputType.url : TextInputType.text,
              textInputAction: address
                  ? TextInputAction.done
                  : TextInputAction.next,
              style: TextStyle(
                fontSize: 16,
                height: 1.9,
                color: AppTheme.onSurface(context),
              ),
              onSubmitted: address ? (_) => _save() : null,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ready = _files != null;
    return PopScope(
      canPop: !_busy,
      child: StyledHeaderScaffold(
        title: l.virtualEuiccAdd,
        body: _Body(
          children: [
            const _Warning(),
            _Heading(l.virtualEuiccIdentity),
            _Group(
              children: [
                _RowAction(
                  icon: ready
                      ? Icons.check_circle_outline_rounded
                      : Icons.folder_open_rounded,
                  label: ready ? l.virtualEuiccSelected : l.virtualEuiccChoose,
                  accent: true,
                  onTap: _busy ? null : _choose,
                ),
                if (ready)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: _Detail(l.eid, _eid),
                  ),
              ],
            ),
            if (!ready) _Message(l.virtualEuiccFiles),
            if (ready) ...[
              _Heading(l.details),
              _Group(
                children: [
                  _field(l.virtualEuiccLabel, _label),
                  _field(l.smdpAddress, _peer, address: true),
                ],
              ),
              _Message(l.virtualEuiccServer),
            ],
            if (_error != null) _Message(_error!, error: true),
            const SizedBox(height: 24),
            if (_busy)
              const Center(child: LoadingSpinner(size: 22, strokeWidth: 2))
            else if (ready)
              _Group(
                children: [
                  _RowAction(
                    icon: Icons.add_rounded,
                    label: l.virtualEuiccAdd,
                    accent: true,
                    onTap: _save,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

String _certEid(Uint8List der) => LabCertificate(der).eid;
