# Data layer (owner: Kareem Hamdi). No credentials are exported.

output "db_address" {
  description = "Private DNS name of the RDS MySQL instance (resolves inside the VPC)."
  value       = aws_db_instance.main.address
}

output "db_port" {
  description = "Database port."
  value       = aws_db_instance.main.port
}

output "db_name" {
  description = "Name of the application database."
  value       = aws_db_instance.main.db_name
}
