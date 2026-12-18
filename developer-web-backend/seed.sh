#!/bin/sh
set -eu
export SEED_DIR="$(cd "$(dirname "$0")" && pwd)"
export MODEL=gemini-embedding-001

if [ "${1:-}" = embed ]; then
    # psql reads CSV from stdout. Keep API credentials out of command arguments.
    printf 'x-goog-api-key: %s\n' "$GEMINI_API_KEY" > header
    start=0
    while [ "$start" -lt "$PASSAGES" ]; do
        jq --argjson start "$start" '{requests: .[$start:$start+50] | map({
            model: ("models/" + env.MODEL), content: {parts: [{text: .}]},
            taskType: "RETRIEVAL_DOCUMENT", outputDimensionality: 1536
        })}' passages.json > request.json
        curl -fsS --max-time 180 -H @header -H 'Content-Type: application/json' \
            --data-binary @request.json -o response.json \
            "https://generativelanguage.googleapis.com/v1beta/models/$MODEL:batchEmbedContents"
        jq -er --slurpfile req request.json --argjson start "$start" '
            $req[0].requests as $batch |
            if (.embeddings | length) != ($batch | length) then error("Invalid batch size") else
                range(0; $batch | length) as $i |
                [$batch[$i].content.parts[0].text,
                 ({source:"Harish_Personal_Knowledge_Base.pdf", passage:($start+$i)} | tojson),
                 (.embeddings[$i].values | tojson)] | @csv
            end' response.json
        start=$((start + 50))
    done
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
# Preserve sentence boundaries when grouping text into roughly 800-character passages.
jq -Rs 'gsub("\\s+"; " ") | sub(" $"; "") | [scan(".+?(?:[.!?](?= )|$)") | sub("^ "; "")] |
    reduce .[] as $s ([]; if length == 0 or ((.[-1] + " " + $s) | length) > 800
        then . + [$s] else .[-1] += " " + $s end)' "$SEED_DIR/knowledge.txt" > passages.json
PASSAGES=$(jq -e 'length | select(. > 0)' passages.json)
export PASSAGES
digest=$(sha256sum passages.json | cut -d' ' -f1)

# Hold the lock across the API calls. COPY and the completion marker commit together.
psql -X -v ON_ERROR_STOP=1 -v digest="$digest" -v model="$MODEL" -v expected="$PASSAGES" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(43210876);
CREATE TABLE IF NOT EXISTS kb_import (
    singleton boolean PRIMARY KEY CHECK (singleton),
    digest text NOT NULL, model text NOT NULL, passages integer NOT NULL
);
SELECT EXISTS (SELECT FROM kb_import) OR EXISTS (SELECT FROM harish_embeddings) AS existing,
       EXISTS (SELECT FROM kb_import WHERE digest = :'digest' AND model = :'model'
               AND passages = :expected) AND count(*) = :expected
               AND count(embedding) = :expected AS complete FROM harish_embeddings \gset
\if :complete
    \echo Knowledge base already loaded.
\elif :existing
    DO $$ BEGIN RAISE EXCEPTION 'Existing vectors or source differ. Review before reindexing.'; END $$;
\else
    \copy harish_embeddings(content,metadata,embedding) FROM PROGRAM 'sh "$SEED_DIR/seed.sh" embed' WITH (FORMAT csv)
    INSERT INTO kb_import SELECT true, :'digest', :'model',
        CASE WHEN count(embedding) = :expected THEN :expected END FROM harish_embeddings;
\endif
COMMIT;
SQL
