output "app_url" {
  description = "Public URL of the nginx app through the AWS ALB."
  value       = "http://${aws_lb.this.dns_name}"
}

output "alb_dns_name" {
  description = "DNS name of the AWS ALB."
  value       = aws_lb.this.dns_name
}

output "ec2_public_ip" {
  description = "Public IP address of the EC2 minikube host."
  value       = aws_instance.this.public_ip
}

output "ec2_instance_id" {
  description = "ID of the EC2 minikube host."
  value       = aws_instance.this.id
}

output "vpc_id" {
  description = "ID of the created VPC."
  value       = aws_vpc.this.id
}
