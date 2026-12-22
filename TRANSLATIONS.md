# Translations

Localization is maintained in the public [NekokoLPA2 repository](https://github.com/iebb/NekokoLPA2/blob/master/TRANSLATIONS.md).

Edit only `NekokoLPA2/l10n/app_en.arb`. The public Crowdin Sync workflow uploads English source changes, downloads translations weekly or on demand, generates Flutter localizations and commits them to public `master`. The existing Crowdin project and source file are retained.

The encrypted `CROWDIN_TOKEN` belongs to NekokoLPA2. NekokoLPA2-branding has no translation workflow or translation push credential. Its `scripts/check_l10n.py` and `scripts/crowdin_sync.py` are compatibility entry points to the public scripts. `python3 scripts/check_l10n.py` and the existing pre-commit hook continue to work here.

Public Sync and `ci.sh` advance the release pointer; translations need no step here.
