# =============================================================================
# Module : cloudfront-static-site
# =============================================================================
# CloudFront distribution qui sert un sous-folder S3 en HTTPS, avec auth
# basique optionnelle.
#
# Use case Phase 8 : héberger dbt docs + Elementary report en intranet pour
# l'équipe data + business stakeholders.
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# -----------------------------------------------------------------------------
# Origin Access Control (OAC) : remplace l'ancien Origin Access Identity (OAI)
# Permet à CloudFront d'accéder à un bucket S3 privé sans rendre les objets
# publics.
# -----------------------------------------------------------------------------
resource "aws_cloudfront_origin_access_control" "this" {
  name                              = var.distribution_name
  description                       = "OAC for ${var.distribution_name}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_function" "strip_path_prefix" {
  name    = "${var.distribution_name}-strip-prefix"
  runtime = "cloudfront-js-1.0"
  comment = "Strip /${var.s3_path_prefix} from viewer paths before S3 origin lookup"
  publish = true

  code = <<-EOT
    function handler(event) {
      var request = event.request;
      var prefix = "/${var.s3_path_prefix}";

      if (request.uri === prefix) {
        request.uri = "/";
      } else if (request.uri.indexOf(prefix + "/") === 0) {
        request.uri = request.uri.substring(prefix.length);
      }

      return request;
    }
  EOT
}

# -----------------------------------------------------------------------------
# Distribution
# -----------------------------------------------------------------------------
resource "aws_cloudfront_distribution" "this" {
  enabled             = true
  comment             = var.distribution_name
  default_root_object = "index.html"
  price_class         = "PriceClass_100" # US/EU only — moins cher pour POC
  is_ipv6_enabled     = true

  origin {
    domain_name              = var.s3_bucket_regional_domain_name
    origin_id                = "S3-${var.s3_bucket_name}"
    origin_path              = "/${var.s3_path_prefix}"
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
  }

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD", "OPTIONS"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-${var.s3_bucket_name}"

    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    min_ttl     = 0
    default_ttl = 300  # 5 min default
    max_ttl     = 3600 # 1h max

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    # Optional : Lambda@Edge pour basic auth
    dynamic "lambda_function_association" {
      for_each = var.basic_auth_lambda_arn != null ? [1] : []
      content {
        event_type   = "viewer-request"
        lambda_arn   = var.basic_auth_lambda_arn
        include_body = false
      }
    }

    dynamic "function_association" {
      for_each = var.basic_auth_lambda_arn == null ? [1] : []
      content {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.strip_path_prefix.arn
      }
    }
  }

  # Custom error pages : si user va sur /docs/ direct, redirige vers index.html
  custom_error_response {
    error_code         = 404
    response_code      = 200
    response_page_path = "/index.html"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = var.acm_certificate_arn == null
    acm_certificate_arn            = var.acm_certificate_arn
    ssl_support_method             = var.acm_certificate_arn != null ? "sni-only" : null
    minimum_protocol_version       = var.acm_certificate_arn != null ? "TLSv1.2_2021" : null
  }

  aliases = var.custom_domains

  tags = merge(var.tags, {
    Purpose = var.distribution_name
  })
}

# -----------------------------------------------------------------------------
# S3 bucket policy pour autoriser le OAC à lire
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "s3_bucket_policy" {
  statement {
    sid    = "AllowCloudFrontReadAccess"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    actions = ["s3:GetObject"]

    resources = ["${var.s3_bucket_arn}/${var.s3_path_prefix}/*"]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.this.arn]
    }
  }
}

# Note : on ne crée PAS le bucket policy ici parce qu'il pourrait y avoir
# plusieurs CloudFront pointant vers le même bucket. Le caller doit attacher
# ce policy document au bucket (via aws_s3_bucket_policy).
