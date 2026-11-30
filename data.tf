# Data layer (owner: Kareem Hamdi): one private, encrypted, Single-AZ RDS MySQL instance.
#
# This file only consumes the network layer in network.tf. It does not create or
# modify a VPC, subnet, route table, NACL, or security group.
#
# Network resources reused (all defined in network.tf):
#   aws_subnet.private_db_a / aws_subnet.private_db_b  (through local.db_subnet_ids)
#   aws_security_group.db                              (allows 3306 from aws_security_group.app only)
#   local.db_port / local.name_prefix

# --- Database inputs ----------------------------------------------------------
# Kept here, as compute.tf does, so this branch changes only its own files
# (plus the outputs in outputs.tf).

variable "db_engine_version" {
  description = "RDS for MySQL major version. Keep it on a version in standard support to avoid Extended Support charges."
  type        = string
  default     = "8.4"
}

variable "db_instance_class" {
  description = "RDS instance class. db.t4g.micro is a small burstable class for the demo."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Allocated gp3 storage in GiB. 20 is the RDS for MySQL minimum for gp3; storage autoscaling stays off."
  type        = number
  default     = 20

  validation {
    condition     = var.db_allocated_storage >= 20 && var.db_allocated_storage <= 100
    error_message = "db_allocated_storage must be between 20 and 100 GiB for this project."
  }
}

variable "db_name" {
  description = "Name of the initial database created for the application."
  type        = string
  default     = "appdb"

  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_]{0,63}$", var.db_name))
    error_message = "db_name must start with a letter and use only letters, digits and underscores (max 64)."
  }
}

variable "db_backup_retention_days" {
  description = "Days of automated backups. The architecture requires backups to be on; 1 keeps backup storage cost lowest."
  type        = number
  default     = 1

  validation {
    condition     = var.db_backup_retention_days >= 1 && var.db_backup_retention_days <= 7
    error_message = "db_backup_retention_days must be between 1 and 7."
  }
}

# --- Credentials --------------------------------------------------------------
# PROVISIONAL: confirm this approach with Haitham (Security) before merging.
# No defaults on purpose. Supply at run time with TF_VAR_db_username and
# TF_VAR_db_password.
#
# The password is sent through the write-only argument password_wo, so it is not
# stored in the Terraform state. "ephemeral" also keeps it out of saved plan
# files, so supply it again when applying a saved plan. To change the password,
# supply the new value AND increment password_wo_version.
#
# The username is only "sensitive": hidden in CLI output, but still stored in the
# state. Write-only arguments need Terraform 1.11 or later.

variable "db_username" {
  description = "Master username for the database. No default; never commit it."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_]{0,15}$", var.db_username))
    error_message = "db_username must start with a letter and use only letters, digits and underscores (max 16)."
  }
}

variable "db_password" {
  description = "Master password for the database. No default; never commit it."
  type        = string
  sensitive   = true
  ephemeral   = true
  nullable    = false

  validation {
    condition = (
      length(var.db_password) >= 12 &&
      length(var.db_password) <= 41 &&
      can(regex("^[!-~]+$", var.db_password)) &&
      !can(regex("[/\"@]", var.db_password))
    )
    error_message = "db_password must be 12 to 41 printable ASCII characters, without spaces, '/', '\"' or '@'."
  }
}

# --- DB subnet group ----------------------------------------------------------
# Both private DB subnets (two zones), which RDS requires even for Single-AZ.

resource "aws_db_subnet_group" "main" {
  name        = "${local.name_prefix}-db-subnets"
  description = "Private DB subnets in two Availability Zones"
  subnet_ids  = values(local.db_subnet_ids)

  tags = {
    Name = "${local.name_prefix}-db-subnets"
  }
}

# --- Parameter group ----------------------------------------------------------
# Refuses unencrypted client connections (the application must connect with TLS).
# Client requirements are in docs/data-layer.md.

resource "aws_db_parameter_group" "main" {
  name        = "${local.name_prefix}-mysql-params"
  family      = "mysql${var.db_engine_version}"
  description = "MySQL parameters: require TLS"

  parameter {
    name  = "require_secure_transport"
    value = "1"
  }

  tags = {
    Name = "${local.name_prefix}-mysql-params"
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[0-9]+\\.[0-9]+$", var.db_engine_version))
      error_message = "db_engine_version must be a major version such as 8.4."
    }
  }
}

# --- RDS MySQL ----------------------------------------------------------------
# Billed per hour while it exists, plus storage. Demo settings: no final snapshot
# and no deletion protection, so "terraform destroy" removes the database AND ITS
# DATA. Production would reverse both.

resource "aws_db_instance" "main" {
  identifier = "${local.name_prefix}-mysql"

  engine                   = "mysql"
  engine_version           = var.db_engine_version
  engine_lifecycle_support = "open-source-rds-extended-support-disabled"
  instance_class           = var.db_instance_class

  # Storage: encrypted with the AWS managed RDS key (aws/rds).
  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name             = var.db_name
  username            = var.db_username
  password_wo         = var.db_password
  password_wo_version = 1

  # Network: private only, reachable through the existing DB security group.
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  port                   = local.db_port

  parameter_group_name = aws_db_parameter_group.main.name

  # Cost controls: one instance, no replicas, no paid monitoring or log exports.
  multi_az                     = false
  monitoring_interval          = 0
  performance_insights_enabled = false
  database_insights_mode       = "standard"

  backup_retention_period  = var.db_backup_retention_days
  delete_automated_backups = true
  copy_tags_to_snapshot    = true
  skip_final_snapshot      = true
  deletion_protection      = false

  auto_minor_version_upgrade = true

  tags = {
    Name = "${local.name_prefix}-mysql"
  }
}
