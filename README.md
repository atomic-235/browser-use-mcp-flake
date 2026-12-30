# browser-use-mcp

Secure local wrapper around [Browser Use](https://docs.browser-use.com/open-source/mcp)
(`browser-use --cli-mcp`), serving MCP over stdio against a dedicated
nixpkgs Chromium instance.

- Browser Use is pinned to `browser-use==1.0.9` in a uv2nix Python environment.
- The wrapper launches `${pkgs.chromium}/bin/chromium` directly (never
  `browser-use install`, never your personal Chrome) with a temporary profile,
  sandbox enabled, headed on Wayland by default (`BROWSER_USE_HEADLESS=1` for
  headless), and the nono proxy CA SPKI flag when available.
- `BU_CDP_URL` is set to that isolated Chromium's loopback CDP endpoint and
  `BU_NAME` is unique per process so the browser-harness daemon never reuses
  the user's Chrome connection.
- Chromium updates with nixpkgs on `nix flake update` + rebuild; the flake
  check asserts the wrapper contains the exact `${pkgs.chromium}` store path.
- Telemetry/update checks are disabled (`BROWSER_USE_OFFLINE=1`,
  `BROWSER_USE_NO_UPDATE_CHECK=1`), `BROWSER_USE_API_KEY` is unset, and
  `PYTHONPATH`/`PYTHONHOME` are cleared so a caller's Python environment cannot
  shadow the pinned venv's packages.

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

## Build

```sh
nix build .#default
nix flake check
```
