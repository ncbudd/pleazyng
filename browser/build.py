#!/usr/bin/env python3
"""Build the browser client from the same locked dependencies as the TV player."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
VEGA = ROOT / "vega"


def build(out):
    out.mkdir(parents=True, exist_ok=False)
    html = (VEGA / "web/index.html").read_text(encoding="utf-8")
    html = html.replace('<html lang="en">', '<html lang="en" data-edition="browser">')
    css = (ROOT / "browser/player.css").read_text(encoding="utf-8")
    art = ROOT / "assets/branding/web"

    def png_url(filename):
        return "data:image/png;base64," + b64encode((art / filename).read_bytes()).decode()

    # Embed the header and tab icons so the offline shell keeps them and its
    # revision changes with the artwork. Use the compact ribbon for small tabs.
    css += ('header::before {content:"";width:2.5rem;height:2.5rem;flex:none;'
            f'background:url({png_url("app-icon-dark-192.png")}) center/contain no-repeat}}')
    links = [f'<link rel="apple-touch-icon" sizes="180x180" href="{png_url("app-icon-180.png")}">']
    for appearance in ("light", "dark"):
        for edge in (16, 32, 48):
            url = png_url(f"favicon-{appearance}-{edge}.png")
            links.append(f'<link rel="icon" type="image/png" sizes="{edge}x{edge}" '
                         f'media="(prefers-color-scheme: {appearance})" href="{url}">')
    html = html.replace("</head>", "\n    ".join(links) + "\n  </head>")
    (out / "favicon.ico").write_bytes((art / "favicon.ico").read_bytes())
    html = html.replace("</style>", css + "</style>")
    policy = ("default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; "
              "img-src 'self' data:; media-src https: blob:; connect-src 'self' https: blob: "
              "wss://na.relay.openwatch.party wss://eu.relay.openwatch.party wss://asia.relay.openwatch.party; "
              "worker-src 'self' blob:; base-uri 'none'; form-action 'none'")
    html = html.replace("<title>Pleazyng</title>",
                        f'<meta http-equiv="Content-Security-Policy" content="{policy}" />\n    <title>Pleazyng</title>')
    (out / "index.html").write_text(html, encoding="utf-8")
    subprocess.run([VEGA / "node_modules/.bin/esbuild", ROOT / "browser/entry.js", "--bundle", "--minify",
                    "--format=iife", "--target=chrome109", f"--outfile={out / 'bundle.js'}"], check=True)
    subprocess.run([VEGA / "node_modules/.bin/esbuild", ROOT / "browser/worker.js", "--bundle", "--minify",
                    "--format=iife", "--target=chrome109", f"--outfile={out / 'worker.js'}"], check=True)
    worker = (out / "worker.js").read_text(encoding="utf-8")
    revision = sha256(html.encode() + (out / "bundle.js").read_bytes() + worker.encode()).hexdigest()
    (out / "sax-LICENSE.md").write_bytes((VEGA / "node_modules/sax/LICENSE.md").read_bytes())
    (out / "worker.js").write_text(worker.replace("__PLAYER_REVISION__", revision), encoding="utf-8")
    (out / "mediabunny-LICENSE.txt").write_bytes((VEGA / "node_modules/mediabunny/LICENSE").read_bytes())
    (out / "README.md").write_bytes((ROOT / "browser/README.md").read_bytes())
    (out / "LICENSE").write_bytes((ROOT / "LICENSE").read_bytes())
    with ZipFile(out.with_suffix(".zip"), "x") as archive:
        for file in sorted(out.iterdir()):
            archive.writestr(ZipInfo(file.name), file.read_bytes(), compress_type=ZIP_DEFLATED)


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve())
