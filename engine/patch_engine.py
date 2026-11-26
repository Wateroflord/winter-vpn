"""Готовит движок Winter VPN для Windows из исходников Tailscale (BSD-3).

Меняет имена, чтобы Winter VPN не путался с официальным Tailscale, если он
тоже стоит на компьютере: своя служба, свой канал связи с приложением, своя
папка с данными, свой сетевой адаптер. И по умолчанию выключает отправку
логов в Tailscale.

Запуск: python3 patch_engine.py <папка с исходниками tailscale>
Каждая замена проверяется: если в новой версии Tailscale код поменялся,
сборка остановится с понятной ошибкой, а не соберёт «полу-Winter VPN».
"""
import pathlib
import sys

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")

SERVICE = "WinterVPN"          # имя службы Windows
DATA_DIR = "Winter VPN"        # %ProgramData%\Winter VPN
ADAPTER = "Winter VPN"         # имя сетевого адаптера
PIPE = r"WinterVPN\winter-vpn"  # \\.\pipe\ProtectedPrefix\Administrators\WinterVPN\winter-vpn
GUID = "{6f3c1b2a-7d4e-4c9a-9b1e-57e2a1d0c8f4}"

PATCHES = [
    ("paths/paths.go", [
        ("WindowsProtectedPipePrefix + `Tailscale\\tailscaled`", f"WindowsProtectedPipePrefix + `{PIPE}`"),
        ('filepath.Join(os.Getenv("ProgramData"), "Tailscale", "server-state.conf")',
         f'filepath.Join(os.Getenv("ProgramData"), "{DATA_DIR}", "server-state.conf")'),
        ('filepath.Join(os.Getenv("LocalAppData"), "Tailscale", "server-state.conf")',
         f'filepath.Join(os.Getenv("LocalAppData"), "{DATA_DIR}", "server-state.conf")'),
    ]),
    ("cmd/tailscaled/tailscaled_windows.go", [
        ('const serviceName = "Tailscale"', f'const serviceName = "{SERVICE}"'),
    ]),
    ("cmd/tailscaled/install_windows.go", [
        ('"Connects this computer to others on the Tailscale network."',
         '"Winter VPN: connects this computer to your friends\' Winter VPN network."'),
    ]),
    ("cmd/tailscaled/tailscaled.go", [
        ('\tcase "windows":\n\t\treturn "Tailscale"', f'\tcase "windows":\n\t\treturn "{ADAPTER}"'),
        ('flag.BoolVar(&args.disableLogs, "no-logs-no-support", false,',
         'flag.BoolVar(&args.disableLogs, "no-logs-no-support", true,'),
    ]),
    ("cmd/tailscaled/syspolicy.go", [
        ('filepath.Join(pd, "Tailscale", "syspolicy.json")', f'filepath.Join(pd, "{DATA_DIR}", "syspolicy.json")'),
    ]),
    ("net/tstun/tun_windows.go", [
        ('tun.WintunTunnelType = "Tailscale"', f'tun.WintunTunnelType = "{ADAPTER}"'),
    ]),
    ("tsconst/tsconst.go", [
        ('const WintunInterfaceGUID = "{37217669-42da-4657-a55b-0d995d328250}"', f'const WintunInterfaceGUID = "{GUID}"'),
    ]),
]


def main():
    bad = []
    for rel, reps in PATCHES:
        p = ROOT / rel
        if not p.exists():
            bad.append(f"нет файла {rel}")
            continue
        t = p.read_text(encoding="utf-8")
        for old, new in reps:
            if old not in t:
                bad.append(f"{rel}: не нашёл {old[:70]!r}")
                continue
            t = t.replace(old, new)
        p.write_text(t, encoding="utf-8")
        print("patched", rel)
    if bad:
        for b in bad:
            print(f"::error title=engine patch::{b}")
        sys.exit(1)


if __name__ == "__main__":
    main()
