mock_provider "oci" {
  mock_data "oci_identity_availability_domains" {
    defaults = {
      availability_domains = [{ name = "AD-1" }]
    }
  }

  mock_data "oci_core_shapes" {
    defaults = {
      shapes = [{ name = "VM.Standard.A1.Flex", memory_in_gbs = 6, ocpus = 1 }]
    }
  }

  mock_data "oci_core_vnic_attachments" {
    defaults = {
      vnic_attachments = [{ vnic_id = "vnic" }]
    }
  }
}

variables {
  ad_number              = 1
  arm64_image_id         = "image-1"
  compartment_id         = "compartment"
  controlplane_user_data = "controlplane-1"
  nlb_id                 = "nlb"
  subnet_id              = "subnet"
  worker_user_data       = "worker-1"
}

run "create" {
  assert {
    condition     = module.worker_instance_group.instance_all_attributes[0].metadata.user_data == base64encode("worker-1")
    error_message = "New nodes must get their user data."
  }
}

run "running_nodes_are_left_alone" {
  variables {
    arm64_image_id         = "image-2"
    controlplane_user_data = "controlplane-2"
    worker_user_data       = "worker-2"
  }

  assert {
    condition = alltrue([
      for name, node in {
        controlplane = module.controlplane_instance_group.instance_all_attributes[0]
        worker       = module.worker_instance_group.instance_all_attributes[0]
      } :
      node.metadata.user_data == base64encode("${name}-1") &&
      node.source_details[0].source_id == "image-1"
    ])
    error_message = "New user data or a new image must not touch running nodes."
  }
}
