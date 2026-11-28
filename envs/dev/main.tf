module "network" {
  source = "../../modules/network"

  name = "oidc-sandbox"
}

module "alb" {
  source = "../../modules/alb"

  name               = "oidc-sandbox"
  vpc_id             = module.network.vpc_id
  subnet_ids         = module.network.public_subnet_ids
  zone_name          = "okmkm.dev"
  fqdn               = "bi.okmkm.dev"
  oidc_client_id     = var.oidc_client_id
  oidc_client_secret = var.oidc_client_secret
}
