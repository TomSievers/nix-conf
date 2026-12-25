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

    # Crouzet Millenium 3 USB cable: an FT232R with Crouzet's own PID (0403:7d51),
    # which ftdi_sio doesn't know. Teach it the ID so the cable shows up as a
    # serial port, linked as /dev/crouzet. Priority < 73 so uaccess applies.
    (writeTextFile {
      name = "crouzet-udev-rules";
      destination = "/etc/udev/rules.d/70-crouzet.rules";
      text = ''
        ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="0403", ATTR{idProduct}=="7d51", \
          MODE="0660", GROUP="plugdev", TAG+="uaccess", \
          RUN+="${kmod}/bin/modprobe -b ftdi_sio", \
          RUN+="${runtimeShell} -c 'echo 0403 7d51 > /sys/bus/usb-serial/drivers/ftdi_sio/new_id || true'"
        SUBSYSTEM=="tty", ATTRS{idVendor}=="0403", ATTRS{idProduct}=="7d51", \
          MODE="0660", GROUP="dialout", TAG+="uaccess", SYMLINK+="crouzet"
      '';
    })
  ];

  environment.systemPackages = [ pkgs.saleae-logic-2 ];
}
