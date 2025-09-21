#!/bin/bash

# Teams webhook URL (should be set as environment variable)
TEAMS_WEBHOOK_URL="${TEAMS_WEBHOOK_URL}"

if [ -z "$TEAMS_WEBHOOK_URL" ]; then
    echo "TEAMS_WEBHOOK_URL environment variable is not set"
    exit 1
fi

echo "Analyzing scan results..."

# Initialize counters
total_repos=0
secrets_found=0
scan_timestamp=$(date -u '+%Y-%m-%d %H:%M:%S UTC')

# Arrays to store repository information
declare -a repositories
declare -A repo_has_secrets

# Parse TruffleHog results from reports directory
reports_dir="reports"

if [ -d "$reports_dir" ]; then
    # Look for report files in the reports directory
    for report_file in "$reports_dir"/*_report.json; do
        if [ -f "$report_file" ]; then
            # Extract repository name from filename (e.g., pipeline-experiments_report.json -> pipeline-experiments)
            filename=$(basename "$report_file")
            repo_name=${filename%_report.json}
            
            repositories+=("$repo_name")
            total_repos=$((total_repos + 1))
            
            # Count verified secrets in this repository
            repo_secrets=$(jq '[.[] | select(.Verified == true)] | length' "$report_file" 2>/dev/null || echo "0")
            
            if [ "$repo_secrets" -gt 0 ]; then
                repo_has_secrets["$repo_name"]="true"
                secrets_found=$((secrets_found + 1))
            else
                repo_has_secrets["$repo_name"]="false"
            fi
        fi
    done
else
    echo "Reports directory not found, checking current directory for repositories..."
    # Fallback to original logic if reports directory doesn't exist
    for repo_dir in */; do
        if [ -d "$repo_dir" ]; then
            repo_name=${repo_dir%/}
            repositories+=("$repo_name")
            total_repos=$((total_repos + 1))
            
            # Check for TruffleHog output file
            trufflehog_output="$repo_dir/trufflehog_results.json"
            
            if [ -f "$trufflehog_output" ]; then
                repo_secrets=$(jq '[.[] | select(.Verified == true)] | length' "$trufflehog_output" 2>/dev/null || echo "0")
                
                if [ "$repo_secrets" -gt 0 ]; then
                    repo_has_secrets["$repo_name"]="true"
                    secrets_found=$((secrets_found + 1))
                else
                    repo_has_secrets["$repo_name"]="false"
                fi
            else
                repo_has_secrets["$repo_name"]="false"
            fi
        fi
    done
fi

echo "Sending notification to Teams..."

# Build message components based on results
if [ $secrets_found -eq 0 ]; then
    summary_text="**Security Scan Complete:** All $total_repos repositories are clean - no secrets detected."
    summary_emoji="✅"
else
    summary_text="**🚨 Security Alert:** $secrets_found out of $total_repos repositories contain secrets!"
    summary_emoji="❌"
fi

# Build repository details dynamically
repo_details=""
for repo in "${repositories[@]}"; do
    if [ "${repo_has_secrets[$repo]}" == "true" ]; then
        repo_details+="🚨 **$repo**: Secrets detected!
"
    else
        repo_details+="✅ **$repo**: No secrets found
"
    fi
done

# Remove trailing newline from repo_details
repo_details=${repo_details%$'\n'}

# Create the full message with Adaptive Card format for Teams
json_payload=$(cat <<EOF
{
    "type": "message",
    "attachments": [
        {
            "contentType": "application/vnd.microsoft.card.adaptive",
            "content": {
                "type": "AdaptiveCard",
                "body": [
                    {
                        "type": "TextBlock",
                        "size": "Medium",
                        "weight": "Bolder",
                        "text": "🔒 TruffleHog Security Scan Results"
                    },
                    {
                        "type": "TextBlock",
                        "text": "$summary_text",
                        "wrap": true
                    },
                    {
                        "type": "TextBlock",
                        "text": "---",
                        "separator": true
                    },
                    {
                        "type": "TextBlock",
                        "text": "**Repository Details:**",
                        "weight": "Bolder"
                    },
                    {
                        "type": "TextBlock",
                        "text": "$repo_details",
                        "wrap": true
                    },
                    {
                        "type": "TextBlock",
                        "text": "---",
                        "separator": true
                    },
                    {
                        "type": "TextBlock",
                        "text": "**Scan Information:**",
                        "weight": "Bolder"
                    },
                    {
                        "type": "TextBlock",
                        "text": "- Total repositories scanned: $total_repos\n- Repositories with verified secrets: $secrets_found\n- Scan completed: $scan_timestamp",
                        "wrap": true
                    }
                ],
                "\$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
                "version": "1.2"
            }
        }
    ]
}
EOF
)

# Debug: Print what we're sending
echo "DEBUG: Webhook URL length: ${#TEAMS_WEBHOOK_URL}"
echo "DEBUG: JSON payload:"
echo "$json_payload"
echo "DEBUG: Payload length: ${#json_payload}"
echo ""

# Send notification to Teams
response=$(curl -s -w "%{http_code}" -X POST \
    -H "Content-Type: application/json" \
    -d "$json_payload" \
    "$TEAMS_WEBHOOK_URL")

# Extract response code (last 3 characters)
response_code="${response: -3}"
response_body="${response%???}"

# Check if notification was sent successfully (Teams returns 202 for accepted)
if [[ $response_code -ge 200 && $response_code -lt 300 ]]; then
    echo "✅ Teams notification sent successfully (HTTP $response_code)"
else
    echo "❌ Failed to send Teams notification. HTTP Code: $response_code"
    echo "Response: $response_body"
    exit 1
fi

# Print summary to console
echo "Summary: $secrets_found out of $total_repos repositories have secrets"

# Exit
exit 0