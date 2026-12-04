# Domain Records

DNS records for my domains, managed with [OpenTofu](https://opentofu.org) and the Cloudflare provider. [records.yaml](records.yaml) is the source of truth; state lives in a Cloudflare R2 bucket.

## Changing a record

1. Edit [records.yaml](records.yaml) on a branch and open a pull request.
1. The workflow comments the plan on the pull request. Check it shows only what you meant.
1. Merge. The push to `main` applies the plan.

A weekly run plans without applying and fails if live DNS has drifted from the file.

```yaml
example.com:
  - name: www # relative to the zone; "@" is the apex
    type: CNAME
    value: example.github.io
    # proxied: true # optional, default false
    # ttl: 300 # optional, default 1 (automatic)
    # priority: 10 # MX only
    # comment: why this exists
```

Notes:

- Only records listed in the file are managed. Records Cloudflare creates and locks itself (Email Routing MX/SPF/DKIM, Worker custom domains) are deliberately left out.
- A record is tracked by its type and name, so changing a value updates it in place. Where several records share a type and name (two TXT values, say), the value is part of the identity: changing one replaces it, and adding a second value to a name that had one replaces the first.
- TXT values are written exactly as Cloudflare stores them, including any inner quotes.
- CAA values use the form `0 issue "ca.example"`.

## Adopting a record that already exists

Never recreate a live record. Add it to `records.yaml`, then add an `import` block with the ID `<zone id>/<record id>` and let the plan show it as an import with no changes:

```hcl
import {
  to = cloudflare_dns_record.this["CNAME www.example.com"]
  id = "<zone id>/<record id>"
}
```

Remove the block once it has been applied.

## Running locally

```bash
cp .env.example .env # fill in the values
set -a; . ./.env; set +a
tofu init
tofu plan
```

The workflow needs the same four values as repository secrets: `TF_VAR_CLOUDFLARE_API_TOKEN`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` and `R2_ENDPOINT`.
