from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
from zipfile import ZipFile

from scripts import publish_rooted_update as rooted


class RootedUpdateTest(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.archive = Path(tmp.name) / 'ee.nekoko.nlpa2-3.0.2-619.magisk.zip'
        with ZipFile(self.archive, 'w') as module:
            module.writestr('module.prop', 'version=v3.0.2\nversionCode=619\n')
            module.writestr(rooted.APP_PATH, b'signed apk')

    def entry(self):
        def certificate(apk):
            self.assertEqual(apk.read_bytes(), b'signed apk')
            return ['a' * 40]

        with patch.object(rooted, 'get_apk_signature', certificate):
            return rooted.module_entry(self.archive, '3.0.2', '619')

    def test_size_describes_zip_and_signer_describes_apk(self):
        entry = self.entry()
        self.assertEqual(entry['identifier'], 'privileged-' + 'a' * 40)
        self.assertEqual(entry['data']['file_size'], self.archive.stat().st_size)
        self.assertTrue(entry['data']['download_url'].endswith('/v3.0.2%2B619/' + self.archive.name))

    def test_reject_unrelated_module(self):
        with self.assertRaisesRegex(ValueError, 'version'):
            rooted.module_entry(self.archive, '3.0.2', '620')

    def test_repair_only_updates_size_once(self):
        entry = self.entry()
        old = dict(entry['data'], file_size=123, published_at='original', changelog='unchanged')
        feed = {'android': {entry['identifier']: old}}
        with patch.object(rooted, 'publish') as publish:
            rooted.repair_size(entry, feed)
            corrected = dict(old, file_size=self.archive.stat().st_size)
            publish.assert_called_once_with({**entry, 'data': corrected})
            feed['android'][entry['identifier']] = corrected
            rooted.repair_size(entry, feed)
            publish.assert_called_once()

    def test_repair_rejects_newer_or_different_downloads(self):
        entry = self.entry()
        with patch.object(rooted, 'publish') as publish:
            for change in [{'build': 620}, {'version': '3.0.3'},
                           {'signatures': ['b' * 40]}, {'download_url': 'different'}]:
                record = {**entry['data'], **change}
                with self.subTest(change=change), self.assertRaises(ValueError):
                    rooted.repair_size(entry, {'android': {entry['identifier']: record}})
            publish.assert_not_called()
