FROM node:22-alpine
WORKDIR /app
COPY web/ ./web/
COPY deployments.json ./web/deployments.json
COPY demo/last-run.json ./web/last-run.json
USER node
EXPOSE 8080
CMD ["node", "web/server.mjs"]
