# Envío de mails de fitness-app (código para entrar) con Resend desde
# mail.fixcomap.com, en la región eu-west-1 (Irlanda). Un subdominio aparte: no
# toca el MX de fixcomap.com (Cloudflare Email Routing) ni su DMARC, que con
# alineación relajada ya cubre a mail.fixcomap.com.
#
# MX y SPF son fijos para la región. El DKIM lo genera Resend al dar de alta el
# dominio: copiar su "p=..." en local.resend_dkim; mientras esté vacío, ese
# registro no se crea. Los valores no son secretos: son públicos en DNS.
locals {
  resend_dominio = "mail.fixcomap.com"
  resend_region  = "eu-west-1"
  resend_dkim    = ""
}

resource "cloudflare_dns_record" "resend_mx" {
  zone_id  = var.cloudflare_zone_id
  name     = "send.${local.resend_dominio}"
  type     = "MX"
  content  = "feedback-smtp.${local.resend_region}.amazonses.com"
  priority = 10
  ttl      = 1
  proxied  = false
  comment  = "Resend: rebotes de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}

resource "cloudflare_dns_record" "resend_spf" {
  zone_id = var.cloudflare_zone_id
  name    = "send.${local.resend_dominio}"
  type    = "TXT"
  content = "\"v=spf1 include:amazonses.com ~all\""
  ttl     = 1
  proxied = false
  comment = "Resend: SPF de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}

resource "cloudflare_dns_record" "resend_dkim" {
  count = local.resend_dkim == "" ? 0 : 1

  zone_id = var.cloudflare_zone_id
  name    = "resend._domainkey.${local.resend_dominio}"
  type    = "TXT"
  content = "\"${local.resend_dkim}\""
  ttl     = 1
  proxied = false
  comment = "Resend: DKIM de mail.fixcomap.com (fitness-app, OpenTofu, infra/dns)"
}
