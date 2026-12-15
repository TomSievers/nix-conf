# Hardware access for embedded development. The tools themselves come from
# project devshells; this only installs the udev rules so they work without root.
# Exception: Saleae Logic 2 is a standalone GUI app, so it is installed system-wide.

{ pkgs, ... }:

{
  # probe-rs udev rules (from the probe-rs-rules flake input).
  hardware.probe-rs.enable = true;

  users.groups.plugdev = { };

  services.udev.packages = with pkgs; [
    stlink
    openocd
    teensy-udev-rules
    saleae-logic-2 # ships etc/udev/rules.d/99-SaleaeLogic.rules
  ];

  environment.systemPackages = [ pkgs.saleae-logic-2 ];
}
