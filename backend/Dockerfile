# Shared multi-stage build for all KitchenSync services.
# Build from the backend/ directory:  docker build --build-arg MODULE=auth-service -t kitchensync/auth backend/
ARG MODULE=auth-service

FROM maven:3.9-eclipse-temurin-21 AS build
ARG MODULE
WORKDIR /build
# copy the whole backend (parent pom + all modules) so `-pl MODULE -am` resolves
COPY . .
RUN mvn -B -q -DskipTests -pl ${MODULE} -am package \
    && JAR=$(ls /build/${MODULE}/target/*.jar | head -1) \
    && cp "${JAR}" /build/app.jar

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/app.jar app.jar
# non-root runtime user
USER 1001
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "app.jar"]
