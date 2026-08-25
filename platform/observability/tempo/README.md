# Tempo

Tempo 3.0.2 runs with `target: all` and local ephemeral storage. Official single-binary chart 2.2.4 is used with an explicit image/config override because its default app version is Tempo 2.10.8. This avoids the Kafka required by Tempo 3 microservices mode; production topology and object storage remain pending.
