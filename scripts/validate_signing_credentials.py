#!/usr/bin/env python3
"""Check existing signing material without building, publishing, or changing keys."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'NekokoLPA2/scripts'))
from signing_credentials import password_environment, prepare_android_properties

KEYSTORES = ('9esim.jks', 'community.jks', 'sakura.jks',
             'WenZiWanKaCommunityKey.jks', 'nekokobeef.pfx')


def validate_keystores():
    for filename in KEYSTORES:
        result = subprocess.run([
            'keytool', '-list', '-keystore', str(ROOT / 'signer' / filename),
            '-storepass:env', password_environment(filename),
        ], capture_output=True)
        if result.returncode:
            raise RuntimeError('Could not open existing keystore: ' + filename)
    print(f'Validated {len(KEYSTORES)} existing keystores; no keys changed')


def validate_play_account(raw):
    try:
        account = json.loads(raw)
        if account.get('type') != 'service_account' or not account.get('client_email'):
            raise ValueError()
        result = subprocess.run(['openssl', 'pkey', '-check', '-noout'],
                                input=account['private_key'].encode(), capture_output=True)
        if result.returncode:
            raise ValueError()
    except (ValueError, KeyError, TypeError, AttributeError) as error:
        raise ValueError('Invalid Play service account configuration') from error
    print('Validated Play service account key; no network or store changes')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', type=Path, default=ROOT / 'NekokoLPA2')
    args = parser.parse_args()
    prepare_android_properties(args.app)
    validate_keystores()
    validate_play_account(os.environ['GOOGLE_PLAY_SERVICE_ACCOUNT_JSON'])


if __name__ == '__main__':
    main()
