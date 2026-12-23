import importlib.util
import os
from pathlib import Path
import unittest
from unittest.mock import patch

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

    def submit(self, target, name):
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

    def test_submission_follows_the_name_of_the_next_version(self):
        self.assertEqual(self.submit('NEKOKO_IOS', 'NLPA Pro'),
                         {'whatsNew': 'Notes', 'keywords': 'NekokoLPA,eSIM'})
        self.assertEqual(self.submit('NEKOKO_IOS', 'NekokoLPA 2'), {'whatsNew': 'Notes'})
        self.assertEqual(self.submit('ESIM9_IOS', '9eSIM'), {'whatsNew': 'Notes'})


if __name__ == '__main__':
    unittest.main()
