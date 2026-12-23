locals {
  # The name changes with the image, so a new version or extension set is imported again.
  archive_name = "talos-${substr(sha256(var.image_url), 0, 8)}-oracle-arm64.oci"

  # Oracle reads this from the archive. Without it the image gets BIOS firmware, which does not boot.
  image_metadata = {
    version = 2
    externalLaunchOptions = {
      firmware                      = "UEFI_64"
      networkType                   = "PARAVIRTUALIZED"
      bootVolumeType                = "PARAVIRTUALIZED"
      remoteDataVolumeType          = "PARAVIRTUALIZED"
      localDataVolumeType           = "PARAVIRTUALIZED"
      launchOptionsSource           = "PARAVIRTUALIZED"
      pvAttachmentVersion           = 2
      pvEncryptionInTransitEnabled  = true
      consistentVolumeNamingEnabled = true
    }
    imageCapabilityData    = null
    imageCapsFormatVersion = null
    operatingSystem        = "Talos"
    operatingSystemVersion = var.talos_version
    additionalMetadata = {
      shapeCompatibilities = [{
        internalShapeName = "VM.Standard.A1.Flex"
        ocpuConstraints   = null
        memoryConstraints = null
      }]
    }
  }
}

data "oci_objectstorage_namespace" "default_namespace" {}

resource "oci_objectstorage_bucket" "images_bucket" {
  compartment_id = var.compartment_id
  name           = var.images_bucket
  namespace      = data.oci_objectstorage_namespace.default_namespace.namespace
  storage_tier   = "Standard"
}

# Temporary upload link, so the upload needs no Oracle CLI.
resource "oci_objectstorage_preauthrequest" "upload" {
  access_type  = "ObjectWrite"
  bucket       = oci_objectstorage_bucket.images_bucket.name
  name         = "talos-image-upload"
  namespace    = data.oci_objectstorage_namespace.default_namespace.namespace
  object_name  = local.archive_name
  time_expires = timeadd(plantimestamp(), "24h")

  lifecycle {
    ignore_changes = [time_expires]
  }
}

# Created empty, then filled by the upload. The provider's own "source" needs the file on disk for every plan.
resource "oci_objectstorage_object" "talos_image_archive" {
  bucket    = oci_objectstorage_bucket.images_bucket.name
  namespace = data.oci_objectstorage_namespace.default_namespace.namespace
  object    = local.archive_name

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      cd "$dir"
      curl -fsSL --retry 3 -o oracle-arm64.qcow2 "$IMAGE_URL"
      printf '%s' "$IMAGE_METADATA" > image_metadata.json
      tar -czf image.oci oracle-arm64.qcow2 image_metadata.json
      curl -fsS --retry 3 -o /dev/null -T image.oci "$UPLOAD_URL"
    EOT
    environment = {
      IMAGE_METADATA = jsonencode(local.image_metadata)
      IMAGE_URL      = var.image_url
      UPLOAD_URL     = oci_objectstorage_preauthrequest.upload.full_path
    }
  }

  lifecycle {
    # A new name alone would only rename the old object.
    replace_triggered_by = [oci_objectstorage_preauthrequest.upload]
  }
}

resource "oci_core_image" "talos_arm64" {
  compartment_id = oci_objectstorage_bucket.images_bucket.compartment_id
  display_name   = "Talos ARM64"
  launch_mode    = "PARAVIRTUALIZED"

  image_source_details {
    bucket_name              = oci_objectstorage_bucket.images_bucket.name
    namespace_name           = data.oci_objectstorage_namespace.default_namespace.namespace
    object_name              = oci_objectstorage_object.talos_image_archive.object
    operating_system         = "Talos Linux"
    operating_system_version = var.talos_version
    source_image_type        = "QCOW2"
    source_type              = "objectStorageTuple"
  }

  timeouts {
    create = "30m"
  }
}
