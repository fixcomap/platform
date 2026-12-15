# Lectura única de catalog/*.yaml para todas las capas (dns, platform, webapp):
# cada una deriva de aquí lo que gestiona, con los mismos defaults. Solo
# expresiones, sin recursos. El esquema lo valida el job catalog de pr-checks.
variable "dir" {
  description = "Ruta a catalog/ desde la capa que llama."
  type        = string
}

locals {
  all = {
    for f in fileset(var.dir, "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(file("${var.dir}/${f}"))
  }

  static = { for k, v in local.all : k => v.static if v.type == "static" }

  webapps = {
    for k, v in local.all : k => {
      service    = v.webapp.service
      runtime    = try(v.webapp.runtime, "go")
      public     = try(v.webapp.public, false)
      monitoring = try(v.webapp.monitoring, false)
      # vertex_ai: la cuenta de runtime puede llamar a Vertex AI (se factura en el proyecto).
      vertex_ai = try(v.webapp.vertex_ai, false)
      # separate_runtime: desarrollo con su propia cuenta de runtime (<service>-dev-runtime) en vez de
      # compartir <service>-runtime con producción. Cada una lee solo los secretos de su entorno, así que
      # código que corre en desarrollo no alcanza los de producción. Solo con webapp.secrets (no legacy).
      separate_runtime = try(v.webapp.separate_runtime, false)
      # Tamaño y techo de instancias de Cloud Run; webapp.<entorno>.memory y .max_instances los pisan
      # en ese entorno. 256Mi y 2 por defecto (free tier y tope de gasto ante un pico).
      memory        = try(v.webapp.memory, "256Mi")
      max_instances = try(v.webapp.max_instances, 2)
      health_path   = try(v.webapp.health_path, "/health")
      # Sonda de disponibilidad: por defecto health_path; una ruta sin base
      # deja que Neon se suspenda entre sondas.
      uptime_path = try(v.webapp.uptime_path, try(v.webapp.health_path, "/health"))
      # Contrato original (plantilla): APP_CONFIG + DATABASE_URL_FILE, secretos
      # <service>-config y <service>-database-url compartidos por los dos entornos.
      # Con webapp.secrets, en su lugar una variable de entorno por secreto y
      # entorno: <servicio>-<variable en kebab-case>.
      legacy      = try(v.webapp.secrets, null) == null
      secrets     = try(v.webapp.secrets, [])
      env         = try(v.webapp.env, {})
      migrate     = try(v.webapp.migrate, "")
      front       = try(v.webapp.front, null)
      production  = v.webapp.production
      development = v.webapp.development
    } if v.type == "webapp"
  }

  # Un servicio Cloud Run por webapp y entorno: <service> y <service>-dev.
  webapp_services = merge([
    for k, w in local.webapps : {
      for e in ["production", "development"] : (e == "production" ? w.service : "${w.service}-dev") => {
        webapp      = k
        environment = e
        hostnames   = w[e].hostnames
        db_name     = try(w[e].db_name, "")
        # webapp.<entorno>.public pisa a webapp.public: desarrollo puede abrirse
        # antes de que exista el servicio de producción.
        public        = try(w[e].public, w.public)
        health_path   = w.health_path
        uptime_path   = w.uptime_path
        legacy        = w.legacy
        runtime_sa    = e == "development" && w.separate_runtime ? "${w.service}-dev-runtime" : "${w.service}-runtime"
        memory        = try(w[e].memory, w.memory)
        max_instances = try(w[e].max_instances, w.max_instances)
        config        = "${w.service}-config"
        database      = "${w.service}-database-url"
        migrate       = w.migrate
        # webapp.development.restricted (por defecto true con front): dev solo
        # para los emails del secreto compartido dev-acceso-emails (front tras
        # Cloudflare Access y la API con ACCESO_EMAILS). Producción nunca.
        restricted = e == "development" && w.front != null && try(w[e].restricted, true)
        # {api_url} y {front_url}: primer hostname de la API y del front en este entorno.
        # webapp.<entorno>.env pisa o suma variables a webapp.env solo en ese entorno.
        env = {
          for name, value in merge(w.env, try(w[e].env, {})) : name => replace(replace(value,
            "{api_url}", "https://${w[e].hostnames[0]}"),
          "{front_url}", "https://${try(w[e].front_hostnames[0], w[e].hostnames[0])}")
        }
        secrets = {
          for name in w.secrets : name => "${e == "production" ? w.service : "${w.service}-dev"}-${replace(lower(name), "_", "-")}"
        }
      }
    }
  ]...)

  # Front de una webapp en Cloud Run: proyecto de Pages como un static, con la
  # rama develop en los hostnames de desarrollo.
  fronts = { for k, w in local.webapps : k => w if w.front != null }

  pages_sites = merge(
    { for k, s in local.static : k => s.pages_project },
    { for k, w in local.fronts : k => w.front.pages_project },
  )

  # hostname => sitio y rama de Pages ("" = producción, si no <rama>.<proyecto>.pages.dev).
  pages_hostnames = merge(
    merge([for k, s in local.static : { for h in s.hostnames : h => { site = k, branch = "" } }]...),
    merge([for k, w in local.fronts : { for h in w.production.front_hostnames : h => { site = k, branch = "" } }]...),
    merge([for k, w in local.fronts : { for h in w.development.front_hostnames : h => { site = k, branch = "develop" } }]...),
  )
}

output "static" {
  description = "catalog/<k>.yaml type static => bloque static."
  value       = local.static
}

output "pages_sites" {
  description = "Sitio con proyecto de Cloudflare Pages (static o front de webapp) => nombre del proyecto."
  value       = local.pages_sites
}

output "pages_hostnames" {
  description = "hostname => { site, branch } del proyecto de Pages que lo sirve."
  value       = local.pages_hostnames
}

output "webapps" {
  description = "catalog/<k>.yaml type webapp => bloque webapp con defaults."
  value       = local.webapps
}

output "webapp_services" {
  description = "Servicio Cloud Run => webapp, entorno, hostnames, variables y nombres derivados."
  value       = local.webapp_services
}

output "restricted_fronts" {
  description = <<-EOT
    Sitios tras Cloudflare Access => hostnames, proyecto de Pages (sus previews también) y si
    incluye el *.pages.dev de producción: el front de dev de una webapp restringida o un static
    con static.restricted (privado también en producción).
  EOT
  value = merge(
    {
      for k, w in local.webapps : k => {
        hostnames     = try(w.development.front_hostnames, [])
        pages_project = try(w.front.pages_project, "")
        apex          = false
        label         = "desarrollo"
      } if w.front != null && try(w.development.restricted, true)
    },
    {
      for k, s in local.static : k => {
        hostnames     = s.hostnames
        pages_project = s.pages_project
        apex          = true
        label         = "privado"
      } if try(s.restricted, false)
    },
  )
}

output "webapp_hostnames" {
  description = "hostname de API => servicio Cloud Run."
  value       = merge([for s, e in local.webapp_services : { for h in e.hostnames : h => s }]...)
}
