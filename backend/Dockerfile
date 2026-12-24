FROM node:24-slim

WORKDIR /app

COPY package*.json ./
RUN npm install --omit=dev

COPY src ./src
RUN mkdir -p /app/data /app/uploads

ENV NODE_ENV=production
ENV PORT=4000
ENV DB_PATH=/app/data/muse_community.db
ENV UPLOADS_DIR=/app/uploads

EXPOSE 4000

CMD ["node", "src/server.js"]
