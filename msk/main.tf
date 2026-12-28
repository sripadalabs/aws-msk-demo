data "aws_vpc" "this"{
    id = var.vpc_id
}

locals{
    
    tags = merge(
        {
            "Cluster" = var.cluster_name
            "ManagedBy" = "Terraform"
            "Service" = "MSK"
        },
        var.tags
    )
    
    tls_enabled = length(var.tls_certificate_authority_arn) > 0    
    broker_ports = merge(
        {
            "9098" = "IAM Auth"
            "9096" = "SCRAM Auth"
        },
        local.tls_enabled ? {"9094" = "TLS Auth"} : {}
    )

    external_sg_rules = {
        for pair in setproduct(var.allowed_client_security_group_ids, keys(local.broker_ports)):
         "${pair[0]}-${pair[1]}" => {
            sg = pair[0]
            port = tonumber(pair[1])
            desc = local.broker_ports[pair[1]]
         }         
    }

    cidr_rules = {
        for pair in setproduct(var.allowed_client_cidr_blocks, keys(local.broker_ports)):
         "${pair[0]}-${pair[1]}" => {
            cidr = pair[0]
            port = tonumber(pair[1])
            desc = local.broker_ports[pair[1]]
         }         
    }

    scram_secret_arns = [for s in aws_secretsmanager_secret.scram : s.arn]

    server_properties = merge(
        {
            "auto.create.topics.enable" = "false"
            "default.replication.factor" = "3"
            "min.insync.replicas" = "2"
            "num.partitions" = "6"
            "unclean.leader.election.enable" = "false"
            "allow.everyone.if.no.acl.found" = "false"
            "offsets.topic.replication.factor" = "3"
            "transaction.state.log.replication.factor" = "3"
            "transaction.state.log.min.isr" = "2"
            "log.retention.hours" = "168"
            "log.message.timestamp.type" = "LogAppendTime"
            "num.io.threads" = "8"
            "num.network.threads" = "8"
            "replica.lag.time.max.ms" = "10000"
            "group.initial.rebalance.delay.ms" = "3000"            
        },
        var.server_properties_overrides
    )
}

resource "aws_security_group" "broker" {
    name = "${var.cluster_name}-broker-sg"
    description = "MSK brokers for ${var.cluster_name}"
    vpc_id = var.vpc_id
    tags = merge(local.tags, {Name = "${var.cluster_name}-msk-broker"})
}

resource "aws_vpc_security_group_ingress_rule" "broker_from_external_sg" {
    for_each = local.external_sg_rules

    security_group_id = aws_security_group.broker.id
    description = "Kafka ${each.value.desc} from ${each.value.sg}"
    ip_protocol = "tcp"
    from_port = each.value.port
    to_port   = each.value.port
    referenced_security_group_id = each.value.sg
    tags = local.tags
}

resource "aws_vpc_security_group_ingress_rule" "broker_from_cidr" {
    for_each = local.cidr_rules

    security_group_id = aws_security_group.broker.id
    description = "Kafka ${each.value.desc} from ${each.value.cidr}"
    ip_protocol = "tcp"
    from_port = each.value.port
    to_port = each.value.port
    cidr_ipv4 = each.value.cidr
    tags = local.tags
}

resource "aws_vpc_security_group_ingress_rule" "broker_self"{
    security_group_id = aws_security_group.broker.id
    description = "Inter-broker Traffic"
    ip_protocol = "-1"
    referenced_security_group_id = aws_security_group.broker.id
    tags = local.tags
}

resource "aws_vpc_security_group_egress_rule" "broker_self"{
    security_group_id = aws_security_group.broker.id
    description = "Inter-broker Traffic"
    ip_protocol = "-1"
    referenced_security_group_id = aws_security_group.broker.id
    tags = local.tags
}

resource "aws_vpc_security_group_egress_rule" "broker_vpc_https" {
    security_group_id = aws_security_group.broker.id
    description = "HTTPS inside VPC (KMS/Secrets Manager endpoints)"
    ip_protocol = "tcp"
    from_port = 443
    to_port = 443
    cidr_ipv4 = data.aws_vpc.this.cidr_block
}

resource "aws_cloudwatch_log_group" "broker" {
    name = "/aws/msk/${var.cluster_name}/broker"
    retention_in_days = var.log_retention_days
    kms_key_id = var.kms_key_arn
    tags = local.tags
}

resource "aws_msk_configuration" "this" {
    name = "${var.cluster_name}-config"
    description = "Best Practice Configuration for ${var.cluster_name}"
    kafka_versions = [var.kafka_version]
    server_properties = join ("\n", [for k, v in local.server_properties : "${k}=${v}"])    
}

resource "aws_msk_cluster" "this" {
    cluster_name = var.cluster_name
    kafka_version = var.kafka_version
    number_of_broker_nodes = var.number_of_broker_nodes
    enhanced_monitoring = var.enhanced_monitoring

    broker_node_group_info {
        instance_type = var.broker_instance_type
        client_subnets = var.private_subnet_ids
        security_groups = [aws_security_group.broker.id]

        storage_info {
            ebs_storage_info {
                volume_size = var.broker_volume_in_gb

                dynamic "provisioned_throughput" {
                    for_each = var.provisioned_throughput_mibps == null ? [] : [1]
                    content {
                        enabled = true
                        volume_throughput = var.provisioned_throughput_mibps
                    }
                }
            }
        }

        connectivity_info {
            public_access {
                type = "DISABLED"
            }
        }
    }
    
    configuration_info {
        arn = aws_msk_configuration.this.arn
        revision = aws_msk_configuration.this.latest_revision
    }
    
    client_authentication{
        unauthenticated = false
        sasl{
            iam = true
            scram = true
        }
        dynamic "tls" {
            for_each = local.tls_enabled ? [1] : []
            content {
                certificate_authority_arns = var.tls_certificate_authority_arn
            }
        }
    }

    encryption_info {
        encryption_at_rest_kms_key_arn = var.kms_key_arn
        encryption_in_transit {
            client_broker = "TLS"
            in_cluster = true
        }
    }

    open_monitoring {
        prometheus {
            jmx_exporter {
                enabled_in_broker = var.enable_open_monitoring
            }
            node_exporter {
                enabled_in_broker = var.enable_open_monitoring
            }
        }
    }

    logging_info {
        broker_logs {
            cloudwatch_logs {
                enabled = true
                log_group = aws_cloudwatch_log_group.broker.name
            }
        }
    }
    tags = local.tags
    lifecycle {
        ignore_changes = [ broker_node_group_info[0].storage_info[0].ebs_storage_info[0].volume_size ]

        # precondition {
        #     condition = var.number_of_broker_nodes % length(var.private_subnet_ids) == 0
        #     error_message = "Number of broker nodes must be multiple of number of private subnets"
        # }

    }
}

resource "aws_appautoscaling_target" "storage" {
    service_namespace = "kafka"
    scalable_dimension = "kafka:broker-storage:VolumeSize"
    resource_id = aws_msk_cluster.this.arn
    min_capacity = var.storage_autoscaling_min_gb
    max_capacity = var.storage_autoscaling_max_gb
}

resource "aws_appautoscaling_policy" "storage" {
    name = "${var.cluster_name}-storage-autoscaling"
    policy_type = "TargetTrackingScaling"
    resource_id = aws_appautoscaling_target.storage.resource_id
    scalable_dimension = aws_appautoscaling_target.storage.scalable_dimension
    service_namespace = aws_appautoscaling_target.storage.service_namespace

    target_tracking_scaling_policy_configuration {
        disable_scale_in = true
        predefined_metric_specification {
            predefined_metric_type = "KafkaBrokerStorageUtilization"
        }
        target_value = var.storage_autoscaling_target_utilization
        
    }
}

resource "random_password" "scram" {
    for_each = toset(var.scram_usernames)
    length = 32
    special = true
}

resource "aws_secretsmanager_secret" "scram" {
    for_each = toset(var.scram_usernames)
    name = "AmazonMSK_${var.cluster_name}_${each.key}"
    kms_key_id = var.kms_key_arn
    tags = local.tags
}

resource "aws_secretsmanager_secret_version" "scram" {
    for_each = toset(var.scram_usernames)
    secret_id = aws_secretsmanager_secret.scram[each.key].id
    secret_string = jsonencode({
        username = each.key
        password = random_password.scram[each.key].result
    })
}

data "aws_iam_policy_document" "scram" {
    for_each = toset(var.scram_usernames)
    statement {
        sid = "AllowGetSecretValue"
        effect = "Allow"
        actions = [
            "secretsmanager:GetSecretValue"
        ]
        resources = [
            aws_secretsmanager_secret.scram[each.key].arn
        ]

        principals {
            type = "Service"
            identifiers = ["kafka.amazonaws.com"]
        }
    }
}

resource "aws_secretsmanager_secret_policy" "scram" {
    for_each = toset(var.scram_usernames)
    secret_arn = aws_secretsmanager_secret.scram[each.key].arn
    policy = data.aws_iam_policy_document.scram[each.key].json
}
