FROM node:22-bookworm-slim AS build
WORKDIR /source

COPY package.json package-lock.json ./
COPY apps/api/package.json apps/api/package.json
COPY packages/shared/package.json packages/shared/package.json
RUN npm ci --include=dev --ignore-scripts --no-audit --no-fund

COPY tsconfig.base.json ./
COPY apps/api/tsconfig.json apps/api/tsconfig.json
COPY apps/api/src apps/api/src
COPY packages/shared/tsconfig.json packages/shared/tsconfig.json
COPY packages/shared/src packages/shared/src
COPY deploy/voice deploy/voice
COPY scripts/package-voice.mjs scripts/
RUN npm run typecheck && npm test && npm run package:voice

FROM node:22-bookworm-slim
ENV NODE_ENV=production
WORKDIR /app

COPY --from=build /source/.macro-data/voice-deploy/package*.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY --from=build /source/.macro-data/voice-deploy/server.mjs ./

EXPOSE 8080
CMD ["node", "server.mjs"]
