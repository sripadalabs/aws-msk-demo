variable "aws_region" {
  type = string
}

variable "cluster_arn" {
  type = string
}

# Use the cluster's bootstrap_brokers_sasl_iam value.
variable "bootstrap_brokers_sasl_iam" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

# Security groups attached to the MSK brokers.
variable "msk_security_group_ids" {
  type = list(string)
}

variable "create_msk_ingress_rules" {
  type    = bool
  default = true
}

variable "function_name" {
  type    = string
  default = "msk-connectivity-check"
}

variable "test_topic" {
  type    = string
  default = "lambda-connectivity-test"
}

variable "replication_factor" {
  type    = number
  default = 3
}

variable "lambda_zip_path" {
  type    = string
  default = "lambda.zip"
}
