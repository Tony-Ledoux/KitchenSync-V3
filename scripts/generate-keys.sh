#!/usr/bin/env bash
# Generate the RS256 key pair for KitchenSync (dev/demo only).
#   - auth-service signs access tokens with the PRIVATE key
#   - api-gateway verifies signatures with the PUBLIC key
# Output: infra/keys/private.pem + infra/keys/public.pem (both git-ignored)
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p infra/keys

if [[ -f infra/keys/private.pem && -f infra/keys/public.pem ]]; then
  echo "Keys already exist in infra/keys/ — leaving them untouched."
  exit 0
fi

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out infra/keys/private.pem
openssl pkey -in infra/keys/private.pem -pubout -out infra/keys/public.pem
chmod 600 infra/keys/private.pem
chmod 644 infra/keys/public.pem

echo "Generated:"
echo "  infra/keys/private.pem  (used by auth-service only)"
echo "  infra/keys/public.pem   (used by api-gateway only)"
