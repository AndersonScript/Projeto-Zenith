# ==============================================================================
#  ZENITH — Script de Build Unificado (Windows EXE + Godot PCK + Android APK)
#  v1.30 — Sincroniza PC, Android e manifestos (latest.json / site/vercel.json)
#  sempre preservando 100% dos dados do usuário em dist/Zenith/.
# ==============================================================================
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
GODOT_CONSOLE = Path(r"C:\Godot\Godot_v4.7.1-stable_win64_console.exe")
PYTHON_VENV = Path(r"C:\Zenith\.venv\Scripts\python.exe")
GODOT_PROJ = HERE / "body" / "zenith"
GODOT_EXPORT = GODOT_PROJ / "export"
REPO_GITHUB = Path(r"C:\Zenith\_repo_github")
DOWNLOADS_APK = Path(r"C:\Users\ander\Downloads\Zenith.apk")

NOTAS_V130 = (
    "Zenith v1.30 (Etapa 1): alinhamento visual e animações ZenithUX universais, "
    "cores vivas do Estúdio em 100% do PC e celular + tema Esmeralda Zenith 1.0, "
    "GIF animado offline no celular e PC, barra inferior fixa de 5 destinos + Modo Meio padrão, "
    "painel expansível Raio-X da Zenith, Memória em 3 camadas sem fixação em assunto antigo + "
    "múltiplas conversas pesquisáveis no celular, conector de API personalizada no celular, "
    "header x-goog-api-key, boca TTS sincronizada em tempo real, microfone anti-429 e sandbox GDScript."
)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def run_step(cmd: list[str], cwd: Path, label: str) -> None:
    print(f"\n[Build Unificado] >>> {label}")
    print("$ " + " ".join(str(c) for c in cmd))
    res = subprocess.run([str(c) for c in cmd], cwd=str(cwd))
    if res.returncode != 0:
        raise RuntimeError(f"Falha na etapa '{label}' (codigo {res.returncode})")


def limpar_cache_godot() -> None:
    cache = GODOT_PROJ / ".godot" / "exported"
    if cache.exists():
        print(f"[Build Unificado] Limpando cache antigo: {cache}")
        shutil.rmtree(cache, ignore_errors=True)
    GODOT_EXPORT.mkdir(parents=True, exist_ok=True)


def exportar_godot(pular_apk: bool = False) -> tuple[Path, Path | None]:
    if not GODOT_CONSOLE.is_file():
        raise FileNotFoundError(f"Godot Console não encontrado em {GODOT_CONSOLE}")
    limpar_cache_godot()

    exe_corpo = GODOT_EXPORT / "Zenith.exe"
    pck_corpo = GODOT_EXPORT / "Zenith.pck"
    run_step(
        [GODOT_CONSOLE, "--headless", "--path", GODOT_PROJ, "--export-release", "Windows Desktop", str(exe_corpo)],
        cwd=GODOT_PROJ,
        label="Exportar Corpo Godot Windows Desktop (Zenith.exe + Zenith.pck)",
    )
    if not pck_corpo.is_file():
        raise FileNotFoundError(f"Zenith.pck não foi gerado em {pck_corpo}")
    print(f"[Build Unificado] ✓ Zenith.pck pronto ({pck_corpo.stat().st_size:,} bytes)")

    apk_out: Path | None = None
    if not pular_apk:
        apk_out = GODOT_EXPORT / "Zenith.apk"
        run_step(
            [GODOT_CONSOLE, "--headless", "--path", GODOT_PROJ, "--export-debug", "Android", str(apk_out)],
            cwd=GODOT_PROJ,
            label="Exportar APK Android (Zenith.apk)",
        )
        if not apk_out.is_file():
            raise FileNotFoundError(f"Zenith.apk não foi gerado em {apk_out}")
        print(f"[Build Unificado] ✓ Zenith.apk pronto ({apk_out.stat().st_size:,} bytes)")
    return pck_corpo, apk_out


def compilar_exe_windows() -> Path:
    py = PYTHON_VENV if PYTHON_VENV.is_file() else Path(sys.executable)
    run_step(
        [py, str(HERE / "build_exe.py")],
        cwd=HERE,
        label="Compilar Zenith.exe Windows (preservando dados do usuário em dist/Zenith/)",
    )
    dist_exe = HERE / "dist" / "Zenith" / "Zenith.exe"
    if not dist_exe.is_file():
        raise FileNotFoundError(f"Zenith.exe não encontrado em {dist_exe}")
    print(f"[Build Unificado] ✓ dist/Zenith/Zenith.exe pronto ({dist_exe.stat().st_size:,} bytes)")
    return dist_exe


def sincronizar_repo_e_manifestos(versao: str, apk_out: Path | None) -> None:
    if not REPO_GITHUB.is_dir():
        print(f"[Build Unificado] Aviso: repositório {REPO_GITHUB} não encontrado; pulando sync.")
        return

    # 1. Sincroniza scripts alterados do Godot e do Brain para _repo_github
    dst_body = REPO_GITHUB / "body" / "zenith"
    dst_brain = REPO_GITHUB / "brain"
    dst_body.mkdir(parents=True, exist_ok=True)
    dst_brain.mkdir(parents=True, exist_ok=True)

    for gd in GODOT_PROJ.glob("*.gd"):
        shutil.copy2(gd, dst_body / gd.name)
    cfg = GODOT_PROJ / "export_presets.cfg"
    if cfg.is_file():
        shutil.copy2(cfg, dst_body / cfg.name)

    for pyf in (HERE / "brain").glob("*.py"):
        shutil.copy2(pyf, dst_brain / pyf.name)

    shutil.copy2(HERE / "build_release_unificado.py", REPO_GITHUB / "build_release_unificado.py")

    # 2. Copia APK para Downloads e site/Zenith.apk
    apk_sha = ""
    apk_size = 0
    if apk_out is not None and apk_out.is_file():
        shutil.copy2(apk_out, DOWNLOADS_APK)
        site_apk = REPO_GITHUB / "site" / "Zenith.apk"
        shutil.copy2(apk_out, site_apk)
        apk_sha = sha256_file(site_apk)
        apk_size = site_apk.stat().st_size
        print(f"[Build Unificado] ✓ APK copiado para Downloads e site/Zenith.apk (SHA-256: {apk_sha[:16]}...)")

    # 3. Atualiza latest.json e site/latest.json preservando metadados do instalador/pacote
    hoje = datetime.date.today().isoformat()
    for man_path in (REPO_GITHUB / "latest.json", REPO_GITHUB / "site" / "latest.json"):
        if not man_path.is_file():
            continue
        data = json.loads(man_path.read_text(encoding="utf-8"))
        data["data"] = hoje
        data["version"] = versao
        data["notes"] = NOTAS_V130
        if apk_size > 0:
            data.setdefault("android", {})
            data["android"]["versao"] = versao
            data["android"]["arquivo"] = "Zenith.apk"
            data["android"]["url"] = f"https://projeto-zenith-five.vercel.app/Zenith.apk?v={versao}"
            data["android"]["sha256"] = apk_sha
            data["android"]["tamanho"] = apk_size
            data["android"]["notas"] = NOTAS_V130
        man_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"[Build Unificado] ✓ Manifesto atualizado: {man_path}")

    # 4. Atualiza redirects anti-cache em site/vercel.json (sem mexer em site/index.html!)
    vercel_path = REPO_GITHUB / "site" / "vercel.json"
    if vercel_path.is_file():
        vdata = json.loads(vercel_path.read_text(encoding="utf-8"))
        for r in vdata.get("redirects", []):
            if r.get("source") in ("/apk", "/android"):
                r["destination"] = f"/Zenith.apk?v={versao}"
        vercel_path.write_text(json.dumps(vdata, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"[Build Unificado] ✓ site/vercel.json atualizado para ?v={versao}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Unificado do Projeto Zenith (Windows + Android)")
    parser.add_argument("--versao", default="1.30", help="Versão a gravar nos manifestos (ex.: 1.30)")
    parser.add_argument("--pular-exe", action="store_true", help="Pula a compilação PyInstaller do Zenith.exe")
    parser.add_argument("--pular-apk", action="store_true", help="Pula o export do Zenith.apk")
    args = parser.parse_args()

    pck, apk = exportar_godot(pular_apk=args.pular_apk)
    if not args.pular_exe:
        compilar_exe_windows()
    sincronizar_repo_e_manifestos(args.versao, apk)

    print("\n" + "=" * 64)
    print(f"  ✓ BUILD UNIFICADO ZENITH v{args.versao} CONCLUÍDO COM SUCESSO!")
    print(f"  - PCK: {pck}")
    if apk:
        print(f"  - APK: {apk} (também em Downloads e site/Zenith.apk)")
    if not args.pular_exe:
        print(f"  - EXE: {HERE / 'dist' / 'Zenith' / 'Zenith.exe'} (dados locais preservados!)")
    print("=" * 64)


if __name__ == "__main__":
    main()
