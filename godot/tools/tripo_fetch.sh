#!/bin/sh
# Waits for a fighter submitted with tripo_submit.sh, exports it as GLB with 8K textures and saves art/tripo/<id>.glb.
set -e
id="$1"; dir="$(cd "$(dirname "$0")/.." && pwd)"; out="$dir/art/tripo/$id.glb"
cd "$dir/.."      # the Tripo connection belongs to this folder
claude -p --model sonnet --output-format json \
  --allowedTools "ToolSearch,mcp__airlock__run,Bash(curl:*),Bash(sleep:*),Bash(ls:*),mcp__tripo-studio__tripo_get_model_task,mcp__tripo-studio__tripo_get_model_task_progress,mcp__tripo-studio__tripo_get_model_task_by_idempotency_key,mcp__tripo-studio__tripo_get_model_asset,mcp__tripo-studio__tripo_export_model,mcp__tripo-studio__tripo_get_model_export" \
  -- "Fetch one finished 3D model with the tripo-studio MCP tools. Never start a new generation.
1. tripo_get_model_task_by_idempotency_key, creation_tool tripo_multiview_to_model, idempotency_key ashfall-$id-h35-ultra-1. While it is not terminal, sleep 45 seconds and look again, for at most 30 minutes. If it failed, report the error and stop.
2. tripo_get_model_asset for its model id: note every reported count and setting (faces, vertices, texture, credits).
3. tripo_export_model exactly once: source_model_id, format glb, texture_size 8192, name $id, idempotency_key ashfall-$id-export-glb-1. Poll tripo_get_model_task until done, then tripo_get_model_export with its export_id.
4. Download the file with curl -fL to $out and check its size with ls. Never print URLs.
Answer only with JSON: {\"model_id\":..., \"status\":..., \"asset\": {...reported facts, no urls}, \"bytes\":..., \"error\":...}" < /dev/null > /dev/stdout | python3 -c "
import json,sys
r=json.load(sys.stdin).get('result',''); open('$dir/art/tripo/$id-result.txt','w').write(r); print(r)"
