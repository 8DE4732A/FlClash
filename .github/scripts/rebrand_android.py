#!/usr/bin/env python3
import argparse
import os
import re
import shutil
import sys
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


def sanitize_kotlin_string(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def sanitize_file_prefix(app_name: str) -> str:
    prefix = re.sub(r"[^A-Za-z0-9._-]+", "", app_name)
    return prefix or "App"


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


def rebrand(
    root: Path,
    *,
    app_id: str,
    app_name: str,
    repository: str | None,
    remove_install_packages: bool,
    remove_clash_schemes: bool,
    icon_dir: Path | None,
) -> None:
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+", app_id):
        raise RuntimeError(f"invalid Android applicationId: {app_id!r}")

    kotlin_name = sanitize_kotlin_string(app_name)
    dart_name = sanitize_dart_single_quoted(app_name)
    xml_name = xml_escape(app_name)
    file_prefix = sanitize_file_prefix(app_name)

    replace_exact(
        root / "android/app/build.gradle.kts",
        'applicationId = "com.follow.clash"',
        f'applicationId = "{app_id}"',
    )

    strings_xml = root / "android/common/src/main/res/values/strings.xml"
    replace_exact(
        strings_xml,
        "<string name=\"app_name\">FlClash</string>",
        f"<string name=\"app_name\">{xml_name}</string>",
    )
    replace_exact(
        strings_xml,
        "<string name=\"service_channel_name\">FlClash Service</string>",
        f"<string name=\"service_channel_name\">{xml_name} Service</string>",
    )

    replace_exact(
        root / "android/app/src/debug/AndroidManifest.xml",
        'android:label="FlClash Debug"',
        f'android:label="{xml_name} Debug"',
        expected_count=2,
    )

    global_state = root / "android/common/src/main/java/com/follow/clash/common/GlobalState.kt"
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
        root / "android/service/src/main/java/com/follow/clash/service/models/NotificationParams.kt",
        'val title: String = "FlClash",',
        f'val title: String = "{kotlin_name}",',
    )
    replace_exact(
        root / "android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt",
        'setContentTitle("FlClash")',
        f'setContentTitle("{kotlin_name}")',
    )
    replace_exact(
        root / "android/app/src/main/kotlin/com/follow/clash/models/State.kt",
        'val currentProfileName: String = "FlClash",',
        f'val currentProfileName: String = "{kotlin_name}",',
    )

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
        f"rebranded Android build: app_id={app_id}, app_name={app_name}, "
        f"prefix={file_prefix}, remove_install_packages={remove_install_packages}, "
        f"remove_clash_schemes={remove_clash_schemes}"
    )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Apply non-invasive Android rebrand patches before CI packaging."
    )
    parser.add_argument("--app-id", required=True, help="Android applicationId")
    parser.add_argument("--app-name", required=True, help="Display app name")
    parser.add_argument(
        "--repository",
        default=None,
        help="GitHub repository owner/name for in-app update checks",
    )
    parser.add_argument(
        "--keep-install-packages",
        action="store_true",
        help="Keep REQUEST_INSTALL_PACKAGES permission",
    )
    parser.add_argument(
        "--keep-clash-schemes",
        action="store_true",
        help="Keep clash/clashmeta/flclash deep-link schemes",
    )
    parser.add_argument(
        "--icon-dir",
        type=Path,
        default=None,
        help="Optional directory whose mipmap-*/drawable-* files override android/app/src/main/res",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    root = Path(__file__).resolve().parents[2]
    if not (root / "pubspec.yaml").exists():
        raise RuntimeError(f"unexpected repository root: {root}")
    rebrand(
        root,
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
        print(f"rebrand_android error: {exc}", file=sys.stderr)
        raise SystemExit(1)
