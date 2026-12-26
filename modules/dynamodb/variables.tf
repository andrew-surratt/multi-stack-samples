variable "table_name" {
  description = "Name of the DynamoDB table"
  type        = string
}

variable "hash_key" {
  description = "Partition key attribute name"
  type        = string
}

variable "range_key" {
  description = "Optional sort key attribute name"
  type        = string
  default     = null
}

variable "attributes" {
  description = "DynamoDB key attributes, with type S, N, or B"
  type = list(object({
    name = string
    type = string
  }))

  validation {
    condition     = alltrue([for attribute in var.attributes : contains(["S", "N", "B"], attribute.type)])
    error_message = "Attribute types must be S, N, or B."
  }
}

variable "stream_enabled" {
  description = "Whether to enable a DynamoDB stream"
  type        = bool
  default     = false
}

variable "stream_view_type" {
  description = "Attributes captured by the DynamoDB stream when enabled"
  type        = string
  default     = "NEW_AND_OLD_IMAGES"

  validation {
    condition     = contains(["KEYS_ONLY", "NEW_IMAGE", "OLD_IMAGE", "NEW_AND_OLD_IMAGES"], var.stream_view_type)
    error_message = "stream_view_type must be KEYS_ONLY, NEW_IMAGE, OLD_IMAGE, or NEW_AND_OLD_IMAGES."
  }
}

variable "tags" {
  description = "Tags to apply to the DynamoDB table"
  type        = map(string)
  default     = {}
}