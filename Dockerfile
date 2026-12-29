# heygen-service image (SWM-145). CI builds it for amd64 and arm64 and publishes it to GHCR.
# The jar is the same on every CPU, so it is built once, on the builder's own architecture.
FROM --platform=$BUILDPLATFORM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src src
# Tests run in CI before the image is built
RUN mvn -B -q package -DskipTests

FROM eclipse-temurin:17-jre-noble
WORKDIR /app
COPY --from=build /build/target/heygen-service.jar app.jar
# A small service: single-threaded GC, and a heap that follows the container's memory limit
ENV JAVA_TOOL_OPTIONS="-XX:+UseSerialGC -XX:MaxRAMPercentage=50"
# Any non-root id works: the service writes only to /tmp
USER 10001:10001
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=5s --start-period=60s --retries=6 \
  CMD ["curl", "-fsS", "-o", "/dev/null", "http://localhost:8080/health"]
ENTRYPOINT ["java", "-jar", "app.jar"]
