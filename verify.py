#!/usr/bin/env python3
"""Shared local preflight. The default also verifies the signed app and staged files."""
import argparse
import datetime
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / 'build'
APP = BUILD / 'Payload/LiesofP.app'
ASSETS = BUILD / 'assets/Content'
CONTENT = 'UE4/LiesofP/Content'
# SHA-256 of the sorted relative path / byte size inventory under Contents.
# This identifies the supported Steam layout and rejects added files, not
# modifications of the same length. Run Steam's Verify Files on a clean copy.
STEAM_LAYOUT = '40667418e19258476197fae3240f7d3c71adfdcfc61ecea77e9866fe06964070'
CAPS = ('com.apple.developer.kernel.increased-memory-limit',
        'com.apple.developer.kernel.extended-virtual-addressing')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def setting(name, pattern):
    value = os.environ.get(name, '')
    require(re.fullmatch(pattern, value), f'Export a valid {name} before continuing.')
    return value


def bundle_id():
    bid = setting('BID', r'[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9][A-Za-z0-9-]*)+')
    require(len(bid) <= 255 and bid.lower() != 'com.neowiz.game.lop.steam',
            'Use a unique development bundle identifier.')
    return bid


def device_id():
    return setting('UDID', r'(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})')


def inventory(folder, output=False):
    """Reject links, special files and unreadable directories, including hidden ones."""
    def fail(exc):
        raise exc
    require(folder.is_dir() and not folder.is_symlink(), f'Expected a real folder at {folder}')
    sizes = {}
    for base, dirs, files in os.walk(folder, onerror=fail):
        for name in dirs + files:
            path = Path(base) / name
            require(not path.is_symlink(), f'Refusing symbolic link {path}')
        for name in files:
            path = Path(base) / name
            require(path.is_file(), f'Not a regular file {path}')
            st = path.stat()
            if output:
                require(st.st_nlink == 1, f'Refusing hard-linked output {path}')
            sizes[path.relative_to(folder).as_posix()] = st.st_size
    return sizes


def check_outputs():
    for path in (BUILD, ROOT / 'logs'):
        require(not path.is_symlink(), f'Refusing symbolic link {path}')
        if path.exists():
            inventory(path, output=True)


def game_source():
    raw = os.environ.get('GAME', '')
    game = Path(raw)
    require(game.is_absolute() and game.name == 'LiesofP.app' and not game.is_symlink(),
            'Export GAME as the full path to your Steam LiesofP.app.')
    game = game.resolve(strict=True)
    require(not ROOT.is_relative_to(game) and not game.is_relative_to(BUILD),
            'Keep the project and original app separate.')
    source = game / 'Contents'
    files = inventory(source)
    info = plistlib.loads((source / 'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == 'com.neowiz.game.lop.steam' and
            info.get('CFBundleExecutable') == 'LiesofP' and
            info.get('CFBundleShortVersionString') == '1.13.1',
            'Requires Lies of P for Mac, Steam edition 1.13.1.')
    listing = ''.join(f'{name}\t{files[name]}\n' for name in sorted(files))
    require(hashlib.sha256(listing.encode()).hexdigest() == STEAM_LAYOUT,
            'Unrecognized app inventory. Use a clean Steam 1.13.1 installation without extra files.')
    return source


def check_content(source, folder=ASSETS, deep=False):
    orig = source / CONTENT
    sizes = inventory(folder, output=True)
    require(sizes and sizes == inventory(orig), 'Prepared files differ from Steam by name or size.')
    for name in sorted(sizes):
        metal = name.endswith('.metallib')
        if not metal and not deep:
            continue
        with (orig / name).open('rb') as a, (folder / name).open('rb') as b:
            if metal:
                require(a.read(6) == b'MTLB\x01\x80' and b.read(6) == b'MTLB\x01\x00',
                        f'Unexpected Metal library header in {name}')
            if deep:
                while block := a.read(4 * 1024 * 1024):
                    require(block == b.read(len(block)), f'Copy mismatch in {name}')
                require(not b.read(1), f'Unexpected extra data in {name}')
    mode = 'byte comparison with Metal header adjustment' if deep else 'names, sizes and Metal headers'
    print(f'Checked {len(sizes)} files ({sum(sizes.values()):,} bytes) by {mode}.')
    return sizes


def profile_identity(path, bid, team, udid=None):
    require(path.is_file() and not path.is_symlink(), f'Missing {path}. Run bash src/tools/make_profile.sh or supply a profile.')
    profile = plistlib.loads(subprocess.check_output(['security', 'cms', '-D', '-i', str(path)]))
    ent = profile['Entitlements']
    require(team in profile['TeamIdentifier'] and ent.get('application-identifier') == f'{team}.{bid}'
            and ent.get('com.apple.developer.team-identifier') == team,
            'Profile does not match TEAM and BID.')
    require(profile['ExpirationDate'] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
            'Provisioning profile has expired.')
    require('iOS' in profile.get('Platform', []) and ent.get('get-task-allow') is True and
            all(ent.get(key) is True for key in CAPS), 'Need an iOS development profile with both memory capabilities.')
    devices = {x.upper() for x in profile.get('ProvisionedDevices', [])}
    require(devices and (not udid or udid.upper() in devices), 'Target device missing from provisioning profile.')
    ids = subprocess.check_output(['security', 'find-identity', '-v', '-p', 'codesigning'], text=True)
    for cert in profile['DeveloperCertificates']:
        # The macOS codesign identity selector is the certificate's SHA-1 thumbprint.
        identity = hashlib.sha1(cert).hexdigest().upper()
        if identity in ids:
            return identity
    raise ValueError('No installed signing identity matches this profile.')


def check_app(source, bid, team, udid=None):
    files = inventory(APP, output=True)
    info = plistlib.loads((APP / 'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == bid and info.get('CFBundleExecutable') == 'LiesofP'
            and info.get('CFBundleShortVersionString') == '1.13.1'
            and info.get('CFBundleSupportedPlatforms') == ['iPhoneOS']
            and info.get('SHIMPathRedirects', {}).get('/LiesofP/Content') == 'Documents/Content',
            'Unexpected signed app identity, version, platform or content path.')
    allowed = {'LiesofP', 'Info.plist', 'embedded.mobileprovision', '_CodeSignature/CodeResources',
               'Metal-cpp-LICENSE.txt', 'Assets.car'}
    allowed.update('Mac/Contents/' + f for f in inventory(source)
                   if not f.startswith(CONTENT + '/') and f not in
                   ('Info.plist', 'MacOS/LiesofP', '_CodeSignature/CodeResources'))
    for name in files:
        require(name in allowed or re.fullmatch(r'Frameworks/libShim_[A-Za-z0-9_]+\.dylib|AppIcon[0-9@x~a-z]+\.png', name),
                f'Unexpected file in app: {name}')
    icon = info['CFBundleIcons']['CFBundlePrimaryIcon']
    require(icon['CFBundleIconName'] == 'AppIcon' and files.get('Assets.car') and
            files.get(icon['CFBundleIconFiles'][0] + '@2x.png'), 'Missing app icon.')
    profile_identity(APP / 'embedded.mobileprovision', bid, team, udid)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', APP], check=True)
    ent = plistlib.loads(subprocess.check_output(
        ['codesign', '-d', '--entitlements', '-', '--xml', APP], stderr=subprocess.PIPE))
    require(ent.get('application-identifier') == f'{team}.{bid}'
            and ent.get('com.apple.developer.team-identifier') == team
            and ent.get('get-task-allow') is True and all(ent.get(k) is True for k in CAPS),
            'Signed app lacks the expected development identity or memory entitlements.')
    bins = [APP / 'LiesofP', *APP.rglob('*.dylib')]
    for binary in bins:
        require(subprocess.check_output(['lipo', '-archs', binary], text=True).strip() == 'arm64'
                and re.search(r'platform\s+IOS\b', subprocess.check_output(['vtool', '-show-build', binary], text=True)),
                f'Not an arm64 iOS binary: {binary}')
    print('Verified signed iOS app and', len(bins), 'arm64 binaries.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', default='all',
                        choices=('source', 'provision', 'identity', 'app', 'install', 'assets', 'all'))
    parser.add_argument('--profile', type=Path, help='Newly generated profile to validate before installing it')
    args = parser.parse_args()
    check_outputs()
    if args.check in ('source', 'assets', 'all', 'app', 'install'):
        source = game_source()
        if args.check in ('assets', 'all'):
            check_content(source, deep=True)
        if args.check in ('source', 'assets'):
            return
    bid = bundle_id()
    team = setting('TEAM', '[A-Z0-9]{10}')
    udid = device_id() if args.check in ('provision', 'install') or os.environ.get('UDID') else None
    if args.check == 'provision':
        return
    if args.check == 'identity':
        print(profile_identity(args.profile or BUILD / 'profiles' / (bid + '.mobileprovision'), bid, team, udid))
        return
    check_app(source, bid, team, udid)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError, plistlib.InvalidFileException, subprocess.SubprocessError) as error:
        sys.exit(f'Verification stopped. {error}')
