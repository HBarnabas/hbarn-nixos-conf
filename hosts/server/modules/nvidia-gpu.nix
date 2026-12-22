{ config, lib, pkgs, ... }:

let
  toolkit = config.hardware.nvidia-container-toolkit.package;
  toolkitTools = lib.getOutput "tools" toolkit;
  nvidiaRuntime = "${toolkitTools}/bin/nvidia-container-runtime";
  containerdCdiConfig = pkgs.writeText "nvidia-containerd-cdi.toml" ''
    [plugins.'io.containerd.cri.v1.runtime']
      enable_cdi = true
      cdi_spec_dirs = ["/var/run/cdi"]
  '';
in
{
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  hardware.nvidia-container-toolkit = {
    enable = true;
    device-name-strategy = "uuid";
  };

  systemd.services.k3s = {
    requires = [ "nvidia-container-toolkit-cdi-generator.service" ];
    after = [ "nvidia-container-toolkit-cdi-generator.service" ];
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/rancher/k3s/agent/etc/containerd/config-v3.toml.d 0755 root root -"
    "L+ /var/lib/rancher/k3s/agent/etc/containerd/config-v3.toml.d/99-nvidia-cdi.toml - - - - ${containerdCdiConfig}"
  ];

  environment.etc."nvidia-container-runtime/config.toml".text = ''
    disable-require = true
    supported-driver-capabilities = "compat32,compute,display,graphics,ngx,utility,video"
    [nvidia-container-cli]
    environment = []
    ldconfig = "@${lib.getExe' pkgs.glibc "ldconfig"}"
    load-kmods = true
    no-cgroups = false
    path = "${lib.getExe' pkgs.libnvidia-container "nvidia-container-cli"}"
    [nvidia-container-runtime]
    mode = "cdi"
    runtimes = ["docker-runc", "runc", "crun"]
    [nvidia-container-runtime-hook]
    path = "${toolkitTools}/bin/nvidia-container-runtime-hook"
    skip-mode-detection = false
    [nvidia-ctk]
    path = "${lib.getExe' toolkit "nvidia-ctk"}"
  '';

  services.k3s = {
    containerdConfigTemplateV3 = ''
      {{ template "base" . }}

      [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.nvidia]
        runtime_type = "io.containerd.runc.v2"
      [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.nvidia.options]
        BinaryName = "${nvidiaRuntime}"
        SystemdCgroup = true
    '';

    manifests = {
      nvidia-device-plugin-config.content = {
        apiVersion = "v1";
        kind = "ConfigMap";
        metadata = {
          name = "nvidia-device-plugin-config";
          namespace = "kube-system";
        };
        data."config.yaml" = ''
          version: v1
          sharing:
            timeSlicing:
              renameByDefault: false
              failRequestsGreaterThanOne: true
              resources:
                - name: nvidia.com/gpu
                  replicas: 4
        '';
      };

      nvidia-runtime-class.content = {
        apiVersion = "node.k8s.io/v1";
        kind = "RuntimeClass";
        metadata.name = "nvidia";
        handler = "nvidia";
      };

      nvidia-device-plugin.content = {
        apiVersion = "apps/v1";
        kind = "DaemonSet";
        metadata = {
          name = "nvidia-device-plugin-daemonset";
          namespace = "kube-system";
        };
        spec = {
          selector.matchLabels.name = "nvidia-device-plugin-ds";
          updateStrategy.type = "RollingUpdate";
          template = {
            metadata.labels.name = "nvidia-device-plugin-ds";
            spec = {
              runtimeClassName = "nvidia";
              priorityClassName = "system-node-critical";
              tolerations = [
                {
                  key = "nvidia.com/gpu";
                  operator = "Exists";
                  effect = "NoSchedule";
                }
              ];
              containers = [
                {
                  name = "nvidia-device-plugin-ctr";
                  image = "nvcr.io/nvidia/k8s-device-plugin:v0.17.1";
                  env = [
                    {
                      name = "FAIL_ON_INIT_ERROR";
                      value = "false";
                    }
                    {
                      name = "DEVICE_LIST_STRATEGY";
                      value = "cdi-annotations";
                    }
                    {
                      name = "NVIDIA_VISIBLE_DEVICES";
                      value = "all";
                    }
                    {
                      name = "NVIDIA_DRIVER_CAPABILITIES";
                      value = "utility";
                    }
                    {
                      name = "CONFIG_FILE";
                      value = "/etc/nvidia-device-plugin/config.yaml";
                    }
                  ];
                  securityContext = {
                    allowPrivilegeEscalation = false;
                    capabilities.drop = [ "ALL" ];
                  };
                  volumeMounts = [
                    {
                      name = "device-plugin";
                      mountPath = "/var/lib/kubelet/device-plugins";
                    }
                    {
                      name = "config";
                      mountPath = "/etc/nvidia-device-plugin";
                      readOnly = true;
                    }
                  ];
                }
              ];
              volumes = [
                {
                  name = "device-plugin";
                  hostPath.path = "/var/lib/kubelet/device-plugins";
                }
                {
                  name = "config";
                  configMap.name = "nvidia-device-plugin-config";
                }
              ];
            };
          };
        };
      };
    };
  };
}
