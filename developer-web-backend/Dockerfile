FROM eclipse-temurin:21-jdk AS build
WORKDIR /build
COPY .mvn .mvn
COPY mvnw pom.xml ./
COPY src/main/java src/main/java
COPY src/main/resources/META-INF src/main/resources/META-INF
COPY src/main/resources/static/Harish_Sivakumar_College_Journey.txt src/main/resources/static/
RUN sh mvnw -B verify

FROM postgres:16-alpine AS seed
RUN apk add --no-cache curl jq
COPY src/main/resources/static/Harish_Sivakumar_College_Journey.txt /knowledge.txt
COPY seed.sh /seed.sh
USER postgres
ENTRYPOINT ["sh", "/seed.sh"]

FROM eclipse-temurin:21-jre AS backend
WORKDIR /app
COPY --from=build /build/target/*.jar app.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
