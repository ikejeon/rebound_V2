FROM maven:3.9.11-eclipse-temurin-21 AS build
WORKDIR /app
COPY backend/pom.xml .
COPY backend/src src
RUN mvn -B -DskipTests package
FROM eclipse-temurin:21-jre
# Render's SSH needs a user with a shell, a private ~/.ssh and an account that isn't locked ("*").
RUN useradd --uid 10001 --create-home --shell /bin/bash --password '*' rebound \
  && install -d -m 700 -o rebound -g rebound /home/rebound/.ssh
WORKDIR /app
COPY --from=build /app/target/rebound-v2-0.1.0.jar app.jar
COPY reviewed-data/identity-2026-12-23.json /data/identity.json
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
