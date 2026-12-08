# Envío de mails de fitness-app (código para entrar) con Resend desde
# mail.fixcomap.com, en la región eu-west-1 (Irlanda). Un subdominio aparte: no
# toca el MX de fixcomap.com (Cloudflare Email Routing) ni su DMARC, que con
# alineación relajada ya cubre a mail.fixcomap.com.
#
# Resend (Forge) pide tres registros: el DKIM y dos CNAME a forge.rmta.net, que
# reemplazan al MX y al SPF de send.mail de antes (un CNAME no puede convivir
# con otros registros del mismo nombre). Los CNAME van sin proxy: proxiados no
# resuelven como CNAME y Resend no los verifica. Los valores no son secretos:
# son públicos en DNS.
locals {
  resend_dominio = "mail.fixcomap.com"
  resend_dkim    = "p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQCsrYyqmJbwxpKsq9/7nAo0+jW97hrpEmB0OvB/9K/s7MWEYaKotkEboxXWzQeM48+HnLaXC9sMPrVDu6Sccj0Pw8aO4OSHE32BXJkeskjhSTz35n9e9+PG+nGvCmX/v+aoy7x1J1I1jl4iqMs83gbsmzmi8XJEIjx9VAUjhtImIQIDAQAB"
}

resource "cloudflare_dns_record" "resend_dkim" {
  zone_id = var.cloudflare_zone_id
  name    = "resend._domainkey.${local.resend_dominio}"
  type    = "TXT"
  content = "\"${local.resend_dkim}\""
  ttl     = 1
  proxied = false
  comment = "Resend: DKIM de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}

resource "cloudflare_dns_record" "resend_rsend" {
  zone_id = var.cloudflare_zone_id
  name    = "rsend.${local.resend_dominio}"
  type    = "CNAME"
  content = "rsend-euw1.forge.rmta.net"
  ttl     = 1
  proxied = false
  comment = "Resend: rsend de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}

resource "cloudflare_dns_record" "resend_send" {
  zone_id = var.cloudflare_zone_id
  name    = "send.${local.resend_dominio}"
  type    = "CNAME"
  content = "send.forge.rmta.net"
  ttl     = 1
  proxied = false
  comment = "Resend: Return-Path de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}
