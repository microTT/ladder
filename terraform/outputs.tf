output "instance_id" {
  description = "ID of the dedicated EC2 instance."
  value       = aws_instance.private_wg_proxy.id
}

output "instance_public_ip" {
  description = "Public IPv4 address of the dedicated EC2 instance."
  value       = aws_instance.private_wg_proxy.public_ip
}

output "instance_public_dns" {
  description = "Public DNS of the dedicated EC2 instance."
  value       = aws_instance.private_wg_proxy.public_dns
}

output "security_group_id" {
  description = "Security group protecting the dedicated EC2 instance."
  value       = aws_security_group.private_wg_proxy.id
}

output "ssh_user" {
  description = "SSH user expected for the dedicated EC2 instance."
  value       = var.ssh_user
}

output "wireguard_udp_endpoint" {
  description = "Convenience endpoint string for the WireGuard listener."
  value       = "${aws_instance.private_wg_proxy.public_ip}:${var.wireguard_listen_port}"
}
