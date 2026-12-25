terraform {
  required_version = "~> 1.13"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.29"
    }
  }

  # State lives in a Cloudflare R2 bucket. Credentials and the account endpoint
  # come from the environment: AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY and
  # AWS_ENDPOINT_URL_S3 (https://<account id>.r2.cloudflarestorage.com).
  backend "s3" {
    bucket       = "domain-records-tfstate"
    key          = "cloudflare/terraform.tfstate"
    region       = "auto"
    use_lockfile = true

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
    use_path_style              = true
  }
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with DNS edit on every zone in records.yaml (TF_VAR_cloudflare_api_token)."
  type        = string
  sensitive   = true
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

locals {
  zones = yamldecode(file("${path.module}/records.yaml"))

  # One entry per record, with the name expanded to the full hostname.
  flat = flatten([
    for zone, records in local.zones : [
      for r in records : merge(r, {
        zone = zone
        fqdn = r.name == "@" || r.name == zone ? zone : (endswith(r.name, ".${zone}") ? r.name : "${r.name}.${zone}")
      })
    ]
  ])

  # Records sharing a type and name (two MX hosts, two TXT values) need the
  # value in their key to stay distinct; everything else is keyed "TYPE name",
  # so editing a value updates the record in place.
  groups = { for r in local.flat : "${r.type} ${r.fqdn}" => r... }

  records = merge([
    for group, rs in local.groups : {
      for r in rs : (length(rs) == 1 ? group : "${group} ${substr(md5(r.value), 0, 8)}") => r
    }
  ]...)
}

data "cloudflare_zone" "this" {
  for_each = local.zones

  filter = {
    name = each.key
  }
}

resource "cloudflare_dns_record" "this" {
  for_each = local.records

  zone_id = data.cloudflare_zone.this[each.value.zone].zone_id
  name    = each.value.fqdn
  type    = each.value.type
  # CAA records are sent as structured data; "0 issue \"ca.example\"" in
  # records.yaml is split into its three parts here.
  content = each.value.type == "CAA" ? null : each.value.value
  data = each.value.type == "CAA" ? {
    flags = tonumber(regex("^(\\d+) (\\S+) \"(.*)\"$", each.value.value)[0])
    tag   = regex("^(\\d+) (\\S+) \"(.*)\"$", each.value.value)[1]
    value = regex("^(\\d+) (\\S+) \"(.*)\"$", each.value.value)[2]
  } : null
  ttl      = try(each.value.ttl, 1)
  proxied  = try(each.value.proxied, false)
  priority = try(each.value.priority, null)
  comment  = try(each.value.comment, null)
}

# Adopts the record Cloudflare Email Sending created. Remove this block once it has been applied.
import {
  to = cloudflare_dns_record.this["TXT _dmarc.mail.mental-health.support"]
  id = "bc552c5700e8540994d638aff61555b1/8c1240f2ed60bf7354b70e07ab042e81"
}
