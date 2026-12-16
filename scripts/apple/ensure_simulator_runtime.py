"""Provision the selected Xcode SDK's simulator before compiling native dependencies."""
import json
import os
import subprocess

from select_test_destination import select_device_template, simctl, version_pair


def ensure_runtime(platform, sdk, preferred=None):
    if (platform, sdk) not in {('iOS', 'iphonesimulator'), ('tvOS', 'appletvsimulator')}:
        raise ValueError('Unexpected simulator SDK and platform')
    version = subprocess.check_output(['xcrun', '--sdk', sdk, '--show-sdk-version'], text=True).strip()
    expected = version_pair(version)
    inventory = json.loads(simctl('list', '-j'))
    if not any(item.get('isAvailable') is True and f'.{platform}-' in item['identifier']
               and version_pair(item['version']) == expected for item in inventory['runtimes']):
        print(f'Installing {platform} simulator for SDK {version}', flush=True)
        subprocess.run(['xcodebuild', '-downloadPlatform', platform, '-buildVersion', version], check=True)
        inventory = json.loads(simctl('list', '-j'))
    runtime, model = select_device_template(inventory, platform, version, preferred)
    print(f"Verified {runtime['identifier']} with {model}")


if __name__ == '__main__':
    ensure_runtime(os.environ['SIMULATOR_RUNTIME'], os.environ['SIMULATOR_SDK'],
                   os.environ.get('PREFERRED_SIMULATOR_TYPE'))
