import json
import subprocess
from pathlib import Path

terraform_output = subprocess.run(
    ["terraform", "output", "-json"],
    check=True,
    stdout=subprocess.PIPE,
).stdout

outputs = json.loads(terraform_output)

machine_configuration = {
    "controlplane": outputs["controlplane_machine_configuration"]["value"],
    "worker": outputs["worker_machine_configuration"]["value"],
}
talosconfig = outputs["talosconfig"]["value"]

Path("talosconfig").write_text(talosconfig)
subprocess.run(["talosctl", "config", "merge", "talosconfig"], check=True)

lines = talosconfig.splitlines()
first_endpoint = None

for i, line in enumerate(lines):
    if "endpoints:" in line:
        first_endpoint = lines[i + 1].strip().lstrip("- ")
        break

if first_endpoint is None:
    raise RuntimeError("Failed to find the first Talos endpoint in talosconfig")

subprocess.run(
    [
        "talosctl",
        "--talosconfig",
        "talosconfig",
        "kubeconfig",
        "--force",
        "-n",
        first_endpoint,
    ],
    check=True,
)

with open("controlplane.yaml", "w") as f:
    f.write(machine_configuration["controlplane"])

with open("worker.yaml", "w") as f:
    f.write(machine_configuration["worker"])
