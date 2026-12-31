import importlib.util
import json
import os
import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


def load(target='NEKOKO_IOS'):
    environment = {'APPLE_TARGET': target, 'GM_PSK_URL': 'https://example.com/psk', 'RUNNER_TEMP': '/tmp'}
    with patch.dict(os.environ, environment):
        spec = importlib.util.spec_from_file_location('publish_apple', ROOT / 'scripts/publish_apple.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    return module


class KeywordsTest(unittest.TestCase):
    def test_renamed_app_gets_the_old_name_as_a_keyword(self):
        add = load().searchable_keywords
        self.assertEqual(add('eSIM, eUICC,LPA', 'NLPA Pro'), 'NekokoLPA,eSIM,eUICC,LPA')
        self.assertEqual(add(None, 'NLPA Pro'), 'NekokoLPA')

    def test_keywords_stay_when_the_name_or_keywords_have_it(self):
        add = load().searchable_keywords
        self.assertEqual(add('eSIM, eUICC', 'NekokoLPA 2'), 'eSIM, eUICC')
        self.assertEqual(add('eSIM,nekokolpa', 'NLPA Pro'), 'eSIM,nekokolpa')
        self.assertEqual(add('eSIM', None), 'eSIM')

    def test_keywords_over_the_limit_are_left_alone(self):
        self.assertEqual(load().searchable_keywords('x' * 95, 'NLPA Pro'), 'x' * 95)

    def submit(self, target, name, *, first_release=False):
        module = load(target)
        sent = {}

        class Fake(module.AppStore):
            def request(self, path, method='GET', query=None, payload=None):
                if method == 'PATCH' and path.startswith('appStoreVersionLocalizations/'):
                    sent.update(payload['data']['attributes'])
                data = []
                if path.endswith('/appStoreVersions'):
                    data = [{'id': 'v', 'attributes': {'versionString': module.VERSION,
                                                       'appVersionState': 'PREPARE_FOR_SUBMISSION'}}]
                    if not first_release:
                        data.append({'id': 'prior', 'attributes': {'versionString': '2.10.0',
                                                                   'appVersionState': 'READY_FOR_DISTRIBUTION'}})
                elif path == 'appStoreVersions/v/appStoreVersionLocalizations':
                    data = [{'id': 'l', 'attributes': {'locale': 'en-US', 'keywords': 'eSIM'}}]
                elif path.endswith('/appInfos'):
                    data = [{'id': 'live', 'attributes': {'state': 'READY_FOR_DISTRIBUTION'}},
                            {'id': 'next', 'attributes': {'state': 'PREPARE_FOR_SUBMISSION'}}]
                elif path == 'appInfos/live/appInfoLocalizations':
                    data = [{'attributes': {'locale': 'en-US', 'name': 'NekokoLPA 2'}}]
                elif path == 'appInfos/next/appInfoLocalizations':
                    data = [{'attributes': {'locale': 'en-US', 'name': name}}]
                elif path.endswith('/appStoreReviewDetail'):
                    data = {'id': 'r', 'attributes': dict.fromkeys(
                        ('contactFirstName', 'contactLastName', 'contactPhone', 'contactEmail'), 'x')}
                elif path.startswith('reviewSubmissions') and method != 'GET':
                    data = {'id': 's', 'attributes': {'state': 'WAITING_FOR_REVIEW'}}
                return {'data': data}

        Fake({}).submit({'id': 'b'}, 'Notes')
        return sent

    def test_first_release_has_no_whats_new(self):
        for target in ('NEKOKO_IOS', 'NEKOKO_MACOS'):
            with self.subTest(target=target):
                self.assertEqual(self.submit(target, 'NLPA Pro', first_release=True),
                                 {'keywords': 'NekokoLPA,eSIM'})

    def test_submission_follows_the_name_of_the_next_version(self):
        self.assertEqual(self.submit('NEKOKO_IOS', 'NLPA Pro'),
                         {'whatsNew': 'Notes', 'keywords': 'NekokoLPA,eSIM'})
        self.assertEqual(self.submit('NEKOKO_IOS', 'NekokoLPA 2'), {'whatsNew': 'Notes'})
        self.assertEqual(self.submit('ESIM9_IOS', '9eSIM'), {'whatsNew': 'Notes'})


class AppleTargetTest(unittest.TestCase):
    def test_universal_purchase_and_existing_upgrade_path(self):
        flavors = json.loads((ROOT / 'private/scripts/flavors.json').read_text())
        for suffix, platform in [('IOS', 'IOS'), ('MACOS', 'MAC_OS')]:
            for prefix, app, bundle, flavor in [
                ('NEKOKO', '6851485891', 'ee.nekoko.nlpa.pro', 'std'),
                ('LITE', '6757540723', 'ee.nekoko.nlpa2', 'lite'),
            ]:
                with self.subTest(prefix=prefix, platform=platform):
                    m = load(f'{prefix}_{suffix}')
                    self.assertEqual((m.APP_ID, m.BUNDLE_ID, m.PLATFORM, m.FLAVOR),
                                     (app, bundle, platform, flavor))
                    self.assertEqual(flavors[flavor]['bundle_id'], bundle)
        self.assertEqual(flavors['store']['bundle_id'], flavors['std']['bundle_id'])

    def test_lite_upload_waits_for_pro_release(self):
        for target in ('LITE_IOS', 'LITE_MACOS'):
            m = load(target)
            with self.subTest(target=target), patch.object(m, 'verify_package'), patch.object(m, 'AppStore') as store:
                api = store.return_value
                api.request.side_effect = [
                    {'data': {'attributes': {'bundleId': m.BUNDLE_ID}}},
                    {'data': [{'attributes': {'appVersionState': 'PENDING_DEVELOPER_RELEASE'}}]},
                ]
                with self.assertRaisesRegex(SystemExit, 'Wait for NLPA Pro'):
                    m.publish({}, 'upload')
                self.assertEqual(api.request.call_args.args[0], f'apps/{m.PRO_ID}/appStoreVersions')
                api.find_build.assert_not_called()

    def test_mismatched_app_is_never_uploaded(self):
        m = load('NEKOKO_IOS')
        with patch.object(m, 'verify_package'), patch.object(m, 'AppStore') as store:
            api = store.return_value
            api.request.return_value = {'data': {'attributes': {'bundleId': 'ee.nekoko.nlpa2'}}}
            with self.assertRaisesRegex(SystemExit, 'bundle ID'):
                m.publish({}, 'upload')
            api.find_build.assert_not_called()


if __name__ == '__main__':
    unittest.main()


class ExistingUploadTest(unittest.TestCase):
    def test_matches_only_the_same_app_platform_version_and_build(self):
        m = load('ESIM9_IOS')
        api = m.AppStore({})
        attrs = dict(platform=m.PLATFORM, cfBundleShortVersionString=m.VERSION,
                     cfBundleVersion=m.BUILD, state={'state': 'PROCESSING'})
        with patch.object(api, 'request') as request:
            for change in ({'platform': 'MAC_OS'}, {'cfBundleVersion': '1'},
                           {'cfBundleShortVersionString': '1.0.0'}, {'state': {'state': 'AWAITING_UPLOAD'}}):
                request.return_value = {'data': [{'attributes': dict(attrs, **change)}]}
                self.assertFalse(api.upload_received())
            request.return_value = {'data': [{'attributes': attrs}]}
            self.assertTrue(api.upload_received())
            self.assertEqual(request.call_args.args[0], 'apps/6746965678/buildUploads')

    @patch.dict(os.environ, {'WHATS_NEW': 'Notes'})
    def test_resume_never_builds_or_uploads(self):
        m = load('ESIM9_IOS')
        with patch.object(m, 'AppStore') as store, patch.object(m, 'run') as run, \
                patch.object(m, 'verify_package') as verify:
            api = store.return_value
            api.request.return_value = {'data': {'attributes': {'bundleId': m.BUNDLE_ID}}}
            api.find_build.return_value = None
            api.upload_received.return_value = False
            with self.assertRaisesRegex(SystemExit, 'no upload'):
                m.publish({}, 'submit_existing')
            build = {'attributes': {'processingState': 'VALID', 'usesNonExemptEncryption': False}}
            api.find_build.side_effect = [None, build]
            api.upload_received.return_value = True
            m.publish({}, 'submit_existing')
            api.submit.assert_called_once_with(build, 'Notes')
            run.assert_not_called()
            verify.assert_not_called()


class AppleSDKTest(unittest.TestCase):
    def test_newest_stable_xcode_by_version_skips_preview_aliases(self):
        m = load()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, version in [('Xcode', '27.1'), ('Xcode_27.9', '27.9'),
                                  ('Xcode_27.10', '27.10'), ('Xcode_28_beta', '28.0'),
                                  ('Xcode_28_Release_Candidate', '28.0')]:
                contents = root / (name + '.app') / 'Contents'
                (contents / 'Developer').mkdir(parents=True)
                (contents / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleShortVersionString': version}))
            (root / 'Xcode_28.app').symlink_to(root / 'Xcode_28_Release_Candidate.app')
            self.assertEqual(m.newest_xcode(root), root.resolve() / 'Xcode_27.10.app/Contents/Developer')

    def test_no_fallback_to_xcode_26(self):
        with tempfile.TemporaryDirectory() as tmp:
            contents = Path(tmp) / 'Xcode.app/Contents'
            (contents / 'Developer').mkdir(parents=True)
            (contents / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleShortVersionString': '26.6'}))
            with self.assertRaisesRegex(SystemExit, 'No stable Xcode'):
                load().newest_xcode(Path(tmp))

    def test_all_targets_require_matching_device_sdk(self):
        for target in ['ESIM9_IOS', 'NEKOKO_IOS', 'LITE_IOS', 'NEKOKO_MACOS', 'LITE_MACOS']:
            m = load(target)
            sdk = 'macosx' if target.endswith('_MACOS') else 'iphoneos'
            with self.subTest(target=target), patch.dict(os.environ, APPLE_DEVICE_SDK=sdk + '27.3'):
                m.check_package_sdk({'DTSDKName': sdk + '27.3'})
                for value in ['', sdk + '26.5', sdk + '27.1', 'iphonesimulator27.3']:
                    with self.assertRaises(SystemExit):
                        m.check_package_sdk({'DTSDKName': value})

    def test_exported_ipa_is_checked_before_upload(self):
        m = load('ESIM9_IOS')
        with tempfile.TemporaryDirectory() as tmp, patch.object(m, 'EXPORT', Path(tmp)):
            with ZipFile(Path(tmp) / 'Runner.ipa', 'w') as ipa:
                ipa.writestr('Payload/Runner.app/Info.plist', plistlib.dumps({
                    'CFBundleIdentifier': m.BUNDLE_ID, 'CFBundleShortVersionString': m.VERSION,
                    'CFBundleVersion': m.BUILD, 'DTSDKName': 'iphoneos26.5',
                }))
                ipa.writestr('Payload/Runner.app/Frameworks/App.framework/App', m.ENDPOINT)
            with self.assertRaisesRegex(SystemExit, 'iphoneos26.5'):
                m.verify_package()
