#!/bin/sh
# Submits ONE fighter to Tripo Studio (subscription, through the tripo-studio MCP connection, never the API key).
#   sh tools/tripo_submit.sh raiken        spends Studio credits. Running it again with the same id returns the first task.
set -e
id="$1"; dir="$(cd "$(dirname "$0")/.." && pwd)"; art="$dir/art/turnaround/$id"; mkdir -p "$dir/art/tripo"
for v in front back left right; do [ -f "$art/${id}_$v.png" ] || { echo "missing $v"; exit 1; }; done
cd "$dir/.."      # the Tripo connection belongs to this folder
claude -p --model sonnet --output-format json \
  --allowedTools "ToolSearch,mcp__airlock__run,Bash(curl:*),Bash(stat:*),mcp__tripo-studio__tripo_create_image_upload_grant,mcp__tripo-studio__tripo_multiview_to_model,mcp__tripo-studio__tripo_get_model_task,mcp__tripo-studio__tripo_get_model_task_by_idempotency_key" \
  -- "Submit one 3D generation with the tripo-studio MCP tools. Do exactly this and nothing else.
1. First call tripo_get_model_task_by_idempotency_key with creation_tool tripo_multiview_to_model and idempotency_key ashfall-$id-h35-ultra-1. If a task exists, report it and stop.
2. For each of $art/${id}_front.png, ${id}_back.png, ${id}_left.png, ${id}_right.png (same folder): get the exact byte size, call tripo_create_image_upload_grant (image/png), and upload the file with curl PUT using exactly the returned URL and required headers. Every upload must answer 2xx, otherwise stop. Never print the URLs.
3. Call tripo_multiview_to_model exactly ONCE with: family hd, model_version v3.5-20261108, geometry_quality detailed, face_limit 2500000, texture true, texture_mode traditional, texture_quality extreme, pbr true, delight true, idempotency_key ashfall-$id-h35-ultra-1, and front, back, left, right set to the matching object_keys.
If it is refused, do not change settings and do not try again: report the exact error text.
Answer only with JSON: {\"task_id\": ..., \"status\": ..., \"error\": ..., \"uploads\": [...http codes]}" < /dev/null | python3 -c "
import json,sys
r=json.load(sys.stdin).get('result',''); open('$dir/art/tripo/$id-submit.json','w').write(r); print(r)"   # only the result: the full log holds upload addresses
