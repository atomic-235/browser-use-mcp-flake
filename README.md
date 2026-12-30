# browser-use-mcp

Secure local wrapper around [Browser Use](https://docs.browser-use.com/open-source/mcp)
(`browser-use --cli-mcp`), serving MCP over stdio against a dedicated
nixpkgs Chromium instance.

The heavy part — the pinned Browser Use Python 3.12 environment (`browser-use==1.0.9`
from `uv.lock`) — is built by CI, bundled to arx, and published as a GitHub release
asset. `package.nix` fetches that asset, so consumers do not build uv2nix packages
locally. Chromium stays a consumer nixpkgs dependency because its closure is ~1.7 GiB.

- Browser Use is pinned to `browser-use==1.0.9` in a uv2nix Python environment
  built in `unbundled.nix`; `package.nix` installs the published runtime bundle.
- The wrapper launches `${pkgs.chromium}/bin/chromium` directly (never
  `browser-use install`, never your personal Chrome) with a temporary profile,
  sandbox enabled, headed on Wayland by default (`BROWSER_USE_HEADLESS=1` for
  headless), and the nono proxy CA SPKI flag when available.
- `BU_CDP_URL` is set to that isolated Chromium's loopback CDP endpoint and
  `BU_NAME` is unique per process so the browser-harness daemon never reuses
  the user's Chrome connection.
- Chromium updates with nixpkgs on `nix flake update` + rebuild.
- Telemetry/update checks are disabled (`BROWSER_USE_OFFLINE=1`,
  `BROWSER_USE_NO_UPDATE_CHECK=1`), `BROWSER_USE_API_KEY` is unset, and
  `PYTHONPATH`/`PYTHONHOME` are cleared so a caller's Python environment cannot
  shadow the bundled venv's packages.

## Packages

| Attribute | Contents |
|---|---|
| `packages.<system>.default` | published runtime bundle + local wrapper |
| `packages.<system>.browser-use-mcp` | alias of `default` |
| `packages.<system>.unbundled` | uv2nix Python runtime that CI bundles |

`overlays.default` provides `pkgs.browser-use-mcp`.

## Use

```sh
mcp-modern-proxy -- browser-use-mcp
```

In OpenCode:

```jsonc
{
  "mcp": {
    "servers": {
      "browser-use": {
        "type": "local",
        "command": ["mcp-modern-proxy", "--", "browser-use-mcp"],
        "cwd": "~",
        "pool": true
      }
    }
  }
}
```

## Updates

CI runs on every push to `main` that touches `pyproject.toml`, `uv.lock`, or
the packaging: it reads the version from `pyproject.toml`, skips when
`v<version>` already exists (override with `workflow_dispatch` and
`force=true`), builds and bundles the Python runtime, uploads
`browser-use-mcp-linux-x86_64`, records its hash in `version.json`, verifies
`.#default` consumes it, then commits and force-moves `v<version>` and `latest`.
