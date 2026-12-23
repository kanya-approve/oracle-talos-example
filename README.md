# Oracle Cloud Talos Example

This repository provisions an opinionated Talos Kubernetes cluster on Oracle Cloud Infrastructure (OCI) with Terraform. The current flow is built around a custom Oracle-compatible Talos image, Terraform Cloud remote runs, a public OCI Network Load Balancer for the Kubernetes and Talos APIs, and Flux bootstrapped into a separate GitHub repository.

The repository has changed meaningfully from the older "manually create a bucket and upload an image" workflow. Terraform now creates the bucket, downloads the Talos image from Image Factory, uploads it, imports the custom image, creates the compute instances, bootstraps Talos, creates a GitHub deploy key for Flux, and bootstraps Flux into a second repository. Managing secrets in the cluster is up to you.

## What This Repository Currently Creates

- A dedicated OCI compartment.
- A VCN with:
  - a public subnet at `10.0.0.0/24`
  - a private subnet at `10.0.1.0/24`
  - an internet gateway
  - a NAT gateway
  - a service gateway
- A modified default security list that currently:
  - allows all egress
  - allows all ingress from the NAT gateway IP
  - allows all ingress from the network load balancer IP
  - allows all ingress from `10.0.0.0/8`
  - allows all ingress from `${var.personal_ip}/32`
  - exposes TCP `6443`
  - exposes TCP `50000-50001`
  - exposes UDP `51820`
- An Object Storage bucket for Talos image archives.
- An uploaded Talos image archive (`talos-<id>-oracle-arm64.oci`) in that bucket.
- An imported custom OCI image named `Talos ARM64`.
- One public OCI Network Load Balancer named `talos-nlb`.
- One Talos control plane instance and one Talos worker instance in the private subnet.
- Talos bootstrap, Talos client config generation, and Kubernetes client config generation.
- A GitHub deploy key for Flux.
- A Flux bootstrap into a second GitHub repository.

## Current Topology And Defaults

These defaults matter when deciding whether the repository matches what you want to run:

- The cluster is currently a `1 control plane + 1 worker` deployment.
- Both nodes use the `VM.Standard.A1.Flex` ARM shape.
- Both nodes use `2` OCPUs, `12` GB of RAM, and `100` GB boot volumes.
- The nodes are created without SSH keys. This is a Talos-managed cluster, so the intended access path is `talosctl`, not SSH.
- The Talos module enables scheduling on control planes, so workloads are allowed to land on the control plane node.
- The Talos module enables:
  - `hostDNS`
  - `kubePrism` on port `7445`
  - `kubespan`
- The Kubernetes API endpoint list is built from:
  - `cluster_domain_endpoint`, if you set one
  - the OCI network load balancer IP
- The default Flux repository name is `fleet-infra`.
- The default Flux repository path is `clusters/talos-cluster`.
- The default root Talos image version metadata is `1.14.9`.
- The default Talos extension list exposed at the root is `["crun"]`.
- New clusters start on Talos `1.14.9` (`talos_image_version`) and Kubernetes `1.37.4` (`kubernetes_version`). After that, Flux owns both versions. See [Upgrading Running Nodes](#upgrading-running-nodes).

## Technologies Used: What And Why

### Oracle Cloud Infrastructure (OCI)

What it is:

- The cloud platform this repository targets.
- It provides the compartment, networking, Object Storage bucket, custom image import, ARM compute instances, and network load balancer.

Why this repository uses it:

- The entire project is built around running Talos on Oracle ARM instances, specifically `VM.Standard.A1.Flex`.
- Oracle Cloud has a notably generous Always Free tier for Ampere A1 compute, with `4` total OCPUs and `24` GB of memory that can be allocated flexibly across instances.
- Oracle also includes `200` GB total of Always Free block storage for boot volumes and block volumes combined in the home region, which is enough to make a small Talos cluster practical for testing and homelab-style use.
- OCI supports importing a custom Talos image, which is necessary because Talos is not used here as a stock marketplace image.
- Object Storage gives Terraform a place to upload the Oracle-compatible image archive before importing it as a bootable custom image.
- The current `1 control plane + 1 worker` layout in this repository maps naturally onto that free-tier-style footprint, as long as you stay within Oracle's current limits and can get A1 capacity in your chosen region.

### Terraform

What it is:

- The infrastructure-as-code tool that defines and applies the OCI, GitHub, Flux, and Talos resources.

Why this repository uses it:

- It gives the whole cluster lifecycle a declarative source of truth.
- It lets the repository stitch together cloud infrastructure, node provisioning, Talos bootstrap, Kubernetes add-ons, and GitOps bootstrap in one apply.
- The module layout in this repository keeps OCI image import, compute provisioning, and Talos config generation separated but composable.

### Terraform Cloud

What it is:

- The remote execution and state backend workflow this repository is written around.

Why this repository uses it:

- It centralizes state and makes it easier to run applies against OCI without relying only on one local workstation.
- It gives a place to store sensitive OCI and GitHub credentials as workspace variables.
- The README flow assumes remote runs first, then a local `backend.tf` and `terraform output -json` workflow afterward for Talos access files.

### Talos Linux

What it is:

- A secure, minimal, Kubernetes-focused operating system for running cluster nodes.

Why this repository uses it:

- It keeps the node OS minimal, security-focused, and API-driven, which fits well with reproducible cluster provisioning.
- The repository intentionally avoids SSH-based node management and instead relies on `talosctl` and machine configuration documents.
- It is purpose-built for Kubernetes rather than being a general-purpose Linux distribution with Kubernetes added later.
- Talos is designed around ideas that fit this repository well: immutable infrastructure, declarative configuration, and secure-by-default node management.
- Talos integrates cleanly with automated machine config generation and bootstrap through the Terraform Talos provider.

### Talos Image Factory

What it is:

- The Talos image and installer generation service used to build Oracle-compatible Talos artifacts and installer URLs.

Why this repository uses it:

- OCI has no official Talos image. The Terraform Talos module asks Image Factory for the Oracle disk image and the matching installer, both built from `talos_image_version` and `talos_extensions`.
- This gives you control over the Talos version and system extensions instead of hard-coding a single immutable image forever.

### GitHub

What it is:

- The source-control platform used for the Terraform repository and the separate Flux repository.

Why this repository uses it:

- Terraform Cloud watches the Terraform repository.
- Flux is bootstrapped against a second GitHub repository so cluster state can be managed through GitOps.
- The GitHub provider creates the deploy key that allows Flux to pull from that repository.

### FluxCD

What it is:

- A GitOps operator that continuously reconciles Kubernetes state from a Git repository.

Why this repository uses it:

- It separates infrastructure bootstrapping from ongoing cluster application management.
- Terraform gets the cluster to a usable state, then Flux takes over continuous reconciliation from `flux_repository_path`.
- Once that GitOps loop is in place, the declarative workflow is usually simpler to manage than continuing to rely on ad hoc manual cluster changes.
- Flux continuously reconciles the cluster against the desired state in Git, which reduces drift and makes ongoing management more predictable.

### `talosctl`

What it is:

- The Talos administrative CLI.

Why this repository uses it:

- It is the primary operational interface for this cluster because the nodes are not managed over SSH.
- `get_talos_files.py` merges the cluster into `~/.talos/config` and then uses `talosctl kubeconfig` to make local Kubernetes access work.

### `kubectl`

What it is:

- The standard Kubernetes CLI.

Why this repository uses it:

- Once Talos has generated a kubeconfig, `kubectl` becomes the normal day-to-day client for verifying node health and interacting with workloads in the cluster.

## Important Caveats

These are the main places where the current repository behavior differs from what a quick read might otherwise imply.

### 1. `talos_image_version` And `talos_extensions` Only Affect New Nodes

They choose the imported OCI image, the generated machine configuration, and the starting versions in the seeded `upgrades.yaml`. Changing them imports a new image, but running nodes stay as they are. See [Upgrading Running Nodes](#upgrading-running-nodes).

### 2. `cluster_domain_endpoint` Changes Which Endpoint `get_talos_files.py` Uses

The Talos module puts `cluster_domain_endpoint` first in the endpoint list when you set it. `get_talos_files.py` then reads the first endpoint from `talosconfig` and runs:

```bash
talosctl kubeconfig --force -n <first-endpoint>
```

That means if you set `cluster_domain_endpoint`, your DNS must already resolve that host to the OCI load balancer before you run the helper script locally.

### 3. The Flux Repository Must Already Exist

Terraform looks up `flux_repository_name` as an existing GitHub repository and then bootstraps Flux into it. The repository is not created by this Terraform configuration. Create it first.

## Repository Layout

These are the files that matter most when you are changing behavior:

- `main.tf`: root orchestration, OCI networking, NLB, Talos, Flux, and GitHub.
- `variables.tf`: root variables, including OCI auth, Talos version and extensions, and Flux repository settings.
- `outputs.tf`: root outputs that `get_talos_files.py` expects.
- `flux/`: tuppr manifests that Terraform seeds once into the Flux repository.
- `adopt_existing_nodes.py`: one-time state edit for clusters created before user data was recorded.
- `get_talos_files.py`: reads Terraform outputs and writes local Talos and machine configuration files.
- `modules/oci_talos_image`: bucket creation, Talos image download and upload, and OCI custom image import.
- `modules/oci_talos`: compute instances, load balancer listeners and backends.
- `modules/talos`: Talos machine config generation, image factory schematic resolution, bootstrap, and kubeconfig generation.

## Prerequisites

### Required

- Access to a terminal or command line.
- Basic familiarity with cloud concepts and Terraform.
- A GitHub account.
- [Kubectl](https://kubernetes.io/docs/tasks/tools)
- [Python](https://www.python.org/downloads)
- [Talos CLI](https://www.talos.dev/latest/talos-guides/install/talosctl)
- [Terraform CLI](https://developer.hashicorp.com/terraform/install)

Terraform downloads and uploads the Talos image with `sh`, `curl`, and `tar`. Terraform Cloud has them. If you run Terraform locally, you need them too.

### Preserved Older Recommendations That Are Now Optional

- [GitHub Desktop](https://github.com/apps/desktop): optional convenience tool if you prefer not to clone and commit from the terminal.

## Optional Kubernetes UI

- One Kubernetes UI, if desired: [Lens](https://lenshq.io/download), [k9s](https://k9scli.io/topics/install/), or [Headlamp](https://headlamp.dev/docs/latest/installation/)

## Steps

1. Create an Oracle Cloud trial account:
   - Sign up at [Oracle Cloud](https://signup.cloud.oracle.com/).
   - Verify your email, then choose your cloud account name and home region.
   - Be aware that Oracle's ARM-based `A1` capacity is not available in every region, so choose a home region that supports it.

   ![Warnings creating an OCI account](docs/images/oracle-cloud-account-warnings.png)

   - Complete your contact and billing details. Oracle performs a small temporary card verification charge during signup. Your card will not actually get charged.
   - After the account is active, sign in and familiarize yourself with the Oracle Cloud console.
   - Convert the account to Pay As You Go under `Billing and Cost Management` -> `Upgrade and Manage Payment`. This is required for the Oracle services used by this repo.
2. Use this repository as a template repository to make your own.
   - Create your own copy so you can safely change variables, backend settings, and Flux settings without modifying the original repository.
   - On GitHub, click `Use this template`, create a new repository under your account or organization, and choose a name you will recognize later in Terraform Cloud.
   - If you prefer not to use the template workflow, you can also create a new empty repository and copy the files in manually, but the template path is simpler.
3. Clone the repository locally.
   - Clone your new repository to your workstation so you can edit files and run helper commands later.
   - Example:

     ```bash
     git clone https://github.com/YOUR_GITHUB_USERNAME/YOUR_REPO_NAME.git
     cd YOUR_REPO_NAME
     ```

   - If you use GitHub Desktop, you can clone it graphically instead of using the terminal.
4. Decide what bucket name Terraform should create for the Talos image archive.
   - This repository now creates the Oracle Object Storage bucket for you during `terraform apply`.
   - Pick a globally unique bucket name and set it as `talos_images_bucket`.
   - Terraform will create that bucket in the compartment it creates, upload the Talos image into it, and then import the custom Oracle image from that object.
5. Decide what Talos version and extensions new nodes should start with.
   - Set `talos_image_version` and `talos_extensions` if the defaults do not suit you. The [Talos extensions repository](https://github.com/siderolabs/extensions) lists the official extensions.
   - Terraform gets the matching image from Image Factory and uploads it to Oracle during the apply. There is nothing to build yourself.
6. [Create an Oracle API key](https://cloud.oracle.com/identity/domains/my-profile/api-keys).
   - Terraform uses the OCI provider, which authenticates with an Oracle API key instead of your interactive browser session.
   - Open your Oracle profile, find the API key section, and begin creating a new key pair.
7. Click `Add API Key`.
    - Oracle will guide you through generating a new private key and public key association for your user account.
    - Use a fresh API key dedicated to automation if possible. That makes it easier to rotate or revoke later.
8. Click `Add` after downloading the private key.
    - Save the downloaded private key somewhere safe on your local machine.
    - Do not commit this file into git. You will only use its contents to populate a sensitive Terraform Cloud variable.
9. For the new API key, click the three-dot menu and then `View configuration file`.
    - Oracle will show you a config snippet with the exact values Terraform needs.
    - This usually includes `user`, `fingerprint`, `tenancy`, `region`, and the expected `key_file` path.
10. Copy and note the values from that configuration file.
    - You will use these values directly when creating Terraform Cloud variables.
    - Keep the keys and values exactly as shown.
    - Example of the values you care about:

      ```text
      fingerprint=12:34:56:78:90:ab:cd:ef:...
      region=us-ashburn-1
      tenancy=ocid1.tenancy.oc1...
      user=ocid1.user.oc1...
      ```

11. [Sign up for Terraform Cloud](https://app.terraform.io).
    - This repository is written around Terraform Cloud remote runs.
    - After signing in, create or choose the organization where you want this workspace to live.
12. Create a VCS project in Terraform Cloud and note the project name.
    - A project is just a logical container for one or more workspaces.
    - Give it a clear name such as `oracle-talos` so the purpose remains obvious later.
13. Create a workspace in Terraform Cloud under that project and note the workspace name.
    - Connect the workspace to the GitHub repository you created in step -1.
    - Choose the branch you want Terraform Cloud to track, usually `main`.
    - The workspace name and project name are both needed later when you create `backend.tf`.
14. [Create a classic GitHub personal access token with repo access](https://github.com/settings/tokens/new) and note the value.
    - This repository interacts with a separate Flux repository through the GitHub provider, so Terraform needs a token with permission to read and modify repositories.
    - A classic token with `repo` scope is the simplest option for this setup.
    - Save the token value immediately. GitHub only shows it once.
15. [Create a new repository named `fleet-infra` from this template](https://github.com/new?template_name=oracle-talos-flux-example&template_owner=kanya-approve&name=fleet-infra).
    - This repository is used by Flux and is separate from the Terraform repository you are editing now.
    - The default variable `flux_repository_name` in this repo is `fleet-infra`, so using that same name avoids extra configuration.
    - If you choose a different name, update the Terraform variable `flux_repository_name` accordingly.
    - Terraform expects the repository to already exist before apply.
16. In the Terraform Cloud workspace, create a Terraform variable named `cluster_domain_endpoint`.
    - Use your DNS name if you already have one pointed at the cluster API endpoint.
    - If you do not have a domain name, leave it empty and Terraform will fall back to using the Oracle network load balancer IP.
    - Enter only the hostname or FQDN, not `https://` and not a port.
    - If you set this, make sure DNS is working before you run `get_talos_files.py`, because the helper script will use the first endpoint from `talosconfig`.
    - **Important**: The load balancer IP and control plane instance are not created until `terraform apply` completes. If you are using a custom domain, you cannot set the DNS A record until after the first apply finishes and you know the load balancer IP. Plan for a two-phase workflow: run the initial apply without `cluster_domain_endpoint` set (or with a placeholder), retrieve the load balancer IP from the Terraform outputs or OCI console, set the A record, then set `cluster_domain_endpoint` and re-apply.
17. Create a Terraform variable named `fingerprint`.
    - Set it to the value after `fingerprint=` from step 10.
    - This is required by the OCI provider in `provider.tf`.
18. Create a Terraform variable named `region`.
    - Set it to the value after `region=` from step 10, for example `us-ashburn-1`.
    - This must match the region where your Oracle resources and bucket live.
19. Create a Terraform variable named `tenancy_ocid`.
    - Set it to the value after `tenancy=` from step 10.
    - The variable name in this repo is `tenancy_ocid`, not just `tenancy`.
20. Create a Terraform variable named `user_ocid`.
    - Set it to the value after `user=` from step 10.
    - This identifies the Oracle user associated with the API key you created.
21. Create a Terraform variable named `talos_images_bucket`.
    - Set it to the exact bucket name you picked in step 4.
    - Terraform will create the bucket and use it to store the uploaded image archive before importing the OCI image.
22. Create a sensitive Terraform variable named `private_key`.
    - Set it to the base64-encoded contents of the private key file you downloaded in step 8.
    - The OCI provider in `provider.tf` decodes this value with `base64decode(...)`.
    - Example command on GNU `base64` systems:

      ```bash
      base64 -w 0 path/to/oci_api_key.pem
      ```

    - On macOS, if `-w` is not supported, use:

      ```bash
      base64 path/to/oci_api_key.pem | tr -d '\n'
      ```

23. Create a sensitive Terraform variable named `personal_ip`.
    - Set it to your public IPv4 address, for example `203.0.113.10`.
    - The security-list rule in `main.tf` appends `/32`, so enter only the IPv4 address itself.
24. Create a sensitive environment variable named `GITHUB_TOKEN`.
    - In Terraform Cloud, make this an environment variable rather than a Terraform input variable.
    - Set it to the GitHub personal access token from step 14.
    - This is used by the GitHub provider to create the Flux deploy key and interact with the Flux repository.
25. Create a Terraform variable named `existing_nodes_adopted` and set it to `true`.
    - For a new cluster there is nothing else to do.
    - If the cluster was created from an older version of this repository, follow [Existing Clusters](#existing-clusters) first.
26. Optionally create Terraform variables for the newer configurable image and Flux settings.
    - `talos_image_version`
      - default: `1.14.9`
      - the Talos version new nodes start on
    - `kubernetes_version`
      - default: `1.37.4`
      - the Kubernetes version the cluster starts on
    - `talos_extensions`
      - default: `["crun"]`
      - the official Talos extensions new nodes start with
    - `flux_repository_path`
      - default: `clusters/talos-cluster`
      - set this if you want Flux bootstrapped somewhere else inside the Flux repository
    - `ad_number`
      - default: `1`
      - change this if Oracle capacity for `VM.Standard.A1.Flex` is only available in another availability domain for your region
27. Start a Terraform Cloud run.
    - Only queue the apply once all variables from steps 17–26 are set.
    - Queue a plan and apply from the Terraform Cloud workspace.
    - During the run, Terraform will create OCI networking, the compartment, the bucket, the uploaded image object, the custom image, the load balancer, the Talos instances, Talos configuration, and the supporting GitHub/Flux material.
    - The first run can take a while because Oracle image import and instance provisioning are not instant.
    - The Flux bootstrap and all subsequent GitOps steps happen inside this same apply run. They cannot proceed until all infrastructure — networking, compute instances, and Talos bootstrap — is fully created. Terraform enforces this through resource dependencies, but it means the entire apply must complete successfully before anything in steps 28 and onward will work.
28. In your local repository folder, create a `backend.tf` file with the contents below.
    - This tells your local Terraform CLI how to talk to the same Terraform Cloud workspace you just used remotely.
    - Replace the placeholders with your Terraform Cloud organization, project, and workspace names from steps 12 and 16.

    ```hcl
    terraform {
        cloud {
            organization = "REPLACE_WITH_YOUR_ORGANIZATION_NAME"

            workspaces {
                name = "REPLACE_WITH_YOUR_WORKSPACE_NAME"
                project = "REPLACE_WITH_YOUR_PROJECT_NAME"
            }
        }
    }
    ```

29. Authenticate your local Terraform CLI to Terraform Cloud.
    - Run:

      ```bash
      terraform login
      ```

    - Complete the browser-based login flow so `terraform output -json` can read from the remote workspace later.
30. In your repository folder, run `python get_talos_files.py`.
    - This helper script runs `terraform output -json`.
    - It extracts:
      - the rendered Talos control plane machine configuration
      - the rendered Talos worker machine configuration
      - the rendered Talos client config
    - It writes the following files locally:
      - `~/.talos/config`
      - `./talosconfig`
      - `./controlplane.yaml`
      - `./worker.yaml`
    - It also runs `talosctl kubeconfig --force -n <first-endpoint>` so that `kubectl` can talk to the new cluster.
    - Before running the script, make sure:
      - your local checkout contains the `backend.tf` file from step 28
      - you are authenticated to Terraform Cloud in your local CLI
      - `terraform`, `python`, and `talosctl` are installed
31. Verify cluster access.
    - Examples:

      ```bash
      kubectl get nodes
      talosctl config info
      talosctl health
      ```

## Root Variables Worth Knowing About

The README steps above cover the important ones, but this section is useful when you are auditing or modifying behavior.

### Required In Practice

- `fingerprint`: OCI API key fingerprint.
- `private_key`: base64-encoded OCI private key content.
- `region`: OCI region.
- `tenancy_ocid`: OCI tenancy OCID.
- `user_ocid`: OCI user OCID.
- `talos_images_bucket`: bucket name Terraform will create and use for image import.
- `personal_ip`: your public IPv4 address.
- `existing_nodes_adopted`: must be `true`. See [Existing Clusters](#existing-clusters) if the cluster is not new.

### Optional But Operationally Important

- `cluster_domain_endpoint`: hostname for the cluster API, if you already have DNS set up.
- `talos_image_version`: Talos version new nodes start on.
- `kubernetes_version`: Kubernetes version new clusters start on.
- `talos_extensions`: extension list for the Talos Image Factory schematic in the Terraform Talos module.
- `flux_repository_name`: existing GitHub repository used for Flux.
- `flux_repository_path`: path inside the Flux repository where bootstrap content is written.
- `ad_number`: OCI availability domain number to target.

### Defaults That Require Code Changes Instead Of Workspace Variables

These are currently inside modules, not exposed at the root:

- Cluster name default: `modules/talos/variables.tf`
- Node counts and shapes: `modules/oci_talos/main.tf`

## Upgrading Running Nodes

User data creates a node and is never applied again. Terraform ignores later changes to a node's user data and image, so changing `talos_image_version`, `talos_extensions`, or a machine config patch does not touch or replace running nodes.

Talos and Kubernetes upgrades go through Flux instead. During the first apply, Terraform seeds two files into the Flux repository and then ignores them:

- `<flux_repository_path>/tuppr.yaml`: installs [tuppr](https://tuppr.home-operations.com/), the upgrade controller.
- `infrastructure/talos-upgrades/upgrades.yaml`: the Talos and Kubernetes versions the cluster should run.

To upgrade, change a version in `upgrades.yaml` and push. Move one Talos minor version at a time.

Good to know:

- tuppr only changes the Talos and Kubernetes versions. Flux cannot change other machine config, such as sysctls or KubeSpan. For that, use `talosctl patch machineconfig`, or replace the node.
- To rebuild a node from the current user data, run `terraform apply -replace='module.oci_talos.null_resource.creation["worker"]' -replace='module.oci_talos.module.worker_instance_group.oci_core_instance.instance[0]'`. Both are needed: the first holds the user data and image the node was created with. This erases the node's disk. Replacing the only control plane node destroys the cluster state.
- Pods in `kube-system` can get Talos `os:admin` access, which tuppr needs, so anyone who can create Talos service accounts or read secrets there can control the nodes.

### Existing Clusters

Clusters created from an older version need these steps once, **before** the first apply of this version. Without step 3, Terraform replaces the nodes and destroys the cluster. Terraform refuses to plan until you set `existing_nodes_adopted`, so do not set it before step 4.

1. Set `talos_image_version` and `kubernetes_version` to the versions the cluster runs now. Terraform seeds `upgrades.yaml` from them, and tuppr acts on that file.
2. Give tuppr access to the Talos API, because new user data does not reach running nodes:

   ```bash
   talosctl patch machineconfig -n <controlplane-ip> --patch '{"machine":{"features":{"kubernetesTalosAPIAccess":{"enabled":true,"allowedRoles":["os:admin"],"allowedKubernetesNamespaces":["kube-system"]}}}}'
   ```

3. Record the running nodes in the Terraform state. This needs the `backend.tf` from step 28 and `terraform init`. The script saves the old state to `before-adopt.tfstate` first.

   ```bash
   python adopt_existing_nodes.py
   ```

4. Set the Terraform variable `existing_nodes_adopted` to `true` and read the plan. No instance, subnet, VCN, or load balancer may be replaced or destroyed. If one is, do not apply. The custom image and its uploaded archive are replaced, which is expected and does not touch running nodes.

Older versions also installed Cilium. Terraform stops managing it but leaves it running. Upgrade it with Helm or a Flux `HelmRelease`, and check that it supports a Kubernetes version before you upgrade to it.

The generated machine config needs Talos 1.14 or later, so upgrade the cluster to 1.14 through Flux before you replace a node.

New nodes block pods from Oracle's metadata service, which serves the node's machine config and its keys. Once an older cluster runs Talos 1.14, add the same block to each node:

```bash
talosctl patch machineconfig -n <node-ip> --patch '{"apiVersion":"v1alpha1","kind":"RoutingRuleConfig","name":"1000","action":"prohibit","dst":"169.254.169.254/32","src":"10.244.0.0/16"}'
```

New clusters also exempt the `apps` and `storage` namespaces from Talos's pod security rules, because OpenEBS needs privileged pods to create volumes. On an older cluster running Talos 1.14, add this to each control plane node:

```bash
talosctl patch machineconfig -n <controlplane-ip> --patch '{"apiVersion":"v1alpha1","kind":"KubeAdmissionControlConfig","name":"PodSecurity","configuration":{"exemptions":{"namespaces":["apps","storage"]}}}'
```

## Post-Apply Notes

- Because the cluster is currently only one control plane and one worker, plan maintenance carefully.
- Because control plane scheduling is enabled, workloads may run on the control plane node.
- Because the nodes are in a private subnet and no SSH keys are configured, your normal operational path is through the Talos API, the Kubernetes API, and the OCI console, not SSH.
