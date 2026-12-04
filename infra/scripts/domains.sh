#!/usr/bin/env bash
# Dominios propios con certificado administrado (gratis) por Azure.
# Paso 1: muestra los registros DNS a crear. Paso 2 (--bind): los vincula cuando el DNS ya propagó.
set -euo pipefail
ENV="${1:?staging|prod}"; MODE="${2:-}"
DOMAIN="${DOMAIN:-dotforeach.com}"   # dominio base (DNS en Cloudflare, registros en "DNS only")
RG="rg-commit-$ENV"
if [ "$ENV" = "prod" ]; then WEB=commit.$DOMAIN; API=api-commit.$DOMAIN; else WEB=staging-commit.$DOMAIN; API=api-staging-commit.$DOMAIN; fi
CAE_ID=$(az containerapp env show -g Noxi -n noxi-env --query id -o tsv)
VERIFY=$(az containerapp env show -g Noxi -n noxi-env --query properties.customDomainConfiguration.customDomainVerificationId -o tsv)
WEB_FQDN=$(az containerapp show -g "$RG" -n "commit-$ENV-web" --query properties.configuration.ingress.fqdn -o tsv)
API_FQDN=$(az containerapp show -g "$RG" -n "commit-$ENV-api" --query properties.configuration.ingress.fqdn -o tsv)

if [ "$MODE" != "--bind" ]; then
  cat <<DNS
Crea estos registros en el DNS de $DOMAIN (en Cloudflare, "DNS only"):
  CNAME  ${WEB%.$DOMAIN}          →  $WEB_FQDN
  TXT    asuid.${WEB%.$DOMAIN}    →  $VERIFY
  CNAME  ${API%.$DOMAIN}          →  $API_FQDN
  TXT    asuid.${API%.$DOMAIN}    →  $VERIFY
Cuando propaguen: infra/scripts/domains.sh $ENV --bind
DNS
  exit 0
fi

for pair in "commit-$ENV-web:$WEB" "commit-$ENV-api:$API"; do
  APP="${pair%%:*}"; HOST="${pair#*:}"
  az containerapp hostname add -g "$RG" -n "$APP" --hostname "$HOST" -o none 2>/dev/null || true
  az containerapp hostname bind -g "$RG" -n "$APP" --hostname "$HOST" --environment "$CAE_ID" --validation-method CNAME -o none
  echo "✔ https://$HOST"
done
