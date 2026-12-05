{ pkgs, ... }:

let
  providerResource =
    "projects/866971661813/locations/global/workloadIdentityPools/k3s-workloads/providers/k3s-oidc";
  providerAudience = "//iam.googleapis.com/${providerResource}";

  credentialProvider = pkgs.stdenvNoCC.mkDerivation {
    pname = "gcp-wif-credential-provider";
    version = "0.1.0";
    src = pkgs.fetchurl {
      url = "https://github.com/dlouwers/gcp-wif-credential-provider/releases/download/v0.1.0/gcp-wif-credential-provider-linux-amd64";
      hash = "sha256-LcJv2zBFXxnaxpOolD+36FfbZ6KQZS2BnX0b+X5+qP0=";
    };
    dontUnpack = true;
    installPhase = ''
      install -Dm755 "$src" "$out/bin/gcp-wif-credential-provider"
    '';
  };

  credentialProviderConfig = pkgs.writeText "gcp-wif-credential-provider-config.yaml" ''
    apiVersion: kubelet.config.k8s.io/v1
    kind: CredentialProviderConfig
    providers:
      - name: gcp-wif-credential-provider
        apiVersion: credentialprovider.kubelet.k8s.io/v1
        matchImages:
          - "*-docker.pkg.dev"
        defaultCacheDuration: "50m"
        tokenAttributes:
          serviceAccountTokenAudience: "${providerAudience}"
          cacheType: Token
          requireServiceAccount: true
          requiredServiceAccountAnnotationKeys:
            - gcp-wif-credential-provider.dlouwers.github.io/workload-identity-provider
          optionalServiceAccountAnnotationKeys:
            - gcp-wif-credential-provider.dlouwers.github.io/service-account
  '';

  audienceRbacManifest = pkgs.writeText "gcp-wif-credential-provider-audience.yaml" ''
    apiVersion: rbac.authorization.k8s.io/v1
    kind: ClusterRole
    metadata:
      name: gcp-wif-credential-provider-audience
    rules:
      - verbs: ["request-serviceaccounts-token-audience"]
        apiGroups: [""]
        resources: ["${providerAudience}"]
    ---
    apiVersion: rbac.authorization.k8s.io/v1
    kind: ClusterRoleBinding
    metadata:
      name: gcp-wif-credential-provider-audience
    roleRef:
      apiGroup: rbac.authorization.k8s.io
      kind: ClusterRole
      name: gcp-wif-credential-provider-audience
    subjects:
      - apiGroup: rbac.authorization.k8s.io
        kind: Group
        name: system:nodes
  '';
in
{
  systemd.tmpfiles.rules = [
    "d /var/lib/rancher/credentialprovider 0755 root root -"
    "d /var/lib/rancher/credentialprovider/bin 0755 root root -"
    "L+ /var/lib/rancher/credentialprovider/config.yaml - - - - ${credentialProviderConfig}"
    "L+ /var/lib/rancher/credentialprovider/bin/gcp-wif-credential-provider - - - - ${credentialProvider}/bin/gcp-wif-credential-provider"
    "d /var/lib/rancher/k3s/server/manifests 0755 root root -"
    "L+ /var/lib/rancher/k3s/server/manifests/gcp-wif-credential-provider-audience.yaml - - - - ${audienceRbacManifest}"
  ];
}
