#!/usr/bin/env python3
"""Sube un .aab FIRMADO a una pista de Google Play por la API (cuenta de servicio de la máquina).

Corre en el box (ahí viven la llave de subida y la cuenta de servicio). No imprime ningún secreto.
Uso: subir-play.py <archivo.aab> [--pista internal] [--notas "texto"] [--seco]
  --seco   abre la edición, valida, sube el .aab y la borra sin confirmar (no publica nada).
Token: gcloud de la máquina (CLOUDSDK_CONFIG=~/.config/google-cloud/gcloud-maquina).
"""
import argparse, json, os, subprocess, sys, time, urllib.error, urllib.request

PKG = "ai.sociovirtual.mi"
API = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}"
UP = f"https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/{PKG}"


def token():
    env = dict(os.environ, CLOUDSDK_CONFIG=os.path.expanduser("~/.config/google-cloud/gcloud-maquina"))
    return subprocess.check_output(
        ["gcloud", "auth", "print-access-token", "--scopes=https://www.googleapis.com/auth/androidpublisher"],
        env=env, stderr=subprocess.DEVNULL, text=True).strip()


def pedir(metodo, url, cuerpo=None, tipo="application/json", tok=None, intentos=4):
    datos = cuerpo if isinstance(cuerpo, (bytes, type(None))) else json.dumps(cuerpo).encode()
    for i in range(intentos):
        r = urllib.request.Request(url, data=datos, method=metodo,
                                   headers={"Authorization": f"Bearer {tok}", "Content-Type": tipo})
        try:
            with urllib.request.urlopen(r, timeout=600) as resp:
                txt = resp.read().decode()
                return json.loads(txt) if txt else {}
        except urllib.error.HTTPError as e:
            txt = e.read().decode()[:600]
            if e.code >= 500 and i < intentos - 1:  # Play da 503 a veces al confirmar: se reintenta
                print(f"  {metodo} {e.code}, reintento {i + 1}", file=sys.stderr); time.sleep(5 * (i + 1)); continue
            sys.exit(f"{metodo} {url.split(PKG)[-1]} -> {e.code}: {txt}")


def main():
    a = argparse.ArgumentParser()
    a.add_argument("aab"); a.add_argument("--pista", default="internal")
    a.add_argument("--notas", default=""); a.add_argument("--seco", action="store_true")
    o = a.parse_args()
    tok = token()
    ed = pedir("POST", f"{API}/edits", {}, tok=tok)["id"]
    print(f"edición {ed}")
    try:
        with open(o.aab, "rb") as f:
            b = pedir("POST", f"{UP}/edits/{ed}/bundles?uploadType=media", f.read(), "application/octet-stream", tok)
        vc = b["versionCode"]; print(f"subido versionCode {vc} sha256 {b.get('sha256', '')[:16]}")
        if o.seco:
            pedir("DELETE", f"{API}/edits/{ed}", tok=tok); print("seco: edición borrada, nada publicado"); return
        rel = {"versionCodes": [str(vc)], "status": "completed"}
        if o.notas:
            rel["releaseNotes"] = [{"language": "es-419", "text": o.notas[:500]}]
        pedir("PUT", f"{API}/edits/{ed}/tracks/{o.pista}", {"track": o.pista, "releases": [rel]}, tok=tok)
        pedir("POST", f"{API}/edits/{ed}:commit", tok=tok)
        print(f"confirmado en la pista {o.pista}")
    except SystemExit:
        try: pedir("DELETE", f"{API}/edits/{ed}", tok=tok, intentos=1)
        except SystemExit: pass
        raise
    # verificación: se lee la pista de nuevo
    ed2 = pedir("POST", f"{API}/edits", {}, tok=tok)["id"]
    t = pedir("GET", f"{API}/edits/{ed2}/tracks/{o.pista}", tok=tok)
    pedir("DELETE", f"{API}/edits/{ed2}", tok=tok)
    print("pista ahora:", json.dumps([{k: r.get(k) for k in ("name", "versionCodes", "status")} for r in t.get("releases", [])], ensure_ascii=False))


if __name__ == "__main__":
    main()
