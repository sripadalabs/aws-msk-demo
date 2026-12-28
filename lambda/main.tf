locals {
  topic_arn_pattern = "${replace(var.cluster_arn, ":cluster/", ":topic/")}/*"
  group_arn_pattern = "${replace(var.cluster_arn, ":cluster/", ":group/")}/*"
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${var.function_name}"
  retention_in_days = 14
}

resource "aws_iam_role" "lambda" {
  name = "${var.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "basic" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "vpc" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "msk" {
  name = "${var.function_name}-msk"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["kafka-cluster:Connect", "kafka-cluster:DescribeCluster"]
        Resource = var.cluster_arn
      },
      {
        Effect = "Allow"
        Action = [
          "kafka-cluster:CreateTopic",
          "kafka-cluster:DescribeTopic",
          "kafka-cluster:ReadData",
          "kafka-cluster:WriteData"
        ]
        Resource = local.topic_arn_pattern
      },
      {
        Effect = "Allow"
        Action = ["kafka-cluster:DescribeGroup", "kafka-cluster:AlterGroup"]
        Resource = local.group_arn_pattern
      }
    ]
  })
}

resource "aws_security_group" "lambda" {
  name_prefix = "${var.function_name}-"
  description = "MSK smoke-test Lambda"
  vpc_id      = var.vpc_id

  egress = []
}

# Allow the Lambda to reach brokers using the MSK IAM listener (TCP 9098).
resource "aws_vpc_security_group_egress_rule" "to_msk" {
  for_each = toset(var.msk_security_group_ids)

  security_group_id            = aws_security_group.lambda.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 9098
  to_port                      = 9098
  description                  = "Lambda to MSK IAM listener"
}

resource "aws_lambda_function" "msk_test" {
  function_name    = var.function_name
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.12"
  handler          = "cluster_testing.lambda_handler"
  filename         = "${path.module}/${var.lambda_zip_path}"
  source_code_hash = filebase64sha256("${path.module}/${var.lambda_zip_path}")
  timeout          = 60
  memory_size      = 512

  vpc_config {
    subnet_ids         = var.private_subnet_ids
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      MSK_REGION            = var.aws_region
      BOOTSTRAP_SERVERS     = var.bootstrap_brokers_sasl_iam
      TEST_TOPIC            = var.test_topic
      REPLICATION_FACTOR    = tostring(var.replication_factor)
      TEST_TIMEOUT_SECONDS  = "30"
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.basic,
    aws_iam_role_policy_attachment.vpc,
    aws_iam_role_policy.msk,
    aws_cloudwatch_log_group.lambda,
  ]
}
