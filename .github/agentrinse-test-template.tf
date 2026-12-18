terraform {
  required_providers {
    coder  = { source = "coder/coder" }
    docker = { source = "kreuzwerker/docker" }
  }
}
data "coder_workspace" "me" {}
resource "coder_agent" "main" {
  arch = "amd64"
  os   = "linux"
  dir  = "/home/node"
}
module "agentrinse" {
  source   = "./agentrinse"
  agent_id = coder_agent.main.id
}
resource "docker_volume" "home" {
  name = "coder-agentrinse-home"
}
resource "docker_container" "workspace" {
  count        = data.coder_workspace.me.start_count
  name         = "coder-agentrinse-test"
  image        = "node:24-bookworm"
  user         = "node"
  network_mode = "host"
  entrypoint   = ["sh", "-c", coder_agent.main.init_script]
  env          = ["CODER_AGENT_TOKEN=${coder_agent.main.token}", "HOME=/home/node"]
  volumes {
    container_path = "/home/node"
    volume_name    = docker_volume.home.name
  }
}
