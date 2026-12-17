#!/usr/bin/env bash
# Sends the web page, and its data, to the hosting bucket and clears CloudFront's cache.
#
#   publish.sh [pages|data|all]      (pages is the default)
#
# pages: the page's code, from this folder. GitHub runs this when the page changes on main.
# data:  output/app/data.json, made by export_data.R. Run from a laptop after the models change.
# all:   both.
# Nothing here deletes anything. Needs the AWS CLI signed in (for example `aws sso login`).
# The bucket and distribution come from the CloudFormation stack (infra/site.yaml); set
# PUBLISH_BUCKET and PUBLISH_DISTRIBUTION to name them instead, PUBLISH_STACK for another stack.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mode="${1:-pages}"
stack="${PUBLISH_STACK:-fishball-3-0-site}"
data="${PUBLISH_DATA:-$here/../output/app/data.json}"
# Keep this list the same as the one in export_data.R (a test checks).
pages=(index.html style.css app.js formula.js picker.js player.js teams.js favicon.svg)
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

case "$mode" in
  pages|data|all) ;;
  *) echo "Usage: publish.sh [pages|data|all]" >&2; exit 2 ;;
esac

# Check everything is there before sending anything.
if [ "$mode" != data ]; then
  for page in "${pages[@]}"; do
    [ -f "$here/$page" ] || { echo "Missing $here/$page" >&2; exit 1; }
  done
fi
if [ "$mode" != pages ] && [ ! -f "$data" ]; then
  echo "Missing $data. Run app/export_data.R first." >&2
  exit 1
fi

output() { # a stack output by name
  aws cloudformation describe-stacks --stack-name "$stack" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}
bucket="${PUBLISH_BUCKET:-$(output BucketName)}"
distribution="${PUBLISH_DISTRIBUTION:-$(output DistributionId)}"
for value in "$bucket" "$distribution"; do
  if [ -z "$value" ] || [ "$value" = None ]; then
    echo "Couldn't find the bucket and distribution in stack $stack." >&2
    exit 1
  fi
done

content_type() {
  case "$1" in
    *.html) echo "text/html;charset=utf-8" ;;
    *.css) echo "text/css" ;;
    *.js) echo "text/javascript" ;;
    *.svg) echo "image/svg+xml" ;;
    *.json) echo "application/json" ;;
  esac
}
send() { # file, name in the bucket, cache setting
  aws s3 cp "$1" "s3://$bucket/$2" --content-type "$(content_type "$2")" --cache-control "$3" --only-show-errors
  echo "sent $2"
}

if [ "$mode" != data ]; then
  # Browsers recheck these each visit, so a new version shows up on the next load.
  for page in "${pages[@]}"; do send "$here/$page" "$page" "no-cache"; done
fi
if [ "$mode" != pages ]; then
  send "$data" data.json "max-age=300"
fi

paths="/*"
[ "$mode" = data ] && paths="/data.json"
aws cloudfront create-invalidation --distribution-id "$distribution" --paths "$paths" \
  --query Invalidation.Id --output text > /dev/null
echo "Cleared the cache for $paths"
