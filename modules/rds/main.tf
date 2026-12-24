resource "aws_security_group" "this" {
  name        = "${var.identifier}-rds"
  description = "Security group for the ${var.identifier} RDS instance"
  vpc_id      = var.vpc_id
  egress      = []
  tags        = var.tags
}

module "rds" {
  source  = "terraform-aws-modules/rds/aws"
  version = "7.2.2"

  identifier = var.identifier

  family              = var.family
  engine              = var.engine
  engine_version      = var.engine_version
  instance_class      = var.instance_class
  allocated_storage   = var.allocated_storage
  db_name             = var.database_name
  username            = var.master_username
  port                = var.port
  publicly_accessible = false

  manage_master_user_password         = true
  iam_database_authentication_enabled = true
  storage_encrypted                   = true
  deletion_protection                 = var.deletion_protection
  skip_final_snapshot                 = var.skip_final_snapshot

  create_db_subnet_group = true
  subnet_ids             = var.subnet_ids
  vpc_security_group_ids = [aws_security_group.this.id]

  tags = var.tags
}