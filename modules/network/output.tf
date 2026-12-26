output "vpc_id" {
  value = module.vpc.vpc_id
}

output "vpc_name" {
  value = "vpc-${var.application_name}-${var.environment}"
}

output "vpc_cidr" {
  value = var.vpc_cidr
}

output "internet_gateway_id" {
  value = module.vpc.igw_id
}

output "public_subnet_ids" {
  value = module.vpc.public_subnets
}

output "public_subnet_cidrs" {
  value = var.public_subnet_cidrs
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "private_subnet_cidrs" {
  value = var.private_subnet_cidrs
}

output "availability_zones" {
  value = module.vpc.azs
}

output "public_route_table_ids" {
  value = module.vpc.public_route_table_ids
}

output "private_route_table_ids" {
  value = module.vpc.private_route_table_ids
}