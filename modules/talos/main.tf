locals {
  all_node_patches = [for patch in [
    { machine = { certSANs = var.cluster_endpoints } },
    # Any link document turns off default DHCP.
    {
      apiVersion = "v1alpha1"
      kind       = "DHCPv4Config"
      name       = "eth0"
    },
    {
      apiVersion = "v1alpha1"
      kind       = "DummyLinkConfig"
      name       = "dummy0"
      addresses  = [{ address = "169.254.2.53/32" }]
    },
    {
      apiVersion                  = "v1alpha1"
      kind                        = "KubeSpanConfig"
      advertiseKubernetesNetworks = false
      allowDownPeerBypass         = true
      enabled                     = true
    },
    {
      apiVersion = "v1alpha1"
      kind       = "ResolverConfig"
      hostDNS = {
        enabled              = true
        forwardKubeDNSToHost = true
        resolveMemberNames   = true
      }
      nameservers = [
        { address = "100.100.100.100" },
        { address = "1.1.1.1" },
      ]
    },
    # Oracle's metadata service holds this config, keys included, so pods must not reach it.
    {
      apiVersion = "v1alpha1"
      kind       = "RoutingRuleConfig"
      name       = "1000"
      action     = "prohibit"
      dst        = "169.254.169.254/32"
      src        = "10.244.0.0/16"
    },
    {
      apiVersion = "v1alpha1"
      kind       = "SysctlConfig"
      params = {
        "net.core.rmem_max"                = "2500000"
        "net.core.wmem_max"                = "2500000"
        "net.ipv4.conf.all.src_valid_mark" = "1"
      }
    },
    {
      apiVersion = "v1alpha1"
      kind       = "TimeSyncConfig"
      ntp = {
        servers = [
          "169.254.169.123",
          "169.254.169.254",
          "time.cloudflare.com",
        ]
      }
    },
    # Any patch to this document drops the generated disk match, and an unset wipe means true.
    {
      apiVersion = "v1alpha1"
      kind       = "UnattendedInstallConfig"
      installer  = { image = data.talos_image_factory_urls.this.urls.installer }
      provisioning = {
        diskSelector = { match = "disk.dev_path == \"/dev/sda\"" }
        wipe         = false
      }
    },
  ] : yamlencode(patch)]

  controlplane_patches = [for patch in [
    {
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      taints     = { "$patch" = "delete" }
    },
    {
      apiVersion    = "v1alpha1"
      kind          = "KubeAdmissionControlConfig"
      name          = "PodSecurity"
      configuration = { exemptions = { namespaces = ["apps", "storage"] } }
    },
    # For tuppr.
    {
      apiVersion                  = "v1alpha1"
      kind                        = "KubeTalosAPIAccessConfig"
      allowedKubernetesNamespaces = ["kube-system"]
      allowedRoles                = ["os:admin"]
    },
  ] : yamlencode(patch)]
}

data "talos_image_factory_extensions_versions" "this" {
  talos_version = var.talos_version
  filters = {
    names = var.talos_extensions
  }
}

resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode(
    {
      customization = {
        systemExtensions = {
          officialExtensions = data.talos_image_factory_extensions_versions.this.extensions_info.*.name
        }
      }
    }
  )
}

data "talos_image_factory_urls" "this" {
  architecture  = "arm64"
  platform      = "oracle"
  schematic_id  = talos_image_factory_schematic.this.id
  talos_version = data.talos_image_factory_extensions_versions.this.talos_version
}

resource "talos_machine_secrets" "this" {}

data "talos_client_configuration" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  cluster_name         = var.cluster_name
  endpoints            = var.cluster_endpoints
  nodes                = concat(var.controlplane_node_ips, var.worker_node_ips)
}

data "talos_machine_configuration" "controlplane" {
  cluster_endpoint   = "https://${var.cluster_endpoints[0]}:6443"
  cluster_name       = var.cluster_name
  config_patches     = concat(local.all_node_patches, local.controlplane_patches, var.config_patches)
  docs               = false
  examples           = false
  kubernetes_version = var.kubernetes_version
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  machine_type       = "controlplane"
  talos_version      = var.talos_version
}

resource "talos_machine_bootstrap" "controlplane" {
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoint             = var.cluster_endpoints[0]
  node                 = var.controlplane_node_ips[0]
}

data "talos_machine_configuration" "worker" {
  cluster_endpoint   = "https://${var.cluster_endpoints[0]}:6443"
  cluster_name       = var.cluster_name
  config_patches     = concat(local.all_node_patches, var.config_patches)
  docs               = false
  examples           = false
  kubernetes_version = var.kubernetes_version
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  machine_type       = "worker"
  talos_version      = var.talos_version
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on = [talos_machine_bootstrap.controlplane]

  client_configuration = talos_machine_secrets.this.client_configuration
  endpoint             = var.cluster_endpoints[0]
  node                 = var.controlplane_node_ips[0]
}
