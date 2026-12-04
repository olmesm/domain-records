#!/usr/bin/env bash
# Fails if Cloudflare holds a DNS record this repository does not manage.
# Compares every record the token can see against the IDs in the tofu state.
# Records Cloudflare creates and locks itself (read_only) cannot be managed
# through the DNS API and are reported but not counted.
# Needs: TF_VAR_cloudflare_api_token, an initialised tofu backend, curl, jq.
set -euo pipefail

: "${TF_VAR_cloudflare_api_token:?TF_VAR_cloudflare_api_token is not set}"

cf() {
  # The token goes to curl on stdin so it never appears in the process list.
  printf 'header = "Authorization: Bearer %s"\n' "$TF_VAR_cloudflare_api_token" |
    curl --silent --show-error --fail -K - "https://api.cloudflare.com/client/v4/$1"
}

managed=$(tofu state pull | jq '[.resources[] | select(.type == "cloudflare_dns_record") | .instances[].attributes.id]')

unmanaged=0
locked=0
while IFS=$'\t' read -r zone_id zone; do
  records=$(cf "zones/$zone_id/dns_records?per_page=5000")
  locked=$((locked + $(jq '[.result[] | select(.meta.read_only == true)] | length' <<<"$records")))
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "unmanaged: $zone  $line"
    unmanaged=$((unmanaged + 1))
  done < <(jq -r --argjson managed "$managed" '
    .result[] | select(.meta.read_only != true) | select(.id as $id | $managed | index($id) | not) |
    "\(.type) \(.name) -> \(.content)"' <<<"$records")
done < <(cf "zones?per_page=50" | jq -r '.result[] | [.id, .name] | @tsv')

echo "$locked record(s) locked by Cloudflare (Email Routing, Worker domains) skipped."
if [ "$unmanaged" -gt 0 ]; then
  echo "$unmanaged record(s) exist in Cloudflare but not in records.yaml. Add them to the file with an import block, or delete them."
  exit 1
fi
echo "Every editable DNS record in Cloudflare is managed by this repository."
