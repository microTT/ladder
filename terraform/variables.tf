variable "aws_region" {
  description = "AWS region for the dedicated EC2 instance."
  type        = string
}

variable "ami_id" {
  description = "AMI ID for the dedicated EC2 instance."
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID where the dedicated EC2 instance is created."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID that owns the target subnet."
  type        = string
}

variable "key_name" {
  description = "Existing AWS EC2 key pair name used for SSH access."
  type        = string
}

variable "ssh_allowed_cidrs" {
  description = "Explicit SSH ingress CIDRs. 0.0.0.0/0 is rejected by design."
  type        = list(string)

  validation {
    condition     = length(var.ssh_allowed_cidrs) > 0
    error_message = "ssh_allowed_cidrs must contain at least one explicit client CIDR."
  }

  validation {
    condition     = alltrue([for cidr in var.ssh_allowed_cidrs : cidr != "0.0.0.0/0"])
    error_message = "ssh_allowed_cidrs must not include 0.0.0.0/0."
  }
}

variable "wireguard_allowed_cidrs" {
  description = "CIDRs allowed to reach the WireGuard UDP port."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "name_prefix" {
  description = "Prefix used for instance and security group names."
  type        = string
  default     = "private-wg-proxy"
}

variable "instance_type" {
  description = "EC2 instance type for the dedicated WireGuard node."
  type        = string
  default     = "t3.micro"
}

variable "associate_public_ip_address" {
  description = "Whether to associate a public IPv4 address with the instance."
  type        = bool
  default     = true
}

variable "root_volume_size_gb" {
  description = "Root EBS volume size in GiB."
  type        = number
  default     = 16
}

variable "wireguard_listen_port" {
  description = "UDP port exposed for WireGuard."
  type        = number
  default     = 51820

  validation {
    condition     = var.wireguard_listen_port >= 1 && var.wireguard_listen_port <= 65535
    error_message = "wireguard_listen_port must be between 1 and 65535."
  }
}

variable "remote_app_dir" {
  description = "Remote application directory prepared by cloud-init or scripts."
  type        = string
  default     = "/opt/private-wg-proxy"
}

variable "ssh_user" {
  description = "SSH user expected on the dedicated EC2 instance."
  type        = string
  default     = "ubuntu"
}

variable "tags" {
  description = "Additional tags applied to AWS resources."
  type        = map(string)
  default     = {}
}
