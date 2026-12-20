#!/usr/bin/env bash
# usage: check-signatures.sh [HOURS] - checks that each signature as the GitHub App belongs to a release that ran at that
# moment. The alert only sees who signed. This also sees a signature that the right role made for no release.
set -euo pipefail
hours=${1:-24}
export AWS_REGION=eu-west-2
role=arn:aws:sts::035262716141:assumed-role/poc-myci-promoter/
events=$(aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=Sign \
  --start-time "$(date -u -d "$hours hours ago" +%FT%TZ)" --output json |
  jq -r '.Events[].CloudTrailEvent | fromjson | "\(.eventTime) \(.errorCode // "signed") \(.userIdentity.arn)"')
good=0 bad=0
while read -r time result who; do
  [ -n "$time" ] || continue
  session=${who#"$role"}
  if [[ $session =~ ^([0-9]+)-([0-9]+)$ ]] &&
    run=$(gh api "repositories/${BASH_REMATCH[1]}/actions/runs/${BASH_REMATCH[2]}" 2>/dev/null) &&
    jq -e --arg time "$time" '.repository.owner.login == "poc-myci" and .created_at <= $time and (.status != "completed" or .updated_at >= $time)
      and any(.referenced_workflows[]; .path | startswith("poc-myci/delivery/.github/workflows/release.yml@"))' >/dev/null <<<"$run"; then
    good=$((good + 1))
  else
    echo "NO RELEASE  $time $result $who"
    bad=$((bad + 1))
  fi
done <<<"$events"
echo "$good signatures belong to a release, and $bad do not (last $hours hours)"
[ "$bad" = 0 ]
