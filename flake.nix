{
  description = "Secure local Browser Use MCP wrapper with nixpkgs Chromium";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      uv2nix,
      pyproject-nix,
      pyproject-build-systems,
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
      overlay = workspace.mkPyprojectOverlay { sourcePreference = "wheel"; };
      python = pkgs.python312;
      pythonSet =
        (pkgs.callPackage pyproject-nix.build.packages { inherit python; })
        .overrideScope (
          pkgs.lib.composeManyExtensions [
            pyproject-build-systems.overlays.default
            overlay
          ]
        );
      venv = pythonSet.mkVirtualEnv "browser-use-env" workspace.deps.default;

      browserUseMcp = pkgs.writeShellApplication {
        name = "browser-use-mcp";
        runtimeInputs = with pkgs; [
          coreutils
          openssl
        ];
        text = ''
          set -euo pipefail

          profile="$(mktemp -d "''${TMPDIR:-/tmp}/browser-use-mcp.XXXXXX")"
          chrome_log="$profile/chromium.log"
          chrome_pid=""
          mcp_pid=""

          # shellcheck disable=SC2329
          cleanup() {
            trap - EXIT INT TERM HUP
            if [ -n "$mcp_pid" ] && kill -0 "$mcp_pid" 2>/dev/null; then
              kill "$mcp_pid" 2>/dev/null || true
            fi
            if [ -n "$chrome_pid" ] && kill -0 "$chrome_pid" 2>/dev/null; then
              kill "$chrome_pid" 2>/dev/null || true
            fi
            if [ -n "$mcp_pid" ]; then
              wait "$mcp_pid" 2>/dev/null || true
            fi
            if [ -n "$chrome_pid" ]; then
              wait "$chrome_pid" 2>/dev/null || true
            fi
            rm -rf "$profile"
          }
          trap cleanup EXIT INT TERM HUP

          args=(
            "--user-data-dir=$profile/profile"
            "--remote-debugging-port=0"
            "--remote-allow-origins=*"
            "--no-first-run"
            "--no-default-browser-check"
            "--disable-dev-shm-usage"
            "--password-store=basic"
            "--disable-features=Translate,MediaRouter"
          )

          if [ "''${BROWSER_USE_HEADLESS:-0}" = "1" ]; then
            args+=("--headless=new")
          else
            export OZONE_PLATFORM=wayland
            export WAYLAND_DISPLAY="''${WAYLAND_DISPLAY:-wayland-1}"
            export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
            args+=("--ozone-platform=wayland" "--class=browser-use")
          fi

          ca=/var/lib/nono/ca.crt
          if [ -r "$ca" ]; then
            spki="$(${pkgs.openssl}/bin/openssl x509 -in "$ca" -pubkey -noout |
              ${pkgs.openssl}/bin/openssl pkey -pubin -outform der |
              ${pkgs.openssl}/bin/openssl dgst -sha256 -binary |
              ${pkgs.coreutils}/bin/base64 -w0)"
            args+=("--ignore-certificate-errors-spki-list=$spki")
          fi

          ${pkgs.chromium}/bin/chromium "''${args[@]}" about:blank >"$chrome_log" 2>&1 &
          chrome_pid=$!

          port=""
          for _ in $(seq 1 100); do
            if [ -s "$profile/profile/DevToolsActivePort" ]; then
              port="$(head -n1 "$profile/profile/DevToolsActivePort")"
              break
            fi
            if ! kill -0 "$chrome_pid" 2>/dev/null; then
              echo "browser-use-mcp: Chromium exited before exposing CDP" >&2
              cat "$chrome_log" >&2
              exit 1
            fi
            sleep 0.05
          done
          if [ -z "$port" ]; then
            echo "browser-use-mcp: Chromium did not expose a CDP port" >&2
            cat "$chrome_log" >&2
            exit 1
          fi

          # Bind Browser Use to this isolated, patched Chromium only.
          export BU_CDP_URL="http://127.0.0.1:$port"
          export BU_NAME="browser-use-mcp-$$"
          export BH_CHROME_PATH="${pkgs.chromium}/bin/chromium"
          export CHROME_PATH="${pkgs.chromium}/bin/chromium"
          export BROWSER_USE_OFFLINE=1
          export BROWSER_USE_NO_UPDATE_CHECK=1
          unset BROWSER_USE_API_KEY
          # Never let a caller's Python environment leak into the pinned venv.
          unset PYTHONPATH PYTHONHOME

          ${venv}/bin/browser-use --cli-mcp <&0 &
          mcp_pid=$!
          status=0
          wait "$mcp_pid" || status=$?
          exit "$status"
        '';
      };
    in
    {
      packages.${system} = {
        default = browserUseMcp;
        browser-use-mcp = browserUseMcp;
      };

      checks.${system}.default = pkgs.runCommand "browser-use-mcp-check" { } ''
        grep -Fq '${pkgs.chromium}/bin/chromium' ${browserUseMcp}/bin/browser-use-mcp
        grep -Fq 'unset PYTHONPATH PYTHONHOME' ${browserUseMcp}/bin/browser-use-mcp
        ${pkgs.chromium}/bin/chromium --version >/dev/null
        mkdir -p "$out"
      '';

      overlays.default = _final: _prev: {
        browser-use-mcp = browserUseMcp;
      };
    };
}
