"""Run once on a cluster created before Terraform recorded each node's user data.

Copies the image and user data the running nodes were created with into the state,
so the next apply keeps the nodes instead of replacing them.
"""

import json
import pathlib
import subprocess

MODULE = "module.oci_talos"
BACKUP = pathlib.Path("before-adopt.tfstate")


def adopt(state: dict) -> dict:
    resources = state["resources"]
    if any(r.get("module") == MODULE and r["type"] == "null_resource" for r in resources):
        raise SystemExit("The state already records the nodes. Nothing to do.")

    records = []
    for role in ("controlplane", "worker"):
        nodes = [
            r["instances"][0]["attributes"]
            for r in resources
            if r.get("module") == f"{MODULE}.module.{role}_instance_group"
            and r["type"] == "oci_core_instance"
        ]
        if len(nodes) != 1:
            raise SystemExit(f"Expected one {role} instance in the state, found {len(nodes)}.")

        records.append(
            {
                "index_key": role,
                "schema_version": 0,
                "attributes": {
                    "id": f"adopted-{role}",
                    "triggers": {
                        "image_id": nodes[0]["source_details"][0]["source_id"],
                        "user_data": nodes[0]["metadata"]["user_data"],
                    },
                },
                "sensitive_attributes": [
                    [
                        {"type": "get_attr", "value": "triggers"},
                        {"type": "index", "value": {"value": "user_data", "type": "string"}},
                    ]
                ],
            }
        )

    resources.append(
        {
            "module": MODULE,
            "mode": "managed",
            "type": "null_resource",
            "name": "creation",
            "provider": 'provider["registry.terraform.io/hashicorp/null"]',
            "instances": records,
        }
    )
    state["serial"] += 1
    return state


def main() -> None:
    pulled = subprocess.run(
        ["terraform", "state", "pull"], check=True, stdout=subprocess.PIPE, text=True
    ).stdout
    adopted = json.dumps(adopt(json.loads(pulled)), indent=2)

    if BACKUP.exists():
        raise SystemExit(f"{BACKUP} already exists. Move it away first.")
    BACKUP.touch(mode=0o600)
    BACKUP.write_text(pulled)

    subprocess.run(["terraform", "state", "push", "-"], check=True, input=adopted, text=True)
    print(f"Done. The old state is in {BACKUP}. It contains secrets, so delete it when finished.")


if __name__ == "__main__":
    main()
