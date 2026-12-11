#!/usr/bin/env bash
# Point the Route 53 A record of the domain to this instance's current public IP.
# Run at boot by update-dns.service. Credentials come from the instance IAM role.
# Install: /usr/local/bin/update-dns.sh
# DOMAIN and HOSTED_ZONE_ID come from /etc/update-dns.env (EnvironmentFile of the unit,
# see update-dns.env.example).
set -euo pipefail

: "${DOMAIN:?set DOMAIN in /etc/update-dns.env}"
: "${HOSTED_ZONE_ID:?set HOSTED_ZONE_ID in /etc/update-dns.env}"
TTL=60
export AWS_DEFAULT_REGION=us-east-1   # Route 53 is global, the CLI still wants a region

# IMDSv2: get a session token, then the public IP
TOKEN=$(curl -sf -X PUT http://169.254.169.254/latest/api/token \
    -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
IP=$(curl -sf -H "X-aws-ec2-metadata-token: $TOKEN" \
    http://169.254.169.254/latest/meta-data/public-ipv4)

[[ $IP =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid public IP: '$IP'"; exit 1; }

CURRENT=$(aws route53 list-resource-record-sets \
    --hosted-zone-id "$HOSTED_ZONE_ID" \
    --query "ResourceRecordSets[?Name=='$DOMAIN.' && Type=='A'].ResourceRecords[0].Value" \
    --output text)

if [ "$CURRENT" = "$IP" ]; then
    echo "$DOMAIN already points to $IP"
    exit 0
fi

echo "updating $DOMAIN: $CURRENT -> $IP"
CHANGE_ID=$(aws route53 change-resource-record-sets \
    --hosted-zone-id "$HOSTED_ZONE_ID" \
    --change-batch "{
        \"Comment\": \"update-dns.sh at boot\",
        \"Changes\": [{
            \"Action\": \"UPSERT\",
            \"ResourceRecordSet\": {
                \"Name\": \"$DOMAIN\",
                \"Type\": \"A\",
                \"TTL\": $TTL,
                \"ResourceRecords\": [{\"Value\": \"$IP\"}]
            }
        }]
    }" \
    --query ChangeInfo.Id --output text)

# wait until Route 53 has applied the change on its name servers
aws route53 wait resource-record-sets-changed --id "$CHANGE_ID"
echo "done: $DOMAIN -> $IP"
