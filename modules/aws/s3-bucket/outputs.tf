output "bucket_id" {
  description = "Nom (id) du bucket"
  value       = aws_s3_bucket.this.id
}

output "bucket_name" {
  description = "Nom du bucket (alias de bucket_id)"
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN du bucket"
  value       = aws_s3_bucket.this.arn
}

output "bucket_domain_name" {
  description = "FQDN du bucket"
  value       = aws_s3_bucket.this.bucket_domain_name
}

output "bucket_regional_domain_name" {
  description = "FQDN régional du bucket"
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}
