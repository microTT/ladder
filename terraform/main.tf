locals {
  project_name = "private-wg-proxy"
  common_tags = merge(
    {
      Project   = local.project_name
      ManagedBy = "terraform"
    },
    var.tags,
  )
}

resource "aws_security_group" "private_wg_proxy" {
  name_prefix = "${var.name_prefix}-"
  description = "Security group for the dedicated private WireGuard proxy node"
  vpc_id      = var.vpc_id

  ingress {
    description = "SSH from explicit client CIDRs"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.ssh_allowed_cidrs
  }

  ingress {
    description = "WireGuard UDP ingress"
    from_port   = var.wireguard_listen_port
    to_port     = var.wireguard_listen_port
    protocol    = "udp"
    cidr_blocks = var.wireguard_allowed_cidrs
  }

  egress {
    description = "Outbound internet access for package installs and egress traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-sg"
  })
}

resource "aws_instance" "private_wg_proxy" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  key_name                    = var.key_name
  associate_public_ip_address = var.associate_public_ip_address
  vpc_security_group_ids      = [aws_security_group.private_wg_proxy.id]
  user_data = templatefile("${path.module}/../cloud-init/private-wg-proxy.yaml.tftpl", {
    remote_app_dir = var.remote_app_dir
    ssh_user       = var.ssh_user
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size           = var.root_volume_size_gb
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-ec2"
  })
}
