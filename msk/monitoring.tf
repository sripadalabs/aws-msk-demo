locals{
    broker_ids = {for i in range(1, var.number_of_broker_nodes +1) : tostring(i) => i}
    alarm_name = "msk-${var.cluster_name}"

    broker_metric_alarms = {
        disk-used = {
            metric = "KafkaDataLogsDiskUsed", op = "GreaterThanThreshold", threshold = var.disk_alarm_threshold
            desc = "Broker data disk usage is high"
        }
        heap-after-gc = {
            metric = "HeapMemoryAfterGC", op = "GreaterThanThreshold", threshold = var.heap_alarm_threshold
            desc = "Broker heap memory usage is high"
        }
        under-replicated = {
            metric = "UnderReplicatedPartitions", op = "GreaterThanThreshold", threshold = 0
            desc = "Broker has under-replicated partitions"
        }
        under-min-isr = {
            metric = "UnderMinIsrPartitionCount", op = "GreaterThanThreshold", threshold = 0
            desc = "Partitions below min.insync.replicas on broker (producers with acks=all fail.)"
        }
    }

    broker_alarm_matrix = {
        for pair in setproduct(keys(local.broker_metric_alarms),keys(local.broker_ids)) :
        "${pair[0]}-${pair[1]}" => {alarm = pair[0], broker = pair[1]}
    }
}

resource "aws_cloudwatch_metric_alarm" "broker" {
    for_each = local.broker_alarm_matrix
    alarm_name = "${local.alarm_name}-broker-${each.value.broker}-${each.value.alarm}"
    alarm_description = "${local.broker_metric_alarms[each.value.alarm].desc} Cluster ${var.cluster_name}"
    namespace = "AWS/Kafka"
    metric_name = local.broker_metric_alarms[each.value.alarm].metric
    statistic = "Maximum"
    comparison_operator = local.broker_metric_alarms[each.value.alarm].op
    threshold = local.broker_metric_alarms[each.value.alarm].threshold
    period = 300
    evaluation_periods = 3
    datapoints_to_alarm = 2
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
    tags = local.tags

    dimensions = {
        ClusterName = var.cluster_name
        BrokerId = each.value.broker
    }
}

resource "aws_cloudwatch_metric_alarm" "broker_cpu" {
    for_each = local.broker_ids
    alarm_name = "${local.alarm_name}-broker-${each.key}-cpu"
    alarm_description = "Broker ${each.key} CpuUser+CpuSystem is above ${var.cpu_alarm_threshold}%."
    comparison_operator = "GreaterThanThreshold"
    threshold = var.cpu_alarm_threshold
    evaluation_periods = 3
    datapoints_to_alarm = 2
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
    tags = local.tags

    metric_query {
        id = "total"
        expression = "user + system"
        label = "CPU total"
        return_data = true
    }
    dynamic "metric_query" {
     for_each = { user = "CpuUser", system = "CpuSystem"}
     content {
        id = metric_query.key
        metric {
            namespace = "AWS/Kafka"
            metric_name = metric_query.value
            period = 300
            stat = "Average"
            dimensions = {
                "Cluster Name" = var.cluster_name
                "Broker ID" = each.key
            }
        }
     }     
    }
}

resource "aws_cloudwatch_metric_alarm" "offline_partitions"{
    alarm_name = "${local.alarm_name}-offline-partitions"
    alarm_description = "Cluster ${var.cluster_name} has offline partitions."
    namespace = "AWS/Kafka"
    metric_name = "OfflinePartitionsCount"
    statistic = "Maximum"
    comparison_operator = "GreaterThanThreshold"
    threshold = 0
    period = 60
    evaluation_periods = 3
    datapoints_to_alarm = 2
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
    dimensions = {
        ClusterName = var.cluster_name
    }
    tags = local.tags
}

resource "aws_cloudwatch_metric_alarm" "active_controller"{
    alarm_name = "${local.alarm_name}-no-active-controller"
    alarm_description = "Cluster ${var.cluster_name} has no active controller."
    namespace = "AWS/Kafka"
    metric_name = "ActiveControllerCount"
    statistic = "Maximum"
    comparison_operator = "LessThanThreshold"
    threshold = 1
    period = 60
    evaluation_periods = 3
    datapoints_to_alarm = 2
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
    dimensions = {
        ClusterName = var.cluster_name
    }
    tags = local.tags
}

resource "aws_cloudwatch_metric_alarm" "consumer_lag" {
    for_each = var.consumer_lag_alarms
    alarm_name = "${local.alarm_name}-consumer-lag-${each.key}"
    alarm_description = "Consumer group ${each.value.consumer_group} lagging on topic ${each.value.topic}."
    namespace = "AWS/Kafka"
    metric_name = "SumOffsetLag"
    statistic = "Maximum"
    comparison_operator = "GreaterThanThreshold"
    threshold = each.value.threshold
    period = 300
    evaluation_periods = 3
    datapoints_to_alarm = 2
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
    dimensions = {
        "Cluster Name" = var.cluster_name
        "Consumer Group" = each.value.consumer_group
        "Topic" = each.value.topic
    }
}

resource "aws_cloudwatch_log_metric_filter" "broker_errors" {
    name = "${var.cluster_name}-broker-errors"
    log_group_name = aws_cloudwatch_log_group.broker.name
    pattern = "?ERROR ?FATAL"
    metric_transformation {
        name = "BrokerLogErrors"
        namespace = "Custom/MSK/${var.cluster_name}"
        value = "1"
        default_value = "0"
    }

}

resource "aws_cloudwatch_metric_alarm" "broker_log_errors" {
    alarm_name = "${local.alarm_name}-broker-log-errors"
    alarm_description = "ERROR/FATAL entries in Broker log of ${var.cluster_name}"
    namespace = "Custom/MSK/${var.cluster_name}"
    metric_name = "BrokerLogErrors"
    statistic = "Sum"
    comparison_operator = "GreaterThanThreshold"
    threshold = 10
    period = 300
    evaluation_periods = 2
    datapoints_to_alarm = 1
    treat_missing_data = "notBreaching"
    alarm_actions = var.alarm_actions
}
locals{
    broker_widget_metrics = {
        for m in ["CpuUser", "CpuSystem", "KafkaDataLogDiskUsed", "HeapMemoryAfteGC", "UnderReplicatedPartitions", "UnderMinIsrPartitioncount","BytesInPerSec", "BytesOutPerSec"] :
        m => [for id in keys(local.broker_ids) : ["AWs/Kafka" , m, "Cluster Name", var.cluster_name, "Broker ID", id]]
    }

    topic_metrics = flatten([
        for m in ["BytesInPerSec", "BytesOutPerSec", "MessagesInPerSec"] : 
        [for t in var.monitored_topics : ["AWS/Kafka", m, "Cluster Name", var.cluster_name, "Topic", t]]
    ])

    dashboard_widgets = concat(
        [for m, metrics in local.broker_widget_metrics : {
            type = "metric", width = 12, height = 6
            properties = {title = m, region = data.aws_region.current.region, view = "timeSeries", stat = "Average", period = 300, metrics = metrics}
        }],
        [{
            type = "metric", width = 12, height =6
            properties = {
                title = "cluster Controller/Offline Prtitions", region = data.aws_region.current.region, view = "timeSeries", stat="Maximum", period = 60
                metrics = [
                    ["AWS/Kafka", "ActiveControllerCount", "Cluster Name", var.cluster_name],
                    ["AWS/Kafka", "OfflinePartitionsCount", "Cluster Name", var.cluster_name]
                ]
            }
        }],
        length(var.monitored_topics) > 0 ? [{
            type = "metric", width = 12, height =6
            properties = { title = "Topics", region = data.aws_region.current.region, view = "timeSeries", stat="Sum", period = 300, metrics = local.topic_metrics}
        }] : []
    )
}
data "aws_region" "current" {}

resource "aws_cloudwatch_dashboard" "this" {
    dashboard_name = "msk-${var.cluster_name}"
    dashboard_body = jsonencode({widgets = local.dashboard_widgets})
}