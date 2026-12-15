# Vendored from nixpkgs (pkgs/by-name/sa/saleae-logic-2) to track Saleae's latest
# release ahead of nixpkgs. Bump: curl -sI 'https://logic2api.saleae.com/download?os=linux&arch=x64'
# shows the newest AppImage; update version and hash below.
{
  lib,
  fetchurl,
  makeDesktopItem,
  appimageTools,
}:
let
  pname = "saleae-logic-2";
  version = "2.4.51";
  src = fetchurl {
    url = "https://downloads2.saleae.com/logic2/Logic-${version}-linux-x64.AppImage";
    hash = "sha256-e3DjSe1jYUa9SHeGPiDtm8KMTTyWsuI9LuVSZO43nEw=";
  };
  desktopItem = makeDesktopItem {
    name = "saleae-logic-2";
    exec = "saleae-logic-2";
    icon = "Logic";
    comment = "Software for Saleae logic analyzers";
    desktopName = "Saleae Logic";
    genericName = "Logic analyzer";
    categories = [ "Development" ];
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands =
    let
      appimageContents = appimageTools.extractType2 { inherit pname version src; };
    in
    ''
      mkdir -p $out/etc/udev/rules.d
      # 2.4.5x moved resources under usr/lib/logic and ships a single 512px icon.
      cp ${appimageContents}/usr/lib/logic/resources/udev/99-SaleaeLogic.rules $out/etc/udev/rules.d/
      mkdir $out/share
      ln -s ${desktopItem}/share/applications $out/share/
      install -Dm644 ${appimageContents}/usr/share/icons/hicolor/512x512/logic.png \
        $out/share/icons/hicolor/512x512/apps/Logic.png
    '';

  extraPkgs =
    pkgs: with pkgs; [
      wget
      unzip
      glib
      libx11
      libxcb
      libxcomposite
      libxcursor
      libxdamage
      libxext
      libxfixes
      libxi
      libxrender
      libxtst
      nss
      nspr
      dbus
      gdk-pixbuf
      gtk3
      pango
      atk
      cairo
      expat
      libxrandr
      libxscrnsaver
      alsa-lib
      at-spi2-core
      cups
      libxcrypt-legacy
    ];

  meta = {
    homepage = "https://www.saleae.com/";
    changelog = "https://ideas.saleae.com/f/changelog/";
    description = "Software for Saleae logic analyzers";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    maintainers = with lib.maintainers; [
      j-hui
      newam
    ];
  };
}
