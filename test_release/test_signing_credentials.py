import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'NekokoLPA2/scripts'))
import signing_credentials as signing


def play(arguments=(), **environment):
    return subprocess.run([sys.executable, str(ROOT / 'scripts/prepare_play_credentials.py'), *arguments],
                          env={**os.environ, **environment}, capture_output=True, text=True)


class SigningCredentialsTest(unittest.TestCase):
    def test_environment_takes_precedence_and_password_stays_out_of_arguments(self):
        credentials = json.dumps({'passwords': {'community.jks': 'test-store-secret'},
                                  'gradle_properties': 'test-properties'})
        with patch.dict(os.environ, {'NLPA_ANDROID_SIGNING_CREDENTIALS_JSON': credentials}, clear=True):
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                name = signing.password_environment('signer/community.jks')
                self.assertEqual(os.environ[name], 'test-store-secret')
            self.assertNotIn('test-store-secret', 'env:' + name + output.getvalue())

    def test_missing_password_fails_closed(self):
        with patch.dict(os.environ, {'NLPA_ANDROID_SIGNING_CREDENTIALS_JSON':
                        json.dumps({'passwords': {}, 'gradle_properties': ''})}, clear=True):
            with self.assertRaisesRegex(ValueError, 'Missing signing password'):
                signing.password_environment('signer/community.jks')

    def test_local_configuration_and_restricted_properties(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            config = directory / 'credentials.json'
            config.write_text(json.dumps({'passwords': {'community.jks': 'test-secret'},
                                          'gradle_properties': 'community.keyAlias=test\n'}))
            with patch.dict(os.environ, {'NLPA_SIGNING_CREDENTIALS_FILE': str(config)}, clear=True):
                signing.prepare_android_properties(directory)
                properties = directory / 'android/key.properties'
                self.assertEqual(properties.stat().st_mode & 0o777, 0o600)
                self.assertEqual(properties.read_text(), 'community.keyAlias=test\n')

    def test_optional_missing_local_configuration_does_not_write(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            with patch.dict(os.environ, {'NLPA_SIGNING_CREDENTIALS_FILE': str(directory / 'missing')}, clear=True):
                self.assertFalse(signing.prepare_android_properties(directory, optional=True))
                self.assertFalse((directory / 'android/key.properties').exists())

    def test_play_credentials_are_temporary_and_cleanup_is_scoped(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            env_file = root / 'environment'
            raw = json.dumps({'type': 'service_account', 'client_email': 'test@example.test',
                              'private_key': 'test-private-key'})
            result = play(RUNNER_TEMP=str(root), GITHUB_ENV=str(env_file), GOOGLE_PLAY_SERVICE_ACCOUNT_JSON=raw)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn('test-private-key', result.stdout + result.stderr)
            environment = dict(line.split('=', 1) for line in env_file.read_text().splitlines())
            path = Path(environment['GOOGLE_PLAY_SERVICE_ACCOUNT_FILE'])
            directory = Path(environment['NLPA_PLAY_CREDENTIALS_DIR'])
            self.assertEqual(path.read_text(), raw)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(directory.stat().st_mode & 0o777, 0o700)
            result = play(['--cleanup'], RUNNER_TEMP=str(root), **environment)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(directory.exists())
            protected = root / 'keep-me'
            protected.mkdir()
            result = play(['--cleanup'], RUNNER_TEMP=str(root), NLPA_PLAY_CREDENTIALS_DIR=str(protected))
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(protected.exists())


if __name__ == '__main__':
    unittest.main()
