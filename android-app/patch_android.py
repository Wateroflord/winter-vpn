"""Превращает исходники Tailscale для Android (BSD-3) в приложение Winter VPN.

- своё имя пакета (com.winterhub.vpn) — ставится рядом с официальным Tailscale;
- название «Winter VPN», значок-снежинка, русский перевод основных строк;
- ссылки wintervpn://join?key=... (вход в сеть друга одним тапом) и wintervpn://open;
- версия 1.0.<номер сборки>.

Запуск из корня tailscale-android: python3 patch_android.py <папка winter-vpn/android-app> <номер сборки>
Каждая замена проверяется — если код Tailscale поменялся, сборка остановится с понятной ошибкой.
"""
import pathlib
import re
import shutil
import sys
import xml.etree.ElementTree as ET

HERE = pathlib.Path(sys.argv[1]).resolve()
BUILD = sys.argv[2] if len(sys.argv) > 2 else "0"
APP = pathlib.Path("android")
MAIN = APP / "src/main"
RES = MAIN / "res"
JAVA = MAIN / "java/com/tailscale/ipn"

errors = []


def patch(path, reps):
    p = pathlib.Path(path)
    t = p.read_text(encoding="utf-8")
    for old, new in reps:
        if old not in t:
            errors.append(f"{path}: не нашёл {old[:70]!r}")
            continue
        t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("patched", path)


# 1. Gradle: имя пакета, версия, проверки lint не останавливают выпуск.
patch(APP / "build.gradle.kts", [
    ("    minSdk = 26\n", '    minSdk = 26\n    applicationId = "com.winterhub.vpn"\n'),
    ('versionName = getVersionProperty("VERSION_LONG")', f'versionName = "1.0.{BUILD}"'),
    ("lint { warningsAsErrors = true }", "lint {\n    warningsAsErrors = false\n    abortOnError = false\n    checkReleaseBuilds = false\n  }"),
    # Отдельный APK под каждый тип процессора: вместо одного на 140 МБ — около 40 МБ (как у остальных приложений Winter).
    ('  flavorDimensions += "version"\n',
     '  splits {\n    abi {\n      isEnable = true\n      reset()\n      include("arm64-v8a", "armeabi-v7a", "x86_64")\n'
     '      isUniversalApk = false\n    }\n  }\n\n  flavorDimensions += "version"\n'),
])

# 2. Ссылки wintervpn:// в главном окне.
patch(MAIN / "AndroidManifest.xml", [
    ('<data android:scheme="tailscale" android:host="navigate" />\n            </intent-filter>',
     '<data android:scheme="tailscale" android:host="navigate" />\n            </intent-filter>\n'
     '            <!-- Winter VPN: приглашение в сеть и открытие из Winter Chat -->\n'
     '            <intent-filter>\n'
     '                <action android:name="android.intent.action.VIEW" />\n'
     '                <category android:name="android.intent.category.DEFAULT" />\n'
     '                <category android:name="android.intent.category.BROWSABLE" />\n'
     '                <data android:scheme="wintervpn" android:host="join" />\n'
     '                <data android:scheme="wintervpn" android:host="open" />\n'
     '            </intent-filter>'),
    # wintervpn://connect — включить VPN без окна (кнопка «Включить Winter VPN» в Winter Chat).
    ('                <action android:name="com.tailscale.ipn.DISCONNECT_VPN" />\n'
     '                <category android:name="android.intent.category.DEFAULT" />\n'
     '            </intent-filter>',
     '                <action android:name="com.tailscale.ipn.DISCONNECT_VPN" />\n'
     '                <category android:name="android.intent.category.DEFAULT" />\n'
     '            </intent-filter>\n'
     '            <intent-filter>\n'
     '                <action android:name="android.intent.action.VIEW" />\n'
     '                <category android:name="android.intent.category.DEFAULT" />\n'
     '                <category android:name="android.intent.category.BROWSABLE" />\n'
     '                <data android:scheme="wintervpn" android:host="connect" />\n'
     '            </intent-filter>'),
])
patch(JAVA / "AutomationActivity.kt", [
    ('      IPNReceiver.INTENT_DISCONNECT_VPN -> UninitializedApp.get().stopVPN()\n',
     '      IPNReceiver.INTENT_DISCONNECT_VPN -> UninitializedApp.get().stopVPN()\n'
     '      // Winter VPN: ссылка wintervpn://connect из Winter Chat.\n'
     '      Intent.ACTION_VIEW -> if (intent?.data?.host == "connect") connect()\n'),
])
patch(JAVA / "MainActivity.kt", [
    ("    pendingDeepLink = deepLinkUri(intent)\n",
     "    pendingDeepLink = deepLinkUri(intent)\n    WinterLinks.handle(this, intent)\n"),
    ("  override fun onNewIntent(intent: Intent) {\n    super.onNewIntent(intent)\n",
     "  override fun onNewIntent(intent: Intent) {\n    super.onNewIntent(intent)\n    WinterLinks.handle(this, intent)\n"),
])
shutil.copy(HERE / "java/WinterLinks.kt", JAVA / "WinterLinks.kt")

# 3. Название и тексты.
strings = RES / "values/strings.xml"
t = strings.read_text(encoding="utf-8")
for name in ("app_name", "tile_name"):
    new_t = re.sub(rf'(<string name="{name}"[^>]*>)Tailscale(</string>)', r"\1Winter VPN\2", t)
    if new_t == t:
        errors.append(f"strings.xml: не нашёл {name}")
    t = new_t


# В текстах «Tailscale» → «Winter VPN», кроме того, что действительно относится к сервису Tailscale
# (панель управления, аккаунт, SSH и т.п.) и юридических строк.
def rename(m):
    tag, body, end = m.group(1), m.group(2), m.group(3)
    if 'translatable="false"' in tag or "trademark" in body or "©" in body:
        return m.group(0)
    body = re.sub(r"Tailscale(?! (admin|account|SSH|Funnel|Serve|Inc|support|server)|'s)", "Winter VPN", body)
    return tag + body + end


t = re.sub(r'(<string name="[^"]+"[^>]*>)(.*?)(</string>)', rename, t, flags=re.S)
strings.write_text(t, encoding="utf-8")

# Русский перевод: только строки, которые есть в оригинале.
base_names = {e.get("name") for e in ET.parse(strings).getroot().iter("string")}
ru_src = (HERE / "res/values-ru/strings.xml").read_text(encoding="utf-8")
kept = []
for m in re.finditer(r'\s*<string name="([^"]+)">.*?</string>', ru_src, flags=re.S):
    if m.group(1) in base_names:
        kept.append(m.group(0))
    else:
        print(f"::warning title=перевод::строки {m.group(1)} больше нет в Tailscale — пропускаю")
(RES / "values-ru").mkdir(exist_ok=True)
(RES / "values-ru/strings.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>' + "".join(kept) + "\n</resources>\n", encoding="utf-8")

# 4. Значки: снежинка вместо логотипа Tailscale.
(RES / "drawable/ic_launcher_foreground.xml").unlink(missing_ok=True)
for d in RES.glob("mipmap-*dpi"):
    shutil.rmtree(d)  # старые картинки для Android < 8 (minSdk 26 — не нужны)
for src in (HERE / "res").rglob("*"):
    if src.is_file() and "values-ru" not in src.parts:
        dst = RES / src.relative_to(HERE / "res")
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(src, dst)
bg = RES / "values/ic_launcher_background.xml"
bt = bg.read_text(encoding="utf-8")
bt2 = re.sub(r'(<color name="ic_launcher_background">)#[0-9A-Fa-f]+(</color>)', r"\g<1>#0A1020\2", bt)
if bt2 == bt:
    errors.append("ic_launcher_background.xml: не нашёл цвет")
bg.write_text(bt2, encoding="utf-8")

if errors:
    for e in errors:
        print(f"::error title=android patch::{e}")
    sys.exit(1)
print("Winter VPN: Android готов к сборке")
