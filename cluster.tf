module "cluster" {
    source = "./msk"
    cluster_name = "my-cluster"
    vpc_id = "vpc-02657d8dec5260d75"
    private_subnet_ids = ["subnet-0876141d93e4f2a3a", "subnet-046c372dae65d1ac2"]
    kms_key_arn = "arn:aws:kms:us-east-1:707690426194:key/mrk-d2c921be44864ee38b352f8c01b5c5f7"
    allowed_client_security_group_ids = [] // update one lambda security group is created.
    broker_instance_type = "kafka.m5.large"
    number_of_broker_nodes = 2 // if az=2, it will multiple of az..
    broker_volume_in_gb = 30
    kafka_version = "4.2.x.kraft"
    enhanced_monitoring = "PER_TOPIC_PER_PARTITION"
    tags = {
        Environment = "dev"
        Project     = "msk-demo"    
        }
    consumer_lag_alarms = {
      
    }
}