variable "project_id" {
  type        = string
  description = "GCP Project ID"
}

variable "region" {
  type        = string
  default     = "australia-southeast2"
  description = "GCP Region"
}

variable "mail" {
  type        = string
  description = "user mail id"
}