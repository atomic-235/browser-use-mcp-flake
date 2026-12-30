{
  pkgs,
  uv2nix,
  pyproject-nix,
  pyproject-build-systems,
}:

# Built by CI, not by consumers: the resulting Python runtime is bundled to arx
# and published as the release asset that package.nix fetches.
let
  data = builtins.fromJSON (builtins.readFile ./version.json);
  workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
  overlay = workspace.mkPyprojectOverlay { sourcePreference = "wheel"; };
  python = pkgs.python312;
  pythonSet = (pkgs.callPackage pyproject-nix.build.packages { inherit python; }).overrideScope (
    pkgs.lib.composeManyExtensions [
      pyproject-build-systems.overlays.default
      overlay
    ]
  );
  venv = pythonSet.mkVirtualEnv "browser-use-env" workspace.deps.default;
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "browser-use-runtime";
  version = data.version;

  dontUnpack = true;
  nativeBuildInputs = [ pkgs.makeWrapper ];

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin"
    makeWrapper ${venv}/bin/browser-use "$out/bin/browser-use-runtime"
    runHook postInstall
  '';

  meta = with pkgs.lib; {
    description = "Pinned Browser Use Python runtime for browser-use-mcp";
    homepage = "https://github.com/atomic-235/browser-use-mcp-flake";
    license = licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "browser-use-runtime";
  };
}
