# Konnect: MCP server that lets Claude Code drive KiCad 10 through its IPC API.
# Upstream ships a prebuilt glibc binary; patch it for NixOS and put kicad-cli
# (exports, ERC/DRC) and a JRE (Freerouting autorouter) on its PATH.

{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  symlinkJoin,
  kicad,
  jre,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "konnect";
  version = "0.13.0";

  src = fetchurl {
    url = "https://github.com/mixelpixx/Konnect/releases/download/v${finalAttrs.version}/konnect-v${finalAttrs.version}-x86_64-unknown-linux-gnu.tar.gz";
    hash = "sha256-nJ0o59kF2OhRkzmniJAZPyUryBNJkzSbQNgOOme5NRI=";
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];
  buildInputs = [ stdenv.cc.cc.lib ];

  # Konnect resolves stock libraries via KICAD<major>_*_DIR, falling back to FHS paths
  # (/usr/share/kicad, ...) that don't exist on NixOS. KiCad's own wrapper sets these
  # only for KiCad itself, so point Konnect at the same store paths.
  installPhase =
    let
      v = "KICAD${lib.versions.major kicad.version}";
      libs = kicad.libraries;
      # Same join KiCad's wrapper builds: the user's global sym/fp-lib-table nest the
      # stock tables via ${KICAD10_TEMPLATE_DIR}/{sym,fp}-lib-table, and those files
      # ship in the symbols/footprints packages, not the templates package.
      templateDir = symlinkJoin {
        name = "KiCad_template_dir";
        paths = map (p: "${p}/share/kicad/template") [
          libs.templates
          libs.footprints
          libs.symbols
        ];
      };
    in
    ''
      runHook preInstall
      install -Dm755 konnect $out/bin/konnect
      wrapProgram $out/bin/konnect \
        --prefix PATH : ${
          lib.makeBinPath [
            kicad
            jre
          ]
        } \
        --set-default KICAD_API_SOCKET ipc:///tmp/kicad/api.sock \
        --set-default ${v}_SYMBOL_DIR ${libs.symbols}/share/kicad/symbols \
        --set-default ${v}_FOOTPRINT_DIR ${libs.footprints}/share/kicad/footprints \
        --set-default ${v}_3DMODEL_DIR ${libs.packages3d}/share/kicad/3dmodels \
        --set-default ${v}_TEMPLATE_DIR ${templateDir}
      runHook postInstall
    '';

  meta = {
    description = "AI-assisted PCB design MCP server for KiCad 10";
    homepage = "https://github.com/mixelpixx/Konnect";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "konnect";
  };
})
