ecr_tag_parameter_name() {
  printf '/%s/%s/ecr_tag' "$1" "$2"
}

get_ecr_tag() {
  local repository=$1
  local environment=$2
  local region=$3
  local parameter_name
  local tag

  [[ $repository =~ ^[A-Za-z0-9_.-]+$ ]] || { printf 'Invalid ECR repository key\n' >&2; return 1; }
  [[ $environment =~ ^[A-Za-z0-9_.-]+$ ]] || { printf 'Invalid environment name\n' >&2; return 1; }
  parameter_name=$(ecr_tag_parameter_name "$repository" "$environment")
  if ! tag=$(aws ssm get-parameter \
    --name "$parameter_name" \
    --query Parameter.Value \
    --output text \
    --region "$region" 2>/dev/null); then
    printf 'Unable to retrieve ECR tag from SSM parameter %s\n' "$parameter_name" >&2
    return 1
  fi
  [[ $tag =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$ ]] || {
    printf 'Invalid Docker tag in SSM parameter %s\n' "$parameter_name" >&2
    return 1
  }
  printf '%s' "$tag"
}

put_ecr_tag() {
  local repository=$1
  local environment=$2
  local tag=$3
  local region=$4
  local parameter_name

  [[ $repository =~ ^[A-Za-z0-9_.-]+$ ]] || { printf 'Invalid ECR repository key\n' >&2; return 1; }
  [[ $environment =~ ^[A-Za-z0-9_.-]+$ ]] || { printf 'Invalid environment name\n' >&2; return 1; }
  [[ $tag =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$ ]] || { printf 'Invalid Docker tag\n' >&2; return 1; }
  parameter_name=$(ecr_tag_parameter_name "$repository" "$environment")
  if aws ssm put-parameter \
    --name "$parameter_name" \
    --type String \
    --value "$tag" \
    --overwrite \
    --region "$region" >/dev/null 2>&1; then
    return 0
  else
    local status=$?
    printf 'Unable to update ECR tag in SSM parameter %s\n' "$parameter_name" >&2
    return "$status"
  fi
}