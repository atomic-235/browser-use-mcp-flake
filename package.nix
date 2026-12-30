{
  lib,
  stdenvNoCC,
  writeShellApplication,
  coreutils,
  openssl,
  chromium,
  curl,
  cacert,
}:

let
  data = builtins.fromJSON (builtins.readFile ./version.json);
  system = stdenvNoCC.hostPlatform.system;

  asset =
    {
      x86_64-linux = "browser-use-mcp-linux-x86_64";
    }
    .${system} or (throw "browser-use-mcp: no release bundle for ${system}");

  url = "https://github.com/atomic-235/browser-use-mcp-flake/releases/download/v${data.version}/${asset}";

  # Self-extracting bundle (arx) with the Python 3.12 venv, so consumers do not
  # build Browser Use locally. Chromium stays a consumer nixpkgs dependency: its
  # closure is ~1.7 GiB, far too large to embed in the release asset.
  bundle = stdenvNoCC.mkDerivation {
    name = "browser-use-mcp-${data.version}-${asset}";

    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = data.assets.${system};
    unsafeDiscardReferences = true;

    nativeBuildInputs = [ curl ];

    buildCommand = ''
      export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt
      curl -fsSL --cacert "$SSL_CERT_FILE" -o "$out" ${lib.escapeShellArg url}
    '';
  };

  runtime = stdenvNoCC.mkDerivation {
    pname = "browser-use-runtime";
    version = data.version;

    src = bundle;
    dontUnpack = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 "$src" "$out/bin/browser-use-runtime"
      runHook postInstall
    '';
  };

  browserUseMcp = writeShellApplication {
    name = "browser-use-mcp";
    runtimeInputs = [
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
        spki="$(${openssl}/bin/openssl x509 -in "$ca" -pubkey -noout |
          ${openssl}/bin/openssl pkey -pubin -outform der |
          ${openssl}/bin/openssl dgst -sha256 -binary |
          ${coreutils}/bin/base64 -w0)"
        args+=("--ignore-certificate-errors-spki-list=$spki")
      fi

      ${chromium}/bin/chromium "''${args[@]}" about:blank >"$chrome_log" 2>&1 &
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
      export BH_CHROME_PATH="${chromium}/bin/chromium"
      export CHROME_PATH="${chromium}/bin/chromium"
      export BROWSER_USE_OFFLINE=1
      export BROWSER_USE_NO_UPDATE_CHECK=1
      unset BROWSER_USE_API_KEY
      # Never let a caller's Python environment leak into the bundled runtime.
      unset PYTHONPATH PYTHONHOME

      ${runtime}/bin/browser-use-runtime --cli-mcp <&0 &
      mcp_pid=$!
      status=0
      wait "$mcp_pid" || status=$?
      exit "$status"
    '';
  };
in
stdenvNoCC.mkDerivation {
  pname = "browser-use-mcp";
  version = data.version;

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 ${browserUseMcp}/bin/browser-use-mcp "$out/bin/browser-use-mcp"
    runHook postInstall
  '';

  meta = with lib; {
    description = "Secure local Browser Use MCP wrapper with nixpkgs Chromium";
    homepage = "https://github.com/atomic-235/browser-use-mcp-flake";
    license = licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "browser-use-mcp";
  };
}
