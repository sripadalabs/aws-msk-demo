# module lambda {
#     source = "./lambda"
#     lambda_zip_path = "lambda.zip"    
#     replication_factor = 3
#     vpc_id = "vpc-02657d8dec5260d75"
#     private_subnet_ids = ["subnet-0876141d93e4f2a3a", "subnet-046c372dae65d1ac2"]
#     aws_region = "us-east-1"
#     cluster_arn = "arn:aws:kafka:us-east-1:707690426194:cluster/my-cluster/bd03f84a-4195-411f-81f3-5d80de284ce5-13"
#     bootstrap_brokers_sasl_iam = "b-1.mycluster.6zhlso.c13.kafka.us-east-1.amazonaws.com:9098,b-2.mycluster.6zhlso.c13.kafka.us-east-1.amazonaws.com:9098"
#     msk_security_group_ids = ["sg-060fce2e4ba5ce498"]
# }
