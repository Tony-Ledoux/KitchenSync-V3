# Shared Dockerfile for all KitchenSync services.
# Build context is the MODULE DIRECTORY (each service is a standalone Maven project):
#   docker build -t kitchensync/auth backend/auth-service
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY . .
RUN mvn -B -q -DskipTests package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/target/*.jar app.jar
# non-root runtime user
USER 1001
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "app.jar"]
