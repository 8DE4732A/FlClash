#!/usr/bin/env python3
import argparse
import os
import re
import shutil
import sys
import uuid
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape


def replace_exact(path: Path, old: str, new: str, *, expected_count: int = 1) -> None:
    content = path.read_text(encoding="utf-8")
    count = content.count(old)
    if count != expected_count:
        raise RuntimeError(
            f"{path}: expected {expected_count} match(es) for {old!r}, found {count}"
        )
    path.write_text(content.replace(old, new), encoding="utf-8")


def replace_regex(
    path: Path,
    pattern: str,
    replacement: str,
    *,
    expected_count: int = 1,
    flags: int = 0,
) -> None:
    content = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, content, flags=flags)
    if count != expected_count:
        raise RuntimeError(
            f"{path}: expected {expected_count} regex match(es) for {pattern!r}, found {count}"
        )
    path.write_text(updated, encoding="utf-8")


def sanitize_dart_single_quoted(value: str) -> str:
    return value.replace("\\", "\\\\").replace("'", "\\'")


def sanitize_double_quoted(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def sanitize_file_prefix(app_name: str) -> str:
    prefix = re.sub(r"[^A-Za-z0-9._-]+", "", app_name)
    return prefix or "App"


def sanitize_cmake_name(value: str) -> str:
    name = re.sub(r"[^A-Za-z0-9_]+", "_", value)
    return name or "App"


def pbxproj_string(value: str) -> str:
    if re.fullmatch(r"[A-Za-z0-9._$()/]+", value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def xml_attribute(value: str) -> str:
    return xml_escape(value, {'"': "&quot;"})


def yaml_scalar(value: str) -> str:
    if re.fullmatch(r"[A-Za-z0-9._-]+", value):
        return value
    return "'" + value.replace("'", "''") + "'"


def copy_custom_icons(root: Path, icon_dir: Path) -> None:
    if not icon_dir.exists():
        raise RuntimeError(f"icon directory not found: {icon_dir}")
    res_dir = root / "android/app/src/main/res"
    copied = 0
    for item in icon_dir.rglob("*"):
        if not item.is_file():
            continue
        rel = item.relative_to(icon_dir)
        target = res_dir / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(item, target)
        copied += 1
    print(f"copied {copied} custom icon file(s) from {icon_dir}")


def rebrand_common(
    root: Path,
    *,
    app_name: str,
    repository: str | None,
) -> str:
    dart_name = sanitize_dart_single_quoted(app_name)
    file_prefix = sanitize_file_prefix(app_name)

    constant_dart = root / "lib/common/constant.dart"
    replace_exact(
        constant_dart,
        "const appName = 'FlClash';",
        f"const appName = '{dart_name}';",
    )
    if repository:
        replace_exact(
            constant_dart,
            "const repository = 'chen08209/FlClash';",
            f"const repository = '{sanitize_dart_single_quoted(repository)}';",
        )

    replace_exact(
        root / "lib/common/release_asset.dart",
        "const releaseFilePrefix = 'FlClash';",
        f"const releaseFilePrefix = '{sanitize_dart_single_quoted(file_prefix)}';",
    )
    return file_prefix


def rebrand_android(
    root: Path,
    *,
    app_id: str,
    app_name: str,
    file_prefix: str,
    remove_install_packages: bool,
    remove_clash_schemes: bool,
    icon_dir: Path | None,
) -> None:
    kotlin_name = sanitize_double_quoted(app_name)
    xml_name = xml_escape(app_name)

    replace_exact(
        root / "android/app/build.gradle.kts",
        'applicationId = "com.follow.clash"',
        f'applicationId = "{app_id}"',
    )

    strings_xml = root / "android/common/src/main/res/values/strings.xml"
    replace_exact(
        strings_xml,
        '<string name="app_name">FlClash</string>',
        f'<string name="app_name">{xml_name}</string>',
    )
    replace_exact(
        strings_xml,
        '<string name="service_channel_name">FlClash Service</string>',
        f'<string name="service_channel_name">{xml_name} Service</string>',
    )

    replace_exact(
        root / "android/app/src/debug/AndroidManifest.xml",
        'android:label="FlClash Debug"',
        f'android:label="{xml_name} Debug"',
        expected_count=2,
    )

    global_state = (
        root / "android/common/src/main/java/com/follow/clash/common/GlobalState.kt"
    )
    replace_exact(
        global_state,
        'const val NOTIFICATION_CHANNEL = "FlClash"',
        f'const val NOTIFICATION_CHANNEL = "{kotlin_name}"',
    )
    replace_exact(
        global_state,
        'Log.d("FlClash", text)',
        f'Log.d("{kotlin_name}", text)',
    )

    replace_exact(
        root
        / "android/service/src/main/java/com/follow/clash/service/models/NotificationParams.kt",
        'val title: String = "FlClash",',
        f'val title: String = "{kotlin_name}",',
    )
    replace_exact(
        root
        / "android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt",
        'setContentTitle("FlClash")',
        f'setContentTitle("{kotlin_name}")',
    )
    replace_exact(
        root / "android/app/src/main/kotlin/com/follow/clash/models/State.kt",
        'val currentProfileName: String = "FlClash",',
        f'val currentProfileName: String = "{kotlin_name}",',
    )

    manifest = root / "android/app/src/main/AndroidManifest.xml"
    if remove_install_packages:
        replace_regex(
            manifest,
            r'^[ \t]*<uses-permission android:name="android\.permission\.REQUEST_INSTALL_PACKAGES" />\r?\n',
            "",
            flags=re.MULTILINE,
        )

    if remove_clash_schemes:
        replace_regex(
            manifest,
            r'[ \t]*<intent-filter>\s*'
            r'<action android:name="android\.intent\.action\.VIEW" />\s*'
            r'<category android:name="android\.intent\.category\.DEFAULT" />\s*'
            r'<category android:name="android\.intent\.category\.BROWSABLE" />\s*'
            r'<data android:scheme="clash" />\s*'
            r'<data android:scheme="clashmeta" />\s*'
            r'<data android:scheme="flclash" />\s*'
            r'<data android:host="install-config" />\s*'
            r'</intent-filter>\r?\n',
            "",
        )

    if icon_dir is not None:
        copy_custom_icons(root, icon_dir)

    print(
        f"rebranded Android: app_id={app_id}, prefix={file_prefix}, "
        f"remove_install_packages={remove_install_packages}, "
        f"remove_clash_schemes={remove_clash_schemes}"
    )


def rebrand_windows(
    root: Path,
    *,
    app_id: str,
    app_name: str,
    file_prefix: str,
    repository: str | None,
) -> None:
    cmake = root / "windows/CMakeLists.txt"
    replace_exact(
        cmake,
        "project(FlClash LANGUAGES CXX)",
        f"project({sanitize_cmake_name(file_prefix)} LANGUAGES CXX)",
    )
    replace_exact(
        cmake,
        'set(BINARY_NAME "FlClash")',
        f'set(BINARY_NAME "{file_prefix}")',
    )

    replace_exact(
        root / "windows/runner/main.cpp",
        'if (!window.Create(L"FlClash", origin, size))',
        f'if (!window.Create(L"{sanitize_double_quoted(app_name)}", origin, size))',
    )

    rc = root / "windows/runner/Runner.rc"
    replace_exact(
        rc,
        'VALUE "FileDescription", "FlClash" "\\0"',
        f'VALUE "FileDescription", "{sanitize_double_quoted(app_name)}" "\\0"',
    )
    replace_exact(
        rc,
        'VALUE "InternalName", "clash" "\\0"',
        f'VALUE "InternalName", "{sanitize_double_quoted(file_prefix)}" "\\0"',
    )
    replace_exact(
        rc,
        'VALUE "OriginalFilename", "FlClash.exe" "\\0"',
        f'VALUE "OriginalFilename", "{file_prefix}.exe" "\\0"',
    )
    # path_provider names the Windows data directories after ProductName.
    replace_exact(
        rc,
        'VALUE "ProductName", "clash" "\\0"',
        f'VALUE "ProductName", "{sanitize_double_quoted(file_prefix)}" "\\0"',
    )

    make_config = root / "windows/packaging/exe/make_config.yaml"
    guid = str(
        uuid.uuid5(uuid.NAMESPACE_URL, f"flclash-rebrand:{app_id}")
    ).upper()
    replace_exact(
        make_config,
        "app_id: 728B3532-C74B-4870-9068-BE70FE12A3E6",
        f"app_id: {guid}",
    )
    replace_exact(make_config, "app_name: FlClash", f"app_name: {yaml_scalar(app_name)}")
    replace_exact(
        make_config,
        "display_name: FlClash",
        f"display_name: {yaml_scalar(app_name)}",
    )
    replace_exact(
        make_config,
        "executable_name: FlClash.exe",
        f"executable_name: {file_prefix}.exe",
    )
    if repository:
        publisher = repository.split("/", 1)[0]
        replace_exact(
            make_config,
            "publisher: chen08209",
            f"publisher: {yaml_scalar(publisher)}",
        )
        replace_exact(
            make_config,
            "publisher_url: https://github.com/chen08209/FlClash",
            f"publisher_url: https://github.com/{repository}",
        )

    iss = root / "windows/packaging/exe/inno_setup.iss"
    replace_exact(
        iss,
        "Get-Process -Name FlClash,FlClashCore,FlClashHelperService",
        f"Get-Process -Name {file_prefix},FlClashCore,FlClashHelperService",
    )
    replace_exact(
        iss,
        "ExpandConstant('{userappdata}\\com.follow\\clash')",
        f"ExpandConstant('{{userappdata}}\\com.follow\\{file_prefix}')",
    )
    replace_exact(
        iss,
        "ExpandConstant('{localappdata}\\com.follow\\clash')",
        f"ExpandConstant('{{localappdata}}\\com.follow\\{file_prefix}')",
    )

    print(
        f"rebranded Windows: app_id={app_id}, app_name={app_name}, "
        f"executable={file_prefix}.exe"
    )


def rebrand_macos(root: Path, *, app_id: str, app_name: str) -> None:
    app_info = root / "macos/Runner/Configs/AppInfo.xcconfig"
    replace_exact(
        app_info,
        "PRODUCT_NAME = FlClash",
        f"PRODUCT_NAME = {app_name}",
    )
    replace_exact(
        app_info,
        "PRODUCT_BUNDLE_IDENTIFIER = com.follow.clash",
        f"PRODUCT_BUNDLE_IDENTIFIER = {app_id}",
    )

    pbxproj = root / "macos/Runner.xcodeproj/project.pbxproj"
    replace_exact(
        pbxproj,
        "INFOPLIST_KEY_CFBundleDisplayName = FlClash;",
        f"INFOPLIST_KEY_CFBundleDisplayName = {pbxproj_string(app_name)};",
        expected_count=3,
    )
    replace_exact(
        pbxproj,
        "PRODUCT_BUNDLE_IDENTIFIER = com.follow.flClash.RunnerTests;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {app_id}.RunnerTests;",
        expected_count=3,
    )
    replace_exact(
        pbxproj,
        "PRODUCT_BUNDLE_IDENTIFIER = com.follow.clash.debug;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {app_id}.debug;",
    )
    replace_exact(
        pbxproj,
        "path = FlClash.app;",
        f"path = {pbxproj_string(app_name + '.app')};",
    )

    replace_exact(
        root / "macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme",
        'BuildableName = "FlClash.app"',
        f'BuildableName = "{xml_attribute(app_name)}.app"',
        expected_count=5,
    )

    dmg = root / "macos/packaging/dmg/make_config.yaml"
    replace_exact(dmg, "title: FlClash", f"title: {yaml_scalar(app_name)}")
    replace_exact(
        dmg,
        "path: FlClash.app",
        f"path: {yaml_scalar(app_name + '.app')}",
    )

    print(f"rebranded macOS: app_id={app_id}, app_name={app_name}")


def rebrand(
    root: Path,
    *,
    platform: str,
    app_id: str,
    app_name: str,
    repository: str | None,
    remove_install_packages: bool,
    remove_clash_schemes: bool,
    icon_dir: Path | None,
) -> None:
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+", app_id):
        raise RuntimeError(f"invalid applicationId: {app_id!r}")

    file_prefix = rebrand_common(
        root,
        app_name=app_name,
        repository=repository,
    )
    if platform in ("android", "all"):
        rebrand_android(
            root,
            app_id=app_id,
            app_name=app_name,
            file_prefix=file_prefix,
            remove_install_packages=remove_install_packages,
            remove_clash_schemes=remove_clash_schemes,
            icon_dir=icon_dir,
        )
    if platform in ("windows", "all"):
        rebrand_windows(
            root,
            app_id=app_id,
            app_name=app_name,
            file_prefix=file_prefix,
            repository=repository,
        )
    if platform in ("macos", "all"):
        rebrand_macos(root, app_id=app_id, app_name=app_name)

    print(f"rebranded {platform} with app_name={app_name}, prefix={file_prefix}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Apply non-invasive rebrand patches before CI packaging."
    )
    parser.add_argument(
        "--platform",
        required=True,
        choices=("android", "windows", "macos", "common", "all"),
        help="Platform whose files to patch; common patches only the Dart identity",
    )
    parser.add_argument(
        "--app-id",
        required=True,
        help="Android applicationId and macOS bundle identifier",
    )
    parser.add_argument("--app-name", required=True, help="Display app name")
    parser.add_argument(
        "--repository",
        default=None,
        help="GitHub repository owner/name for in-app update checks",
    )
    parser.add_argument(
        "--keep-install-packages",
        action="store_true",
        help="Keep REQUEST_INSTALL_PACKAGES permission on Android",
    )
    parser.add_argument(
        "--keep-clash-schemes",
        action="store_true",
        help="Keep clash/clashmeta/flclash deep-link schemes on Android",
    )
    parser.add_argument(
        "--icon-dir",
        type=Path,
        default=None,
        help="Optional directory overriding android/app/src/main/res icons",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    root = Path(__file__).resolve().parents[2]
    if not (root / "pubspec.yaml").exists():
        raise RuntimeError(f"unexpected repository root: {root}")
    rebrand(
        root,
        platform=args.platform,
        app_id=args.app_id,
        app_name=args.app_name,
        repository=args.repository or os.environ.get("GITHUB_REPOSITORY"),
        remove_install_packages=not args.keep_install_packages,
        remove_clash_schemes=not args.keep_clash_schemes,
        icon_dir=args.icon_dir,
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"rebrand error: {exc}", file=sys.stderr)
        raise SystemExit(1)
