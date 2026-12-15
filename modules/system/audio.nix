{ config, pkgs, ... }:

{
  # Enable rtkit needed for pipewire and pulseaudio 
  security.rtkit.enable = true;
  # Configure pipewire to emulate all other services.
  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    # jack.enable is deprecated: it puts libjack on a global LD_LIBRARY_PATH, which leaks
    # into every program (it broke AppImages like Saleae Logic). Run JACK apps with
    # `pw-jack <app>` instead.
  };

  environment.systemPackages = [ config.services.pipewire.package.jack ];
}
