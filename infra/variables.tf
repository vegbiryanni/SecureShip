variable "aws_region" {
  description = "AWS region for the ECR repository and Jenkins agent role."
  type        = string
  default     = "ap-south-1"
}

variable "name_prefix" {
  description = "Lowercase prefix for named SecureShip resources."
  type        = string
  default     = "secureship"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,19}$", var.name_prefix))
    error_message = "name_prefix must be 3-20 lowercase letters, digits, or hyphens and start with a letter."
  }
}

variable "image_retention_count" {
  description = "Number of most recently pushed images to retain in ECR."
  type        = number
  default     = 20

  validation {
    condition     = var.image_retention_count >= 5 && var.image_retention_count <= 100
    error_message = "image_retention_count must be between 5 and 100."
  }
}
