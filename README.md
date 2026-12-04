# Domain Records

DNS records for all my domains. [records.yaml](records.yaml) is the only source of truth: GitHub Actions applies it to Cloudflare with [OpenTofu](https://opentofu.org), and the run fails if Cloudflare holds a record this file does not list.

Do not add or edit records in the Cloudflare dashboard. Change the file.

## Changing a record

1. Edit [records.yaml](records.yaml) on a branch and open a pull request.
1. The workflow comments the plan on the pull request. Check it shows only what you meant.
1. Merge. The push to `main` applies the plan.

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

- TXT values are written exactly as Cloudflare stores them, including any inner quotes.
- CAA values use the form `0 issue "ca.example"`.
- A record is tracked by its type and name, so changing a value updates it in place. Where several records share a type and name (two TXT values, say), the value is part of the identity: changing one replaces it, and adding a second value to a name that had one replaces the first.

## What the workflow does

[.github/workflows/main.yaml](.github/workflows/main.yaml) runs:

| When | What |
|---|---|
| Pull request | Plan, posted as a comment |
| Push to `main` | Plan, then apply |
| Mondays 06:00 UTC | Plan only; fails if live DNS has drifted from the file |

Every run ends with [scripts/check-unmanaged.sh](scripts/check-unmanaged.sh), which fails if any editable record in Cloudflare is missing from the state. Fix a failure by adopting the record (below) or deleting it.

## Records that are not in the file

Cloudflare creates and locks some records itself: the MX, SPF and DKIM records of Email Routing, and the record behind a Worker custom domain. The DNS API refuses edits to them, so they cannot live in `records.yaml`. They belong to the feature that made them and are skipped by the check.

## Adopting a record that already exists

Never recreate a live record. Add it to `records.yaml`, then add an `import` block in `main.tf` with the ID `<zone id>/<record id>`, and check the plan shows an import with no changes:

```hcl
import {
  to = cloudflare_dns_record.this["CNAME www.example.com"]
  id = "<zone id>/<record id>"
}
```

Remove the block once it has been applied.

## Adding a domain

Add the zone to Cloudflare, give the API token DNS edit on it, then add the domain as a new top-level key in `records.yaml`.

## Running locally

Tools are pinned with [mise](https://mise.jdx.dev), which also loads `.env`.

```bash
mise install
cp .env.example .env # fill in the values
mise run plan        # what would change
mise run unmanaged   # live records the file does not manage
```

## Credentials

State lives in the Cloudflare R2 bucket `domain-records-tfstate`. The workflow reads four repository secrets:

| Secret | What |
|---|---|
| `TF_VAR_CLOUDFLARE_API_TOKEN` | Cloudflare API token with DNS edit on every zone |
| `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | R2 API token, Object Read & Write on the state bucket |
| `R2_ENDPOINT` | `https://<account id>.r2.cloudflarestorage.com` |
