output "distribution_id" {
  description = "ID de la distribution CloudFront (utilisé pour les invalidations dans CI/CD)"
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_arn" {
  description = "ARN de la distribution CloudFront"
  value       = aws_cloudfront_distribution.this.arn
}

output "domain_name" {
  description = "Domain CloudFront (ex: d1234567890.cloudfront.net). Public URL pour accéder au site."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "s3_bucket_policy_document" {
  description = "Bucket policy JSON à attacher au bucket S3 pour autoriser le OAC."
  value       = data.aws_iam_policy_document.s3_bucket_policy.json
}
