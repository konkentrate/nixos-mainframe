{ config, lib, pkgs, ... }:

{
  # Two RTX 3060s + Vega iGPU. The iGPU drives the console and 1080p transcode;
  # card #0 games, card #1 serves inference and NVENC. Open modules are fine on
  # Ampere. CDI advertises both by index and by UUID.
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # Generates /var/run/cdi/nvidia.yaml — the `--device nvidia.com/gpu=all`
  # that llama-swap and torsher rely on.
  hardware.nvidia-container-toolkit.enable = true;

  # qemu-vm.nix force-overrides services.xserver.videoDrivers to ["modesetting"]
  # when building the VM variant, which trips the toolkit's "nvidia driver
  # required" assertion there. The driver *is* configured above; this only
  # silences that check for the `system.build.vm` path.
  hardware.nvidia-container-toolkit.suppressNvidiaDriverAssertion = true;

  boot.kernelParams = [ "nvidia-drm.modeset=1" ];

  # Optional: cap both cards. ~5% throughput for flatter power spikes
  # and a quieter box during 24/7 inference.
  systemd.services.nvidia-power-cap = {
    description = "Cap RTX 3060 power limit";
    wantedBy = [ "multi-user.target" ];
    after = [ "nvidia-persistenced.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # applies to every card; ~5% throughput for flatter spikes and a quieter box
      for i in $(seq 0 $(($(${config.hardware.nvidia.package}/bin/nvidia-smi --list-gpus | wc -l) - 1))); do
        ${config.hardware.nvidia.package}/bin/nvidia-smi -i "$i" -pl 150 || true
      done
    '';
  };
}
