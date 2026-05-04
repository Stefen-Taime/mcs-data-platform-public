output "tf_state_bucket_name" {
  description = "Nom du bucket S3 pour le state Terraform. À utiliser dans le bloc backend des autres modules."
  value       = aws_s3_bucket.terraform_state.id
}

output "tf_state_bucket_arn" {
  description = "ARN du bucket S3 pour le state Terraform"
  value       = aws_s3_bucket.terraform_state.arn
}

output "tf_lock_table_name" {
  description = "Nom de la table DynamoDB pour le state locking. À utiliser dans le bloc backend des autres modules."
  value       = aws_dynamodb_table.terraform_lock.name
}

output "backend_config_snippet" {
  description = "Snippet à copier-coller dans le bloc backend des autres modules"
  value       = <<-EOT
    backend "s3" {
      bucket         = "${aws_s3_bucket.terraform_state.id}"
      key            = "<unique-path-per-module>/terraform.tfstate"
      region         = "${var.aws_region}"
      dynamodb_table = "${aws_dynamodb_table.terraform_lock.name}"
      encrypt        = true
    }
  EOT
}
