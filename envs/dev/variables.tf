# TF_VAR_oidc_client_id / TF_VAR_oidc_client_secret で渡す
variable "oidc_client_id" {
  type = string
}

variable "oidc_client_secret" {
  type      = string
  sensitive = true
}
