terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.6"
    }
  }
}

provider "docker" {}

resource "docker_network" "lab" {
  name = "prodops-net"
}

resource "docker_volume" "pgdata" {
  name = "prodops-pgdata"
}

# Sacrificial resource used to practise drift detection. Never use real data stores for drills.
resource "docker_network" "drill" {
  name = "prodops-drill-net"
}
