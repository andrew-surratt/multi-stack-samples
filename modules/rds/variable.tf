variable "identifier" {
  description = "Identifier for the RDS instance"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for the RDS security group"
  type        = string
}

variable "subnet_ids" {
  description = "Private subnet IDs for the RDS subnet group"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "At least two subnet IDs are required for the RDS subnet group."
  }
}

variable "database_name" {
  description = "Name of the PostgreSQL database"
  type        = string
}

variable "master_username" {
  description = "Master username managed by RDS"
  type        = string
}

variable "engine" {
  description = "RDS engine"
  type        = string
  default     = "postgres"
}

variable "engine_version" {
  description = "RDS engine version; null selects the AWS default"
  type        = string
  default     = null
}

variable "family" {
  description = "RDS parameter group family"
  type        = string
  default     = "postgres18"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}

variable "allocated_storage" {
  description = "Allocated storage in GiB"
  type        = number
  default     = 20
}

variable "port" {
  description = "Database port"
  type        = number
  default     = 5432
}

variable "deletion_protection" {
  description = "Whether deletion protection is enabled for the RDS instance"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Whether to skip the final snapshot when deleting the RDS instance"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags to apply to the RDS instance and security group"
  type        = map(string)
  default     = {}
}
