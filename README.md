# Developer Web Backend

## Deploy on an EC2 instance

Use a host with Docker Engine and Docker Compose v2 or later. From the repository root, create the local configuration once.

```sh
cp -n .env.example .env
chmod 600 .env
```

Fill in `.env` with a unique PostgreSQL password, a Gemini key for chat and embeddings, and a Brevo key for email. The database password initializes a new volume only. Keep the file out of Git.

```sh
docker compose config --quiet
docker compose up -d --build
docker compose ps -a
docker compose logs seed
```

The frontend image is pinned by digest. Its Nginx server serves the portfolio on HTTP port 80 and forwards only `/api/v1/chat/send` and `/api/email/send` to `backend:8080`. Spring and PostgreSQL have no published ports. The frontend starts after the seed job succeeds. Point your HTTPS load balancer or reverse proxy at the frontend port.

When upgrading, replace `APP_PORT` in your existing `.env` with `FRONTEND_PORT=80`. Use `FRONTEND_PORT=8080` to keep the previous host port or run the Vite development proxy. If the old gateway is still running, remove it with `docker compose up -d --build --remove-orphans` after checking that the project has no unrelated orphan containers.

## Knowledge base and persistence

The checked-in text resource contains the normalized text of Harish_Personal_Knowledge_Base.pdf. Its filename matches the existing Java classpath resource. To regenerate it after editing the PDF, use Poppler and jq from the repository root.

```sh
pdftotext -nopgbrk Harish_Personal_Knowledge_Base.pdf - | jq -Rrs 'gsub("\\s+"; " ") | sub(" $"; "")' > developer-web-backend/src/main/resources/static/Harish_Sivakumar_College_Journey.txt
```

On first startup Spring creates the pgvector schema. The seed job sends the passages to Gemini in batches of up to 50 and stores 1,536-dimensional vectors. It commits the vectors and import record together. Successful completion appears as seed exiting with status 0. A failed transaction can be retried with `docker compose up -d`. Gemini may charge again for requests completed before a failure.

The named postgres_data volume survives restarts and `docker compose down`. Keep the same Compose project name and avoid `docker compose down -v`, which deletes the data. Back up the database separately before replacing an EC2 host. A changed knowledge base or inconsistent stored count stops the import for review. To reindex while retaining the old volume, stop the current stack and deploy with a new Compose project name using `docker compose -p portfolio-v2 up -d --build`.
