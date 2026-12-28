variable "cluster_name" {
  description = "The name of the MSK cluster"
  type        = string
}

variable "tags"{
  description = "Tags to apply to the MSK cluster"
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  description = "The ID of the VPC where the MSK cluster will be deployed"
  type        = string
}

variable "private_subnet_ids" {
  description = "A list of private subnet IDs for the MSK cluster"
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2 && length(var.private_subnet_ids) <= 3
    error_message = "Provide 2 or 3 private subnets, one per Availability Zone."
  }
}

variable "kms_key_arn" {
  description = "Existing customer managed KMS key ARN used for MSK storage/in-cluster encryption, SCRAM secrets, Cloudwatch Log Groups."
  type        = string
}

variable "kafka_version" {
  description = "Apache Kafka version. The default is 3.9.1, which is the latest version supported by MSK as of 2024-06-05. See https://docs.aws.amazon.com/msk/latest/developerguide/supported-kafka-versions.html for more information."
  type        = string
  default     = "4.2.0"
}

variable "broker_instance_type" {
  description = "The broker instance type for the MSK cluster. Use m5/m7g for production."
  type        = string
  default     = "kafka.t3.small"
}

variable "number_of_broker_nodes" {
  description = "The number of broker nodes for the MSK cluster. The default is 3, which is the minimum required for a production-ready cluster."
  type        = number
  default     = 3

  # validation {
  #   condition     = var.number_of_broker_nodes >= 3 && var.number_of_broker_nodes <= 9 && var.number_of_broker_nodes % 3 == 0
  #   error_message = "Provide a number of broker nodes between 3 and 9."
  # }
}

variable "broker_volume_in_gb" {
  description = "The size of the EBS volume for each broker node in GB. The default is 100 GB, which is the minimum required for a production-ready cluster."
  type        = number
  default     = 100

  # validation {
  #   condition     = var.broker_volume_in_gb >= 100 && var.broker_volume_in_gb <= 16384
  #   error_message = "Provide a broker volume size between 100 and 16384 GB."
  # }
}

variable "provisioned_throughput_mibps" {
  description = "The provisioned throughput in MiB per second for the MSK cluster. Requies kafka.m5.4xlarge or larger broker instance types. The default is null, which means that provisioned throughput is not enabled."
  type        = number
  default     = null
}

variable "storage_autoscaling_max_gb" {
  description = "Max per-broker storage for autoscaling."
  type        = number
  default     = 4000
}

variable "storage_autoscaling_min_gb" {
  description = "Min per-broker storage for autoscaling."
  type        = number
  default     = 1
}

variable "storage_autoscaling_target_utilization"{
    description = "Target utilization for storage autoscaling."
    type        = number
    default     = 70
}

variable "enhanced_monitoring" {
  description = "DEFAULT, PER_BROKER, PER_TOPIC_PER_BROKER, PER_TOPIC_PER_PARTITION."
  type        = string
  default     = "PER_TOPIC_PER_PARTITION"

  validation {
    condition     = contains(["DEFAULT", "PER_BROKER", "PER_TOPIC_PER_BROKER", "PER_TOPIC_PER_PARTITION"], var.enhanced_monitoring)
    error_message = "Enhanced monitoring must be one of: DEFAULT, PER_BROKER, PER_TOPIC_PER_BROKER, PER_TOPIC_PER_PARTITION."
  }
}

variable "enable_open_monitoring" {
  description = "Enable Prometheus JMX exporter for monitoring."
  type        = bool
  default     = true
}

variable "server_properties_overrides" {
  description = "Overrides merged on top of the best-practices KAfka server properties."
  type        = map(string)
  default     = {}
}

variable "allowed_client_security_group_ids"{
    description = "List of security group IDs that are allowed to connect to the brokers."
    type        = list(string)
    default     = []
}

variable "allowed_client_cidr_blocks"{
    description = "List of CIDR blocks that are allowed to connect to the brokers."
    type        = list(string)
    default     = []
}

variable "tls_certificate_authority_arn" {
  description = "ACM Private CA ARNs for mutual TLS client authentication."
  type        = list(string)
  default     = []
}

variable "scram_usernames" {
  description = "List of SCRAM usernames for authentication."
  type        = list(string)
  default     = []
}

variable "log_retention_days"{
    description = "Cloudwatch log retention for broker logs. Default is 14 days."
    type        = number
    default     = 14        
}

variable "alarm_actions"{
    description = "SNS Topic ARNs for Cloudwatch alarms. Default is empty list."
    type        = list(string)
    default     = []
}

variable "cpu_alarm_threshold"{
    description = "Broker CpuUser+CpuSystem threshold for Cloudwatch alarm. AWS Recommends < 60"
    type        = number
    default     = 60        
}

variable "disk_alarm_threshold"{
    description = "KafkaDataLogsDiskUsed percent threshold."
    type        = number
    default     = 85        
}

variable "heap_alarm_threshold"{
    description = "HeapMemoryAfterGC percent threshold."
    type        = number
    default     = 60        
}

variable "consumer_lag_alarms"{
    description = "Consumer lag alarms keyed by arbitary name. Requires PEr_TOPIC_PER_PERTITION monitoring."
    type = map(object({
        consumer_group = string
        topic = string
        threshold = number
    }
    ))
}

variable "monitored_topics"{
  description = "Topics shown on the dashboard"
  type = list(string)
  default = []
}
